// Keeps the last seconds of a server in memory, and cuts clips of a player out of them: the world
// as the server had it, and what the player pressed and saw, tick by tick, to be played back later.
//
// The world is kept once for all players, as the packets of a codec.Recorder; the inputs as one row
// a player and tick. Both are rings, whose oldest ticks make way for new ones.
//
// The server, on its main thread: log_join when a player takes an index, log_input for each input it
// takes for a tick, log_tick after each server_capture. To keep something: clip_open, then clip_step
// every tick from that tick on, writing what it returns to a file, until it is Done. A step
// copies only so many bytes, so a clip costs no tick more than that; it runs from the oldest tick
// to the newest, faster than the ring drops them, and may go on past the tick it was opened at.
// A clip of no player that never ends is the replay of a whole match.
//
// A clip, little endian:
//   magic, version, build hash (8 bytes), ticks a second, kinds, player (max(u32) for none), mark,
//   first tick, last tick, bytes of note: 4 bytes each; max_n of each kind, 4 bytes each; the note.
//   Then a frame for each tick from first on, the first a full snapshot: 4 bytes the size of the
//   server's packet, 2 bytes the size of the input, the two. The input, a bit stream: 1 bit "an
//   input was taken", and if so 1 bit fresh, 32 bits the snapshot tick the player had, and
//   codec.input_row_put, against the last input in the clip.
//   A clip may end after any frame: its player left, or the server stopped.
//
// reader.odin plays one back.
package replay

import "core:mem"
import "../codec"
import "../transport"

// A world packet in the ring: tick, where, and how long.
@(private)
Packet_At :: struct {
	at:   i64, // in bytes ever written
	size: u32,
	tick: u32, // 0 for none
	full: bool,
}

Log :: struct {
	cd:        ^codec.Codec,
	max_n:     []int, // the server's
	rec:       codec.Recorder,
	world:     []u8, // the ring of packets: byte b of all ever written at b % len(world)
	head:      i64, // bytes ever written
	packets:   []Packet_At, // the packet of tick t at t % ticks
	newest:    u32, // the newest recorded tick, 0 for none
	ticks:     int,
	tick_rate: int,
	players:   int,
	words:     int, // of a bit for each player
	rows:      []u8, // ticks x players input rows, as the codec packs them
	seen:      []u32, // ticks x players: the snapshot tick the player had
	taken:     []u64, // ticks x words: an input was taken
	fresh:     []u64, // ticks x words, of the taken ones: it was the player's own, not the last one again
	row_tick:  []u32, // the tick the inputs at t % ticks are of
	since:     []u32, // per player index, the first tick of who has it now
	gen:       []u32, // per player index, how many had it
	log:       transport.Log_Proc,
	allocator: mem.Allocator,
}

// Keeps the last ticks of s: at most world_bytes of world packets (raised to two of the largest), and
// the input of every player index below players, at about row + 4 bytes a tick and player. A clip
// starts at a full snapshot, of which there is one every full_each ticks.
log_init :: proc(l: ^Log, s: ^codec.Server, players, ticks, world_bytes, full_each, tick_rate: int, allocator: mem.Allocator, log: transport.Log_Proc = nil) -> bool {
	assert(players > 0 && ticks > 0 && full_each > 0 && tick_rate > 0, "wire: replay.log_init: players, ticks, full_each and tick_rate must be above 0")
	l^ = {cd = s.codec, max_n = s.max_n, ticks = ticks, tick_rate = tick_rate, players = players, words = (players + 63) / 64, log = log, allocator = allocator}
	if !codec.recorder_init(s, &l.rec, full_each) {
		l^ = {}
		return false
	}
	err: [9]mem.Allocator_Error
	l.world, err[0] = make([]u8, max(world_bytes, 2 * len(l.rec.out)), allocator)
	l.packets, err[1] = make([]Packet_At, ticks, allocator)
	l.rows, err[2] = make([]u8, ticks * players * s.codec.input.row, allocator)
	l.seen, err[3] = make([]u32, ticks * players, allocator)
	l.taken, err[4] = make([]u64, ticks * l.words, allocator)
	l.row_tick, err[5] = make([]u32, ticks, allocator)
	l.since, err[6] = make([]u32, players, allocator)
	l.gen, err[7] = make([]u32, players, allocator)
	l.fresh, err[8] = make([]u64, ticks * l.words, allocator)
	for e in err {
		if e == nil { continue }
		transport.logf(log, .Error, "wire: replay.log_init: out of memory for %d ticks of %d players and %d bytes of world", ticks, players, world_bytes)
		log_destroy(l, s)
		return false
	}
	return true
}

// Before s is destroyed. Clips of l end: call clip_close on each.
log_destroy :: proc(l: ^Log, s: ^codec.Server) {
	if l.ticks == 0 { return }
	codec.recorder_destroy(s, &l.rec)
	delete(l.world, l.allocator)
	delete(l.packets, l.allocator)
	delete(l.rows, l.allocator)
	delete(l.seen, l.allocator)
	delete(l.taken, l.allocator)
	delete(l.fresh, l.allocator)
	delete(l.row_tick, l.allocator)
	delete(l.since, l.allocator)
	delete(l.gen, l.allocator)
	l^ = {}
}

// Index player belongs to someone new from the next tick on: no clip of who had it before goes on
// with their inputs, or the other way round.
log_join :: proc "contextless" (l: ^Log, player: int) {
	next := l.newest + 1 // wraps: 0 past the last tick, after which nothing is recorded
	l.since[player] = next
	l.gen[player] += 1 // wraps: a clip would have to stay open over 2^32 of them
	slot := int(next) % l.ticks
	if l.row_tick[slot] == next { l.taken[slot * l.words + player / 64] &~= 1 << uint(player % 64) }
}

// The input codec.inputs_for just gave for player at tick, the one the next log_tick records.
log_input :: proc "contextless" (l: ^Log, player: int, tick: u32, from: ^codec.Input_Server, fresh: bool) {
	if tick <= l.newest || !from.have_last { return }
	slot := int(tick) % l.ticks
	words := slot * l.words
	if l.row_tick[slot] != tick {
		l.row_tick[slot] = tick
		mem.zero_slice(l.taken[words:][:l.words])
	}
	at, bit := slot * l.players + player, u64(1) << uint(player % 64)
	row := len(from.last)
	copy(l.rows[at * row:][:row], from.last)
	l.seen[at] = from.seen_last
	l.taken[words + player / 64] |= bit
	if fresh { l.fresh[words + player / 64] |= bit } else { l.fresh[words + player / 64] &~= bit }
}

// Records the tick server_capture just took. Once for each, or clips end at the gap.
log_tick :: proc(l: ^Log, s: ^codec.Server) {
	pkt, full := codec.server_record(s, &l.rec)
	at := int(l.head % i64(len(l.world)))
	n := copy(l.world[at:], pkt)
	copy(l.world, pkt[n:])
	l.packets[int(s.tick) % l.ticks] = {at = l.head, size = u32(len(pkt)), tick = s.tick, full = full}
	l.head += i64(len(pkt))
	l.newest = s.tick
}

// The packet of tick, nil when the ring no longer has it.
@(private)
packet_of :: proc "contextless" (l: ^Log, tick: u32) -> ^Packet_At {
	p := &l.packets[int(tick) % l.ticks]
	return p if tick != 0 && p.tick == tick && p.at >= l.head - i64(len(l.world)) else nil
}

// The oldest tick a clip could start at now, 0 for none: how far back the log reaches. A world_bytes
// too small for the ticks shows here.
log_oldest :: proc "contextless" (l: ^Log) -> u32 { return start_of(l, 0) }

// The newest full snapshot at or before want, else the oldest one held; 0 for none.
@(private)
start_of :: proc "contextless" (l: ^Log, want: u32) -> (tick: u32) {
	for back in 0 ..< min(u32(l.ticks), l.newest) {
		p := packet_of(l, l.newest - back)
		if p == nil { break }
		if !p.full { continue }
		tick = p.tick
		if tick <= want { break }
	}
	return
}
