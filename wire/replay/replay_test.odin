package replay

import "core:encoding/endian"
import "core:math/rand"
import "core:mem"
import "core:slice"
import "core:testing"
import "../bits"
import "../codec"
import "../transport"

@(private = "file")
SHIPS :: 48
@(private = "file")
MINES :: 9
@(private = "file")
PLAYERS :: 70
@(private = "file")
SEATS :: 4
@(private = "file")
TICKS_MAX :: 600
@(private = "file")
seat_index := [SEATS]int{3, 63, 64, 69} // both ends of a word of bits, and the last index

// One player's input at one tick, as the server took it.
@(private = "file")
Taken :: struct {
	owner: int, // counts who had the seat, from 0
	taken: bool,
	fresh: bool,
	seen:  u32,
	move:  Rep_Move,
	fire:  Rep_Fire,
}

@(private = "file")
Truth :: struct {
	ships:   [SHIPS]Rep_Ship,
	mines:   [MINES]Rep_Mine,
	ship_on: [SHIPS]bool,
	mine_on: [MINES]bool,
	seats:   [SEATS]Taken,
}

@(private = "file")
Seat :: struct {
	owner: int,
	here:  bool,
	up:    codec.Input_Client,
	down:  codec.Input_Server,
	move:  Rep_Move, // the client's
	fire:  Rep_Fire,
	got:   Taken, // the server's
}

@(private = "file")
World :: struct {
	cd:     codec.Codec,
	ships:  #soa[]Rep_Ship,
	mines:  #soa[]Rep_Mine,
	s:      codec.Server,
	l:      Log,
	seats:  [SEATS]Seat,
	truths: []Truth, // of tick t at t
}

@(private = "file", thread_local)
errors: int

@(private = "file")
count_errors :: proc(level: transport.Log_Level, _: string) { if level == .Error { errors += 1 } }

@(private = "file")
world_make :: proc(t: ^testing.T, w: ^World, ticks, world_bytes, full_each: int) -> bool {
	errors = 0
	ok: bool
	w.cd, ok = rep_codec()
	if !testing.expect(t, ok) { return false }
	w.ships, w.mines = make(#soa[]Rep_Ship, SHIPS), make(#soa[]Rep_Mine, MINES)
	w.truths = make([]Truth, TICKS_MAX + 1)
	if !testing.expect(t, codec.server_init(&w.s, &w.cd, {SHIPS, MINES}, {&w.ships, &w.mines}, context.allocator)) { return false }
	if !testing.expect(t, log_init(&w.l, &w.s, PLAYERS, ticks, world_bytes, full_each, 60, context.allocator, count_errors)) { return false }
	for &seat in w.seats {
		testing.expect(t, codec.input_client_init(&seat.up, &w.cd, context.allocator))
		testing.expect(t, codec.input_server_init(&seat.down, &w.cd, context.allocator))
		seat.owner = -1
	}
	for i in 0 ..< SEATS { seat_join(w, i) }
	for _ in 0 ..< SHIPS / 2 { _, _ = codec.server_spawn(&w.s, 0) }
	for _ in 0 ..< MINES / 2 { _, _ = codec.server_spawn(&w.s, 1) }
	return true
}

@(private = "file")
world_free :: proc(w: ^World) {
	for &seat in w.seats {
		codec.input_client_destroy(&seat.up)
		codec.input_server_destroy(&seat.down)
	}
	log_destroy(&w.l, &w.s)
	codec.server_destroy(&w.s)
	delete(w.ships)
	delete(w.mines)
	delete(w.truths)
}

@(private = "file")
seat_join :: proc(w: ^World, i: int) {
	seat := &w.seats[i]
	seat.owner += 1
	seat.here = true
	codec.input_client_reset(&seat.up)
	codec.input_server_reset(&seat.down)
	log_join(&w.l, seat_index[i])
}

// The seat's client makes an input for tick, whose packet may be lost, and the server takes one.
@(private = "file")
seat_input :: proc(t: ^testing.T, w: ^World, i: int, tick: u32) {
	seat := &w.seats[i]
	if !seat.here { return }
	if rand.int_max(3) == 0 { seat.move = {yaw = rand.float32_range(0, 6.28), keys = u8(rand.int_max(256))} }
	if rand.int_max(5) == 0 { seat.fire.on = !seat.fire.on }
	testing.expect(t, codec.input_client_capture(&seat.up, tick, {&seat.move, &seat.fire}))
	pkt := codec.input_client_encode(&seat.up, {newest = w.s.tick - min(w.s.tick, u32(rand.int_max(4)))})
	if rand.int_max(3) != 0 {
		_, ok := codec.input_server_take(&seat.down, pkt, w.s.tick)
		testing.expect(t, ok)
	}
	fresh := codec.inputs_for(&seat.down, tick, {&seat.got.move, &seat.got.fire})
	log_input(&w.l, seat_index[i], tick, &seat.down, fresh)
	seat.got.taken, seat.got.fresh, seat.got.seen = seat.down.have_last, fresh, seat.down.seen_last
	w.truths[tick].seats[i] = seat.got
	w.truths[tick].seats[i].owner = seat.owner
}

// One tick of the game and its server.
@(private = "file")
world_tick :: proc(t: ^testing.T, w: ^World) {
	tick := w.s.tick + 1
	for i in 0 ..< SEATS { seat_input(t, w, i, tick) }
	for id in 0 ..< SHIPS {
		if rand.int_max(3) == 0 { w.ships[id] = {pos = {rand.float32_range(-4000, 4000), f32(id), f32(tick)}, hp = u16(rand.int_max(1001))} }
	}
	w.mines[rand.int_max(MINES)].armed = rand.int_max(2) == 0
	for k in 0 ..< 2 {
		id := u32(rand.int_max(SHIPS if k == 0 else MINES))
		if w.s.ids[k].present[id / 64] >> (id % 64) & 1 != 0 { codec.server_despawn(&w.s, k, id) }
		if rand.int_max(8) != 0 { _, _ = codec.server_spawn(&w.s, k) } // none when full
	}
	testing.expect(t, codec.server_capture(&w.s))
	log_tick(&w.l, &w.s)
	truth := &w.truths[tick]
	for id in 0 ..< SHIPS { truth.ships[id], truth.ship_on[id] = w.ships[id], codec.server_present(&w.s, 0)[id / 64] >> uint(id % 64) & 1 != 0 }
	for id in 0 ..< MINES { truth.mines[id], truth.mine_on[id] = w.mines[id], codec.server_present(&w.s, 1)[id / 64] >> uint(id % 64) & 1 != 0 }
}

// A clip being written to its file.
@(private = "file")
Tape :: struct {
	c:     Clip,
	file:  [dynamic]u8,
	state: Clip_State,
	seat:  int, // -1 for none
	owner: int,
}

@(private = "file")
tape_open :: proc(t: ^testing.T, w: ^World, tape: ^Tape, seat: int, mark, before, after: u32, note: []u8 = nil, step_bytes := STEP_BYTES) {
	tape^ = {seat = seat, owner = -1 if seat < 0 else w.seats[seat].owner}
	testing.expect(t, clip_open(&w.l, &tape.c, NO_PLAYER if seat < 0 else seat_index[seat], mark, before, after, note, step_bytes))
}

@(private = "file")
tape_step :: proc(w: ^World, tape: ^Tape) {
	bytes: []u8
	bytes, tape.state = clip_step(&w.l, &tape.c)
	append(&tape.file, ..bytes)
}

@(private = "file")
tape_free :: proc(tape: ^Tape) {
	clip_close(&tape.c)
	delete(tape.file)
}

// A reader and its slices.
@(private = "file")
Deck :: struct {
	r:     Reader,
	ships: #soa[]Rep_Ship,
	mines: #soa[]Rep_Mine,
}

@(private = "file")
deck_make :: proc(w: ^World, d: ^Deck, clip: []u8) -> Open_Fault {
	d.ships, d.mines = make(#soa[]Rep_Ship, SHIPS), make(#soa[]Rep_Mine, MINES)
	return reader_init(&d.r, &w.cd, {SHIPS, MINES}, {&d.ships, &d.mines}, clip, context.allocator)
}

@(private = "file")
deck_free :: proc(d: ^Deck) {
	reader_destroy(&d.r)
	delete(d.ships)
	delete(d.mines)
}

// The reader's slices, and its input, are the server's of that tick.
@(private = "file")
deck_same :: proc(t: ^testing.T, w: ^World, d: ^Deck, tape: ^Tape) -> bool {
	truth := &w.truths[d.r.tick]
	ships_on, mines_on := codec.client_present(&d.r.client, 0), codec.client_present(&d.r.client, 1)
	for id in 0 ..< SHIPS {
		on := ships_on[id / 64] >> uint(id % 64) & 1 != 0
		if on != truth.ship_on[id] || on && d.ships[id] != truth.ships[id] { return testing.expectf(t, false, "tick %d: ship %d", d.r.tick, id) }
	}
	for id in 0 ..< MINES {
		on := mines_on[id / 64] >> uint(id % 64) & 1 != 0
		if on != truth.mine_on[id] || on && d.mines[id] != truth.mines[id] { return testing.expectf(t, false, "tick %d: mine %d", d.r.tick, id) }
	}
	was: Taken
	if tape.seat >= 0 { was = truth.seats[tape.seat] }
	move, fire := Rep_Move{-1, 7}, Rep_Fire{true}
	if !was.taken || was.owner != tape.owner {
		none := !d.r.taken && !reader_input(&d.r, {&move, &fire}) && move == {-1, 7} && fire == {true}
		return testing.expectf(t, none, "tick %d: an input that was not theirs", d.r.tick)
	}
	same := d.r.taken && d.r.fresh == was.fresh && d.r.seen == was.seen && reader_input(&d.r, {&move, &fire}) && move == was.move && fire == was.fire
	return testing.expectf(t, same, "tick %d: input %v %v, seen %d, fresh %v; was %v", d.r.tick, move, fire, d.r.seen, d.r.fresh, was)
}

// Plays the whole tape against the server's states: ticks first to last, no more, no less.
@(private = "file")
tape_check :: proc(t: ^testing.T, w: ^World, tape: ^Tape, first, last: u32, loc := #caller_location) {
	d: Deck
	defer deck_free(&d)
	if !testing.expect_value(t, deck_make(w, &d, tape.file[:]), Open_Fault.None, loc) { return }
	testing.expect_value(t, d.r.info.first, first, loc)
	for tick in first ..= last {
		if !testing.expect_value(t, reader_next(&d.r), Step.Tick, loc) { return }
		if !testing.expect_value(t, d.r.tick, tick, loc) || !deck_same(t, w, &d, tape) { return }
	}
	testing.expect_value(t, reader_next(&d.r), Step.End, loc)
	testing.expect_value(t, reader_next(&d.r), Step.End, loc)
	testing.expect_value(t, d.r.tick, last, loc)
}

// Clips of every seat and of the world, with ticks before and after the mark, cut in one step and
// in many: each holds the server's state and the player's inputs of every tick it should.
@(test)
clips_play_back :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 100, 1 << 20, 16) { return }
	for _ in 0 ..< 250 { world_tick(t, &w) }
	log_input(&w.l, seat_index[0], 240, &w.seats[0].down, false) // too late: 240 is recorded
	tapes: [2 * (SEATS + 1)]Tape
	defer for &tape in tapes { tape_free(&tape) }
	for &tape, i in tapes { tape_open(t, &w, &tape, i % (SEATS + 1) - 1, 240, 50, 30, step_bytes = 1 if i > SEATS else STEP_BYTES) }
	for tick in 250 ..< 300 {
		if tick > 250 { world_tick(t, &w) }
		for &tape in tapes { tape_step(&w, &tape) }
	}
	for &tape, i in tapes {
		testing.expect_value(t, tape.state, Clip_State.Done)
		testing.expect(t, i > SEATS || len(tape.c.buf) == STEP_BYTES)
		tape_check(t, &w, &tape, 177, 270) // the last full at or before 190: 1 + 11 * 16
	}
	testing.expect(t, slice.equal(tapes[1].file[:], tapes[1 + SEATS + 1].file[:]))
	testing.expect_value(t, errors, 0)
}

// A clip without an end, opened before the first tick, holds the whole match, far longer than the
// ring; closed whenever, it ends there.
@(test)
whole_match :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 8, 1, 4) { return } // 1: raised to two of the largest packets
	tapes: [2]Tape
	defer for &tape in tapes { tape_free(&tape) }
	for &tape, i in tapes {
		tape_open(t, &w, &tape, i - 1, 0, 0, max(u32))
		tape_step(&w, &tape)
		testing.expect(t, tape.state == .Copying && len(tape.file) == 0)
	}
	for tick in 1 ..= TICKS_MAX {
		w.seats[0].here = tick < 200 || tick > 250 // alone, then all of them: no bit of theirs is left over
		for &seat in w.seats { if tick > 300 { seat.here = tick > 350 } }
		world_tick(t, &w)
		for &tape in tapes { tape_step(&w, &tape) }
	}
	for &tape in tapes {
		testing.expect_value(t, tape.state, Clip_State.Copying)
		tape_check(t, &w, &tape, 1, TICKS_MAX)
	}
	testing.expect_value(t, errors, 0)
}

// How far back the log reaches is bound by its ticks or by its bytes, whichever is less; a clip
// asked for more starts at the oldest full held.
@(test)
rings_wrap :: proc(t: ^testing.T) {
	Case :: struct { ticks, world_bytes: int }
	for cs in ([]Case{{40, 1 << 20}, {500, 9000}}) {
		w: World
		defer world_free(&w)
		if !world_make(t, &w, cs.ticks, cs.world_bytes, 10) { return }
		testing.expect_value(t, log_oldest(&w.l), 0)
		for tick in u32(1) ..= 400 {
			world_tick(t, &w)
			oldest := log_oldest(&w.l)
			held := i64(0)
			for i in max(oldest, 1) ..= tick { held += i64(w.l.packets[int(i) % cs.ticks].size) }
			if !testing.expect(t, oldest % 10 == 1 && tick - oldest < u32(cs.ticks) && held <= i64(len(w.l.world))) { return }
			// No full before it is whole: the one 10 ticks earlier is out of the ticks or of the bytes.
			if oldest > 1 {
				for i in oldest - 10 ..< oldest { held += i64(w.l.packets[int(i) % cs.ticks].size) }
				if !testing.expect(t, tick - (oldest - 10) >= u32(cs.ticks) || held > i64(len(w.l.world))) { return }
			}
			if tick % 23 != 0 { continue }
			tape: Tape
			defer tape_free(&tape)
			tape_open(t, &w, &tape, 2, tick, max(u32), 0)
			tape_step(&w, &tape)
			testing.expect_value(t, tape.state, Clip_State.Done)
			tape_check(t, &w, &tape, oldest, tick)
		}
		testing.expect_value(t, errors, 0)
	}
}

// A clip the log has left behind says so once, and what it has still plays; one of a time before the
// log is empty.
@(test)
lost_ticks :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 30, 1 << 20, 10) { return }
	for _ in 0 ..< 40 { world_tick(t, &w) }
	tape, late: Tape
	defer { tape_free(&tape); tape_free(&late) }
	tape_open(t, &w, &tape, 0, 40, 5, 100)
	tape_step(&w, &tape)
	testing.expect_value(t, tape.state, Clip_State.Copying)
	for _ in 0 ..< 31 { world_tick(t, &w) } // tick 41 makes way for tick 71
	tape_step(&w, &tape)
	tape_step(&w, &tape)
	testing.expect_value(t, tape.state, Clip_State.Lost)
	testing.expect_value(t, errors, 1)
	tape_check(t, &w, &tape, 31, 40)
	tape_open(t, &w, &late, 0, 20, 5, 10) // the oldest full is tick 51
	tape_step(&w, &late)
	tape_step(&w, &late)
	testing.expect(t, late.state == .Lost && len(late.file) == 0)
	testing.expect_value(t, errors, 2)
}

// An index has one player after another: a clip holds the inputs of its own only, even one that
// copies a tick only after two more players had the index.
@(test)
index_reused :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 200, 1 << 20, 10) { return }
	tapes: [4]Tape
	defer for &tape in tapes { tape_free(&tape) }
	run :: proc(t: ^testing.T, w: ^World, tapes: []Tape, n: int) {
		for _ in 0 ..< n {
			world_tick(t, w)
			for &tape in tapes { if tape.c.buf != nil { tape_step(w, &tape) } }
		}
	}
	run(t, &w, tapes[:], 160)
	tape_open(t, &w, &tapes[0], 1, 160, 159, 100, step_bytes = 1) // a few ticks a step, from tick 1
	run(t, &w, tapes[:], 3)
	seat_join(&w, 1) // with no tick without a player
	run(t, &w, tapes[:], 3)
	seat_join(&w, 1)
	testing.expect(t, tapes[0].c.next < 164) // it has yet to come to where the first of them joined
	run(t, &w, tapes[:], 10)
	tape_open(t, &w, &tapes[1], 1, 176, 60, 100) // reaches back to before they joined
	w.seats[1].here = false
	run(t, &w, tapes[:], 5)
	seat_join(&w, 1)
	seat_join(&w, 1) // two in one tick
	tape_open(t, &w, &tapes[2], 1, 181, 60, 60)
	run(t, &w, tapes[:], 10)
	// One leaves after the tick's input was taken, and the next joins before the tick is over.
	tick := w.s.tick + 1
	seat_input(t, &w, 1, tick)
	seat_join(&w, 1)
	w.truths[tick].seats[1] = {} // nobody's: not of the one who came, nor known of the one who left
	tape_open(t, &w, &tapes[3], 1, tick, 60, 60)
	w.seats[1].here = false
	run(t, &w, tapes[:], 1)
	w.seats[1].here = true
	run(t, &w, tapes[:], 160)
	first := [4]u32{1, 111, 121, 131}
	last := [4]u32{260, 276, 241, 252}
	for &tape, i in tapes {
		testing.expect_value(t, tape.state, Clip_State.Done)
		tape_check(t, &w, &tape, first[i], last[i])
	}
	testing.expect_value(t, errors, 0)
}

// The header gives back what the clip was opened with, and a reader refuses a clip of another
// build, format or world, before it reads a frame.
@(test)
clip_headers :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 30, 1 << 20, 10) { return }
	for _ in 0 ..< 20 { world_tick(t, &w) }
	tape: Tape
	defer tape_free(&tape)
	note := []u8{'a', 'i', 'm', 0, 255}
	tape_open(t, &w, &tape, 3, 18, 2, 1, note)
	note[0] = 'x' // copied
	tape_step(&w, &tape)
	info, body, fault := clip_info(tape.file[:])
	testing.expect_value(t, fault, Open_Fault.None)
	testing.expect_value(t, body, HEADER_BYTES + 2 * 4 + 5)
	testing.expect(t, info.build_hash == w.cd.build_hash && info.tick_rate == 60 && info.player == 69 && info.kinds == 2)
	testing.expect(t, info.mark == 18 && info.first == 11 && info.last == 19 && info.max_n[0] == SHIPS && info.max_n[1] == MINES)
	testing.expect_value(t, string(info.note), "aim\x00\xff")
	Case :: struct { at: int, value: u32, fault: Open_Fault }
	for cs in ([]Case{
		{0, 0, .Not_A_Clip}, {4, VERSION + 1, .Version}, {8, 1, .Other_Build}, {12, 1, .Other_Build},
		{16, 0, .Not_A_Clip}, {20, 0, .Not_A_Clip}, {20, codec.KINDS_MAX + 1, .Not_A_Clip}, {20, max(u32), .Not_A_Clip}, {20, 1, .Other_Build}, {20, 3, .Other_Build},
		{32, 0, .Not_A_Clip}, {36, 10, .Not_A_Clip}, {40, max(u32), .Not_A_Clip},
		{44, SHIPS + 1, .Other_Build}, {48, max(u32), .Other_Build},
	}) {
		bad := slice.clone(tape.file[:])
		defer delete(bad)
		endian.unchecked_put_u32le(bad[cs.at:], cs.value)
		d: Deck
		defer deck_free(&d)
		got := deck_make(&w, &d, bad)
		testing.expectf(t, got == cs.fault, "%d at byte %d: %v, not %v", cs.value, cs.at, got, cs.fault)
	}
	endian.unchecked_put_u32le(tape.file[32:], 12) // its first packet is of tick 11
	d: Deck
	defer deck_free(&d)
	testing.expect_value(t, deck_make(&w, &d, tape.file[:]), Open_Fault.None)
	testing.expect_value(t, reader_next(&d.r), Step.Broken)
	for n in 0 ..< body {
		_, _, cut := clip_info(tape.file[:n])
		if !testing.expect_value(t, cut, Open_Fault.Not_A_Clip) { break }
	}
}

// Plays what is left of a clip, whatever it holds: it ends within the ticks its bytes allow, and
// once broken stays so.
@(private = "file")
play_out :: proc(t: ^testing.T, w: ^World, d: ^Deck, clip: []u8) -> (ticks: int, end: Step) {
	move: Rep_Move
	fire: Rep_Fire
	for ticks = 0; ticks <= len(clip) / FRAME_BYTES; ticks += 1 {
		end = reader_next(&d.r)
		if end != .Tick { break }
		reader_input(&d.r, {&move, &fire})
	}
	testing.expect(t, end != .Tick)
	testing.expect_value(t, reader_next(&d.r), end)
	if end == .Broken { testing.expect(t, !reader_input(&d.r, {&move, &fire}) || d.r.taken) }
	return
}

// A file cut anywhere plays up to the cut: to its end when the cut is between two frames. One with
// wrong bytes never reads past itself.
@(test)
broken_files :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 60, 1 << 20, 10) { return }
	for _ in 0 ..< 31 { world_tick(t, &w) }
	for seat in ([]int{-1, 2}) {
		tape: Tape
		defer tape_free(&tape)
		tape_open(t, &w, &tape, seat, 31, 14, 0)
		tape_step(&w, &tape)
		_, at, _ := clip_info(tape.file[:])
		ends: [dynamic]int // where each frame ends
		defer delete(ends)
		append(&ends, at)
		for at < len(tape.file) {
			at += FRAME_BYTES + int(endian.unchecked_get_u32le(tape.file[at:])) + int(tape.file[at + 4]) + int(tape.file[at + 5]) << 8
			append(&ends, at)
		}
		testing.expect_value(t, len(ends), 22)
		for n := ends[0]; n < len(tape.file); n += 1 {
			clip := slice.clone(tape.file[:n]) // its own allocation, for the address sanitizer
			defer delete(clip)
			d: Deck
			defer deck_free(&d)
			if !testing.expect_value(t, deck_make(&w, &d, clip), Open_Fault.None) { return }
			ticks, end := play_out(t, &w, &d, clip)
			whole, exact := slice.binary_search(ends[:], n)
			if !exact { whole -= 1 }
			if !testing.expectf(t, ticks == whole && end == (.End if exact else .Broken), "cut at %d: %d ticks, %v", n, ticks, end) { return }
		}
		append(&tape.file, 1, 2, 3) // past its last tick: no part of it
		tape_check(t, &w, &tape, 11, 31)
		resize(&tape.file, len(tape.file) - 3)
		for _ in 0 ..< 3000 {
			clip := slice.clone(tape.file[:])
			defer delete(clip)
			for _ in 0 ..= rand.int_max(3) { clip[rand.int_max(len(clip))] = u8(rand.int_max(256)) }
			d: Deck
			defer deck_free(&d)
			if deck_make(&w, &d, clip) == .None { play_out(t, &w, &d, clip) }
		}
	}
}

// A clip of no player has no inputs, and one of a player has one in every frame: a file that says
// otherwise is broken, and so is a tick seen before it was.
@(test)
broken_inputs :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 60, 1 << 20, 10) { return }
	for _ in 0 ..< 5 { world_tick(t, &w) }
	w.l.seen[1 * PLAYERS + seat_index[0]] = 2 // at tick 1
	w.l.taken[1 * w.l.words] |= 1 << uint(seat_index[0])
	tapes: [3]Tape
	defer for &tape in tapes { tape_free(&tape) }
	seats := [3]int{1, -1, 0}
	for &tape, i in tapes {
		tape_open(t, &w, &tape, seats[i], 5, 5, 0)
		tape_step(&w, &tape)
	}
	endian.unchecked_put_u32le(tapes[0].file[24:], max(u32)) // a player's clip said to be of none
	endian.unchecked_put_u32le(tapes[1].file[24:], 5)
	for &tape in tapes {
		d: Deck
		defer deck_free(&d)
		testing.expect_value(t, deck_make(&w, &d, tape.file[:]), Open_Fault.None)
		testing.expect_value(t, reader_next(&d.r), Step.Broken)
		testing.expect(t, !d.r.taken && d.r.tick == 0)
	}
}

// An input of a frame is read to its last bit, and refused when a field is out of range, or bits are
// missing or left over.
@(test)
input_bits :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 60, 1 << 20, 10) { return }
	for _ in 0 ..< 10 { world_tick(t, &w) }
	tape: Tape
	defer tape_free(&tape)
	tape_open(t, &w, &tape, 0, 1, 0, 0)
	tape_step(&w, &tape)
	_, body, _ := clip_info(tape.file[:])
	size := int(endian.unchecked_get_u32le(tape.file[body:]))
	good, ones: [16]u8
	put := bits.writer(good[:])
	for v in ([][2]u32{{1, 1}, {1, 1}, {1, 32}}) { bits.put(&put, v[0], uint(v[1])) }
	codec.input_row_put(&put, &w.cd.input, []u8{5, 0, 7, 1}, nil) // yaw, keys, on
	n, ok := bits.finish(&put)
	testing.expect(t, ok && n == 8) // 34 bits, 3 of which fields follow, 21 of fields
	ones = good
	for i in 37 ..< 58 { ones[i / 8] |= 1 << uint(i % 8) } // yaw takes 12 bits, but not all of their values
	spare := good
	spare[7] |= 0x80
	Case :: struct { input: []u8, step: Step }
	for cs, i in ([]Case{{good[:8], .Tick}, {ones[:8], .Broken}, {spare[:8], .Broken}, {good[:9], .Broken}, {good[:7], .Broken}, {nil, .Broken}}) {
		resize(&tape.file, body + FRAME_BYTES + size)
		append(&tape.file, ..cs.input)
		tape.file[body + 4], tape.file[body + 5] = u8(len(cs.input)), 0
		d: Deck
		defer deck_free(&d)
		testing.expect_value(t, deck_make(&w, &d, tape.file[:]), Open_Fault.None)
		got := reader_next(&d.r)
		testing.expectf(t, got == cs.step && d.r.taken == (got == .Tick), "case %d: %v", i, got)
	}
}

// Two readers of one clip, one at the tick the player saw; and a rewound reader plays it all again.
@(test)
two_readers :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 100, 1 << 20, 10) { return }
	for _ in 0 ..< 90 { world_tick(t, &w) }
	tape: Tape
	defer tape_free(&tape)
	tape_open(t, &w, &tape, 0, 90, 59, max(u32)) // from the full of tick 31
	tape_step(&w, &tape)
	testing.expect_value(t, tape.state, Clip_State.Copying)
	now, then: Deck
	defer { deck_free(&now); deck_free(&then) }
	if !testing.expect_value(t, deck_make(&w, &now, tape.file[:]), Open_Fault.None) { return }
	if !testing.expect_value(t, deck_make(&w, &then, tape.file[:]), Open_Fault.None) { return }
	testing.expect_value(t, now.r.client.max_message, len(w.l.rec.out))
	for round in 0 ..< 3 {
		steps := 60 if round > 0 else 17 // rewound part way, and at the end
		for _ in 0 ..< steps {
			if !testing.expect_value(t, reader_next(&now.r), Step.Tick) || !deck_same(t, &w, &now, &tape) { return }
			for _ in 0 ..< 60 {
				if !now.r.taken || then.r.tick >= now.r.seen { break }
				if !testing.expect_value(t, reader_next(&then.r), Step.Tick) || !deck_same(t, &w, &then, &tape) { return }
			}
			testing.expect(t, then.r.tick <= now.r.tick)
		}
		if round > 0 { testing.expect_value(t, reader_next(&now.r), Step.End) }
		reader_rewind(&now.r)
		reader_rewind(&then.r)
		testing.expect(t, now.r.tick == 0 && !now.r.taken)
	}
}

// Fails allocation number left, counting down; the others are the context's.
@(private = "file")
Short :: struct { left: int, from: mem.Allocator }

@(private = "file")
short_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]u8, mem.Allocator_Error) {
	short := (^Short)(data)
	if mode == .Alloc || mode == .Alloc_Non_Zeroed {
		short.left -= 1
		if short.left == 0 { return nil, .Out_Of_Memory }
	}
	return short.from.procedure(short.from.data, mode, size, alignment, old, old_size, loc)
}

// Out of memory at any allocation of a log, a clip or a reader: refused, and nothing left behind.
@(test)
out_of_memory :: proc(t: ^testing.T) {
	w: World
	defer world_free(&w)
	if !world_make(t, &w, 30, 1 << 20, 10) { return }
	for _ in 0 ..< 12 { world_tick(t, &w) }
	tape: Tape
	defer tape_free(&tape)
	tape_open(t, &w, &tape, 0, 12, 5, 0)
	tape_step(&w, &tape)
	short := Short{from = context.allocator}
	failing := mem.Allocator{short_proc, &short}
	ships, mines := make(#soa[]Rep_Ship, SHIPS), make(#soa[]Rep_Mine, MINES)
	defer { delete(ships); delete(mines) }
	refused: [3]int
	for n in 1 ..= 60 {
		short.left = n
		l: Log
		if log_init(&l, &w.s, PLAYERS, 30, 1 << 16, 10, 60, failing) { log_destroy(&l, &w.s) } else { refused[0] += 1 }
		short.left = n
		c: Clip
		l = w.l
		l.allocator = failing
		if clip_open(&l, &c, 0, 12, 5, 0, []u8{1}) { clip_close(&c) } else { refused[1] += 1 }
		testing.expect(t, c.buf == nil)
		short.left = n
		r: Reader
		if reader_init(&r, &w.cd, {SHIPS, MINES}, {&ships, &mines}, tape.file[:], failing) == .None { reader_destroy(&r) } else { refused[2] += 1 }
		testing.expect(t, r.cd == nil)
	}
	testing.expect_value(t, refused[0], 9)
	testing.expect_value(t, refused[1], 3)
	testing.expect(t, refused[2] > 1 && refused[2] < 60)
	tape_check(t, &w, &tape, 1, 12) // the server and its log are as they were
}
