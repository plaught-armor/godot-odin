// Snapshot sync of SoA state over package wire, for Godot games: the server's entities reach every
// client as deltas against the tick that client acked, and each client's inputs reach the server,
// over one wire Endpoint.
//
// This package imports godot and wire; godot never imports it, and a project that does not import
// it needs no wire. A project that does builds with `-collection:wire=<godot-odin>/wire`.
//
// The game's state and input structs carry wire tags, and tools/codecgen makes their codec (see
// wire/codec.odin): server and client pass the same codec, and its build_hash as the endpoints'
// endpoint.Config.build_hash, so a peer built from another schema or seed is refused at hello.
// What this package adds to wire: wire's messages logged as engine errors and warnings, and the
// frame loop that ties a wire snapshot and the inputs to an endpoint's channels. Full snapshots
// ride CHANNEL_FULL (reliable), so a late joiner gets one at any loss rate; deltas ride
// CHANNEL_DELTA (sequenced), so a lost delta costs only itself; inputs, which carry the snapshot
// ack, ride CHANNEL_INPUT (unreliable), each packet with the last few ticks' inputs.
//
// One Server or Client per Endpoint, on the endpoint's thread.
package Netsync

import "core:mem"
import "../../godot"
import wire "wire:."
import "wire:transport"
import "wire:endpoint"

CHANNEL_FULL :: 0
CHANNEL_DELTA :: 1
CHANNEL_INPUT :: 2

// The channels an endpoint that carries a snapshot opens, first in its list: pass CHANNELS[:] as
// endpoint.Config.channels, or start a longer list with these three.
CHANNELS := [3]endpoint.Channel_Kind{CHANNEL_FULL = .Reliable, CHANNEL_DELTA = .Sequenced, CHANNEL_INPUT = .Unreliable}

// wire's messages as engine errors, warnings and prints.
engine_log :: proc(level: transport.Log_Level, msg: string) {
	switch level {
	case .Error: godot.error("odin: %s", msg)
	case .Warning: godot.warn("odin: %s", msg)
	case .Info: godot.print("odin: %s", msg)
	}
}

Server :: struct {
	snap:      wire.Snap_Server,
	peers:     []wire.Snap_Peer, // by connection index
	inputs:    []wire.Input_Server, // by connection index
	live:      []endpoint.Conn_Handle,
	is_live:   []bool,
	allocator: mem.Allocator,
	dropped:   int, // snapshots endpoint.send refused (a full window or table)
}

// codec is the generated codec; max_n and src are as wire.snap_server_init takes them (per kind,
// the most entities and the game's ^#soa[]Kind), and must outlive the server. max_conns is the
// endpoint.Config.max_conns (0 for 64).
server_init :: proc(s: ^Server, codec: ^wire.Codec, max_n: []int, src: []rawptr, max_conns: int, allocator := context.allocator) -> bool {
	s^ = {allocator = allocator}
	n := max_conns if max_conns > 0 else 64
	if !wire.snap_server_init(&s.snap, codec, max_n, src, allocator, engine_log) { return false }
	err1, err2, err3, err4: mem.Allocator_Error
	s.peers, err1 = make([]wire.Snap_Peer, n, allocator)
	s.inputs, err2 = make([]wire.Input_Server, n, allocator)
	s.live, err3 = make([]endpoint.Conn_Handle, n, allocator)
	s.is_live, err4 = make([]bool, n, allocator)
	if err1 != nil || err2 != nil || err3 != nil || err4 != nil {
		server_destroy(s)
		godot.error("odin: Netsync.server_init: out of memory")
		return false
	}
	for &in_s in s.inputs {
		if !wire.input_server_init(&in_s, codec, allocator, engine_log) {
			server_destroy(s)
			return false
		}
	}
	return true
}

server_destroy :: proc(s: ^Server) {
	wire.snap_server_destroy(&s.snap)
	for &in_s in s.inputs { wire.input_server_destroy(&in_s) }
	delete(s.peers, s.allocator)
	delete(s.inputs, s.allocator)
	delete(s.live, s.allocator)
	delete(s.is_live, s.allocator)
	s^ = {}
}

// Takes the server endpoint's event: connections come and go, input packets file their inputs
// and move the client's baseline. Returns true when the event was an input packet, which the game
// does not see.
server_event :: proc(s: ^Server, ev: endpoint.Event) -> bool {
	i := int(ev.conn.index)
	if i >= len(s.peers) { return false }
	#partial switch ev.kind {
	case .Connected:
		s.peers[i], s.live[i], s.is_live[i] = {}, ev.conn, true
		wire.input_server_reset(&s.inputs[i])
	case .Disconnected, .Timed_Out:
		s.is_live[i] = false
	case .Message:
		if ev.channel != CHANNEL_INPUT || !s.is_live[i] || s.live[i] != ev.conn { return false }
		// A refused packet is counted in the client's Input_Stats; the next one carries its inputs.
		if ack, ok := wire.input_server_take(&s.inputs[i], ev.data, s.snap.tick); ok {
			wire.snap_server_ack(&s.snap, &s.peers[i], ack)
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
	return wire.inputs_for(&s.inputs[i], tick, dst)
}

// Captures the game's state as the next tick (s.snap.tick) and queues it for every connected
// client. False when the capture was refused (logged).
server_tick :: proc(s: ^Server, e: ^endpoint.Endpoint, now_ns: i64) -> bool {
	if !wire.snap_server_capture(&s.snap) { return false }
	for live, i in s.is_live {
		if !live { continue }
		pkt, full := wire.snap_server_encode(&s.snap, &s.peers[i])
		if endpoint.send(e, s.live[i], CHANNEL_FULL if full else CHANNEL_DELTA, pkt, now_ns) != .Ok {
			// The client acks no tick it never got, so the next tick is against the same baseline.
			s.dropped += 1
		}
	}
	return true
}

Client :: struct {
	snap:      wire.Snap_Client,
	input:     wire.Input_Client,
	conn:      endpoint.Conn_Handle,
	connected: bool,
}

// codec, max_n and dst as wire.snap_client_init takes them; dst must outlive the client.
// redundancy is how many of the last ticks' inputs each input packet carries, 1 to 7.
client_init :: proc(c: ^Client, codec: ^wire.Codec, max_n: []int, dst: []rawptr, allocator := context.allocator, redundancy := 4) -> bool {
	c^ = {}
	if !wire.snap_client_init(&c.snap, codec, max_n, dst, allocator, engine_log) { return false }
	if !wire.input_client_init(&c.input, codec, allocator, engine_log, redundancy) {
		wire.snap_client_destroy(&c.snap)
		return false
	}
	return true
}

client_destroy :: proc(c: ^Client) {
	wire.snap_client_destroy(&c.snap)
	wire.input_client_destroy(&c.input)
	c^ = {}
}

// Takes the client endpoint's event: a snapshot is checked and applied to the game's state; its
// ack goes out with the next client_send_input. Returns true when the event was a snapshot, which
// the game does not see; applied says whether the state changed.
client_event :: proc(c: ^Client, ev: endpoint.Event) -> (taken, applied: bool) {
	#partial switch ev.kind {
	case .Connected:
		c.conn, c.connected = ev.conn, true
	case .Disconnected, .Timed_Out:
		c.connected = false
	case .Message:
		if ev.channel != CHANNEL_FULL && ev.channel != CHANNEL_DELTA { return false, false }
		return true, wire.snap_client_apply(&c.snap, ev.data) == .None
	}
	return false, false
}

// Sends this tick's input packet: it carries the ack of the newest snapshot applied, so call it
// once every tick, a spectator too. src holds one pointer per --input struct (as dst for
// server_input), captured as tick and written back quantized, so the client predicts with the
// values the server sees; nil for a spectator, which sends only the ack. False when not
// connected, or the capture or the send was refused.
client_send_input :: proc(c: ^Client, e: ^endpoint.Endpoint, src: []rawptr, tick: u32, now_ns: i64) -> bool {
	if !c.connected { return false }
	if src != nil && !wire.input_client_capture(&c.input, tick, src) { return false }
	pkt := wire.input_client_encode(&c.input, wire.snap_client_ack(&c.snap))
	return endpoint.send(e, c.conn, CHANNEL_INPUT, pkt, now_ns) == .Ok
}
