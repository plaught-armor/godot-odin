package codec

// The predicting client's clock: how many ticks to run each frame, so that the client's inputs
// reach the server a little before the server needs them, and no sooner.
//
// The client runs at tick N, ahead of the server. Each snapshot carries the slack the server saw
// (snapshot.odin): the newest input tick it received from this client (late or ahead ones too) minus its own tick. The clock
// steers that slack to its target, 1 + jitter, where jitter is the spread of snapshot arrival times
// over the last CLOCK_SAMPLES snapshots, in ticks (rounded up): enough lead that a late input packet
// is still on time, and no more, since every tick of lead is a tick of prediction.
//
// Steering:
//   - An error of 1 to CLOCK_JUMP_AT ticks dilates the tick: CLOCK_DILATE longer while the slack
//     is over its target, as much shorter while under, nominal at the target.
//   - A larger error (a route change, a long stall of the host) jumps, and so does any error from
//     the join until the error is first at most 1, and from any jump until it is again: up to CLOCK_JUMP
//     extra ticks at once when too far behind (skipped, run in the same frame), or up to
//     CLOCK_JUMP ticks of time with none run when too far ahead (stalled). Counted in Clock_Stats,
//     not an error. CLOCK_JUMP bounds the steps one frame runs; at 60 Hz the largest lead error,
//     PRED_RING, takes four jumps, about two seconds at a round trip of 500 ms.
//   - The slack of a snapshot reflects a change of the clock only once the server holds an input
//     sent after it. After a jump, or before the first input lands, the clock holds its pace
//     nominal until a snapshot's newest input reaches the first tick run after the jump.
//
// A frame of the host longer than CLOCK_JUMP + 1 ticks keeps CLOCK_JUMP + 1 ticks of its time and
// drops the rest (counted in lagged); the slack then shows the client behind, and it skips
// forward. So one frame runs at most 2 * CLOCK_JUMP + 2 ticks. A frame longer than CLOCK_FRAME_MAX
// ticks takes no arrival sample: it saw its snapshots late by its own length.
//
// The clock runs at most PRED_RING - 1 ticks after the newest snapshot arrived, and drops the time
// beyond them (counted in lagged). So while the server stands still the client stops too, and when
// the server goes on a few jumps settle the clock, however long the stall was. Without that limit
// the client would run on into ticks the server refuses, more than INPUT_RING / 2 ahead of its own,
// where the slack, which stops at 127, no longer says how far to come back. The ticks count from
// the snapshot's arrival, not from its tick, which trails by the way down and more on a slow link.
// The price: when the snapshots stop, prediction freezes PRED_RING - 1 ticks (about 1 s at 60 Hz)
// later: the client runs no tick and sends no new input until one arrives.
//
// Ticks are u32 and do not wrap: the clock runs up to the last one, 2^32 - 1 (about 2.2 years at
// 60 Hz), and then none, as captures end there (input.odin, snapshot.odin). It gets there some
// ticks before the server does.

CLOCK_SAMPLES :: 32
CLOCK_JUMP :: 16
CLOCK_JUMP_AT :: 8
CLOCK_DILATE :: 0.05
CLOCK_FRAME_MAX :: 4 // ticks: a longer host frame takes no arrival sample
CLOCK_JITTER_MAX :: 31 // ticks: the most lead jitter asks for

Clock_Stats :: struct {
	frames:  int,
	ticks:   int, // ticks run, skipped ones included
	skipped: int, // ticks run ahead in jumps
	stalled: int, // ticks of time a jump ran no tick for
	jumps:   int,
	lagged:  int, // ticks of host time dropped by a long frame, or with no snapshot for too long
	fast:    int, // ticks run short (slack under target)
	slow:    int, // ticks run long (slack over target)
}

Clock :: struct {
	period:  i64, // the nominal tick, ns
	tick:    u32, // N: the newest tick run, 0 before the first snapshot
	acc:     i64, // ns of host time not yet run; negative during a stall
	last:    i64, // the host time of the previous call, 0 for none
	seen:    u32, // the newest snapshot sampled
	fresh:   u32, // the clock's tick when that snapshot arrived
	arrival: [CLOCK_SAMPLES]i64, // a snapshot's arrival time minus its tick's nominal time, ns
	n:       int, // samples taken, up to CLOCK_SAMPLES
	hold:    u32, // the first tick run after the last jump: slack before it is stale; 0 for none
	jitter:  int, // ticks, from the samples
	target:  int, // 1 + jitter
	err:     int, // the slack minus target at the last call, 0 while holding
	jumping: bool, // jumps go on until the error is at most 1: from the join, and from any jump
	stats:   Clock_Stats,
}

// rate: the server's ticks a second.
clock_init :: proc "contextless" (cl: ^Clock, rate: int) -> bool {
	cl^ = {}
	if rate <= 0 || rate > 1000 { return false }
	cl.period = 1_000_000_000 / i64(rate)
	cl.target = 1
	return true
}

// For a new connection: the clock starts over at the first snapshot after it, as after clock_init
// at the same rate. The stats count on.
clock_reset :: proc "contextless" (cl: ^Clock) {
	cl^ = {period = cl.period, target = 1, stats = cl.stats}
}

// The ticks to run now, at host time now_ns (monotonic): the caller runs cl.tick - n + 1 to
// cl.tick, in order, through predict_tick. 0 until the first snapshot is applied.
client_clock :: proc "contextless" (cl: ^Clock, c: ^Client, now_ns: i64) -> (n: int) {
	cl.stats.frames += 1
	if c.newest == 0 { return 0 }
	if cl.tick == 0 {
		cl.tick = c.newest + min(u32(cl.target), max(u32) - c.newest)
		cl.last = now_ns
		cl.hold = cl.tick + 1 // wraps: no tick, and the check below returns
		cl.jumping = true
	}
	dt := now_ns - cl.last
	cl.last = now_ns
	// Past this, hold = tick + 1 is no tick.
	if cl.tick == max(u32) { return 0 }
	// A frame of the host past CLOCK_FRAME_MAX ticks saw its snapshots late by up to that long:
	// they are not arrival samples.
	if c.newest > cl.seen && dt <= CLOCK_FRAME_MAX * cl.period {
		cl.arrival[cl.n % CLOCK_SAMPLES] = now_ns - i64(c.newest) * cl.period
		cl.n += 1
		lo, hi := max(i64), min(i64)
		for a in cl.arrival[:min(cl.n, CLOCK_SAMPLES)] {
			lo = min(lo, a)
			hi = max(hi, a)
		}
		cl.jitter = min(int((hi - lo + cl.period - 1) / cl.period), CLOCK_JITTER_MAX)
		cl.target = 1 + cl.jitter
	}
	if c.newest > cl.seen { cl.seen, cl.fresh = c.newest, cl.tick }
	cl.acc += dt
	if cl.acc > (CLOCK_JUMP + 1) * cl.period {
		over := cl.acc / cl.period - (CLOCK_JUMP + 1)
		cl.stats.lagged += int(over)
		cl.acc -= over * cl.period
	}
	cl.err = 0
	if c.slack != SLACK_NONE && (cl.hold == 0 || i64(c.newest) + i64(c.slack) >= i64(cl.hold)) {
		cl.hold = 0
		cl.err = int(c.slack) - cl.target
	}
	if cl.hold == 0 && abs(cl.err) <= 1 { cl.jumping = false }
	period := cl.period
	switch {
	case cl.err < -CLOCK_JUMP_AT || cl.err > CLOCK_JUMP_AT || cl.jumping && cl.err != 0:
		j := min(abs(cl.err), CLOCK_JUMP)
		cl.acc += i64(j) * cl.period if cl.err < 0 else -i64(j) * cl.period
		if cl.err < 0 { cl.stats.skipped += j } else { cl.stats.stalled += j }
		cl.stats.jumps += 1
		cl.hold = cl.tick + 1
		cl.jumping = true
	case cl.err < 0:
		period = cl.period - i64(f64(cl.period) * CLOCK_DILATE)
	case cl.err > 0:
		period = cl.period + i64(f64(cl.period) * CLOCK_DILATE)
	}
	if cl.acc <= 0 { return 0 }
	n = int(cl.acc / period) // at most 2 * CLOCK_JUMP + 2: the host's cap, a jump, a short tick
	cl.acc -= i64(n) * period
	// The time past the limit is dropped, not kept: it would run off later as a burst.
	if room := PRED_RING - 1 - int(cl.tick - cl.fresh); n > room {
		cl.stats.lagged += n - room
		n = room
	}
	n = min(n, int(max(u32) - cl.tick))
	if cl.err < 0 && cl.hold == 0 { cl.stats.fast += n }
	if cl.err > 0 && cl.hold == 0 { cl.stats.slow += n }
	cl.tick += u32(n)
	cl.stats.ticks += n
	return n
}
