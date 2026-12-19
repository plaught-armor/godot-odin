package wire

import "core:fmt"
import "core:hash"
import "core:math/rand"
import "core:mem"
import "core:slice"
import "core:testing"
import "core:time"

@(private = "file")
Kind :: enum u16 {
	Idle = 0,
	Walk = 1,
	Dead = 7,
}

@(private = "file")
Flags :: struct {
	alive: bool,
	_:     [3]u8, // padding, checked zero
	team:  i32,
}

@(private = "file")
KIND_VALUES := []i64{0, 1, 7}

@(private = "file")
Sim :: struct {
	pos:    [dynamic][3]f32,
	kind:   [dynamic]Kind,
	flags:  [dynamic]Flags,
	checks: [2][]Elem_Check,
	cols:   [3]Column,
	schema: Schema,
}

@(private = "file")
kind_checks := [1]Elem_Check{{offset = 0, size = 2, kind = .Enum, values = nil}}
@(private = "file")
flag_checks := [2]Elem_Check{{offset = 0, size = 1, kind = .Bool}, {offset = 1, size = 3, kind = .Zero}}

@(private = "file")
sim_init :: proc(t: ^testing.T, s: ^Sim) {
	kind_checks[0].values = KIND_VALUES
	s.cols = {
		column("pos", "[3]f32", &s.pos),
		column("kind", "u16 enum", &s.kind, kind_checks[:]),
		column("flags", "bool,pad3,i32", &s.flags, flag_checks[:]),
	}
	testing.expect(t, schema_init(&s.schema, s.cols[:], context.allocator, test_log))
}

@(private = "file")
sim_destroy :: proc(s: ^Sim) {
	delete(s.pos)
	delete(s.kind)
	delete(s.flags)
	schema_destroy(&s.schema)
}

@(private = "file")
sim_resize :: proc(s: ^Sim, n: int, g: rand.Generator) {
	old := len(s.pos)
	resize(&s.pos, n)
	resize(&s.kind, n)
	resize(&s.flags, n)
	for i in old ..< n { sim_touch(s, i, g) }
}

@(private = "file")
sim_touch :: proc(s: ^Sim, i: int, g: rand.Generator) {
	s.pos[i] = {rand.float32(g), rand.float32(g), f32(i)}
	s.kind[i] = Kind(KIND_VALUES[rand.uint32(g) % 3])
	s.flags[i] = {alive = rand.uint32(g) & 1 == 0, team = i32(rand.uint32(g) % 4)}
}

// The client's columns hold the server's bytes.
@(private = "file")
sim_same :: proc(a, b: ^Sim) -> bool {
	return slice.equal(slice.to_bytes(a.pos[:]), slice.to_bytes(b.pos[:])) &&
	       slice.equal(slice.to_bytes(a.kind[:]), slice.to_bytes(b.kind[:])) &&
	       slice.equal(slice.to_bytes(a.flags[:]), slice.to_bytes(b.flags[:]))
}

@(private = "file")
sim_hash :: proc(s: ^Sim) -> u64 {
	h := hash.fnv64a(slice.to_bytes(s.pos[:]))
	h = hash.fnv64a(slice.to_bytes(s.kind[:]), h)
	return hash.fnv64a(slice.to_bytes(s.flags[:]), h) ~ u64(len(s.pos))
}

@(private = "file")
step :: proc(s: ^Sim, g: rand.Generator, max_n: int) {
	if rand.uint32(g) % 8 == 0 { sim_resize(s, int(rand.uint32(g)) % (max_n + 1), g) }
	if len(s.pos) == 0 { return }
	for _ in 0 ..< rand.uint32(g) % 6 { sim_touch(s, int(rand.uint32(g)) % len(s.pos), g) }
}

@(test)
snapshot_lossless :: proc(t: ^testing.T) {
	MAX :: 200
	r := rand.create(11)
	g := rand.default_random_generator(&r)
	srv, cli: Sim
	sim_init(t, &srv)
	sim_init(t, &cli)
	defer { sim_destroy(&srv); sim_destroy(&cli) }
	ss: Snap_Server
	sc: Snap_Client
	testing.expect(t, snap_server_init(&ss, &srv.schema, MAX, context.allocator, test_log))
	testing.expect(t, snap_client_init(&sc, &cli.schema, MAX, context.allocator, test_log))
	defer { snap_server_destroy(&ss); snap_client_destroy(&sc) }
	peer: Snap_Peer
	sim_resize(&srv, 50, g)
	applied, fulls := 0, 0
	for _ in 0 ..< 5000 {
		step(&srv, g, MAX)
		testing.expect(t, snap_server_capture(&ss))
		pkt, full := snap_server_encode(&ss, &peer)
		if full { fulls += 1 }
		if rand.uint32(g) % 10 < 3 { continue } // packet lost
		why := snap_client_apply(&sc, pkt)
		if why == .No_Baseline { continue } // a delta against a full the client lost
		testing.expect_value(t, why, Snap_Refusal.None)
		testing.expect(t, sim_same(&srv, &cli))
		applied += 1
		ack: [SNAP_ACK_BYTES]u8
		snap_client_ack(&sc, &ack)
		if rand.uint32(g) % 10 < 3 { continue } // ack lost
		testing.expect(t, snap_server_ack(&ss, &peer, ack[:]))
	}
	testing.expect(t, applied > 2500)
	testing.expect(t, fulls < 100)
	testing.expect_value(t, ss.stats.bad_acks, 0)
	testing.expect_value(t, sc.stats.malformed, 0)
}

@(test)
snapshot_late_joiner_and_resize :: proc(t: ^testing.T) {
	MAX :: 64
	r := rand.create(12)
	g := rand.default_random_generator(&r)
	srv, a, b: Sim
	sim_init(t, &srv)
	sim_init(t, &a)
	sim_init(t, &b)
	defer { sim_destroy(&srv); sim_destroy(&a); sim_destroy(&b) }
	ss: Snap_Server
	ca, cb: Snap_Client
	snap_server_init(&ss, &srv.schema, MAX, context.allocator, test_log)
	snap_client_init(&ca, &a.schema, MAX, context.allocator, test_log)
	snap_client_init(&cb, &b.schema, MAX, context.allocator, test_log)
	defer { snap_server_destroy(&ss); snap_client_destroy(&ca); snap_client_destroy(&cb) }
	pa, pb: Snap_Peer
	ack: [SNAP_ACK_BYTES]u8
	sizes := []int{10, 10, 40, 64, 3, 0, 0, 20, 64, 1}
	for tick in 0 ..< 200 {
		sim_resize(&srv, sizes[tick % len(sizes)] if tick % 7 == 0 else len(srv.pos), g)
		step(&srv, g, 0) // touches only, never resizes past 0 here when the roll hits
		if len(srv.pos) == 0 { sim_resize(&srv, 0, g) }
		snap_server_capture(&ss)
		pkt, _ := snap_server_encode(&ss, &pa)
		testing.expect_value(t, snap_client_apply(&ca, pkt), Snap_Refusal.None)
		testing.expect(t, sim_same(&srv, &a))
		snap_client_ack(&ca, &ack)
		snap_server_ack(&ss, &pa, ack[:])
		if tick < 150 { continue }
		pkt2, full := snap_server_encode(&ss, &pb)
		if tick == 150 { testing.expect(t, full) } // the late joiner's first is full
		testing.expect_value(t, snap_client_apply(&cb, pkt2), Snap_Refusal.None)
		testing.expect(t, sim_same(&srv, &b))
		snap_client_ack(&cb, &ack)
		snap_server_ack(&ss, &pb, ack[:])
	}
	testing.expect(t, ss.stats.deltas > 150)
}

@(test)
snapshot_bad_acks :: proc(t: ^testing.T) {
	MAX :: 16
	r := rand.create(13)
	g := rand.default_random_generator(&r)
	srv, cli: Sim
	sim_init(t, &srv)
	sim_init(t, &cli)
	defer { sim_destroy(&srv); sim_destroy(&cli) }
	ss: Snap_Server
	sc: Snap_Client
	snap_server_init(&ss, &srv.schema, MAX, context.allocator, test_log)
	snap_client_init(&sc, &cli.schema, MAX, context.allocator, test_log)
	defer { snap_server_destroy(&ss); snap_client_destroy(&sc) }
	peer: Snap_Peer
	sim_resize(&srv, 8, g)
	ack_of :: proc(sc: ^Snap_Client, tick: u32) -> [SNAP_ACK_BYTES]u8 {
		a: [SNAP_ACK_BYTES]u8
		snap_client_ack(sc, &a)
		a[4], a[5], a[6], a[7] = u8(tick), u8(tick >> 8), u8(tick >> 16), u8(tick >> 24)
		return a
	}
	tick :: proc(ss: ^Snap_Server, srv: ^Sim, peer: ^Snap_Peer, g: rand.Generator) -> (pkt: []u8, full: bool) {
		step(srv, g, 0)
		snap_server_capture(ss)
		return snap_server_encode(ss, peer)
	}
	// The client gets and acks ticks 1 to 20, then misses 21 to 30.
	for i in 1 ..= 30 {
		pkt, _ := tick(&ss, &srv, &peer, g)
		if i > 20 { continue }
		testing.expect_value(t, snap_client_apply(&sc, pkt), Snap_Refusal.None)
		a := ack_of(&sc, sc.newest)
		testing.expect(t, snap_server_ack(&ss, &peer, a[:]))
	}
	future := ack_of(&sc, 31)
	testing.expect(t, !snap_server_ack(&ss, &peer, future[:]))
	wrong := ack_of(&sc, 20)
	wrong[8] ~= 1 // another schema
	testing.expect(t, !snap_server_ack(&ss, &peer, wrong[:]))
	testing.expect(t, !snap_server_ack(&ss, &peer, wrong[:11]))
	wrong = ack_of(&sc, 20)
	wrong[3] = 1
	testing.expect(t, !snap_server_ack(&ss, &peer, wrong[:]))
	testing.expect_value(t, ss.stats.bad_acks, 4)
	testing.expect_value(t, peer.baseline, 20)
	// A bogus in-ring ack: the client never got 25, so the delta has no baseline and changes
	// nothing; the client's real ack heals it.
	bogus := ack_of(&sc, 25)
	testing.expect(t, snap_server_ack(&ss, &peer, bogus[:]))
	before := sim_hash(&cli)
	pkt, full := tick(&ss, &srv, &peer, g)
	testing.expect(t, !full)
	testing.expect_value(t, snap_client_apply(&sc, pkt), Snap_Refusal.No_Baseline)
	testing.expect_value(t, sim_hash(&cli), before)
	testing.expect_value(t, sc.newest, 20)
	real := ack_of(&sc, sc.newest)
	testing.expect(t, snap_server_ack(&ss, &peer, real[:]))
	pkt, full = tick(&ss, &srv, &peer, g)
	testing.expect(t, !full)
	testing.expect_value(t, snap_client_apply(&sc, pkt), Snap_Refusal.None)
	testing.expect(t, sim_same(&srv, &cli))
	// A replayed packet is stale.
	testing.expect_value(t, snap_client_apply(&sc, pkt), Snap_Refusal.Stale)
	// The client falls behind past the ring and misses the full snapshot that follows.
	lost_full: []u8
	defer delete(lost_full)
	for _ in 0 ..< SNAP_RING + 2 {
		p, f := tick(&ss, &srv, &peer, g)
		if f { lost_full = slice.clone(p) }
	}
	testing.expect(t, lost_full != nil)
	// Its ack of a tick the ring lost sets no baseline: deltas go against that full snapshot.
	old := ack_of(&sc, sc.newest)
	testing.expect(t, snap_server_ack(&ss, &peer, old[:]))
	testing.expect_value(t, peer.baseline, 0)
	pkt, full = tick(&ss, &srv, &peer, g)
	testing.expect(t, !full)
	testing.expect_value(t, snap_client_apply(&sc, pkt), Snap_Refusal.No_Baseline)
	// The full snapshot arrives late, as a reliable channel delivers it; the client acks it.
	testing.expect_value(t, snap_client_apply(&sc, lost_full), Snap_Refusal.None)
	a := ack_of(&sc, sc.newest)
	testing.expect(t, snap_server_ack(&ss, &peer, a[:]))
	pkt, full = tick(&ss, &srv, &peer, g)
	testing.expect(t, !full)
	testing.expect_value(t, snap_client_apply(&sc, pkt), Snap_Refusal.None)
	testing.expect(t, sim_same(&srv, &cli))
	testing.expect_value(t, sc.stats.no_baseline, 2)
	testing.expect_value(t, sc.stats.stale, 1)
}

@(test)
snapshot_init_limits :: proc(t: ^testing.T) {
	srv: Sim
	sim_init(t, &srv)
	defer sim_destroy(&srv)
	logs_reset()
	ss: Snap_Server
	// 22-byte rows: (65536 - 24 - 6) / 22 = 2977 entities fit.
	testing.expect(t, !snap_server_init(&ss, &srv.schema, 2978, context.allocator, test_log))
	testing.expect(t, logs_have("2978 entities of 22 bytes", "65546-byte", "65536-byte", "at most 2977"))
	testing.expect(t, snap_server_init(&ss, &srv.schema, 2977, context.allocator, test_log))
	defer snap_server_destroy(&ss)
	g := rand.default_random_generator()
	sim_resize(&srv, 2978, g)
	testing.expect(t, !snap_server_capture(&ss))
	testing.expect(t, logs_have("2978 entities, past the 2977"))
	resize(&srv.kind, 3)
	testing.expect(t, !snap_server_capture(&ss))
	testing.expect(t, logs_have("column \"kind\" holds 3 elements"))
	sim_resize(&srv, 2977, g)
	testing.expect(t, snap_server_capture(&ss))
	pkt, full := snap_server_encode(&ss, &Snap_Peer{})
	testing.expect(t, full)
	testing.expect_value(t, len(pkt), 24 + 6 + 2977 * 22)
	bad := []Column{srv.cols[0], srv.cols[0]}
	sch: Schema
	testing.expect(t, !schema_init(&sch, bad, context.allocator, test_log))
	logs_reset()
}

// Mutated packets: each one refused changes nothing, and none crashes.
@(test)
snapshot_fuzz :: proc(t: ^testing.T) {
	MAX :: 40
	r := rand.create(14)
	g := rand.default_random_generator(&r)
	srv, cli: Sim
	sim_init(t, &srv)
	sim_init(t, &cli)
	defer { sim_destroy(&srv); sim_destroy(&cli) }
	ss: Snap_Server
	sc: Snap_Client
	snap_server_init(&ss, &srv.schema, MAX, context.allocator, test_log)
	snap_client_init(&sc, &cli.schema, MAX, context.allocator, test_log)
	defer { snap_server_destroy(&ss); snap_client_destroy(&sc) }
	// The client applies and acks ticks 1 to 10; the pool holds deltas of 11 to 20 against 10,
	// with resizes among them, and a full of 21.
	peer: Snap_Peer
	sim_resize(&srv, 20, g)
	pool: [dynamic][]u8
	defer { for p in pool { delete(p) }; delete(pool) }
	for i in 1 ..= 21 {
		if i > 10 && i % 3 == 0 { sim_resize(&srv, int(rand.uint32(g) % MAX), g) }
		step(&srv, g, 0)
		snap_server_capture(&ss)
		if i == 21 { peer = {} ; ss.ring[1].tick = 0 } // no baseline: a full
		pkt, _ := snap_server_encode(&ss, &peer)
		if i <= 10 {
			snap_client_apply(&sc, pkt)
			a: [SNAP_ACK_BYTES]u8
			snap_client_ack(&sc, &a)
			snap_server_ack(&ss, &peer, a[:])
		} else {
			append(&pool, slice.clone(pkt))
		}
	}
	testing.expect_value(t, sc.newest, 10)
	buf := make([]u8, MAX_MESSAGE + 8)
	defer delete(buf)
	ring, build, newest := sc.ring, sc.build, sc.newest
	start := time.tick_now()
	accepted := 0
	for _ in 0 ..< 100_000 {
		src := pool[rand.uint32(g) % u32(len(pool))]
		n := len(src)
		copy(buf, src)
		switch rand.uint32(g) % 8 {
		case 0: n = int(rand.uint32(g)) % (n + 1) // truncated
		case 1: n += 1 + int(rand.uint32(g) % 7) // extended
		case 2: // a header field
			buf[rand.uint32(g) % SNAP_HEADER] ~= u8(1) << (rand.uint32(g) % 8)
		case:
			for _ in 0 ..< 1 + rand.uint32(g) % 4 {
				if rand.uint32(g) & 1 == 0 {
					buf[rand.uint32(g) % u32(n)] = u8(rand.uint32(g))
				} else {
					buf[rand.uint32(g) % u32(n)] ~= u8(1) << (rand.uint32(g) % 8)
				}
			}
		}
		before := sim_hash(&cli)
		why := snap_client_apply(&sc, buf[:n])
		if why == .None {
			accepted += 1
			sc.ring, sc.build, sc.newest = ring, build, newest
			continue
		}
		if sim_hash(&cli) != before || sc.newest != newest || mem.compare_ptrs(&sc.ring, &ring, size_of(ring)) != 0 {
			testing.fail_now(t, "a refused packet changed the client")
		}
	}
	elapsed := time.tick_since(start)
	fmt.printfln("wire snapshot fuzz: 100000 cases in %v (accepted %d, malformed %d, stale %d, no_baseline %d)", elapsed, accepted, sc.stats.malformed, sc.stats.stale, sc.stats.no_baseline)
	testing.expect(t, accepted > 0)
	testing.expect(t, sc.stats.malformed > 50_000)
	testing.expect(t, elapsed < 5 * time.Second)
}
