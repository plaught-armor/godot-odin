#+build linux
package meetd

// The meet server as a program: how players behind home routers reach each other. See wire/meet.
//
//   odin build wire/meetd -o:speed -out:meetd
//   ./meetd -new-key -key:meet.key          once; prints the public key, which goes into the game
//   ./meetd -key:meet.key                   runs until SIGINT or SIGTERM
//
// It needs a public address and UDP ports -port and the -relay-ports after it (7850 to 7882) open.
// The key file is what makes it this server: keep it secret, and keep it, or games in players' hands
// no longer connect. It takes no root rights and writes no files but new keys.

import "base:intrinsics"
import "core:flags"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:time"
import "../crypto"
import "../meet"
import "../token"
import "../transport"

Options :: struct {
	key:          string `args:"required" usage:"The server's key file."`,
	new_key:      bool `usage:"Make the key file, and the -token-key file if one is named, print the public key and stop."`,
	port:         int `usage:"The UDP port players connect to. Default 7850."`,
	relay_ports:  int `usage:"The most relayed players of one room; as many UDP ports after -port. Default 32, at most 128."`,
	no_relay:     bool `usage:"Introduce players, but relay nothing: about a fifth of them then cannot join."`,
	relay_rate:   int `usage:"Bytes a second relayed for one player, each way. Default 250000."`,
	max_conns:    int `usage:"The most hosts, and players being introduced, at once. Default 1024."`,
	max_pairs:    int `usage:"The most players being introduced or relayed at once. Default 4096."`,
	token_key:    string `usage:"The key file shared with your login server, for the next two."`,
	host_tickets: bool `usage:"Only players with a ticket from the login server can host."`,
	join_tickets: bool `usage:"Only players with a ticket from the login server can join."`,
	report:       int `usage:"Seconds between two lines about what it does, when that changed. Default 60."`,
}

stopping: bool // atomic: set by a signal

main :: proc() {
	o: Options
	flags.parse_or_exit(&o, os.args)
	os.exit(0 if run(&o) else 1)
}

@(require_results)
run :: proc(o: ^Options) -> bool {
	if o.new_key { return keys_make(o) }
	if o.port == 0 { o.port = 7850 }
	if o.report == 0 { o.report = 60 }
	if o.port < 1 || o.port > 65535 || o.report < 1 {
		fmt.eprintfln("meetd: -port:%d or -report:%d is out of range", o.port, o.report)
		return false
	}
	c := meet.Server_Config {
		transport    = {backend = .Udp, bind = {v6 = true, port = u16(o.port)}, log = log},
		max_conns    = o.max_conns,
		max_pairs    = o.max_pairs,
		host_tickets = o.host_tickets,
		join_tickets = o.join_tickets,
		relay_ports  = -1 if o.no_relay else o.relay_ports,
		relay_port   = o.port + 1,
		relay_rate   = o.relay_rate,
	}
	key_read(o.key, &c.keypair.private) or_return
	ok: bool
	if c.keypair.public, ok = crypto.public_key_of(c.keypair.private); !ok {
		fmt.eprintfln("meetd: %s holds no private key", o.key)
		return false
	}
	if o.token_key != "" { key_read(o.token_key, (^crypto.Key)(&c.token_key)) or_return }
	s := new(meet.Server)
	defer free(s)
	if !meet.server_open(s, c, now()) { return false }
	defer meet.server_close(s)
	posix.signal(.SIGINT, on_signal)
	posix.signal(.SIGTERM, on_signal)
	text := crypto.key_text(c.keypair.public)
	fmt.printfln("meetd: on port %d, %s, public key %s", o.port, "no relay" if o.no_relay else fmt.tprintf("relay on the %d ports after it", s.cfg.relay_ports), string(text[:]))
	serve(s, i64(o.report) * 1_000_000_000)
	fmt.println("meetd: stopped")
	return true
}

serve :: proc(s: ^meet.Server, report_ns: i64) {
	last: meet.Server_Stats
	next := now() + report_ns
	for !intrinsics.atomic_load(&stopping) { // until a signal
		meet.server_wait(s, 50)
		t := now()
		meet.server_poll(s, t)
		if t < next { continue }
		next = t + report_ns
		if s.stats == last { continue }
		report(s, &last)
		last = s.stats
	}
}

// One line: what is there now, and what happened since the line before.
report :: proc(s: ^meet.Server, last: ^meet.Server_Stats) {
	defer free_all(context.temp_allocator)
	a, b := &s.stats, last
	rooms, pairs, relayed := meet.server_counts(s)
	line := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&line, "meetd: %d rooms, %d pairs, %d relayed; since the last line: %d rooms opened (%d again), %d players introduced, %d relayed packets, %d bytes",
		rooms, pairs, relayed, a.rooms - b.rooms, a.resumed - b.resumed, a.pairs - b.pairs, a.relay_packets - b.relay_packets, a.relay_bytes - b.relay_bytes)
	Count :: struct { what: string, n: int }
	for x in ([?]Count{
		{"bad messages", a.bad_messages - b.bad_messages}, {"relay packets from unknown addresses", a.relay_unknown - b.relay_unknown},
		{"bad punch packets", a.relay_bad - b.relay_bad}, {"over the relay rate", a.relay_limited - b.relay_limited}, {"not sent", a.relay_unsent - b.relay_unsent},
	}) { if x.n > 0 { fmt.sbprintf(&line, ", %d %s", x.n, x.what) } }
	for n, why in a.refused { if n > b.refused[why] { fmt.sbprintf(&line, ", %d refused: %v", n - b.refused[why], why) } }
	fmt.println(strings.to_string(line))
}

// Key files --------------------------------------------------------------------------------------

@(require_results)
keys_make :: proc(o: ^Options) -> bool {
	kp, ok := crypto.keypair_generate()
	if !ok { fmt.eprintln("meetd: cannot make a key"); return false }
	key_write(o.key, kp.private) or_return
	text := crypto.key_text(kp.public)
	fmt.printfln("meetd: wrote %s; the public key, for the game: %s", o.key, string(text[:]))
	if o.token_key == "" { return true }
	key_write(o.token_key, crypto.Key(token.key_generate())) or_return
	fmt.printfln("meetd: wrote %s, for your login server too", o.token_key)
	return true
}

// Never over an existing file. Only this user can read it.
@(require_results)
key_write :: proc(path: string, k: crypto.Key) -> bool {
	f, err := os.open(path, {.Write, .Create, .Excl}, {.Read_User, .Write_User})
	if err != nil {
		fmt.eprintfln("meetd: cannot make %s: %v", path, err)
		return false
	}
	text := crypto.key_text(k)
	_, err = os.write(f, text[:])
	if err == nil { _, err = os.write_string(f, "\n") }
	if err == nil { err = os.sync(f) }
	if closed := os.close(f); err == nil { err = closed }
	if err != nil { fmt.eprintfln("meetd: cannot write %s: %v", path, err) }
	return err == nil
}

@(require_results)
key_read :: proc(path: string, k: ^crypto.Key) -> bool {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		fmt.eprintfln("meetd: cannot read %s: %v; -new-key makes one", path, err)
		return false
	}
	defer delete(data)
	ok: bool
	if k^, ok = crypto.key_parse(strings.trim_space(string(data))); !ok || k^ == {} {
		fmt.eprintfln("meetd: %s is no key file: it should hold 64 hex digits", path)
		return false
	}
	return true
}

now :: proc() -> i64 { return time.tick_now()._nsec }

log :: proc(level: transport.Log_Level, msg: string) {
	if level == .Error { fmt.eprintln(msg) } else { fmt.println(msg) }
}

on_signal :: proc "c" (_: posix.Signal) { intrinsics.atomic_store(&stopping, true) }
