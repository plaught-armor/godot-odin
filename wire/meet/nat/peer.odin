#+build linux
package meet_nat

// One side of a game for tools/nat_test.sh: a host that echoes, or a player that joins and talks.
//
//   peer host SERVER PUBLIC_KEY                 prints "room CODE", runs until killed
//   peer join SERVER PUBLIC_KEY CODE SECONDS    prints one line about how it went; exit status 0 if it talked
//
// SERVER is ip:port or [ip]:port.

import "core:fmt"
import "core:net"
import "core:os"
import "core:strconv"
import "core:time"
import ".."
import "../../crypto"
import "../../endpoint"
import "../../token"
import "../../transport"

BUILD :: 7
MS :: 1_000_000
SEND_NS :: 50 * MS
GIVE_UP_NS :: 20_000 * MS

chans := [?]endpoint.Channel_Kind{.Reliable} // the endpoint keeps the slice

Peer :: struct {
	e:       endpoint.Endpoint,
	m:       meet.Client,
	start:   i64,
	first:   i64, // when the first echo came, 0: not yet
	last:    i64, // when the newest one came
	gap:     i64, // the longest time between two
	sent:    int,
	echoes:  int,
	relay:   bool,
	ended:   string, // why there is nothing more to do
}

now :: proc() -> i64 { return time.tick_now()._nsec }

log :: proc(level: transport.Log_Level, msg: string) { if level == .Error { fmt.eprintln(msg) } }

on_meet :: proc(user: rawptr, c: ^meet.Client, ev: meet.Event) {
	p := (^Peer)(user)
	switch ev.kind {
	case .Room:
		text := meet.code_text(ev.code)
		fmt.printfln("room %s", string(text[:]))
	case .Unreachable: if c.cfg.role == .Join { p.ended = "unreachable" }
	case .Refused:     p.ended = fmt.aprintf("refused %v", ev.why) // lives as long as the program
	case .Found:       p.relay = ev.relay
	case .No_Path:     p.ended = "no path"
	}
}

on_game :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	p := (^Peer)(user)
	switch ev.kind {
	case .Connected:
	case .Message:
		if e.cfg.role == .Server {
			if endpoint.send(e, ev.conn, 0, ev.data, now()) != .Ok { fmt.eprintln("peer: the echo was not sent") }
			return
		}
		t := now()
		if p.first == 0 { p.first = t } else { p.gap = max(p.gap, t - p.last) }
		p.last = t
		p.echoes += 1
	case .Disconnected:   if e.cfg.role == .Client { p.ended = "disconnected" }
	case .Timed_Out:      if e.cfg.role == .Client { p.ended = "timed out" }
	case .Connect_Failed: p.ended = "connect failed"
	case .Refused:        p.ended = "refused by the host"
	}
}

@(require_results)
peer_open :: proc(p: ^Peer, role: meet.Role, args: []string) -> bool {
	ep := net.parse_endpoint(args[0]) or_return
	server: transport.Addr
	switch a in ep.address {
	case net.IP4_Address: server = transport.addr4(a[0], a[1], a[2], a[3], u16(ep.port))
	case net.IP6_Address: server = {ip = transmute([16]u8)a, port = u16(ep.port), v6 = true}
	}
	public := crypto.key_parse(args[1]) or_return
	code: meet.Code
	if role == .Join { code = meet.code_parse(args[2]) or_return }
	kp := crypto.keypair_generate() or_return
	c := endpoint.Config {
		role = .Server if role == .Host else .Client, build_hash = BUILD, channels = chans[:],
		transport = {backend = .Udp, bind = {v6 = server.v6}, log = log}, on_event = on_game, user = p,
	}
	if role == .Host { c.keypair, c.tokens, c.token_key = kp, true, token.key_generate() }
	p.start = now()
	endpoint.open(&p.e, c, context.allocator) or_return
	return meet.open(&p.m, &p.e, {role = role, server = server, server_public = public, code = code, on_event = on_meet, user = p}, p.start)
}

main :: proc() {
	args := os.args[1:]
	host := len(args) == 3 && args[0] == "host"
	seconds, ok := 0, host
	if len(args) == 5 && args[0] == "join" { seconds, ok = strconv.parse_int(args[4], 10) }
	if !ok { fmt.eprintln("peer: host SERVER PUBLIC_KEY, or join SERVER PUBLIC_KEY CODE SECONDS"); os.exit(2) }
	p := new(Peer) // lives as long as the program
	if !peer_open(p, .Host if host else .Join, args[1:]) { fmt.eprintln("peer: cannot start"); os.exit(2) }
	next: i64
	for p.ended == "" { // a host: until killed; a player: at most GIVE_UP_NS and `seconds`
		t := now()
		endpoint.poll(&p.e, t)
		meet.poll(&p.m, t)
		if !host {
			if p.first != 0 && t - p.first > i64(seconds) * 1000 * MS { break }
			if p.first == 0 && t - p.start > GIVE_UP_NS { p.ended = "nothing in 20 s" }
			if h, up := endpoint.server(&p.e); up && t >= next {
				next = t + SEND_NS
				n := transmute([8]u8)p.sent
				if endpoint.send(&p.e, h, 0, n[:], t) == .Ok { p.sent += 1 }
			}
		}
		time.sleep(time.Millisecond)
	}
	os.exit(result(p))
}

// "direct 192.168.1.2 first 312 ms, 40 of 41 echoes, longest gap 60 ms"
result :: proc(p: ^Peer) -> int {
	if p.ended != "" { fmt.println(p.ended) }
	h, up := endpoint.server(&p.e)
	if !up || p.ended != "" { return 1 }
	a, _ := endpoint.conn_addr(&p.e, h) // the connection is up
	ep := net.Endpoint{address = net.IP4_Address{a.ip[0], a.ip[1], a.ip[2], a.ip[3]}}
	if a.v6 { ep.address = transmute(net.IP6_Address)a.ip }
	p.gap = max(p.gap, now() - p.last)
	fmt.printfln("%s %s first %d ms, %d of %d echoes, longest gap %d ms", "relay" if p.relay else "direct", net.address_to_string(ep.address),
		(p.first - p.start) / MS, p.echoes, p.sent, p.gap / MS)
	return 0
}
