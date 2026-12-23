package wire_bench

// The watch rows: what every player costs the server each tick with all six signals on. Every player
// turns, presses and moves all the time and follows a target; every other second it gets a cue and
// answers it. The inputs are made before the clock runs. Each row prints the median and the slowest
// hundredth of the ticks, per player.

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:math/rand"
import "core:mem"
import "core:slice"
import "core:time"
import "../watch"

@(private = "file")
Watch_Input :: struct {
	aim, eye, target: [3]f32,
	buttons:          u32,
}

@(private = "file")
WATCH_BUDGET_NS :: 50 // a player and tick

@(private = "file")
watch_round :: proc(n, hz: int) {
	LOOP :: 256 // ticks of input per player, played over and over
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	w: watch.Watch
	if !watch.init(&w, watch.config_default(hz, 1), n, mem.tracking_allocator(&track)) { gate_fail("watch: init"); return }
	defer watch.destroy(&w)
	inputs := make([]Watch_Input, n * LOOP)
	defer delete(inputs)
	for p in 0 ..< n {
		watch.open(&w, p)
		at := rand.float32_range(0, 100)
		for i in 0 ..< LOOP {
			// Whole turns in LOOP ticks, so that the loop has no seam.
			x := at + math.TAU * f32(i) / LOOP
			eye, target := [3]f32{math.sin(2 * x), 0, 0}, [3]f32{3 * math.sin(5 * x), 0, -15}
			aim := linalg.normalize(target - eye + {0.2 * math.sin(11 * x), 0.1 * math.sin(7 * x), 0})
			inputs[i * n + p] = {aim, eye, target, u32(rand.int31_max(16))}
		}
	}
	ticks := max(400_000 / n, 600)
	took := make([]f64, ticks)
	defer delete(took)
	flags := 0
	for t in 0 ..< ticks {
		now, row := u32(t + 1), inputs[t % LOOP * n:][:n]
		start := time.tick_now()
		for &in_, p in row {
			if (t + p) % (2 * hz) == 0 { watch.cue(&w, p, 7, now) }
			if (t + p) % (2 * hz) == 12 { watch.act(&w, p, 7) }
			watch.follow(&w, p, 7, in_.eye, in_.target)
			watch.put(&w, p, in_.aim, in_.buttons, now)
		}
		flags += len(watch.tick(&w, now))
		took[t] = f64(time.duration_nanoseconds(time.tick_since(start))) / f64(n)
	}
	slice.sort(took)
	median, slow := took[ticks / 2], took[ticks * 99 / 100]
	fmt.printfln("watch %5d players at %3d Hz: %5.1f ns a player and tick, the slowest hundredth %5.1f; %d flags, %d bytes a player", n, hz, median, slow, flags, int(track.current_memory_allocated) / n)
	if median > WATCH_BUDGET_NS { gate_fail("watch: %d players at %d Hz take %.1f ns a player and tick, the budget is %d", n, hz, median, WATCH_BUDGET_NS) }
}

bench_watch :: proc() {
	for hz in ([]int{30, 60, 128}) { for n in ([]int{64, 256, 4096}) { watch_round(n, hz) } }
}
