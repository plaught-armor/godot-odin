// Snapshot sync of SoA columns over package wire, for Godot games: the server's columns reach every
// client as deltas against the tick that client acked, over one wire Endpoint.
//
// This package imports godot and wire; godot never imports it, and a project that does not import
// it needs no wire. A project that does builds with `-collection:wire=<godot-odin>/wire`.
//
// What it adds to wire: columns described by a godot Pod (the layouts tools/odin_podgen.py writes),
// whose bools, enums and padding the client checks before it applies a packet; wire's messages
// logged as engine errors and warnings; and the frame loop that ties a wire snapshot to an
// endpoint's channels. Full snapshots ride CHANNEL_FULL (reliable), so a late joiner gets one at any
// loss rate; deltas and acks ride CHANNEL_DELTA (sequenced), so a lost delta costs only itself.
//
// One Server or Client per Endpoint, on the endpoint's thread.
package Netsync

import "core:mem"
import "../../godot"
import wire "wire:."

CHANNEL_FULL :: 0
CHANNEL_DELTA :: 1

// The channels an endpoint that carries a snapshot opens, first in its list: pass CHANNELS[:] as
// Endpoint_Config.channels, or start a longer list with these two.
CHANNELS := [2]wire.Channel_Kind{CHANNEL_FULL = .Reliable, CHANNEL_DELTA = .Sequenced}

// One synced column, described by a Pod: the same on server and client.
column :: proc(name: string, target: ^[dynamic]$T, pod: godot.Pod(T)) -> Pod_Column {
	return {col = wire.column(name, pod.layout, target), count = pod.count}
}

Pod_Column :: struct {
	col:   wire.Column,
	count: int, // the length of a fixed array of elements of col.layout; 0 when T is not one
}

// The columns both sides sync, in order, with the checks their Pods give. Make it with
// schema_init; free it with schema_destroy. It must not move once made.
Schema :: struct {
	sch:       wire.Schema,
	cols:      []wire.Column,
	checks:    []wire.Elem_Check,
	values:    []i64,
	allocator: mem.Allocator,
}

// Logs an engine error and returns false when a layout does not parse to its element's size, or
// wire refuses the schema.
schema_init :: proc(s: ^Schema, cols: []Pod_Column, allocator := context.allocator) -> bool {
	s^ = {allocator = allocator}
	// Count first, so every slice is allocated once and never moves.
	nchecks, nvalues := 0, 0
	parsed := make([dynamic]godot.Pod_Check, context.temp_allocator)
	for c, i in cols {
		clear(&parsed)
		size, ok := godot.pod_checks(c.col.layout, &parsed)
		reps := max(c.count, 1)
		if !ok || size * reps != c.col.size {
			godot.error("odin: Netsync.schema_init: column %d %q: layout %q is not %d bytes", i, c.col.name, c.col.layout, c.col.size)
			return false
		}
		nchecks += len(parsed) * reps
		for ch in parsed { nvalues += len(ch.values) }
	}
	err1, err2, err3: mem.Allocator_Error
	s.cols, err1 = make([]wire.Column, len(cols), allocator)
	s.checks, err2 = make([]wire.Elem_Check, nchecks, allocator)
	s.values, err3 = make([]i64, nvalues, allocator)
	if err1 != nil || err2 != nil || err3 != nil {
		schema_destroy(s)
		godot.error("odin: Netsync.schema_init: out of memory")
		return false
	}
	at, vat := 0, 0
	for c, i in cols {
		clear(&parsed)
		size, _ := godot.pod_checks(c.col.layout, &parsed)
		first := at
		// An enum's values are shared by every element of a fixed array.
		vstart := vat
		for ch in parsed {
			copy(s.values[vat:], ch.values)
			vat += len(ch.values)
		}
		for r in 0 ..< max(c.count, 1) {
			v := vstart
			for ch in parsed {
				s.checks[at] = {offset = ch.offset + r * size, size = ch.size, kind = wire_kind(ch), signed = ch.signed, values = s.values[v:][:len(ch.values)]}
				v += len(ch.values)
				at += 1
			}
		}
		s.cols[i] = c.col
		s.cols[i].checks = s.checks[first:at]
	}
	if !wire.schema_init(&s.sch, s.cols, allocator, engine_log) {
		schema_destroy(s)
		return false
	}
	return true
}

@(private)
wire_kind :: proc(ch: godot.Pod_Check) -> type_of(wire.Elem_Check{}.kind) {
	switch ch.kind {
	case .Bool: return .Bool
	case .Zero: return .Zero
	case .Enum: return .Enum
	}
	return .Zero
}

schema_destroy :: proc(s: ^Schema) {
	wire.schema_destroy(&s.sch)
	delete(s.cols, s.allocator)
	delete(s.checks, s.allocator)
	delete(s.values, s.allocator)
	s^ = {}
}

// wire's messages as engine errors, warnings and prints.
engine_log :: proc(level: wire.Log_Level, msg: string) {
	switch level {
	case .Error: godot.error("odin: %s", msg)
	case .Warning: godot.warn("odin: %s", msg)
	case .Info: godot.print("odin: %s", msg)
	}
}

Server :: struct {
	snap:      wire.Snap_Server,
	peers:     []wire.Snap_Peer, // by connection index
	live:      []wire.Conn_Handle,
	is_live:   []bool,
	allocator: mem.Allocator,
	dropped:   int, // snapshots endpoint_send refused (a full window or table)
}

// max_conns is the endpoint's Endpoint_Config.max_conns (0 for 64).
server_init :: proc(s: ^Server, schema: ^Schema, max_entities, max_conns: int, allocator := context.allocator) -> bool {
	s^ = {allocator = allocator}
	n := max_conns if max_conns > 0 else 64
	if !wire.snap_server_init(&s.snap, &schema.sch, max_entities, allocator, engine_log) { return false }
	err1, err2, err3: mem.Allocator_Error
	s.peers, err1 = make([]wire.Snap_Peer, n, allocator)
	s.live, err2 = make([]wire.Conn_Handle, n, allocator)
	s.is_live, err3 = make([]bool, n, allocator)
	if err1 != nil || err2 != nil || err3 != nil {
		server_destroy(s)
		godot.error("odin: Netsync.server_init: out of memory")
		return false
	}
	return true
}

server_destroy :: proc(s: ^Server) {
	wire.snap_server_destroy(&s.snap)
	delete(s.peers, s.allocator)
	delete(s.live, s.allocator)
	delete(s.is_live, s.allocator)
	s^ = {}
}

// Takes the server endpoint's event: connections come and go, acks move baselines. Returns true
// when the event was an ack, which the game does not see.
server_event :: proc(s: ^Server, ev: wire.Event) -> bool {
	i := int(ev.conn.index)
	if i >= len(s.peers) { return false }
	#partial switch ev.kind {
	case .Connected:
		s.peers[i], s.live[i], s.is_live[i] = {}, ev.conn, true
	case .Disconnected, .Timed_Out:
		s.is_live[i] = false
	case .Message:
		if ev.channel != CHANNEL_DELTA || !s.is_live[i] || s.live[i] != ev.conn { return false }
		wire.snap_server_ack(&s.snap, &s.peers[i], ev.data)
		return true
	}
	return false
}

// Captures the columns as the next tick and queues it for every connected client. False when the
// capture was refused (logged).
server_tick :: proc(s: ^Server, e: ^wire.Endpoint, now_ns: i64) -> bool {
	if !wire.snap_server_capture(&s.snap) { return false }
	for live, i in s.is_live {
		if !live { continue }
		pkt, full := wire.snap_server_encode(&s.snap, &s.peers[i])
		if wire.endpoint_send(e, s.live[i], CHANNEL_FULL if full else CHANNEL_DELTA, pkt, now_ns) != .Ok {
			// The client acks no tick it never got, so the next tick is against the same baseline.
			s.dropped += 1
		}
	}
	return true
}

Client :: struct {
	snap: wire.Snap_Client,
}

client_init :: proc(c: ^Client, schema: ^Schema, max_entities: int, allocator := context.allocator) -> bool {
	return wire.snap_client_init(&c.snap, &schema.sch, max_entities, allocator, engine_log)
}

client_destroy :: proc(c: ^Client) {
	wire.snap_client_destroy(&c.snap)
}

// Takes the client endpoint's event: a snapshot is checked, applied to the columns and acked.
// Returns true when the event was a snapshot, which the game does not see; applied says whether
// the columns changed.
client_event :: proc(c: ^Client, e: ^wire.Endpoint, ev: wire.Event, now_ns: i64) -> (taken, applied: bool) {
	if ev.kind != .Message || (ev.channel != CHANNEL_FULL && ev.channel != CHANNEL_DELTA) { return false, false }
	if wire.snap_client_apply(&c.snap, ev.data) != .None { return true, false }
	ack: [wire.SNAP_ACK_BYTES]u8
	wire.snap_client_ack(&c.snap, &ack)
	wire.endpoint_send(e, ev.conn, CHANNEL_DELTA, ack[:], now_ns)
	return true, true
}
