// Tests for godot/netsync.odin: a deterministic link sim (loss, retransmits, reordering), entity
// count growth and shrink, a late joiner at 50% loss, the bad-ack self-heal, a 100k-case fuzz of
// mutated packets, and a real ENet loopback. Bag.netsync_check runs them all.
package example

import "core:encoding/endian"
import "core:fmt"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:time"
import "../../godot"
import "../../godot/Array"
import "../../godot/ENetConnection"

Net_Kind :: enum u8 {
	Walker,
	Flyer = 2,
	Swimmer,
}

// pod
Net_Unit :: struct {
	hp:    f32,
	kind:  Net_Kind,
	alive: bool,
	_:     [2]u8,
}

// One side's entity columns and the schema over them. It must not move once net_world_init ran:
// the schema points at its arrays.
Net_World :: struct {
	pos:    [dynamic]godot.Vector3,
	units:  [dynamic]Net_Unit,
	cols:   [2]godot.Net_Column,
	schema: godot.Net_Schema,
}

net_world_init :: proc(w: ^Net_World) -> bool {
	w.cols = {godot.net_column("pos", &w.pos, godot.pod_vector3), godot.net_column("unit", &w.units, net_unit_pod)}
	ok: bool
	w.schema, ok = godot.net_schema(w.cols[:])
	return ok
}

net_world_destroy :: proc(w: ^Net_World) {
	delete(w.pos)
	delete(w.units)
	godot.net_schema_destroy(&w.schema)
}

Net_Lcg :: struct {
	s: u64,
}

net_next :: proc "contextless" (r: ^Net_Lcg) -> u32 {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return u32(r.s >> 33)
}

net_below :: proc "contextless" (r: ^Net_Lcg, n: int) -> int {
	return int(net_next(r)) % n if n > 0 else 0
}

// Resizes the server world to `n` (new entities random) and moves about `moving` percent of it.
net_world_step :: proc(w: ^Net_World, r: ^Net_Lcg, n, moving: int) {
	kinds := [3]Net_Kind{.Walker, .Flyer, .Swimmer}
	old := len(w.pos)
	resize(&w.pos, n)
	resize(&w.units, n)
	for i in old ..< n {
		w.pos[i] = {f32(net_below(r, 1000)), 0, f32(net_below(r, 1000))}
		w.units[i] = {hp = 100, kind = kinds[net_below(r, 3)], alive = true}
	}
	for i in 0 ..< n {
		if net_below(r, 100) >= moving { continue }
		w.pos[i] += {f32(net_below(r, 7)) - 3, 0, f32(net_below(r, 7)) - 3}
		u := &w.units[i]
		u.hp -= f32(net_below(r, 3))
		if net_below(r, 8) == 0 { u.alive = !u.alive }
		if net_below(r, 8) == 0 { u.kind = kinds[net_below(r, 3)] }
	}
}

NET_HISTORY :: 64

// The server world at each of the last NET_HISTORY ticks, to check the client against.
Net_History :: struct {
	tick:  [NET_HISTORY]u32,
	pos:   [NET_HISTORY][dynamic]godot.Vector3,
	units: [NET_HISTORY][dynamic]Net_Unit,
}

net_history_record :: proc(h: ^Net_History, tick: u32, w: ^Net_World) {
	i := tick % NET_HISTORY
	h.tick[i] = tick
	resize(&h.pos[i], len(w.pos))
	resize(&h.units[i], len(w.units))
	copy(h.pos[i][:], w.pos[:])
	copy(h.units[i][:], w.units[:])
}

// Whether `w` holds exactly the server world of `tick`, byte for byte.
net_history_match :: proc(h: ^Net_History, tick: u32, w: ^Net_World) -> bool {
	i := tick % NET_HISTORY
	if h.tick[i] != tick || len(h.pos[i]) != len(w.pos) || len(h.units[i]) != len(w.units) { return false }
	return mem.compare(mem.slice_to_bytes(h.pos[i][:]), mem.slice_to_bytes(w.pos[:])) == 0 &&
		mem.compare(mem.slice_to_bytes(h.units[i][:]), mem.slice_to_bytes(w.units[:])) == 0
}

net_history_destroy :: proc(h: ^Net_History) {
	for i in 0 ..< NET_HISTORY {
		delete(h.pos[i])
		delete(h.units[i])
	}
}

NET_FRAGMENT :: 1200

Net_Flight :: struct {
	at:        int,
	to_client: bool,
	data:      []u8,
}

// A deterministic link. A reliable packet arrives in order, a tick later per try, each try lost at
// `loss` percent. An unreliable one is lost when any of its NET_FRAGMENT-byte fragments is, and
// arrives one tick later, or with `jitter` one to three, which reorders packets.
Net_Link :: struct {
	rng:          Net_Lcg,
	loss:         int,
	jitter:       bool,
	drop:         bool, // lose every server-to-client packet
	now:          int,
	reliable_end: int,
	q:            [dynamic]Net_Flight,
}

net_link_send :: proc(l: ^Net_Link, pkt: []u8, reliable, to_client: bool) {
	if to_client && l.drop { return }
	at := l.now + 1
	if reliable {
		for net_below(&l.rng, 100) < l.loss { at += 1 }
		at = max(at, l.reliable_end)
		l.reliable_end = at
	} else {
		frags := max(1, (len(pkt) + NET_FRAGMENT - 1) / NET_FRAGMENT)
		for _ in 0 ..< frags {
			if net_below(&l.rng, 100) < l.loss { return }
		}
		if l.jitter { at += net_below(&l.rng, 3) }
	}
	append(&l.q, Net_Flight{at = at, to_client = to_client, data = make([]u8, len(pkt))})
	copy(l.q[len(l.q) - 1].data, pkt)
}

// Takes the next packet due to its side, in send order, into `out`, freeing the flight.
net_link_take :: proc(l: ^Net_Link, to_client: bool, out: ^[dynamic]u8) -> bool {
	for f, i in l.q {
		if f.to_client != to_client || f.at > l.now { continue }
		resize(out, len(f.data))
		copy(out[:], f.data)
		delete(f.data)
		ordered_remove(&l.q, i)
		return true
	}
	return false
}

net_link_destroy :: proc(l: ^Net_Link) {
	for f in l.q { delete(f.data) }
	delete(l.q)
}

// One server and one client over a sim link; `bad` counts broken invariants.
Net_Sim :: struct {
	sw, cw:  Net_World,
	server:  godot.Net_Server,
	client:  godot.Net_Client,
	peer:    godot.Net_Peer,
	link:    Net_Link,
	hist:    Net_History,
	world:   Net_Lcg,
	pkt:     [dynamic]u8,
	joined:  bool,
	matched: int,
	bad:     int,
}

net_sim_init :: proc(s: ^Net_Sim, seed: u64) -> bool {
	if !net_world_init(&s.sw) || !net_world_init(&s.cw) { return false }
	s.server.schema = &s.sw.schema
	s.client.schema = &s.cw.schema
	s.link.rng = {seed}
	s.world = {seed ~ 0x9e3779b97f4a7c15}
	s.joined = true
	return true
}

net_sim_destroy :: proc(s: ^Net_Sim) {
	godot.net_server_destroy(&s.server)
	godot.net_client_destroy(&s.client)
	net_world_destroy(&s.sw)
	net_world_destroy(&s.cw)
	net_link_destroy(&s.link)
	net_history_destroy(&s.hist)
	delete(s.pkt)
}

// Delivers what is due: snapshots to the client, each applied one checked against the history,
// then the client's ack of its newest tick, then acks to the server.
net_sim_deliver :: proc(s: ^Net_Sim) {
	for net_link_take(&s.link, true, &s.pkt) {
		if godot.net_client_apply(&s.client, s.pkt[:]) != .None { continue }
		if net_history_match(&s.hist, s.client.newest, &s.cw) { s.matched += 1 } else { s.bad += 1 }
	}
	if s.client.newest != 0 {
		ack: [godot.NET_ACK_BYTES]u8
		godot.net_client_ack(&s.client, &ack)
		net_link_send(&s.link, ack[:], false, false)
	}
	for net_link_take(&s.link, false, &s.pkt) {
		godot.net_server_ack(&s.server, &s.peer, s.pkt[:])
	}
}

net_sim_tick :: proc(s: ^Net_Sim, n, moving: int) {
	net_world_step(&s.sw, &s.world, n, moving)
	if !godot.net_server_capture(&s.server) {
		s.bad += 1
		return
	}
	net_history_record(&s.hist, s.server.tick, &s.sw)
	if s.joined {
		full := godot.net_server_encode(&s.server, &s.peer, &s.pkt)
		net_link_send(&s.link, s.pkt[:], full, true)
	}
	s.link.now += 1
	net_sim_deliver(s)
}

// Turns loss off and runs `ticks` more ticks and then drains the link: the client must end on the
// server's newest tick.
net_sim_converged :: proc(s: ^Net_Sim, ticks, n, moving: int) -> bool {
	s.link.loss = 0
	s.link.drop = false
	for _ in 0 ..< ticks { net_sim_tick(s, n, moving) }
	for _ in 0 ..< 4 {
		s.link.now += 1
		net_sim_deliver(s)
	}
	return s.client.newest == s.server.tick && net_history_match(&s.hist, s.client.newest, &s.cw)
}

// What a sim case reports: a line for the verdict, and whether it held.
net_case_line :: proc(name: string, s: ^Net_Sim, ok: bool) -> string {
	c, v := s.client.counts, s.server.counts
	return fmt.tprintf("%s %s (ticks %d, fulls %d, deltas %d, applied %d, matched %d, stale %d, no baseline %d, bad acks %d, bytes %d)",
		name, "ok" if ok else "FAIL", v.captured, v.fulls, v.deltas, c.applied, s.matched, c.stale, c.no_baseline, v.bad_acks, v.bytes_out)
}

net_case_lossless :: proc() -> (string, bool) {
	s: Net_Sim
	defer net_sim_destroy(&s)
	if !net_sim_init(&s, 1) { return "lossless: schema refused", false }
	for _ in 0 ..< 200 { net_sim_tick(&s, 256, 10) }
	c := s.client.counts
	ok := s.bad == 0 && c.applied == 200 && s.matched == 200 && s.server.counts.fulls == 1 &&
		c.stale + c.no_baseline + c.malformed == 0 && s.server.counts.bad_acks == 0 && net_sim_converged(&s, 1, 256, 10)
	return net_case_line("lossless", &s, ok), ok
}

// The entity count grows, shrinks, empties and grows again, at 20% loss with reordering: some
// packets must arrive stale.
net_case_resize :: proc() -> (string, bool) {
	s: Net_Sim
	defer net_sim_destroy(&s)
	if !net_sim_init(&s, 2) { return "resize: schema refused", false }
	s.link.loss = 20
	s.link.jitter = true
	sizes := [?]int{64, 100, 40, 0, 80, 300, 7}
	grew, shrank: int
	for n in sizes {
		for _ in 0 ..< 30 {
			before := len(s.cw.pos)
			net_sim_tick(&s, n, 10)
			if len(s.cw.pos) > before { grew += 1 }
			if len(s.cw.pos) < before { shrank += 1 }
		}
	}
	ok := s.bad == 0 && grew >= 3 && shrank >= 3 && s.client.counts.stale > 0 && s.client.counts.malformed == 0 && net_sim_converged(&s, 10, 7, 10)
	return net_case_line(fmt.tprintf("resize (grew %d, shrank %d)", grew, shrank), &s, ok), ok
}

// A client that joins at tick 100 over a 50%-loss link, 512 entities. Its first full snapshot, 9
// fragments, goes reliable and lands within a few retransmits; deltas go unreliable and arrive only
// when all their fragments do. It must join soon, apply every packet that lands exactly, and end
// converged once the loss stops.
net_case_late_joiner :: proc() -> (string, bool) {
	s: Net_Sim
	defer net_sim_destroy(&s)
	if !net_sim_init(&s, 3) { return "late joiner: schema refused", false }
	s.link.loss = 50
	s.link.jitter = true
	joined_at := 0
	for t in 0 ..< 400 {
		s.joined = t >= 100
		net_sim_tick(&s, 512, 10)
		if joined_at == 0 && s.client.newest != 0 { joined_at = t }
	}
	lossy := s.client.counts.applied
	ok := s.bad == 0 && joined_at != 0 && joined_at - 100 <= 10 && s.client.counts.malformed == 0 &&
		net_sim_converged(&s, 10, 512, 10)
	return net_case_line(fmt.tprintf("late joiner (joined %d ticks after, applied %d of 300 at 50%% loss)", joined_at - 100, lossy), &s, ok), ok
}

// The server takes an ack of a tick the client never got. Its deltas then need a baseline the client
// lacks, and the client, still acking its real newest tick, brings the server back to it. An ack of
// a tick past the server's, or of another schema, is refused.
net_case_bad_ack :: proc() -> (string, bool) {
	s: Net_Sim
	defer net_sim_destroy(&s)
	if !net_sim_init(&s, 4) { return "bad ack: schema refused", false }
	for _ in 0 ..< 20 { net_sim_tick(&s, 64, 10) }
	s.link.drop = true
	for _ in 0 ..< 3 { net_sim_tick(&s, 64, 10) }
	s.link.drop = false
	ack: [godot.NET_ACK_BYTES]u8
	godot.net_client_ack(&s.client, &ack)
	real := s.client.newest
	endian.put_u32(ack[4:], .Little, s.server.tick)
	took := godot.net_server_ack(&s.server, &s.peer, ack[:]) && s.peer.baseline == s.server.tick && s.server.tick != real
	endian.put_u32(ack[4:], .Little, s.server.tick + 5)
	future := !godot.net_server_ack(&s.server, &s.peer, ack[:])
	endian.put_u32(ack[4:], .Little, real)
	endian.put_u32(ack[8:], .Little, s.sw.schema.hash + 1)
	other := !godot.net_server_ack(&s.server, &s.peer, ack[:])
	for _ in 0 ..< 10 { net_sim_tick(&s, 64, 10) }
	ok := s.bad == 0 && took && future && other && s.server.counts.bad_acks == 2 && s.client.counts.no_baseline > 0 &&
		net_sim_converged(&s, 1, 64, 10)
	return net_case_line("bad ack", &s, ok), ok
}

// One fuzz target: a packet, and the full snapshot (by tick) the client applies first, 0 for none.
Net_Fuzz_Packet :: struct {
	base: u32,
	tick: u32,
	data: []u8,
}

// Whether every Net_Unit in `w` passes its pod checks, and the columns agree on the count.
net_world_sound :: proc(w: ^Net_World) -> bool {
	if len(w.pos) != len(w.units) { return false }
	for &u in w.units {
		b := (^[8]u8)(&u)^
		if b[4] != 0 && b[4] != 2 && b[4] != 3 { return false }
		if b[5] > 1 || b[6] != 0 || b[7] != 0 { return false }
	}
	return true
}

// Rewrites `buf` (a copy of a valid packet) in one of eight ways; 0 leaves it valid.
net_mutate :: proc(r: ^Net_Lcg, buf: ^[dynamic]u8) -> (how: int) {
	how = net_below(r, 8)
	switch how {
	case 1:
		for _ in 0 ..= net_below(r, 4) {
			buf[net_below(r, len(buf))] ~= u8(1 + net_below(r, 255))
		}
	case 2:
		resize(buf, net_below(r, len(buf)))
	case 3:
		for _ in 0 ..= net_below(r, 16) { append(buf, u8(net_next(r))) }
	case 4:
		offs := [?]int{0, 2, 3, 4, 8, 12, 16, 20, 22}
		at := offs[net_below(r, len(offs))]
		w32, _ := endian.get_u32(buf[at:], .Little)
		w16, _ := endian.get_u16(buf[at:], .Little)
		old := u32(w16) if at == 0 || at >= 20 else w32
		values := [?]u32{0, 1, max(u32), old + 1, old - 1, net_next(r)}
		v := values[net_below(r, len(values))]
		switch at {
		case 2, 3: buf[at] = u8(v)
		case 0, 20, 22: endian.put_u16(buf[at:], .Little, u16(v))
		case: endian.put_u32(buf[at:], .Little, v)
		}
	case 5:
		keep := godot.NET_HEADER_BYTES if net_below(r, 2) == 0 else 0
		resize(buf, keep + net_below(r, 64))
		for i in keep ..< len(buf) { buf[i] = u8(net_next(r)) }
	case 6:
		// A bit of the first column's index and mask, or of the header when there is no column.
		start := godot.NET_HEADER_BYTES if len(buf) > godot.NET_HEADER_BYTES else 0
		end := min(len(buf), godot.NET_HEADER_BYTES + 40)
		buf[start + net_below(r, end - start)] ~= u8(1) << uint(net_below(r, 8))
	case 7:
		i, j := net_below(r, len(buf)), net_below(r, len(buf))
		buf[i], buf[j] = buf[j], buf[i]
	}
	return
}

NET_FUZZ_CASES :: 100_000

// Mutated packets against a client on a small world: a refused packet must leave the client as it
// was, an applied one must leave sound columns, and an unmutated one must apply to the server's
// world of its tick. The client is reset after every case.
net_case_fuzz :: proc() -> (string, bool) {
	s: Net_Sim
	defer net_sim_destroy(&s)
	if !net_sim_init(&s, 5) { return "fuzz: schema refused", false }
	s.joined = false
	pool: [dynamic]Net_Fuzz_Packet
	defer {
		for p in pool { delete(p.data) }
		delete(pool)
	}
	fulls: [64][]u8
	defer for f in fulls { delete(f) }
	sizes := [?]int{8, 12, 5, 0, 9}
	for t in 1 ..= 50 {
		net_sim_tick(&s, sizes[(t - 1) / 10], 30)
		tick := s.server.tick
		peer: godot.Net_Peer
		godot.net_server_encode(&s.server, &peer, &s.pkt)
		fulls[tick] = slice.clone(s.pkt[:])
		append(&pool, Net_Fuzz_Packet{tick = tick, data = slice.clone(s.pkt[:])})
		for back in 1 ..= 6 {
			b := int(tick) - back * 3
			if b < 1 { break }
			peer = {baseline = u32(b)}
			if godot.net_server_encode(&s.server, &peer, &s.pkt) { continue }
			append(&pool, Net_Fuzz_Packet{base = u32(b), tick = tick, data = slice.clone(s.pkt[:])})
		}
	}
	buf: [dynamic]u8
	was_pos: [dynamic]godot.Vector3
	was_units: [dynamic]Net_Unit
	defer {
		delete(buf)
		delete(was_pos)
		delete(was_units)
	}
	rng := Net_Lcg{55}
	refused, applied, valid, bad: int
	start := time.tick_now()
	for _ in 0 ..< NET_FUZZ_CASES {
		godot.net_client_destroy(&s.client)
		s.client = {schema = &s.cw.schema}
		clear(&s.cw.pos)
		clear(&s.cw.units)
		p := pool[net_below(&rng, len(pool))]
		if p.base != 0 && godot.net_client_apply(&s.client, fulls[p.base]) != .None { bad += 1 }
		newest := s.client.newest
		resize(&was_pos, len(s.cw.pos))
		resize(&was_units, len(s.cw.units))
		copy(was_pos[:], s.cw.pos[:])
		copy(was_units[:], s.cw.units[:])
		resize(&buf, len(p.data))
		copy(buf[:], p.data)
		how := net_mutate(&rng, &buf)
		if godot.net_client_apply(&s.client, buf[:]) != .None {
			refused += 1
			same := s.client.newest == newest && len(s.cw.pos) == len(was_pos) && len(s.cw.units) == len(was_units) &&
				mem.compare(mem.slice_to_bytes(s.cw.pos[:]), mem.slice_to_bytes(was_pos[:])) == 0 &&
				mem.compare(mem.slice_to_bytes(s.cw.units[:]), mem.slice_to_bytes(was_units[:])) == 0
			if !same || how == 0 { bad += 1 }
			continue
		}
		applied += 1
		if !net_world_sound(&s.cw) { bad += 1 }
		if how == 0 {
			valid += 1
			if !net_history_match(&s.hist, p.tick, &s.cw) { bad += 1 }
		}
		if godot.net_client_apply(&s.client, buf[:]) != .Stale { bad += 1 }
	}
	ms := time.duration_milliseconds(time.tick_since(start))
	ok := bad == 0 && valid > 0 && refused > 0
	return fmt.tprintf("fuzz %s (%d cases over %d packets in %.0f ms: applied %d, unmutated %d, refused %d)",
		"ok" if ok else "FAIL", NET_FUZZ_CASES, len(pool), ms, applied, valid, refused), ok
}

ENET_EVENT_CONNECT :: 1
ENET_EVENT_RECEIVE :: 3

// One ENetConnection.service event: its type, peer, and for a receive the packet's bytes in `out`.
// `engine` gains the time spent in the engine: service, the Array, get_packet and the copy.
net_service :: proc(conn: godot.ENetConnection, timeout: i64, out: ^[dynamic]u8, engine: ^time.Duration) -> (kind: i64, peer: godot.ENetPacketPeer) {
	start := time.tick_now()
	defer engine^ += time.tick_since(start)
	ev := ENetConnection.service(conn, timeout)
	defer Array.destroy(&ev)
	kind = godot.from_variant(i64, godot.array_at(&ev, 0))
	if kind <= 0 { return }
	peer = godot.from_variant(godot.ENetPacketPeer, godot.array_at(&ev, 1))
	if kind == ENET_EVENT_RECEIVE {
		pba := godot.packet_peer_get_packet(godot.PacketPeer(peer))
		defer godot.packed_byte_array_destroy(&pba)
		bytes := godot.packed_read_byte(&pba)
		resize(out, len(bytes))
		copy(out[:], bytes)
	}
	return
}

// A server and a client ENetConnection on 127.0.0.1: 120 ticks of 256 entities, 10% moving, each
// sent, applied, and acked over real UDP. Reports the engine's share of the client's receive time
// (service, its event Array, get_packet) against net_client_apply's.
net_case_enet :: proc() -> (string, bool) {
	s: Net_Sim
	defer net_sim_destroy(&s)
	if !net_sim_init(&s, 6) { return "enet: schema refused", false }
	srv := godot.construct(godot.ENetConnection)
	cli := godot.construct(godot.ENetConnection)
	defer {
		ENetConnection.destroy(srv)
		ENetConnection.destroy(cli)
		godot.release(srv)
		godot.release(cli)
	}
	cpeer: godot.ENetPacketPeer
	// connect_to_host returns the peer with a reference the caller holds.
	defer if cpeer != nil { godot.release(cpeer) }
	if ENetConnection.create_host_bound(srv, godot.intern_text("127.0.0.1"), 0, 4, godot.NET_CHANNELS, 0, 0) != .OK ||
	   ENetConnection.create_host(cli, 1, godot.NET_CHANNELS, 0, 0) != .OK {
		return "enet: host refused", false
	}
	port := ENetConnection.get_local_port(srv)
	cpeer = ENetConnection.connect_to_host(cli, godot.intern_text("127.0.0.1"), port, godot.NET_CHANNELS, 0)
	if cpeer == nil { return "enet: connect refused", false }
	engine, apply, server_engine: time.Duration
	speer: godot.ENetPacketPeer
	connected := false
	for _ in 0 ..< 500 {
		if k, p := net_service(srv, 1, &s.pkt, &server_engine); k == ENET_EVENT_CONNECT { speer = p }
		if k, _ := net_service(cli, 1, &s.pkt, &engine); k == ENET_EVENT_CONNECT { connected = true }
		if speer != nil && connected { break }
	}
	if speer == nil || !connected { return "enet: no connection in 500 ms", false }
	engine = 0
	server_engine = 0
	TICKS :: 120
	events := 0
	for _ in 0 ..< TICKS {
		net_world_step(&s.sw, &s.world, 256, 10)
		if !godot.net_server_capture(&s.server) { s.bad += 1 }
		net_history_record(&s.hist, s.server.tick, &s.sw)
		full := godot.net_server_encode(&s.server, &s.peer, &s.pkt)
		if godot.net_send(speer, s.pkt[:], full) != .OK { s.bad += 1 }
		ENetConnection.flush(srv)
		// Wait up to 50 ms for this tick's packet, then drain what else came.
		for wait := 0; wait < 50 && s.client.newest != s.server.tick; wait += 1 {
			for {
				k, _ := net_service(cli, 1 if wait > 0 else 0, &s.pkt, &engine)
				if k <= 0 { break }
				if k != ENET_EVENT_RECEIVE { continue }
				events += 1
				start := time.tick_now()
				r := godot.net_client_apply(&s.client, s.pkt[:])
				apply += time.tick_since(start)
				if r != .None { continue }
				if net_history_match(&s.hist, s.client.newest, &s.cw) { s.matched += 1 } else { s.bad += 1 }
			}
		}
		ack: [godot.NET_ACK_BYTES]u8
		godot.net_client_ack(&s.client, &ack)
		if godot.net_send(cpeer, ack[:], false) != .OK { s.bad += 1 }
		ENetConnection.flush(cli)
		for {
			k, _ := net_service(srv, 0, &s.pkt, &server_engine)
			if k <= 0 { break }
			if k == ENET_EVENT_RECEIVE { godot.net_server_ack(&s.server, &s.peer, s.pkt[:]) }
		}
	}
	c := s.client.counts
	share := 100 * f64(engine) / max(f64(engine + apply), 1)
	ok := s.bad == 0 && s.client.newest == s.server.tick && s.matched >= TICKS * 9 / 10 && c.malformed == 0 &&
		s.server.counts.bad_acks == 0 && s.server.counts.acks > 0
	return fmt.tprintf("enet %s (ticks %d, fulls %d, deltas %d, applied %d, matched %d, stale %d, no baseline %d, acks %d, bytes %d; client receive: engine %.1f%% over %d events, %.1f us each, apply %.1f us each)",
		"ok" if ok else "FAIL", TICKS, s.server.counts.fulls, s.server.counts.deltas, c.applied, s.matched, c.stale, c.no_baseline,
		s.server.counts.acks, s.server.counts.bytes_out, share, events,
		time.duration_microseconds(engine) / f64(max(events, 1)), time.duration_microseconds(apply) / f64(max(events, 1))), ok
}

// Runs every netsync case: "PASS" and a line per case, or "FAIL" and the same lines.
bag_netsync_check :: proc(self: ^Bag) -> godot.String {
	cases := [?]proc() -> (string, bool){net_case_lossless, net_case_resize, net_case_late_joiner, net_case_bad_ack, net_case_fuzz, net_case_enet}
	b := strings.builder_make(context.temp_allocator)
	all := true
	for run in cases {
		line, ok := run()
		all &&= ok
		strings.write_string(&b, "\n  ")
		strings.write_string(&b, line)
	}
	return godot.string_of(fmt.tprintf("%s%s", "PASS" if all else "FAIL", strings.to_string(b)))
}
