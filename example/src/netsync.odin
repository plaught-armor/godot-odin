// Tests for godot/Netsync over package wire: a server and a client Endpoint on wire's in-process
// Ring backend, with its conditioner losing, duplicating and reordering datagrams; entity count
// growth and shrink; a late joiner at 50% loss; a 100k-case fuzz of mutated packets against the
// checks the client takes from its Pods; and real UDP on 127.0.0.1 in both security modes.
// wire's own tests cover its transport, handshake, channels and snapshot cases, bad acks among
// them. Bag.netsync_check runs these.
package example

import "core:fmt"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:time"
import "../../godot"
import "../../godot/Netsync"
import wire "wire:."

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
	cols:   [2]Netsync.Pod_Column,
	schema: Netsync.Schema,
}

net_world_init :: proc(w: ^Net_World) -> bool {
	w.cols = {Netsync.column("pos", &w.pos, godot.pod_vector3), Netsync.column("unit", &w.units, net_unit_pod)}
	return Netsync.schema_init(&w.schema, w.cols[:])
}

net_world_destroy :: proc(w: ^Net_World) {
	delete(w.pos)
	delete(w.units)
	Netsync.schema_destroy(&w.schema)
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

net_same :: proc(a, b: []$T) -> bool {
	return len(a) == len(b) && mem.compare(slice.to_bytes(a), slice.to_bytes(b)) == 0
}

// Whether `w` holds exactly the server world of `tick`, byte for byte.
net_history_match :: proc(h: ^Net_History, tick: u32, w: ^Net_World) -> bool {
	i := tick % NET_HISTORY
	return h.tick[i] == tick && net_same(h.pos[i][:], w.pos[:]) && net_same(h.units[i][:], w.units[:])
}

net_history_destroy :: proc(h: ^Net_History) {
	for i in 0 ..< NET_HISTORY {
		delete(h.pos[i])
		delete(h.units[i])
	}
}

NET_MAX_ENTITIES :: 1024
NET_TICK_NS :: 16_666_667
NET_BUILD :: u64(0x6e657473796e6331) // "netsync1"

Net_Opened :: enum u8 {
	Worlds,
	Sides,
	Link,
	Server,
	Client,
}

// A server and a client Endpoint, each with its Netsync side and world. Allocate it with new: the
// endpoints and the schemas must not move once net_sim_open ran.
Net_Sim :: struct {
	sw, cw:    Net_World,
	server:    Netsync.Server,
	client:    Netsync.Client,
	se, ce:    wire.Endpoint,
	link:      wire.Ring_Link,
	udp:       bool,
	hist:      Net_History,
	world:     Net_Lcg,
	now:       i64,
	connected: bool, // the client's Connected event came
	matched:   int, // applied snapshots equal to the server's world of their tick
	bad:       int,
	apply:     time.Duration, // the client's time in Netsync.client_event
	opened:    bit_set[Net_Opened],
}

net_server_events :: proc(user: rawptr, e: ^wire.Endpoint, ev: wire.Event) {
	s := (^Net_Sim)(user)
	Netsync.server_event(&s.server, ev)
}

net_client_events :: proc(user: rawptr, e: ^wire.Endpoint, ev: wire.Event) {
	s := (^Net_Sim)(user)
	if ev.kind == .Connected { s.connected = true }
	start := time.tick_now()
	_, applied := Netsync.client_event(&s.client, e, ev, s.now)
	s.apply += time.tick_since(start)
	if !applied { return }
	if net_history_match(&s.hist, s.client.snap.newest, &s.cw) { s.matched += 1 } else { s.bad += 1 }
}

// Opens both sides; the client does not connect yet. loss and dup are per mille, on both ends of
// the Ring link; reorder adds up to 3 ticks of jitter that reorders datagrams. udp: real sockets
// on 127.0.0.1 and no conditioner.
net_sim_open :: proc(s: ^Net_Sim, seed: u64, security: wire.Security, loss, dup: int, reorder: bool, udp := false) -> bool {
	s.world = {seed ~ 0x9e3779b97f4a7c15}
	s.now = 1_000_000_000
	s.udp = udp
	s.opened += {.Worlds}
	(net_world_init(&s.sw) && net_world_init(&s.cw)) or_return
	s.opened += {.Sides}
	Netsync.server_init(&s.server, &s.sw.schema, NET_MAX_ENTITIES, 4) or_return
	Netsync.client_init(&s.client, &s.cw.schema, NET_MAX_ENTITIES) or_return
	kp, ok := wire.keypair_generate()
	ok or_return
	cfg := wire.Endpoint_Config {
		security   = security,
		build_hash = NET_BUILD,
		channels   = Netsync.CHANNELS[:],
		max_conns  = 4,
		user       = s,
	}
	cfg.transport.log = Netsync.engine_log
	scfg, ccfg := cfg, cfg
	scfg.role, scfg.keypair, scfg.on_event = .Server, kp, net_server_events
	ccfg.role, ccfg.server_public, ccfg.on_event = .Client, kp.public, net_client_events
	if udp {
		scfg.transport.backend, ccfg.transport.backend = .Udp, .Udp
		scfg.transport.bind, ccfg.transport.bind = wire.addr4(127, 0, 0, 1, 0), wire.addr4(127, 0, 0, 1, 0)
	} else {
		wire.ring_link_init(&s.link, 1024, wire.MTU_DEFAULT, context.allocator) or_return
		s.opened += {.Link}
		cond := wire.Conditioner_Config {
			enabled       = true,
			loss_permille = loss,
			dup_permille  = dup,
			jitter_ns     = 3 * NET_TICK_NS if reorder else 0,
			seed          = seed,
		}
		scfg.transport.backend, scfg.transport.link, scfg.transport.side, scfg.transport.cond = .Ring, &s.link, 0, cond
		cond.seed = seed ~ 0xabcdef
		ccfg.transport.backend, ccfg.transport.link, ccfg.transport.side, ccfg.transport.cond = .Ring, &s.link, 1, cond
	}
	wire.endpoint_open(&s.se, scfg, context.allocator) or_return
	s.opened += {.Server}
	wire.endpoint_open(&s.ce, ccfg, context.allocator) or_return
	s.opened += {.Client}
	return true
}

net_sim_close :: proc(s: ^Net_Sim) {
	if .Client in s.opened { wire.endpoint_close(&s.ce, s.now) }
	if .Server in s.opened { wire.endpoint_close(&s.se, s.now) }
	if .Link in s.opened { wire.ring_link_destroy(&s.link, context.allocator) }
	if .Sides in s.opened {
		Netsync.server_destroy(&s.server)
		Netsync.client_destroy(&s.client)
	}
	if .Worlds in s.opened {
		net_world_destroy(&s.cw)
		net_world_destroy(&s.sw)
	}
	net_history_destroy(&s.hist)
}

net_sim_connect :: proc(s: ^Net_Sim) -> bool {
	to := wire.addr4(127, 0, 0, 1, wire.transport_local(&s.se.t).port) if s.udp else wire.Addr{}
	return wire.endpoint_connect(&s.ce, to, nil, s.now)
}

// Both sides poll and flush, client first, at s.now.
net_sim_pump :: proc(s: ^Net_Sim) {
	wire.endpoint_poll(&s.ce, s.now)
	wire.endpoint_flush(&s.ce, s.now)
	wire.endpoint_poll(&s.se, s.now)
	wire.endpoint_flush(&s.se, s.now)
}

// One server tick: the world steps, the server captures and sends, then both sides poll four
// times over the tick's time.
net_sim_tick :: proc(s: ^Net_Sim, n, moving: int) {
	net_world_step(&s.sw, &s.world, n, moving)
	if !Netsync.server_tick(&s.server, &s.se, s.now) {
		s.bad += 1
		return
	}
	net_history_record(&s.hist, s.server.snap.tick, &s.sw)
	wire.endpoint_flush(&s.se, s.now)
	for _ in 0 ..< 4 {
		s.now += NET_TICK_NS / 4
		net_sim_pump(s)
	}
}

// Turns loss off, runs `ticks` more ticks, and drains: the client must end on the server's newest
// tick.
net_sim_converged :: proc(s: ^Net_Sim, ticks, n, moving: int) -> bool {
	wire.conditioner_set_rates(&s.se.t, 0, 0)
	wire.conditioner_set_rates(&s.ce.t, 0, 0)
	for _ in 0 ..< ticks { net_sim_tick(s, n, moving) }
	for _ in 0 ..< 8 {
		s.now += NET_TICK_NS
		net_sim_pump(s)
	}
	return s.client.snap.newest == s.server.snap.tick && net_history_match(&s.hist, s.client.snap.newest, &s.cw)
}

// Ticks until the client's Connected event, at most `limit`.
net_sim_join :: proc(s: ^Net_Sim, n, moving, limit: int) -> (ticks: int, ok: bool) {
	net_sim_connect(s) or_return
	for t in 1 ..= limit {
		net_sim_tick(s, n, moving)
		if s.connected { return t, true }
	}
	return limit, false
}

// A sim case's line: its name, verdict and counters.
net_case_line :: proc(name: string, s: ^Net_Sim, ok: bool) -> (string, bool) {
	c, v := s.client.snap.stats, s.server.snap.stats
	line := fmt.tprintf(
		"%s %s (ticks %d, fulls %d, deltas %d, applied %d, matched %d, stale %d, no baseline %d, bad acks %d, snapshot bytes %d, wire bytes %d)",
		name,
		"ok" if ok else "FAIL",
		v.captured,
		v.fulls,
		v.deltas,
		c.applied,
		s.matched,
		c.stale,
		c.no_baseline,
		v.bad_acks,
		v.bytes_out,
		s.se.t.stats.tx_bytes + s.ce.t.stats.tx_bytes,
	)
	return line, ok
}

// No loss: one full snapshot, then a delta a tick, each applied and exact.
net_case_lossless :: proc() -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 1, .Encrypted, 0, 0, false) { return "lossless: open refused", false }
	joined, ok := net_sim_join(s, 256, 10, 20)
	if !ok { return "lossless: no connection", false }
	for _ in 0 ..< 200 { net_sim_tick(s, 256, 10) }
	c, v := s.client.snap.stats, s.server.snap.stats
	ok =
		s.bad == 0 &&
		c.applied >= 200 &&
		s.matched == c.applied &&
		v.fulls == 1 &&
		c.stale + c.malformed + c.no_baseline == 0 &&
		v.bad_acks == 0 &&
		s.server.dropped == 0 &&
		net_sim_converged(s, 1, 256, 10)
	return net_case_line(fmt.tprintf("lossless (connected after %d ticks)", joined), s, ok)
}

// The entity count grows, shrinks, empties and grows again, at 20% loss, 5% duplication and
// reordering: some packets must arrive stale.
net_case_resize :: proc() -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 2, .Encrypted, 200, 50, true) { return "resize: open refused", false }
	if _, ok := net_sim_join(s, 64, 10, 200); !ok { return "resize: no connection", false }
	sizes := [?]int{64, 100, 40, 0, 80, 300, 7}
	grew, shrank: int
	for n in sizes {
		for _ in 0 ..< 30 {
			before := len(s.cw.pos)
			net_sim_tick(s, n, 10)
			if len(s.cw.pos) > before { grew += 1 }
			if len(s.cw.pos) < before { shrank += 1 }
		}
	}
	c := s.client.snap.stats
	ok := s.bad == 0 && grew >= 3 && shrank >= 3 && c.stale > 0 && c.malformed == 0 && net_sim_converged(s, 10, 7, 10)
	return net_case_line(fmt.tprintf("resize (grew %d, shrank %d)", grew, shrank), s, ok)
}

// A client that joins at tick 100 over a 50%-loss link, 512 entities. The handshake runs with the
// loss off (four datagrams at 50% each rarely finish within HANDSHAKE_GIVE_UP_NS); the loss comes
// back the tick the client connects. Its first full snapshot goes reliable and lands within a few
// resends; a delta lands only when all its fragments do. It must sync soon after it connects,
// apply every packet exactly, and end converged once the loss stops.
net_case_late_joiner :: proc() -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 3, .Encrypted, 500, 0, false) { return "late joiner: open refused", false }
	for _ in 0 ..< 100 { net_sim_tick(s, 512, 10) }
	wire.conditioner_set_rates(&s.se.t, 0, 0)
	wire.conditioner_set_rates(&s.ce.t, 0, 0)
	joined, ok := net_sim_join(s, 512, 10, 60)
	if !ok { return "late joiner: no connection in 60 ticks", false }
	wire.conditioner_set_rates(&s.se.t, 500, 0)
	wire.conditioner_set_rates(&s.ce.t, 500, 0)
	synced := 0
	for t in 1 ..= 300 {
		net_sim_tick(s, 512, 10)
		if synced == 0 && s.client.snap.newest != 0 { synced = t }
	}
	lossy := s.client.snap.stats.applied
	ok = s.bad == 0 && synced != 0 && synced <= 60 && s.client.snap.stats.malformed == 0 && net_sim_converged(s, 10, 512, 10)
	name := fmt.tprintf("late joiner (connected after %d ticks, synced %d after, applied %d of 300 at 50%% loss)", joined, synced, lossy)
	return net_case_line(name, s, ok)
}

// One fuzz seed: a packet for `tick`, and the tick of the full snapshot the client applies
// before it, 0 for none.
Net_Fuzz_Packet :: struct {
	base: u32,
	tick: u32,
	data: []u8,
}

// Whether every Net_Unit in `w` passes the Pod's checks, and the columns agree on the count.
net_world_sound :: proc(w: ^Net_World) -> bool {
	if len(w.pos) != len(w.units) { return false }
	for &u in w.units {
		b := (^[8]u8)(&u)^
		if b[4] != 0 && b[4] != 2 && b[4] != 3 { return false }
		if b[5] > 1 || b[6] != 0 || b[7] != 0 { return false }
	}
	return true
}

// Rewrites `buf`, a copy of a valid packet, in one of eight ways; 0 leaves it valid.
net_mutate :: proc(r: ^Net_Lcg, buf: ^[dynamic]u8) -> (how: int) {
	how = net_below(r, 8)
	switch how {
	case 1:
		for _ in 0 ..= net_below(r, 4) { buf[net_below(r, len(buf))] ~= u8(1 + net_below(r, 255)) }
	case 2:
		resize(buf, net_below(r, len(buf)))
	case 3:
		for _ in 0 ..= net_below(r, 16) { append(buf, u8(net_next(r))) }
	case 4:
		// A header or first-column word set to an edge value.
		offs := [?]int{0, 2, 3, 4, 8, 12, 16, 20, 22, 24, 26, 28}
		widths := [?]int{1, 2, 4}
		at, width := offs[net_below(r, len(offs))], widths[net_below(r, len(widths))]
		if at + width > len(buf) {
			buf[0] ~= 1
			return
		}
		old: u32
		for i in 0 ..< width { old |= u32(buf[at + i]) << uint(8 * i) }
		values := [?]u32{0, 1, max(u32), old + 1, old - 1, net_next(r)}
		v := values[net_below(r, len(values))]
		for i in 0 ..< width { buf[at + i] = u8(v >> uint(8 * i)) }
	case 5:
		keep := wire.SNAP_HEADER if net_below(r, 2) == 0 else 0
		resize(buf, keep + net_below(r, 64))
		for i in keep ..< len(buf) { buf[i] = u8(net_next(r)) }
	case 6:
		// One bit of the first column's index, mask or elements.
		start := min(wire.SNAP_HEADER, len(buf) - 1)
		end := min(len(buf), wire.SNAP_HEADER + 40)
		buf[start + net_below(r, end - start)] ~= u8(1) << uint(net_below(r, 8))
	case 7:
		i, j := net_below(r, len(buf)), net_below(r, len(buf))
		if buf[i] == buf[j] {
			buf[i] ~= 0x80
		} else {
			buf[i], buf[j] = buf[j], buf[i]
		}
	}
	return
}

NET_FUZZ_CASES :: 100_000
NET_FUZZ_ENTITIES :: 16

// Mutated packets against a client on the Netsync schema of a small world: a refused packet must
// leave the client as it was, an applied one must leave columns that pass the Pod's checks, and
// an unmutated one must apply to the server's world of its tick. The client starts empty every
// case.
net_case_fuzz :: proc() -> (string, bool) {
	sw, cw: Net_World
	defer net_world_destroy(&sw)
	defer net_world_destroy(&cw)
	if !net_world_init(&sw) || !net_world_init(&cw) { return "fuzz: schema refused", false }
	server: wire.Snap_Server
	defer wire.snap_server_destroy(&server)
	if !wire.snap_server_init(&server, &sw.schema.sch, NET_FUZZ_ENTITIES, context.allocator, Netsync.engine_log) {
		return "fuzz: server refused", false
	}
	client: wire.Snap_Client
	defer wire.snap_client_destroy(&client)
	if !wire.snap_client_init(&client, &cw.schema.sch, NET_FUZZ_ENTITIES, context.allocator, Netsync.engine_log) {
		return "fuzz: client refused", false
	}
	hist: Net_History
	defer net_history_destroy(&hist)
	pool: [dynamic]Net_Fuzz_Packet
	fulls: [32][]u8
	defer {
		for p in pool { delete(p.data) }
		delete(pool)
		for f in fulls { delete(f) }
	}
	world := Net_Lcg{5}
	sizes := [?]int{8, 12, 5, 0, 9}
	for t in 1 ..= 30 {
		net_world_step(&sw, &world, sizes[(t - 1) / 6], 30)
		wire.snap_server_capture(&server)
		tick := server.tick
		net_history_record(&hist, tick, &sw)
		peer: wire.Snap_Peer
		pkt, _ := wire.snap_server_encode(&server, &peer)
		fulls[tick] = slice.clone(pkt)
		append(&pool, Net_Fuzz_Packet{tick = tick, data = slice.clone(pkt)})
		for back in 1 ..= 6 {
			b := int(tick) - back * 3
			if b < 1 { break }
			peer = {baseline = u32(b)}
			delta, full := wire.snap_server_encode(&server, &peer)
			if full { continue }
			append(&pool, Net_Fuzz_Packet{base = u32(b), tick = tick, data = slice.clone(delta)})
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
		for &r in client.ring { r.tick = 0 }
		client.newest = 0
		clear(&cw.pos)
		clear(&cw.units)
		p := pool[net_below(&rng, len(pool))]
		if p.base != 0 && wire.snap_client_apply(&client, fulls[p.base]) != .None { bad += 1 }
		newest := client.newest
		resize(&was_pos, len(cw.pos))
		resize(&was_units, len(cw.units))
		copy(was_pos[:], cw.pos[:])
		copy(was_units[:], cw.units[:])
		resize(&buf, len(p.data))
		copy(buf[:], p.data)
		how := net_mutate(&rng, &buf)
		if wire.snap_client_apply(&client, buf[:]) != .None {
			refused += 1
			same := client.newest == newest && net_same(cw.pos[:], was_pos[:]) && net_same(cw.units[:], was_units[:])
			if !same || how == 0 { bad += 1 }
			continue
		}
		applied += 1
		if !net_world_sound(&cw) { bad += 1 }
		if how == 0 {
			valid += 1
			if !net_history_match(&hist, p.tick, &cw) { bad += 1 }
		}
		if wire.snap_client_apply(&client, buf[:]) != .Stale { bad += 1 }
	}
	ms := time.duration_milliseconds(time.tick_since(start))
	ok := bad == 0 && valid > 0 && refused > 0
	line := fmt.tprintf(
		"fuzz %s (%d cases over %d packets in %.0f ms: applied %d, unmutated %d, refused %d, wrong %d)",
		"ok" if ok else "FAIL",
		NET_FUZZ_CASES,
		len(pool),
		ms,
		applied,
		valid,
		refused,
		bad,
	)
	return line, ok
}

NET_UDP_TICKS :: 120

// A server and a client Endpoint on 127.0.0.1 UDP: NET_UDP_TICKS ticks of 256 entities, 10%
// moving, each sent, applied and acked over real sockets. Reports wire bytes per tick, the
// client's receive time per tick, and the share of it in Netsync.client_event (check, apply,
// ack) against the rest of the endpoint's poll (syscalls, decryption, channels).
net_case_udp :: proc(security: wire.Security) -> (string, bool) {
	name := "udp encrypted" if security == .Encrypted else "udp plaintext"
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 6, security, 0, 0, false, udp = true) { return fmt.tprintf("%s: open refused", name), false }
	s.now = time.tick_now()._nsec
	if !net_sim_connect(s) { return fmt.tprintf("%s: connect refused", name), false }
	for _ in 0 ..< 500 {
		s.now = time.tick_now()._nsec
		net_sim_pump(s)
		if s.connected && s.server.is_live[0] { break }
		time.sleep(time.Millisecond)
	}
	if !s.connected { return fmt.tprintf("%s: no connection in 500 ms", name), false }
	bytes0 := s.se.t.stats.tx_bytes + s.ce.t.stats.tx_bytes
	s.apply = 0
	poll: time.Duration
	for _ in 0 ..< NET_UDP_TICKS {
		s.now = time.tick_now()._nsec
		net_world_step(&s.sw, &s.world, 256, 10)
		if !Netsync.server_tick(&s.server, &s.se, s.now) { s.bad += 1 }
		net_history_record(&s.hist, s.server.snap.tick, &s.sw)
		wire.endpoint_flush(&s.se, s.now)
		for spin := 0; spin < 100_000 && s.client.snap.newest != s.server.snap.tick; spin += 1 {
			start := time.tick_now()
			s.now = start._nsec
			wire.endpoint_poll(&s.ce, s.now)
			poll += time.tick_since(start)
		}
		wire.endpoint_flush(&s.ce, s.now)
		wire.endpoint_poll(&s.se, s.now)
	}
	// The acks of the last ticks.
	for _ in 0 ..< 20 {
		if s.server.snap.stats.acks >= NET_UDP_TICKS { break }
		time.sleep(100 * time.Microsecond)
		s.now = time.tick_now()._nsec
		wire.endpoint_poll(&s.se, s.now)
	}
	c, v := s.client.snap.stats, s.server.snap.stats
	bytes := s.se.t.stats.tx_bytes + s.ce.t.stats.tx_bytes - bytes0
	share := 100 * f64(s.apply) / max(f64(poll), 1)
	ok :=
		s.bad == 0 &&
		s.client.snap.newest == s.server.snap.tick &&
		s.matched >= NET_UDP_TICKS &&
		c.malformed == 0 &&
		v.bad_acks == 0 &&
		v.acks > 0 &&
		s.server.dropped == 0
	line := fmt.tprintf(
		"%s %s (ticks %d, fulls %d, deltas %d, applied %d, matched %d, acks %d, %d wire bytes per tick; client receive %.1f us per tick, %.0f%% of it in Netsync)",
		name,
		"ok" if ok else "FAIL",
		NET_UDP_TICKS,
		v.fulls,
		v.deltas,
		c.applied,
		s.matched,
		v.acks,
		bytes / NET_UDP_TICKS,
		time.duration_microseconds(poll) / NET_UDP_TICKS,
		share,
	)
	return line, ok
}

net_case_udp_encrypted :: proc() -> (string, bool) { return net_case_udp(.Encrypted) }
net_case_udp_plaintext :: proc() -> (string, bool) { return net_case_udp(.Plaintext) }

// Runs every netsync case: "PASS" and a line per case, or "FAIL" and the same lines.
bag_netsync_check :: proc(self: ^Bag) -> godot.String {
	cases := [?]proc() -> (string, bool) {
		net_case_lossless,
		net_case_resize,
		net_case_late_joiner,
		net_case_fuzz,
		net_case_udp_encrypted,
		net_case_udp_plaintext,
	}
	b := strings.builder_make(context.temp_allocator)
	all := true
	for run in cases {
		line, ok := run()
		all = all && ok
		strings.write_string(&b, "\n  ")
		strings.write_string(&b, line)
	}
	return godot.string_of(fmt.tprintf("%s%s", "PASS" if all else "FAIL", strings.to_string(b)))
}
