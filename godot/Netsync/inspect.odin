// Looking at a game's network while it runs: graphs in the Monitors tab of the editor's debugger
// (server_monitors, client_monitors), and a recording that wire/netreport tells from which kinds and
// fields took the bandwidth (server_record, client_record; package wire/inspect).
package Netsync

import "base:intrinsics"
import "core:mem"
import "core:strings"
import "../../godot"
import "wire:codec"
import "wire:endpoint"
import "wire:inspect"

// One graph. Each value is over the last MONITOR_NS, but for the ones that say otherwise.
Monitor :: enum u8 {
	In, // bytes a second, whole datagrams
	Out,
	Packets_In, // a second
	Packets_Out,
	Round_Trip, // now; a server's is the mean over its players
	Worst_Round_Trip, // now, of the players
	Loss_In, // the share of packets lost on the way here
	Loss_Out, // and on the way there, known about 64 packets late
	Snapshot, // bytes of the mean snapshot
	Players, // now
	Input_Slack, // now: ticks between an input's arrival at the server and its use; under 0 it came late
	Mispredicts, // snapshots a second that corrected the prediction
}

MONITOR_NS :: 1_000_000_000

@(private)
Monitor_Info :: struct {
	name: string,
	type: godot.Performance_MonitorType,
}

@(private, rodata)
MONITOR_INFO := [Monitor]Monitor_Info {
	.In               = {"in per second", .MONITOR_TYPE_MEMORY},
	.Out              = {"out per second", .MONITOR_TYPE_MEMORY},
	.Packets_In       = {"packets in per second", .MONITOR_TYPE_QUANTITY},
	.Packets_Out      = {"packets out per second", .MONITOR_TYPE_QUANTITY},
	.Round_Trip       = {"round trip", .MONITOR_TYPE_TIME},
	.Worst_Round_Trip = {"worst round trip", .MONITOR_TYPE_TIME},
	.Loss_In          = {"loss in", .MONITOR_TYPE_PERCENTAGE},
	.Loss_Out         = {"loss out", .MONITOR_TYPE_PERCENTAGE},
	.Snapshot         = {"snapshot size", .MONITOR_TYPE_MEMORY},
	.Players          = {"players", .MONITOR_TYPE_QUANTITY},
	.Input_Slack      = {"input slack in ticks", .MONITOR_TYPE_QUANTITY},
	.Mispredicts      = {"mispredictions per second", .MONITOR_TYPE_QUANTITY},
}

@(private)
SERVER_MONITORS :: ~bit_set[Monitor]{.Input_Slack, .Mispredicts}
@(private)
CLIENT_MONITORS :: ~bit_set[Monitor]{.Worst_Round_Trip, .Players, .Input_Slack, .Mispredicts}

// The counters the rates come from, as they were at the last look.
@(private)
Monitor_Counts :: struct {
	at:                             i64,
	rx_packets, rx_bytes:           int,
	tx_packets, tx_bytes:           int,
	snapshots, snapshot_bytes:      int,
	mispredicts:                    int,
}

@(private)
Monitor_Link :: struct {
	conn: endpoint.Conn_Handle,
	link: endpoint.Link,
}

// The graphs of one endpoint. Zero is none. It must stay where it is until monitors_remove, and so
// must the Server or Client and the Endpoint.
Monitors :: struct {
	e:         ^endpoint.Endpoint, // nil: none added
	server:    ^Server, // this one
	client:    ^Client, // or this one
	added:     bit_set[Monitor],
	values:    [Monitor]f64, // what the engine reads, from its main thread
	was:       Monitor_Counts,
	links:     []Monitor_Link, // by connection index
	group:     string,
	allocator: mem.Allocator,
}

// Adds a graph of each Monitor a server has to the engine's Performance singleton: the editor shows
// them in the debugger's Monitors tab, under group, while the game runs from it, and any script reads
// them with Performance.get_custom_monitor("Net server/players"). Call monitors_tick after every poll,
// and monitors_remove before the server or the endpoint goes, at the latest as the game quits. Main
// thread only. False, logged, when out of memory or when there are monitors of that group already: two
// servers in one process need two groups.
@(require_results)
server_monitors :: proc(m: ^Monitors, s: ^Server, e: ^endpoint.Endpoint, now_ns: i64, group := "Net server", allocator := context.allocator) -> bool {
	assert(m.e == nil, "odin: Netsync.server_monitors: these Monitors are in use, monitors_remove them first")
	m^ = {e = e, server = s}
	return monitors_add(m, SERVER_MONITORS, now_ns, group, allocator)
}

// The same of a client. One that predicts has Input_Slack and Mispredicts too: call it after
// client_predict.
@(require_results)
client_monitors :: proc(m: ^Monitors, c: ^Client, e: ^endpoint.Endpoint, now_ns: i64, group := "Net client", allocator := context.allocator) -> bool {
	assert(m.e == nil, "odin: Netsync.client_monitors: these Monitors are in use, monitors_remove them first")
	m^ = {e = e, client = c}
	return monitors_add(m, CLIENT_MONITORS + ({.Input_Slack, .Mispredicts} if c.predicting else {}), now_ns, group, allocator)
}

@(private, require_results)
monitors_add :: proc(m: ^Monitors, which: bit_set[Monitor], now_ns: i64, group: string, allocator: mem.Allocator) -> bool {
	assert(godot.library != nil, "odin: Netsync: monitors are the engine's, and no engine loaded this program")
	assert(godot.on_main_thread(), "odin: Netsync: monitors are added on the main thread")
	m.allocator = allocator
	err1, err2: mem.Allocator_Error
	m.links, err1 = make([]Monitor_Link, len(m.e.conns), allocator)
	m.group, err2 = strings.clone(group, allocator)
	if err1 != nil || err2 != nil {
		monitors_remove(m)
		godot.error("odin: Netsync: out of memory for the monitors")
		return false
	}
	p := godot.performance_singleton()
	for i in which {
		id := monitor_id(m, i)
		defer godot.destroy[.STRING_NAME](&id)
		if godot.performance_has_custom_monitor(p, id) {
			godot.error("odin: Netsync: there is a monitor %s/%s already: give each server and client its own group", group, MONITOR_INFO[i].name)
			monitors_remove(m)
			return false
		}
		read := godot.callable_data(m, monitor_read, nil, godot.variant(i64(i)))
		godot.performance_add_custom_monitor(p, id, read, type_ = MONITOR_INFO[i].type)
		godot.destroy[.CALLABLE](&read)
		m.added += {i}
	}
	_ = monitors_sample(m, now_ns) // the first look has nothing to take a rate from: the graphs start at 0
	return true
}

// Takes the graphs away; Monitors that were never added, or are gone, are left as they are. Main
// thread only, and with no monitors_tick of them running on another.
monitors_remove :: proc(m: ^Monitors) {
	if m.e == nil { return }
	assert(godot.on_main_thread(), "odin: Netsync.monitors_remove: not on the main thread")
	for i in m.added {
		id := monitor_id(m, i)
		godot.performance_remove_custom_monitor(godot.performance_singleton(), id)
		godot.destroy[.STRING_NAME](&id)
	}
	delete(m.links, m.allocator)
	delete(m.group, m.allocator)
	m^ = {}
}

// Call it after every poll, on the endpoint's thread. Once every MONITOR_NS it looks at the endpoint;
// the graphs show that until the next time.
monitors_tick :: proc(m: ^Monitors, now_ns: i64) {
	if m.e == nil || now_ns - m.was.at < MONITOR_NS { return }
	for x, i in monitors_sample(m, now_ns) { intrinsics.atomic_store_explicit(&m.values[i], x, .Relaxed) }
}

@(private)
monitor_id :: proc(m: ^Monitors, i: Monitor) -> godot.StringName {
	return godot.name_of(strings.concatenate({m.group, "/", MONITOR_INFO[i].name}, context.temp_allocator))
}

// What the engine calls. The endpoint may be on another thread.
@(private)
monitor_read :: proc(m: ^Monitors, i: i64) -> f64 {
	return intrinsics.atomic_load_explicit(&m.values[Monitor(i)], .Relaxed)
}

@(private, require_results)
monitors_sample :: proc(m: ^Monitors, now_ns: i64) -> (v: [Monitor]f64) {
	st := &m.e.stats
	now := Monitor_Counts{at = now_ns, rx_packets = st.rx_packets, rx_bytes = st.rx_bytes, tx_packets = st.tx_packets, tx_bytes = st.tx_bytes}
	if m.server != nil {
		s := &m.server.snap.stats
		now.snapshots, now.snapshot_bytes = s.fulls + s.deltas, s.bytes_out
	} else {
		c := m.client
		s := &c.snap.stats
		now.snapshots, now.snapshot_bytes = s.applied + s.stale + s.no_baseline + s.malformed, s.bytes_in
		now.mispredicts = c.pred.stats.mispredicts
		if c.snap.slack != codec.SLACK_NONE { v[.Input_Slack] = f64(c.snap.slack) }
	}
	was := m.was
	m.was = now
	per_second := 1e9 / f64(max(now.at - was.at, 1))
	// A counter that went back is a new endpoint's, or a new Client's, in the same place.
	v[.In] = f64(max(now.rx_bytes - was.rx_bytes, 0)) * per_second
	v[.Out] = f64(max(now.tx_bytes - was.tx_bytes, 0)) * per_second
	v[.Packets_In] = f64(max(now.rx_packets - was.rx_packets, 0)) * per_second
	v[.Packets_Out] = f64(max(now.tx_packets - was.tx_packets, 0)) * per_second
	v[.Mispredicts] = f64(max(now.mispredicts - was.mispredicts, 0)) * per_second
	if n := now.snapshots - was.snapshots; n > 0 { v[.Snapshot] = f64(max(now.snapshot_bytes - was.snapshot_bytes, 0)) / f64(n) }
	monitor_links(m, &v)
	return
}

// What needs every connection: the round trips, the losses, and how many there are.
@(private)
monitor_links :: proc(m: ^Monitors, v: ^[Monitor]f64) {
	n, span, got, lost, acked: int
	rtt, worst: i64
	for &was, i in m.links {
		h := endpoint.handle_of(m.e, i)
		l, ok := endpoint.link(m.e, h)
		if !ok {
			was = {}
			continue
		}
		if was.conn != h { was.link = {} }
		n += 1
		rtt += l.rtt_ns
		worst = max(worst, l.rtt_ns)
		span += l.rx_span - was.link.rx_span
		got += l.rx_packets - was.link.rx_packets
		lost += l.tx_lost - was.link.tx_lost
		acked += l.tx_acked - was.link.tx_acked
		was = {h, l}
	}
	v[.Players] = f64(n)
	if n > 0 { v[.Round_Trip], v[.Worst_Round_Trip] = f64(rtt) / f64(n) / 1e9, f64(worst) / 1e9 }
	if span > 0 { v[.Loss_In] = clamp(1 - f64(got) / f64(span), 0, 1) } // a late packet may land past the last look
	if lost + acked > 0 { v[.Loss_Out] = f64(lost) / f64(lost + acked) }
}

@(private, rodata)
RECORD_CHANNELS := [?]inspect.Channel {
	CHANNEL_FULL  = {"full", .Snapshot},
	CHANNEL_DELTA = {"delta", .Snapshot},
	CHANNEL_INPUT = {"input", .Input},
	CHANNEL_MSG   = {"messages", .Messages},
}

// Records what the server's endpoint sends and receives to a new file at path ("user://..." too), for
// wire/netreport. Call inspect.record_tick(r, e, now_ns) after every poll, and inspect.record_close
// before the server or the endpoint goes. It stops by itself at max_bytes (0 for 256 MB). It writes
// where everyone was, but never what a message says; see wire/inspect. r must stay where it is until
// record_close. False, logged, when there is a file at path already, it cannot be made, or the
// endpoint is being recorded.
@(require_results)
server_record :: proc(r: ^inspect.Recorder, s: ^Server, e: ^endpoint.Endpoint, path: string, now_ns: i64, max_bytes := 0) -> bool {
	set := inspect.Setup{channels = RECORD_CHANNELS[:], codec = s.cd, max_n = s.snap.max_n, tick_rate = s.tick_rate, max_bytes = max_bytes, log = engine_log}
	return inspect.record_open(r, record_path(path), e, set, now_ns, s.allocator)
}

// The same of a client's endpoint. One player's side: what it got, and what it sent.
@(require_results)
client_record :: proc(r: ^inspect.Recorder, c: ^Client, e: ^endpoint.Endpoint, path: string, now_ns: i64, max_bytes := 0) -> bool {
	rate := int(1_000_000_000 / c.clock.period) if c.predicting else 0
	set := inspect.Setup{channels = RECORD_CHANNELS[:], codec = c.cd, max_n = c.snap.max_n, tick_rate = rate, max_bytes = max_bytes, log = engine_log}
	return inspect.record_open(r, record_path(path), e, set, now_ns, c.allocator)
}

// path as the operating system knows it, in temp memory. Without an engine there is no res:// or
// user://, and path is that already.
@(private)
record_path :: proc(path: string) -> string {
	if godot.library == nil { return path }
	given := godot.string_of(path)
	defer godot.destroy[.STRING](&given)
	global := godot.project_settings_globalize_path(godot.project_settings_singleton(), given)
	defer godot.destroy[.STRING](&global)
	return godot.utf8_string(global, context.temp_allocator)
}
