package replay

import "core:encoding/endian"
import "core:mem"
import "core:slice"
import "../bits"
import "../codec"
import "../transport"

MAGIC :: 0x504c4357 // "WCLP"
VERSION :: 1
NO_PLAYER :: -1
NOTE_MAX :: 4096
STEP_BYTES :: 256 * mem.Kilobyte

@(private)
HEADER_BYTES :: 44 // before max_n
@(private)
FRAME_BYTES :: 6 // before the packet

Clip_State :: enum u8 {
	Copying, // call clip_step again next tick
	Done,    // the last tick is out
	Lost,    // the log no longer had the next tick, logged: the clip ends before its last tick, or is empty
}

Clip :: struct {
	player:     int,
	mark:       u32,
	want, last: u32, // the ticks asked for
	next:       u32, // the next tick to copy, 0 before the first
	since, gen: u32, // the player's, from Log
	until:      u32, // the first tick of who had the index after them, 0 while they have it
	state:      Clip_State,
	have_prev:  bool,
	prev:       []u8, // the last input in the clip
	buf:        []u8, // what a step returns
	note:       []u8,
	allocator:  mem.Allocator,
}

// Opens a clip of player (NO_PLAYER for the world alone) around tick mark, the one to look at: from the
// last full snapshot at least before ticks earlier, or the oldest held, to after ticks later, or
// without end for max(u32). note is the game's own, at most NOTE_MAX bytes, copied. A step copies up
// to step_bytes, and always a whole tick. False, logged, when out of memory.
clip_open :: proc(l: ^Log, c: ^Clip, player: int, mark, before, after: u32, note: []u8 = nil, step_bytes := STEP_BYTES) -> bool {
	assert(l.ticks > 0, "wire: replay.clip_open: no log")
	assert(player == NO_PLAYER || player >= 0 && player < l.players, "wire: replay.clip_open: no such player")
	assert(len(note) <= NOTE_MAX, "wire: replay.clip_open: a note over NOTE_MAX")
	c^ = {player = player, mark = mark, want = mark - min(before, mark), last = mark + min(after, max(u32) - mark), allocator = l.allocator}
	if player != NO_PLAYER { c.since, c.gen = l.since[player], l.gen[player] }
	least := HEADER_BYTES + 4 * len(l.max_n) + len(note) + FRAME_BYTES + len(l.rec.out) + input_bytes(l.cd)
	err1, err2, err3: mem.Allocator_Error
	c.buf, err1 = make([]u8, max(step_bytes, least), c.allocator)
	c.prev, err2 = make([]u8, l.cd.input.row, c.allocator)
	c.note, err3 = slice.clone(note, c.allocator)
	if err1 != nil || err2 != nil || err3 != nil {
		transport.logf(l.log, .Error, "wire: replay.clip_open: out of memory")
		clip_close(c)
		return false
	}
	return true
}

clip_close :: proc(c: ^Clip) {
	delete(c.buf, c.allocator)
	delete(c.prev, c.allocator)
	delete(c.note, c.allocator)
	c^ = {}
}

// The clip's next bytes, for the end of its file; valid until the next step. None while the log has
// nothing new. Call it after log_tick, every tick from the one clip_open was called in.
@(require_results)
clip_step :: proc(l: ^Log, c: ^Clip) -> (bytes: []u8, state: Clip_State) {
	assert(c.buf != nil, "wire: replay.clip_step: a clip not open")
	if c.state != .Copying || l.newest == 0 { return nil, c.state }
	if c.player != NO_PLAYER && c.until == 0 && l.gen[c.player] != c.gen { c.until = l.since[c.player] }
	n := 0
	if c.next == 0 {
		c.next = start_of(l, c.want)
		if c.next == 0 { return nil, .Copying }
		if c.next > c.last {
			c.state = .Lost
			transport.logf(l.log, .Error, "wire: replay.clip_step: tick %d is too long ago, the log starts at %d", c.last, c.next)
			return nil, c.state
		}
		n = header_put(l, c)
	}
	in_max := input_bytes(l.cd)
	for _ in 0 ..< l.ticks {
		if c.next > l.newest { break }
		p := packet_of(l, c.next)
		if p == nil {
			c.state = .Lost
			transport.logf(l.log, .Error, "wire: replay.clip_step: the log dropped tick %d before the clip had it: give it more ticks, more world_bytes, or a larger step", c.next)
			break
		}
		if n + FRAME_BYTES + int(p.size) + in_max > len(c.buf) { break }
		n += frame_put(l, c, p, c.buf[n:])
		if c.next == c.last {
			c.state = .Done
			break
		}
		c.next += 1
	}
	return c.buf[:n], c.state
}

@(private)
header_put :: proc(l: ^Log, c: ^Clip) -> (n: int) {
	put :: proc(b: []u8, n: ^int, v: u32) {
		endian.unchecked_put_u32le(b[n^:][:4], v)
		n^ += 4
	}
	b := c.buf
	hash := l.cd.build_hash
	who := max(u32) if c.player == NO_PLAYER else u32(c.player)
	for v in ([]u32{MAGIC, VERSION, u32(hash & 0xffffffff), u32(hash >> 32), u32(l.tick_rate), u32(len(l.max_n)), who, c.mark, c.next, c.last, u32(len(c.note))}) { put(b, &n, v) }
	for m in l.max_n { put(b, &n, u32(m)) }
	n += copy(b[n:], c.note)
	return
}

// One tick: the packet p, and the player's input.
@(private)
frame_put :: proc(l: ^Log, c: ^Clip, p: ^Packet_At, b: []u8) -> (n: int) {
	size := int(p.size)
	from := int(p.at % i64(len(l.world)))
	n = FRAME_BYTES
	first := copy(b[n:][:size], l.world[from:])
	copy(b[n + first:][:size - first], l.world)
	n += size
	in_size := 0
	if c.player != NO_PLAYER { in_size = input_put(l, c, p.tick, b[n:][:input_bytes(l.cd)]) }
	endian.unchecked_put_u32le(b[:4], u32(size))
	b[4], b[5] = u8(in_size & 0xff), u8(in_size >> 8)
	return n + in_size
}

// The most bytes of a frame's input.
@(private)
input_bytes :: proc "contextless" (cd: ^codec.Codec) -> int {
	kd := &cd.input
	return (35 + kd.fields + kd.full_bits + 7 * (kd.lanes[0] + kd.lanes[1] + kd.lanes[2]) + 7) / 8
}

@(private)
input_put :: proc(l: ^Log, c: ^Clip, tick: u32, b: []u8) -> int {
	w := bits.writer(b)
	slot := int(tick) % l.ticks
	word, bit := slot * l.words + c.player / 64, uint(c.player % 64)
	// Only of the player the clip was opened for: the index may have had others.
	theirs := tick >= c.since && (c.until == 0 || tick < c.until)
	taken := theirs && l.row_tick[slot] == tick && l.taken[word] >> bit & 1 != 0
	bits.put(&w, u32(taken), 1)
	if taken {
		at := slot * l.players + c.player
		bits.put(&w, u32(l.fresh[word] >> bit & 1), 1)
		bits.put(&w, l.seen[at], 32)
		if row := l.cd.input.row; row > 0 {
			cur := l.rows[at * row:][:row]
			codec.input_row_put(&w, &l.cd.input, cur, c.prev if c.have_prev else nil)
			copy(c.prev, cur)
			c.have_prev = true
		}
	}
	n, ok := bits.finish(&w)
	assert(ok, "wire: replay: an input past input_bytes")
	return n
}
