package wire_bench

// The record rows: what a whole record of the world costs the server each tick (codec.server_record), next to
// the capture every server does. Ships fly and turn; the share that flies is 10% or all of them. Then the
// replay log's: the same, and each player's input.

import "core:fmt"
import "core:math/rand"
import "core:slice"
import "core:time"
import "../codec"
import "../replay"

@(private = "file")
record_round :: proc(n, percent, ticks: int) {
	cd, cok := pred_codec()
	if !cok { gate_fail("record: pred_codec failed"); return }
	ships, got := make(#soa[]Bench_Ship, n), make(#soa[]Bench_Ship, n)
	defer delete(ships)
	defer delete(got)
	s: codec.Server
	c: codec.Client
	r: codec.Recorder
	max_n := []int{n}
	if !codec.server_init(&s, &cd, max_n, {&ships}, context.allocator) { gate_fail("record: server_init"); return }
	defer codec.server_destroy(&s)
	if !codec.client_init(&c, &cd, max_n, {&got}, context.allocator, max_message = codec.recorder_bytes(&cd, max_n)) { gate_fail("record: client_init"); return }
	defer codec.client_destroy(&c)
	if !codec.recorder_init(&s, &r, 300) { gate_fail("record: recorder_init"); return }
	defer codec.recorder_destroy(&s, &r)
	for _ in 0 ..< n {
		id, _ := codec.server_spawn(&s, 0)
		ships[id] = {pos = {rand.float32_range(-4000, 4000), 0, rand.float32_range(-4000, 4000)}, rot = 1, vel = {rand.float32_range(-30, 30), 0, rand.float32_range(-30, 30)}}
	}
	capture, record, apply := make([]f64, ticks), make([]f64, ticks), make([]f64, ticks)
	defer { delete(capture); delete(record); delete(apply) }
	us :: proc(t: time.Tick) -> f64 { return time.duration_microseconds(time.tick_since(t)) }
	bytes, full_bytes, fulls := 0, 0, 0
	for t in 0 ..< ticks {
		for i in 0 ..< n * percent / 100 {
			ships[i].pos += ships[i].vel / 60
			if (i + t) % 20 == 0 { ships[i].vel = {rand.float32_range(-30, 30), 0, rand.float32_range(-30, 30)} }
			if abs(ships[i].pos.x) > 4050 || abs(ships[i].pos.z) > 4050 { ships[i].pos = {} }
		}
		start := time.tick_now()
		codec.server_capture(&s)
		capture[t] = us(start)
		start = time.tick_now()
		pkt, full := codec.server_record(&s, &r)
		record[t] = us(start)
		if full { full_bytes += len(pkt); fulls += 1 } else { bytes += len(pkt) }
		start = time.tick_now()
		if codec.client_apply(&c, pkt) != .None { gate_fail("record: a packet refused"); return }
		apply[t] = us(start)
	}
	for i in 0 ..< n { if ships[i] != got[i] { gate_fail("record: ship %d differs after the last tick", i); return } }
	for a in ([][]f64{capture, record, apply}) { slice.sort(a) }
	delta := bytes / (ticks - fulls)
	fmt.printfln("record %6d ships, %3d%% flying: capture %7.1f us, record %7.1f us (slowest hundredth %7.1f, slowest %7.1f), a packet %7d B, a full %8d B, %6.2f MB/s at 60 Hz; reading %7.1f us", n, percent, capture[ticks / 2], record[ticks / 2], record[ticks * 99 / 100], record[ticks - 1], delta, full_bytes / fulls, f64(delta * 60 + full_bytes / fulls / 5) / 1e6, apply[ticks / 2])
}

// What the replay log costs: an input of each player and the world each tick, and the steps of a clip.
@(private = "file")
replay_round :: proc(n, players: int) {
	TICKS :: 1800
	cd, cok := pred_codec()
	if !cok { gate_fail("replay: pred_codec failed"); return }
	ships := make(#soa[]Bench_Ship, n)
	defer delete(ships)
	s: codec.Server
	l: replay.Log
	if !codec.server_init(&s, &cd, {n}, {&ships}, context.allocator) { gate_fail("replay: server_init"); return }
	defer codec.server_destroy(&s)
	if !replay.log_init(&l, &s, players, TICKS, 64 << 20, 300, 60, context.allocator) { gate_fail("replay: log_init"); return }
	defer replay.log_destroy(&l, &s)
	up: codec.Input_Client
	if !codec.input_client_init(&up, &cd, context.allocator) { gate_fail("replay: input_client_init"); return }
	defer codec.input_client_destroy(&up)
	down := make([]codec.Input_Server, players)
	defer { for &d in down { codec.input_server_destroy(&d) }; delete(down) }
	for &d in down { if !codec.input_server_init(&d, &cd, context.allocator) { gate_fail("replay: input_server_init"); return } }
	for _ in 0 ..< n {
		id, _ := codec.server_spawn(&s, 0)
		ships[id] = {pos = {rand.float32_range(-4000, 4000), 0, rand.float32_range(-4000, 4000)}, rot = 1, vel = {rand.float32_range(-30, 30), 0, 0}}
	}
	inputs, world, steps := make([]f64, TICKS), make([]f64, TICKS), make([dynamic]f64)
	defer { delete(inputs); delete(world); delete(steps) }
	for t in 0 ..< TICKS {
		move := Bench_Move{}
		if !codec.input_client_capture(&up, s.tick + 1, {&move}) { gate_fail("replay: input_client_capture"); return }
		pkt := codec.input_client_encode(&up, {})
		for &d in down {
			_, ok := codec.input_server_take(&d, pkt, s.tick)
			if !ok || !codec.inputs_for(&d, s.tick + 1, {&move}) { gate_fail("replay: an input refused"); return }
		}
		start := time.tick_now()
		for &d, i in down { replay.log_input(&l, i, s.tick + 1, &d, true) }
		inputs[t] = f64(time.tick_since(start)) / f64(players)
		for i in 0 ..< n { ships[i].pos += ships[i].vel / 60 }
		if !codec.server_capture(&s) { gate_fail("replay: server_capture"); return }
		start = time.tick_now()
		replay.log_tick(&l, &s)
		world[t] = f64(time.tick_since(start)) / 1000
	}
	c: replay.Clip
	if !replay.clip_open(&l, &c, 0, s.tick, TICKS, 0) { gate_fail("replay: clip_open"); return }
	defer replay.clip_close(&c)
	size, state := 0, replay.Clip_State.Copying
	for _ in 0 ..< TICKS {
		if state != .Copying { break }
		bytes: []u8
		start := time.tick_now()
		bytes, state = replay.clip_step(&l, &c)
		append(&steps, f64(time.tick_since(start)) / 1000)
		size += len(bytes)
	}
	if state != .Done { gate_fail("replay: the clip ended %v", state); return }
	for a in ([][]f64{inputs, world, steps[:]}) { slice.sort(a) }
	fmt.printfln("replay log %6d ships, %5d players: an input %5.1f ns, the world %7.1f us a tick; a clip of %d s %5.1f MB in %3d steps of %6.1f us (slowest %6.1f)", n, players, inputs[TICKS / 2], world[TICKS / 2], TICKS / 60, f64(size) / 1e6, len(steps), steps[len(steps) / 2], steps[len(steps) - 1])
}

bench_record :: proc() {
	for n in ([]int{256, 4096, 100_000}) { for percent in ([]int{10, 100}) { record_round(n, percent, 3000 if n < 100_000 else 700) } }
	replay_round(256, 64)
	replay_round(4096, 1000)
}
