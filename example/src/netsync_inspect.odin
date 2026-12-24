// Tests for godot/Netsync's graphs and recordings: the monitors of a server and a client read back
// through the engine's Performance singleton and held against the endpoints' own counters, and a
// recording of each side summed up by wire/inspect. Bag.netsync_check runs these.
package example

import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "../../godot"
import "../../godot/Netsync"
import "wire:endpoint"
import "wire:inspect"

NET_LOOK_TICKS :: 190 // three looks of the monitors, and ten ticks more
// The server's recording stays there: build.sh runs wire/netreport on it.
NET_RECORDINGS :: [2]string{"res://bin/netsync_server.wirecap", "res://bin/netsync_client.wirecap"}

// What a script reads for the monitor of that name, or -1 when there is none.
net_monitor :: proc(id: string) -> f64 {
	name := godot.name_of(id)
	defer godot.destroy[.STRING_NAME](&name)
	p := godot.performance_singleton()
	if !godot.performance_has_custom_monitor(p, name) { return -1 }
	v := godot.performance_get_custom_monitor(p, name)
	return godot.variant_float(&v) if godot.variant_tag(&v) == .FLOAT else -2
}

net_near :: proc "contextless" (a, b: f64) -> bool { return abs(a - b) <= 1e-6 * max(abs(a), abs(b), 1) }

net_real_path :: proc(path: string) -> string {
	given := godot.string_of(path)
	defer godot.destroy[.STRING](&given)
	global := godot.project_settings_globalize_path(godot.project_settings_singleton(), given)
	defer godot.destroy[.STRING](&global)
	return godot.utf8_string(global, context.temp_allocator)
}

// Monitors in a group that has some already are refused whole, with an error, and what was there
// stays: a server's own, and a graph the game added, which is found only after nine were added.
net_monitors_refused :: proc(s: ^Net_Sim) -> bool {
	p := godot.performance_singleton()
	id := godot.name_of("Test game/players")
	defer godot.destroy[.STRING_NAME](&id)
	seven := 7.0
	read := godot.callable_data(&seven, proc(v: ^f64) -> f64 { return v^ }, nil)
	godot.performance_add_custom_monitor(p, id, read)
	godot.destroy[.CALLABLE](&read)
	defer godot.performance_remove_custom_monitor(p, id)
	for group in ([?]string{"Test server", "Test game"}) {
		m: Netsync.Monitors
		if Netsync.server_monitors(&m, &s.server, &s.se, s.now, group) { Netsync.monitors_remove(&m); return false }
		if m.e != nil { return false }
	}
	return net_monitor("Test server/players") == 0 && net_monitor("Test game/players") == 7 && net_monitor("Test game/in per second") == -1
}

// The monitors of both sides at 10% loss, over three looks: each against what the endpoints counted
// since the one before. None before they are added, none after they are removed.
net_case_monitors :: proc() -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 23, .Encrypted, 100, 0, false) { return "monitors: open refused", false }
	if _, ok := net_sim_join(s, 64, 10, 200); !ok { return "monitors: no connection", false }
	ms, mc: Netsync.Monitors
	defer Netsync.monitors_remove(&mc)
	defer Netsync.monitors_remove(&ms)
	if !Netsync.server_monitors(&ms, &s.server, &s.se, s.now, "Test server") || !Netsync.client_monitors(&mc, &s.client, &s.ce, s.now, "Test client") {
		return "monitors: refused", false
	}
	zero := net_monitor("Test server/players") == 0 && net_monitor("Test client/out per second") == 0
	if !net_monitors_refused(s) { return "monitors: a second group of the same name was not refused", false }
	was_s, was_c := s.se.stats, s.ce.stats
	snap_bytes, snaps := s.server.snap.stats.bytes_out, s.server.snap.stats.fulls + s.server.snap.stats.deltas
	last := s.now
	same, looks: int
	for _ in 0 ..< NET_LOOK_TICKS {
		net_sim_tick(s, 64, 10)
		Netsync.monitors_tick(&ms, s.now)
		Netsync.monitors_tick(&mc, s.now)
		if s.now - last < Netsync.MONITOR_NS { continue }
		looks += 1
		rate := 1e9 / f64(s.now - last)
		v := &s.server.snap.stats
		same += int(net_near(net_monitor("Test server/out per second"), f64(s.se.stats.tx_bytes - was_s.tx_bytes) * rate))
		same += int(net_near(net_monitor("Test server/packets in per second"), f64(s.se.stats.rx_packets - was_s.rx_packets) * rate))
		same += int(net_near(net_monitor("Test client/in per second"), f64(s.ce.stats.rx_bytes - was_c.rx_bytes) * rate))
		same += int(net_near(net_monitor("Test server/snapshot size"), f64(v.bytes_out - snap_bytes) / f64(v.fulls + v.deltas - snaps)))
		was_s, was_c, last = s.se.stats, s.ce.stats, s.now
		snap_bytes, snaps = v.bytes_out, v.fulls + v.deltas
	}
	players := net_monitor("Test server/players")
	rtt := net_monitor("Test client/round trip")
	loss_in, loss_out := net_monitor("Test client/loss in"), net_monitor("Test server/loss out")
	ok := zero && looks == 3 && same == 4 * looks && players == 1 && rtt > 0 && rtt < 0.05 && loss_in > 0 && loss_in < 0.3 && loss_out > 0 && loss_out < 0.3
	// A spectator predicts nothing, and only a server has players.
	ok &&= net_monitor("Test client/input slack in ticks") == -1 && net_monitor("Test client/players") == -1
	Netsync.monitors_remove(&ms)
	ok &&= net_monitor("Test server/players") == -1 && net_monitor("Test client/loss in") >= 0
	return fmt.tprintf("monitors %s (looks %d, right %d, players %v, round trip %.4f s, loss in %.3f, out %.3f)", "ok" if ok else "FAIL", looks, same, players, rtt, loss_in, loss_out), ok && s.bad == 0
}

// A client that predicts has two more, and its server's knocks show as mispredictions.
net_case_monitors_predict :: proc() -> (string, bool) {
	s := new(Pred_Sim)
	defer free(s)
	defer pred_sim_close(s)
	if !pred_sim_open(s, 5) { return "monitors predict: open refused", false }
	s.steering = true
	pred_run(s, 60)
	m: Netsync.Monitors
	defer Netsync.monitors_remove(&m)
	if !Netsync.client_monitors(&m, &s.client, &s.ce, s.now, "Test client") { return "monitors predict: refused", false }
	first := s.client.pred.stats.mispredicts
	last, sum := s.now, 0.0
	for s.server.snap.tick < 400 {
		pred_step(s)
		Netsync.monitors_tick(&m, s.now)
		if s.now - last < Netsync.MONITOR_NS { continue }
		sum += net_monitor("Test client/mispredictions per second") * f64(s.now - last) / 1e9
		last = s.now
		if s.server.snap.tick > 330 { break }
	}
	got := s.client.pred.stats.mispredicts - first
	slack := net_monitor("Test client/input slack in ticks")
	ok := got > 0 && net_near(sum, f64(got)) && slack == f64(s.client.snap.slack) && abs(slack) < 20
	return fmt.tprintf("monitors predict %s (mispredictions %d, by the monitor %.3f, slack %v)", "ok" if ok else "FAIL", got, sum, slack), ok
}

// Both sides recorded through 20% loss with messages, and read back: the bytes are the endpoints'
// own, each kind of snapshot and message is told apart, and nothing is left over.
net_case_record :: proc() -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 29, .Encrypted, 200, 20, true) { return "record: open refused", false }
	if _, ok := net_sim_join(s, 64, 10, 200); !ok { return "record: no connection", false }
	for path in NET_RECORDINGS { _ = os.remove(net_real_path(path)) } // the last run's, if any: one that stayed is refused below
	rs, rc: inspect.Recorder
	defer inspect.record_close(&rc, &s.ce, s.now)
	defer inspect.record_close(&rs, &s.se, s.now)
	was_s, was_c := s.se.stats, s.ce.stats
	if !Netsync.server_record(&rs, &s.server, &s.se, NET_RECORDINGS[0], s.now) || !Netsync.client_record(&rc, &s.client, &s.ce, NET_RECORDINGS[1], s.now) {
		return "record: refused", false
	}
	for i in 0 ..< 200 {
		if i % 10 == 0 {
			msg := net_msg_want(i / 10)
			if !Netsync.client_msg(&s.client, &s.ce, &msg, s.now) { s.bad += 1 }
		}
		net_sim_tick(s, 64, 10)
		inspect.record_tick(&rs, &s.se, s.now)
		inspect.record_tick(&rc, &s.ce, s.now)
	}
	inspect.record_close(&rs, &s.se, s.now)
	inspect.record_close(&rc, &s.ce, s.now)
	line_s, ok_s := net_record_check(NET_RECORDINGS[0], &was_s, &s.se.stats, true)
	line_c, ok_c := net_record_check(NET_RECORDINGS[1], &was_c, &s.ce.stats, false)
	ok := os.remove(net_real_path(NET_RECORDINGS[1])) == nil && ok_s && ok_c && s.bad == 0
	return fmt.tprintf("record %s (server: %s; client: %s)", "ok" if ok else "FAIL", line_s, line_c), ok
}

net_record_check :: proc(path: string, was, now: ^endpoint.Stats, server: bool) -> (line: string, ok: bool) {
	arena: virtual.Arena
	if virtual.arena_init_growing(&arena) != nil { return "no memory", false }
	defer virtual.arena_destroy(&arena)
	a := virtual.arena_allocator(&arena)
	file, err := os.read_entire_file(net_real_path(path), a)
	if err != nil { return fmt.tprintf("%v", err), false }
	rep, fault := inspect.report_make(file, {conn = -1}, a)
	if fault != .None { return fmt.tprintf("%v", fault), false }
	total, seconds, counted := inspect.report_total(rep)
	snaps := &rep.sent if server else &rep.received
	stop, stopped := rep.stop.?
	ok = counted && stopped && stop == .Closed && rep.fault == .None && rep.head.server == server && len(rep.conns) == 1
	ok &&= total.tx_bytes == now.tx_bytes - was.tx_bytes && total.rx_bytes == now.rx_bytes - was.rx_bytes
	ok &&= seconds > 3.2 && seconds < 3.5
	said := 0
	for w in ([2]^inspect.Way{&rep.received, &rep.sent}) {
		for &x in w.messages { said += x.count }
	}
	ok &&= said >= 40 && snaps.channels[Netsync.CHANNEL_DELTA].messages > 100
	return fmt.tprintf("%d bytes, %.2f s, messages %d, deltas %d", len(file), seconds, said, snaps.channels[Netsync.CHANNEL_DELTA].messages), ok
}
