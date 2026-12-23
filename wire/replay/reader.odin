package replay

import "core:encoding/endian"
import "core:mem"
import "../bits"
import "../codec"
import "../transport"

// What a clip's header says, checked only for its form. note is a part of the clip's bytes.
Info :: struct {
	build_hash:  u64, // codec.Codec.build_hash of the build that wrote it
	tick_rate:   int,
	player:      int, // the player's index then, or NO_PLAYER
	mark:        u32,
	first, last: u32, // the clip may end before last
	kinds:       int,
	max_n:       [codec.KINDS_MAX]int,
	note:        []u8,
}

Open_Fault :: enum u8 {
	None,
	Not_A_Clip,  // no clip, or a cut or broken header
	Version,     // of a newer or older format
	Other_Build, // another codec wrote it, or max_n differs: its packets mean something else
	Refused,     // logged: out of memory, or a max_n the codec does not take
}

Step :: enum u8 {
	Tick,   // the next tick is in the game's slices
	End,    // no more ticks: Reader.tick is short of info.last when the clip was cut
	Broken, // what follows is not a clip of this build: play no further
}

// Plays a clip: the world goes into the game's #soa slices tick by tick, like a client's, and each
// tick's input beside it. Two readers of one clip show both what the server had (at tick) and what
// the player saw (a second one, stepped to seen).
Reader :: struct {
	info:      Info,
	tick:      u32, // the tick in the slices, 0 before the first
	taken:     bool, // the player has an input at tick (reader_input), and seen and fresh are of it
	fresh:     bool, // it came in time; false: the last one repeated
	seen:      u32, // the newest snapshot tick the player had when making it, 0 for none
	client:    codec.Client, // events, presence: as for a client
	cd:        ^codec.Codec,
	clip:      []u8,
	body:      int, // where the frames start
	at:        int,
	row:       []u8, // the last input
	have_row:  bool,
	broken:    bool,
	allocator: mem.Allocator,
}

// Reads a clip's header, before a reader of it: for its note, or to size the slices.
@(require_results)
clip_info :: proc(clip: []u8) -> (info: Info, body: int, fault: Open_Fault) {
	if len(clip) < HEADER_BYTES || endian.unchecked_get_u32le(clip) != MAGIC { return {}, 0, .Not_A_Clip }
	if endian.unchecked_get_u32le(clip[4:]) != VERSION { return {}, 0, .Version }
	v: [7]u32 // from the tick rate on
	for &x, i in v { x = endian.unchecked_get_u32le(clip[16 + 4 * i:]) }
	info = {
		build_hash = endian.unchecked_get_u64le(clip[8:]),
		tick_rate  = int(v[0]),
		kinds      = int(v[1]),
		player     = NO_PLAYER if v[2] == max(u32) else int(v[2]),
		mark       = v[3],
		first      = v[4],
		last       = v[5],
	}
	note := int(v[6])
	if info.kinds < 1 || info.kinds > codec.KINDS_MAX || info.tick_rate < 1 || info.first == 0 || info.last < info.first { return {}, 0, .Not_A_Clip }
	body = HEADER_BYTES + 4 * info.kinds + note
	if len(clip) < body { return {}, 0, .Not_A_Clip }
	for k in 0 ..< info.kinds { info.max_n[k] = int(endian.unchecked_get_u32le(clip[HEADER_BYTES + 4 * k:])) }
	info.note = clip[body - note:body]
	return
}

// A reader of clip, which must outlive it, into dst: one ^#soa[]Kind a kind, max_n[k] long, as for
// codec.client_init. The clip may come from anywhere: every byte is checked as it is read.
@(require_results)
reader_init :: proc(r: ^Reader, cd: ^codec.Codec, max_n: []int, dst: []rawptr, clip: []u8, allocator: mem.Allocator, log: transport.Log_Proc = nil) -> Open_Fault {
	info, body, fault := clip_info(clip)
	if fault != .None { return fault }
	if info.build_hash != cd.build_hash || info.kinds != len(max_n) { return .Other_Build }
	for n, k in max_n { if info.max_n[k] != n { return .Other_Build } }
	r^ = {info = info, cd = cd, clip = clip, body = body, at = body, allocator = allocator}
	err: mem.Allocator_Error
	r.row, err = make([]u8, cd.input.row, allocator)
	if err != nil {
		transport.logf(log, .Error, "wire: replay.reader_init: out of memory")
		r^ = {}
		return .Refused
	}
	if !codec.client_init(&r.client, cd, max_n, dst, allocator, log, codec.recorder_bytes(cd, max_n)) {
		delete(r.row, allocator)
		r^ = {}
		return .Refused
	}
	return .None
}

reader_destroy :: proc(r: ^Reader) {
	if r.cd == nil { return }
	codec.client_destroy(&r.client)
	delete(r.row, r.allocator)
	r^ = {}
}

// Back to before the first tick. The slices keep what they hold until the next step replaces it.
reader_rewind :: proc "contextless" (r: ^Reader) {
	codec.client_reset(&r.client)
	r.at, r.tick, r.have_row, r.taken, r.broken = r.body, 0, false, false, false
}

// Steps to the next tick.
@(require_results)
reader_next :: proc(r: ^Reader) -> Step {
	assert(r.cd != nil, "wire: replay.reader_next: no clip")
	if r.broken { return .Broken }
	left := r.clip[r.at:]
	if len(left) == 0 || r.tick != 0 && r.tick == r.info.last { return .End }
	r.broken = true
	if len(left) < FRAME_BYTES { return .Broken }
	size, in_size := int(endian.unchecked_get_u32le(left)), int(left[4]) | int(left[5]) << 8
	if len(left) < FRAME_BYTES + size + in_size { return .Broken }
	left = left[FRAME_BYTES:]
	tick := r.info.first if r.tick == 0 else r.tick + 1
	// The input first: it changes nothing but the reader, and a refused packet changes nothing.
	if !input_take(r, tick, left[size:][:in_size]) || codec.client_apply(&r.client, left[:size]) != .None || r.client.newest != tick {
		r.taken = false
		return .Broken
	}
	r.tick = tick
	r.at += FRAME_BYTES + size + in_size
	r.broken = false
	return .Tick
}

// Writes the player's input at tick into the game's input structs (dst, as for codec.inputs_for);
// false, and dst as it was, with none.
reader_input :: proc(r: ^Reader, dst: []rawptr) -> bool {
	if !r.taken { return false }
	if r.cd.input.fields > 0 {
		ids := [1]u32{0}
		r.cd.input.apply(dst, r.row, 1, &codec.Lanes{s_ids = ids[:]})
	}
	return true
}

@(private)
input_take :: proc(r: ^Reader, tick: u32, b: []u8) -> bool {
	r.taken = false
	if r.info.player == NO_PLAYER { return len(b) == 0 }
	in_r := bits.reader(b)
	if bits.get(&in_r, 1) == 1 {
		r.taken, r.fresh, r.seen = true, bits.get(&in_r, 1) == 1, bits.get(&in_r, 32)
		if r.seen > tick { return false }
		if r.cd.input.fields > 0 {
			if codec.input_row_get(&in_r, &r.cd.input, r.row, !r.have_row) != .None { return false }
			r.have_row = true
		}
	}
	left := bits.left(&in_r)
	return !in_r.bad && left < 8 && bits.get(&in_r, uint(left)) == 0
}
