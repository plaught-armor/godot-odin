package codec

import "base:intrinsics"
import "base:runtime"
import "core:log"
import "core:math"
import "core:math/rand"
import "core:mem"
import "core:slice"
import "core:testing"
import "core:thread"
import "../transport"
import "../endpoint"
import "../bits"

@(private = "file")
SHIPS :: 300

@(private = "file")
UNITS :: 1000

// A server and a client of the test codec (Test_Ship and Test_Unit), their #soa slots, and a
// presence the client keeps from its events alone.
@(private = "file")
World :: struct {
	codec:       Codec,
	ships:       #soa[]Test_Ship,
	units:       #soa[]Test_Unit,
	got_ships:   #soa[]Test_Ship,
	got_units:   #soa[]Test_Unit,
	server:      Server,
	client:      Client,
	peer:        Peer,
	seen:        [2][]bool, // presence from events
	pace:        bool, // entities keep a steady pace, so their deltas extrapolate (pace_step)
	g:           rand.Generator,
	r:           rand.Default_Random_State,
}

// Per test: tests run on their own threads.
@(private = "file", thread_local)
errors: int

@(private = "file")
count_errors :: proc(level: transport.Log_Level, msg: string) { errors += int(level != .Info) }

@(private = "file")
world_init :: proc(t: ^testing.T, w: ^World, seed: u64, make_codec := test_codec, units := UNITS) -> bool {
	ok: bool
	w.codec, ok = make_codec()
	if !ok { return false }
	w.ships = make(#soa[]Test_Ship, SHIPS)
	w.units = make(#soa[]Test_Unit, units)
	w.got_ships = make(#soa[]Test_Ship, SHIPS)
	w.got_units = make(#soa[]Test_Unit, units)
	w.seen = {make([]bool, SHIPS), make([]bool, units)}
	w.r = rand.create(seed)
	w.g = rand.default_random_generator(&w.r)
	max_n := []int{SHIPS, units}
	errors = 0
	if !server_init(&w.server, &w.codec, max_n, {&w.ships, &w.units}, context.allocator, count_errors) { return false }
	if !peer_init(&w.server, &w.peer) { return false }
	return client_init(&w.client, &w.codec, max_n, {&w.got_ships, &w.got_units}, context.allocator, count_errors)
}

@(private = "file")
world_destroy :: proc(w: ^World) {
	peer_destroy(&w.server, &w.peer)
	server_destroy(&w.server)
	client_destroy(&w.client)
	delete(w.ships)
	delete(w.units)
	delete(w.got_ships)
	delete(w.got_units)
	delete(w.seen[0])
	delete(w.seen[1])
}

@(private = "file")
f32_in :: proc(g: rand.Generator, lo, hi: f32) -> f32 { return lo + (hi - lo) * rand.float32(g) }

@(private = "file")
new_ship :: proc(w: ^World, id: u32) {
	g := w.g
	s := Test_Ship{rot = 1}
	for c in 0 ..< 3 { s.pos[c] = f32_in(g, -4096, 4096) }
	s.hp = u16(rand.uint32(g) % 1001)
	s.team = Test_Team(rand.uint32(g) % 3)
	s.alive = true
	s.score = i32(rand.uint32(g))
	s.heat = f32_in(g, 0, 100)
	s.yaw = f32_in(g, 0, 6.28)
	w.ships[id] = s
}

@(private = "file")
new_unit :: proc(w: ^World, id: u32) {
	g := w.g
	u := Test_Unit{hp = f32_in(g, 0, 1000), kind = u8(rand.uint32(g)), alive = true}
	for c in 0 ..< 3 { u.pos[c] = f32_in(g, -4096, 4096) }
	w.units[id] = u
}

// A tick of an entity that keeps its pace: three in four move by the same step every tick, a ship
// by its vel, and turn, or stop, now and then.
@(private = "file")
pace_step :: proc(w: ^World, k: int, id, roll: u32) {
	if id % 4 == 0 { return }
	g := w.g
	if k == 0 {
		s := w.ships[id]
		if roll < 4 { for &v in s.vel { v = f32_in(g, -40, 40) if roll < 3 else 0 } }
		for c in 0 ..< 3 { s.pos[c] = clamp(s.pos[c] + s.vel[c] / 60, -4096, 4096) }
		s.yaw += 0.02
		w.ships[id] = s
		return
	}
	u := w.units[id]
	u.pos.x = clamp(u.pos.x + f32(id % 17) * 0.13 - 1, -4096, 4096)
	u.pos.z = clamp(u.pos.z - f32(id % 5) * 0.4, -4096, 4096)
	if roll < 4 { u.pos.x, u.hp = f32_in(g, -4096, 4096), f32_in(g, 0, 1000) }
	w.units[id] = u
}

// One game tick: some entities move, a few spawn and despawn; mirror, when given, spawns and
// despawns the same ids.
@(private = "file")
world_step :: proc(w: ^World, churn: bool, keep0 := false, mirror: ^Server = nil, change := 30) {
	g := w.g
	for k in 0 ..< 2 {
		ids := &w.server.ids[k]
		for id in 0 ..< u32(ids.max_n) {
			if !id_has(ids.present, id) { continue }
			roll := rand.uint32(g) % 100
			if churn && roll < 2 && !(keep0 && id == 0) {
				server_despawn(&w.server, k, id)
				if mirror != nil { server_despawn(mirror, k, id) }
				continue
			}
			if w.pace {
				pace_step(w, k, id, roll)
				continue
			}
			if roll >= u32(change) { continue }
			if k == 0 {
				s := w.ships[id]
				s.pos.x = clamp(s.pos.x + f32_in(g, -1, 1), -4096, 4096)
				s.vel.y = f32_in(g, -40, 40)
				s.yaw += 0.3
				if roll < 3 { s.team = Test_Team((u8(s.team) + 1) % 3) }
				w.ships[id] = s
			} else {
				w.units[id].pos.z = clamp(w.units[id].pos.z + f32_in(g, -2, 2), -4096, 4096)
				w.units[id].hp = f32_in(g, 0, 1000)
			}
		}
		spawns := 2 if churn else 0
		max_n := SHIPS if k == 0 else UNITS
		for _ in 0 ..< spawns {
			if ids.nfree < max_n / 2 { break }
			id, ok := server_spawn(&w.server, k)
			if !ok { break }
			if mirror != nil {
				mid, mok := server_spawn(mirror, k)
				assert(mok && mid == id, "the mirror server spawned another id")
			}
			if k == 0 { new_ship(w, id) } else { new_unit(w, id) }
		}
	}
}

// Applies a packet that must decode, and takes its events.
@(private = "file")
world_apply :: proc(t: ^testing.T, w: ^World, pkt: []u8) -> bool {
	if !testing.expect_value(t, client_apply(&w.client, pkt), Refusal.None) { return false }
	world_events(w)
	for k in 0 ..< 2 {
		cp := client_present(&w.client, k)
		for id in 0 ..< u32(len(w.seen[k])) {
			if id_has(cp, id) != w.seen[k][id] {
				testing.expectf(t, false, "tick %d kind %d id %d: present %v, events say %v (%v)", w.client.newest, k, id, id_has(cp, id), w.seen[k][id], w.client.events[k])
				return false
			}
		}
	}
	return true
}

// Presence from the events of an applied packet alone.
@(private = "file")
world_events :: proc(w: ^World) {
	for k in 0 ..< 2 {
		ev := w.client.events[k]
		for id in ev.spawned { w.seen[k][id] = true }
		for id in ev.despawned { w.seen[k][id] = false }
	}
}

// Once converged: the client's presence (from its ring and from its events alone) and every
// present entity equal the server's newest capture, written back.
@(private = "file")
rel_has :: proc(rel: []u32, id: u32) -> bool {
	i := lower_bound(rel, id)
	return i < len(rel) && rel[i] == id
}

world_check :: proc(t: ^testing.T, w: ^World) -> bool {
	world_events(w)
	for k in 0 ..< 2 {
		cp := client_present(&w.client, k)
		sp := w.server.ring[w.server.tick % SNAP_RING].kinds[k].present
		rel := w.peer.kinds[k].relevant
		for id in 0 ..< u32(len(w.seen[k])) {
			on := id_has(sp, id) && (rel == nil || rel_has(rel, id))
			if id_has(cp, id) != on || w.seen[k][id] != on {
				testing.expectf(t, false, "tick %d kind %d id %d: presence %v, client %v, events %v", w.server.tick, k, id, on, id_has(cp, id), w.seen[k][id])
				return false
			}
			if !on { continue }
			if k == 0 && w.got_ships[id] != w.ships[id] {
				testing.expectf(t, false, "tick %d ship %d: %v != %v", w.server.tick, id, w.got_ships[id], w.ships[id])
				return false
			}
			if k == 1 && w.got_units[id] != w.units[id] {
				testing.expectf(t, false, "tick %d unit %d: %v != %v", w.server.tick, id, w.got_units[id], w.units[id])
				return false
			}
		}
	}
	return true
}

// One slot of kind kd equal in two blocks.
@(private = "file")
slot_equal :: proc(kd: ^Kind, a, b: []u8, max_n: int, id: u32) -> bool {
	at := 0
	for size, si in ([3]int{4, 2, 1}) {
		for l in 0 ..< kd.lanes[si] {
			o := at + (l * max_n + int(id)) * size
			for i in 0 ..< size { if a[o + i] != b[o + i] { return false } }
		}
		at += kd.lanes[si] * size * max_n
	}
	return true
}

// After a fold up to the client's newest applied tick: the client holds exactly h, and every held
// id not marked stale in x has the server's value at that tick.
@(private = "file")
held_check :: proc(t: ^testing.T, w: ^World) -> bool {
	c, p, s := &w.client, &w.peer, &w.server
	if p.acked == 0 || p.acked != c.newest { return true }
	cs, ss := ring_find(&c.ring, c.newest), ring_find(&s.ring, p.acked)
	if ss == nil { return true }
	for k in 0 ..< 2 {
		kd := &w.codec.kinds[k]
		pk := &p.kinds[k]
		n := s.max_n[k]
		sb := server_block_make(s, k)
		defer delete(sb)
		if !testing.expect(t, server_block(s, k, p.acked, sb)) { return false }
		for id in 0 ..< u32(n) {
			held := track_flags(pk, id) & FL_H != 0
			if id_has(cs.kinds[k].present, id) != held {
				testing.expectf(t, false, "tick %d kind %d id %d: held %v, client present %v", p.acked, k, id, held, !held)
				return false
			}
			if held && track_flags(pk, id) & FL_X == 0 && !slot_equal(kd, c.hist[k].cur, sb, n, id) {
				testing.expectf(t, false, "tick %d kind %d id %d: held, not stale, and unequal", p.acked, k, id)
				return false
			}
		}
	}
	return true
}

// No more changes and a clean link for ticks: the client converges to the server's state.
@(private = "file")
world_settle :: proc(t: ^testing.T, w: ^World, ticks: int) -> bool {
	for _ in 0 ..< ticks {
		if !testing.expect(t, server_capture(&w.server)) { return false }
		pkt, _ := server_encode(&w.server, &w.peer)
		if pkt != nil && !world_apply(t, w, pkt) { return false }
		if !testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client))) { return false }
		if !held_check(t, w) { return false }
	}
	return world_check(t, w)
}

// Random play over a lossy link both ways (full snapshots excepted) for n ticks: every applied
// packet decodes, the server's view of what the client holds stays exact, and the client then
// converges.
@(private = "file")
world_run :: proc(t: ^testing.T, w: ^World, n: int) -> bool {
	for _ in 0 ..< n {
		world_step(w, true)
		if !testing.expect(t, server_capture(&w.server)) { return false }
		pkt, full := server_encode(&w.server, &w.peer)
		// Full snapshots go on a Reliable channel: never lost. None while one is in flight.
		if pkt != nil && (full || rand.uint32(w.g) % 5 != 0) {
			if !world_apply(t, w, pkt) { return false }
		}
		if rand.uint32(w.g) % 4 != 0 {
			testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
			if !held_check(t, w) { return false }
		}
	}
	return world_settle(t, w, 2 * FLY)
}

// The round trip: deltas stay small, and nothing logs.
@(test)
snap_round_trip :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 11))
	defer world_destroy(&w)
	if !world_run(t, &w, 400) { return }
	st := w.server.stats
	testing.expect_value(t, st.fulls, 1)
	testing.expect_value(t, st.too_old, 0)
	testing.expect_value(t, st.bad_acks, 0)
	testing.expectf(t, st.bytes_out / st.captured < 4000, "%d B a tick", st.bytes_out / st.captured)
	testing.expect_value(t, w.client.stats.malformed, 0)
	testing.expect_value(t, errors, 0)
}

// The capture's masks in every selection form (capture_check, ODIN_TEST): a bitset of nearly every
// slot, a selection diff_sweeps takes and an id list against a dense record, a sparse record after
// a dense one, and gone ids in a dense record's tick. Nearly every slot present, so the bitset form
// comes; churn only on the few-change ticks, so presence stays high.
@(test)
snap_capture_masks :: proc(t: ^testing.T) {
	w: World
	if !testing.expect(t, world_init(t, &w, 23)) { return }
	defer world_destroy(&w)
	for k in 0 ..< 2 {
		max_n := SHIPS if k == 0 else UNITS
		for _ in 0 ..< max_n * 19 / 20 {
			id, ok := server_spawn(&w.server, k)
			if !testing.expect(t, ok) { return }
			if k == 0 { new_ship(&w, id) } else { new_unit(&w, id) }
		}
	}
	capture_forms = {}
	changes := [?]int{100, 60, 5, 1, 5, 1, 100, 1, 60, 5, 60, 1}
	for _ in 0 ..< 3 {
		for c in changes {
			world_step(&w, c <= 5, change = c)
			if !testing.expect(t, server_capture(&w.server)) { return }
			pkt, _ := server_encode(&w.server, &w.peer)
			if pkt != nil && !world_apply(t, &w, pkt) { return }
			testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
		}
	}
	for c, i in capture_forms { testing.expectf(t, c > 0, "form %d never came (%v)", i, capture_forms) }
	testing.expect_value(t, errors, 0)
}

// The round trip as a property over builds and play: each build of the schema (two shuffle seeds
// and none) under several game seeds decodes every applied tick to the server's quantized state.
@(test)
snap_property :: proc(t: ^testing.T) {
	builds := [?]type_of(test_codec){test_codec, seed_codec, plain_codec}
	for mk, bi in builds {
		for seed in u64(1) ..= 4 {
			w: World
			ok := world_init(t, &w, seed * 101 + u64(bi), mk)
			ok = ok && world_run(t, &w, 150)
			testing.expectf(t, ok, "build %d, seed %d", bi, seed)
			testing.expect_value(t, errors, 0)
			world_destroy(&w)
			if !ok { return }
		}
	}
}

// One schema under two shuffle seeds, or none: the same play gives different build hashes and
// different bytes.
@(test)
snap_seed_bytes :: proc(t: ^testing.T) {
	builds := [?]type_of(test_codec){test_codec, seed_codec, plain_codec}
	w: [3]World
	pkts: [3][]u8
	for mk, i in builds { testing.expect(t, world_init(t, &w[i], 5, mk)) }
	defer for &x in w { world_destroy(&x) }
	for _ in 0 ..< 6 {
		for &x, i in w {
			world_step(&x, true)
			testing.expect(t, server_capture(&x.server))
			// No acks: a full at the first tick, then none while it is in flight.
			if pkt, _ := server_encode(&x.server, &x.peer); pkt != nil { pkts[i] = pkt }
		}
	}
	for i in 0 ..< 3 {
		j := (i + 1) % 3
		for id in 0 ..< SHIPS { testing.expect(t, w[i].ships[id] == w[j].ships[id]) }
		testing.expect(t, w[i].codec.build_hash != w[j].codec.build_hash)
		testing.expectf(t, !slice.equal(pkts[i], pkts[j]), "builds %d and %d gave the same bytes", i, j)
	}
}

// in_range reports whether every present entity of a client holds values its codec can produce.
@(private = "file")
in_range :: proc(c: ^Client, ships: #soa[]Test_Ship, units: #soa[]Test_Unit) -> bool {
	inr :: proc(v, lo, hi: f32) -> bool { return v >= lo - 1e-3 && v <= hi + 1e-3 }
	sp := client_present(c, 0)
	for id in 0 ..< u32(len(ships)) {
		if !id_has(sp, id) { continue }
		s := ships[id]
		for c in 0 ..< 3 {
			if !inr(s.pos[c], -4096, 4096) || !inr(s.vel[c], -40, 40) { return false }
		}
		q := s.rot
		n := q.w * q.w + q.x * q.x + q.y * q.y + q.z * q.z
		if math.abs(n - 1) > 1e-3 { return false }
		if s.hp > 1000 || u8(s.team) >= 3 || transmute(u8)s.flags >= 32 || transmute(u8)s.alive > 1 { return false }
		if !inr(s.yaw, 0, 6.2832) { return false }
	}
	up := client_present(c, 1)
	for id in 0 ..< u32(len(units)) {
		if !id_has(up, id) { continue }
		u := units[id]
		for c in 0 ..< 3 { if !inr(u.pos[c], -4096, 4096) { return false } }
		if !inr(u.hp, 0, 1000) || transmute(u8)u.alive > 1 { return false }
	}
	return true
}

// Decoder fuzz: a second client takes each valid packet, then bit flips, truncations, splices
// with the packet before and random bytes. Nothing crashes, and every accepted packet leaves the
// client in range.
@(test)
snap_fuzz :: proc(t: ^testing.T) { fuzz_run(t, false) }

// The same with deltas that extrapolate.
@(test)
snap_fuzz_pace :: proc(t: ^testing.T) {
	pred_forms = {}
	fuzz_run(t, true)
	testing.expectf(t, pred_forms[.Pred] > 1000, "%v", pred_forms)
}

@(private = "file")
fuzz_run :: proc(t: ^testing.T, pace: bool) {
	w: World
	testing.expect(t, world_init(t, &w, 31))
	w.pace = pace
	defer world_destroy(&w)
	fz: Client
	ships := make(#soa[]Test_Ship, SHIPS)
	units := make(#soa[]Test_Unit, UNITS)
	defer delete(ships)
	defer delete(units)
	testing.expect(t, client_init(&fz, &w.codec, {SHIPS, UNITS}, {&ships, &units}, context.allocator, count_errors))
	defer client_destroy(&fz)
	buf := make([]u8, max_bits(&w.codec, {SHIPS, UNITS}) / 8 + 64)
	last := make([]u8, len(buf))
	defer delete(buf)
	defer delete(last)
	nlast := 0
	// fz is a peer of its own: the server makes its deltas from fz's acks, so a mutated packet fz
	// took is a baseline fz acks and the server then deltas from (a poisoned baseline decodes to
	// wrong values in range, or is malformed until the ring loses it and a full comes).
	fp: Peer
	testing.expect(t, peer_init(&w.server, &fp))
	defer peer_destroy(&w.server, &fp)
	accepted, wrong := 0, 0
	for _ in 0 ..< 300 {
		world_step(&w, true)
		testing.expect(t, server_capture(&w.server))
		pkt, _ := server_encode(&w.server, &w.peer)
		testing.expect_value(t, client_apply(&w.client, pkt), Refusal.None)
		testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
		fpkt, _ := server_encode(&w.server, &fp)
		if fpkt == nil { continue }
		// The variants first, as the valid packet makes its tick stale. Each keeps the tick, so a
		// flipped high tick bit does not make every later packet stale.
		for v in 0 ..< 8 {
			n := len(fpkt)
			copy(buf, fpkt)
			switch v {
			case 0, 1, 2:
				for _ in 0 ..= v { b := 32 + rand.int_max(n * 8 - 32, w.g); buf[b / 8] ~= 1 << uint(b % 8) }
			case 3, 4:
				n = rand.int_max(n, w.g)
			case 5:
				cut := rand.int_max(n, w.g)
				n = min(len(buf), cut + nlast - min(cut, nlast))
				copy(buf[cut:n], last[min(cut, nlast):nlast])
			case 6:
				// The tick, then random bytes.
				n = rand.int_max(len(buf) - 4, w.g) + 4
				for &b in buf[4:n] { b = u8(rand.uint32(w.g)) }
			case 7:
				// The tick and the back-offset byte, then random bits of the packet's length.
				for &b in buf[5:n] { b = u8(rand.uint32(w.g)) }
			}
			data := exact_copy(buf[:n])
			refusal := client_apply(&fz, data)
			delete(data, runtime.heap_allocator())
			if refusal == .None {
				accepted += 1
				if !in_range(&fz, ships, units) { wrong += 1 }
			}
		}
		client_apply(&fz, fpkt)
		// A failed ack (fz acks a tick the ring lost) leaves fp on its old baseline: the next
		// encode then sends a full.
		server_ack(&w.server, &fp, client_ack(&fz))
		copy(last, fpkt)
		nlast = len(fpkt)
	}
	testing.expect(t, in_range(&w.client, w.got_ships, w.got_units))
	testing.expect_value(t, wrong, 0)
	testing.expectf(t, accepted > 0 && fz.stats.malformed > 0, "accepted %d, %v", accepted, fz.stats)

}

// After init, 1000 ticks of both sides (snapshots, and inputs with their acks) allocate nothing.
@(test)
snap_zero_alloc :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 41))
	defer world_destroy(&w)
	ic: Input_Client
	is: Input_Server
	testing.expect(t, input_client_init(&ic, &w.codec, context.allocator))
	testing.expect(t, input_server_init(&is, &w.codec, context.allocator))
	defer input_client_destroy(&ic)
	defer input_server_destroy(&is)
	move: Test_Move
	aim: Test_Aim
	got_move: Test_Move
	got_aim: Test_Aim
	ok := true
	{
		context.allocator = mem.panic_allocator()
		context.temp_allocator = mem.panic_allocator()
		for tick in u32(1) ..= 1000 {
			world_step(&w, true)
			ok &= server_capture(&w.server)
			pkt, _ := server_encode(&w.server, &w.peer)
			ok &= client_apply(&w.client, pkt) == .None
			move.yaw = f32(tick % 600) * 0.01
			aim.target = u16(tick % 4096)
			ok &= input_client_capture(&ic, tick, {&move, &aim})
			ipkt := input_client_encode(&ic, client_ack(&w.client))
			ack, took := input_server_take(&is, ipkt, tick)
			ok &= took
			ok &= server_ack(&w.server, &w.peer, ack)
			inputs_for(&is, tick, {&got_move, &got_aim})
			ok &= got_move == move && got_aim == aim
		}
	}
	testing.expect(t, ok)
	testing.expect_value(t, errors, 0)
}

// No acks for 100 ticks: unacked deltas lose their fate after FLY ticks and a full follows, and
// fulls repeat while unacked; then acks come again, the last full is folded and deltas resume.
@(test)
snap_no_ack_recovery :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 12))
	defer world_destroy(&w)
	step :: proc(t: ^testing.T, w: ^World) -> bool {
		world_step(w, true)
		testing.expect(t, server_capture(&w.server))
		pkt, _ := server_encode(&w.server, &w.peer)
		if pkt == nil { return true }
		return world_apply(t, w, pkt)
	}
	if !step(t, &w) { return }
	testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
	for _ in 0 ..< 100 { if !step(t, &w) { return } }
	fulls := w.server.stats.fulls
	testing.expectf(t, fulls >= 3 && w.peer.stats.fate_lost >= 2, "%d fulls, %v", fulls, w.peer.stats)
	testing.expect(t, w.peer.need_full)
	for _ in 0 ..< 20 {
		if !step(t, &w) { return }
		testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
	}
	testing.expect_value(t, w.server.stats.fulls, fulls)
	testing.expect(t, !w.peer.need_full)
	testing.expect_value(t, w.peer.acked, w.server.tick)
	testing.expect(t, world_settle(t, &w, 2 * FLY))
	testing.expect_value(t, errors, 0)
}

// Acks: a future tick and a tick never sent are refused; 0, repeats and older ticks change nothing.
@(test)
snap_acks :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 13))
	defer world_destroy(&w)
	for _ in 0 ..< 100 { server_capture(&w.server) }
	s := &w.server
	testing.expect(t, !server_ack(s, &w.peer, {101, 0}))
	testing.expect(t, !server_ack(s, &w.peer, {100, 0}))
	testing.expect(t, server_ack(s, &w.peer, {0, 0}))
	testing.expect_value(t, s.stats.bad_acks, 2)
	pkt, full := server_encode(s, &w.peer)
	testing.expect(t, full && pkt != nil)
	testing.expect_value(t, client_apply(&w.client, pkt), Refusal.None)
	testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	testing.expect_value(t, w.peer.acked, 100)
	testing.expect(t, !w.peer.need_full)
	testing.expect(t, server_ack(s, &w.peer, {100, 0}))
	testing.expect(t, server_ack(s, &w.peer, {50, 0}))
	testing.expect_value(t, w.peer.acked, 100)
	testing.expect_value(t, s.stats.bad_acks, 2)
}

// Refused packets change nothing: stale, a delta without its baseline, cut short, trailing bytes,
// a bit flipped in the header, and an id despawned that is not present.
@(test)
snap_refusals :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 14))
	defer world_destroy(&w)
	world_step(&w, true)
	server_capture(&w.server)
	full, is_full := server_encode(&w.server, &w.peer)
	testing.expect(t, is_full)
	full_copy := make([]u8, len(full))
	defer delete(full_copy)
	copy(full_copy, full)
	testing.expect_value(t, client_apply(&w.client, full_copy), Refusal.None)
	testing.expect(t, world_check(t, &w))
	testing.expect_value(t, client_apply(&w.client, full_copy), Refusal.Stale)
	server_ack(&w.server, &w.peer, {1, 0})
	world_step(&w, true)
	server_capture(&w.server)
	delta, _ := server_encode(&w.server, &w.peer)
	buf := make([]u8, len(delta) + 1)
	defer delete(buf)
	copy(buf, delta)

	fresh: Client
	testing.expect(t, client_init(&fresh, &w.codec, {SHIPS, UNITS}, {&w.got_ships, &w.got_units}, context.allocator))
	testing.expect_value(t, client_apply(&fresh, buf[:len(delta)]), Refusal.No_Baseline)
	client_destroy(&fresh)

	testing.expect_value(t, client_apply(&w.client, buf[:len(delta) - 1]), Refusal.Malformed)
	buf[len(delta)] = 0
	testing.expect_value(t, client_apply(&w.client, buf), Refusal.Malformed)
	testing.expect_value(t, w.client.stats.faults[.Range], 1)
	buf[5] ~= 0x3f // the back-offset bits, after the tick and the slack: no baseline at that offset, or past the tick
	r := client_apply(&w.client, buf[:len(delta)])
	testing.expect(t, r == .No_Baseline || r == .Malformed)
	buf[5] ~= 0x3f
	testing.expect_value(t, w.client.newest, 1)
	testing.expect_value(t, client_apply(&w.client, buf[:len(delta)]), Refusal.None)
	testing.expect(t, world_check(t, &w))
}

// A delta past one datagram is encoded whole and counted in fragmented.
@(test)
snap_fragmented :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 15))
	defer world_destroy(&w)
	for _ in 0 ..< SHIPS * 2 / 3 {
		id, _ := server_spawn(&w.server, 0)
		new_ship(&w, id)
	}
	server_capture(&w.server)
	pkt, _ := server_encode(&w.server, &w.peer)
	testing.expect_value(t, client_apply(&w.client, pkt), Refusal.None)
	testing.expect(t, world_check(t, &w))
	server_ack(&w.server, &w.peer, {1, 0})
	for id in 0 ..< u32(SHIPS) { if id_has(w.server.ids[0].present, id) { w.ships[id].pos = -w.ships[id].pos } }
	server_capture(&w.server)
	pkt, _ = server_encode(&w.server, &w.peer)
	testing.expectf(t, len(pkt) > endpoint.FRAG_BYTES, "%d B", len(pkt))
	testing.expect_value(t, w.server.stats.fragmented, 1)
	testing.expect_value(t, client_apply(&w.client, pkt), Refusal.None)
	testing.expect(t, world_check(t, &w))
}

// A released id is taken again only SNAP_RING ticks after its release; until then spawn fails,
// logged.
@(test)
snap_id_reuse_delay :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 16))
	defer world_destroy(&w)
	s := &w.server
	for _ in 0 ..< SHIPS {
		id, ok := server_spawn(s, 0)
		testing.expect(t, ok)
		w.ships[id].rot = 1
	}
	server_capture(s)
	testing.expect(t, server_despawn(s, 0, 7))
	testing.expect(t, !server_despawn(s, 0, 7))
	server_capture(s)
	for _ in 1 ..< SNAP_RING {
		_, ok := server_spawn(s, 0)
		testing.expect(t, !ok)
		server_capture(s)
	}
	testing.expect_value(t, errors, SNAP_RING)
	id, ok := server_spawn(s, 0)
	testing.expect(t, ok)
	testing.expect_value(t, id, 7)
}

// Init refuses a max_n out of range, and a missing slice.
@(test)
snap_init_refusals :: proc(t: ^testing.T) {
	c, _ := test_codec()
	ships := make(#soa[]Test_Ship, 1)
	defer delete(ships)
	errors = 0
	s: Server
	testing.expect(t, !server_init(&s, &c, {1 << 24 + 1, 1}, {&ships, &ships}, context.allocator, count_errors))
	testing.expect(t, !server_init(&s, &c, {1, 1}, {&ships, nil}, context.allocator, count_errors))
	testing.expect(t, !server_init(&s, &c, {1}, {&ships}, context.allocator, count_errors))
	testing.expect_value(t, errors, 3)
}

// A link both ways with a delay, a jitter that reorders, and loss (full snapshots excepted).
@(private = "file")
Flight :: struct {
	at:  u32,
	ack: Ack,
	pkt: []u8,
}

@(private = "file")
Link :: struct {
	down, up:      [dynamic]Flight,
	delay, jitter: u32, // ticks one way
	loss:          u32, // percent, both ways
	stale:         int,
	first_held:    u32, // the first fold that found ship 0 held
	r2_checked:    int,
	bits:          int, // the last tick's packet, 0 for none
}

@(private = "file")
link_destroy :: proc(l: ^Link) {
	for f in l.down { delete(f.pkt) }
	delete(l.down)
	delete(l.up)
}

// Ops a packet carries: never field data of an id outside relevant and not owned, and D+S or C only for ids
// held at the base (N3).
@(private = "file")
fly_check :: proc(t: ^testing.T, s: ^Server, p: ^Peer) -> bool {
	slot := int(s.tick % FLY)
	if p.fly_tick[slot] != s.tick { return true }
	for &pk, k in p.kinds {
		for op in Op {
			for id in fly_list(p, slot, k, op) {
				if op != .D && pk.relevant != nil && !rel_has(pk.relevant, id) && !slice.contains(pk.owned[:pk.n_owned], id) {
					testing.expectf(t, false, "tick %d kind %d id %d: %v outside relevant", s.tick, k, id, op)
					return false
				}
				if (op == .DS || op == .C) && track_flags(&pk, id) & FL_H == 0 {
					testing.expectf(t, false, "tick %d kind %d id %d: %v not held at the base", s.tick, k, id, op)
					return false
				}
			}
		}
	}
	return true
}

// One tick over the link. check0: ship 0 changes every tick and, once held, the client's ship 0
// equals the server's at every applied tick (R2).
@(private = "file")
link_tick :: proc(t: ^testing.T, w: ^World, l: ^Link, churn, check0: bool, still := false) -> bool {
	s := &w.server
	if !still { world_step(w, churn, check0) }
	if check0 { w.ships[0].yaw = f32(s.tick % 20) * 0.3 }
	if !testing.expect(t, server_capture(s)) { return false }
	tick := s.tick
	pkt, full := server_encode(s, &w.peer)
	l.bits = len(pkt) * 8
	if !fly_check(t, s, &w.peer) { return false }
	if pkt != nil && (full || rand.uint32(w.g) % 100 >= l.loss) {
		append(&l.down, Flight{at = tick + l.delay + rand.uint32(w.g) % (l.jitter + 1), pkt = slice.clone(pkt)})
	}
	for i := 0; i < len(l.down); {
		f := l.down[i]
		if f.at > tick {
			i += 1
			continue
		}
		unordered_remove(&l.down, i)
		r := client_apply(&w.client, f.pkt)
		delete(f.pkt)
		if r == .Stale {
			l.stale += 1
			continue
		}
		if !testing.expect_value(t, r, Refusal.None) { return false }
		world_events(w)
		c := &w.client
		if check0 && l.first_held != 0 && c.newest > l.first_held + l.delay + l.jitter {
			kd := &w.codec.kinds[0]
			sb := server_block_make(s, 0)
			defer delete(sb)
			if !testing.expect(t, server_block(s, 0, c.newest, sb)) { return false }
			if !testing.expectf(t, slot_equal(kd, c.hist[0].cur, sb, SHIPS, 0), "tick %d: ship 0 unequal", c.newest) { return false }
			l.r2_checked += 1
		}
	}
	if rand.uint32(w.g) % 100 >= l.loss {
		append(&l.up, Flight{at = tick + l.delay + rand.uint32(w.g) % (l.jitter + 1), ack = client_ack(&w.client)})
	}
	for i := 0; i < len(l.up); {
		f := l.up[i]
		if f.at > tick {
			i += 1
			continue
		}
		unordered_remove(&l.up, i)
		if !testing.expect(t, server_ack(s, &w.peer, f.ack)) { return false }
		if !held_check(t, w) { return false }
	}
	if l.first_held == 0 && track_flags(&w.peer.kinds[0], 0) & FL_H != 0 { l.first_held = s.tick }
	return true
}

// Play over a link, then a clean link until converged.
@(private = "file")
link_run :: proc(t: ^testing.T, w: ^World, l: ^Link, ticks: int, check0 := false) -> bool {
	for _ in 0 ..< ticks { if !link_tick(t, w, l, true, check0) { return false } }
	for f in l.down { delete(f.pkt) }
	clear(&l.down)
	clear(&l.up)
	return world_settle(t, w, 2 * FLY)
}

// Loss with reorder at 5, 25 and 50 percent, RTT 12 ticks: every applied packet decodes, the
// server's view stays exact, the client converges; late packets refused as Stale fold as lost.
@(test)
snap_loss_reorder :: proc(t: ^testing.T) {
	for loss, i in ([3]u32{5, 25, 50}) {
		w: World
		testing.expect(t, world_init(t, &w, 70 + u64(i)))
		defer world_destroy(&w)
		l := Link{delay = 6, jitter = 3, loss = loss}
		defer link_destroy(&l)
		testing.expectf(t, link_run(t, &w, &l, 400), "loss %d", loss)
		testing.expectf(t, l.stale > 0, "loss %d: no packet came late", loss)
		lost := 0
		for n in w.peer.stats.lost { lost += n }
		testing.expectf(t, lost > 0, "loss %d: %v", loss, w.peer.stats)
		testing.expect_value(t, w.client.stats.malformed, 0)
		testing.expect_value(t, errors, 0)
	}
}

// Deltas that extrapolate (prev_rows), end to end: entities of a steady pace over a link, with
// spawns, despawns and reused ids. held_check compares every value the client holds after each
// ack, so a row extrapolated from other values than the client's shows at once.
@(private = "file")
Pace_Case :: struct {
	name:                string,
	delay, jitter, loss: u32,
	budget:              int, // bytes a tick, 0 for none
	cap:                 int, // kind 0's hold cap, 0 for none
	rel:                 int, // kind 0's relevant ids at a time, which move on every 24 ticks; 0 for every id
	owned:               bool,
}

@(private = "file")
pace_run :: proc(t: ^testing.T, q: Pace_Case, seed: u64) -> bool {
	w: World
	if !testing.expect(t, world_init(t, &w, seed)) { return false }
	defer world_destroy(&w)
	w.pace = true
	for _ in 0 ..< 60 { world_step(&w, true) }
	peer_destroy(&w.server, &w.peer)
	held := []int{q.cap, UNITS}
	if !testing.expect(t, peer_init(&w.server, &w.peer, q.budget * 60, 60, 0, held if q.cap > 0 else nil)) { return false }
	if q.owned {
		for id in ([?]u32{1, 2, 7}) { testing.expect(t, peer_own(&w.server, &w.peer, 0, id)) }
		testing.expect(t, peer_own(&w.server, &w.peer, 1, 3))
	}
	all: [SHIPS]u32
	for &id, i in all { id = u32(i) }
	l := Link{delay = q.delay, jitter = q.jitter, loss = q.loss}
	defer link_destroy(&l)
	for i in 0 ..< 500 {
		if q.rel > 0 { w.peer.kinds[0].relevant = all[i / 24 * 11 % (SHIPS / 2 - q.rel):][:q.rel] }
		if !link_tick(t, &w, &l, true, false) { return false }
	}
	// Everything relevant and no budget, then a clean link: it converges.
	w.peer.kinds[0].relevant = nil
	_, _, ok := set_budget(&w.server, &w.peer, 0, 60, 0)
	testing.expect(t, ok)
	for f in l.down { delete(f.pkt) }
	clear(&l.down)
	clear(&l.up)
	for _ in 0 ..< 2 * FLY {
		if !testing.expect(t, server_capture(&w.server)) { return false }
		pkt, _ := server_encode(&w.server, &w.peer)
		if pkt != nil && !world_apply(t, &w, pkt) { return false }
		if !testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client))) { return false }
		if !held_check(t, &w) { return false }
	}
	testing.expect_value(t, w.client.stats.malformed, 0)
	testing.expect_value(t, w.peer.stats.owned_late, 0)
	testing.expect_value(t, errors, 0)
	return q.cap > 0 || world_check(t, &w)
}

@(test)
snap_pace :: proc(t: ^testing.T) {
	cases := [?]Pace_Case {
		{name = "clean"},
		{name = "lag", delay = 3},
		{name = "loss 5", delay = 2, jitter = 1, loss = 5},
		{name = "loss 25", delay = 6, jitter = 3, loss = 25},
		{name = "loss 50", delay = 1, jitter = 4, loss = 50},
		{name = "slots reused in flight", delay = 13, jitter = 2, loss = 40},
		{name = "budget", budget = 1500, delay = 2, jitter = 2, loss = 10},
		{name = "budget, owned", budget = 900, delay = 1, loss = 20, owned = true},
		{name = "hold cap", cap = 40, delay = 2, jitter = 1, loss = 10},
		{name = "relevance", rel = 40, delay = 2, jitter = 1, loss = 10},
		{name = "all of it", budget = 600, cap = 30, rel = 50, delay = 4, jitter = 3, loss = 20, owned = true},
	}
	total: [Pred_Form]int
	masks: [Mask_Form]int
	for q, i in cases {
		pred_forms, mask_forms = {}, {}
		if !testing.expectf(t, pace_run(t, q, 300 + u64(i)), "%s", q.name) { return }
		testing.expectf(t, pred_forms[.Pred] > 100, "%s: %v", q.name, pred_forms)
		if q.loss > 0 { testing.expectf(t, pred_forms[.Gap] > 20, "%s: %v", q.name, pred_forms) }
		log.debugf("%s: %v", q.name, pred_forms)
		for n, f in pred_forms { total[f] += n }
		for n, f in mask_forms { masks[f] += n }
	}
	for n, f in masks { testing.expectf(t, n > 100, "%v: %d", f, n) }
	for n, f in total { testing.expectf(t, n > 100, "%v: %d", f, n) }
}

// The edges of what may extrapolate, by hand: the longest gap, the oldest tick the ring still has, a
// tick with no changes. And what only a wrong server sends: a gap to a tick that is not the one the
// client applied before the base, a gap to a tick it does not have, and an extrapolated id that was
// not there.
@(test)
snap_pace_edges :: proc(t: ^testing.T) {
	Wrong :: enum u8 {
		None,
		Late, // the ship of the base tick goes as held at the tick before
		Late_Some, // the same, and half the others as not held
		Empty, // the client's record of the base tick holds no rows
	}
	Case :: struct {
		name:   string,
		base:   u32, // the last tick sent before the delta; one ship spawns in it
		skip:   [2]u32, // the ticks that never reach the client, first and last; 0 for none
		ack:    Ack, // what the server is told, zero for the client's own
		idle:   int, // ticks with no packet between the ack and the delta
		wrong:  Wrong,
		want:   Refusal,
		fault:  Maybe(Fault),
		pred:   bool, // the delta extrapolates
	}
	deliver :: proc(t: ^testing.T, w: ^World, q: Case) -> Refusal {
		w.pace = true
		for tick in 1 ..= q.base {
			if tick == 1 || tick == q.base {
				for _ in 0 ..< (40 if tick == 1 else 1) {
					id, ok := server_spawn(&w.server, 0)
					testing.expect(t, ok)
					new_ship(w, id)
				}
			}
			world_step(w, false)
			testing.expect(t, server_capture(&w.server))
			pkt, _ := server_encode(&w.server, &w.peer)
			if tick < q.skip[0] || tick > q.skip[1] { testing.expect_value(t, client_apply(&w.client, pkt), Refusal.None) }
			if tick == 1 { testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client))) }
		}
		testing.expect(t, server_ack(&w.server, &w.peer, q.ack if q.ack != {} else client_ack(&w.client)))
		pk := &w.peer.kinds[0]
		switch q.wrong {
		case .None:
		case .Late, .Late_Some:
			if pk.dense { pk.e[0] |= pk.h[0] } else { for &f in pk.fl[:pk.n] { if f & FL_H != 0 { f |= FL_E } } }
			if q.wrong == .Late_Some {
				if pk.dense { pk.e[0] &~= 1 << 20 - 1 } else { for &f in pk.fl[:20] { f &~= FL_E } }
			}
		case .Empty:
			rec := &w.client.hist[0].rec[q.base % SNAP_RING]
			testing.expect(t, rec.tick == q.base && rec.m > 0)
			rec.m = 0
		}
		for _ in 0 ..< q.idle {
			world_step(w, false)
			testing.expect(t, server_capture(&w.server))
		}
		world_step(w, false)
		for &s in w.ships[40:][:1] { s.pos.x = clamp(s.pos.x + 1, -4096, 4096) } // the base tick's ship
		testing.expect(t, server_capture(&w.server))
		pkt, _ := server_encode(&w.server, &w.peer)
		pred_forms = {}
		return client_apply(&w.client, pkt)
	}
	cases := [?]Case {
		{name = "next tick", base = 4, pred = true},
		{name = "tick 3 lost", base = 4, skip = {3, 3}, pred = true},
		{name = "gap 15", base = 19, skip = {5, 18}, pred = true},
		{name = "gap 16", base = 19, skip = {4, 18}},
		{name = "63 ticks back", base = 4, skip = {3, 3}, idle = 60, pred = true},
		{name = "65 ticks back", base = 4, skip = {3, 3}, idle = 62},
		{name = "no rows at the base", base = 4, wrong = .Empty, pred = true},
		{name = "tick 3 applied, not acked", base = 4, ack = {4, 0b110}, want = .Malformed, fault = .Range},
		{name = "tick 3 acked, not applied", base = 4, skip = {3, 3}, ack = {4, 0b111}, want = .No_Baseline},
		{name = "an id of the base only", base = 4, wrong = .Late, want = .Malformed, fault = .Id},
		{name = "an id of the base only, a bit an id", base = 4, wrong = .Late_Some, want = .Malformed, fault = .Id},
	}
	for q in cases {
		w: World
		testing.expect(t, world_init(t, &w, 97))
		defer world_destroy(&w)
		got := deliver(t, &w, q)
		testing.expectf(t, got == q.want, "%s: %v, want %v (%v)", q.name, got, q.want, w.client.stats)
		if f, has := q.fault.?; has { testing.expectf(t, w.client.stats.faults[f] == 1, "%s: %v", q.name, w.client.stats) }
		if q.want != .None { continue }
		testing.expectf(t, (pred_forms[.Pred] > 0) == q.pred, "%s: %v", q.name, pred_forms)
		testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
		if q.wrong == .None { testing.expectf(t, held_check(t, &w), "%s", q.name) }
	}
}

// R2: ship 0 changes every tick at RTT 250 ms (15 ticks a way at 60 Hz, here 7 + jitter 2) with
// loss and reorder, so a second C for it goes out while the first is in flight; the client's ship
// 0 equals the server's at each applied tick.
@(test)
snap_double_c :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 77))
	defer world_destroy(&w)
	id, ok := server_spawn(&w.server, 0)
	testing.expect(t, ok && id == 0)
	new_ship(&w, 0)
	l := Link{delay = 7, jitter = 2, loss = 10}
	defer link_destroy(&l)
	testing.expect(t, link_run(t, &w, &l, 400, true))
	testing.expectf(t, l.r2_checked > 200, "%d ticks checked", l.r2_checked)
	testing.expect(t, w.peer.stats.ops[.C] + w.peer.stats.ops[.DS] > 300)
	testing.expect_value(t, errors, 0)
}

// Q1: an id the client holds stale (its C was lost) goes as D and S with every nonzero field: the
// client sees a change with no spawn or despawn event.
@(test)
snap_refresh :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 78))
	defer world_destroy(&w)
	s := &w.server
	id, _ := server_spawn(s, 0)
	new_ship(&w, id)
	for _ in 0 ..< 3 {
		testing.expect(t, server_capture(s))
		pkt, _ := server_encode(s, &w.peer)
		if pkt != nil { testing.expect(t, world_apply(t, &w, pkt)) }
		testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	}
	testing.expect(t, track_flags(&w.peer.kinds[0], id) & FL_H != 0)
	// A change whose C is lost, then a packet the client applies: the fold marks the ship stale.
	w.ships[id].hp = (w.ships[id].hp + 100) % 1000
	testing.expect(t, server_capture(s))
	_, _ = server_encode(s, &w.peer)
	testing.expect(t, server_capture(s))
	pkt, _ := server_encode(s, &w.peer)
	testing.expect(t, world_apply(t, &w, pkt))
	testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	testing.expect_value(t, w.peer.stats.lost[.C], 1)
	testing.expect(t, track_flags(&w.peer.kinds[0], id) & FL_X != 0)
	// Not changed since: the refresh is what the next packet holds.
	testing.expect(t, server_capture(s))
	pkt, _ = server_encode(s, &w.peer)
	testing.expect_value(t, w.peer.stats.ops[.DS], 1)
	testing.expect(t, world_apply(t, &w, pkt))
	testing.expect_value(t, len(w.client.events[0].spawned), 0)
	testing.expect_value(t, len(w.client.events[0].despawned), 0)
	testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	testing.expect(t, track_flags(&w.peer.kinds[0], id) & FL_X == 0)
	testing.expect(t, world_check(t, &w))
	testing.expect_value(t, errors, 0)
}

// An id that changes while its C is in flight goes as a C that also carries the in-flight C's
// fields: the client may hold that C, and a C of only the fields that differ from acked would
// leave out one back at acked's value, so the client would keep the in-flight value beside the
// new ones. Also when the change comes on a tick with no encode: the next one still sees it.
@(test)
snap_change_in_flight :: proc(t: ^testing.T) {
	for skip in 0 ..= 1 {
		w: World
		testing.expect(t, world_init(t, &w, 80))
		defer world_destroy(&w)
		s := &w.server
		id, _ := server_spawn(s, 0)
		new_ship(&w, id)
		for _ in 0 ..< 3 {
			testing.expect(t, server_capture(s))
			pkt, _ := server_encode(s, &w.peer)
			if pkt != nil { testing.expect(t, world_apply(t, &w, pkt)) }
			testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
		}
		testing.expect(t, track_flags(&w.peer.kinds[0], id) & FL_H != 0)
		hp := w.ships[id].hp
		// A C of hp, applied and not acked.
		w.ships[id].hp = (hp + 100) % 1000
		testing.expect(t, server_capture(s))
		pkt, _ := server_encode(s, &w.peer)
		testing.expect_value(t, w.peer.stats.ops[.C], 1)
		testing.expect(t, world_apply(t, &w, pkt))
		// hp back to acked's value and pos changed, with or without an encode on that tick.
		w.ships[id].hp = hp
		w.ships[id].pos.x = -w.ships[id].pos.x
		testing.expect(t, server_capture(s))
		if skip == 1 { testing.expect(t, server_capture(s)) }
		pkt, _ = server_encode(s, &w.peer)
		testing.expectf(t, w.peer.stats.ops[.C] == 2 && w.peer.stats.ops[.DS] == 0, "skip %d: %d C, %d D+S", skip, w.peer.stats.ops[.C], w.peer.stats.ops[.DS])
		testing.expect(t, world_apply(t, &w, pkt))
		testing.expectf(t, world_check(t, &w), "skip %d", skip)
		testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
		testing.expect_value(t, errors, 0)
	}
}

// ABA on several fields across many packets in flight, with loss and reorder: each tick some of
// hp, pos.x, heat, score and yaw flip between two values, so a field often comes back to acked's
// value while a C that carries the other one is in flight. Every packet has a C of the ship (vel.x
// changes each tick), so once applied the client's ship equals the server's at that tick: a C
// that left out a field some C in flight carries would leave the client with that C's value.
@(test)
snap_aba_in_flight :: proc(t: ^testing.T) {
	for seed in 0 ..< u64(8) { aba_run(t, 300 + seed, 1, 0, true) }
}

// The same with 12 ships and in-flight mask tables of 4 slots (2 entries): most C and D+S ops go
// unrecorded, and the ids they leave out of the table go to D+S when they change. Grown between
// ticks (server_encode) and never grown (encode_one, the table stays at 4 slots).
// The same with owned ships among the others, so the owned pick, past the budget stop, ORs the in-flight masks too:
// from the dense form and from the hash tables.
@(test)
snap_aba_owned :: proc(t: ^testing.T) {
	for seed in 0 ..< u64(8) {
		aba_run(t, 600 + seed, 24, 0, true, true)
		aba_run(t, 700 + seed, 24, 0, true, true, true)
	}
}

// Owned ships that rest most ticks: a change goes again until it is acked, so at each applied tick
// the client has the server's value though the packet that had the change first was lost or came
// late. With the in-flight masks in the dense form, in hash tables, and in tables of 4 slots,
// where an owned id's op in flight may be unrecorded.
@(test)
snap_owned_rest :: proc(t: ^testing.T) {
	for seed in 0 ..< u64(8) {
		aba_run(t, 800 + seed, 24, 0, true, true, rest = true)
		aba_run(t, 900 + seed, 24, 0, true, true, true, rest = true)
		aba_run(t, 1000 + seed, 24, 4, true, true, rest = true)
		aba_run(t, 1100 + seed, 24, 4, false, true, rest = true)
	}
}

@(test)
snap_aba_tiny_table :: proc(t: ^testing.T) {
	for seed in 0 ..< u64(6) {
		aba_run(t, 400 + seed, 12, 4, true)
		aba_run(t, 500 + seed, 12, 4, false)
	}
}

@(private = "file")
aba_run :: proc(t: ^testing.T, seed: u64, nships, slots: int, grow: bool, own := false, table_only := false, rest := false) {
	HIST :: 64
	w: World
	testing.expect(t, world_init(t, &w, seed))
	defer world_destroy(&w)
	s := &w.server
	if slots != 0 {
		// Remake the peer's tables at the test's start size.
		s.view.flight_slots = slots
		s.view.flight_table_only = true // the dense kinds' ops too go unrecorded
		fm_destroy(&w.peer)
		if !testing.expect(t, fm_alloc(s, &w.peer)) { return }
	} else if table_only {
		// The dense kinds' masks in hash tables of the start size, which hold every op here.
		s.view.flight_table_only = true
		fm_destroy(&w.peer)
		if !testing.expect(t, fm_alloc(s, &w.peer)) { return }
	}
	ids := make([]u32, nships)
	defer delete(ids)
	for &id in ids {
		id, _ = server_spawn(s, 0)
		new_ship(&w, id)
	}
	// Owned ships go through the owned pick ahead of the budget, every other one here.
	// A budget well under a packet of every ship's C, so the walk stops each tick and the owned
	// ones past the stop come from the owned pick; only those, every sixth ship, are sent every tick.
	if own {
		for id, n in ids { if n % 6 == 0 { testing.expect(t, peer_own(s, &w.peer, 0, id)) } }
		_, _, ok := set_budget(s, &w.peer, 80 * 60, 60, 0)
		testing.expect(t, ok)
	}
	Flight :: struct { at: u32, pkt: []u8, ack: Ack }
	down, up: [dynamic]Flight
	defer {
		for f in down { delete(f.pkt) }
		delete(down)
		delete(up)
	}
	hist := make([][HIST]Test_Ship, nships)
	defer delete(hist)
	a := make([]Test_Ship, nships)
	b := make([]Test_Ship, nships)
	defer { delete(a); delete(b) }
	checked, stale := 0, 0
	for tick in 0 ..< 400 {
		for id, n in ids {
			if tick == 3 {
				// Two values a field: A as captured, B a little off (quantized at its first capture).
				a[n] = w.ships[id]
				b[n] = a[n]
				b[n].hp = (a[n].hp + 100) % 1000
				b[n].pos.x = -a[n].pos.x
				b[n].heat = a[n].heat + 1
				b[n].score = a[n].score ~ 0x55
				b[n].yaw = a[n].yaw * 0.5
			}
			if tick >= 3 && (!rest || rand.uint32(w.g) % 4 == 0) {
				sh := &w.ships[id]
				A, B := a[n], b[n]
				flip := rand.uint32(w.g) % 31 + 1
				if flip & 1 != 0 { sh.hp = B.hp if sh.hp == A.hp else A.hp }
				if flip & 2 != 0 { sh.pos.x = B.pos.x if sh.pos.x == A.pos.x else A.pos.x }
				if flip & 4 != 0 { sh.heat = B.heat if sh.heat == A.heat else A.heat }
				if flip & 8 != 0 { sh.score = B.score if sh.score == A.score else A.score }
				if flip & 16 != 0 { sh.yaw = B.yaw if sh.yaw == A.yaw else A.yaw }
				// A field that changes every tick, so every packet has a C of the ship.
				if !rest { sh.vel.x = f32(tick % 64) * 0.5 }
			}
		}
		if !testing.expect(t, server_capture(s)) { return }
		now := s.tick
		for id, n in ids { hist[n][now % HIST] = w.ships[id] }
		pkt: []u8
		if grow { pkt, _ = server_encode(s, &w.peer) } else { pkt, _ = encode_one(s, main_worker(s), &w.peer) }
		if !fly_check(t, s, &w.peer) { return }
		// Delay 1..6 ticks, so up to 6 packets in flight and reordered; a third lost.
		if pkt != nil && rand.uint32(w.g) % 3 != 0 {
			append(&down, Flight{at = now + 1 + rand.uint32(w.g) % 6, pkt = slice.clone(pkt)})
		}
		for i := 0; i < len(down); {
			f := down[i]
			if f.at > now {
				i += 1
				continue
			}
			unordered_remove(&down, i)
			r := client_apply(&w.client, f.pkt)
			delete(f.pkt)
			if r == .Stale {
				stale += 1
				continue
			}
			if !testing.expect_value(t, r, Refusal.None) { return }
			c := w.client.newest
			if tick > 6 && now - c < HIST {
				for id, n in ids {
					if own && n % 6 != 0 { continue }
					if !testing.expectf(t, w.got_ships[id] == hist[n][c % HIST], "seed %d tick %d ship %d: client %v, server %v", seed, c, id, w.got_ships[id], hist[n][c % HIST]) { return }
				}
				checked += 1
			}
			if rand.uint32(w.g) % 4 != 0 { append(&up, Flight{at = now + 1 + rand.uint32(w.g) % 3, ack = client_ack(&w.client)}) }
		}
		for i := 0; i < len(up); {
			f := up[i]
			if f.at > now {
				i += 1
				continue
			}
			unordered_remove(&up, i)
			if !testing.expect(t, server_ack(s, &w.peer, f.ack)) { return }
			if rest && !held_check(t, &w) { return }
		}
	}
	st := &w.peer.stats
	testing.expect_value(t, st.owned_late, 0)
	testing.expectf(t, checked > 100 && stale > 10, "seed %d: %d checked, %d stale", seed, checked, stale)
	// Every tick a C or D+S of each ship; never grown, most go D+S.
	testing.expectf(t, st.ops[.C] + st.ops[.DS] > 200 * ((nships + 5) / 6 if own else nships) && st.ops[.C] > (200 if grow else 20), "seed %d: %d C, %d D+S", seed, st.ops[.C], st.ops[.DS])
	if slots != 0 {
		slots_now := len(w.peer.kinds[0].flight.keys)
		testing.expectf(t, st.unrecorded > 0 && st.forced_ds > 0, "seed %d: %d unrecorded, %d forced D+S", seed, st.unrecorded, st.forced_ds)
		testing.expectf(t, (slots_now > slots) == grow, "seed %d: %d slots, grow %v", seed, slots_now, grow)
	} else {
		testing.expectf(t, st.unrecorded == 0, "seed %d: %d unrecorded", seed, st.unrecorded)
	}
	testing.expect_value(t, errors, 0)
}

// An owned id's op, C or D+S, goes every tick until its change is acked, in both layouts, and stops
// then, also when the id is no longer owned. The packets' fates come one at a time and out of
// order: whichever of the packets with the same value is applied, and whatever becomes of the
// others, the id ends held, not stale, not pending and not sent again.
@(test)
snap_owned_repeat :: proc(t: ^testing.T) {
	Case :: struct {
		got:  [3]bool, // which of the three packets with the change arrive
		acks: []int, // the acks the server gets, by packet, in this order
	}
	cases := [?]Case {
		{{true, false, false}, {0}},
		{{false, true, false}, {1}},
		{{false, false, true}, {2}},
		{{true, false, true}, {0, 2}}, // the first acked, then the second lost
		{{true, false, true}, {2, 0}}, // the acks out of order
		{{true, true, true}, {2, 1, 0}},
		{{true, true, true}, {0, 1, 2}},
		{{false, true, true}, {1, 2}},
	}
	for c, ci in cases {
		for refresh in ([2]bool{false, true}) {
			for sparse in ([2]bool{false, true}) {
				for drop in ([2]bool{false, true}) {
					owned_repeat_run(t, c.got, c.acks, refresh, sparse, drop, ci)
				}
			}
		}
	}
}

// drop: the id is no longer owned once its three packets are out.
@(private = "file")
owned_repeat_run :: proc(t: ^testing.T, got: [3]bool, acks: []int, refresh, sparse, drop: bool, ci: int) {
	w: World
	testing.expect(t, world_init(t, &w, 81))
	defer world_destroy(&w)
	s, p := &w.server, &w.peer
	peer_destroy(s, p)
	testing.expect(t, peer_init(s, p, 0, 60, 0, {8, 8} if sparse else nil))
	when #config(WIRE_CODEC_LAYOUT, "") == "" { testing.expect_value(t, p.kinds[0].dense, !sparse) }
	id, _ := server_spawn(s, 0)
	new_ship(&w, id)
	pk := &p.kinds[0]
	// The op the newest packet has for the ship.
	op_of :: proc(s: ^Server, p: ^Peer, id: u32) -> Maybe(Op) {
		slot := int(s.tick % FLY)
		if p.fly_tick[slot] != s.tick { return nil }
		for op in Op { if slice.contains(fly_list(p, slot, 0, op), id) { return op } }
		return nil
	}
	send :: proc(t: ^testing.T, w: ^World, arrives: bool) -> Ack {
		testing.expect(t, server_capture(&w.server))
		pkt, _ := server_encode(&w.server, &w.peer)
		if arrives { testing.expect(t, world_apply(t, w, pkt)) }
		return client_ack(&w.client)
	}
	for _ in 0 ..< 3 { testing.expect(t, server_ack(s, p, send(t, &w, true))) }
	want := Op.C
	if refresh {
		// Stale: a change of the ship while nobody owns it, lost, then a packet that is applied.
		w.ships[id].hp = (w.ships[id].hp + 100) % 1000
		send(t, &w, false)
		testing.expect(t, server_ack(s, p, send(t, &w, true)))
		testing.expect(t, track_flags(pk, id) & FL_X != 0)
		want = .DS
	} else {
		w.ships[id].hp = (w.ships[id].hp + 100) % 1000
	}
	testing.expect(t, peer_own(s, p, 0, id))
	sent: [3]Ack
	for &a, i in sent {
		a = send(t, &w, got[i])
		op := op_of(s, p, id)
		testing.expectf(t, op == want, "case %d, refresh %v, sparse %v: packet %d has %v", ci, refresh, sparse, i, op)
		testing.expect(t, track_flags(pk, id) & FL_U != 0)
	}
	if drop { testing.expect(t, peer_own(s, p, 0, id, false)) }
	for i in acks {
		testing.expect(t, server_ack(s, p, sent[i]))
		held_check(t, &w)
		f := track_flags(pk, id)
		testing.expectf(t, f & (FL_H | FL_X | FL_P) == FL_H, "case %d, refresh %v, sparse %v, after ack %d: flags %d", ci, refresh, sparse, i, f)
	}
	testing.expect_value(t, w.got_ships[id].hp, w.ships[id].hp)
	for _ in 0 ..< 3 {
		a := send(t, &w, true)
		op := op_of(s, p, id)
		testing.expectf(t, op == nil, "case %d, refresh %v, sparse %v, drop %v: sent again as %v after its ack", ci, refresh, sparse, drop, op)
		testing.expect(t, server_ack(s, p, a))
		held_check(t, &w)
	}
	testing.expect(t, world_check(t, &w))
	testing.expect_value(t, p.stats.owned_late, 0)
	testing.expect_value(t, errors, 0)
}

// R4: a packet refused as Stale (it came after a newer one) has bit 0 in the ack mask and folds
// exactly as lost: its S leaves no hold, and the S goes again.
@(test)
snap_stale_is_lost :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 79))
	defer world_destroy(&w)
	s := &w.server
	testing.expect(t, server_capture(s))
	pkt, _ := server_encode(s, &w.peer)
	testing.expect(t, world_apply(t, &w, pkt))
	testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	id, _ := server_spawn(s, 0)
	new_ship(&w, id)
	testing.expect(t, server_capture(s))
	late, _ := server_encode(s, &w.peer)
	late = slice.clone(late)
	defer delete(late)
	testing.expect_value(t, s.view.holds[0][id], 1)
	testing.expect(t, server_capture(s))
	pkt, _ = server_encode(s, &w.peer)
	testing.expect(t, world_apply(t, &w, pkt))
	testing.expect_value(t, client_apply(&w.client, late), Refusal.Stale)
	ack := client_ack(&w.client)
	testing.expect_value(t, ack.mask & 1, 0)
	testing.expect(t, server_ack(s, &w.peer, ack))
	testing.expect_value(t, w.peer.stats.lost[.S], 1)
	testing.expect(t, track_flags(&w.peer.kinds[0], id) == 0)
	testing.expect_value(t, s.view.holds[0][id], 0)
	testing.expect(t, held_check(t, &w))
	testing.expect(t, server_capture(s))
	pkt, _ = server_encode(s, &w.peer)
	testing.expect_value(t, w.peer.stats.ops[.S], 2)
	testing.expect(t, world_apply(t, &w, pkt))
	testing.expect(t, world_settle(t, &w, 4))
	testing.expect_value(t, errors, 0)
}

// The budget floor: a rate under it clamps the cap to packet_floor, and every packet with
// candidates carries an op; a rate of a tenth of the cap a tick sends a packet every ten ticks
// or so, the credit carried over, and the client still converges.
@(test)
snap_budget_floor :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 80))
	defer world_destroy(&w)
	s := &w.server
	floor := packet_floor(s, 17)
	cap, clamped, ok := set_budget(s, &w.peer, 1, 60, 17)
	testing.expect(t, ok && clamped)
	testing.expect_value(t, cap, (floor + 7) / 8)
	testing.expect_value(t, w.peer.cap, floor)
	// One cap a tick: every packet carries at least one op while candidates remain.
	_, clamped, ok = set_budget(s, &w.peer, floor * 60 / 8 + 60, 60, 17)
	testing.expect(t, ok && !clamped)
	for _ in 0 ..< 200 {
		world_step(&w, true)
		testing.expect(t, server_capture(s))
		before := w.peer.stats.ops
		pkt, _ := server_encode(s, &w.peer)
		if pkt == nil { continue }
		testing.expect(t, len(pkt) * 8 + 17 * 8 <= w.peer.cap)
		ops := 0
		for n, op in w.peer.stats.ops { ops += n - before[op] }
		testing.expectf(t, ops > 0 || w.peer.need_full, "tick %d: an empty packet", s.tick)
		testing.expect(t, world_apply(t, &w, pkt))
		testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
		if !held_check(t, &w) { return }
	}
	// A tenth of a cap a tick.
	_, _, ok = set_budget(s, &w.peer, floor * 6 / 8, 60, 17)
	testing.expect(t, ok)
	sent, bits_sent, full_sent := 0, 0, 0
	for _ in 0 ..< 300 {
		world_step(&w, false)
		testing.expect(t, server_capture(s))
		pkt, _ := server_encode(s, &w.peer)
		if pkt == nil { continue }
		sent += 1
		bits_sent += (len(pkt) + 17) * 8
		full_sent = max(full_sent, len(pkt))
		testing.expect(t, world_apply(t, &w, pkt))
		testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	}
	// The credit carries over ticks: some ticks send nothing, and no more than the rate leaves
	// (the first tick may spend a full cap of credit).
	testing.expectf(t, sent < 300, "%d packets, the largest %d bytes", sent, full_sent)
	testing.expectf(t, bits_sent <= floor * 30 + w.peer.cap, "%d bits in 300 ticks, rate %d", bits_sent, floor * 30)
	// No changes: it converges at one cap a tick.
	_, _, ok = set_budget(s, &w.peer, floor * 60 / 8 + 60, 60, 17)
	settled := false
	for _ in 0 ..< 3000 {
		testing.expect(t, server_capture(s))
		pkt, _ := server_encode(s, &w.peer)
		if pkt != nil { testing.expect(t, world_apply(t, &w, pkt)) }
		testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
		if pkt == nil || len(pkt) <= (SNAP_HEADER_BITS + len(s.codec.kinds) + 7) / 8 { // no op
			settled = true
			break
		}
	}
	testing.expect(t, settled)
	testing.expect(t, world_check(t, &w))
	testing.expect_value(t, errors, 0)
}

// A rate far under the floor still brings every entity: the peer saves its credit up for an op,
// and does not spend it on empty packets. 60 ids at a floor a second are here within 60 seconds.
@(test)
snap_budget_under_floor :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 83))
	defer world_destroy(&w)
	s := &w.server
	for _ in 0 ..< 30 {
		id, _ := server_spawn(s, 0)
		new_ship(&w, id)
		id, _ = server_spawn(s, 1)
		new_unit(&w, id)
	}
	rate := packet_floor(s, 17) / 8
	_, clamped, ok := set_budget(s, &w.peer, rate, 60, 17)
	testing.expect(t, ok && clamped)
	bits := 0
	for _ in 0 ..< 60 * 60 {
		testing.expect(t, server_capture(s))
		pkt, _ := server_encode(s, &w.peer)
		if pkt != nil {
			bits += (len(pkt) + 17) * 8
			if !testing.expect(t, world_apply(t, &w, pkt)) { return }
		}
		testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	}
	held := 0
	for k in 0 ..< 2 { for word in client_present(&w.client, k) { held += int(intrinsics.count_ones(word)) } }
	testing.expectf(t, held == 60, "the client holds %d of 60 after a minute at %d bytes a second", held, rate)
	testing.expect(t, world_check(t, &w))
	testing.expectf(t, bits <= rate * 8 * 60 + 2 * w.peer.cap, "%d bits sent in a minute at %d a second", bits, rate * 8)
	testing.expect_value(t, errors, 0)
}

// B1: a backlog of enters at RTT 0, 100 and 250 ms (0, 3 and 7 ticks a way) fills each packet to
// within 10% of the cap: throughput does not wait on acks. Only the first tick after the full may
// send nothing: the full spent the credit.
@(test)
snap_throughput :: proc(t: ^testing.T) {
	for delay, i in ([3]u32{0, 3, 7}) {
		w: World
		testing.expect(t, world_init(t, &w, 81 + u64(i)))
		defer world_destroy(&w)
		s := &w.server
		for k in 0 ..< 2 {
			for _ in 0 ..< (SHIPS if k == 0 else UNITS) / 2 {
				id, _ := server_spawn(s, k)
				if k == 0 { new_ship(&w, id) } else { new_unit(&w, id) }
			}
		}
		_, _, ok := set_budget(s, &w.peer, 24000, 60, 17)
		testing.expect(t, ok)
		l := Link{delay = delay}
		defer link_destroy(&l)
		bits_sent, ticks, idle := 0, 0, 0
		for _ in 0 ..< 400 {
			before := s.stats.bytes_out
			backlog := false
			for &pk, k in w.peer.kinds {
				pres := s.ring[s.tick % SNAP_RING].kinds[k].present
				for id in 0 ..< u32(s.max_n[k]) { backlog ||= id_has(pres, id) && track_flags(&pk, id) == 0 }
			}
			if !link_tick(t, &w, &l, false, false) { return }
			if !backlog || w.peer.need_full || s.tick <= 1 { continue }
			if s.stats.bytes_out == before {
				idle += 1
				testing.expectf(t, ticks == 0, "delay %d: nothing sent after %d backlog ticks", delay, ticks)
				continue
			}
			bits_sent += (s.stats.bytes_out - before) * 8 + 17 * 8
			ticks += 1
		}
		testing.expectf(t, ticks > 20 && idle <= 1, "delay %d: %d backlog ticks, %d idle", delay, ticks, idle)
		fill := f64(bits_sent) / f64(ticks * w.peer.cap)
		testing.expectf(t, fill >= 0.9 && fill <= 1.0, "delay %d: packets %.3f of the cap, %d trims", delay, fill, w.peer.stats.trims)
		testing.expect_value(t, errors, 0)
	}
}

// Relevance: half the ships relevant, one ship flapping in and out every tick; no field data
// leaves for an id outside it, and the client converges to the relevant present set.
@(test)
snap_relevance :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 84))
	defer world_destroy(&w)
	// The even ships, with ship 1 flapping in on odd ticks.
	evens := make([]u32, (SHIPS + 1) / 2)
	defer delete(evens)
	flap := make([]u32, len(evens) + 1)
	defer delete(flap)
	for &id, i in evens { id = u32(2 * i) }
	flap[0], flap[1] = 0, 1
	copy(flap[2:], evens[1:])
	w.peer.kinds[0].relevant = evens
	l := Link{delay = 3, jitter = 2, loss = 10}
	defer link_destroy(&l)
	for _ in 0 ..< 300 {
		w.peer.kinds[0].relevant = flap if w.server.tick % 2 == 0 else evens // ship 1 flaps
		if !link_tick(t, &w, &l, true, false) { return }
	}
	w.peer.kinds[0].relevant = evens
	for f in l.down { delete(f.pkt) }
	clear(&l.down)
	clear(&l.up)
	testing.expect(t, world_settle(t, &w, 2 * FLY))
	testing.expect_value(t, errors, 0)
}

// Q4: a client that never acks holds a despawned id; the id stays out of the free list until that
// client drops, then is taken again SNAP_RING ticks later. Spawns past the free ids fail, logged.
@(test)
snap_held_ids :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 85))
	defer world_destroy(&w)
	s := &w.server
	q: Peer
	testing.expect(t, peer_init(s, &q))
	held, _ := server_spawn(s, 0)
	new_ship(&w, held)
	step :: proc(t: ^testing.T, w: ^World, q: ^Peer) {
		testing.expect(t, server_capture(&w.server))
		pkt, _ := server_encode(&w.server, &w.peer)
		if pkt != nil { testing.expect(t, world_apply(t, w, pkt)) }
		testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
		if q != nil { _, _ = server_encode(&w.server, q) }
	}
	for _ in 0 ..< 3 { step(t, &w, &q) }
	testing.expect_value(t, s.view.holds[0][held], 2)
	testing.expect(t, server_despawn(s, 0, held))
	for _ in 0 ..< 3 { step(t, &w, &q) }
	testing.expect_value(t, s.view.holds[0][held], 1) // w.peer adopted the D
	testing.expect_value(t, held_despawned(s, 0), 1)
	// Every other id, spawned and despawned, frees; the held one does not.
	for _ in 0 ..< SHIPS - 1 {
		id, ok := server_spawn(s, 0)
		testing.expect(t, ok)
		new_ship(&w, id)
		server_despawn(s, 0, id)
	}
	for _ in 0 ..< 2 * SNAP_RING { step(t, &w, &q) }
	for _ in 0 ..< SHIPS - 1 {
		id, ok := server_spawn(s, 0)
		testing.expect(t, ok && id != held)
		new_ship(&w, id)
	}
	testing.expect_value(t, errors, 0)
	_, ok := server_spawn(s, 0)
	testing.expect(t, !ok)
	testing.expect_value(t, errors, 1)
	// q drops: the id frees, and is taken SNAP_RING ticks later.
	peer_destroy(s, &q)
	testing.expect_value(t, held_despawned(s, 0), 0)
	for _ in 0 ..< SNAP_RING - 1 { step(t, &w, nil) }
	_, ok = server_spawn(s, 0)
	testing.expect(t, !ok)
	step(t, &w, nil)
	id: u32
	id, ok = server_spawn(s, 0)
	testing.expect(t, ok && id == held)
	testing.expect_value(t, errors, 2)
	errors = 0
}

// Sustained churn at the budget floor (N2): the count of held-but-stale ids stays bounded.
@(test)
snap_floor_churn :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 86))
	defer world_destroy(&w)
	s := &w.server
	_, _, ok := set_budget(s, &w.peer, 1, 60, 17)
	testing.expect(t, ok)
	l := Link{delay = 3, jitter = 1, loss = 5}
	defer link_destroy(&l)
	peak: [3]int
	for i in 0 ..< 900 {
		if !link_tick(t, &w, &l, true, false) { return }
		stale := peer_stale(&w.peer, 0) + peer_stale(&w.peer, 1)
		peak[i / 300] = max(peak[i / 300], stale)
	}
	testing.expectf(t, peak[2] <= max(2 * peak[1], 64), "stale peaks %v", peak)
	testing.expect_value(t, errors, 0)
}

// Lag under loss (the starvation bound). An id held stale and not in flight waits for budget at
// most k = ceil(cand x maxbits_entity / (bits a tick - header)) ticks, cand the peak count of such
// ids, plus the tick its fate turns lost (a lost packet's ids retry first); the time in flight is
// the RTT r. Once loss, reorder and changes stop, no id is stale within k + r, plus r + 1 for
// packets lost just before. Reorder is loss here: a packet that comes after a newer one is refused
// as Stale, so with jitter left on the same op can be lost again and again.
@(test)
snap_lag_bound :: proc(t: ^testing.T) {
	BPS :: 24000
	RATE :: 60
	OVERHEAD :: 17
	for loss, i in ([3]u32{5, 25, 50}) {
		w: World
		testing.expect(t, world_init(t, &w, 90 + u64(i)))
		defer world_destroy(&w)
		s := &w.server
		_, clamped, ok := set_budget(s, &w.peer, BPS, RATE, OVERHEAD)
		testing.expect(t, ok && !clamped)
		l := Link{delay = 4, jitter = 2, loss = loss}
		defer link_destroy(&l)
		wait := [2][]int{make([]int, SHIPS), make([]int, UNITS)}
		defer for wk in wait { delete(wk) }
		head := SNAP_HEADER_BITS + len(s.codec.kinds) + 7
		ent := packet_floor(s, 0) - head
		avail := BPS * 8 / RATE - OVERHEAD * 8 - head
		peak, worst, waited := 0, 0, 0
		for _ in 0 ..< 600 {
			if !link_tick(t, &w, &l, true, false) { return }
			cand := 0
			for &pk, k in w.peer.kinds {
				for id in 0 ..< len(wait[k]) {
					f := track_flags(&pk, u32(id))
					if f & (FL_H | FL_X | FL_P | FL_U) == FL_H | FL_X {
						wait[k][id] += 1
						cand += 1
						waited += 1
					} else {
						wait[k][id] = 0
					}
					worst = max(worst, wait[k][id])
				}
			}
			peak = max(peak, cand)
		}
		k := (peak * ent + avail - 1) / avail
		testing.expectf(t, waited > 0 && worst >= 1, "loss %d: no id waited for budget", loss)
		testing.expectf(t, worst <= k + 1, "loss %d: an id waited %d ticks, bound %d (peak %d)", loss, worst, k + 1, peak)
		r := 2 * int(l.delay + l.jitter) + 1
		l.loss, l.jitter = 0, 0
		settled := -1
		for tick in 0 ..= k + 2 * r + 1 {
			if !link_tick(t, &w, &l, false, false, true) { return }
			if peer_stale(&w.peer, 0) + peer_stale(&w.peer, 1) == 0 {
				settled = tick
				break
			}
		}
		testing.expectf(t, settled >= 0, "loss %d: still stale after %d ticks", loss, k + 2 * r + 1)
		testing.expect_value(t, errors, 0)
	}
}

// The lag world: a fifth of the ships and three fifths of the units (ids 0 to LAG_UNITS - 1; the
// rest never spawn), played over a LAG_DELAY-tick link for 300 ticks under a budget of bps.
@(private = "file")
lag_world :: proc(t: ^testing.T, w: ^World, l: ^Link, seed: u64, bps: int) -> bool {
	if !testing.expect(t, world_init(t, w, seed)) { return false }
	s := &w.server
	_, clamped, ok := set_budget(s, &w.peer, bps, LAG_RATE, LAG_OVERHEAD)
	if !testing.expect(t, ok && !clamped) { return false }
	l^ = Link{delay = LAG_DELAY}
	for k in 0 ..< 2 {
		for _ in 0 ..< (SHIPS / 5 if k == 0 else LAG_UNITS) {
			id, sok := server_spawn(s, k)
			if !testing.expect(t, sok) { return false }
			if k == 0 { new_ship(w, id) } else { new_unit(w, id) }
		}
	}
	for _ in 0 ..< 300 { if !link_tick(t, w, l, false, false) { return false } }
	return true
}

LAG_BPS :: 24000
LAG_RATE :: 60
LAG_OVERHEAD :: 17
LAG_UNITS :: UNITS * 3 / 5 // spawned
LAG_WIN :: UNITS * 7 / 10 // not relevant: a window of permuted positions
LAG_DELAY :: 4
LAG_TICKS :: 400
// The bracket the bisection searches for d. In this layout taken peaks near d 50 to 60 and falls
// past it, for a reason not yet proven; seed 97 measured, d 30 to 80 by 5: 0.589, 0.698, 0.800,
// 0.918, 0.962, 0.966, 0.947, 0.865, 0.853, 0.764, 0.814. The bracket stays below the peak, which
// the curve guard checks (taken strictly rising across it), and the shares past the budget move
// the budget, not d.
LAG_D_MIN :: 5
LAG_D_MAX :: 48

// The window walks positions, not ids: perm[id] is the id's place in a seeded shuffle of 0 to
// UNITS - 1, and an id is relevant while its place is outside the window. Each window then holds
// about as many spawned ids as any other, so the churn has no period, and the ids leaving and
// entering are scattered, as in a game.
@(private = "file")
lag_perm :: proc(seed: u64) -> (perm: [UNITS]int) {
	for &p, i in perm { p = i }
	r := rand.create(seed ~ 0x9e3779b97f4a7c15)
	rand.shuffle(perm[:], rand.default_random_generator(&r))
	return
}

@(private = "file")
lag_in_rel :: #force_inline proc(perm: ^[UNITS]int, id, off: int) -> bool {
	return (perm[id] - off + UNITS) % UNITS >= LAG_WIN
}

// One churn tick of the lag world: the window moves to off, then a tick over the link. Ids
// change at change in 100 a tick, 1 in the test: the standing C demand must fit in half the
// remainder the smallest under share leaves (0.5 * (1 - 0.88) * avail, the precondition), or
// fresh ops cannot go out by arithmetic alone, whatever the encoder does. 0 measures the floor.
@(private = "file")
lag_tick :: proc(t: ^testing.T, w: ^World, l: ^Link, perm: ^[UNITS]int, rel: []u32, off: int, change: int) -> bool {
	world_step(w, false, change = change)
	nr := 0
	for id in 0 ..< UNITS {
		if !lag_in_rel(perm, id, off) { continue }
		rel[nr] = u32(id)
		nr += 1
	}
	w.peer.kinds[1].relevant = rel[:nr]
	return link_tick(t, w, l, false, false, true)
}

// The share of avail the leaves and enters take at the encoder's own estimate (S and D ops at
// est_scale), and what each tick leaves of it, as the lag test checks them.
@(private = "file")
Lag_Run :: struct {
	taken: f32,
	left:  [LAG_TICKS + 1]f32, // left[i]: the budget leaves and enters left, ticks 0 to i
	fresh: int, // C ops sent
}

// The lag world churned at d ids a tick for LAG_TICKS ticks. With checks set, each tick calls it
// after its link tick, with off.
@(private = "file")
lag_run :: proc(t: ^testing.T, seed: u64, d: int, run: ^Lag_Run, checks: proc(w: ^World, run: ^Lag_Run, tick, off: int, data: rawptr) = nil, data: rawptr = nil, change := 1, bps := LAG_BPS) -> (avail: f32, base: f32, ok: bool) {
	w: World
	l: Link
	defer link_destroy(&l)
	defer world_destroy(&w)
	if !lag_world(t, &w, &l, seed, bps) { return }
	s := &w.server
	head := SNAP_HEADER_BITS + len(s.codec.kinds) + 7
	avail = f32(bps * 8 / LAG_RATE - LAG_OVERHEAD * 8 - head)
	est_s, est_d := op_estimate(s, 1, .S), op_estimate(s, 1, .D)
	perm := lag_perm(seed)
	rel := make([]u32, UNITS)
	defer delete(rel)
	ops := w.peer.stats.ops
	c0 := ops[.C]
	off, sum := 0, 0
	run.left[0] = 0
	for tick in 1 ..= LAG_TICKS {
		off = (off + d) % UNITS
		if !lag_tick(t, &w, &l, &perm, rel, off, change) { return }
		sum += l.bits - head
		now := w.peer.stats.ops
		sd := (f32(now[.S] - ops[.S]) * est_s + f32(now[.D] - ops[.D]) * est_d) * w.peer.est_scale
		run.left[tick] = run.left[tick - 1] + max(avail - sd, 0)
		ops = now
		if checks != nil { checks(&w, run, tick, off, data) }
	}
	run.taken = 1 - run.left[LAG_TICKS] / LAG_TICKS / avail
	run.fresh = ops[.C] - c0
	return avail, f32(sum) / LAG_TICKS, true
}

// The d whose churn takes share of avail as the test measures it, by bisection over the bracket.
// Fails loudly when taken does not rise across the bracket (the regime the bisection assumes
// broke) or when 12 steps do not land within 0.02 of share.
@(private = "file")
lag_find_d :: proc(t: ^testing.T, seed: u64, share: f32) -> (d: int, ok: bool) {
	run := new(Lag_Run)
	defer free(run)
	curve: [5]f32
	for &c, j in curve {
		lag_run(t, seed, LAG_D_MIN + j * (LAG_D_MAX - LAG_D_MIN) / (len(curve) - 1), run) or_return
		c = run.taken
		if j > 0 && c <= curve[j - 1] {
			testing.expectf(t, false, "share %v: taken does not rise over d %d to %d: %v", share, LAG_D_MIN, LAG_D_MAX, curve)
			return 0, false
		}
	}
	lo, hi := LAG_D_MIN, LAG_D_MAX
	for _ in 0 ..< 12 {
		d = (lo + hi) / 2
		lag_run(t, seed, d, run) or_return
		if abs(run.taken - share) <= 0.02 { return d, true }
		if run.taken < share { lo = d } else { hi = d }
	}
	testing.expectf(t, false, "share %v: no d in %d to %d within 0.02 in 12 steps (last d %d took %v; curve %v)", share, LAG_D_MIN, LAG_D_MAX, d, run.taken, curve)
	return 0, false
}

@(private = "file")
Lag_Checks :: struct {
	perm:               [UNITS]int,
	ent:                f32,
	wait:               [2][]int,
	held, worst, over: int,
	absent:             bool, // a never-spawned unit held
}

@(private = "file")
lag_checks :: proc(w: ^World, run: ^Lag_Run, tick, off: int, data: rawptr) {
	c := (^Lag_Checks)(data)
	n := 0
	for &pk, k in w.peer.kinds {
		n += pk.n
		for id in 0 ..< len(c.wait[k]) {
			f := track_flags(&pk, u32(id))
			if k == 1 && id >= LAG_UNITS && f & FL_H != 0 { c.absent = true }
			in_rel := k == 0 || lag_in_rel(&c.perm, id, off)
			stale := f & (FL_H | FL_X | FL_P | FL_U) == FL_H | FL_X
			if stale && in_rel && id_has(w.server.ids[k].present, u32(id)) {
				c.wait[k][id] += 1
			} else {
				c.wait[k][id] = 0
			}
			// The id was not sent in the encodes of its wait: what they left must not cover a walk
			// of the ring and the id.
			wt := c.wait[k][id]
			c.worst = max(c.worst, wt)
			if wt > 1 && run.left[tick - 1] - run.left[tick - wt] > f32(c.held + 1) * c.ent { c.over += 1 }
		}
	}
	c.held = max(c.held, n)
}

// Lag under enter and leave churn. Leaves and enters go before refreshes, so refreshes get what
// they leave of each tick's budget; an id held stale waits until that remainder, summed over its
// wait, covers one walk of the refresh ring: at most held x maxbits_entity bits. Fresh ops get
// what refreshes leave in turn. The bound needs the leave and enter rate below the budget: churn
// that takes about 84-88% of it holds the bound and still sends fresh ops, and churn past the
// budget (about 96% taken, the rest too small for a refresh) starves refreshes for as long as it
// lasts. share is the share of avail the leaves and enters take at the encoder's own estimate (S
// and D ops at est_scale), the unit every check here is stated in, so d is found in it: by
// bisection on the run itself for 0.84 and 0.88. Past the budget, where the share taken saturates
// and cannot be solved for, 1.2 and 1.3 keep d(0.88) and shrink the budget instead, to
// LAG_BPS * 0.88 / share, so the same churn passes it by share and d stays below the peak
// (LAG_D_MAX). The window walks a seeded permutation of the ids (lag_perm), so the churn is steady
// and its ids scattered.
@(test)
snap_lag_classes :: proc(t: ^testing.T) {
	for share, i in ([4]f32{0.84, 0.88, 1.2, 1.3}) {
		seed := 97 + u64(i)
		run := new(Lag_Run)
		defer free(run)
		d: int
		bps := LAG_BPS
		base: f32
		if share < 1 {
			// Precondition: the world's own changes (its standing C demand: base less the floor of
			// a world with none, headers and empty id sets) leave fresh ops room under the highest
			// share below the budget.
			_, floor, fok := lag_run(t, seed, 0, run, change = 0)
			if !fok { return }
			avail, b, bok := lag_run(t, seed, 0, run)
			if !bok { return }
			base = b
			if !testing.expectf(t, base - floor < 0.5 * (1 - 0.88) * avail, "share %v: the standing world takes %v bits (floor %v) of %v, no room for fresh ops", share, base, floor, avail) { return }
			dok: bool
			if d, dok = lag_find_d(t, seed, share); !dok { return }
		} else {
			dok: bool
			if d, dok = lag_find_d(t, seed, 0.88); !dok { return }
			bps = int(f32(LAG_BPS) * 0.88 / share)
		}
		c := new(Lag_Checks)
		defer free(c)
		c.wait = {make([]int, SHIPS), make([]int, UNITS)}
		defer for wk in c.wait { delete(wk) }
		c.perm = lag_perm(seed)
		{
			w: World
			if !testing.expect(t, world_init(t, &w, seed)) { return }
			s := &w.server
			c.ent = f32(packet_floor(s, 0) - (SNAP_HEADER_BITS + len(s.codec.kinds) + 7))
			world_destroy(&w)
		}
		avail, _, rok := lag_run(t, seed, d, run, lag_checks, c, bps = bps)
		if !rok { return }
		taken, fresh := run.taken, run.fresh
		testing.expectf(t, c.over == 0, "share %v (d %d, bps %d, base %v of %v): %d waits past the budget left for a walk of %d ids", share, d, bps, base, avail, c.over, c.held)
		testing.expectf(t, !c.absent, "share %v: a never-spawned unit is held", share)
		if share < 1 {
			testing.expectf(t, taken > 0.8 && taken < 0.92, "share %v (d %d, base %v of %v): churn took %v of the budget", share, d, base, avail, taken)
			testing.expectf(t, c.worst >= 1 && c.worst < LAG_TICKS / 4, "share %v (d %d, base %v of %v): an id waited %d ticks", share, d, base, avail, c.worst)
			testing.expectf(t, fresh > 0, "share %v (d %d, base %v of %v): no fresh op went out", share, d, base, avail)
		} else {
			testing.expectf(t, taken > 0.94, "share %v (d %d, bps %d, avail %v): churn took only %v of the budget", share, d, bps, avail, taken)
			testing.expectf(t, c.worst >= LAG_TICKS / 2, "share %v (d %d, bps %d, avail %v): an id waited only %d ticks", share, d, bps, avail, c.worst)
		}
		testing.expect_value(t, errors, 0)
	}
}

// A full that teaches est_scale nothing (an empty world: no op, no ratio) leaves it as it was, so
// the delta after it selects at its own estimate and is not trimmed.
@(test)
snap_full_scale_kept :: proc(t: ^testing.T) {
	N :: 12000
	w: World
	testing.expect(t, world_init(t, &w, 137, units = N))
	defer world_destroy(&w)
	s := &w.server
	testing.expect(t, server_capture(s))
	pkt, full := server_encode(s, &w.peer)
	testing.expect(t, full && pkt != nil)
	testing.expect(t, world_apply(t, &w, pkt))
	testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	testing.expect_value(t, w.peer.est_scale, 1)
	for _ in 0 ..< N {
		id, ok := server_spawn(s, 1)
		testing.expect(t, ok)
		new_unit(&w, id)
	}
	trims := w.peer.stats.trims
	testing.expect(t, server_capture(s))
	pkt, full = server_encode(s, &w.peer)
	testing.expect(t, !full && pkt != nil)
	testing.expect_value(t, w.peer.stats.trims, trims)
	testing.expect(t, world_apply(t, &w, pkt))
	testing.expect_value(t, errors, 0)
}

// The ack mask: bit i is tick newest - 1 - i, set only for ticks applied; a jump forward shifts
// the older bits along and drops those past 32.
@(test)
snap_ack_mask :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 87))
	defer world_destroy(&w)
	s := &w.server
	pkts: [dynamic][]u8
	defer {
		for p in pkts { delete(p) }
		delete(pkts)
	}
	testing.expect(t, server_capture(s))
	pkt, full := server_encode(s, &w.peer)
	testing.expect(t, full && world_apply(t, &w, pkt))
	testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	// Encodes ticks from..=to; pkts[tick - from] is tick's packet (within FLY of the ack).
	encode :: proc(t: ^testing.T, w: ^World, pkts: ^[dynamic][]u8, from, to: int) {
		for p in pkts { delete(p) }
		clear(pkts)
		for _ in from ..= to {
			testing.expect(t, server_capture(&w.server))
			pkt, _ := server_encode(&w.server, &w.peer)
			testing.expect(t, pkt != nil)
			append(pkts, slice.clone(pkt))
		}
	}
	encode(t, &w, &pkts, 2, 33)
	for tick in ([?]int{2, 4, 5}) { testing.expect_value(t, client_apply(&w.client, pkts[tick - 2]), Refusal.None) }
	testing.expect_value(t, client_ack(&w.client), Ack{5, 0b1101})
	testing.expect_value(t, client_apply(&w.client, pkts[3 - 2]), Refusal.Stale)
	testing.expect_value(t, client_ack(&w.client), Ack{5, 0b1101})
	testing.expect_value(t, client_apply(&w.client, pkts[7 - 2]), Refusal.None)
	testing.expect_value(t, client_ack(&w.client), Ack{7, 0b110110})
	testing.expect_value(t, client_apply(&w.client, pkts[33 - 2]), Refusal.None)
	testing.expect_value(t, client_ack(&w.client), Ack{33, 1 << 25 | 0b110110 << 26})
	testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	encode(t, &w, &pkts, 34, 64)
	testing.expect_value(t, client_apply(&w.client, pkts[64 - 34]), Refusal.None)
	testing.expect_value(t, client_ack(&w.client), Ack{64, 1 << 30})
	testing.expect_value(t, errors, 0)
}

// A client's hold cap: with its tracked list full no id enters, and once its relevant set moves
// away the despawns free room and the new set's ids enter, never past the cap.
@(test)
snap_hold_cap :: proc(t: ^testing.T) {
	CAP :: 8
	w: World
	testing.expect(t, world_init(t, &w, 85))
	defer world_destroy(&w)
	for _ in 0 ..< 40 {
		id, ok := server_spawn(&w.server, 0)
		if !testing.expect(t, ok) { return }
		new_ship(&w, id)
	}
	peer_destroy(&w.server, &w.peer)
	if !testing.expect(t, peer_init(&w.server, &w.peer, max_held = []int{CAP, 0})) { return }
	all, rest: [40]u32
	none: [1]u32
	for &id, i in all { id = u32(i) }
	w.peer.kinds[0].relevant = all[:]
	w.peer.kinds[1].relevant = none[:0]
	run :: proc(t: ^testing.T, w: ^World) -> bool {
		for _ in 0 ..< 30 {
			if !testing.expect(t, server_capture(&w.server)) { return false }
			pkt, _ := server_encode(&w.server, &w.peer)
			if pkt != nil && !world_apply(t, w, pkt) { return false }
			if !testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client))) { return false }
			if !held_check(t, w) { return false }
			if !testing.expect(t, w.peer.kinds[0].cap == CAP && w.peer.kinds[0].n <= CAP) { return false }
		}
		return true
	}
	if !run(t, &w) { return }
	testing.expect_value(t, peer_held(&w.peer, 0), CAP)
	n := 0
	for id in all {
		if track_flags(&w.peer.kinds[0], id) & FL_H == 0 { rest[n] = id; n += 1 }
	}
	testing.expect_value(t, n, 40 - CAP)
	w.peer.kinds[0].relevant = rest[:n]
	if !run(t, &w) { return }
	testing.expect_value(t, peer_held(&w.peer, 0), CAP)
	for id in all {
		if track_flags(&w.peer.kinds[0], id) & FL_H == 0 { continue }
		testing.expectf(t, rel_has(rest[:n], id), "id %d held, not in the new set", id)
	}
	testing.expect_value(t, errors, 0)
}

// A client that stops acking while its view moves: each full it is sent leaves the ids of the
// fulls before it tracked, so a full takes only the untracked ids the hold cap has room for. Once
// the acks return, every id the client should hold arrives.
@(private = "file")
Quiet_Case :: struct {
	name:    string,
	cap:     int, // kind 0's hold cap
	rel:     int, // relevant ids at a time; 0 for a nil list (every id)
	owned:   int, // ids 36.. owned from the start of the quiet time, in no relevant list
	budget:  int, // bytes a tick, 0 for none
	applied: bool, // the client gets the packets and only its acks are lost
}

// A full of kind 0 carries every present id that is owned, or relevant and tracked. It leaves a
// relevant untracked id out only where the hold cap, less the room kept for owned ids, is reached.
@(private = "file")
full_check :: proc(t: ^testing.T, w: ^World, name: string, tick: int) -> bool {
	pk := &w.peer.kinds[0]
	pres := w.server.ring[w.server.tick % SNAP_RING].kinds[0].present
	sent := fly_list(&w.peer, int(w.server.tick % FLY), 0, .S)
	for id in 0 ..< u32(w.server.max_n[0]) {
		owned := slice.contains(pk.owned[:pk.n_owned], id)
		if !id_has(pres, id) || !(owned || pk.relevant == nil || rel_has(pk.relevant, id)) { continue }
		if slice.contains(sent, id) { continue }
		if owned || track_flags(pk, id) & (FL_H | FL_P) != 0 || pk.n + pk.n_owned - owned_tracked(pk) < pk.cap {
			testing.expectf(t, false, "%s: tick %d: id %d not in a full (owned %v, %d of %d tracked)", name, tick, id, owned, pk.n, pk.cap)
			return false
		}
	}
	return true
}

@(private = "file")
quiet_run :: proc(t: ^testing.T, q: Quiet_Case) -> bool {
	IDS :: 40
	w: World
	if !testing.expect(t, world_init(t, &w, 85)) { return false }
	defer world_destroy(&w)
	for _ in 0 ..< IDS {
		id, ok := server_spawn(&w.server, 0)
		if !testing.expect(t, ok) { return false }
		new_ship(&w, id)
	}
	peer_destroy(&w.server, &w.peer)
	if !testing.expect(t, peer_init(&w.server, &w.peer, max_held = []int{q.cap, 0})) { return false }
	if q.budget > 0 {
		_, _, ok := set_budget(&w.server, &w.peer, q.budget * 60, 60, 0)
		if !testing.expect(t, ok) { return false }
	}
	pk := &w.peer.kinds[0]
	all: [IDS]u32
	none: [1]u32
	for &id, i in all { id = u32(i) }
	pk.relevant = all[:q.rel] if q.rel > 0 else nil
	w.peer.kinds[1].relevant = none[:0]
	for _ in 0 ..< 2 * FLY {
		if !testing.expect(t, server_capture(&w.server)) { return false }
		pkt, _ := server_encode(&w.server, &w.peer)
		if pkt != nil && !world_apply(t, &w, pkt) { return false }
		if !testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client))) { return false }
	}
	fulls := 0
	// Untracked here: peer_own refuses an id it can keep no room for.
	for i in 0 ..< q.owned { if !testing.expect(t, peer_own(&w.server, &w.peer, 0, u32(IDS - q.owned + i))) { return false } }
	for i in 0 ..< 40 * SNAP_RING {
		if q.rel > 0 { pk.relevant = all[(1 + i / SNAP_RING) * q.rel % (IDS - q.owned - q.rel + 1):][:q.rel] }
		if !testing.expect(t, server_capture(&w.server)) { return false }
		pkt, full := server_encode(&w.server, &w.peer)
		full = full && pkt != nil
		fulls += int(full)
		// A budget cuts a full short.
		if full && q.budget == 0 && !full_check(t, &w, q.name, i) { return false }
		if pkt != nil && q.applied && !world_apply(t, &w, pkt) { return false }
		if pk.n > q.cap {
			testing.expectf(t, false, "%s: tick %d: %d ids tracked past the hold cap %d", q.name, i, pk.n, q.cap)
			return false
		}
	}
	testing.expectf(t, fulls >= 20, "%s: %d fulls", q.name, fulls)
	// The acks return, on a clean link.
	for _ in 0 ..< 4 * SNAP_RING {
		if !testing.expect(t, server_capture(&w.server)) { return false }
		pkt, _ := server_encode(&w.server, &w.peer)
		if pkt != nil && !world_apply(t, &w, pkt) { return false }
		if !testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client))) { return false }
		if !held_check(t, &w) { return false }
	}
	want := min(q.cap, (q.rel if q.rel > 0 else IDS - q.owned) + q.owned)
	testing.expectf(t, peer_held(&w.peer, 0) == want, "%s: %d ids held, want %d", q.name, peer_held(&w.peer, 0), want)
	for o in pk.owned[:pk.n_owned] {
		testing.expectf(t, track_flags(pk, o) & FL_H != 0, "%s: owned id %d not held", q.name, o)
	}
	testing.expect_value(t, w.peer.stats.owned_late, 0)
	if want == q.rel && q.owned == 0 { return world_check(t, &w) }
	return true
}

@(test)
snap_full_hold_cap :: proc(t: ^testing.T) {
	cases := [?]Quiet_Case {
		{name = "tight", cap = 8, rel = 8},
		{name = "tight, applied", cap = 8, rel = 8, applied = true},
		{name = "loose", cap = 20, rel = 8},
		{name = "loose, applied", cap = 20, rel = 8, applied = true},
		{name = "owned", cap = 20, rel = 8, owned = 4},
		{name = "owned, tight", cap = 12, rel = 8, owned = 4},
		{name = "owned, tight, applied", cap = 12, rel = 8, owned = 4, applied = true},
		{name = "every id", cap = 8},
		{name = "every id, applied", cap = 8, applied = true},
		{name = "budget", cap = 20, rel = 8, budget = 60},
		{name = "budget, applied", cap = 20, rel = 8, budget = 60, applied = true},
	}
	for q in cases { quiet_run(t, q) }
	testing.expect_value(t, errors, 0)
}

// The same under random play: a random view within the hold cap that moves at random times, ids
// owned and let go, spawns and despawns, stretches with no packet, no ack or neither, and fulls
// forced at random times.
@(test)
snap_full_hold_cap_random :: proc(t: ^testing.T) {
	for seed in u64(0) ..< 40 {
		w: World
		if !testing.expect(t, world_init(t, &w, 900 + seed, units = 70)) { return }
		defer world_destroy(&w)
		for _ in 0 ..< 60 {
			id, ok := server_spawn(&w.server, 0)
			if !testing.expect(t, ok) { return }
			new_ship(&w, id)
		}
		cap := 1 + int(rand.uint32(w.g) % 30)
		peer_destroy(&w.server, &w.peer)
		if !testing.expect(t, peer_init(&w.server, &w.peer, max_held = []int{cap, 0})) { return }
		pk := &w.peer.kinds[0]
		rel: [64]u32
		none: [1]u32
		n_rel := 0
		pk.relevant = rel[:0]
		w.peer.kinds[1].relevant = none[:0]
		lose_pkt, lose_ack := false, false
		for i in 0 ..< 14 * SNAP_RING {
			if rand.uint32(w.g) % 48 == 0 || i == 0 {
				// Each id with the odds that fill the cap less OWNED_MAX: a list within it.
				n_rel = 0
				room := max(cap - pk.n_owned, 0)
				for id in 0 ..< u32(len(rel)) {
					if n_rel < room && int(rand.uint32(w.g) % 64) < 2 * room { rel[n_rel] = id; n_rel += 1 }
				}
			}
			if rand.uint32(w.g) % 100 == 0 { lose_pkt = !lose_pkt }
			if rand.uint32(w.g) % 100 == 0 { lose_ack = !lose_ack }
			if rand.uint32(w.g) % 40 == 0 {
				waits := w.peer.need_full
				_, _, _, forced := peer_free_held(&w.server, &w.peer, -1)
				testing.expect(t, forced != waits && w.peer.need_full)
			}
			if rand.uint32(w.g) % 16 == 0 {
				id := u32(rand.uint32(w.g) % 64)
				if pk.n_owned > 0 && rand.uint32(w.g) % 2 == 0 {
					peer_own(&w.server, &w.peer, 0, pk.owned[0], false)
				} else if pk.n_owned < OWNED_MAX && pk.n - owned_tracked(pk) + pk.n_owned < cap {
					if !testing.expect(t, peer_own(&w.server, &w.peer, 0, id)) { return }
				}
			}
			pk.relevant = rel[:n_rel]
			world_step(&w, rand.uint32(w.g) % 8 == 0)
			if !testing.expect(t, server_capture(&w.server)) { return }
			pkt, full := server_encode(&w.server, &w.peer)
			if full && pkt != nil && !full_check(t, &w, "random", int(seed) * 10000 + i) { return }
			if pkt != nil && !lose_pkt && !world_apply(t, &w, pkt) { return }
			if !lose_ack && !testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client))) { return }
			if pk.n > cap || pk.n - owned_tracked(pk) + pk.n_owned > cap {
				testing.expectf(t, false, "seed %d tick %d: %d tracked, %d owned, hold cap %d", seed, i, pk.n, pk.n_owned, cap)
				return
			}
		}
		for pk.n_owned > 0 { peer_own(&w.server, &w.peer, 0, pk.owned[0], false) }
		pk.relevant = rel[:min(n_rel, cap)]
		if !world_settle(t, &w, 4 * SNAP_RING) { return }
		testing.expect_value(t, w.peer.stats.owned_late, 0)
		if !testing.expect_value(t, errors, 0) { return }
	}
}

// RUN_IDS: a relevant list, and so the runs folded into the bit sets, whose length crosses
// RUN_IDS ids a word every tick. Both the listed and the per-id paths of the dense candidate scan
// and of or_bits run, and the client still converges to the relevant present set.
@(test)
snap_run_ids_threshold :: proc(t: ^testing.T) {
	// or_bits against one bit at a time, on both sides of the threshold.
	words: [5]u64
	want: [5]u64
	run: [RUN_IDS * len(words) + 4]u32
	for n in RUN_IDS * len(words) - 4 ..= len(run) {
		words, want = {}, {}
		for i in 0 ..< n {
			id := u32(i * 7 % (64 * len(words)))
			run[i] = id
			want[id >> 6] |= u64(1) << (id & 63)
		}
		slice.sort(run[:n])
		or_bits(words[:], run[:n])
		testing.expectf(t, words == want, "or_bits of %d ids: %v, want %v", n, words, want)
	}

	w: World
	testing.expect(t, world_init(t, &w, 91))
	defer world_destroy(&w)
	threshold := RUN_IDS * ((SHIPS + 63) / 64)
	rel := make([]u32, threshold + 4)
	defer delete(rel)
	for &id, i in rel { id = u32(i * 3) }
	l := Link{delay = 3, jitter = 2, loss = 10}
	defer link_destroy(&l)
	for i in 0 ..< 300 {
		w.peer.kinds[0].relevant = rel[:threshold - 4 + i % 9]
		if !link_tick(t, &w, &l, true, false) { return }
	}
	w.peer.kinds[0].relevant = rel[:threshold]
	for f in l.down { delete(f.pkt) }
	clear(&l.down)
	clear(&l.up)
	testing.expect(t, world_settle(t, &w, 2 * FLY))
	testing.expect_value(t, errors, 0)
}

// 1 vs N: clients of one server acked and encoded in turn on this thread, and the same clients
// of a twin server stepped in uneven ranges (some empty, more ranges than clients) over N threads,
// then replayed in range order: every packet, hold count, despawned id, free id and stat matches.
@(test)
snap_range_1_vs_n :: proc(t: ^testing.T) {
	for n in ([3]int{2, 7, 16}) { range_twin(t, n, 13) }
	range_twin(t, 3, 0)
	// In-flight mask tables of 4 slots: ops go unrecorded, and only worker_replay grows tables.
	for n in ([2]int{1, 7}) { range_twin(t, n, 13, 4) }
	// The last 200 ticks there are; each of the two servers says so once.
	for slots in ([2]int{0, 4}) {
		range_twin(t, 7, 13, slots, MAX - 200)
		errors = 0
	}
}

@(private = "file")
Range_Job :: struct {
	s:     ^Server,
	peers: []^Peer,
	acks:  []Ack,
	wk:    ^Worker,
	ok:    bool,
}

// Runs each job's server_step_range on a thread of its own.
@(private = "file")
range_run :: proc(jobs: []Range_Job) {
	ths := make([]^thread.Thread, len(jobs))
	defer delete(ths)
	for &j, i in jobs {
		ths[i] = thread.create_and_start_with_poly_data(&j, proc(j: ^Range_Job) {
			j.ok = server_step_range(j.s, j.peers, j.acks, j.wk)
		})
	}
	for th in ths {
		thread.join(th)
		thread.destroy(th)
	}
}

@(private = "file")
range_twin :: proc(t: ^testing.T, nw, np: int, slots := 0, start: u32 = 0) {
	RTT :: 3
	w: World
	testing.expect(t, world_init(t, &w, u64(70 + nw)))
	defer world_destroy(&w)
	par: Server
	testing.expect(t, server_init(&par, &w.codec, {SHIPS, UNITS}, {&w.ships, &w.units}, context.allocator, count_errors))
	defer server_destroy(&par)
	w.server.view.flight_slots, par.view.flight_slots = slots, slots
	if start != 0 {
		server_start_at(&w.server, start)
		server_start_at(&par, start)
	}
	// A tiny table holds the dense kinds' masks too, so their ops go unrecorded as well.
	w.server.view.flight_table_only, par.view.flight_table_only = slots != 0, slots != 0
	a := make([]Peer, np)
	b := make([]Peer, np)
	bp := make([]^Peer, np)
	defer { delete(a); delete(b); delete(bp) }
	rels := make([][]u32, np)
	defer { for r in rels { delete(r) }; delete(rels) }
	for i in 0 ..< np {
		held := [2]int{16 + i, 64}
		for side in ([2]^Server{&w.server, &par}) {
			p := &a[i] if side == &w.server else &b[i]
			switch i % 3 {
			case 0: testing.expect(t, peer_init(side, p))
			case 1: testing.expect(t, peer_init(side, p, 1200 * 60, 60))
			case 2: testing.expect(t, peer_init(side, p, 400 * 60, 60, 0, held[:]))
			}
		}
		bp[i] = &b[i]
		// Each client sees its own third or fifth of the ships, so the last hold on an id drops in
		// one range or another and the replay order shows in the free id queue.
		if i != np - 1 {
			r := make([dynamic]u32)
			for id in 0 ..< u32(SHIPS) {
				if (i % 2 == 1 && (id + u32(i)) % 3 == 0) || (i % 2 == 0 && (id + u32(i)) % 5 < 2) { append(&r, id) }
			}
			rels[i] = r[:]
		}
		a[i].kinds[0].relevant, b[i].kinds[0].relevant = rels[i], rels[i]
		// Some clients own ships, outside their relevant lists too, and a unit.
		if i % 3 != 0 {
			for side in ([2]^Peer{&a[i], &b[i]}) {
				for id in ([3]u32{u32(i), u32(i) + 40, 7}) { testing.expect(t, peer_own(&w.server, side, 0, id)) }
				testing.expect(t, peer_own(&w.server, side, 1, u32(i * 3)))
			}
		}
	}
	defer for i in 0 ..< np {
		peer_destroy(&w.server, &a[i])
		peer_destroy(&par, &b[i])
	}
	wks := make([]Worker, nw)
	defer { for &wk in wks { worker_destroy(&wk) }; delete(wks) }
	for &wk in wks { testing.expect(t, worker_init(&par, &wk)) }
	jobs := make([]Range_Job, nw)
	defer delete(jobs)
	acks := make([]Ack, np)
	defer delete(acks)
	sent := make([][RTT + 1]u32, np)
	defer delete(sent)
	want := make([][dynamic]u8, np)
	defer { for x in want { delete(x) }; delete(want) }
	cuts := make([]int, nw + 1)
	defer delete(cuts)
	// Uneven ranges: nw - 1 random cuts in 0 ..= np, sorted, so some ranges are empty.
	split :: proc(w: ^World, cuts: []int, np: int) {
		cuts[0], cuts[len(cuts) - 1] = 0, np
		for &c in cuts[1:len(cuts) - 1] { c = int(rand.uint32(w.g) % u32(np + 1)) }
		slice.sort(cuts)
	}
	stale_seen := false
	for tick in 1 ..= 200 {
		if !testing.expect(t, errors == 0) { return }
		// Acks RTT ticks late, about a quarter of the older packets lost.
		for i in 0 ..< np {
			n := sent[i][(tick + 1) % (RTT + 1)]
			acks[i] = {newest = n, mask = rand.uint32(w.g) | rand.uint32(w.g)}
		}
		// Client 0 goes silent past the ring: its acked tick goes stale, then moves on.
		if np > 0 && tick >= 50 && tick < 150 { acks[0] = {} }
		world_step(&w, true, false, &par)
		testing.expect(t, server_capture(&w.server))
		testing.expect(t, server_capture(&par))
		for i in 0 ..< np {
			// server_step_range takes newest 0 as no ack queued and skips it.
			if acks[i].newest != 0 { testing.expect(t, server_ack(&w.server, &a[i], acks[i])) }
			pkt, full := server_encode(&w.server, &a[i])
			clear(&want[i])
			append(&want[i], ..pkt)
			sent[i][tick % (RTT + 1)] = par.tick if pkt != nil else 0
			_ = full
		}
		split(&w, cuts, np)
		for &j, r in jobs { j = {s = &par, peers = bp[cuts[r]:cuts[r + 1]], acks = acks[cuts[r]:cuts[r + 1]], wk = &wks[r]} }
		before: [64]int
		for i in 0 ..< np { before[i] = len(b[i].kinds[0].flight.keys) + len(b[i].kinds[1].flight.keys) << 32 }
		range_run(jobs)
		for i in 0 ..< np {
			now_slots := len(b[i].kinds[0].flight.keys) + len(b[i].kinds[1].flight.keys) << 32
			if !testing.expectf(t, now_slots == before[i], "tick %d, client %d: a table grew during the ranges", tick, i) { return }
		}
		for &j in jobs {
			testing.expect(t, j.ok)
			worker_replay(&par, j.wk)
		}
		for i in 0 ..< np {
			for k in 0 ..< 2 {
				fa, fb := &a[i].kinds[k].flight, &b[i].kinds[k].flight
				if !testing.expectf(t, slice.equal(fa.keys, fb.keys) && fa.unrec == fb.unrec && !b[i].want_grow, "tick %d, client %d, kind %d: in-flight tables differ", tick, i, k) { return }
			}
		}
		for i in 0 ..< np {
			if !testing.expectf(t, slice.equal(b[i].pkt, want[i][:]), "%d workers, tick %d, client %d: %d B, want %d B", nw, tick, i, len(b[i].pkt), len(want[i])) { return }
		}
		// The ranges' since refs, replayed, are the serial ones (peer_refs).
		ma, mb := &w.server.view.main, &par.view.main
		if !testing.expectf(t, ma.refs == mb.refs && ma.stale == mb.stale && w.server.view.oldest == par.view.oldest, "%d workers, tick %d: since refs differ", nw, tick) { return }
		stale_seen ||= ma.stale > 0
		for &j in jobs { if !testing.expectf(t, j.wk.refs == {} && j.wk.stale == 0, "%d workers, tick %d: a worker kept refs past its replay", nw, tick) { return } }
		for k in 0 ..< 2 {
			if !testing.expectf(t, slice.equal(par.view.holds[k], w.server.view.holds[k]) && slice.equal(par.view.waiting[k], w.server.view.waiting[k]), "%d workers, tick %d, kind %d: holds differ", nw, tick, k) { return }
			ia, ib := &w.server.ids[k], &par.ids[k]
			if !testing.expectf(t, ia.head == ib.head && ia.nfree == ib.nfree && slice.equal(ia.queue, ib.queue) && slice.equal(ia.freed, ib.freed), "%d workers, tick %d, kind %d: free ids differ", nw, tick, k) { return }
		}
	}
	testing.expect_value(t, par.stats, w.server.stats)
	if np > 0 { testing.expectf(t, stale_seen, "%d workers: no ref went stale", nw) }
	unrecorded := 0
	for i in 0 ..< np {
		testing.expect_value(t, b[i].stats, a[i].stats)
		unrecorded += b[i].stats.unrecorded
	}
	if slots != 0 { testing.expectf(t, unrecorded > 0, "%d workers: no op went unrecorded", nw) }
	testing.expect_value(t, errors, 2 if start != 0 else 0)
}

// Owned ids under a budget far too small for the rest, two of them outside the relevant list:
// each goes the tick it changes, and the other ids lag.
@(test)
snap_owned :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 91))
	defer world_destroy(&w)
	for _ in 0 ..< 60 { world_step(&w, true, false, nil, 0) }
	peer_destroy(&w.server, &w.peer)
	testing.expect(t, peer_init(&w.server, &w.peer, 3000, 60))
	// Ships: two odd ids, which the even-only relevant list lacks, and an even one; one unit.
	ships: [dynamic]u32
	defer delete(ships)
	rel: [dynamic]u32
	defer delete(rel)
	for id in 0 ..< u32(SHIPS) {
		if !id_has(w.server.ids[0].present, id) { continue }
		if id % 2 == 0 { append(&rel, id) }
		if len(ships) < 3 && (id % 2 == 1 || len(ships) == 2) { append(&ships, id) }
	}
	unit := u32(0)
	for !id_has(w.server.ids[1].present, unit) { unit += 1 }
	testing.expect_value(t, len(ships), 3)
	w.peer.kinds[0].relevant = rel[:]
	for id in ships { testing.expect(t, peer_own(&w.server, &w.peer, 0, id)) }
	testing.expect(t, peer_own(&w.server, &w.peer, 1, unit))
	// Off and on again keeps the list sorted and unique.
	testing.expect(t, peer_own(&w.server, &w.peer, 0, ships[1], false))
	testing.expect(t, peer_own(&w.server, &w.peer, 0, ships[1]))
	testing.expect(t, peer_own(&w.server, &w.peer, 0, ships[1]))
	testing.expect_value(t, w.peer.kinds[0].n_owned, 3)
	testing.expect(t, !peer_own(&w.server, &w.peer, 0, u32(SHIPS)))
	lagged, low := 0, 0
	for tick in 1 ..= 120 {
		world_step(&w, false)
		for id in ships { w.ships[id].pos.x = clamp(w.ships[id].pos.x + 0.5, -4096, 4096) if tick % 2 == 0 else w.ships[id].pos.x - 0.25 }
		w.units[unit].hp = f32(tick % 1000)
		testing.expect(t, server_capture(&w.server))
		pkt, _ := server_encode(&w.server, &w.peer)
		if !testing.expectf(t, pkt != nil, "tick %d: no packet", tick) { return }
		if !world_apply(t, &w, pkt) { return }
		testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
		for id in ships {
			d := abs(w.got_ships[id].pos.x - w.ships[id].pos.x)
			if !testing.expectf(t, d <= 0.006, "tick %d: owned ship %d at %v, want %v", tick, id, w.got_ships[id].pos.x, w.ships[id].pos.x) { return }
		}
		if !testing.expectf(t, w.got_units[unit].hp == w.units[unit].hp, "tick %d: owned unit %d hp %v, want %v", tick, unit, w.got_units[unit].hp, w.units[unit].hp) { return }
		for id in rel { lagged += int(abs(w.got_ships[id].pos.x - w.ships[id].pos.x) > 0.006) }
		low = min(low, w.peer.credit)
	}
	testing.expectf(t, lagged > 0, "the budget sent every ship")
	// The owned ops alone passed the budget: trims kept them, and the credit went below zero.
	testing.expectf(t, w.peer.stats.trims > 0 && low < 0, "%d trims, credit down to %d", w.peer.stats.trims, low)
	testing.expect_value(t, w.peer.stats.owned_late, 0)
	testing.expect_value(t, errors, 0)
}

// Owned ids in deltas under a budget the other changes saturate (every id changes each tick),
// with the owned ops alone well inside it: the walk reserves the owned ops' estimate before the
// rest, so every owned op goes the tick it is due, and once est_scale has settled (from tick 15)
// at most a quarter of the packets pass the budget and are trimmed, the credit never below zero.
// A single est_scale learned from the last packet still overshoots on some ticks as the op mix
// varies; without the reserve every packet is trimmed, and learning from a trimmed packet against
// the untrimmed estimate (sel_used) trims about half. Two owned ships and one owned unit are
// outside the relevant lists, one of each inside.
@(test)
snap_owned_delta :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 93))
	defer world_destroy(&w)
	for _ in 0 ..< 60 { world_step(&w, true, false, nil, 0) }
	peer_destroy(&w.server, &w.peer)
	testing.expect(t, peer_init(&w.server, &w.peer, 16000, 60))
	owned: [2][dynamic]u32
	rel: [2][dynamic]u32
	defer for k in 0 ..< 2 { delete(owned[k]); delete(rel[k]) }
	for k in 0 ..< 2 {
		ids := &w.server.ids[k]
		for id in 0 ..< u32(ids.max_n) {
			if !id_has(ids.present, id) { continue }
			if id % 2 == 0 { append(&rel[k], id) }
			if len(owned[k]) < 3 - k && (id % 2 == 1 || len(owned[k]) == 2 - k) { append(&owned[k], id) }
		}
		testing.expect_value(t, len(owned[k]), 3 - k)
		w.peer.kinds[k].relevant = rel[k][:]
		for id in owned[k] { testing.expect(t, peer_own(&w.server, &w.peer, k, id)) }
	}
	TICKS :: 120
	lagged, low, trims := 0, 0, 0
	for tick in 1 ..= TICKS {
		if tick == 15 { trims = w.peer.stats.trims }
		world_step(&w, false, change = 100)
		for id in owned[0] { w.ships[id].pos.x = clamp(w.ships[id].pos.x + 0.5, -4096, 4096) if tick % 2 == 0 else w.ships[id].pos.x - 0.25 }
		for id in owned[1] { w.units[id].hp = f32(tick % 1000) }
		testing.expect(t, server_capture(&w.server))
		pkt, _ := server_encode(&w.server, &w.peer)
		if !testing.expectf(t, pkt != nil, "tick %d: no packet", tick) { return }
		if !world_apply(t, &w, pkt) { return }
		testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
		for id in owned[0] {
			d := abs(w.got_ships[id].pos.x - w.ships[id].pos.x)
			if !testing.expectf(t, d <= 0.006, "tick %d: owned ship %d at %v, want %v", tick, id, w.got_ships[id].pos.x, w.ships[id].pos.x) { return }
		}
		for id in owned[1] {
			if !testing.expectf(t, w.got_units[id].hp == w.units[id].hp, "tick %d: owned unit %d hp %v, want %v", tick, id, w.got_units[id].hp, w.units[id].hp) { return }
		}
		for id in rel[0] { lagged += int(abs(w.got_ships[id].pos.x - w.ships[id].pos.x) > 0.006) }
		if tick >= 15 { low = min(low, w.peer.credit) }
	}
	// Saturated: ships lag.
	testing.expectf(t, lagged > 0, "the budget sent every ship: not saturated")
	trims = w.peer.stats.trims - trims
	testing.expectf(t, trims <= (TICKS - 14) / 4 && low >= 0, "from tick 15: %d trims of %d ticks, credit down to %d", trims, TICKS - 14, low)
	testing.expect_value(t, w.peer.stats.owned_late, 0)
	testing.expect_value(t, errors, 0)
}

// A codec with more kinds than KINDS_MAX is refused at server and client init, before any fixed
// per-kind array is sized: the flight masks, the commit's op offsets and sel_used's per-tag counts.
@(test)
snap_kinds_max :: proc(t: ^testing.T) {
	cd: Codec
	cd.kinds = make([]Kind, KINDS_MAX + 1)
	defer delete(cd.kinds)
	max_n: [KINDS_MAX + 1]int
	src: [KINDS_MAX + 1]rawptr
	for k in 0 ..< KINDS_MAX + 1 { max_n[k], src[k] = 1, &max_n[k] }
	errors = 0
	s: Server
	testing.expect(t, !server_init(&s, &cd, max_n[:], src[:], context.allocator, count_errors))
	testing.expect_value(t, errors, 1)
	c: Client
	testing.expect(t, !client_init(&c, &cd, max_n[:], src[:], context.allocator, count_errors))
	testing.expect_value(t, errors, 2)
}

// A codec with exactly KINDS_MAX kinds (the unit kind, KINDS_MAX times) sends a full that trims,
// then saturated deltas, then converges. Each kind but the last spawns a few ids and the last
// spawns N, so the full's kept prefix (wire order) ends inside the last kind: its ops carry the
// top tags, up to KINDS_MAX * len(Op) - 1, which index the end of sel_used's counts (on the trim,
// and on every packet in a debug build) and of commit_ops' offsets; the peer's flight masks fill
// every slot.
@(test)
snap_kinds_at_max :: proc(t: ^testing.T) {
	N :: 1024
	FEW :: 4
	TICKS :: 120
	base, ok := test_codec()
	if !testing.expect(t, ok) { return }
	kinds: [KINDS_MAX]Kind
	order: [KINDS_MAX]int
	for k in 0 ..< KINDS_MAX { kinds[k], order[k] = base.kinds[1], k }
	cd := base
	cd.kinds, cd.wire_order = kinds[:], order[:]
	src, got: [KINDS_MAX]#soa[]Test_Unit
	sp, gp: [KINDS_MAX]rawptr
	max_n: [KINDS_MAX]int
	for k in 0 ..< KINDS_MAX {
		src[k], got[k] = make(#soa[]Test_Unit, N), make(#soa[]Test_Unit, N)
		sp[k], gp[k], max_n[k] = &src[k], &got[k], N
	}
	defer for k in 0 ..< KINDS_MAX {
		delete(src[k])
		delete(got[k])
	}
	errors = 0
	s: Server
	c: Client
	p: Peer
	if !testing.expect(t, server_init(&s, &cd, max_n[:], sp[:], context.allocator, count_errors)) { return }
	defer server_destroy(&s)
	if !testing.expect(t, peer_init(&s, &p, 16000, 60)) { return }
	defer peer_destroy(&s, &p)
	if !testing.expect(t, client_init(&c, &cd, max_n[:], gp[:], context.allocator, count_errors)) { return }
	defer client_destroy(&c)
	r := rand.create(151)
	g := rand.default_random_generator(&r)
	live: [KINDS_MAX]int
	for k in 0 ..< KINDS_MAX {
		live[k] = N if k == KINDS_MAX - 1 else FEW
		for _ in 0 ..< live[k] {
			id, sok := server_spawn(&s, k)
			if !testing.expect(t, sok) { return }
			u := Test_Unit{hp = f32_in(g, 0, 1000), kind = u8(rand.uint32(g)), alive = true}
			for i in 0 ..< 3 { u.pos[i] = f32_in(g, -4096, 4096) }
			src[k][id] = u
		}
	}
	fulls := 0
	for tick in 0 ..< TICKS + 200 {
		if tick < TICKS {
			for k in 0 ..< KINDS_MAX {
				for id in 0 ..< live[k] { if rand.uint32(g) % 2 == 0 { src[k][id].pos[0] = f32_in(g, -4096, 4096) } }
			}
		}
		if !testing.expect(t, server_capture(&s)) { return }
		pkt, full := server_encode(&s, &p)
		fulls += int(full)
		if tick == 0 { testing.expectf(t, full && p.stats.trims == 1, "tick 0: full %v, %d trims", full, p.stats.trims) }
		if pkt == nil { continue }
		if !testing.expect_value(t, client_apply(&c, pkt), Refusal.None) { return }
		if !testing.expect(t, server_ack(&s, &p, client_ack(&c))) { return }
	}
	testing.expect_value(t, fulls, 1)
	for k in 0 ..< KINDS_MAX {
		for id in 0 ..< live[k] {
			if got[k][id] != src[k][id] {
				testing.expectf(t, false, "kind %d id %d: client %v, server %v", k, id, got[k][id], src[k][id])
				return
			}
		}
	}
	testing.expect_value(t, errors, 0)
}

// OWNED_MAX owned ids in each kind, with the hold list full of other ids and every packet past
// the budget's share: each owned row is exact every tick, none goes late, and an owned-only packet stays
// within owned_bits. peer_own refuses, logged, an id past OWNED_MAX and an untracked id the hold
// list has no room kept for.
@(test)
snap_owned_full :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 93))
	defer world_destroy(&w)
	for _ in 0 ..< 60 { world_step(&w, true, false, nil, 0) }
	peer_destroy(&w.server, &w.peer)
	HOLD :: 16
	// No budget for the first full, which then fills the hold lists at once.
	testing.expect(t, peer_init(&w.server, &w.peer, 0, 60, 0, {HOLD, HOLD}))
	// The highest present ids of each kind, which the walk from the lowest id reaches last.
	owned: [2][OWNED_MAX]u32
	spare: [2]u32 // a present id of each kind, not owned
	for k in 0 ..< 2 {
		ids := &w.server.ids[k]
		n := 0
		for id := u32(ids.max_n - 1); n <= OWNED_MAX; id -= 1 {
			if !id_has(ids.present, id) { continue }
			if n < OWNED_MAX { owned[k][n] = id } else { spare[k] = id }
			n += 1
		}
		for id in owned[k] { testing.expect(t, peer_own(&w.server, &w.peer, k, id)) }
	}
	testing.expect(t, !peer_own(&w.server, &w.peer, 0, spare[0]))
	testing.expect_value(t, errors, 1)
	big, filled := 0, 0
	for tick in 1 ..= 120 {
		if tick == 2 {
			_, _, ok := set_budget(&w.server, &w.peer, 9000, 60, 0)
			testing.expect(t, ok)
		}
		world_step(&w, false)
		for k in 0 ..< 2 {
			for id in owned[k] {
				if k == 0 {
					w.ships[id].pos.x = clamp(w.ships[id].pos.x + 0.5, -4096, 4096) if tick % 2 == 0 else w.ships[id].pos.x - 0.25
					w.ships[id].vel.y = f32(tick % 40)
					w.ships[id].yaw += 0.3
					w.ships[id].team = Test_Team(tick % 3)
				} else {
					w.units[id].pos.z = f32(tick % 64)
					w.units[id].hp = f32(tick % 1000)
				}
			}
		}
		testing.expect(t, server_capture(&w.server))
		owned_seen_bits = -1
		pkt, _ := server_encode(&w.server, &w.peer)
		if !testing.expectf(t, pkt != nil, "tick %d: no packet", tick) { return }
		ob := owned_bits(&w.server, &w.peer)
		if !testing.expectf(t, 0 < owned_seen_bits && owned_seen_bits <= ob, "tick %d: the owned ops take %d bits alone, owned_bits says %d", tick, owned_seen_bits, ob) { return }
		most := max(w.peer.cap - w.peer.overhead, ob)
		if !testing.expectf(t, len(pkt) * 8 <= most, "tick %d: %d bits, past %d", tick, len(pkt) * 8, most) { return }
		if !world_apply(t, &w, pkt) { return }
		testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
		for id in owned[0] {
			got, want := w.got_ships[id], w.ships[id]
			if !testing.expectf(t, abs(got.pos.x - want.pos.x) <= 0.006 && got.vel.y == want.vel.y && got.team == want.team, "tick %d: owned ship %d is %v, want %v", tick, id, got, want) { return }
		}
		for id in owned[1] {
			got, want := w.got_units[id], w.units[id]
			if !testing.expectf(t, got.hp == want.hp && got.pos.z == want.pos.z, "tick %d: owned unit %d is %v, want %v", tick, id, got, want) { return }
		}
		full := true
		for &pk in w.peer.kinds { full &= pk.n == pk.cap }
		filled += int(full)
		big += int(len(pkt) * 8 > (w.peer.cap - w.peer.overhead) * 3 / 4)
	}
	testing.expectf(t, filled > 60 && big > 60 && w.peer.stats.trims > 0, "hold lists full %d ticks, packets near the cap %d, %d trims", filled, big, w.peer.stats.trims)
	testing.expect_value(t, w.peer.stats.owned_late, 0)
	testing.expect_value(t, w.server.stats.owned_late, 0)
	// The hold lists are full: ownership moved from a tracked id to an untracked one has no room.
	for k in 0 ..< 2 {
		testing.expect(t, peer_own(&w.server, &w.peer, k, owned[k][0], false))
		testing.expect(t, !peer_own(&w.server, &w.peer, k, spare[k]))
		testing.expect(t, peer_own(&w.server, &w.peer, k, owned[k][0]))
	}
	testing.expect_value(t, errors, 3)
	errors = 0
}

// OWNED_MAX owned ids of each kind change in one tick and then rest, their acks held back for ten
// ticks, with every other id moving and a budget far too small: all of them go again in each packet
// until the ack, never late and never past owned_bits, so the client has them from the first packet
// that arrives. Then none of them goes.
@(test)
snap_owned_unacked :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 94))
	defer world_destroy(&w)
	for _ in 0 ..< 60 { world_step(&w, true, false, nil, 0) }
	peer_destroy(&w.server, &w.peer)
	testing.expect(t, peer_init(&w.server, &w.peer, 0, 60, 0))
	owned: [2][OWNED_MAX]u32
	ships: [OWNED_MAX]type_of(w.ships[0])
	units: [OWNED_MAX]type_of(w.units[0])
	for k in 0 ..< 2 {
		n := 0
		for id := u32(w.server.ids[k].max_n - 1); n < OWNED_MAX; id -= 1 {
			if !id_has(w.server.ids[k].present, id) { continue }
			owned[k][n] = id
			n += 1
			testing.expect(t, peer_own(&w.server, &w.peer, k, id))
		}
	}
	for id, i in owned[0] { ships[i] = w.ships[id] }
	for id, i in owned[1] { units[i] = w.units[id] }
	ROUND, HELD :: 16, 10
	EMPTY :: (SNAP_HEADER_BITS + 2 + 7) / 8 * 8 // a packet with no op, in whole bytes
	again := 0
	// The first round takes the full at join and the one that follows a new budget.
	for tick in 0 ..< 11 * ROUND {
		if tick == 1 {
			_, _, ok := set_budget(&w.server, &w.peer, 9000, 60, 0)
			testing.expect(t, ok)
		}
		at := tick % ROUND
		world_step(&w, false)
		for i in 0 ..< OWNED_MAX {
			if at == 1 && tick > ROUND {
				ships[i].pos.x = f32(tick + i)
				ships[i].vel.y = f32(tick % 40 + i)
				ships[i].score += 1
				units[i].hp = f32(tick + i)
			}
			w.ships[owned[0][i]], w.units[owned[1][i]] = ships[i], units[i]
		}
		if !testing.expect(t, server_capture(&w.server)) { return }
		owned_seen_bits = -1
		pkt, _ := server_encode(&w.server, &w.peer)
		if tick >= ROUND {
			ob := owned_bits(&w.server, &w.peer)
			due := at >= 1 && at <= HELD
			if !testing.expectf(t, (owned_seen_bits > EMPTY) == due && owned_seen_bits <= ob, "tick %d: the owned ops take %d bits, due %v, owned_bits says %d", tick, owned_seen_bits, due, ob) { return }
			again += int(due && at > 1)
		}
		// nil: no owned op due, and no credit.
		if pkt == nil { continue }
		// The packet the change goes in first is lost.
		if at == 1 && tick > ROUND { continue }
		if !world_apply(t, &w, pkt) { return }
		if tick < ROUND || at == 0 || at >= HELD { testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client))) }
		for i in 0 ..< OWNED_MAX {
			s, u := w.got_ships[owned[0][i]], w.got_units[owned[1][i]]
			if !testing.expectf(t, abs(s.pos.x - ships[i].pos.x) <= 0.006 && s.vel.y == ships[i].vel.y && s.score == ships[i].score, "tick %d: owned ship %d is %v, want %v", tick, i, s, ships[i]) { return }
			if !testing.expectf(t, abs(u.hp - units[i].hp) <= 0.06, "tick %d: owned unit %d is %v, want %v", tick, i, u, units[i]) { return }
		}
	}
	testing.expect_value(t, again, 10 * (HELD - 1))
	testing.expect_value(t, w.peer.stats.fulls, 2)
	testing.expect(t, w.peer.stats.trims > 0)
	testing.expect_value(t, w.peer.stats.owned_late, 0)
	testing.expect_value(t, w.server.stats.owned_late, 0)
	testing.expect_value(t, errors, 0)
}

// owned_bits holds for a wide kind (many lanes and fields, near every bit of a row changing each
// tick) with owned ids spread over the id space: the owned ops of each packet, encoded alone, take
// at most owned_bits. And peer_own refuses exactly the id that would pass the limit.
@(test)
snap_owned_bound :: proc(t: ^testing.T) {
	codec, ok := wide_codec()
	testing.expect(t, ok)
	W, U :: 4096, 4096
	wide := make(#soa[]Test_Wide, W)
	defer delete(wide)
	units := make(#soa[]Test_Unit, U)
	defer delete(units)
	got_wide := make(#soa[]Test_Wide, W)
	defer delete(got_wide)
	for &e in wide { e.r0, e.r1 = 1, 1 }
	got_units := make(#soa[]Test_Unit, U)
	defer delete(got_units)
	max_n := []int{W, U}
	errors = 0
	s: Server
	testing.expect(t, server_init(&s, &codec, max_n, {&wide, &units}, context.allocator, count_errors))
	defer server_destroy(&s)
	c: Client
	testing.expect(t, client_init(&c, &codec, max_n, {&got_wide, &got_units}, context.allocator, count_errors))
	defer client_destroy(&c)
	r := rand.create(17)
	g := rand.default_random_generator(&r)
	for k in 0 ..< 2 {
		for _ in 0 ..< max_n[k] {
			_, sok := server_spawn(&s, k)
			testing.expect(t, sok)
		}
	}
	p: Peer
	testing.expect(t, peer_init(&s, &p, 3000, 60))
	defer peer_destroy(&s, &p)
	owned: [2][OWNED_MAX]u32
	for k in 0 ..< 2 {
		for i in 0 ..< OWNED_MAX {
			owned[k][i] = u32(i * (max_n[k] - 1) / (OWNED_MAX - 1))
			testing.expect(t, peer_own(&s, &p, k, owned[k][i]))
		}
	}
	quat :: proc(g: rand.Generator) -> quaternion128 {
		q := [4]f32{f32_in(g, -1, 1), f32_in(g, -1, 1), f32_in(g, -1, 1), f32_in(g, -1, 1)}
		q /= math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
		return transmute(quaternion128)q
	}
	raw :: proc(g: rand.Generator) -> f32 { return f32_in(g, -1, 1) * 3e38 }
	for tick in 1 ..= 60 {
		// Every id changes some; the owned ids change in every field, to values far apart.
		for id in 0 ..< W { wide[id].h0 = raw(g) }
		for id in 0 ..< U { units[id].hp = f32_in(g, 0, 1000) }
		for id in owned[0] {
			e := &wide[id]
			for &v in ([]^[3]f32{&e.p0, &e.p1, &e.p2, &e.p3}) { for c in 0 ..< 3 { v[c] = f32_in(g, -100000, 100000) } }
			e.r0, e.r1 = quat(g), quat(g)
			for &v in ([]^f32{&e.h0, &e.h1, &e.h2, &e.h3, &e.h4, &e.h5, &e.h6, &e.h7}) { v^ = raw(g) }
			for &v in ([]^i32{&e.s0, &e.s1, &e.s2, &e.s3, &e.s4, &e.s5, &e.s6, &e.s7}) { v^ = i32(rand.uint32(g)) }
			e.team = Test_Team((int(e.team) + 1) % 3)
			e.flags = transmute(bit_set[Test_Flag; u8])(transmute(u8)e.flags ~ 0x1f)
			e.alive = !e.alive
		}
		for id in owned[1] {
			u := &units[id]
			for c in 0 ..< 3 { u.pos[c] = f32_in(g, -4096, 4096) }
			u.kind += 1
			u.alive = !u.alive
		}
		testing.expect(t, server_capture(&s))
		owned_seen_bits = -1
		pkt, _ := server_encode(&s, &p)
		if !testing.expectf(t, pkt != nil, "tick %d: no packet", tick) { return }
		ob := owned_bits(&s, &p)
		if !testing.expectf(t, 0 < owned_seen_bits && owned_seen_bits <= ob, "tick %d: the owned ops take %d bits alone, owned_bits says %d", tick, owned_seen_bits, ob) { return }
		if !testing.expect_value(t, client_apply(&c, pkt), Refusal.None) { return }
		testing.expect(t, server_ack(&s, &p, client_ack(&c)))
		for id in owned[0] { if !testing.expectf(t, got_wide[id] == wide[id], "tick %d: owned wide %d differs", tick, id) { return } }
		for id in owned[1] { if !testing.expectf(t, got_units[id] == units[id], "tick %d: owned unit %d differs", tick, id) { return } }
	}
	testing.expect_value(t, p.stats.owned_late, 0)
	testing.expect_value(t, errors, 0)
	// The limit: the bound of 5 owned ids of kind 0 (none of kind 1). The 6th is refused, logged.
	q: Peer
	testing.expect(t, peer_init(&s, &q))
	defer peer_destroy(&s, &q)
	for i in 0 ..< 5 { testing.expect(t, peer_own(&s, &q, 0, owned[0][i])) }
	s.view.owned_bits_max = owned_bits(&s, &q)
	testing.expect(t, owned_bits(&s, &q, 0) > s.view.owned_bits_max)
	testing.expect(t, !peer_own(&s, &q, 0, owned[0][5]))
	testing.expect_value(t, q.kinds[0].n_owned, 5)
	testing.expect_value(t, errors, 1)
	// One off makes room for exactly one.
	testing.expect(t, peer_own(&s, &q, 0, owned[0][0], false))
	testing.expect(t, peer_own(&s, &q, 0, owned[0][5]))
	testing.expect(t, !peer_own(&s, &q, 0, owned[0][6]))
	testing.expect_value(t, errors, 2)
	errors = 0
}

// The snapshot header carries the slack set on the peer to the client, SLACK_NONE and the clamp
// ends included.
@(test)
snap_slack :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 31))
	defer world_destroy(&w)
	slacks := [?]i8{SLACK_NONE, 0, 5, -3, 127, -127}
	for s in slacks {
		w.peer.slack = s
		world_step(&w, true)
		server_capture(&w.server)
		pkt, _ := server_encode(&w.server, &w.peer)
		testing.expect_value(t, client_apply(&w.client, pkt), Refusal.None)
		testing.expect_value(t, w.client.slack, s)
		testing.expect(t, world_check(t, &w))
		testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
	}
}

// The masks field by field: ships of which most change hp, few score and half heat send a flag per
// id and field, and the client holds what the server does. Every tenth tick all change alike and
// share one mask, and every tenth from the fifth each half changes its own fields, whose two masks
// are smaller id by id than as planes. Every prefix of the first packet is refused.
@(test)
snap_mask_planes :: proc(t: ^testing.T) {
	N :: 100
	w: World
	testing.expect(t, world_init(t, &w, 33))
	defer world_destroy(&w)
	s := &w.server
	for _ in 0 ..< N {
		id, ok := server_spawn(s, 0)
		testing.expect(t, ok)
		new_ship(&w, id)
		w.ships[id].hp, w.ships[id].score, w.ships[id].heat = 0, 0, 0
	}
	testing.expect(t, server_capture(s))
	pkt, full := server_encode(s, &w.peer)
	testing.expect(t, full && pkt != nil)
	if !world_apply(t, &w, pkt) { return }
	testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	r := u32(1)
	for step in 0 ..< 40 {
		for id in 0 ..< N {
			r = r * 1664525 + 1013904223
			sh := &w.ships[id]
			if step % 10 == 4 {
				if id < N / 2 { sh.hp += 1 } else { sh.score += 1; sh.heat += 1 }
				continue
			}
			if step % 10 == 9 || r >> 24 < 230 { sh.hp += 1 }
			if step % 10 == 9 || r >> 16 & 255 < 20 { sh.score += 1 }
			if step % 10 == 9 || r >> 8 & 1 == 0 { sh.heat += 1 }
		}
		testing.expect(t, server_capture(s))
		pkt, full = server_encode(s, &w.peer)
		if !testing.expect(t, !full && pkt != nil) { return }
		if step == 0 {
			for cut in 0 ..< len(pkt) {
				testing.expectf(t, client_apply(&w.client, pkt[:cut]) != .None, "%d of %d bytes taken", cut, len(pkt))
			}
		}
		mask_forms = {}
		if !world_apply(t, &w, pkt) { return }
		want: [Mask_Form]int
		want[.Shared if step % 10 == 9 else .Each if step % 10 == 4 else .Planes] = 1
		testing.expect_value(t, mask_forms, want)
		testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
		if !world_check(t, &w) { return }
	}
}

// Changed ids by their place among the held rows: 59 units scattered over 1000 ids, most of them
// changing, some despawned and others spawned, a third of the packets and of the acks lost. Every
// packet that arrives is taken, and once none is lost the client holds what the server does.
@(test)
snap_changed_by_place :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 77))
	defer world_destroy(&w)
	s := &w.server
	for _ in 0 ..< UNITS { _, ok := server_spawn(s, 1); testing.expect(t, ok) }
	for id in 0 ..< u32(UNITS) {
		if id % 17 == 3 { new_unit(&w, id) } else { server_despawn(s, 1, id) }
	}
	z := new(Sizes)
	defer free(z)
	held, spawned, applied := 59, 0, 0
	held_lists = 0
	for step in 0 ..< 400 {
		quiet := step >= 390
		for id in 0 ..< u32(UNITS) {
			if quiet || !id_has(s.ids[1].present, id) { continue }
			roll := rand.uint32(w.g) % 100
			if roll < 2 { server_despawn(s, 1, id); held -= 1; continue }
			if roll < 80 { w.units[id].hp = f32_in(w.g, 0, 1000) }
		}
		for ; held < 58; held += 1 {
			id, ok := server_spawn(s, 1)
			if !ok { break } // every free id was given up a moment ago
			new_unit(&w, id)
			spawned += 1
		}
		testing.expect(t, server_capture(s))
		pkt, _ := server_encode(s, &w.peer)
		if pkt == nil { continue } // a full is on its way
		if !quiet && step > 0 && rand.uint32(w.g) % 3 == 0 { continue }
		if !testing.expect(t, size_snapshot(z, &w.codec, {SHIPS, UNITS}, pkt)) { return }
		if !world_apply(t, &w, pkt) { return }
		applied += 1
		if quiet || rand.uint32(w.g) % 3 != 0 { testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client))) }
	}
	testing.expect(t, world_check(t, &w))
	testing.expect(t, spawned > 0)
	testing.expectf(t, applied > 200 && held_lists > applied / 2, "%d of %d packets by place", held_lists, applied)
}

// track_next finds what a search of the whole list finds, for runs that wrap, ids not in the list and
// lists shorter and longer than its first look.
@(test)
snap_track_next :: proc(t: ^testing.T) {
	r := rand.create(79)
	g := rand.default_random_generator(&r)
	ids: [300]u32
	for round in 0 ..< 400 {
		pk := Peer_Kind{ids = ids[:], n = round % 20 if round < 200 else rand.int_max(300, g)}
		every := 1 + rand.uint32(g) % 6
		at: u32
		for i in 0 ..< pk.n { at += 1 + rand.uint32(g) % every; ids[i] = at }
		most := at + 3
		walk: Track_Walk
		for lap in 0 ..< 3 {
			stride := 1 + rand.uint32(g) % 40
			for id := u32(lap); id < most; id += 1 + rand.uint32(g) % stride {
				want, found := slice.binary_search(ids[:pk.n], id)
				testing.expect_value(t, track_next(&pk, &walk, id), want if found else -1)
			}
		}
	}
}

// changed_get by itself: the ids a packet despawns are not among the held, and form 1 is refused in
// a full, with another count of held rows than the client's, and cut short.
@(test)
snap_changed_get :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 78))
	defer world_destroy(&w)
	c := &w.client
	m := c.maps[1]
	at, held, scratch: [(UNITS + 63) / 64]u64
	out: [UNITS]u32
	for id in 0 ..< u32(UNITS) { if id % 7 == 2 { at[id >> 6] |= 1 << (id & 63) } }
	held = at
	gone := []u32{9, 702}
	for id in gone { held[id >> 6] &~= 1 << (id & 63) }
	want := []u32{2, 16, 65, 695, 996}
	picks := [?]u32{695, 996, 2, 16, 65}
	buf: [64]u8
	bw := bits.writer(buf[:])
	bits.held_put(&bw, held[:], picks[:], m.bits, scratch[:])
	testing.expect(t, slice.equal(picks[:], want))
	size := bits.written(&bw)
	count, ok := bits.finish(&bw)
	testing.expect(t, ok)
	pkt := buf[:count]
	r := bits.reader(pkt)
	n, got := changed_get(c, m, UNITS, at[:], gone, &r, out[:])
	testing.expect(t, got && !r.bad)
	testing.expect(t, slice.equal(out[:n], want))
	testing.expect_value(t, r.pos, size)
	r = bits.reader(pkt)
	_, got = changed_get(c, m, UNITS, nil, nil, &r, out[:])
	testing.expect(t, !got, "a full with changed ids")
	r = bits.reader(pkt)
	_, got = changed_get(c, m, UNITS, at[:], gone[:1], &r, out[:])
	testing.expect(t, !got, "a row more held than the packet says")
	r = bits.reader(pkt[:4])
	_, got = changed_get(c, m, UNITS, at[:], gone, &r, out[:])
	testing.expect(t, !got || r.bad, "a set cut short")
	for word in c.bits { testing.expect_value(t, word, 0) }
}

// planes_put and planes_get by themselves, against the masks: every count around the words' edges,
// split between S and C, fields past 32 and past 56, and masks that agree on a field or not at
// all. A C id with no field is refused, an S id with none is not; a cut code is refused, and the
// scratch is clear after each.
@(test)
snap_planes_edges :: proc(t: ^testing.T) {
	MAX :: 200
	masks, back: [MAX]u64
	s_ids, c_ids: [MAX]u32
	words: [8 * 4]u64
	flags: [4]u64
	buf: [MAX * 9 + 64]u8
	clear :: proc(w: []u64) -> bool {
		for v in w { if v != 0 { return false } }
		return true
	}
	r := u64(7)
	for f in ([?]int{1, 3, 8, 9, 31, 33, 57, 64}) {
		for n in ([?]int{1, 2, 7, 8, 9, 63, 64, 65, 127, 128, 129, MAX}) {
			for shape in 0 ..< 4 {
				ns := (n * shape) / 3
				all := ~u64(0) >> uint(64 - f)
				for i in 0 ..< n {
					r = r * 6364136223846793005 + 1442695040888963407
					a := r >> 7 ~ r >> 31
					r = r * 6364136223846793005 + 1442695040888963407
					b := r >> 9 ~ r >> 37
					switch shape {
					case 0: masks[i] = a
					case 1: masks[i] = a & b & (b >> 13)
					case 2: masks[i] = a | b | (b >> 13)
					case 3: masks[i] = 0x5555_5555_5555_5555 | (a if i % 40 == 3 else 0)
					}
					masks[i] &= all
					id := u32((i * 77) % n) if n % 7 != 0 && n % 11 != 0 else u32(i)
					if i < ns { s_ids[i] = id } else { c_ids[i - ns] = id }
				}
				for id in c_ids[:n - ns] { if masks[id] == 0 { masks[id] = 1 } }
				w := bits.writer(buf[:])
				planes_put(&w, masks[:], s_ids[:ns], c_ids[:n - ns], f, words[:])
				testing.expect(t, clear(words[:]))
				total := bits.written(&w)
				size, ok := bits.finish(&w)
				testing.expect(t, ok)
				sc := Kind_Scratch{s = s_ids[:], c = c_ids[:], ns = ns, nc = n - ns, masks = back[:]}
				back = ~u64(0)
				rd := bits.reader(buf[:size])
				testing.expect_value(t, planes_get(&rd, &sc, f, flags[:]), Fault.None)
				testing.expect_value(t, rd.pos, total)
				testing.expect(t, clear(flags[:]))
				testing.expectf(t, mem.compare(mem.slice_to_bytes(back[:n]), mem.slice_to_bytes(masks[:n])) == 0, "%d fields, %d ids, shape %d", f, n, shape)
				rd = bits.reader(buf[:size])
				rd.end = total - 1
				testing.expect_value(t, planes_get(&rd, &sc, f, flags[:]), Fault.Truncated)
				testing.expect(t, clear(flags[:]))
				// No field of one id: a C id's is refused, an S id's is not.
				i := n / 2
				masks[s_ids[i] if i < ns else c_ids[i - ns]] = 0
				w = bits.writer(buf[:])
				planes_put(&w, masks[:], s_ids[:ns], c_ids[:n - ns], f, words[:])
				size, _ = bits.finish(&w)
				rd = bits.reader(buf[:size])
				testing.expect_value(t, planes_get(&rd, &sc, f, flags[:]), Fault.None if i < ns else Fault.Mask)
				testing.expect(t, clear(flags[:]))
				// A field whose gaps leave the ids is refused, though every bit was there.
				w = bits.writer(buf[:])
				bits.put(&w, 0b110, 3)
				bits.gamma_put(&w, 1)
				bits.put(&w, 0, 5)
				bits.egk_put(&w, u32(n), 0)
				for _ in 1 ..< f { bits.put(&w, 0b11, 2) }
				size, _ = bits.finish(&w)
				rd = bits.reader(buf[:size])
				testing.expect_value(t, planes_get(&rd, &sc, f, flags[:]), Fault.Mask)
				testing.expect(t, !rd.bad && clear(flags[:]))
			}
		}
	}
}

// The shared mask form: every changed ship moves the same fields, so one mask goes for all of
// them; that mask zeroed is refused as .Mask, as a per-id C mask of 0 is.
@(test)
snap_shared_mask :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 31))
	defer world_destroy(&w)
	s := &w.server
	for _ in 0 ..< 8 {
		id, ok := server_spawn(s, 0)
		testing.expect(t, ok)
		new_ship(&w, id)
	}
	testing.expect(t, server_capture(s))
	pkt, full := server_encode(s, &w.peer)
	testing.expect(t, full && pkt != nil)
	testing.expect_value(t, client_apply(&w.client, pkt), Refusal.None)
	testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
	for id in 0 ..< 8 { w.ships[id].pos.x += 1 }
	testing.expect(t, server_capture(s))
	pkt, full = server_encode(s, &w.peer)
	testing.expect(t, !full && pkt != nil)
	at := shared_mask_at
	if !testing.expect(t, at > 0) { return }
	bad := make([]u8, len(pkt))
	defer delete(bad)
	copy(bad, pkt)
	for b in at ..< at + s.codec.kinds[0].fields { bad[b / 8] &~= 1 << uint(b % 8) }
	testing.expect_value(t, client_apply(&w.client, bad), Refusal.Malformed)
	testing.expect_value(t, w.client.stats.faults[.Mask], 1)
	testing.expect_value(t, client_apply(&w.client, pkt), Refusal.None)
	testing.expect_value(t, errors, 0)
}

// A full takes every spawn that fits (part F): more units than one packet holds, at the widest
// values, at join and again after a lost flight with a stale est_scale, under the message cap
// alone and under a budget's. The full stays within the cap, and holds every unit or leaves less
// room than one more op takes. Owned ids spread over the ids, past any full's room among them,
// all go in every full: the owned reserve holds at the full's lowest scale.
@(test)
snap_full_fill :: proc(t: ^testing.T) {
	N :: 12000
	for cfg in 0 ..< 2 {
		w: World
		testing.expect(t, world_init(t, &w, 131 + u64(cfg), units = N))
		defer world_destroy(&w)
		s := &w.server
		limit := endpoint.MAX_MESSAGE * 8
		if cfg == 1 {
			cap, clamped, ok := set_budget(s, &w.peer, 20000 * 60, 60, 0)
			testing.expect(t, ok && !clamped)
			limit = cap * 8
		}
		for i in 0 ..< N {
			id, ok := server_spawn(s, 1)
			testing.expect(t, ok)
			sg: f32 = -1 if i & 1 == 0 else 1
			w.units[id] = Test_Unit{pos = {4096 * sg, -4096 * sg, 4096 * sg}, hp = 1000, kind = 255, alive = true}
		}
		OWNED :: [?]u32{0, 1777, 5003, 9001, 11998, 11999}
		for id in OWNED { testing.expect(t, peer_own(s, &w.peer, 1, id)) }
		head := SNAP_HEADER_BITS + len(s.codec.kinds) + 7
		ent := packet_floor(s, 0) - head
		for pass in 0 ..< 2 {
			if pass == 1 {
				// Deltas carry what the first full left; then the flight is lost with est_scale
				// stale from them.
				for _ in 0 ..< 4 {
					testing.expect(t, server_capture(s))
					pkt, _ := server_encode(s, &w.peer)
					if pkt != nil { testing.expect(t, world_apply(t, &w, pkt)) }
					testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
				}
				w.peer.est_scale = 1
				lose_flight(s, main_worker(s), &w.peer, s.tick)
			}
			testing.expect(t, server_capture(s))
			pkt, full := server_encode(s, &w.peer)
			testing.expectf(t, full && pkt != nil, "cfg %d pass %d: no full", cfg, pass)
			testing.expectf(t, len(pkt) * 8 <= limit, "cfg %d pass %d: a full of %d bytes, cap %d", cfg, pass, len(pkt), limit / 8)
			testing.expect(t, world_apply(t, &w, pkt))
			carried := 0
			for id in 0 ..< u32(N) { carried += int(id_has(client_present(&w.client, 1), id)) }
			for id in OWNED {
				testing.expectf(t, id_has(client_present(&w.client, 1), id), "cfg %d pass %d: owned unit %d not in the full", cfg, pass, id)
			}
			testing.expectf(t, carried == N || len(pkt) * 8 + ent > limit,
				"cfg %d pass %d: the full of %d bytes holds %d of %d units, room for more", cfg, pass, len(pkt), carried, N)
			testing.expect(t, server_ack(s, &w.peer, client_ack(&w.client)))
		}
		testing.expect_value(t, errors, 0)
	}
}

// Tests only: a copy of everything a refused packet must leave alone in c.
@(private = "file")
Client_Copy :: struct {
	cur, arena: [2][]u8,
	rec:        [2][SNAP_RING]Record,
	spare:      [2]int,
	present:    [2][SNAP_RING][]u64,
	ticks:      [SNAP_RING]u32,
	newest:     u32,
	applied:    u32,
	slack:      i8,
}

@(private = "file")
client_copy :: proc(c: ^Client) -> (cc: Client_Copy) {
	for k in 0 ..< 2 {
		cc.cur[k] = clone_bytes(c.hist[k].cur)
		cc.arena[k] = clone_bytes(c.hist[k].arena)
		cc.rec[k] = c.hist[k].rec
		cc.spare[k] = c.hist[k].spare
		for &sn, i in c.ring { cc.present[k][i] = clone_words(sn.kinds[k].present) }
	}
	for &sn, i in c.ring { cc.ticks[i] = sn.tick }
	cc.newest, cc.applied, cc.slack = c.newest, c.applied, c.slack
	return
}

@(private = "file")
clone_bytes :: proc(b: []u8) -> []u8 {
	d := make([]u8, len(b))
	copy(d, b)
	return d
}

@(private = "file")
clone_words :: proc(b: []u64) -> []u64 {
	d := make([]u64, len(b))
	copy(d, b)
	return d
}

@(private = "file")
client_copy_free :: proc(cc: ^Client_Copy) {
	for k in 0 ..< 2 {
		delete(cc.cur[k])
		delete(cc.arena[k])
		for p in cc.present[k] { delete(p) }
	}
}

@(private = "file")
client_same :: proc(t: ^testing.T, c: ^Client, cc: ^Client_Copy, what: string) -> bool {
	for k in 0 ..< 2 {
		h := &c.hist[k]
		if !testing.expectf(t, mem.compare(h.cur, cc.cur[k]) == 0, "%s: kind %d: newest block changed", what, k) { return false }
		// The spare slot is the refused packet's scratch; every other slot is a ring tick's record.
		for j in 0 ..= SNAP_RING {
			if j == h.spare { continue }
			a, b := h.arena[j * h.slot:][:h.slot], cc.arena[k][j * h.slot:][:h.slot]
			if !testing.expectf(t, mem.compare(a, b) == 0, "%s: kind %d: record slot %d changed", what, k, j) { return false }
		}
		if !testing.expectf(t, h.rec == cc.rec[k] && h.spare == cc.spare[k], "%s: kind %d: record table changed", what, k) { return false }
		for &sn, i in c.ring {
			if !testing.expectf(t, mem.compare(mem.slice_to_bytes(sn.kinds[k].present), mem.slice_to_bytes(cc.present[k][i])) == 0, "%s: kind %d: ring %d presence changed", what, k, i) { return false }
		}
	}
	for &sn, i in c.ring {
		if !testing.expectf(t, sn.tick == cc.ticks[i], "%s: ring %d tick changed", what, i) { return false }
	}
	return testing.expectf(t, c.newest == cc.newest && c.applied == cc.applied && c.slack == cc.slack, "%s: newest, applied or slack changed", what)
}

// A refused packet leaves the client bit-identical: its newest blocks, records, record table,
// ring and acks (the spare slot is scratch). The packets are deltas on a base older than the newest tick (each C
// is gathered from the records) and are refused at their last kind, truncated, or after every
// kind decoded, a trailing byte. A client that did not put the overwritten rows back fails.
@(test)
client_rollback_exact :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 31))
	defer world_destroy(&w)
	world_step(&w, true)
	server_capture(&w.server)
	full, is_full := server_encode(&w.server, &w.peer)
	testing.expect(t, is_full)
	// A twin that never sees a refused packet: the client must match it after every tick.
	twin: Client
	twin_ships := make(#soa[]Test_Ship, SHIPS)
	twin_units := make(#soa[]Test_Unit, UNITS)
	defer delete(twin_ships)
	defer delete(twin_units)
	testing.expect(t, client_init(&twin, &w.codec, {SHIPS, UNITS}, {&twin_ships, &twin_units}, context.allocator))
	defer client_destroy(&twin)
	testing.expect_value(t, client_apply(&w.client, full), Refusal.None)
	testing.expect_value(t, client_apply(&twin, full), Refusal.None)
	testing.expect(t, world_check(t, &w))
	server_ack(&w.server, &w.peer, {1, 0})
	old_base := 0 // deltas on a base older than the newest tick
	for tick in u32(2) ..= 12 {
		world_step(&w, true)
		server_capture(&w.server)
		pkt, f := server_encode(&w.server, &w.peer)
		testing.expect(t, !f)
		buf := make([]u8, len(pkt) + 1)
		defer delete(buf)
		copy(buf, pkt)
		r := bits.reader(pkt)
		_ = bits.get(&r, 32 + SNAP_SLACK_BITS)
		old_base += int(tick - bits.get(&r, SNAP_BACK_BITS) < w.client.newest)
		if tick > 2 {
			buf[len(pkt)] = 0x5a
			for cut in ([2]int{len(pkt) - 1, len(pkt) + 1}) {
				cc := client_copy(&w.client)
				defer client_copy_free(&cc)
				testing.expect_value(t, client_apply(&w.client, buf[:cut]), Refusal.Malformed)
				if !client_same(t, &w.client, &cc, "refused") { return }
			}
		}
		// Acks go out every third tick: the deltas between are on a base older than the newest.
		testing.expect_value(t, client_apply(&w.client, buf[:len(pkt)]), Refusal.None)
		testing.expect_value(t, client_apply(&twin, buf[:len(pkt)]), Refusal.None)
		tc := client_copy(&twin)
		defer client_copy_free(&tc)
		if !client_same(t, &w.client, &tc, "against the twin") { return }
		for id in 0 ..< SHIPS {
			if !testing.expectf(t, w.got_ships[id] == twin_ships[id], "tick %d ship %d: %v != %v", tick, id, w.got_ships[id], twin_ships[id]) { return }
		}
		for id in 0 ..< UNITS {
			if !testing.expectf(t, w.got_units[id] == twin_units[id], "tick %d unit %d: %v != %v", tick, id, w.got_units[id], twin_units[id]) { return }
		}
		if tick % 3 == 0 { server_ack(&w.server, &w.peer, client_ack(&w.client)) }
	}
	testing.expect(t, w.client.stats.faults[.Range] > 0 && w.client.stats.faults[.Truncated] > 0)
	testing.expectf(t, old_base >= 5, "%d deltas on an older base", old_base)
}

// A whole view with the dense kinds' in-flight masks in the dense form against the same view with
// them in hash tables big enough that no op goes unrecorded: the same packets, byte for byte, and
// the same stats, through churn, ownership, held ids, budgets and lost acks.
@(test)
snap_dense_vs_table :: proc(t: ^testing.T) {
	RTT :: 3
	NP :: 7
	w: World
	testing.expect(t, world_init(t, &w, 91))
	defer world_destroy(&w)
	tab: Server
	testing.expect(t, server_init(&tab, &w.codec, {SHIPS, UNITS}, {&w.ships, &w.units}, context.allocator, count_errors))
	defer server_destroy(&tab)
	// 4096 slots hold every id of either kind under half full.
	tab.view.flight_slots, tab.view.flight_table_only = 4096, true
	a: [NP]Peer
	b: [NP]Peer
	rels: [NP][dynamic]u32
	defer for r in rels { delete(r) }
	for i in 0 ..< NP {
		held := [2]int{16 + i, 64}
		for side in ([2]^Server{&w.server, &tab}) {
			p := &a[i] if side == &w.server else &b[i]
			switch i % 3 {
			case 0: testing.expect(t, peer_init(side, p))
			case 1: testing.expect(t, peer_init(side, p, 1200 * 60, 60))
			case 2: testing.expect(t, peer_init(side, p, 400 * 60, 60, 0, held[:]))
			}
		}
		if i != NP - 1 {
			for id in 0 ..< u32(SHIPS) {
				if (i % 2 == 1 && (id + u32(i)) % 3 == 0) || (i % 2 == 0 && (id + u32(i)) % 5 < 2) { append(&rels[i], id) }
			}
			a[i].kinds[0].relevant, b[i].kinds[0].relevant = rels[i][:], rels[i][:]
		}
		if i % 3 != 0 {
			for side in ([2]^Peer{&a[i], &b[i]}) {
				for id in ([3]u32{u32(i), u32(i) + 40, 7}) { testing.expect(t, peer_own(&w.server, side, 0, id)) }
				testing.expect(t, peer_own(&w.server, side, 1, u32(i * 3)))
			}
		}
	}
	defer for i in 0 ..< NP {
		peer_destroy(&w.server, &a[i])
		peer_destroy(&tab, &b[i])
	}
	dense_kinds := 0
	for k in 0 ..< 2 {
		pa, pb := &a[0].kinds[k], &b[0].kinds[k]
		if pa.dense { dense_kinds += 1 }
		testing.expectf(t, (pa.fd.width != 0) == pa.dense && pb.fd.width == 0 && len(pb.flight.keys) == 4096, "kind %d: in-flight forms not as set", k)
	}
	if !testing.expect(t, dense_kinds > 0) { return }
	sent: [NP][RTT + 1]u32
	peak := 0
	for tick in 1 ..= 300 {
		if !testing.expect(t, errors == 0) { return }
		world_step(&w, true, false, &tab)
		testing.expect(t, server_capture(&w.server))
		testing.expect(t, server_capture(&tab))
		for i in 0 ..< NP {
			// Acks RTT ticks late, about a quarter of the older packets lost.
			n := sent[i][(tick + 1) % (RTT + 1)]
			ack := Ack{newest = n, mask = rand.uint32(w.g) | rand.uint32(w.g)}
			if n != 0 {
				testing.expect(t, server_ack(&w.server, &a[i], ack))
				testing.expect(t, server_ack(&tab, &b[i], ack))
			}
			pa, _ := server_encode(&w.server, &a[i])
			pb, _ := server_encode(&tab, &b[i])
			if !testing.expectf(t, slice.equal(pa, pb), "tick %d, client %d: %d B dense, %d B table", tick, i, len(pa), len(pb)) { return }
			sent[i][tick % (RTT + 1)] = tab.tick if pa != nil else 0
			for k in 0 ..< 2 {
				pk, pt := &a[i].kinds[k], &b[i].kinds[k]
				if pk.fd.width == 0 { continue }
				if !testing.expectf(t, pk.fd.n == pt.flight.n, "tick %d, client %d, kind %d: %d ids in flight dense, %d in the table", tick, i, k, pk.fd.n, pt.flight.n) { return }
				peak = max(peak, pk.fd.n)
			}
		}
	}
	testing.expect_value(t, tab.stats, w.server.stats)
	for i in 0 ..< NP {
		testing.expect_value(t, b[i].stats, a[i].stats)
		testing.expect_value(t, b[i].stats.unrecorded, 0)
	}
	testing.expectf(t, peak > 0, "no dense id was ever in flight")
	testing.expect_value(t, errors, 0)
}

// The since refs (peer_refs) against what the clients hold: every count at least zero, the counts
// summing to the live clients' held ticks, each held tick one the server set, and each still in the
// ring at or above the capture's oldest.
@(private = "file")
refs_check :: proc(t: ^testing.T, s: ^Server, peers: []Peer, live: []bool, tick: int) -> bool {
	v, m := &s.view, &s.view.main
	sum := m.stale
	for c in m.refs {
		if !testing.expectf(t, c >= 0, "tick %d: a ref count below zero", tick) { return false }
		sum += c
	}
	if !testing.expectf(t, m.stale >= 0, "tick %d: stale below zero", tick) { return false }
	want: i32
	for &p, i in peers {
		if !live[i] { continue }
		if !testing.expectf(t, p.held == {p.acked, p.cands_tick}, "tick %d, client %d: holds %v for %d, %d", tick, i, p.held, p.acked, p.cands_tick) { return false }
		ticks: [2 + FLY]u32
		ticks[0], ticks[1] = p.acked, p.cands_tick
		copy(ticks[2:], p.fly_tick[:])
		for h in ticks {
			if h == 0 { continue }
			want += 1
			if !testing.expectf(t, h <= s.tick && (h >= v.oldest || s.tick - h >= SNAP_RING), "tick %d, client %d: holds %d, oldest %d", tick, i, h, v.oldest) { return false }
		}
	}
	return testing.expectf(t, sum == want, "tick %d: %d refs counted, %d held", tick, sum, want)
}

// A whole churn view with since kept only from the oldest tick a client reads against the same view
// with since kept for the whole ring: the same packets, byte for byte, and the same stats, through
// lossy acks, a client acking 60 ticks late, one silent past the ring, hostile acks (future,
// ancient, repeated, out of order, of a tick never sent), and clients leaving and joining; the
// refs checked every tick, and zero once every client is gone.
@(test)
snap_since_refs_vs_full :: proc(t: ^testing.T) {
	NP :: 6
	LAG :: 60
	w: World
	testing.expect(t, world_init(t, &w, 77))
	defer world_destroy(&w)
	full: Server
	testing.expect(t, server_init(&full, &w.codec, {SHIPS, UNITS}, {&w.ships, &w.units}, context.allocator, count_errors))
	defer server_destroy(&full)
	full.view.since_full_ring = true
	a: [NP]Peer
	b: [NP]Peer
	live: [NP]bool
	join :: proc(t: ^testing.T, w: ^World, full: ^Server, a, b: ^Peer, live: ^bool) {
		testing.expect(t, peer_init(&w.server, a))
		testing.expect(t, peer_init(full, b))
		live^ = true
	}
	leave :: proc(w: ^World, full: ^Server, a, b: ^Peer, live: ^bool) {
		peer_destroy(&w.server, a)
		peer_destroy(full, b)
		live^ = false
	}
	for i in 0 ..< NP - 1 { join(t, &w, &full, &a[i], &b[i], &live[i]) }
	defer for i in 0 ..< NP { if live[i] { leave(&w, &full, &a[i], &b[i], &live[i]) } }
	sent: [NP][LAG + 1]u32
	stale_seen := false
	for tick in 1 ..= 400 {
		if !testing.expect(t, errors == 0) { return }
		world_step(&w, true, false, &full)
		testing.expect(t, server_capture(&w.server))
		testing.expect(t, server_capture(&full))
		// Client 4 leaves and joins again; client 5 joins late.
		switch tick {
		case 100: leave(&w, &full, &a[4], &b[4], &live[4])
		case 130: join(t, &w, &full, &a[4], &b[4], &live[4])
		case 150: join(t, &w, &full, &a[5], &b[5], &live[5])
		}
		for i in 0 ..< NP {
			if !live[i] { continue }
			acks: [5]Ack
			na := 0
			switch i {
			case 0, 4, 5: // three ticks late, about a quarter of the older packets lost
				if n := sent[i][(tick + LAG - 3) % (LAG + 1)]; n != 0 {
					acks[0] = {newest = n, mask = rand.uint32(w.g) | rand.uint32(w.g)}
					na = 1
				}
			case 1: // LAG ticks late
				if n := sent[i][(tick + 1) % (LAG + 1)]; n != 0 { acks[0], na = {newest = n, mask = ~u32(0)}, 1 }
			case 2: // silent for ticks 50 ..< 150, past the ring
				if tick < 50 || tick >= 150 {
					if n := sent[i][(tick + LAG - 2) % (LAG + 1)]; n != 0 { acks[0], na = {newest = n, mask = ~u32(0)}, 1 }
				}
			case 3: // hostile; encoded on odd ticks only, so even ticks were never sent
				st := u32(w.server.tick)
				acks[0] = {newest = st + 5, mask = ~u32(0)} // future
				acks[1] = {newest = 1, mask = ~u32(0)} // ancient
				acks[2] = {newest = st - 1 if st % 2 == 0 else st - 2, mask = ~u32(0)} // never sent; wraps: at tick 1
				if n := sent[i][(tick + LAG - 4) % (LAG + 1)]; n != 0 {
					acks[3] = {newest = n, mask = rand.uint32(w.g)}
					acks[4] = acks[3] // repeated
				}
				if o := sent[i][(tick + LAG - 9) % (LAG + 1)]; o != 0 && tick % 5 == 0 { acks[4] = {newest = o, mask = 0} } // out of order
				na = 5
			}
			for ack in acks[:na] {
				ra := server_ack(&w.server, &a[i], ack)
				rb := server_ack(&full, &b[i], ack)
				if !testing.expectf(t, ra == rb, "tick %d, client %d: ack %v taken %v, %v", tick, i, ack, ra, rb) { return }
			}
			sent[i][tick % (LAG + 1)] = 0
			if i == 3 && tick % 2 == 0 { continue }
			pa, _ := server_encode(&w.server, &a[i])
			pb, _ := server_encode(&full, &b[i])
			if !testing.expectf(t, slice.equal(pa, pb), "tick %d, client %d: %d B refs, %d B full ring", tick, i, len(pa), len(pb)) { return }
			sent[i][tick % (LAG + 1)] = w.server.tick if pa != nil else 0
		}
		if !refs_check(t, &w.server, a[:], live[:], tick) { return }
		stale_seen ||= w.server.view.main.stale > 0
		testing.expect_value(t, full.view.oldest, 0)
	}
	testing.expect(t, stale_seen) // the late and silent clients held ticks past the ring
	testing.expect(t, w.server.view.oldest > w.server.tick - SNAP_RING) // ... and since was trimmed
	testing.expect_value(t, full.stats, w.server.stats)
	for i in 0 ..< NP { testing.expect_value(t, b[i].stats, a[i].stats) }
	for i in 0 ..< NP { if live[i] { leave(&w, &full, &a[i], &b[i], &live[i]) } }
	testing.expect(t, server_capture(&w.server))
	testing.expect_value(t, w.server.view.main.stale, 0)
	for c in w.server.view.main.refs { testing.expect_value(t, c, 0) }
	testing.expect_value(t, w.server.view.oldest, w.server.tick)
}

// A held id's age counts from its own despawn: 0 before the next capture, one more each capture,
// and from the new despawn once the id was freed, reused and despawned again. An id no client
// holds has none.
@(test)
snap_despawned_age :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 86))
	defer world_destroy(&w)
	s, p := &w.server, &w.peer
	sync :: proc(t: ^testing.T, w: ^World, ack: bool) -> bool {
		testing.expect(t, server_capture(&w.server)) or_return
		pkt, _ := server_encode(&w.server, &w.peer)
		if !ack || pkt == nil { return true }
		return testing.expect(t, server_ack(&w.server, &w.peer, Ack{newest = w.server.tick}))
	}
	free, _ := server_spawn(s, 1)
	testing.expect(t, server_despawn(s, 1, free)) // never sent
	testing.expect_value(t, held_despawned_age(s), 0)
	first, _ := server_spawn(s, 0)
	new_ship(&w, first)
	later, _ := server_spawn(s, 1)
	new_unit(&w, later)
	for _ in 0 ..< 4 { if !sync(t, &w, true) { return } }
	start := s.tick
	// Ids are taken in turn: despawn and spawn until the first comes round again.
	id, rounds := first, 0
	for {
		testing.expect(t, server_despawn(s, 0, id))
		testing.expect_value(t, held_despawned_age(s), 0)
		if rounds > 0 && id == first { break }
		for _ in 0 ..< 4 { if !sync(t, &w, true) { return } }
		testing.expect_value(t, held_despawned_age(s), 0)
		ok: bool
		id, ok = server_spawn(s, 0)
		if !testing.expect(t, ok) { return }
		new_ship(&w, id)
		for _ in 0 ..< 4 { if !sync(t, &w, true) { return } }
		rounds += 1
	}
	testing.expect(t, int(s.tick - start) > 8 * (SHIPS - 1))
	other: Peer // holds nothing
	testing.expect(t, peer_init(s, &other))
	defer peer_destroy(s, &other)
	masks :: proc(p: ^Peer) -> (n: int) { // ids with a C or D+S in flight
		for pk in p.kinds { n += int(pk.fd.n) + int(pk.flight.n) }
		return
	}
	for i in 1 ..= 20 {
		w.units[later].hp = f32(i)
		if i == 10 { testing.expect(t, server_despawn(s, 1, later)) } // the oldest still counts
		if !sync(t, &w, false) { return }
		testing.expect_value(t, held_despawned_age(s), i)
		age, kind, at := oldest_waiting(s, p)
		testing.expect(t, age == i && kind == 0 && at == first)
	}
	// Past the limit, and only then, p takes a full, once; the other client does not. Its ack of
	// that full, not of the delta before it, frees both ids.
	_, _, _, forced := peer_free_held(s, p, 20)
	testing.expect(t, !forced && !p.need_full && masks(p) > 0)
	age, kind, at, _ := peer_free_held(s, p, 19)
	testing.expect(t, age == 20 && kind == 0 && at == first && p.need_full)
	_, _, _, forced = peer_free_held(s, p, 19)
	testing.expect(t, !forced)
	_, _, _, forced = peer_free_held(s, &other, 19)
	testing.expect(t, !forced && !other.need_full)
	testing.expect_value(t, s.stats.held_late, 1)
	testing.expect(t, masks(p) == 0)
	testing.expect(t, server_ack(s, p, Ack{newest = s.tick}))
	testing.expect_value(t, held_despawned_age(s), 20)
	testing.expect_value(t, s.stats.bad_acks, 0)
	testing.expect(t, server_capture(s))
	_, full := server_encode(s, p)
	testing.expect(t, full)
	testing.expect(t, server_ack(s, p, Ack{newest = s.tick}))
	testing.expect_value(t, held_despawned_age(s), 0)
	testing.expect(t, held_despawned(s, 0) == 0 && held_despawned(s, 1) == 0 && !p.need_full)
}

// How long an honest client holds a despawned id under 30 percent loss both ways, with heavy churn
// and a tight budget: under 5 s, half of what Netsync sends a full snapshot for (ACK_LIMIT_S).
@(test)
snap_despawned_age_honest :: proc(t: ^testing.T) {
	RATE :: 60
	worst: [4]int
	for q, i in ([4]struct { bps: int, delay, jitter: u32 }{{24000, 4, 2}, {9000, 4, 2}, {9000, 12, 3}, {6000, 12, 3}}) {
		w: World
		testing.expect(t, world_init(t, &w, 870 + u64(i)))
		defer world_destroy(&w)
		_, clamped, ok := set_budget(&w.server, &w.peer, q.bps, RATE, 17)
		testing.expectf(t, ok && !clamped, "%d bytes a second", q.bps)
		l := Link{delay = q.delay, jitter = q.jitter, loss = 30}
		defer link_destroy(&l)
		for _ in 0 ..< 3000 {
			if !link_tick(t, &w, &l, true, false) { return }
			worst[i] = max(worst[i], held_despawned_age(&w.server))
		}
		testing.expectf(t, w.peer.stats.ops[.D] > 1500, "%d despawns sent", w.peer.stats.ops[.D])
		testing.expectf(t, worst[i] > 0 && worst[i] < 5 * RATE, "%v: an id held %d ticks", q, worst[i])
	}
	log.infof("a despawned id held at most %v ticks", worst)
}

// One tick of a world whose server takes the marks of gone ids off after the encode, as
// Netsync.server_tick does.
@(private = "file")
sweep_tick :: proc(t: ^testing.T, w: ^World) {
	s := &w.server
	testing.expect(t, server_capture(s))
	pkt, _ := server_encode(s, &w.peer)
	if s.despawned { peer_sweep_owned(s, &w.peer) }
	s.despawned = false
	if pkt != nil && world_apply(t, w, pkt) { server_ack(s, &w.peer, client_ack(&w.client)) }
}

// An owned mark goes with its entity: the despawn reaches the client, and the entity that gets the
// id next is not the client's. The marks of entities spawned in the tick of a despawn stay, one
// spawned and despawned inside one tick leaves none, and a client that fires more shots than
// OWNED_MAX over time is never refused.
@(test)
test_owned_marks_go :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 91))
	defer world_destroy(&w)
	s, p := &w.server, &w.peer
	none: [1]u32
	p.kinds[0].relevant = none[:0]
	p.kinds[1].relevant = none[:0]
	spawn :: proc(t: ^testing.T, w: ^World) -> u32 {
		id, ok := server_spawn(&w.server, 0)
		testing.expect(t, ok)
		new_ship(w, id)
		return id
	}
	old := spawn(t, &w)
	testing.expect(t, peer_own(s, p, 0, old))
	for _ in 0 ..< 5 { sweep_tick(t, &w) }
	testing.expect_value(t, peer_held(p, 0), 1)

	// In one tick: the owned one goes, a new one takes its mark, and a third comes and goes.
	testing.expect(t, server_despawn(s, 0, old))
	testing.expect(t, !server_live(s, 0, old))
	fresh := spawn(t, &w)
	testing.expect(t, fresh != old && server_live(s, 0, fresh))
	testing.expect(t, peer_own(s, p, 0, fresh))
	brief := spawn(t, &w)
	testing.expect(t, peer_own(s, p, 0, brief))
	testing.expect(t, server_despawn(s, 0, brief))
	sweep_tick(t, &w)
	testing.expect_value(t, p.kinds[0].n_owned, 1)
	testing.expect_value(t, p.kinds[0].owned[0], fresh)
	for _ in 0 ..< 4 { sweep_tick(t, &w) }
	testing.expect_value(t, peer_held(p, 0), 1)
	testing.expect(t, w.seen[0][fresh] && !w.seen[0][old] && !w.seen[0][brief])

	// Shots, one a tick, each gone two ticks later: never more than 3 marks of the 8.
	shots: [2]u32
	for i in 0 ..< 3 * OWNED_MAX {
		if i >= 2 { testing.expect(t, server_despawn(s, 0, shots[i % 2])) }
		shots[i % 2] = spawn(t, &w)
		testing.expectf(t, peer_own(s, p, 0, shots[i % 2]), "shot %d refused", i)
		sweep_tick(t, &w)
	}
	testing.expect_value(t, p.kinds[0].n_owned, 3)

	// Spawn until the first id comes round: the client, not its owner, never gets it.
	back := false
	for _ in 0 ..< 2 * SHIPS {
		id := spawn(t, &w)
		sweep_tick(t, &w)
		back = id == old
		if back { break }
	}
	testing.expect(t, back)
	for _ in 0 ..< 5 { sweep_tick(t, &w) }
	testing.expect(t, !w.seen[0][old])
	testing.expect_value(t, peer_held(p, 0), 3)
	testing.expect_value(t, errors, 0)
}

// A game with clients that come and go, over links that lose, delay and reorder: each case draws
// its own history cap, flight list, workers and clients from its number. No packet may be
// refused but as stale, what the server holds for a client is what the client has after every ack, and once
// the game rests every client ends with exactly what it should see.
SOAK_CASES :: 60
SOAK_TICKS :: 1000 // of play, per case
SOAK_REST  :: 200 // ticks a client may take to end up equal, on a clean link

@(private = "file")
SOAK_PEERS :: 6

@(private = "file")
Soak_Packet :: struct {
	at:   int, // the tick it arrives
	pkt:  []u8,
	full: bool, // on the reliable channel: late, never lost
}

@(private = "file")
Soak_Ack :: struct {
	at:  int,
	ack: Ack,
}

@(private = "file")
Soak_Peer :: struct {
	on:                  bool,
	p:                   Peer,
	c:                   Client,
	ships:               #soa[]Test_Ship,
	units:               #soa[]Test_Unit,
	down:                [dynamic]Soak_Packet,
	up:                  [dynamic]Soak_Ack,
	rel:                 [2][dynamic]u32, // relevant ids, ascending
	all:                 [2]bool, // no relevance set: every id
	loss, delay, jitter: int, // percent, and ticks
	mute, noack:         int, // nothing passes, and no ack leaves, before this tick
	budget:              int,
}

// How often the cases took each path, so that a soak that stops taking one fails. No_Baseline has
// no count: the server's deltas are against what the client acked, so none is expected.
@(private = "file")
Soak_Count :: struct { applied, stale, forced, budgets, owned, leaves: int }

@(private = "file")
Soak :: struct {
	w:       World, // peer, client and the client's slots unused
	peers:   []Soak_Peer,
	live:    [SOAK_PEERS]^Peer, // this tick's clients, and their acks
	acks:    [SOAK_PEERS]Ack,
	workers: []Worker, // none: server_encode for each client in turn
	threads: bool, // each worker's range on a thread of its own
	seed:    int,
	tick:    int,
	count:   Soak_Count,
}

@(private = "file")
soak_chance :: proc(so: ^Soak, one_in: int) -> bool { return rand.int_max(one_in, so.w.g) == 0 }

@(private = "file")
soak_pick :: proc(so: ^Soak, v: ..int) -> int { return v[rand.int_max(len(v), so.w.g)] }

@(private = "file")
soak_init :: proc(t: ^testing.T, so: ^Soak, seed: int) -> bool {
	w := &so.w
	so.seed = seed
	w.codec, _ = test_codec()
	w.ships, w.units = make(#soa[]Test_Ship, SHIPS), make(#soa[]Test_Unit, UNITS)
	w.r = rand.create(u64(seed))
	w.g = rand.default_random_generator(&w.r)
	so.peers = make([]Soak_Peer, SOAK_PEERS)
	for &q in so.peers { q.ships, q.units = make(#soa[]Test_Ship, SHIPS), make(#soa[]Test_Unit, UNITS) }
	cap_bytes := soak_pick(so, 0, 0, 400_000)
	s := &w.server
	if !testing.expect(t, server_init(s, &w.codec, {SHIPS, UNITS}, {&w.ships, &w.units}, context.allocator, count_errors, true, cap_bytes)) { return false }
	s.view.flight_slots = soak_pick(so, 0, 4, 64)
	s.view.flight_table_only = soak_chance(so, 4)
	so.workers = make([]Worker, seed % 4)
	so.threads = seed % 8 >= 4
	for &wk in so.workers { if !testing.expect(t, worker_init(s, &wk)) { return false } }
	return true
}

@(private = "file")
soak_destroy :: proc(so: ^Soak) {
	for &q in so.peers {
		if q.on { soak_leave(so, &q) }
		delete(q.ships)
		delete(q.units)
		delete(q.down)
		delete(q.up)
		for r in q.rel { delete(r) }
	}
	delete(so.peers)
	for &wk in so.workers { worker_destroy(&wk) }
	delete(so.workers)
	server_destroy(&so.w.server)
	delete(so.w.ships)
	delete(so.w.units)
}

@(private = "file")
soak_leave :: proc(so: ^Soak, q: ^Soak_Peer) {
	peer_destroy(&so.w.server, &q.p)
	client_destroy(&q.c)
	for d in q.down { delete(d.pkt) }
	clear(&q.down)
	clear(&q.up)
	q.on = false
	so.count.leaves += 1
}

// Another set of relevant ids for each kind, one that fits under the hold cap with the owned ids.
@(private = "file")
soak_look :: proc(so: ^Soak, q: ^Soak_Peer) {
	g := so.w.g
	for k in 0 ..< 2 {
		clear(&q.rel[k])
		reserve(&q.rel[k], 1) // an empty set, never a nil one
		n, most, step := so.w.server.max_n[k], rand.int_max(min(120, q.p.kinds[k].cap - 3), g), 1 + rand.int_max(3, g)
		for i := rand.int_max(n, g); i < n && len(q.rel[k]) < most; i += step { append(&q.rel[k], u32(i)) }
	}
}

@(private = "file")
soak_join :: proc(t: ^testing.T, so: ^Soak, q: ^Soak_Peer) -> bool {
	w, g := &so.w, so.w.g
	most := [2]int{soak_pick(so, SHIPS, 250, 160, 14), soak_pick(so, UNITS, 260, 400, 45)} // the last: sparse
	q.budget = soak_pick(so, 0, 0, 1200 * 60, 400 * 60, 300 * 60)
	if !testing.expect(t, peer_init(&w.server, &q.p, q.budget, 60, 0 if q.budget == 0 else 40, most[:])) { return false }
	if !testing.expect(t, client_init(&q.c, &w.codec, {SHIPS, UNITS}, {&q.ships, &q.units}, context.allocator, count_errors)) {
		peer_destroy(&w.server, &q.p)
		return false
	}
	q.on = true
	q.all = {most[0] == SHIPS && soak_chance(so, 3), most[1] == UNITS && soak_chance(so, 3)}
	q.loss, q.delay, q.jitter = soak_pick(so, 0, 5, 20, 50), rand.int_max(12, g), 1 + rand.int_max(6, g)
	q.mute, q.noack = 0, 0
	soak_look(so, q)
	return true
}

// A client's own changes this tick: its link, its budget, what is relevant to it, what it owns.
@(private = "file")
soak_change :: proc(t: ^testing.T, so: ^Soak, q: ^Soak_Peer) {
	s, g := &so.w.server, so.w.g
	if soak_chance(so, 400) { q.mute = so.tick + rand.int_max(120, g) }
	if soak_chance(so, 400) { q.noack = so.tick + rand.int_max(120, g) }
	if soak_chance(so, 12) { soak_look(so, q) }
	if soak_chance(so, 200) {
		q.budget = soak_pick(so, 0, 1200 * 60, 400 * 60, 5000 * 60)
		_, _, ok := set_budget(s, &q.p, q.budget, 60, 40)
		testing.expect(t, ok)
		so.count.budgets += 1
	}
	if soak_chance(so, 300) {
		_, _, _, forced := peer_free_held(s, &q.p, 40 + rand.int_max(60, g))
		so.count.forced += int(forced)
	}
	for k in 0 ..< 2 {
		pk := &q.p.kinds[k]
		pk.relevant = nil if q.all[k] else q.rel[k][:]
		for j := pk.n_owned - 1; j >= 0; j -= 1 {
			if !id_has(s.ids[k].present, pk.owned[j]) || soak_chance(so, 200) { peer_own(s, &q.p, k, pk.owned[j], false) }
		}
		if !soak_chance(so, 30) || pk.n_owned >= 3 || pk.n + pk.n_owned >= pk.cap { continue }
		id := u32(rand.int_max(s.max_n[k], g))
		if id_has(s.ids[k].present, id) && peer_own(s, &q.p, k, id) { so.count.owned += 1 }
	}
}

// The newest ack that has arrived. The server also takes the others, in the order they came, when
// it runs without workers.
@(private = "file")
soak_acks :: proc(so: ^Soak, q: ^Soak_Peer) -> (newest: Ack) {
	for j := 0; j < len(q.up); {
		if q.up[j].at > so.tick { j += 1; continue }
		a := q.up[j].ack
		unordered_remove(&q.up, j)
		if len(so.workers) == 0 { server_ack(&so.w.server, &q.p, a) }
		if a.newest > newest.newest { newest = a }
	}
	return
}

// The server holds for the client what the client has, at the tick of the client's newest ack.
@(private = "file")
soak_held :: proc(t: ^testing.T, so: ^Soak, q: ^Soak_Peer) -> bool {
	c, p, s := &q.c, &q.p, &so.w.server
	if p.acked == 0 || p.acked != c.newest || ring_find(&s.ring, p.acked) == nil { return true }
	cs := ring_find(&c.ring, c.newest)
	for k in 0 ..< 2 {
		kd, pk, n := &so.w.codec.kinds[k], &p.kinds[k], s.max_n[k]
		sb := server_block_make(s, k)
		defer delete(sb)
		if !server_block(s, k, p.acked, sb) { continue }
		for id in 0 ..< u32(n) {
			flags := track_flags(pk, id)
			held := flags & FL_H != 0
			if id_has(cs.kinds[k].present, id) != held {
				testing.expectf(t, false, "case %d tick %d kind %d id %d: held %v, the client has it %v", so.seed, so.tick, k, id, held, !held)
				return false
			}
			if held && flags & FL_X == 0 && !slot_equal(kd, c.hist[k].cur, sb, n, id) {
				testing.expectf(t, false, "case %d tick %d kind %d id %d: held, not marked stale, and not equal", so.seed, so.tick, k, id)
				return false
			}
		}
	}
	return true
}

@(private = "file")
soak_send :: proc(so: ^Soak, q: ^Soak_Peer, pkt: []u8, full: bool) {
	g := so.w.g
	if pkt == nil { return }
	if !full && (so.tick < q.mute || rand.int_max(100, g) < q.loss) { return }
	at := max(so.tick, q.mute) + q.delay + rand.int_max(q.jitter, g)
	append(&q.down, Soak_Packet{at, slice.clone(pkt), full})
}

// The server's step for every client, by server_encode or by the workers' ranges.
@(private = "file")
soak_serve :: proc(t: ^testing.T, so: ^Soak) -> bool {
	s := &so.w.server
	who: [SOAK_PEERS]^Soak_Peer
	n := 0
	for &q in so.peers {
		if !q.on { continue }
		so.live[n], who[n], so.acks[n] = &q.p, &q, soak_acks(so, &q)
		n += 1
	}
	if len(so.workers) == 0 {
		for q in who[:n] {
			if !soak_held(t, so, q) { return false }
			pkt, full := server_encode(s, &q.p)
			soak_send(so, q, pkt, full)
		}
		return true
	}
	jobs: [4]Range_Job
	at := 0
	for &wk, i in so.workers {
		end := n if i == len(so.workers) - 1 else at + rand.int_max(n - at + 1, so.w.g)
		jobs[i] = {s, so.live[at:end], so.acks[at:end], &wk, false}
		at = end
	}
	run := jobs[:len(so.workers)]
	if so.threads { range_run(run) } else { for &j in run { j.ok = server_step_range(j.s, j.peers, j.acks, j.wk) } }
	for j in run { testing.expect(t, j.ok) }
	for &wk in so.workers { worker_replay(s, &wk) }
	for q in who[:n] {
		if !soak_held(t, so, q) { return false }
		soak_send(so, q, q.p.pkt, q.p.pkt_full)
	}
	return true
}

// The client takes what has arrived and acks it.
@(private = "file")
soak_receive :: proc(t: ^testing.T, so: ^Soak, q: ^Soak_Peer) -> bool {
	g := so.w.g
	for j := 0; j < len(q.down); {
		if q.down[j].at > so.tick { j += 1; continue }
		d := q.down[j]
		unordered_remove(&q.down, j)
		r := client_apply(&q.c, d.pkt)
		delete(d.pkt)
		switch r {
		case .None: so.count.applied += 1
		case .Stale: so.count.stale += 1
		case .No_Baseline, .Malformed:
			testing.expectf(t, false, "case %d tick %d: %v, full %v, faults %v", so.seed, so.tick, r, d.full, q.c.stats.faults)
			return false
		}
	}
	if q.c.newest == 0 || so.tick < max(q.noack, q.mute) || rand.int_max(100, g) < q.loss { return true }
	append(&q.up, Soak_Ack{so.tick + 1 + q.delay + rand.int_max(q.jitter, g), client_ack(&q.c)})
	return true
}

@(private = "file")
soak_play :: proc(t: ^testing.T, so: ^Soak) -> bool {
	s := &so.w.server
	changes := [3]int{2, 30, 90} // percent of the entities, by turns
	for so.tick = 0; so.tick < SOAK_TICKS; so.tick += 1 {
		world_step(&so.w, true, change = changes[so.tick / 150 % 3])
		if soak_chance(so, 150) {
			for k in 0 ..< 2 { for id in 0 ..< u32(s.max_n[k]) { if id_has(s.ids[k].present, id) && soak_chance(so, 2) { server_despawn(s, k, id) } } }
		}
		if !testing.expect(t, server_capture(s)) { return false }
		for &q in so.peers {
			if q.on && soak_chance(so, 900) { soak_leave(so, &q); continue }
			if !q.on && (!soak_chance(so, 20) || !soak_join(t, so, &q)) { continue }
			soak_change(t, so, &q)
		}
		if !soak_serve(t, so) { return false }
		for &q in so.peers { if q.on && !soak_receive(t, so, &q) { return false } }
	}
	return true
}

// The client has exactly what is present and relevant or owned, at the server's newest values;
// why is empty then.
@(private = "file")
soak_equal :: proc(so: ^Soak, q: ^Soak_Peer) -> (kind: int, id: u32, why: string) {
	s, c := &so.w.server, &q.c
	if c.newest == 0 { return 0, 0, "nothing applied" }
	for k in 0 ..< 2 {
		pk, n := &q.p.kinds[k], s.max_n[k]
		has := client_present(c, k)
		sb := server_block_make(s, k)
		defer delete(sb)
		if !server_block(s, k, s.tick, sb) { return k, 0, "no server values" }
		for i in 0 ..< u32(n) {
			want := id_has(s.ids[k].present, i)
			if want && !q.all[k] { want = slice.contains(q.rel[k][:], i) || slice.contains(pk.owned[:pk.n_owned], i) }
			if want != id_has(has, i) { return k, i, "missing" if want else "one too many" }
			if want && !slot_equal(&so.w.codec.kinds[k], c.hist[k].cur, sb, n, i) { return k, i, "not the newest value" }
		}
	}
	return 0, 0, ""
}

// The game rests and the links are clean: every client ends up equal.
@(private = "file")
soak_rest :: proc(t: ^testing.T, so: ^Soak) {
	s := &so.w.server
	for &q in so.peers {
		if !q.on { continue }
		for d in q.down {
			if d.full { testing.expect(t, client_apply(&q.c, d.pkt) != .Malformed) }
			delete(d.pkt)
		}
		clear(&q.down)
		clear(&q.up)
		for k in 0 ..< 2 { q.p.kinds[k].relevant = nil if q.all[k] else q.rel[k][:] }
	}
	done: [SOAK_PEERS]bool
	for tick in 1 ..= SOAK_REST {
		testing.expect(t, server_capture(s))
		for &q, i in so.peers {
			if !q.on || done[i] { continue }
			if q.c.newest != 0 { server_ack(s, &q.p, client_ack(&q.c)) }
			pkt, _ := server_encode(s, &q.p)
			if pkt != nil { testing.expect_value(t, client_apply(&q.c, pkt), Refusal.None) }
			kind, id, why := soak_equal(so, &q)
			done[i] = why == ""
			testing.expectf(t, done[i] || tick < SOAK_REST, "case %d client %d after %d ticks of rest: kind %d id %d: %s", so.seed, i, tick, kind, id, why)
		}
	}
}

// With no client left nothing is held, and every id that is not present is free again.
@(private = "file")
soak_empty :: proc(t: ^testing.T, so: ^Soak) {
	s := &so.w.server
	for &q in so.peers { if q.on { soak_leave(so, &q) } }
	for _ in 0 ..< SNAP_RING + 2 { testing.expect(t, server_capture(s)) }
	for k in 0 ..< 2 {
		held, waiting := 0, 0
		for h in s.view.holds[k] { held += int(h != 0) }
		for x in s.view.waiting[k] { waiting += int(x != 0) }
		testing.expectf(t, held == 0 && waiting == 0, "case %d kind %d: with no client %d ids are held and %d words wait", so.seed, k, held, waiting)
		n := words_count(s.ids[k].present)
		testing.expectf(t, s.ids[k].nfree + n == s.max_n[k], "case %d kind %d: %d free and %d present, of %d", so.seed, k, s.ids[k].nfree, n, s.max_n[k])
	}
}

@(test)
test_soak :: proc(t: ^testing.T) {
	errors = 0
	sum: Soak_Count
	for seed in 1 ..= SOAK_CASES {
		so: Soak
		defer soak_destroy(&so)
		if !soak_init(t, &so, seed) || !soak_play(t, &so) { return }
		soak_rest(t, &so)
		soak_empty(t, &so)
		a, b := transmute([6]int)sum, transmute([6]int)so.count
		sum = transmute(Soak_Count)(a + b)
	}
	testing.expect_value(t, errors, 0)
	for n, i in transmute([6]int)sum { testing.expectf(t, n >= SOAK_CASES / 2, "path %d of Soak_Count taken only %d times: %v", i, n, sum) }
}

// size.odin: every packet the package's tests take is measured where it is taken
// (size_check_snapshot). Here, a cut packet is refused, and damaged or random bytes are measured or
// refused without a read past their end. The parts of whatever is measured still add up.
@(test)
size_hostile :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 57))
	defer world_destroy(&w)
	max_n := []int{SHIPS, UNITS}
	z := new(Sizes)
	defer free(z)
	refused, measured := 0, 0
	for _ in 0 ..< 200 {
		if !world_run(t, &w, 1) { return }
		world_step(&w, true)
		testing.expect(t, server_capture(&w.server))
		pkt, _ := server_encode(&w.server, &w.peer)
		if !testing.expect(t, size_snapshot(z, &w.codec, max_n, pkt)) { return }
		for cut in 0 ..< 16 {
			n := rand.int_max(len(pkt), w.g) if cut > 0 else len(pkt) - 1
			part := exact_copy(pkt[:n])
			testing.expectf(t, !size_snapshot(z, &w.codec, max_n, part), "%d of %d bytes measured", n, len(pkt))
			delete(part, runtime.heap_allocator())
		}
		for how in 0 ..< 32 {
			bad := exact_copy(pkt)
			if how < 24 {
				for _ in 0 ..= how % 4 { b := rand.int_max(len(bad) * 8, w.g); bad[b / 8] ~= 1 << uint(b % 8) }
			} else {
				for &b in bad[4:] { b = u8(rand.uint32(w.g)) }
			}
			if size_snapshot(z, &w.codec, max_n, bad) {
				measured += 1
				testing.expect_value(t, size_sum(z), z.bits)
			} else {
				refused += 1
			}
			_ = size_input(z, &w.codec, bad) // only that it returns
			delete(bad, runtime.heap_allocator())
		}
		if !world_apply(t, &w, pkt) { return }
	}
	testing.expectf(t, measured > 0 && refused > 0, "measured %d, refused %d", measured, refused)
}

@(test)
size_adds_up :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 58))
	defer world_destroy(&w)
	one, all := new(Sizes), new(Sizes)
	defer free(one)
	defer free(all)
	bytes, packets, spawned := 0, 0, 0
	for _ in 0 ..< 50 {
		world_step(&w, true)
		testing.expect(t, server_capture(&w.server))
		pkt, _ := server_encode(&w.server, &w.peer)
		if !testing.expect(t, size_snapshot(one, &w.codec, {SHIPS, UNITS}, pkt)) { return }
		sizes_add(all, one)
		packets += 1
		bytes += len(pkt)
		spawned += one.kinds[0].spawned + one.kinds[1].spawned
		if !world_apply(t, &w, pkt) { return }
		testing.expect(t, server_ack(&w.server, &w.peer, client_ack(&w.client)))
	}
	testing.expect_value(t, all.packets, packets)
	testing.expect_value(t, all.bits, bytes * 8)
	testing.expect_value(t, size_sum(all), all.bits)
	testing.expect_value(t, all.kinds[0].spawned + all.kinds[1].spawned, spawned)
	testing.expect(t, spawned > 0 && all.kinds[1].changed > 0)
}
