package codec

import "core:slice"
import "core:testing"
import "../endpoint"

@(private = "file")
N :: 256

@(private = "file")
U :: 40

@(private = "file")
TICKS :: 160

// What the server held at one tick.
@(private = "file")
State :: struct {
	ships:   [N]Test_Ship,
	units:   [U]Test_Unit,
	ship_on: [N]bool,
	unit_on: [U]bool,
}

@(private = "file")
Packet :: struct { bytes: []u8, full: bool }

// A tick of play: a few ships move, a third of the time a fifth of them do; units change; ids of
// both kinds go and come back.
@(private = "file")
step :: proc(w: ^Filter_World, tick: int) {
	for j in 0 ..< (N / 5 if tick % 3 == 0 else 2) {
		id := u32(tick * 131 + j * 17) % N
		if id_has(w.s.ids[0].present, id) { ship_set(w, id, f32(tick) * 0.75 + f32(id)) }
	}
	if id := u32(tick) % U; id_has(w.s.ids[1].present, id) { w.units[id].pos.x += 0.25 }
	for k in 0 ..< 2 {
		n := N if k == 0 else U
		for j in 0 ..< 3 {
			id := u32(tick * 37 + j * 11) % u32(n)
			if tick % 4 == 1 && id_has(w.s.ids[k].present, id) { server_despawn(&w.s, k, id) }
		}
		if tick % 4 != 3 { continue }
		for _ in 0 ..< 3 {
			id, ok := server_spawn(&w.s, k)
			if !ok { break }
			if k == 0 { ship_set(w, id, f32(tick)) } else { w.units[id] = {hp = f32(tick), alive = true} }
		}
	}
}

@(private = "file")
fill :: proc(w: ^Filter_World) {
	for i in 0 ..< N - 8 { if id, ok := server_spawn(&w.s, 0); ok { ship_set(w, id, f32(i)) } }
	for i in 0 ..< U - 4 { if id, ok := server_spawn(&w.s, 1); ok { w.units[id] = {hp = f32(i)} } }
}

@(private = "file")
state_take :: proc(w: ^Filter_World, st: ^State) {
	for id in 0 ..< N { st.ships[id], st.ship_on[id] = w.ships[id], id_has(server_present(&w.s, 0), u32(id)) }
	for id in 0 ..< U { st.units[id], st.unit_on[id] = w.units[id], id_has(server_present(&w.s, 1), u32(id)) }
}

// A client that applies pkts from index first on holds the server's state of every tick.
@(private = "file")
read_from :: proc(t: ^testing.T, w: ^Filter_World, pkts: []Packet, states: []State, first: int) -> bool {
	ships, units := make(#soa[]Test_Ship, N), make(#soa[]Test_Unit, U)
	defer { delete(ships); delete(units) }
	c: Client
	bound := recorder_bytes(&w.codec, {N, U})
	if !testing.expect(t, client_init(&c, &w.codec, {N, U}, {&ships, &units}, context.allocator, nil, bound)) { return false }
	defer client_destroy(&c)
	for i in first ..< len(pkts) {
		if !testing.expect_value(t, client_apply(&c, pkts[i].bytes), Refusal.None) { return false }
		if !testing.expect_value(t, c.newest, u32(i + 1)) { return false }
		st := &states[i]
		for id in 0 ..< N {
			on := id_has(client_present(&c, 0), u32(id))
			if on != st.ship_on[id] || on && ships[id] != st.ships[id] {
				testing.expectf(t, false, "from %d, tick %d: ship %d differs (present %v, was %v)", first + 1, i + 1, id, on, st.ship_on[id])
				return false
			}
		}
		for id in 0 ..< U {
			on := id_has(client_present(&c, 1), u32(id))
			if on != st.unit_on[id] || on && units[id] != st.units[id] {
				testing.expectf(t, false, "from %d, tick %d: unit %d differs (present %v, was %v)", first + 1, i + 1, id, on, st.unit_on[id])
				return false
			}
		}
	}
	return true
}

// Two servers play the same game, one with a recorder. From any of its full snapshots on, a reader
// of the record has the state of every tick; fulls come on time; and the other server's player gets
// the same bytes, from a server with the same counts.
@(test)
record_replays :: proc(t: ^testing.T) {
	states := make([]State, TICKS)
	defer delete(states)
	for full_each in ([]int{1, 7, 50}) {
		for cap in ([]int{0, 24 * 1024}) {
			record_run(t, states, full_each, cap)
		}
	}
}

@(private = "file")
record_run :: proc(t: ^testing.T, states: []State, full_each, cap: int) {
	a, b: Filter_World
	defer { world_free(&a); world_free(&b) }
	if !world_make(t, &a, N, U, true, cap) || !world_make(t, &b, N, U, true, cap) { return }
	rec: Recorder
	if !testing.expect(t, recorder_init(&a.s, &rec, full_each)) { return }
	defer recorder_destroy(&a.s, &rec)
	pa, pb: Peer
	defer { peer_destroy(&a.s, &pa); peer_destroy(&b.s, &pb) }
	if !testing.expect(t, peer_init(&a.s, &pa) && peer_init(&b.s, &pb)) { return }
	ships, units := make(#soa[]Test_Ship, N), make(#soa[]Test_Unit, U)
	defer { delete(ships); delete(units) }
	c: Client
	if !testing.expect(t, client_init(&c, &a.codec, {N, U}, {&ships, &units}, context.allocator)) { return }
	defer client_destroy(&c)
	pkts: [TICKS]Packet
	defer for p in pkts { delete(p.bytes) }
	fill(&a)
	fill(&b)
	bytes, last_full := 0, 0
	for tick in 1 ..= TICKS {
		if tick > 1 { step(&a, tick); step(&b, tick) }
		if !testing.expect(t, server_capture(&a.s) && server_capture(&b.s)) { return }
		x, _ := server_encode(&a.s, &pa)
		y, _ := server_encode(&b.s, &pb)
		if !testing.expectf(t, slice.equal(x, y), "tick %d: the player's packet differs with a recorder", tick) { return }
		if x != nil && tick % 5 != 0 { testing.expect_value(t, client_apply(&c, x), Refusal.None) }
		testing.expect(t, server_ack(&a.s, &pa, client_ack(&c)) && server_ack(&b.s, &pb, client_ack(&c)))
		pkt, full := server_record(&a.s, &rec)
		pkts[tick - 1] = {slice.clone(pkt), full}
		bytes += len(pkt)
		testing.expectf(t, full == (tick == 1 || tick - last_full == full_each), "tick %d: full %v, the last at %d", tick, full, last_full)
		if full { last_full = tick }
		state_take(&a, &states[tick - 1])
	}
	testing.expect_value(t, a.s.stats, b.s.stats)
	testing.expect_value(t, rec.stats.bytes_out, bytes)
	readers := 0
	for p, i in pkts {
		if !p.full || i != 0 && i % 5 != 0 && i + 1 != last_full { continue }
		if !read_from(t, &a, pkts[:], states, i) { return }
		readers += 1
	}
	testing.expect(t, readers >= 2)
}

// A world whose full snapshot passes the network's cap: the record holds it whole, a reader needs
// the record's bound, and a player's packets stay under the cap.
@(test)
record_past_cap :: proc(t: ^testing.T) {
	SHIPS :: 4096
	w: Filter_World
	defer world_free(&w)
	if !world_make(t, &w, SHIPS, 1, true) { return }
	for i in 0 ..< SHIPS { if id, ok := server_spawn(&w.s, 0); ok { ship_set(&w, id, f32(i)) } }
	rec: Recorder
	if !testing.expect(t, recorder_init(&w.s, &rec, 4)) { return }
	defer recorder_destroy(&w.s, &rec)
	p: Peer
	if !testing.expect(t, peer_init(&w.s, &p)) { return }
	defer peer_destroy(&w.s, &p)
	ships, units := make(#soa[]Test_Ship, SHIPS), make(#soa[]Test_Unit, 1)
	defer { delete(ships); delete(units) }
	c, small: Client
	bound := recorder_bytes(&w.codec, {SHIPS, 1})
	if !testing.expect(t, client_init(&c, &w.codec, {SHIPS, 1}, {&ships, &units}, context.allocator, nil, bound)) { return }
	defer client_destroy(&c)
	if !testing.expect(t, client_init(&small, &w.codec, {SHIPS, 1}, {&ships, &units}, context.allocator)) { return }
	defer client_destroy(&small)
	for tick in 1 ..= 12 {
		for i in 0 ..< SHIPS { w.ships[i].pos.x += 0.25 * f32(i % 3) }
		if !testing.expect(t, server_capture(&w.s)) { return }
		net, _ := server_encode(&w.s, &p)
		testing.expectf(t, len(net) <= endpoint.MAX_MESSAGE, "%d B for a player", len(net))
		pkt, full := server_record(&w.s, &rec)
		testing.expect(t, full == (tick % 4 == 1) && len(pkt) <= bound)
		if full {
			testing.expectf(t, len(pkt) > endpoint.MAX_MESSAGE, "a full of %d B", len(pkt))
			testing.expect_value(t, client_apply(&small, pkt), Refusal.Malformed)
		}
		if !testing.expect_value(t, client_apply(&c, pkt), Refusal.None) { return }
		same := 0
		for i in 0 ..< SHIPS { same += int(ships[i] == w.ships[i]) }
		if !testing.expect_value(t, same, SHIPS) { return }
	}
}

// A full holds every id of a world with more of them than a player's packet may take ops, and the
// bound leaves that room for a kind of one bit, whose spawn is shorter than FLY_OP_BITS.
@(test)
record_every_id :: proc(t: ^testing.T) {
	UNITS :: endpoint.MAX_MESSAGE * 8 / FLY_OP_BITS + 4000
	w: Filter_World
	defer world_free(&w)
	if !world_make(t, &w, 1, UNITS, true) { return }
	for i in 0 ..< UNITS { if id, ok := server_spawn(&w.s, 1); ok { w.units[id] = {hp = f32(i % 1000)} } }
	rec: Recorder
	if !testing.expect(t, recorder_init(&w.s, &rec, 100)) { return }
	defer recorder_destroy(&w.s, &rec)
	ships, units := make(#soa[]Test_Ship, 1), make(#soa[]Test_Unit, UNITS)
	defer { delete(ships); delete(units) }
	c: Client
	if !testing.expect(t, client_init(&c, &w.codec, {1, UNITS}, {&ships, &units}, context.allocator, nil, len(rec.out))) { return }
	defer client_destroy(&c)
	for _ in 0 ..< 2 { // a full, then a delta of every id
		if !testing.expect(t, server_capture(&w.s)) { return }
		pkt, _ := server_record(&w.s, &rec)
		if !testing.expect_value(t, client_apply(&c, pkt), Refusal.None) { return }
		same := 0
		for id in 0 ..< UNITS { same += int(id_has(client_present(&c, 1), u32(id)) && units[id] == w.units[id]) }
		if !testing.expect_value(t, same, UNITS) { return }
		for id in 0 ..< UNITS { w.units[id].hp += 1; w.units[id].kind = u8(id % 251) }
	}
	bit := []Kind{w.codec.kinds[1]}
	bit[0].full_bits, bit[0].lanes, bit[0].fields, bit[0].coded = 1, {0, 0, 1}, 1, 0
	small := Codec{kinds = bit}
	testing.expect(t, max_bits(&small, {UNITS}) < UNITS * FLY_OP_BITS)
	testing.expect(t, recorder_bytes(&small, {UNITS}) * 8 / FLY_OP_BITS >= UNITS)
}
