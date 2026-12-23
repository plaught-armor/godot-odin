// Snapshot sync of SoA state over package wire, for Godot games: the server's entities reach every
// client as deltas against the tick that client acked, and each client's inputs reach the server,
// over one wire Endpoint.
//
// This package imports godot and wire; godot never imports it, and a project that does not import
// it needs no wire. A project that does builds with `-collection:wire=<godot-odin>/wire`.
//
// The game's state and input structs carry wire tags, and tools/codecgen makes their codec (see
// wire/codec/codec.odin): server and client pass the same codec, max_n and tick rate, and
// build_hash of them as the endpoints' endpoint.Config.build_hash, so a peer built from another
// schema or seed, or with other numbers, is refused at hello.
// What this package adds to wire: wire's messages logged as engine errors and warnings, and the
// frame loop that ties a wire snapshot and the inputs to an endpoint's channels. Full snapshots
// ride CHANNEL_FULL (reliable), so a late joiner gets one at any loss rate; deltas ride
// CHANNEL_DELTA (sequenced), so a lost delta costs only itself; inputs, which carry the snapshot
// ack, ride CHANNEL_INPUT (unreliable), each packet with the last few ticks' inputs. One-off
// messages (codecgen --message: a purchase, a chat line) ride CHANNEL_MSG (reliable), batched:
// server_msg and client_msg queue one, and server_tick and client_send_input send what is queued.
//
// A client may predict (client_predict, over codec.Predict and codec.Clock): it runs its own ids
// (its avatar, say) ahead of the snapshots, and each snapshot corrects them, replaying the inputs
// since. client_frame then runs the ticks due, sends the inputs, and decays the corrections, which
// client_draw shows smoothed. The server marks such ids with set_owned, so their changes go the
// tick they happen.
//
// server_log_start keeps the last seconds in memory (package wire/replay), and server_clip cuts a
// player's out of them, to be played back.
//
// One Server or Client per Endpoint, on the endpoint's thread.
package Netsync

import "core:mem"
import "core:os"
import "../../godot"
import "wire:transport"
import "wire:endpoint"
import "wire:codec"
import "wire:interest"
import "wire:replay"

CHANNEL_FULL :: 0
CHANNEL_DELTA :: 1
CHANNEL_INPUT :: 2
CHANNEL_MSG :: 3

// The furthest a client's acks may fall behind before it is dropped, and the longest it may hold a
// despawned id before it is sent a full snapshot, in seconds of the server's ticks (cut_silent,
// refresh_holders).
ACK_LIMIT_S :: 10

// The channels an endpoint that carries a snapshot opens, first in its list: pass CHANNELS[:] as
// endpoint.Config.channels, or start a longer list with these four.
CHANNELS := [4]endpoint.Channel_Kind{CHANNEL_FULL = .Reliable, CHANNEL_DELTA = .Sequenced, CHANNEL_INPUT = .Unreliable, CHANNEL_MSG = .Reliable}

// A batch fits one frame, and the largest message the codec sends alone is one the endpoint takes.
#assert(codec.MSG_BATCH_BYTES <= endpoint.FRAG_BYTES)
#assert(codec.MSG_MAX_BYTES == endpoint.MAX_MESSAGE)

// One connection's messages: the batch being filled, and what came in. It must not move once
// msg_conn_init has run (its writer points into buf, and the send proc at it).
Msg_Conn :: struct {
	out:          codec.Msg_Out,
	lg:           codec.Msg_Log,
	buf:          [codec.MSG_BUF_BYTES]u8,
	e:            ^endpoint.Endpoint, // for the send proc, set before each put and flush
	conn:         endpoint.Conn_Handle,
	now_ns:       i64,
	blocked:      int, // sends endpoint.send refused (a full reliable window): the batch waits for the next
	// Incoming batches, and the ones refused. The sender is a codec of the same build_hash, so a
	// refused batch is never packet loss (the channel is reliable): the peer is broken or hostile.
	stats:        codec.Msg_Stats,
	refused:      u64,
	space_logged: bool,
}

// The messages of the last event: valid until the next server_event or client_event. Read them
// with inbox(&s.inbox, Net_Msg), Net_Msg being the codec's generated Msg union.
Inbox :: struct {
	out:    []u8, // MSG_BATCH_MAX slots of stride bytes
	stride: int,
	n:      int,
	from:   endpoint.Conn_Handle,
	arena:  codec.Msg_Arena, // reset for each batch
	big:    []u8, // the send scratch for a message too large for a batch, shared by every Msg_Conn
}

// The decoded messages in ib, as the codec's Msg union T.
inbox :: proc(ib: ^Inbox, $T: typeid) -> []T {
	assert(size_of(T) == ib.stride, "Netsync.inbox: T is not the codec's Msg union")
	return ([^]T)(raw_data(ib.out))[:ib.n]
}

@(private)
inbox_init :: proc(ib: ^Inbox, cd: ^codec.Codec, allocator: mem.Allocator) -> bool {
	ib^ = {stride = cd.msgs.stride}
	if cd.msgs.count == 0 { return true }
	// The arena is the codec's bound for one batch, so a valid peer never meets Fault.Space: 0 when
	// no message holds a string or a slice.
	if cd.msgs.arena < 0 || cd.msgs.stride <= 0 {
		godot.error("odin: Netsync: the codec's message table is empty: rerun tools/codecgen")
		return false
	}
	err1, err2, err3: mem.Allocator_Error
	ib.out, err1 = make([]u8, codec.MSG_BATCH_MAX * cd.msgs.stride, allocator)
	ib.arena.buf, err2 = make([]u8, cd.msgs.arena, allocator)
	ib.big, err3 = make([]u8, codec.MSG_MAX_BYTES + 8, allocator)
	if err1 != nil || err2 != nil || err3 != nil {
		inbox_destroy(ib, allocator)
		godot.error("odin: Netsync: out of memory for messages")
		return false
	}
	return true
}

@(private)
inbox_destroy :: proc(ib: ^Inbox, allocator: mem.Allocator) {
	delete(ib.out, allocator)
	delete(ib.arena.buf, allocator)
	delete(ib.big, allocator)
	ib^ = {}
}

@(private)
msg_conn_init :: proc(mc: ^Msg_Conn, cd: ^codec.Codec, ib: ^Inbox, conn: endpoint.Conn_Handle) {
	mc^ = {conn = conn}
	if cd.msgs.count > 0 { codec.msg_out_init(&mc.out, cd, mc.buf[:], ib.big, &mc.lg, engine_log, msg_conn_send, mc) }
}

@(private)
msg_conn_send :: proc(user: rawptr, batch: []u8) -> bool {
	mc := (^Msg_Conn)(user)
	err := endpoint.send(mc.e, mc.conn, CHANNEL_MSG, batch, mc.now_ns)
	if err == .Ok { return true }
	mc.blocked += 1
	if mc.blocked == 1 {
		godot.warn("odin: Netsync: connection %d takes no messages for now (%v): the queued ones wait, a full batch refuses more (logged once a connection)", mc.conn.index, err)
	}
	return false
}

@(private)
msg_queue :: proc(mc: ^Msg_Conn, e: ^endpoint.Endpoint, m: rawptr, stride: int, size: int, now_ns: i64) -> bool {
	if mc.out.cd == nil || size != stride {
		godot.error("odin: Netsync: a message for a codec without --message, or not its Msg union")
		return false
	}
	mc.e, mc.now_ns = e, now_ns
	return codec.msg_put(&mc.out, m)
}

@(private)
msg_send_queued :: proc(mc: ^Msg_Conn, e: ^endpoint.Endpoint, now_ns: i64) -> bool {
	if mc.out.cd == nil { return true }
	mc.e, mc.now_ns = e, now_ns
	return codec.msg_flush(&mc.out)
}

// Decodes one batch from the peer into ib. A refused batch is counted on the connection; Space,
// which a valid peer cannot cause, is also logged, once per connection.
@(private)
msg_take :: proc(cd: ^codec.Codec, ib: ^Inbox, mc: ^Msg_Conn, ev: endpoint.Event) {
	if cd.msgs.count == 0 {
		mc.refused += 1
		return
	}
	codec.msg_arena_reset(&ib.arena)
	n, f := codec.msg_decode(cd, ev.data, raw_data(ib.out), codec.MSG_BATCH_MAX, &ib.arena, &mc.stats)
	ib.n, ib.from = n, ev.conn
	if f == .None { return }
	mc.refused += 1
	if f == .Space && !mc.space_logged {
		mc.space_logged = true
		godot.error("odin: Netsync: a message batch took more than the codec's arena bound: a broken or hostile peer")
	}
}

// wire's messages as engine errors, warnings and prints.
engine_log :: proc(level: transport.Log_Level, msg: string) {
	switch level {
	case .Error: godot.error("odin: %s", msg)
	case .Warning: godot.warn("odin: %s", msg)
	case .Info: godot.print("odin: %s", msg)
	}
}

Server :: struct {
	snap:      codec.Server,
	peers:     []codec.Peer, // by connection index; live ones initialized
	inputs:    []codec.Input_Server, // by connection index
	live:      []endpoint.Conn_Handle,
	is_live:   []bool,
	allocator: mem.Allocator,
	dropped:   int, // snapshots endpoint.send refused (a full window or table)
	cut:       int, // clients dropped over ACK_LIMIT_S (cut_silent)
	msgs:      []Msg_Conn, // by connection index
	inbox:     Inbox,
	cd:        ^codec.Codec,
	tick_rate: int,
	over_max:  bool, // a connection past max_conns was logged (server_event)
	// Per kind: interest (max_n 0 for a kind every client gets whole; one view per connection
	// index, whose set it builds each tick), and the ids a client holds of it (0 for max_n).
	interest:  []interest.Interest,
	max_held:  []int,
	// The newest ack each connection sent since the last tick (newest 0 for none), by connection
	// index; server_tick folds each just before that client's encode.
	acks:      []codec.Ack,
	joined:    []u32, // by connection index: the server's tick when it connected
	// server_tick's ranges: one Worker each, made at init; the live peers and their acks, by
	// position, with each one's connection index.
	workers:   []codec.Worker,
	ranges:    int, // this tick's ranges, over tick_n live clients
	tick_n:    int,
	tick_peer: []^codec.Peer,
	tick_ack:  []codec.Ack,
	tick_conn: []int,
	// Per culled kind, the scratch of its interest.update ranges over the view words, at most one
	// per worker (none when the views fit in one word); the kind and pass parallel_for runs.
	iworkers:  [][]Interest_Worker,
	upd_kind:  int,
	upd_pass:  int,
	log:       replay.Log, // server_log_start's; ticks 0 for none
}

// The struct field interest hides the package inside Server.
@(private)
Interest_Worker :: interest.Worker

// What both endpoints' endpoint.Config.build_hash must be: the codec's hash with every max_n and
// the tick rate, the ones server_init, client_init and client_predict get (codec.session_hash).
build_hash :: proc "contextless" (cd: ^codec.Codec, max_n: []int, tick_rate := 60) -> u64 {
	return codec.session_hash(cd, max_n, tick_rate)
}

// cd is the generated codec; max_n and src are as codec.server_init takes them (per kind,
// the most entities and the game's ^#soa[]Kind), and must outlive the server. max_conns is the
// endpoint.Config.max_conns (0 for 64). tick_rate is server_tick's calls a second, for set_budget.
// workers is the most threads server_tick runs interest and encodes on (0 for one per core);
// each holds its own scratch. Every kind goes whole to every client until server_interest culls it.
server_init :: proc(s: ^Server, cd: ^codec.Codec, max_n: []int, src: []rawptr, max_conns: int, allocator := context.allocator, tick_rate := 60, workers := 0) -> bool {
	assert(tick_rate >= 1, "odin: Netsync.server_init: tick_rate below 1")
	s^ = {allocator = allocator, cd = cd, tick_rate = tick_rate}
	n := max_conns if max_conns > 0 else 64
	if !codec.server_init(&s.snap, cd, max_n, src, allocator, engine_log) { return false }
	if !inbox_init(&s.inbox, cd, allocator) {
		server_destroy(s)
		return false
	}
	err1, err2, err3, err4, err5, err6, err7, err8, err9, err10, err11, err12, err13, err14: mem.Allocator_Error
	s.peers, err1 = make([]codec.Peer, n, allocator)
	s.inputs, err2 = make([]codec.Input_Server, n, allocator)
	s.live, err3 = make([]endpoint.Conn_Handle, n, allocator)
	s.is_live, err4 = make([]bool, n, allocator)
	s.msgs, err5 = make([]Msg_Conn, n, allocator)
	s.interest, err6 = make([]interest.Interest, len(max_n), allocator)
	s.iworkers, err13 = make([][]interest.Worker, len(max_n), allocator)
	s.max_held, err7 = make([]int, len(max_n), allocator)
	s.acks, err8 = make([]codec.Ack, n, allocator)
	s.workers, err9 = make([]codec.Worker, workers if workers > 0 else max(os.get_processor_core_count(), 1), allocator)
	s.tick_peer, err10 = make([]^codec.Peer, n, allocator)
	s.tick_ack, err11 = make([]codec.Ack, n, allocator)
	s.tick_conn, err12 = make([]int, n, allocator)
	s.joined, err14 = make([]u32, n, allocator)
	if err1 != nil || err2 != nil || err3 != nil || err4 != nil || err5 != nil || err6 != nil || err7 != nil || err8 != nil || err9 != nil || err10 != nil || err11 != nil || err12 != nil || err13 != nil || err14 != nil {
		server_destroy(s)
		godot.error("odin: Netsync.server_init: out of memory")
		return false
	}
	for &in_s in s.inputs {
		if !codec.input_server_init(&in_s, cd, allocator, engine_log) {
			server_destroy(s)
			return false
		}
	}
	for &wk in s.workers {
		if !codec.worker_init(&s.snap, &wk) {
			server_destroy(s)
			godot.error("odin: Netsync.server_init: out of memory")
			return false
		}
	}
	return true
}

server_destroy :: proc(s: ^Server) {
	for live, i in s.is_live { if live { codec.peer_destroy(&s.snap, &s.peers[i]) } }
	for &it in s.interest { interest.destroy(&it) }
	for ws in s.iworkers {
		for &wk in ws { interest.worker_destroy(&wk, s.allocator) }
		delete(ws, s.allocator)
	}
	delete(s.iworkers, s.allocator)
	delete(s.interest, s.allocator)
	delete(s.max_held, s.allocator)
	for &wk in s.workers { codec.worker_destroy(&wk) }
	delete(s.workers, s.allocator)
	delete(s.acks, s.allocator)
	delete(s.tick_peer, s.allocator)
	delete(s.tick_ack, s.allocator)
	delete(s.tick_conn, s.allocator)
	delete(s.joined, s.allocator)
	replay.log_destroy(&s.log, &s.snap)
	codec.server_destroy(&s.snap)
	for &in_s in s.inputs { codec.input_server_destroy(&in_s) }
	delete(s.peers, s.allocator)
	delete(s.inputs, s.allocator)
	delete(s.live, s.allocator)
	delete(s.is_live, s.allocator)
	delete(s.msgs, s.allocator)
	inbox_destroy(&s.inbox, s.allocator)
	s^ = {}
}

// Takes the server endpoint's event: connections come and go, input packets file their inputs
// and move the client's baseline, message batches fill s.inbox (from s.inbox.from). Returns true
// when the event was an input packet or a message batch, which the game does not see as such.
// A connection past server_init's max_conns gets nothing, logged once as an error.
server_event :: proc(s: ^Server, ev: endpoint.Event) -> bool {
	s.inbox.n = 0
	i := int(ev.conn.index)
	if i >= len(s.peers) {
		if !s.over_max {
			s.over_max = true
			godot.error("odin: Netsync.server_event: connection index %d is past server_init's max_conns %d: it gets no snapshots, and nothing it sends is read; make endpoint.Config.max_conns the same", i, len(s.peers))
		}
		return false
	}
	#partial switch ev.kind {
	case .Connected:
		if s.is_live[i] { conn_drop(s, i) }
		// No budget until set_budget; culled kinds relevant to nothing until its view and groups.
		if !codec.peer_init(&s.snap, &s.peers[i], max_held = s.max_held) {
			godot.error("odin: Netsync.server_event: out of memory for connection %d: it gets no snapshots", i)
			return false
		}
		for &it, k in s.interest {
			if it.max_n == 0 { continue }
			if !interest.view_open(&it, i) {
				codec.peer_destroy(&s.snap, &s.peers[i])
				return false
			}
			// Empty, not nil (nil is every id), until the next server_tick builds it.
			s.peers[i].kinds[k].relevant = interest.view_set(&it, i)
		}
		s.live[i], s.is_live[i], s.acks[i], s.joined[i] = ev.conn, true, {}, s.snap.tick
		codec.input_server_reset(&s.inputs[i])
		if s.log.ticks > 0 { replay.log_join(&s.log, i) }
		msg_conn_init(&s.msgs[i], s.cd, &s.inbox, ev.conn)
	case .Disconnected, .Timed_Out:
		if s.is_live[i] && s.live[i] == ev.conn { conn_drop(s, i) }
	case .Message:
		if !s.is_live[i] || s.live[i] != ev.conn { return false }
		if ev.channel == CHANNEL_MSG {
			msg_take(s.cd, &s.inbox, &s.msgs[i], ev)
			return true
		}
		if ev.channel != CHANNEL_INPUT { return false }
		// A refused packet is counted in the client's Input_Stats; the next one carries its inputs.
		// The newest ack waits for server_tick; one for the same tick adds its applied ticks.
		if ack, ok := codec.input_server_take(&s.inputs[i], ev.data, s.snap.tick); ok {
			q := &s.acks[i]
			if ack.newest > q.newest {
				q^ = ack
			} else if ack.newest == q.newest {
				q.mask |= ack.mask
			}
		}
		return true
	}
	return false
}

// Ends connection index i: its holds on despawned ids go (codec.peer_destroy), and its views close.
@(private)
conn_drop :: proc(s: ^Server, i: int) {
	codec.peer_destroy(&s.snap, &s.peers[i])
	for &it in s.interest { if it.max_n != 0 { interest.view_close(&it, i) } }
	s.is_live[i], s.acks[i] = false, {}
}

// Writes conn's input for tick into the game's input structs (dst, one pointer per --input
// struct, in codecgen's order). With none for tick the last one repeats and fresh is false; for a
// connection that is gone, or before its first input, dst is left as it is.
server_input :: proc(s: ^Server, conn: endpoint.Conn_Handle, tick: u32, dst: []rawptr) -> (fresh: bool) {
	i := int(conn.index)
	if i >= len(s.peers) || !s.is_live[i] || s.live[i] != conn { return false }
	fresh = codec.inputs_for(&s.inputs[i], tick, dst)
	if s.log.ticks > 0 { replay.log_input(&s.log, i, tick, &s.inputs[i], fresh) }
	return
}

// The newest snapshot tick conn had applied when it made the input server_input gave last: what the
// player was looking at, or a little newer than that: an entity whose packet was lost reaches it a
// round trip later. 0 before its first input or snapshot, and for a connection that is gone. The
// client's own word: bound how far back a hit test goes.
server_seen :: proc(s: ^Server, conn: endpoint.Conn_Handle) -> (tick: u32) {
	i := int(conn.index)
	if i >= len(s.peers) || !s.is_live[i] || s.live[i] != conn { return 0 }
	return s.inputs[i].seen_last
}

// Writes what entity id of a kind was at an earlier tick into dst, a pointer to a one-slot
// #soa[]Kind of the game's struct: codec.server_past, for a hit test at the tick of server_seen.
server_past :: proc(s: ^Server, kind: int, id: u32, tick: u32, dst: rawptr) -> (ok: bool) {
	return codec.server_past(&s.snap, kind, id, tick, dst)
}

// Keeps the last seconds of the game in s.log from the next tick on, until server_destroy: the world
// once, in at most world_bytes (raised to two of its largest snapshots), and each input server_input
// gives. A world_bytes too small for the seconds keeps fewer: replay.log_oldest(&s.log) is the first
// tick held. A clip starts at a full snapshot, of which there is one every full_seconds. False,
// logged, when out of memory.
server_log_start :: proc(s: ^Server, seconds := 30, world_bytes := 16 * mem.Megabyte, full_seconds := 5) -> bool {
	assert(seconds > 0 && full_seconds > 0, "odin: Netsync.server_log_start: seconds and full_seconds must be above 0")
	assert(s.log.ticks == 0, "odin: Netsync.server_log_start: called twice")
	return replay.log_init(&s.log, &s.snap, len(s.peers), seconds * s.tick_rate, world_bytes, full_seconds * s.tick_rate, s.tick_rate, s.allocator, engine_log)
}

// Opens a clip of conn's player around tick mark: replay.clip_open, which says what before, after and
// note are. Call replay.clip_step(&s.log, c) after every server_tick from then on, and write what it
// returns to the end of a file, until it is not .Copying; then replay.clip_close. conn may have left,
// as long as nobody else has its index. False when somebody has, or, logged, when out of memory.
// For the world alone, or a whole match: replay.clip_open(&s.log, c, replay.NO_PLAYER, ...).
server_clip :: proc(s: ^Server, c: ^replay.Clip, conn: endpoint.Conn_Handle, mark, before, after: u32, note: []u8 = nil) -> bool {
	i := int(conn.index)
	if i >= len(s.peers) || s.live[i] != conn { return false }
	return replay.clip_open(&s.log, c, i, mark, before, after, note)
}

// Queues message m (a pointer to the codec's Msg union) for conn; server_tick sends it. A batch
// it fills goes out now. False when m was not taken: refused (logged), conn is gone, or the batch
// is full and its send was refused (counted in s.msgs[conn.index].blocked), so queue it again
// later. One that was taken arrives, once and in order, as long as the connection lasts.
server_msg :: proc(s: ^Server, e: ^endpoint.Endpoint, conn: endpoint.Conn_Handle, m: ^$T, now_ns: i64) -> bool {
	i := int(conn.index)
	if i >= len(s.peers) || !s.is_live[i] || s.live[i] != conn { return false }
	return msg_queue(&s.msgs[i], e, m, s.inbox.stride, size_of(T), now_ns)
}

// Drops each client whose newest acked snapshot, or its connect while it acked none, is more than
// ACK_LIMIT_S of ticks behind. A client holds the ids it was sent until it acks their despawn, so
// one that never acks would keep every id from being used again. Counted in ticks, a server that
// stands still drops nobody. The game's on_event gets Disconnected, as for a connection the
// endpoint closes itself.
@(private)
cut_silent :: proc(s: ^Server, e: ^endpoint.Endpoint, now_ns: i64) {
	limit := ACK_LIMIT_S * s.tick_rate
	for i in s.tick_conn[:s.tick_n] {
		if !s.is_live[i] { continue } // an event below may have dropped it
		acked := s.peers[i].acked
		behind := int(s.snap.tick - max(acked, s.joined[i]))
		if behind <= limit { continue }
		godot.warn("odin: Netsync.server_tick: connection %d dropped: it acked no snapshot for %d ticks (its newest ack: %d; the limit: %d s)", i, behind, acked, ACK_LIMIT_S)
		cut_conn(s, e, i, now_ns)
	}
}

// Sends a full snapshot to each client that still holds an id ACK_LIMIT_S of ticks after its
// despawn. Its ack of the full frees every such id. On a bad link that is one late snapshot; a
// client that claimed each despawn's packet lost to keep the ids has nothing else left to ack, so
// cut_silent drops it if it does not ack the full either. Once a second of ticks, and it looks at
// the clients only when such an id exists.
@(private)
refresh_holders :: proc(s: ^Server) {
	limit := ACK_LIMIT_S * s.tick_rate
	if s.snap.tick % u32(s.tick_rate) != 0 || codec.held_despawned_age(&s.snap) <= limit { return }
	for live, i in s.is_live {
		if !live { continue }
		age, kind, id, forced := codec.peer_free_held(&s.snap, &s.peers[i], limit)
		if !forced { continue }
		godot.print("odin: Netsync.server_tick: connection %d gets a full snapshot: it holds kind %s's id %d, despawned %d ticks ago (the limit: %d s)", i, s.cd.kinds[kind].name, id, age, ACK_LIMIT_S)
	}
}

// Ends live connection index i from the server's side, and tells the game. Its on_event may itself
// end or take in connections, or spawn and despawn.
@(private)
cut_conn :: proc(s: ^Server, e: ^endpoint.Endpoint, i: int, now_ns: i64) {
	conn := s.live[i]
	s.cut += 1
	endpoint.disconnect(e, conn, now_ns)
	if e.cfg.on_event != nil { e.cfg.on_event(e.cfg.user, e, {kind = .Disconnected, conn = conn}) }
	if s.is_live[i] && s.live[i] == conn { conn_drop(s, i) }
}

// Captures the game's state as the next tick (s.snap.tick) and queues it for every connected
// client, then sends each client's queued messages. A client whose acks fell ACK_LIMIT_S behind
// is dropped, and on_event gets its Disconnected from inside this call (cut_silent). False when
// the capture was refused (logged), and always once the last tick, max(u32), was captured.
server_tick :: proc(s: ^Server, e: ^endpoint.Endpoint, now_ns: i64) -> bool {
	for live, i in s.is_live {
		if live { msg_send_queued(&s.msgs[i], e, now_ns) }
	}
	if !codec.server_capture(&s.snap) { return false }
	// Before anything below can fail: the log takes every captured tick.
	if s.log.ticks > 0 { replay.log_tick(&s.log, &s.snap) }
	for &it, k in s.interest {
		if it.max_n == 0 { continue }
		if s.snap.despawned { interest.sweep_marks(&it, codec.server_present(&s.snap, k)) }
		if !update_interest(s, k) { return false }
		for live, i in s.is_live {
			if live { s.peers[i].kinds[k].relevant = interest.view_set(&it, i) }
		}
	}
	// Each live client's queued ack and encode, in ranges of clients over the workers; then the
	// workers' hold changes in range order, so the server ends as one thread would leave it.
	n := 0
	for live, i in s.is_live {
		if !live { continue }
		s.tick_peer[n], s.tick_ack[n], s.tick_conn[n] = &s.peers[i], s.acks[i], i
		s.acks[i] = {}
		// The newest input tick held for the client against this one: a predicting client's
		// clock steers by it (codec.Clock).
		s.peers[i].slack = codec.input_slack(&s.inputs[i], s.snap.tick)
		n += 1
	}
	// A range of fewer than STEP_MIN clients costs more in the pool than it saves.
	s.ranges, s.tick_n = clamp(n / STEP_MIN, 1, len(s.workers)), n
	godot.parallel_for(step_ranges, s, s.ranges, 1)
	ok := true
	for &wk, w in s.workers[:s.ranges] {
		if wk.failed >= 0 {
			lo := w * n / s.ranges
			godot.error("odin: Netsync.server_tick: out of memory encoding for connection %d: the tick sends nothing", s.tick_conn[lo + wk.failed])
			ok = false
		}
		codec.worker_replay(&s.snap, &wk)
	}
	if !ok { return false }
	// After the encode: an owned id's despawn went first with its mark on. Not at the end: on_event,
	// called from cut_silent, may despawn, and those marks are the next tick's.
	if s.snap.despawned {
		for p in s.tick_peer[:n] { codec.peer_sweep_owned(&s.snap, p) }
		s.snap.despawned = false
	}
	for p, j in s.tick_peer[:n] {
		// nil: nothing the budget lets go this tick, or a full snapshot still on its way.
		if p.pkt == nil { continue }
		if endpoint.send(e, s.live[s.tick_conn[j]], CHANNEL_FULL if p.pkt_full else CHANNEL_DELTA, p.pkt, now_ns) != .Ok {
			// Never acked, so the server folds it as lost and sends what it held again.
			s.dropped += 1
		}
	}
	cut_silent(s, e, now_ns)
	refresh_holders(s)
	return true
}

STEP_MIN :: 64

// interest.update of kind k: on the main thread when its views fit in one word, else its three
// range passes over the view words on parallel_for, one range per interest worker.
@(private)
update_interest :: proc(s: ^Server, k: int) -> bool {
	it := &s.interest[k]
	ws := s.iworkers[k]
	if len(ws) == 0 { return interest.update(it, codec.server_present(&s.snap, k)) }
	if !interest.update_begin(it, codec.server_present(&s.snap, k)) { return false }
	s.upd_kind = k
	for pass in 1 ..= 3 {
		s.upd_pass = pass
		godot.parallel_for(interest_ranges, s, len(ws), 1)
	}
	interest.update_end(it)
	return true
}

// parallel_for's body: ranges begin ..< end of this pass over the kind's view words.
@(private)
interest_ranges :: proc(s: ^Server, begin, end: int) {
	it, ws := &s.interest[s.upd_kind], s.iworkers[s.upd_kind]
	nw := interest.view_words(it)
	for w in begin ..< end {
		lo, hi := w * nw / len(ws), (w + 1) * nw / len(ws)
		switch s.upd_pass {
		case 1: interest.update_build_range(it, lo, hi, &ws[w])
		case 2: interest.update_copy_range(it, lo, hi)
		case 3: interest.update_finish_range(it, lo, hi, &ws[w])
		}
	}
}

// parallel_for's body: ranges begin ..< end of this tick's live clients, one worker each.
@(private)
step_ranges :: proc(s: ^Server, begin, end: int) {
	for w in begin ..< end {
		lo, hi := w * s.tick_n / s.ranges, (w + 1) * s.tick_n / s.ranges
		codec.server_step_range(&s.snap, s.tick_peer[lo:hi], s.tick_ack[lo:hi], &s.workers[w])
	}
}

// Culls kind: from now each client gets only the kind's entities relevant to it, those in its
// view's grid neighbourhood (set_view), in a group it joined (join_group), or always relevant
// (set_always); a client with none of these gets none of the kind. dims is 2 or 3, radius the view
// radius and the grid's cell size (a neighbourhood is the 3x3 or 3x3x3 cells around the view, or
// within radius with set_view's exact). The kind's positions come from set_positions_2d or _3d.
// A client's set holds at most max_relevant ids (past that it holds every always-relevant id and,
// in the places left, a window of the others that moves each tick, and logs an error), and a client
// connecting from now on holds at most twice that of the kind, so its memory follows max_relevant,
// not the kind's max_n.
server_interest :: proc(s: ^Server, kind, dims: int, radius: f32, max_groups := 0, max_relevant := 1024) -> bool {
	if kind < 0 || kind >= len(s.interest) || s.interest[kind].max_n != 0 {
		godot.error("odin: Netsync.server_interest: kind %d out of range or already culled", kind)
		return false
	}
	n := len(s.peers)
	max_n := s.snap.max_n[kind]
	cfg := interest.Config{max_n = max_n, max_views = n, max_groups = max_groups, dims = dims, radius = radius, max_relevant = max_relevant}
	it := &s.interest[kind]
	if !interest.init(it, cfg, s.allocator, engine_log) { return false }
	if !interest_open(s, kind) {
		// As if never called: every client still gets the whole kind, and a second call can work.
		for i in 0 ..< n { if s.is_live[i] { s.peers[i].kinds[kind].relevant = nil } }
		for &wk in s.iworkers[kind] { interest.worker_destroy(&wk, s.allocator) }
		delete(s.iworkers[kind], s.allocator)
		s.iworkers[kind] = nil
		interest.destroy(it)
		return false
	}
	s.max_held[kind] = min(2 * it.max_relevant, max_n)
	return true
}

// The scratch of kind's update ranges, and a view for each live client.
@(private)
interest_open :: proc(s: ^Server, kind: int) -> bool {
	it := &s.interest[kind]
	if nr := min(interest.view_words(it), len(s.workers)); nr > 1 {
		ws, err := make([]interest.Worker, nr, s.allocator)
		if err != nil {
			godot.error("odin: Netsync.server_interest: out of memory")
			return false
		}
		s.iworkers[kind] = ws
		for &wk in ws {
			if !interest.worker_init(it, &wk, s.allocator) { return false }
		}
	}
	for i in 0 ..< len(s.peers) {
		if !s.is_live[i] { continue }
		if !interest.view_open(it, i) { return false }
		s.peers[i].kinds[kind].relevant = interest.view_set(it, i)
	}
	return true
}

@(private)
culled :: proc(s: ^Server, kind: int, who: string) -> ^interest.Interest {
	if kind < 0 || kind >= len(s.interest) || s.interest[kind].max_n == 0 {
		godot.error("odin: Netsync.%s: kind %d is not culled (server_interest)", who, kind)
		return nil
	}
	return &s.interest[kind]
}

@(private)
conn_view :: proc(s: ^Server, conn: endpoint.Conn_Handle, kind: int, who: string) -> (^interest.Interest, int) {
	i := int(conn.index)
	if i >= len(s.peers) || !s.is_live[i] || s.live[i] != conn {
		godot.error("odin: Netsync.%s: connection %d is gone", who, i)
		return nil, 0
	}
	return culled(s, kind, who), i
}

// The kind's id-indexed positions, read each server_tick for present ids; they must outlive the
// server. One of the two, as server_interest's dims.
set_positions_2d :: proc(s: ^Server, kind: int, pos: [][2]f32) -> bool {
	it := culled(s, kind, "set_positions_2d")
	return it != nil && interest.set_positions_2d(it, pos)
}

set_positions_3d :: proc(s: ^Server, kind: int, pos: [][3]f32) -> bool {
	it := culled(s, kind, "set_positions_3d")
	return it != nil && interest.set_positions_3d(it, pos)
}

// Puts conn's view of kind at pos (z ignored in 2D); exact also drops the neighbourhood's
// entities past the radius, at a cost per client of its neighbourhood's size.
set_view :: proc(s: ^Server, conn: endpoint.Conn_Handle, kind: int, pos: [3]f32, exact := false) -> bool {
	it, v := conn_view(s, conn, kind, "set_view")
	return it != nil && interest.view_set_grid(it, v, pos, exact)
}

// Takes conn's view of kind away: groups and always-relevant entities only.
clear_view :: proc(s: ^Server, conn: endpoint.Conn_Handle, kind: int) -> bool {
	it, v := conn_view(s, conn, kind, "clear_view")
	if it == nil { return false }
	interest.view_clear_grid(it, v)
	return true
}

// conn gets every entity of kind in group (below server_interest's max_groups), or no longer.
join_group :: proc(s: ^Server, conn: endpoint.Conn_Handle, kind, group: int) -> bool {
	it, v := conn_view(s, conn, kind, "join_group")
	return it != nil && interest.view_join(it, v, group)
}

leave_group :: proc(s: ^Server, conn: endpoint.Conn_Handle, kind, group: int) -> bool {
	it, v := conn_view(s, conn, kind, "leave_group")
	return it != nil && interest.view_leave(it, v, group)
}

// Puts entity id of kind in group, or takes it out. A group per client holds what it owns. An id
// that is not spawned is refused, logged; a despawned entity leaves its groups by itself.
group_add :: proc(s: ^Server, kind, group: int, id: u32) -> bool {
	it := culled(s, kind, "group_add")
	return it != nil && markable(s, kind, id, "group_add") && interest.group_add(it, group, id)
}

group_remove :: proc(s: ^Server, kind, group: int, id: u32) -> bool {
	it := culled(s, kind, "group_remove")
	return it != nil && interest.group_remove(it, group, id)
}

// Makes entity id of kind relevant to every client, or no longer. An id that is not spawned is
// refused, logged; a despawned entity's mark comes off by itself.
set_always :: proc(s: ^Server, kind: int, id: u32, on: bool) -> bool {
	it := culled(s, kind, "set_always")
	return it != nil && (!on || markable(s, kind, id, "set_always")) && interest.set_always(it, id, on)
}

// Whether id may take a mark: one on an id that is not spawned would go to the next entity that
// gets the id.
@(private)
markable :: proc(s: ^Server, kind: int, id: u32, who: string) -> bool {
	if codec.server_live(&s.snap, kind, id) { return true }
	godot.error("odin: Netsync.%s: kind %d id %d is not spawned", who, kind, id)
	return false
}

// Caps what conn's snapshots send, in bytes a second of UDP payload (0 for no cap): each
// server_tick may send up to the unspent credit, at most bytes_per_second / tick_rate, so a
// backlog of entities goes over the following ticks, oldest change first. A cap below the
// largest single entity's packet is raised to it, logged as a warning; it then sends a packet
// every few ticks. Returns the cap a tick in bytes.
set_budget :: proc(s: ^Server, e: ^endpoint.Endpoint, conn: endpoint.Conn_Handle, bytes_per_second: int) -> (cap_bytes: int, ok: bool) {
	i := int(conn.index)
	if i >= len(s.peers) || !s.is_live[i] || s.live[i] != conn || bytes_per_second < 0 {
		godot.error("odin: Netsync.set_budget: connection %d is gone, or a negative budget %d", i, bytes_per_second)
		return 0, false
	}
	clamped: bool
	cap_bytes, clamped, ok = codec.set_budget(&s.snap, &s.peers[i], bytes_per_second, s.tick_rate, endpoint.packet_overhead(e))
	if !ok {
		godot.error("odin: Netsync.set_budget: out of memory for connection %d", i)
		return 0, false
	}
	if clamped {
		godot.warn("odin: Netsync.set_budget: connection %d: %d bytes a second is %d a tick, under the %d bytes of the largest entity; raised to it", i, bytes_per_second, bytes_per_second / s.tick_rate, cap_bytes)
	}
	return cap_bytes, true
}

// Marks entity id of kind as owned by conn (its avatar, say), or no longer (on false), through
// codec.peer_own: an owned id is relevant to conn whatever the interest says, and its changes go
// the tick they happen, before the rest of the budget. At most codec.OWNED_MAX ids of a kind; a
// despawned entity's mark comes off by itself, after its despawn went first too. False for a gone
// connection, a kind or id out of range, an id that is not spawned, or one codec.peer_own refuses
// (all logged).
set_owned :: proc(s: ^Server, conn: endpoint.Conn_Handle, kind: int, id: u32, on := true) -> bool {
	i := int(conn.index)
	if i >= len(s.peers) || !s.is_live[i] || s.live[i] != conn {
		godot.error("odin: Netsync.set_owned: connection %d is gone", i)
		return false
	}
	if kind < 0 || kind >= len(s.snap.max_n) || int(id) >= s.snap.max_n[kind] {
		godot.error("odin: Netsync.set_owned: kind %d id %d is out of range", kind, id)
		return false
	}
	if on && !markable(s, kind, id, "set_owned") { return false }
	return codec.peer_own(&s.snap, &s.peers[i], kind, id, on)
}

Client :: struct {
	snap:      codec.Client,
	input:     codec.Input_Client,
	conn:      endpoint.Conn_Handle,
	connected: bool,
	msgs:      ^Msg_Conn, // on the heap, so the Client may move
	inbox:     Inbox,
	cd:        ^codec.Codec,
	allocator: mem.Allocator,
	// client_predict: pred points at snap and input, which pred_bind sets again before each use,
	// so the Client may move.
	pred:       codec.Predict,
	clock:      codec.Clock,
	predicting: bool,
	malformed:  bool, // this connection's first malformed snapshot was logged (client_event)
	acked:      u32, // the newest snapshot client_frame sent an ack for
}

// cd, max_n and dst as codec.client_init takes them; dst must outlive the client. max_n must be
// the server's (build_hash).
// redundancy is how many of the last ticks' inputs each input packet carries, 1 to 7.
client_init :: proc(c: ^Client, cd: ^codec.Codec, max_n: []int, dst: []rawptr, allocator := context.allocator, redundancy := 3) -> bool {
	c^ = {cd = cd, allocator = allocator}
	if !codec.client_init(&c.snap, cd, max_n, dst, allocator, engine_log) { return false }
	if !codec.input_client_init(&c.input, cd, allocator, engine_log, redundancy) {
		codec.client_destroy(&c.snap)
		return false
	}
	err: mem.Allocator_Error
	c.msgs, err = new(Msg_Conn, allocator)
	if err != nil || !inbox_init(&c.inbox, cd, allocator) {
		client_destroy(c)
		if err != nil { godot.error("odin: Netsync.client_init: out of memory") }
		return false
	}
	return true
}

client_destroy :: proc(c: ^Client) {
	codec.client_destroy(&c.snap)
	codec.input_client_destroy(&c.input)
	if c.predicting { codec.predict_destroy(&c.pred) }
	if c.msgs != nil { free(c.msgs, c.allocator) }
	inbox_destroy(&c.inbox, c.allocator)
	c^ = {}
}

// Takes the client endpoint's event: a snapshot is checked and applied to the game's state; its
// ack goes out with the next client_send_input. A message batch fills c.inbox. Returns true when
// the event was a snapshot or a message batch, which the game does not see as such; applied says
// whether the state changed. A predicting client reconciles its predicted ids with each snapshot
// applied (codec.predict_reconcile). A new connection may be to a new server, whose ticks and
// ids mean something else, so .Connected restarts the snapshots, the inputs, the clock and the
// prediction (codec.client_reset): the game keeps the old state until the first snapshot applies,
// which despawns every old id and spawns every new one. A connection's first malformed snapshot is
// logged as an error.
client_event :: proc(c: ^Client, ev: endpoint.Event) -> (taken, applied: bool) {
	c.inbox.n = 0
	#partial switch ev.kind {
	case .Connected:
		c.conn, c.connected, c.malformed = ev.conn, true, false
		msg_conn_init(c.msgs, c.cd, &c.inbox, ev.conn)
		codec.client_reset(&c.snap)
		codec.input_client_reset(&c.input)
		if c.predicting {
			pred_bind(c)
			codec.predict_reset(&c.pred)
			codec.clock_reset(&c.clock)
			c.acked = 0
		}
	case .Disconnected, .Timed_Out:
		if ev.conn == c.conn { c.connected = false } // else an old connection, replaced since
	case .Message:
		if ev.channel == CHANNEL_MSG {
			if c.connected && ev.conn == c.conn { msg_take(c.cd, &c.inbox, c.msgs, ev) }
			return true, false
		}
		if ev.channel != CHANNEL_FULL && ev.channel != CHANNEL_DELTA { return false, false }
		if !c.connected || ev.conn != c.conn { return true, false } // an old connection's
		refusal := codec.client_apply(&c.snap, ev.data)
		applied = refusal == .None
		if refusal == .Malformed && !c.malformed {
			c.malformed = true
			godot.error("odin: Netsync.client_event: refused a malformed snapshot of %d bytes; further ones are only counted. If every one is, the server has another max_n: both sides' endpoint.Config.build_hash must come from Netsync.build_hash", len(ev.data))
		}
		if applied && c.predicting {
			pred_bind(c)
			codec.predict_reconcile(&c.pred)
		}
		return true, applied
	}
	return false, false
}

// Queues message m (a pointer to the codec's Msg union) for the server; client_send_input sends
// it. A batch it fills goes out now. False when m was not taken: refused (logged), not connected,
// or the batch is full and its send was refused (counted in c.msgs.blocked), so queue it again
// later. One that was taken arrives, once and in order, as long as the connection lasts.
client_msg :: proc(c: ^Client, e: ^endpoint.Endpoint, m: ^$T, now_ns: i64) -> bool {
	if !c.connected { return false }
	return msg_queue(c.msgs, e, m, c.inbox.stride, size_of(T), now_ns)
}

// Sends the queued messages, then this tick's input packet: it carries the ack of the newest
// snapshot applied, so call it once every tick, a spectator too. src holds one pointer per --input
// struct (as dst for server_input), captured as tick and written back quantized, so the client
// predicts with the values the server sees; nil for a spectator, which sends only the ack. False
// when not connected, or the capture or the input packet's send was refused. A predicting client
// sends its inputs with client_frame, which captures them: src is refused (logged) for it.
client_send_input :: proc(c: ^Client, e: ^endpoint.Endpoint, src: []rawptr, tick: u32, now_ns: i64) -> bool {
	if c.predicting && src != nil {
		godot.error("odin: Netsync.client_send_input: the client predicts; client_frame sends its inputs")
		return false
	}
	if !c.connected { return false }
	msg_send_queued(c.msgs, e, now_ns)
	if src != nil && !codec.input_client_capture(&c.input, tick, src) { return false }
	pkt := codec.input_client_encode(&c.input, codec.client_ack(&c.snap))
	return endpoint.send(e, c.conn, CHANNEL_INPUT, pkt, now_ns) == .Ok
}

// Turns prediction on, once, after client_init. inputs holds one pointer per --input struct, the
// game's: client_frame captures them each tick, written back quantized. max_pred gives, per kind,
// the most ids predicted, 0 to codec.PRED_MAX; predict_add picks them. step steps the game one
// tick from the input structs (codec.Predict_Step: the predicted ids only), with user. tick_rate
// is the server's (build_hash). The input structs must outlive the client.
client_predict :: proc(c: ^Client, inputs: []rawptr, max_pred: []int, step: codec.Predict_Step, user: rawptr, tick_rate := 60) -> bool {
	if c.predicting {
		godot.error("odin: Netsync.client_predict: the client predicts already")
		return false
	}
	if !codec.clock_init(&c.clock, tick_rate) {
		godot.error("odin: Netsync.client_predict: tick rate %d is not 1 to 1000", tick_rate)
		return false
	}
	if !codec.predict_init(&c.pred, &c.snap, &c.input, inputs, max_pred, step, user, c.allocator, engine_log) { return false }
	c.predicting = true
	return true
}

// One frame of a predicting client at host time now_ns (monotonic): decays the corrections over
// the time since the last frame, runs the ticks codec.client_clock says are due through
// codec.predict_tick, each from the input structs as they are now, and sends the queued messages
// and the input packets: one every redundancy ticks and one after the last, so no tick's input is
// skipped. While the clock waits out a jump and runs no tick, each new snapshot is still acked, in a
// packet with no new input: the ticks of a few jumps without an ack could cost a full snapshot. No
// tick runs before the first snapshot. When the snapshots stop, prediction freezes PRED_RING - 1
// ticks (about 1 s at 60 Hz) later, until the next one (codec/clock.odin). Returns the ticks run;
// false when not predicting or connected, or a capture or send was refused.
client_frame :: proc(c: ^Client, e: ^endpoint.Endpoint, now_ns: i64) -> (ticks: int, ok: bool) {
	if !c.predicting {
		godot.error("odin: Netsync.client_frame: the client does not predict; call client_predict")
		return 0, false
	}
	pred_bind(c)
	last := c.clock.last
	ticks = codec.client_clock(&c.clock, &c.snap, now_ns)
	if last != 0 && now_ns > last { codec.predict_smooth(&c.pred, f32(f64(now_ns - last) / 1e9)) }
	if !c.connected { return ticks, false }
	ok = msg_send_queued(c.msgs, e, now_ns)
	for i in 0 ..< ticks {
		ok = codec.predict_tick(&c.pred, c.clock.tick - u32(ticks - 1 - i)) && ok
		if (i + 1) % c.input.redundancy == 0 || i == ticks - 1 {
			pkt := codec.input_client_encode(&c.input, codec.client_ack(&c.snap))
			ok = endpoint.send(e, c.conn, CHANNEL_INPUT, pkt, now_ns) == .Ok && ok
			c.acked = c.snap.newest
		}
	}
	if ticks == 0 && c.clock.acc < 0 && c.acked != c.snap.newest {
		pkt := codec.input_client_encode(&c.input, codec.client_ack(&c.snap))
		ok = endpoint.send(e, c.conn, CHANNEL_INPUT, pkt, now_ns) == .Ok && ok
		c.acked = c.snap.newest
	}
	return ticks, ok
}

// Picks entity id of kind to predict, or no longer: codec.predict_add and codec.predict_remove.
// False when not predicting, or refused (logged).
predict_add :: proc(c: ^Client, kind: int, id: u32) -> bool {
	if !c.predicting {
		godot.error("odin: Netsync.predict_add: the client does not predict; call client_predict")
		return false
	}
	pred_bind(c)
	return codec.predict_add(&c.pred, kind, id)
}

predict_remove :: proc(c: ^Client, kind: int, id: u32) -> bool {
	if !c.predicting {
		godot.error("odin: Netsync.predict_remove: the client does not predict; call client_predict")
		return false
	}
	pred_bind(c)
	return codec.predict_remove(&c.pred, kind, id)
}

// Writes the predicted ids' float and quaternion fields as they draw, the state plus what is left
// of the corrections, into dst: one pointer per kind to storage like the client's dst, nil to skip
// a kind (codec.predict_draw). The other fields and ids are not written: draw those from the
// client's state. A client that does not predict writes nothing.
client_draw :: proc(c: ^Client, dst: []rawptr) {
	if c.predicting { codec.predict_draw(&c.pred, dst) }
}

// A correction that takes a float field's offset of kind past dist (a teleport) draws at once,
// not smoothed; 0, the default, smooths every correction (codec.predict_snap_dist).
set_snap_dist :: proc(c: ^Client, kind: int, dist: f32) -> bool {
	if !c.predicting || kind < 0 || kind >= len(c.pred.kinds) || dist < 0 {
		godot.error("odin: Netsync.set_snap_dist: the client does not predict, or kind %d or distance %f is out of range", kind, dist)
		return false
	}
	codec.predict_snap_dist(&c.pred, kind, dist)
	return true
}

@(private)
pred_bind :: proc "contextless" (c: ^Client) {
	c.pred.client, c.pred.input = &c.snap, &c.input
}
