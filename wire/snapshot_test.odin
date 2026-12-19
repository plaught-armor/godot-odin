package wire

import "core:math"
import "core:math/rand"
import "core:mem"
import "core:slice"
import "core:testing"
import "transport"
import "endpoint"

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
	server:      Snap_Server,
	client:      Snap_Client,
	peer:        Snap_Peer,
	seen:        [2][]bool, // presence from events
	g:           rand.Generator,
	r:           rand.Default_Random_State,
}

// Per test: tests run on their own threads.
@(private = "file", thread_local)
errors: int

@(private = "file")
count_errors :: proc(level: transport.Log_Level, msg: string) { errors += 1 }

@(private = "file")
world_init :: proc(t: ^testing.T, w: ^World, seed: u64, make_codec := test_codec) -> bool {
	ok: bool
	w.codec, ok = make_codec()
	if !ok { return false }
	w.ships = make(#soa[]Test_Ship, SHIPS)
	w.units = make(#soa[]Test_Unit, UNITS)
	w.got_ships = make(#soa[]Test_Ship, SHIPS)
	w.got_units = make(#soa[]Test_Unit, UNITS)
	w.seen = {make([]bool, SHIPS), make([]bool, UNITS)}
	w.r = rand.create(seed)
	w.g = rand.default_random_generator(&w.r)
	max_n := []int{SHIPS, UNITS}
	errors = 0
	if !snap_server_init(&w.server, &w.codec, max_n, {&w.ships, &w.units}, context.allocator, count_errors) { return false }
	return snap_client_init(&w.client, &w.codec, max_n, {&w.got_ships, &w.got_units}, context.allocator, count_errors)
}

@(private = "file")
world_destroy :: proc(w: ^World) {
	snap_server_destroy(&w.server)
	snap_client_destroy(&w.client)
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

// One game tick: some entities move, a few spawn and despawn.
@(private = "file")
world_step :: proc(w: ^World, churn: bool) {
	g := w.g
	for k in 0 ..< 2 {
		ids := &w.server.ids[k]
		for id in 0 ..< u32(ids.max_n) {
			if !id_has(ids.present, id) { continue }
			roll := rand.uint32(g) % 100
			if churn && roll < 2 {
				snap_server_despawn(&w.server, k, id)
				continue
			}
			if roll >= 30 { continue }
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
			id, ok := snap_server_spawn(&w.server, k)
			if !ok { break }
			if k == 0 { new_ship(w, id) } else { new_unit(w, id) }
		}
	}
}

// After an applied packet: the client's presence (from its ring and from its events alone) and
// every present entity equal the server's newest capture, written back.
@(private = "file")
world_check :: proc(t: ^testing.T, w: ^World) -> bool {
	for k in 0 ..< 2 {
		ev := w.client.events[k]
		for id in ev.spawned { w.seen[k][id] = true }
		for id in ev.despawned { w.seen[k][id] = false }
		cp := snap_client_present(&w.client, k)
		sp := w.server.ring[w.server.tick % SNAP_RING].kinds[k].present
		for id in 0 ..< u32(len(w.seen[k])) {
			on := id_has(sp, id)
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

// Random play over a lossy link both ways (full snapshots excepted) for n ticks: the client's slots and events track the
// server's every applied tick.
@(private = "file")
world_run :: proc(t: ^testing.T, w: ^World, n: int) -> bool {
	for _ in 0 ..< n {
		world_step(w, true)
		if !testing.expect(t, snap_server_capture(&w.server)) { return false }
		pkt, full := snap_server_encode(&w.server, &w.peer)
		// Full snapshots go on a Reliable channel: never lost.
		if full || rand.uint32(w.g) % 5 != 0 {
			if !testing.expect_value(t, snap_client_apply(&w.client, pkt), Snap_Refusal.None) { return false }
			if !world_check(t, w) { return false }
		}
		if rand.uint32(w.g) % 4 != 0 { testing.expect(t, snap_server_ack(&w.server, &w.peer, snap_client_ack(&w.client))) }
	}
	return true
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
			testing.expect(t, snap_server_capture(&x.server))
			pkt, _ := snap_server_encode(&x.server, &x.peer)
			pkts[i] = pkt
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
in_range :: proc(c: ^Snap_Client, ships: #soa[]Test_Ship, units: #soa[]Test_Unit) -> bool {
	inr :: proc(v, lo, hi: f32) -> bool { return v >= lo - 1e-3 && v <= hi + 1e-3 }
	sp := snap_client_present(c, 0)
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
	up := snap_client_present(c, 1)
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
snap_fuzz :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 31))
	defer world_destroy(&w)
	fz: Snap_Client
	ships := make(#soa[]Test_Ship, SHIPS)
	units := make(#soa[]Test_Unit, UNITS)
	defer delete(ships)
	defer delete(units)
	testing.expect(t, snap_client_init(&fz, &w.codec, {SHIPS, UNITS}, {&ships, &units}, context.allocator, count_errors))
	defer snap_client_destroy(&fz)
	buf := make([]u8, snap_max_bits(&w.codec, {SHIPS, UNITS}) / 8 + 64)
	last := make([]u8, len(buf))
	defer delete(buf)
	defer delete(last)
	nlast := 0
	// fz is a peer of its own: the server makes its deltas from fz's acks, so a mutated packet fz
	// took is a baseline fz acks and the server then deltas from (a poisoned baseline decodes to
	// wrong values in range, or is malformed until the ring loses it and a full comes).
	fp: Snap_Peer
	accepted, wrong := 0, 0
	for _ in 0 ..< 300 {
		world_step(&w, true)
		testing.expect(t, snap_server_capture(&w.server))
		pkt, _ := snap_server_encode(&w.server, &w.peer)
		testing.expect_value(t, snap_client_apply(&w.client, pkt), Snap_Refusal.None)
		testing.expect(t, snap_server_ack(&w.server, &w.peer, snap_client_ack(&w.client)))
		fpkt, _ := snap_server_encode(&w.server, &fp)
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
			if snap_client_apply(&fz, buf[:n]) == .None {
				accepted += 1
				if !in_range(&fz, ships, units) { wrong += 1 }
			}
		}
		snap_client_apply(&fz, fpkt)
		// A failed ack (fz acks a tick the ring lost) leaves fp on its old baseline: the next
		// encode then sends a full.
		snap_server_ack(&w.server, &fp, snap_client_ack(&fz))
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
			ok &= snap_server_capture(&w.server)
			pkt, _ := snap_server_encode(&w.server, &w.peer)
			ok &= snap_client_apply(&w.client, pkt) == .None
			move.yaw = f32(tick % 600) * 0.01
			aim.target = u16(tick % 4096)
			ok &= input_client_capture(&ic, tick, {&move, &aim})
			ipkt := input_client_encode(&ic, snap_client_ack(&w.client))
			ack, took := input_server_take(&is, ipkt, tick)
			ok &= took
			ok &= snap_server_ack(&w.server, &w.peer, ack)
			inputs_for(&is, tick, {&got_move, &got_aim})
			ok &= got_move == move && got_aim == aim
		}
	}
	testing.expect(t, ok)
	testing.expect_value(t, errors, 0)
}

// 100 ticks with every ack lost: deltas against the last acked tick until it leaves the ring, then
// one full snapshot (counted in too_old) and deltas against it; acks again, and deltas resume.
@(test)
snap_no_ack_recovery :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 12))
	defer world_destroy(&w)
	step :: proc(t: ^testing.T, w: ^World) -> bool {
		world_step(w, true)
		testing.expect(t, snap_server_capture(&w.server))
		pkt, _ := snap_server_encode(&w.server, &w.peer)
		testing.expect_value(t, snap_client_apply(&w.client, pkt), Snap_Refusal.None)
		return world_check(t, w)
	}
	if !step(t, &w) { return }
	testing.expect(t, snap_server_ack(&w.server, &w.peer, snap_client_ack(&w.client)))
	for _ in 0 ..< 100 { if !step(t, &w) { return } }
	st := w.server.stats
	testing.expect_value(t, st.too_old, 1)
	testing.expect_value(t, st.fulls, 2)
	testing.expect_value(t, w.peer.baseline, 0)
	for _ in 0 ..< 20 {
		if !step(t, &w) { return }
		testing.expect(t, snap_server_ack(&w.server, &w.peer, snap_client_ack(&w.client)))
	}
	testing.expect_value(t, w.server.stats.fulls, 2)
	testing.expect_value(t, w.server.stats.too_old, 1)
	testing.expect_value(t, w.peer.baseline, w.server.tick)
	testing.expect_value(t, errors, 0)
}

// Acks: a future tick and one the ring should hold but lacks are refused; a dropped one leaves no
// baseline and counts in too_old; 0 is none.
@(test)
snap_acks :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 13))
	defer world_destroy(&w)
	for _ in 0 ..< 100 { snap_server_capture(&w.server) }
	s := &w.server
	testing.expect(t, !snap_server_ack(s, &w.peer, 101))
	testing.expect(t, snap_server_ack(s, &w.peer, 100))
	testing.expect_value(t, w.peer.baseline, 100)
	testing.expect(t, snap_server_ack(s, &w.peer, 37)) // the oldest the ring holds
	testing.expect_value(t, w.peer.baseline, 37)
	testing.expect(t, snap_server_ack(s, &w.peer, 36))
	testing.expect_value(t, w.peer.baseline, 0)
	testing.expect_value(t, s.stats.too_old, 1)
	testing.expect(t, snap_server_ack(s, &w.peer, 0))
	s.ring[90 % SNAP_RING].tick = 0 // a hole the ring should not have
	testing.expect(t, !snap_server_ack(s, &w.peer, 90))
	testing.expect_value(t, s.stats.bad_acks, 2)
	testing.expect_value(t, s.stats.acks, 4)
}

// Refused packets change nothing: stale, a delta without its baseline, cut short, trailing bytes,
// a bit flipped in the header, and an id despawned that is not present.
@(test)
snap_refusals :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 14))
	defer world_destroy(&w)
	world_step(&w, true)
	snap_server_capture(&w.server)
	full, is_full := snap_server_encode(&w.server, &w.peer)
	testing.expect(t, is_full)
	full_copy := make([]u8, len(full))
	defer delete(full_copy)
	copy(full_copy, full)
	testing.expect_value(t, snap_client_apply(&w.client, full_copy), Snap_Refusal.None)
	testing.expect(t, world_check(t, &w))
	testing.expect_value(t, snap_client_apply(&w.client, full_copy), Snap_Refusal.Stale)
	snap_server_ack(&w.server, &w.peer, 1)
	world_step(&w, true)
	snap_server_capture(&w.server)
	delta, _ := snap_server_encode(&w.server, &w.peer)
	buf := make([]u8, len(delta) + 1)
	defer delete(buf)
	copy(buf, delta)

	fresh: Snap_Client
	testing.expect(t, snap_client_init(&fresh, &w.codec, {SHIPS, UNITS}, {&w.got_ships, &w.got_units}, context.allocator))
	testing.expect_value(t, snap_client_apply(&fresh, buf[:len(delta)]), Snap_Refusal.No_Baseline)
	snap_client_destroy(&fresh)

	testing.expect_value(t, snap_client_apply(&w.client, buf[:len(delta) - 1]), Snap_Refusal.Malformed)
	buf[len(delta)] = 0
	testing.expect_value(t, snap_client_apply(&w.client, buf), Snap_Refusal.Malformed)
	testing.expect_value(t, w.client.stats.faults[.Range], 1)
	buf[4] ~= 0x3f // the back-offset bits: no baseline at that offset, or past the tick
	r := snap_client_apply(&w.client, buf[:len(delta)])
	testing.expect(t, r == .No_Baseline || r == .Malformed)
	buf[4] ~= 0x3f
	testing.expect_value(t, w.client.newest, 1)
	testing.expect_value(t, snap_client_apply(&w.client, buf[:len(delta)]), Snap_Refusal.None)
	testing.expect(t, world_check(t, &w))
}

// A delta past one datagram is encoded whole and counted in fragmented.
@(test)
snap_fragmented :: proc(t: ^testing.T) {
	w: World
	testing.expect(t, world_init(t, &w, 15))
	defer world_destroy(&w)
	for _ in 0 ..< SHIPS / 2 {
		id, _ := snap_server_spawn(&w.server, 0)
		new_ship(&w, id)
	}
	snap_server_capture(&w.server)
	pkt, _ := snap_server_encode(&w.server, &w.peer)
	testing.expect_value(t, snap_client_apply(&w.client, pkt), Snap_Refusal.None)
	testing.expect(t, world_check(t, &w))
	snap_server_ack(&w.server, &w.peer, 1)
	for id in 0 ..< u32(SHIPS) { if id_has(w.server.ids[0].present, id) { w.ships[id].pos = -w.ships[id].pos } }
	snap_server_capture(&w.server)
	pkt, _ = snap_server_encode(&w.server, &w.peer)
	testing.expectf(t, len(pkt) > endpoint.FRAG_BYTES, "%d B", len(pkt))
	testing.expect_value(t, w.server.stats.fragmented, 1)
	testing.expect_value(t, snap_client_apply(&w.client, pkt), Snap_Refusal.None)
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
		id, ok := snap_server_spawn(s, 0)
		testing.expect(t, ok)
		w.ships[id].rot = 1
	}
	snap_server_capture(s)
	testing.expect(t, snap_server_despawn(s, 0, 7))
	testing.expect(t, !snap_server_despawn(s, 0, 7))
	snap_server_capture(s)
	for _ in 1 ..< SNAP_RING {
		_, ok := snap_server_spawn(s, 0)
		testing.expect(t, !ok)
		snap_server_capture(s)
	}
	testing.expect_value(t, errors, SNAP_RING)
	id, ok := snap_server_spawn(s, 0)
	testing.expect(t, ok)
	testing.expect_value(t, id, 7)
}

// Init refuses a max_n whose largest packet could pass endpoint.MAX_MESSAGE, and a missing slice.
@(test)
snap_init_refusals :: proc(t: ^testing.T) {
	c, _ := test_codec()
	ships := make(#soa[]Test_Ship, 1)
	defer delete(ships)
	errors = 0
	s: Snap_Server
	testing.expect(t, !snap_server_init(&s, &c, {1 << 14, 1}, {&ships, &ships}, context.allocator, count_errors))
	testing.expect(t, !snap_server_init(&s, &c, {1, 1}, {&ships, nil}, context.allocator, count_errors))
	testing.expect(t, !snap_server_init(&s, &c, {1}, {&ships}, context.allocator, count_errors))
	testing.expect_value(t, errors, 3)
}
