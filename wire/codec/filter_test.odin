package codec

// The server's change filter (server_capture): a capture quantizes only the ids whose source bits
// changed, spawned ids, and ids clamped or kept last time, and must give the block a full
// requantize of every present id gives.

import "base:intrinsics"
import "base:runtime"
import "core:math"
import "core:math/rand"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:testing"
import "core:sys/linux"

@(private)
Filter_World :: struct {
	codec: Codec,
	ships: #soa[]Test_Ship,
	units: #soa[]Test_Unit,
	s:     Server,
}

@(private)
world_make :: proc(t: ^testing.T, w: ^Filter_World, n_ships, n_units: int, write_back: bool) -> bool {
	ok: bool
	w.codec, ok = test_codec()
	if !testing.expect(t, ok) { return false }
	w.ships = make(#soa[]Test_Ship, n_ships)
	w.units = make(#soa[]Test_Unit, n_units)
	return testing.expect(t, server_init(&w.s, &w.codec, {n_ships, n_units}, {&w.ships, &w.units}, context.allocator, nil, write_back))
}

@(private)
world_free :: proc(w: ^Filter_World) {
	server_destroy(&w.s)
	delete(w.ships)
	delete(w.units)
}

@(private)
ship_set :: proc(w: ^Filter_World, id: u32, x: f32) {
	w.ships[id].pos = {x, -x, x * 0.5}
	w.ships[id].rot = 1
	w.ships[id].hp = 500
	w.ships[id].alive = true
	w.ships[id].heat = x
}

// A capture after one that wrote back, with nothing moved, quantizes no id and gives the same
// block.
@(test)
filter_no_move :: proc(t: ^testing.T) {
	w: Filter_World
	if !world_make(t, &w, 128, 8, true) { return }
	defer world_free(&w)
	for i in 0 ..< 40 {
		id, ok := server_spawn(&w.s, 0)
		testing.expect(t, ok)
		ship_set(&w, id, f32(i) * 3.3337 + 0.00123) // off the 0.01 grid: write_back moves it
	}
	testing.expect(t, server_capture(&w.s))
	testing.expect_value(t, w.s.stats.quantized, 40)
	testing.expect(t, server_capture(&w.s))
	testing.expect_value(t, w.s.stats.quantized, 40)
	a, b := server_block_make(&w.s, 0), server_block_make(&w.s, 0)
	defer { delete(a); delete(b) }
	testing.expect(t, server_block(&w.s, 0, 1, a) && server_block(&w.s, 0, 2, b))
	testing.expect(t, mem.compare(a, b) == 0)
	for word in tick_words(w.s.view.changed[0], len(w.s.ring[2].kinds[0].present), 2) { testing.expect_value(t, word, 0) }
	w.ships[7].pos.y += 1
	testing.expect(t, server_capture(&w.s))
	testing.expect_value(t, w.s.stats.quantized, 41)
}

// An id that goes present, absent and present again with its bits unchanged captures its values
// again, though the filter sees no change: its slot was zeroed while absent.
@(test)
filter_respawn_equal_bits :: proc(t: ^testing.T) {
	w: Filter_World
	if !world_make(t, &w, 64, 1, true) { return }
	defer world_free(&w)
	id, ok := server_spawn(&w.s, 1)
	testing.expect(t, ok && id == 0)
	w.units[0] = {pos = {12.34, 5, -6}, hp = 100, kind = 3, alive = true}
	testing.expect(t, server_capture(&w.s))
	want := server_block_make(&w.s, 1)
	defer delete(want)
	copy(want, w.s.hist[1].cur)
	testing.expect(t, server_despawn(&w.s, 1, 0))
	testing.expect(t, server_capture(&w.s))
	for b in w.s.hist[1].cur { testing.expect_value(t, b, 0) }
	for _ in 0 ..< SNAP_RING {
		if id, ok = server_spawn(&w.s, 1); ok { break }
		testing.expect(t, server_capture(&w.s))
	}
	testing.expect(t, ok && id == 0)
	q := w.s.stats.quantized
	testing.expect(t, server_capture(&w.s))
	testing.expect_value(t, w.s.stats.quantized, q + 1)
	testing.expect(t, mem.compare(want, w.s.hist[1].cur) == 0)
}

// A NaN that keeps its bits is unchanged to the filter: a raw float field quantizes nothing, and a
// ranged field, kept at its last value, is quantized and counted every tick as before.
@(test)
filter_nan_equal_bits :: proc(t: ^testing.T) {
	w: Filter_World
	if !world_make(t, &w, 64, 1, false) { return }
	defer world_free(&w)
	id, _ := server_spawn(&w.s, 0)
	ship_set(&w, id, 1)
	testing.expect(t, server_capture(&w.s))
	w.ships[id].heat = math.nan_f32()
	testing.expect(t, server_capture(&w.s))
	testing.expect_value(t, w.s.stats.quantized, 2)
	testing.expect(t, server_capture(&w.s))
	testing.expect_value(t, w.s.stats.quantized, 2)
	w.ships[id].pos.x = math.nan_f32()
	for i in 1 ..= 3 {
		testing.expect(t, server_capture(&w.s))
		testing.expect_value(t, w.s.capture[0].nonfinite, i)
		testing.expect_value(t, w.s.stats.quantized, 2 + i)
	}
}

// Random moves, spawns, despawns, out of range and non-finite values: every tick's block and
// Capture_Stats counts match a full requantize of every present id against the same previous
// tick, with and without write back, and the changed bits match a diff of every slot.
@(test)
filter_matches_full :: proc(t: ^testing.T) {
	for write_back in ([2]bool{true, false}) {
		filter_run(t, write_back, 0xf117 + u64(write_back))
	}
}

@(private = "file")
filter_run :: proc(t: ^testing.T, write_back: bool, seed: u64) {
	w: Filter_World
	if !world_make(t, &w, 200, 70, write_back) { return }
	defer world_free(&w)
	rs := rand.create(seed)
	g := rand.default_random_generator(&rs)
	max_n := [2]int{200, 70}
	scratch, prev: [2][]u8
	for k in 0 ..< 2 {
		scratch[k] = server_block_make(&w.s, k)
		prev[k] = server_block_make(&w.s, k)
	}
	defer for k in 0 ..< 2 { delete(scratch[k]); delete(prev[k]) }
	cm := make([]u64, 200)
	defer delete(cm)
	ids := make([]u32, 200)
	defer delete(ids)
	masks := make([]u64, 200)
	defer delete(masks)
	pick :: proc(g: rand.Generator, p: f32) -> bool { return rand.float32(g) < p }
	val :: proc(g: rand.Generator, lim: f32) -> f32 {
		if pick(g, 0.02) { return math.nan_f32() }
		if pick(g, 0.02) { return lim * 3 } // out of range: clamped
		return (rand.float32(g) * 2 - 1) * lim
	}
	for tick in 0 ..< 300 {
		for k in 0 ..< 2 {
			for _ in 0 ..< 4 {
				if pick(g, 0.6) { _, _ = server_spawn(&w.s, k) }
			}
			for word, wi in w.s.ids[k].present {
				for m := word; m != 0; m &= m - 1 {
					id := u32(wi << 6) + u32(intrinsics.count_trailing_zeros(m))
					switch {
					case pick(g, 0.02):
						_ = server_despawn(&w.s, k, id)
					case pick(g, 0.2) && k == 0:
						sh := &w.ships[id]
						sh.pos[rand.int_max(3, g)] = val(g, 4096)
						if pick(g, 0.3) { sh.vel = {val(g, 40), 0, 1} }
						if pick(g, 0.3) {
							// Through write back a quaternion with two largest components near
							// equal can requantize as its negation (smallest-three picks the other
							// one); the filter keeps the first coding, a full requantize flips it.
							// With write back, w stays the largest by far.
							x := rand.float32(g)
							sh.rot = quaternion(x = x, y = 0, z = 0, w = 2 + x if write_back else rand.float32(g) * 2 - 1)
						}
						if pick(g, 0.1) { sh.rot = 0 }
						if pick(g, 0.2) { sh.hp = u16(rand.uint32(g) % 1100) }
						if pick(g, 0.2) { sh.heat = val(g, 9) }
						if pick(g, 0.1) { sh.flags = transmute(bit_set[Test_Flag; u8])u8(rand.uint32(g)) }
						if pick(g, 0.1) { sh.alive = !sh.alive }
					case pick(g, 0.2) && k == 1:
						u := &w.units[id]
						u.pos[rand.int_max(3, g)] = val(g, 4096)
						if pick(g, 0.3) { u.hp = val(g, 1000) }
						if pick(g, 0.2) { u.kind = u8(rand.uint32(g)) }
					}
				}
			}
		}
		// The oracle: every present id captured again over the last block, the absent ones zero,
		// before the server's.
		before: [2]Capture_Stats
		oracle: [2]Capture_Stats
		for k in 0 ..< 2 {
			kd := &w.codec.kinds[k]
			before[k] = w.s.capture[k]
			copy(prev[k], w.s.hist[k].cur)
			copy(scratch[k], w.s.hist[k].cur)
			for id in 0 ..< u32(max_n[k]) { if !id_has(w.s.ids[k].present, id) { slot_zero(kd, scratch[k], max_n[k], id) } }
			n := id_list(w.s.ids[k].present, ids)
			kd.capture(w.s.ptrs[k:][:1], scratch[k], cm, max_n[k], ids[:n], false, &oracle[k], nil)
		}
		if !testing.expect(t, server_capture(&w.s)) { return }
		for k in 0 ..< 2 {
			got := w.s.hist[k].cur
			if !testing.expectf(t, mem.compare(got, scratch[k]) == 0, "write_back %v tick %d kind %d: the block differs from a full requantize", write_back, tick, k) { return }
			// The changed bits match a diff of every slot against the tick before.
			w.codec.kinds[k].diff(got, prev[k], max_n[k], nil, masks)
			ch := tick_words(w.s.view.changed[k], len(w.s.ids[k].present), w.s.tick)
			for m, id in masks[:max_n[k]] {
				if !testing.expectf(t, (m != 0) == (ch[id >> 6] >> uint(id & 63) & 1 != 0), "tick %d kind %d id %d: changed bit wrong", tick, k, id) { return }
			}
			mem.zero_slice(masks)
			testing.expect_value(t, w.s.capture[k].clamped - before[k].clamped, oracle[k].clamped)
			testing.expect_value(t, w.s.capture[k].nonfinite - before[k].nonfinite, oracle[k].nonfinite)
		}
	}
	testing.expect(t, w.s.capture[0].clamped > 0 && w.s.capture[0].nonfinite > 0)
	testing.expect(t, w.s.stats.quantized < 300 * 270)
}

// A tenth of a 4096-id server moving each tick makes every record dense. Init maps the whole
// history arena, so neither the first lap of SNAP_RING captures nor the next one takes more
// than a few minor faults (about 12 a lap). Were the arena left to fault in, the first lap
// would take one fault per 4 KiB page of it: about 1200.
@(test)
filter_ring_prefault :: proc(t: ^testing.T) {
	// The test runner's allocator zeroes each block itself, which faults the pages in; the heap
	// allocator hands back fresh zero pages untouched, as a game's server gets them.
	context.allocator = runtime.heap_allocator()
	w: Filter_World
	if !world_make(t, &w, 4096, 8, false) { return }
	defer world_free(&w)
	for i in 0 ..< 4096 {
		id, ok := server_spawn(&w.s, 0)
		if !testing.expect(t, ok) { return }
		ship_set(&w, id, f32(i) * 3.3337 + 0.00123)
	}
	testing.expect(t, server_capture(&w.s))
	lap: [3]linux.RUsage
	for tick in 0 ..< 2 * SNAP_RING {
		if tick % SNAP_RING == 0 { testing.expect_value(t, linux.getrusage(.THREAD, &lap[tick / SNAP_RING]), linux.Errno.NONE) }
		for j in 0 ..< 410 {
			id := u32((tick * 410 + j * 10) % 4096)
			ship_set(&w, id, f32(tick) + f32(id) * 1.7)
		}
		testing.expect(t, server_capture(&w.s))
	}
	testing.expect_value(t, linux.getrusage(.THREAD, &lap[2]), linux.Errno.NONE)
	for l in 0 ..< 2 {
		faults := lap[l + 1].minflt_word - lap[l].minflt_word
		testing.expectf(t, faults <= 32, "lap %d of %d captures took %d minor faults", l, SNAP_RING, faults)
	}
	testing.expect(t, resident_bytes(w.s.hist[0].arena) >= len(w.s.hist[0].arena))
}

// Init maps both history arenas whole. The server's takes 4 KiB pages (its mapping carries
// VM_NOHUGEPAGE, "nh" in smaps); the client's keeps huge pages.
@(test)
filter_history_prefault :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	w: Filter_World
	if !world_make(t, &w, 4096, 8, false) { return }
	defer world_free(&w)
	a := w.s.hist[0].arena
	got := resident_bytes(a)
	testing.expectf(t, got >= len(a) && got <= len(a) + 2 * 4096, "%d of %d server arena bytes resident after init", got, len(a))
	nh, found := vma_nohuge(uintptr(raw_data(a)) + uintptr(len(a) / 2))
	testing.expect(t, found && nh, "the server arena's mapping lacks MADV_NOHUGEPAGE")

	ships := make(#soa[]Test_Ship, 4096)
	defer delete(ships)
	units := make(#soa[]Test_Unit, 8)
	defer delete(units)
	c: Client
	if !testing.expect(t, client_init(&c, &w.codec, {4096, 8}, {&ships, &units}, context.allocator)) { return }
	defer client_destroy(&c)
	a = c.hist[0].arena
	got = resident_bytes(a)
	testing.expectf(t, got >= len(a), "%d of %d client arena bytes resident after init", got, len(a))
	nh, found = vma_nohuge(uintptr(raw_data(a)) + uintptr(len(a) / 2))
	testing.expect(t, found && !nh, "the client arena's mapping carries MADV_NOHUGEPAGE")
}

// Whether the mapping holding p carries VM_NOHUGEPAGE, by /proc/self/smaps; found is false when
// no mapping holds p or smaps cannot be read.
vma_nohuge :: proc(p: uintptr) -> (nh, found: bool) {
	b, err := os.read_entire_file("/proc/self/smaps", context.allocator)
	if err != nil { return }
	defer delete(b)
	inside := false
	rest := string(b)
	for line in strings.split_lines_iterator(&rest) {
		if dash := strings.index_byte(line, '-'); dash > 0 && !strings.contains(line[:dash], ":") {
			sp := strings.index_byte(line, ' ')
			if sp < dash { continue }
			lo, ok1 := strconv.parse_u64_of_base(line[:dash], 16)
			hi, ok2 := strconv.parse_u64_of_base(line[dash + 1:sp], 16)
			inside = ok1 && ok2 && u64(p) >= lo && u64(p) < hi
		} else if inside && strings.has_prefix(line, "VmFlags:") {
			flags := line
			for f in strings.fields_iterator(&flags) { if f == "nh" { nh = true } }
			return nh, true
		}
	}
	return
}

// The bytes of b's pages that are resident, by mincore; a page b only partly covers counts whole.
resident_bytes :: proc(b: []u8) -> int {
	lo := uintptr(raw_data(b)) &~ 4095
	hi := (uintptr(raw_data(b)) + uintptr(len(b)) + 4095) &~ 4095
	vec := make([]b8, int(hi - lo) / 4096)
	defer delete(vec)
	if linux.mincore(rawptr(lo), uint(hi - lo), vec) != .NONE { return -1 }
	n := 0
	for v in vec { if v { n += 4096 } }
	return n
}
