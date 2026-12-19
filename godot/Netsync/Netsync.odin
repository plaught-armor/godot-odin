// Snapshot sync of SoA state over package wire, for Godot games: the server's entities reach every
// client as deltas against the tick that client acked, and each client's inputs reach the server,
// over one wire Endpoint.
//
// This package imports godot and wire; godot never imports it, and a project that does not import
// it needs no wire. A project that does builds with `-collection:wire=<godot-odin>/wire`.
//
// The game's state and input structs carry wire tags, and tools/codecgen makes their codec (see
// wire/codec/codec.odin): server and client pass the same codec, and its build_hash as the endpoints'
// endpoint.Config.build_hash, so a peer built from another schema or seed is refused at hello.
// What this package adds to wire: wire's messages logged as engine errors and warnings, and the
// frame loop that ties a wire snapshot and the inputs to an endpoint's channels. Full snapshots
// ride CHANNEL_FULL (reliable), so a late joiner gets one at any loss rate; deltas ride
// CHANNEL_DELTA (sequenced), so a lost delta costs only itself; inputs, which carry the snapshot
// ack, ride CHANNEL_INPUT (unreliable), each packet with the last few ticks' inputs. One-off
// messages (codecgen --message: a purchase, a chat line) ride CHANNEL_MSG (reliable), batched:
// server_msg and client_msg queue one, and server_tick and client_send_input send what is queued.
//
// One Server or Client per Endpoint, on the endpoint's thread.
package Netsync

import "core:mem"
import "../../godot"
import "wire:transport"
import "wire:endpoint"
import "wire:codec"

CHANNEL_FULL :: 0
CHANNEL_DELTA :: 1
CHANNEL_INPUT :: 2
CHANNEL_MSG :: 3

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
	buf:          [codec.MSG_BATCH_BYTES + 8]u8,
	e:            ^endpoint.Endpoint, // for the send proc, set before each put and flush
	conn:         endpoint.Conn_Handle,
	now_ns:       i64,
	dropped:      int, // batches endpoint.send refused (a full reliable window, or the peer gone)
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
	// The arena is the codec's bound for one batch, so a valid peer never meets Fault.Space.
	if cd.msgs.arena <= 0 || cd.msgs.stride <= 0 {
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
	if endpoint.send(mc.e, mc.conn, CHANNEL_MSG, batch, mc.now_ns) == .Ok { return true }
	mc.dropped += 1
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
	peers:     []codec.Peer, // by connection index
	inputs:    []codec.Input_Server, // by connection index
	live:      []endpoint.Conn_Handle,
	is_live:   []bool,
	allocator: mem.Allocator,
	dropped:   int, // snapshots endpoint.send refused (a full window or table)
	msgs:      []Msg_Conn, // by connection index
	inbox:     Inbox,
	cd:        ^codec.Codec,
}

// cd is the generated codec; max_n and src are as codec.server_init takes them (per kind,
// the most entities and the game's ^#soa[]Kind), and must outlive the server. max_conns is the
// endpoint.Config.max_conns (0 for 64).
server_init :: proc(s: ^Server, cd: ^codec.Codec, max_n: []int, src: []rawptr, max_conns: int, allocator := context.allocator) -> bool {
	s^ = {allocator = allocator, cd = cd}
	n := max_conns if max_conns > 0 else 64
	if !codec.server_init(&s.snap, cd, max_n, src, allocator, engine_log) { return false }
	if !inbox_init(&s.inbox, cd, allocator) {
		server_destroy(s)
		return false
	}
	err1, err2, err3, err4, err5: mem.Allocator_Error
	s.peers, err1 = make([]codec.Peer, n, allocator)
	s.inputs, err2 = make([]codec.Input_Server, n, allocator)
	s.live, err3 = make([]endpoint.Conn_Handle, n, allocator)
	s.is_live, err4 = make([]bool, n, allocator)
	s.msgs, err5 = make([]Msg_Conn, n, allocator)
	if err1 != nil || err2 != nil || err3 != nil || err4 != nil || err5 != nil {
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
	return true
}

server_destroy :: proc(s: ^Server) {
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
server_event :: proc(s: ^Server, ev: endpoint.Event) -> bool {
	s.inbox.n = 0
	i := int(ev.conn.index)
	if i >= len(s.peers) { return false }
	#partial switch ev.kind {
	case .Connected:
		s.peers[i], s.live[i], s.is_live[i] = {}, ev.conn, true
		codec.input_server_reset(&s.inputs[i])
		msg_conn_init(&s.msgs[i], s.cd, &s.inbox, ev.conn)
	case .Disconnected, .Timed_Out:
		s.is_live[i] = false
	case .Message:
		if !s.is_live[i] || s.live[i] != ev.conn { return false }
		if ev.channel == CHANNEL_MSG {
			msg_take(s.cd, &s.inbox, &s.msgs[i], ev)
			return true
		}
		if ev.channel != CHANNEL_INPUT { return false }
		// A refused packet is counted in the client's Input_Stats; the next one carries its inputs.
		if ack, ok := codec.input_server_take(&s.inputs[i], ev.data, s.snap.tick); ok {
			codec.server_ack(&s.snap, &s.peers[i], ack)
		}
		return true
	}
	return false
}

// Writes conn's input for tick into the game's input structs (dst, one pointer per --input
// struct, in codecgen's order). With none for tick the last one repeats and fresh is false; for a
// connection that is gone, or before its first input, dst is left as it is.
server_input :: proc(s: ^Server, conn: endpoint.Conn_Handle, tick: u32, dst: []rawptr) -> (fresh: bool) {
	i := int(conn.index)
	if i >= len(s.peers) || !s.is_live[i] || s.live[i] != conn { return false }
	return codec.inputs_for(&s.inputs[i], tick, dst)
}

// Queues message m (a pointer to the codec's Msg union) for conn; server_tick sends it. A batch
// it fills goes out now. False when m was refused (logged), conn is gone, or a send failed
// (counted in s.msgs[conn.index].dropped).
server_msg :: proc(s: ^Server, e: ^endpoint.Endpoint, conn: endpoint.Conn_Handle, m: ^$T, now_ns: i64) -> bool {
	i := int(conn.index)
	if i >= len(s.peers) || !s.is_live[i] || s.live[i] != conn { return false }
	return msg_queue(&s.msgs[i], e, m, s.inbox.stride, size_of(T), now_ns)
}

// Captures the game's state as the next tick (s.snap.tick) and queues it for every connected
// client, then sends each client's queued messages. False when the capture was refused (logged).
server_tick :: proc(s: ^Server, e: ^endpoint.Endpoint, now_ns: i64) -> bool {
	for live, i in s.is_live {
		if live { msg_send_queued(&s.msgs[i], e, now_ns) }
	}
	if !codec.server_capture(&s.snap) { return false }
	for live, i in s.is_live {
		if !live { continue }
		pkt, full := codec.server_encode(&s.snap, &s.peers[i])
		if endpoint.send(e, s.live[i], CHANNEL_FULL if full else CHANNEL_DELTA, pkt, now_ns) != .Ok {
			// The client acks no tick it never got, so the next tick is against the same baseline.
			s.dropped += 1
		}
	}
	return true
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
}

// cd, max_n and dst as codec.client_init takes them; dst must outlive the client.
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
	if c.msgs != nil { free(c.msgs, c.allocator) }
	inbox_destroy(&c.inbox, c.allocator)
	c^ = {}
}

// Takes the client endpoint's event: a snapshot is checked and applied to the game's state; its
// ack goes out with the next client_send_input. A message batch fills c.inbox. Returns true when
// the event was a snapshot or a message batch, which the game does not see as such; applied says
// whether the state changed.
client_event :: proc(c: ^Client, ev: endpoint.Event) -> (taken, applied: bool) {
	c.inbox.n = 0
	#partial switch ev.kind {
	case .Connected:
		c.conn, c.connected = ev.conn, true
		msg_conn_init(c.msgs, c.cd, &c.inbox, ev.conn)
	case .Disconnected, .Timed_Out:
		c.connected = false
	case .Message:
		if ev.channel == CHANNEL_MSG {
			if c.connected && ev.conn == c.conn { msg_take(c.cd, &c.inbox, c.msgs, ev) }
			return true, false
		}
		if ev.channel != CHANNEL_FULL && ev.channel != CHANNEL_DELTA { return false, false }
		return true, codec.client_apply(&c.snap, ev.data) == .None
	}
	return false, false
}

// Queues message m (a pointer to the codec's Msg union) for the server; client_send_input sends
// it. A batch it fills goes out now. False when m was refused (logged), not connected, or a send
// failed (counted in c.msgs.dropped).
client_msg :: proc(c: ^Client, e: ^endpoint.Endpoint, m: ^$T, now_ns: i64) -> bool {
	if !c.connected { return false }
	return msg_queue(c.msgs, e, m, c.inbox.stride, size_of(T), now_ns)
}

// Sends the queued messages, then this tick's input packet: it carries the ack of the newest
// snapshot applied, so call it once every tick, a spectator too. src holds one pointer per --input
// struct (as dst for server_input), captured as tick and written back quantized, so the client
// predicts with the values the server sees; nil for a spectator, which sends only the ack. False
// when not connected, or the capture or the input packet's send was refused.
client_send_input :: proc(c: ^Client, e: ^endpoint.Endpoint, src: []rawptr, tick: u32, now_ns: i64) -> bool {
	if !c.connected { return false }
	msg_send_queued(c.msgs, e, now_ns)
	if src != nil && !codec.input_client_capture(&c.input, tick, src) { return false }
	pkt := codec.input_client_encode(&c.input, codec.client_ack(&c.snap))
	return endpoint.send(e, c.conn, CHANNEL_INPUT, pkt, now_ns) == .Ok
}
