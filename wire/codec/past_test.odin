package codec

import "core:testing"

// server_past gives what a client had at that tick: the game's fields as the capture wrote them
// back, over both kinds, dense and sparse ticks, ids changed at several ticks, and the newest tick;
// false for a tick out of the ring, a tick to come, and an id absent then. Capped, a tick whose
// record is gone is false, and every other as before.
@(test)
past_states :: proc(t: ^testing.T) {
	N :: 256
	U :: 40 // under a word: the last word of has is a part
	for cap in ([]int{0, 24 * 1024}) {
		w: Filter_World
		if !world_make(t, &w, N, U, true, cap) { return }
		defer world_free(&w)
		for i in 0 ..< N - 16 { id, _ := server_spawn(&w.s, 0); ship_set(&w, id, f32(i)) }
		for i in 0 ..< U - 4 { id, _ := server_spawn(&w.s, 1); w.units[id].pos.x = f32(i) }
		Seen :: struct { ship: Test_Ship, unit: Test_Unit, ship_ok, unit_ok: bool }
		seen := make([][SNAP_RING]Seen, N)
		defer delete(seen)
		ship, unit := make(#soa[]Test_Ship, 1), make(#soa[]Test_Unit, 1)
		defer { delete(ship); delete(unit) }
		found, gone := 0, 0
		for tick in 1 ..= 3 * SNAP_RING {
			past_step(&w, tick, N, U)
			if !testing.expect(t, server_capture(&w.s)) { return }
			now := w.s.tick
			for id in 0 ..< N {
				e := &seen[id][now % SNAP_RING]
				e^ = {ship = w.ships[id], ship_ok = id_has(w.s.ids[0].present, u32(id))}
				if id < U { e.unit, e.unit_ok = w.units[id], id_has(w.s.ids[1].present, u32(id)) }
			}
			for back in ([]u32{0, 1, 2, 7, 12, 40, SNAP_RING - 1}) {
				if back >= now { continue }
				b := now - back
				for id in ([]u32{u32(tick * 7 + int(back)) % N, 7, 9 + u32(tick) % 5}) {
					e := seen[id][b % SNAP_RING]
					held := !w.s.hist[0].capped || back == 0 || b + 1 >= w.s.hist[0].oldest
					ok := server_past(&w.s, 0, id, b, &ship)
					testing.expectf(t, ok == (e.ship_ok && held), "ship %d, %d ticks back at %d: ok %v", id, back, now, ok)
					if ok { found += 1 } else { gone += 1 }
					if ok && !testing.expectf(t, ship[0] == e.ship, "ship %d, %d ticks back at %d: %v, was %v", id, back, now, ship[0], e.ship) { return }
					if id >= U { continue }
					held = !w.s.hist[1].capped || back == 0 || b + 1 >= w.s.hist[1].oldest
					ok = server_past(&w.s, 1, id, b, &unit)
					testing.expect(t, ok == (e.unit_ok && held))
					if ok && !testing.expectf(t, unit[0] == e.unit, "unit %d, %d ticks back at %d differs", id, back, now) { return }
				}
			}
			ship[0].heat = -1
			testing.expect(t, !server_past(&w.s, 0, 7, now + 1, &ship) && !server_past(&w.s, 0, 7, 0, &ship))
			if now >= SNAP_RING { testing.expect(t, !server_past(&w.s, 0, 7, now - SNAP_RING, &ship)) }
			testing.expect_value(t, ship[0].heat, -1)
		}
		testing.expectf(t, found > 1000 && gone > 20, "cap %d: found %d, gone %d", cap, found, gone)
	}
}

// Moves the world of past_states one tick: every third moves a fifth of the ships (a dense
// record), the others a few; 7 every other tick; now and then a despawn and a spawn.
@(private = "file")
past_step :: proc(w: ^Filter_World, tick, n, u: int) {
	for j in 0 ..< (n / 5 if tick % 3 == 0 else 2) {
		id := u32(tick * 131 + j * 17) % u32(n - 16)
		if id_has(w.s.ids[0].present, id) { ship_set(w, id, f32(tick) * 0.75 + f32(id)) }
	}
	if tick % 2 == 1 { ship_set(w, 7, f32(tick) * 3.5) }
	if id := u32(tick) % u32(u); id_has(w.s.ids[1].present, id) { w.units[id].pos.x += 0.25 }
	if tick % 11 == 5 { server_despawn(&w.s, 0, 9 + u32(tick) % 5) }
	if tick % 11 == 9 { if id, ok := server_spawn(&w.s, 0); ok { ship_set(w, id, f32(tick)) } }
}
