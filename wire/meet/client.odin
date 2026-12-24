package meet

import "core:encoding/endian"
import "core:mem"
import "../crypto"
import "../endpoint"
import "../token"
import "../transport"

// The game's side of meet, for a host and for a player who joins.
//
// A Client belongs to the game's own endpoint and works on its socket. The game opens it after the
// endpoint, polls both (the endpoint first), and closes it before the endpoint. Then:
//
//   A host gets a .Room event with the code to show. Players who join appear on the endpoint as
//   Connected, like any others. It stays open for as long as players may join. When it loses the
//   meet server, those who are in stay in, and it goes on trying to get its room back.
//
//   A joining player gets .Found when a way to the host is proven, and the endpoint is then connecting:
//   what comes next is the endpoint's Connected, Refused or Connect_Failed. Keep it open while
//   connected: it keeps a path over the relay alive when the player's router changes its address.
//
// Finding a way. Both send a Ping to every address the other may have, every PING_NS: the one the meet
// server saw, the one on their own network if they share a router, any that a Ping of the other came
// from, and after RELAY_AFTER_NS the relay's. The first answered one wins, which is also the nearest.

PING_NS :: 100_000_000
RELAY_AFTER_NS :: 1_000_000_000
GIVE_UP_NS :: 10_000_000_000
RELAY_PING_NS :: 1_000_000_000 // over the relay, once connected: a new address is bound this soon
@(private)
KEEP_NS :: 15_000_000_000 // how long the other side's Pings are answered
@(private)
RETRY_MIN_NS :: 1_000_000_000
@(private)
RETRY_MAX_NS :: 30_000_000_000
@(private)
HOST_PAIRS :: 2 * ROOM_PAIRS // the server forgets a pair before the host does
@(private)
CANDIDATES :: 6
#assert(KEEP_NS > GIVE_UP_NS && PAIR_NS > KEEP_NS)

Config :: struct {
	role:          Role, // .Host for a server endpoint, .Join for a client one
	server:        transport.Addr, // the meet server
	server_public: crypto.Key,
	ticket:        ^token.Ticket, // from the game's login server, if the meet server wants one; read by open
	code:          Code, // .Join: the room's
	payload:       []u8, // .Join: for the host, as endpoint.connect's; at most endpoint.MAX_HELLO_PAYLOAD_TICKET
	on_event:      proc(user: rawptr, c: ^Client, ev: Event), // from poll only; it may close the client
	user:          rawptr,
}

Event_Kind :: enum u8 {
	Room, // .Host: players can join with `code`. After .Unreachable it can be another one
	Unreachable, // no meet server. A player's client gives up; a host's goes on trying, and until .Room nobody can join
	Refused, // why; the client does nothing more
	Found, // .Join: there is a way to the host, and the endpoint is connecting
	No_Path, // .Join: neither directly nor over the relay
}

Event :: struct {
	kind:  Event_Kind,
	code:  Code, // Room
	why:   Refusal, // Refused
	relay: bool, // Found: over the relay
}

@(private)
State :: enum u8 {
	Closed,
	Dialing, // connecting to the meet server
	Asked,
	Waiting, // .Host: until the next try
	Open, // .Host: has a room
	Punching, // .Join
	Over, // nothing more to do but answer Pings
}

@(private)
Candidate :: struct {
	addr:  transport.Addr, // as dial_addr gives it
	via:   transport.Local,
	nonce: u64, // of the Pings to it
	relay: bool,
}

// One player to reach.
@(private)
Peer :: struct {
	id:       u64,
	key:      [PAIR_KEY_BYTES]u8,
	start_ns: i64,
	next_ns:  i64, // of the next Pings
	found:    i32, // the candidate that answered, or -1
	n:        i32,
	c:        [CANDIDATES]Candidate,
}

Client :: struct {
	e:         ^endpoint.Endpoint, // the game's
	side:      endpoint.Endpoint, // to the meet server, on the same socket
	cfg:       Config,
	state:     State,
	hang_up:   bool, // the meet server is of no more use
	now:       i64,
	retry_ns:  i64,
	gap_ns:    i64,
	at:        transport.Addr, // the meet server's, as dial_addr gives it
	code:      Code,
	secret:    [SECRET_BYTES]u8,
	ticket:    [token.SEALED_BYTES]u8, // the login server's
	pass:      token.Ticket, // .Join: for the host's endpoint
	payload:   [endpoint.MAX_HELLO_PAYLOAD_TICKET]u8,
	peers:     []Peer, // the first npeers are in use
	npeers:    int,
	events:    [4]Event, // not yet told
	nevents:   int,
	allocator: mem.Allocator,
}

// Starts. c must stay where it is until close, and e must be open. False, with an error logged, when
// it cannot; there is then nothing to close.
@(require_results)
open :: proc(c: ^Client, e: ^endpoint.Endpoint, config: Config, now_ns: i64, allocator := context.allocator) -> bool {
	log := e.t.log
	if !config_ok(e, config) { return false }
	at, reachable := transport.dial_addr(&e.t, config.server)
	if !reachable { return false }
	c^ = {e = e, cfg = config, now = now_ns, gap_ns = RETRY_MIN_NS, at = at, code = config.code, allocator = allocator}
	copy(c.payload[:], config.payload)
	c.cfg.payload = c.payload[:len(config.payload)]
	if config.ticket != nil { c.ticket = config.ticket.sealed }
	err: mem.Allocator_Error
	if c.peers, err = make([]Peer, HOST_PAIRS if config.role == .Host else 1, allocator); err != nil {
		transport.logf(log, .Error, "wire: meet.open: out of memory")
		c^ = {}
		return false
	}
	opened := endpoint.open(&c.side, {
		role = .Client, build_hash = PROTOCOL, server_public = config.server_public, channels = CHANNELS[:], chunks_per_conn = 64, sent_packets = 64,
		transport = {backend = .Shared, parent = &e.t, mtu = e.t.mtu, log = log}, on_event = side_event, user = c,
	}, allocator)
	if !opened {
		delete(c.peers, allocator)
		c^ = {}
		return false
	}
	e.side = {at, side_packet, c}
	dial(c)
	return true
}

@(private)
@(require_results)
config_ok :: proc(e: ^endpoint.Endpoint, c: Config) -> bool {
	log := e.t.log
	want := endpoint.Role.Server if c.role == .Host else .Client
	if len(e.conns) == 0 || e.cfg.role != want || (e.t.backend != .Udp && e.t.backend != .Uring) || e.side.on_packet != nil {
		transport.logf(log, .Error, "wire: meet.open: the endpoint must be open, a %v for a %v, on a socket (.Udp or .Uring), and have no Side yet", want, c.role)
		return false
	}
	if c.role == .Host && !e.cfg.tokens {
		transport.logf(log, .Error, "wire: meet.open: a host's endpoint must take connect tokens: set endpoint.Config.tokens, and token_key to token.key_generate()")
		return false
	}
	if c.role == .Join && (c.code == 0 || u32(c.code) >= 1 << CODE_BITS || len(c.payload) > endpoint.MAX_HELLO_PAYLOAD_TICKET) {
		transport.logf(log, .Error, "wire: meet.open: bad config (code %d, payload %d of %d bytes)", c.code, len(c.payload), endpoint.MAX_HELLO_PAYLOAD_TICKET)
		return false
	}
	return true
}

// Players who are connected stay connected. A room is gone with its host's client.
close :: proc(c: ^Client) {
	if c.state == .Closed { return }
	c.e.side = {}
	if h, ok := endpoint.server(&c.side); ok { endpoint.disconnect(&c.side, h, c.now) }
	endpoint.close(&c.side, c.now)
	mem.zero_slice(c.peers)
	delete(c.peers, c.allocator)
	mem.zero_explicit(c, size_of(Client))
}

// After every poll of the game's endpoint, with the same time.
poll :: proc(c: ^Client, now_ns: i64) {
	if c.state == .Closed { return }
	c.now = now_ns
	endpoint.poll(&c.side, now_ns)
	if c.hang_up {
		c.hang_up = false
		if h, ok := endpoint.server(&c.side); ok { endpoint.disconnect(&c.side, h, now_ns) }
		endpoint.flush(&c.side, now_ns)
	}
	if c.state == .Waiting && now_ns >= c.retry_ns { dial(c) }
	if peers_tick(c) { endpoint.flush(c.e, now_ns) }
	events, n := c.events, c.nevents
	c.nevents = 0
	if c.cfg.on_event == nil { return }
	for ev in events[:n] {
		c.cfg.on_event(c.cfg.user, c, ev)
		if c.state == .Closed { return }
	}
}

@(private)
tell :: proc(c: ^Client, ev: Event) {
	assert(c.nevents < len(c.events)) // between two polls a .Room and an .Unreachable, and one more in the poll
	c.events[c.nevents] = ev
	c.nevents += 1
}

// The meet server ---------------------------------------------------------------------------------

@(private)
dial :: proc(c: ^Client) {
	c.state = .Dialing
	if !endpoint.connect(&c.side, c.at, nil, c.now) { lost(c) }
}

// No connection to the meet server any more, or none yet.
@(private)
lost :: proc(c: ^Client) {
	switch c.state {
	case .Dialing, .Asked, .Open:
	case .Closed, .Waiting, .Punching, .Over:
		return
	}
	tell(c, {kind = .Unreachable})
	c.state = .Over if c.cfg.role == .Join else .Waiting
	c.retry_ns = c.now + c.gap_ns
	c.gap_ns = min(2 * c.gap_ns, RETRY_MAX_NS)
}

@(private)
side_event :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	c := (^Client)(user)
	switch ev.kind {
	case .Connected:
		ask(c, ev.conn)
	case .Message:
		if !answer(c, ev.data) {
			transport.logf(c.e.t.log, .Error, "wire: meet: the meet server sent something else than an answer; are it and this game of the same version of wire?")
			c.hang_up = true
			lost(c)
		}
	case .Refused:
		transport.logf(c.e.t.log, .Error, "wire: meet: the meet server refused the connection: %v", ev.refuse)
		lost(c)
	case .Disconnected, .Timed_Out, .Connect_Failed:
		lost(c)
	}
}

// Says what this side wants.
@(private)
ask :: proc(c: ^Client, h: endpoint.Conn_Handle) {
	lan, _ := transport.route_from(&c.e.t, c.at) // none: then only the address the server sees
	has := u8(c.cfg.ticket != nil)
	sent: endpoint.Send_Result
	switch c.cfg.role {
	case .Host:
		cfg := &c.e.cfg
		m := Host_Msg{
			u8(Msg_Kind.Host), has, u64le(cfg.build_hash), cfg.keypair.public, cfg.token_key, i64le(cfg.unix_now()),
			addr_put(lan), u32le(c.code), c.secret, c.ticket,
		}
		sent = endpoint.send(&c.side, h, 0, mem.ptr_to_bytes(&m), c.now)
		mem.zero_explicit(&m, size_of(m))
	case .Join:
		m := Join_Msg{u8(Msg_Kind.Join), has, u64le(c.e.cfg.build_hash), u32le(c.code), addr_put(lan), c.ticket}
		sent = endpoint.send(&c.side, h, 0, mem.ptr_to_bytes(&m), c.now)
	}
	assert(sent == .Ok) // the first message of a connection
	c.state = .Asked
}

// Reads what the meet server says. False for a message that it would not send now.
@(private)
@(require_results)
answer :: proc(c: ^Client, data: []u8) -> bool {
	if len(data) == 0 { return false }
	#partial switch Msg_Kind(data[0]) { // the others are this side's own
	case .Room:
		m: Room_Msg
		if c.state != .Asked || c.cfg.role != .Host || !msg_read(&m, data) { return false }
		c.state, c.code, c.secret, c.gap_ns = .Open, Code(m.code), m.secret, RETRY_MIN_NS
		tell(c, {kind = .Room, code = c.code})
		return true
	case .Peer:
		m: Peer_Msg
		if c.state != .Open || !msg_read(&m, data) { return false }
		peer_add(c, &m.pair)
		return true
	case .Found:
		m: Found_Msg
		defer mem.zero_explicit(&m, size_of(m))
		if c.state != .Asked || c.cfg.role != .Join || !msg_read(&m, data) { return false }
		c.state, c.pass, c.hang_up = .Punching, m.ticket, true
		peer_add(c, &m.pair)
		return true
	case .Refused:
		m: Refused_Msg
		if c.state != .Asked || !msg_read(&m, data) || m.why == 0 || m.why > u8(max(Refusal)) { return false }
		c.state, c.hang_up = .Over, true
		tell(c, {kind = .Refused, why = Refusal(m.why)})
		return true
	}
	return false
}

// The other side ----------------------------------------------------------------------------------

// Starts to look for a way to a player.
@(private)
peer_add :: proc(c: ^Client, w: ^Pair_Wire) {
	if c.npeers == len(c.peers) {
		transport.logf(c.e.t.log, .Error, "wire: meet: no place for another joining player (%d at once)", len(c.peers))
		return
	}
	p := &c.peers[c.npeers]
	c.npeers += 1
	p^ = {id = u64(w.id), key = w.key, start_ns = c.now, next_ns = c.now, found = -1}
	for a in ([?]transport.Addr{addr_get(w.lan), addr_get(w.public)}) {
		if a.port == 0 { continue }
		// The other may have an IPv6 address and this side IPv4 alone: that is for the relay.
		if to, why := transport.reach(&c.e.t, a); why == "" { candidate_add(p, to, {}, false) }
	}
	if w.relay != 0 {
		relay := c.at
		relay.port = u16(w.relay)
		candidate_add(p, relay, {}, true)
	}
}

@(private)
candidate_add :: proc(p: ^Peer, to: transport.Addr, via: transport.Local, relay: bool) {
	for k in p.c[:p.n] { if k.addr == to { return } }
	if p.n == CANDIDATES { return }
	b: [8]u8
	crypto.random_bytes(b[:])
	p.c[p.n] = {to, via, endian.unchecked_get_u64le(b[:]), relay}
	p.n += 1
}

// Whether it sent anything.
@(private)
peers_tick :: proc(c: ^Client) -> (sent: bool) {
	#reverse for &p, i in c.peers[:c.npeers] {
		if c.state == .Punching {
			if p.found >= 0 { path_found(c, &p) } else if c.now - p.start_ns >= GIVE_UP_NS { c.state = .Over; tell(c, {kind = .No_Path}) }
		}
		keep, pinged := peer_tick(c, &p)
		sent |= pinged
		if keep { continue }
		c.npeers -= 1
		last := &c.peers[c.npeers]
		c.peers[i] = last^
		mem.zero_explicit(last, size_of(Peer))
	}
	return
}

// Sends the Pings that are due. keep is false when there is no more to do for this player.
@(private)
@(require_results)
peer_tick :: proc(c: ^Client, p: ^Peer) -> (keep, sent: bool) {
	age := c.now - p.start_ns
	// The relay must go on knowing where this side is, for as long as the game goes over it. That is up to
	// the joining player, so on the host it need not be the path that answered this side's Pings first.
	relayed := false
	for k in p.c[:p.n] { if k.relay { _, relayed = endpoint.conn_at(c.e, k.addr) } }
	if age >= KEEP_NS && !relayed { return false, false }
	if c.now < p.next_ns { return true, false }
	searching := p.found < 0 && age < GIVE_UP_NS
	p.next_ns = c.now + (PING_NS if searching else RELAY_PING_NS)
	for k in p.c[:p.n] {
		due := !k.relay || age >= RELAY_AFTER_NS
		if !searching { due = k.relay && (relayed || (p.found >= 0 && p.c[p.found].relay)) }
		if !due { continue }
		punch_send(c, p, k.addr, k.via, .Ping, k.nonce)
		sent = true
	}
	return true, sent
}

// .Join: the game's endpoint can connect now.
@(private)
path_found :: proc(c: ^Client, p: ^Peer) {
	k := p.c[p.found]
	c.state = .Over
	ok := endpoint.connect(c.e, k.addr, c.cfg.payload, c.now, &c.pass)
	mem.zero_explicit(&c.pass, size_of(c.pass))
	if !ok {
		transport.logf(c.e.t.log, .Error, "wire: meet: found the host, but the endpoint does not connect: it is busy with another connection")
		tell(c, {kind = .No_Path})
		return
	}
	tell(c, {kind = .Found, relay = k.relay})
}

@(private)
punch_send :: proc(c: ^Client, p: ^Peer, to: transport.Addr, via: transport.Local, stage: Stage, nonce: u64) {
	b := punch_put({stage, u8(c.cfg.role), p.id, nonce}, &p.key)
	endpoint.send_raw(c.e, to, via, b[:], c.now)
}

// Every datagram from the meet server, and every punch packet: endpoint.Side.on_packet.
@(private)
side_packet :: proc(user: rawptr, d: ^transport.Datagram) {
	c := (^Client)(user)
	c.now = c.e.now
	if d.addr == c.at {
		endpoint.feed(&c.side, d, c.now)
		return
	}
	data := d.buf[:d.len]
	q, ok := punch_read(data)
	if !ok || q.role == u8(c.cfg.role) { return }
	for &p in c.peers[:c.npeers] {
		if p.id != q.pair { continue }
		if punch_ok(data, &p.key) { punch_in(c, &p, q, d) }
		return
	}
}

@(private)
punch_in :: proc(c: ^Client, p: ^Peer, q: Punch, d: ^transport.Datagram) {
	switch q.stage {
	case .Ping:
		punch_send(c, p, d.addr, d.local, .Pong, q.nonce)
		if q.role == ROLE_RELAY || p.found >= 0 { return }
		n := p.n
		candidate_add(p, d.addr, d.local, false)
		if p.n > n { p.next_ns = c.now } // at once: its router is open now
	case .Pong:
		if q.role == ROLE_RELAY || p.found >= 0 { return }
		for k, i in p.c[:p.n] {
			if k.addr == d.addr && k.nonce == q.nonce { p.found = i32(i); return }
		}
	}
}
