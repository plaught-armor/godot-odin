package meet

import ct "core:crypto"
import "core:crypto/hmac"
import "core:encoding/endian"
import "core:mem"
import "core:time"
import "../crypto"
import "../endpoint"
import "../token"
import "../transport"

// The meet server: rooms and pairs. Everything runs on the caller's thread, from server_poll.
//
// One connection does one thing: it opens a room, or it asks for one. A host's connection stays, and
// its room is there for as long as it does. A joining player's is of no use after its answer, and
// the server drops it after TALK_NS if the player does not. A wrong code costs a new connection, of
// which the endpoint lets each IP make few a second, so trying codes at random finds next to none.

TALK_NS :: 15_000_000_000 // how long a connection without a room may last
TICKET_LIFE_S :: 60 // of the tickets it makes
// The most players of one room being introduced or relayed at once.
ROOM_PAIRS :: 128
@(private)
SWEEP_NS :: 250_000_000
@(private)
CODE_TRIES :: 16

Server_Config :: struct {
	transport:    transport.Config, // backend .Udp; bind :: takes players over IPv4 and IPv6
	keypair:      crypto.Keypair, // the public key goes into the game
	max_conns:    int, // hosts, and players being introduced; 0 for 1024
	max_pairs:    int, // players being introduced or relayed, in all rooms; 0 for 4096, at most 65536
	host_tickets: bool, // whoever opens a room needs a ticket for this server from the login server
	join_tickets: bool, // and whoever joins one. The ticket's player and data go on to the host
	token_key:    token.Key, // with either: shared with the login server
	unix_now:     proc() -> i64, // with either: the time in Unix seconds; nil for the system's clock
	relay_ports:  int, // the most relayed players a room can have; 0 for 32, -1 for no relay
	relay_port:   int, // the first relay port, the others follow it; 0 for any free ones
	relay_rate:   int, // bytes a second for one player, each way; 0 for 250,000
}

Server_Stats :: struct {
	rooms:          int, // opened
	resumed:        int, // of those, with the code they had before
	pairs:          int, // introduced
	refused:        [Refusal]int,
	bad_messages:   int, // unknown, the wrong length, or a second one: the connection was closed
	relay_bound:    int, // addresses that proved themselves to the relay
	relay_packets:  int, // sent on
	relay_bytes:    int,
	relay_unknown:  int, // from an address that never proved itself, or for a side that did not yet
	relay_bad:      int, // punch packets that are forged, or for a pair that is gone
	relay_limited:  int, // over relay_rate
	relay_unsent:   int, // the kernel took no more
}

@(private)
Guest_State :: enum u8 {
	None,
	New, // connected, and has not said what it wants
	Asked, // refused, or a player who has been introduced
	Host,
}

@(private)
Guest :: struct {
	conn:        endpoint.Conn_Handle,
	state:       Guest_State,
	deadline_ns: i64, // closed then, unless a Host
}

@(private)
Room :: struct {
	host_id:   u64,
	build:     u64,
	server:    crypto.Key,
	token_key: token.Key, // secret
	unix:      i64, // the host's clock at unix_ns
	unix_ns:   i64,
	lan:       transport.Addr,
}

// Two players who were introduced. It lasts until one of them could not still be trying to reach the
// other, and then for as long as the relay carries something between them.
@(private)
Pair :: struct {
	id:       u64, // random, but for its place in the table in the low 16 bits; 0: free
	host_id:  u64,
	key:      [PAIR_KEY_BYTES]u8,
	until_ns: i64,
	port:     i32, // the relay port, or -1
	ends:     [Role]End,
}

Server :: struct {
	e:         endpoint.Endpoint,
	cfg:       Server_Config,
	stats:     Server_Stats,
	guests:    []Guest, // by connection
	codes:     []Code, // by connection: its room's, or 0
	rooms:     []Room, // by connection, where it has one
	pairs:     []Pair,
	used:      token.Used,
	relay:     Relay,
	room_key:  [32]u8, // from the private key, so a restarted server knows the codes it gave
	now:       i64,
	sweep_ns:  i64,
	allocator: mem.Allocator,
}

// The server must stay where it is until server_close. False, with an error logged, when it cannot
// open; there is then nothing to close.
@(require_results)
server_open :: proc(s: ^Server, config: Server_Config, now_ns: i64, allocator := context.allocator) -> bool {
	c := config
	if c.max_conns == 0 { c.max_conns = 1024 }
	if c.max_pairs == 0 { c.max_pairs = 4096 }
	if c.relay_ports == 0 { c.relay_ports = 32 }
	if c.relay_rate == 0 { c.relay_rate = 250_000 }
	if c.unix_now == nil { c.unix_now = proc() -> i64 { return time.time_to_unix(time.now()) } }
	log := c.transport.log
	if c.transport.backend != .Udp || c.max_conns < 1 || c.max_pairs < 1 || c.max_pairs > 1 << 16 || c.relay_ports < -1 ||
	   c.relay_ports > ROOM_PAIRS || c.relay_rate < 0 || c.relay_rate > int(max(i32)) || c.relay_port < 0 || c.relay_port + max(c.relay_ports, 0) > 1 << 16 {
		transport.logf(log, .Error, "wire: meet.server_open: bad config (backend %v: .Udp; max_conns %d; max_pairs %d: 1 to 65536; relay_ports %d: -1 to %d; relay_port %d; relay_rate %d)",
			c.transport.backend, c.max_conns, c.max_pairs, c.relay_ports, ROOM_PAIRS, c.relay_port, c.relay_rate)
		return false
	}
	if (c.host_tickets || c.join_tickets) != (c.token_key != {}) {
		transport.logf(log, .Error, "wire: meet.server_open: tickets are %s, but token_key is %s", "asked for" if c.token_key == {} else "not asked for", "not set" if c.token_key == {} else "set")
		return false
	}
	s^ = {cfg = c, now = now_ns, sweep_ns = now_ns, allocator = allocator}
	if !server_parts_open(s) { server_close(s); return false }
	label := "wire meet rooms 1"
	hmac.sum(.SHA256, s.room_key[:], transmute([]u8)label, c.keypair.private[:])
	return true
}

@(private)
@(require_results)
server_parts_open :: proc(s: ^Server) -> bool {
	c := &s.cfg
	endpoint.open(&s.e, {
		role = .Server, build_hash = PROTOCOL, transport = c.transport, keypair = c.keypair, channels = CHANNELS[:],
		max_conns = c.max_conns, chunks_per_conn = 16, sent_packets = 64, on_event = server_event, user = s,
	}, s.allocator) or_return
	err: mem.Allocator_Error
	ok := true
	if s.guests, err = make([]Guest, c.max_conns, s.allocator); err != nil { ok = false }
	if s.codes, err = make([]Code, c.max_conns, s.allocator); err != nil { ok = false }
	if s.rooms, err = make([]Room, c.max_conns, s.allocator); err != nil { ok = false }
	if s.pairs, err = make([]Pair, c.max_pairs, s.allocator); err != nil { ok = false }
	ok = ok && token.used_init(&s.used, max(4 * c.max_conns, 1024), s.allocator)
	if !ok {
		transport.logf(c.transport.log, .Error, "wire: meet.server_open: out of memory for %d connections and %d pairs", c.max_conns, c.max_pairs)
		return false
	}
	return relay_open(s)
}

server_close :: proc(s: ^Server) {
	if len(s.e.conns) > 0 { endpoint.close(&s.e, s.now) }
	relay_close(s)
	mem.zero_slice(s.rooms)
	mem.zero_slice(s.pairs)
	delete(s.guests, s.allocator)
	delete(s.codes, s.allocator)
	delete(s.rooms, s.allocator)
	delete(s.pairs, s.allocator)
	token.used_destroy(&s.used, s.allocator)
	mem.zero_explicit(s, size_of(Server))
}

// The port players reach the server at.
server_port :: proc(s: ^Server) -> u16 { return transport.local(&s.e.t).port }

// How many rooms are open now, and how many pairs are there, of which `relayed` have both sides bound to
// the relay.
server_counts :: proc(s: ^Server) -> (rooms, pairs, relayed: int) {
	for c in s.codes { rooms += int(c != 0) }
	for &p in s.pairs {
		if p.id == 0 { continue }
		pairs += 1
		relayed += int(p.ends[.Host].bound && p.ends[.Join].bound)
	}
	return
}

// Waits until something has arrived, at most timeout_ms. Then call server_poll. A server with nothing
// else to do calls the two in turn; 50 ms is often enough for its timers.
server_wait :: proc(s: ^Server, timeout_ms: int) { transport.wait(&s.relay.wait, timeout_ms) }

// Receives and answers everything waiting.
server_poll :: proc(s: ^Server, now_ns: i64) {
	s.now = now_ns
	endpoint.poll(&s.e, now_ns)
	relay_poll(s)
	if now_ns < s.sweep_ns { return }
	s.sweep_ns = now_ns + SWEEP_NS
	for g, ci in s.guests {
		if (g.state == .New || g.state == .Asked) && now_ns >= g.deadline_ns { guest_drop(s, ci) }
	}
	for &p in s.pairs { if p.id != 0 && now_ns >= p.until_ns { pair_free(s, &p) } }
}

// Connections -----------------------------------------------------------------------------------

@(private)
server_event :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	s := (^Server)(user)
	ci := int(ev.conn.index)
	switch ev.kind {
	case .Connected:
		s.guests[ci] = {ev.conn, .New, s.now + TALK_NS}
	case .Message:
		if !server_message(s, ci, ev.data) {
			s.stats.bad_messages += 1
			guest_drop(s, ci)
		}
	case .Disconnected, .Timed_Out:
		guest_clear(s, ci)
	case .Connect_Failed, .Refused: // a client's
	}
}

@(private)
guest_clear :: proc(s: ^Server, ci: int) {
	s.guests[ci], s.codes[ci] = {}, 0
	mem.zero_explicit(&s.rooms[ci], size_of(Room))
}

@(private)
guest_drop :: proc(s: ^Server, ci: int) {
	endpoint.disconnect(&s.e, s.guests[ci].conn, s.now) // no event comes of our own
	guest_clear(s, ci)
}

// False for a message that a player's game would not send.
@(private)
@(require_results)
server_message :: proc(s: ^Server, ci: int, data: []u8) -> bool {
	if len(data) == 0 || s.guests[ci].state != .New { return false }
	#partial switch Msg_Kind(data[0]) { // the others are the server's own
	case .Host:
		m: Host_Msg
		defer mem.zero_explicit(&m, size_of(m))
		if !msg_read(&m, data) { return false }
		if why := host_in(s, ci, &m); why != .None { refuse(s, ci, why) }
		return true
	case .Join:
		m: Join_Msg
		if !msg_read(&m, data) { return false }
		if why := join_in(s, ci, &m); why != .None { refuse(s, ci, why) }
		return true
	}
	return false
}

@(private)
refuse :: proc(s: ^Server, ci: int, why: Refusal) {
	s.guests[ci].state = .Asked
	s.stats.refused[why] += 1
	m := Refused_Msg{u8(Msg_Kind.Refused), u8(why)}
	// A connection that takes no message has just answered nothing itself, and ends at its deadline.
	_ = endpoint.send(&s.e, s.guests[ci].conn, 0, mem.ptr_to_bytes(&m), s.now)
}

// Reads the login server's ticket, if one is wanted. It is not used up yet: ticket_burn does that,
// once the player gets something for it.
@(private)
@(require_results)
ticket_read :: proc(s: ^Server, wanted: bool, has: u8, sealed: []u8) -> (g: token.Grant, why: Refusal) {
	if !wanted { return }
	if has == 0 { return g, .Ticket_Missing }
	v: token.Verdict
	g, v = token.read(&s.cfg.token_key, s.cfg.keypair.public, &s.used, sealed, s.cfg.unix_now())
	return g, refusal_of(v)
}

@(private)
@(require_results)
ticket_burn :: proc(s: ^Server, wanted: bool, sealed: []u8, g: ^token.Grant) -> Refusal {
	if !wanted { return .None }
	return refusal_of(token.used_add(&s.used, token.id_of(sealed), g.expires, s.cfg.unix_now()))
}

@(private)
refusal_of :: proc(v: token.Verdict) -> Refusal {
	switch v {
	case .Ok:             return .None
	case .Bad, .Too_Long: return .Ticket_Bad
	case .Expired:        return .Ticket_Expired
	case .Used:           return .Ticket_Used
	case .Full:           return .Server_Full
	}
	return .Ticket_Bad
}

// Rooms -----------------------------------------------------------------------------------------

@(private)
code_find :: proc(s: ^Server, code: Code) -> int {
	for c, ci in s.codes { if c == code && c != 0 { return ci } }
	return -1
}

// What proves that a host had this code: only this server can make it, and it tells only that host.
@(private)
room_secret :: proc(s: ^Server, code: Code, host_id: u64) -> (secret: [SECRET_BYTES]u8) {
	msg: [13]u8
	msg[0] = 'c'
	endian.unchecked_put_u32le(msg[1:], u32(code))
	endian.unchecked_put_u64le(msg[5:], host_id)
	full: [32]u8
	hmac.sum(.SHA256, full[:], msg[:], s.room_key[:])
	copy(secret[:], full[:])
	return
}

// A host's number: the same for as long as its endpoint keeps its token key.
@(private)
host_id_of :: proc(s: ^Server, key: ^token.Key) -> u64 {
	msg: [1 + size_of(token.Key)]u8
	defer mem.zero_explicit(&msg, size_of(msg))
	msg[0] = 'h'
	copy(msg[1:], key[:])
	full: [32]u8
	hmac.sum(.SHA256, full[:], msg[:], s.room_key[:])
	return endian.unchecked_get_u64le(full[:])
}

// A code no room has, or 0 when CODE_TRIES draws gave none.
@(private)
code_draw :: proc(s: ^Server) -> Code {
	for _ in 0 ..< CODE_TRIES {
		b: [4]u8
		crypto.random_bytes(b[:])
		c := Code(endian.unchecked_get_u32le(b[:]) & (1 << CODE_BITS - 1))
		if c != 0 && code_find(s, c) < 0 { return c }
	}
	return 0
}

// Opens a room. A host that lost the server, or whose server started anew, gets its old code back
// with the proof, and needs no second ticket.
@(private)
@(require_results)
host_in :: proc(s: ^Server, ci: int, m: ^Host_Msg) -> Refusal {
	unix := i64(m.unix)
	if m.token_key == {} || unix < 0 || unix > 1 << 40 { return .Bad_Message }
	id := host_id_of(s, &m.token_key)
	code := Code(m.code)
	secret := room_secret(s, code, id)
	old := code_find(s, code)
	// Another host may have drawn the code while the server had no room for this one: then it is theirs.
	resumed := code != 0 && ct.compare_constant_time(m.secret[:], secret[:]) == 1 && (old < 0 || s.rooms[old].host_id == id)
	if resumed {
		if old >= 0 { guest_drop(s, old) } // this host's connection from before
	} else {
		g, why := ticket_read(s, s.cfg.host_tickets, m.has_ticket, m.ticket[:])
		if why != .None { return why }
		if code = code_draw(s); code == 0 { return .Server_Full }
		if why = ticket_burn(s, s.cfg.host_tickets, m.ticket[:], &g); why != .None { return why }
		secret = room_secret(s, code, id)
	}
	r := Room_Msg{u8(Msg_Kind.Room), u32le(code), secret}
	if endpoint.send(&s.e, s.guests[ci].conn, 0, mem.ptr_to_bytes(&r), s.now) != .Ok { return .Server_Full }
	s.guests[ci].state = .Host
	s.codes[ci] = code
	s.rooms[ci] = {id, u64(m.build), m.server, m.token_key, unix, s.now, addr_get(m.lan)}
	s.stats.rooms += 1
	if resumed { s.stats.resumed += 1 }
	return .None
}

// Introduces a player to a room's host: each gets the other's addresses.
@(private)
@(require_results)
join_in :: proc(s: ^Server, ci: int, m: ^Join_Msg) -> Refusal {
	g, why := ticket_read(s, s.cfg.join_tickets, m.has_ticket, m.ticket[:])
	defer mem.zero_explicit(&g, size_of(g))
	if why != .None { return why }
	hi := code_find(s, Code(m.code))
	if hi < 0 { return .No_Room }
	r := &s.rooms[hi]
	if r.build != u64(m.build) { return .Build_Mismatch }
	host_at, host_ok := endpoint.conn_addr(&s.e, s.guests[hi].conn)
	join_at, join_ok := endpoint.conn_addr(&s.e, s.guests[ci].conn)
	if !host_ok || !join_ok { return .No_Room }
	p: ^Pair
	if p, why = pair_new(s, r.host_id); why != .None { return why }
	expires := r.unix + (s.now - r.unix_ns) / 1_000_000_000 + TICKET_LIFE_S
	ticket, issued := token.issue(&r.token_key, r.server, g.player, expires, g.data[:g.data_len])
	defer mem.zero_explicit(&ticket, size_of(ticket))
	assert(issued) // host_in checked the key and the time, and the data comes from a ticket
	if why = ticket_burn(s, s.cfg.join_tickets, m.ticket[:], &g); why != .None { pair_free(s, p); return why }
	host_at, join_at = transport.unmapped(host_at), transport.unmapped(join_at)
	home := host_at.ip == join_at.ip && host_at.v6 == join_at.v6
	to_host := Peer_Msg{u8(Msg_Kind.Peer), pair_wire(s, p, join_at, addr_get(m.lan) if home else {})}
	to_join := Found_Msg{u8(Msg_Kind.Found), pair_wire(s, p, host_at, r.lan if home else {}), ticket}
	defer mem.zero_explicit(&to_join, size_of(to_join))
	if endpoint.send(&s.e, s.guests[hi].conn, 0, mem.ptr_to_bytes(&to_host), s.now) != .Ok ||
	   endpoint.send(&s.e, s.guests[ci].conn, 0, mem.ptr_to_bytes(&to_join), s.now) != .Ok {
		pair_free(s, p)
		return .Room_Busy
	}
	s.guests[ci].state = .Asked
	s.stats.pairs += 1
	return .None
}

@(private)
pair_wire :: proc(s: ^Server, p: ^Pair, public, lan: transport.Addr) -> Pair_Wire {
	relay := s.relay.ports[p.port].number if p.port >= 0 else 0
	return {u64le(p.id), p.key, addr_put(public), addr_put(lan), u16le(relay)}
}

// A new pair for a host, with a relay port that no other pair of this host has: the host knows its
// players by their address.
@(private)
@(require_results)
pair_new :: proc(s: ^Server, host_id: u64) -> (p: ^Pair, why: Refusal) {
	free, count := -1, 0
	taken: bit_set[0 ..< ROOM_PAIRS]
	for &q, i in s.pairs {
		if q.id == 0 {
			if free < 0 { free = i }
		} else if q.host_id == host_id {
			count += 1
			if q.port >= 0 { taken += {int(q.port)} }
		}
	}
	if count >= ROOM_PAIRS { return nil, .Room_Busy }
	if free < 0 { return nil, .Server_Full }
	port := -1
	for i in 0 ..< len(s.relay.ports) { if i not_in taken { port = i; break } }
	b: [8]u8
	crypto.random_bytes(b[:])
	p = &s.pairs[free]
	p^ = {id = endian.unchecked_get_u64le(b[:]) &~ 0xFFFF | 1 << 63 | u64(free), host_id = host_id, port = i32(port), until_ns = s.now + PAIR_NS}
	crypto.random_bytes(p.key[:])
	return p, .None
}

@(private)
pair_free :: proc(s: ^Server, p: ^Pair) {
	for &end in p.ends { end_unbind(s, &end, p) }
	mem.zero_explicit(p, size_of(Pair))
}
