class_name SynthCheck
extends RefCounted
## The audio check: SynthOdin's voices against SynthGd's, the same synth step for step. The two
## must render bit for bit the same frames. Then each side is timed per 512-frame buffer as the
## voice count grows, until a buffer takes longer than it plays (the budget), and the most voices
## under budget is found by bisection. GDScript runs twice: side A pushes each frame to an
## AudioStreamGeneratorPlayback with push_frame, side B fills a buffer and pushes it with
## push_buffer. These are offline numbers: the Dummy driver never underruns, so a live run
## cannot show where a side starts to drop.

## Voices in the bit-equality render.
const EQUAL_VOICES: int = 16
## Buffers in the bit-equality render.
const EQUAL_BUFFERS: int = 48
## How long one 512-frame buffer plays at 44.1 kHz, in microseconds.
const BUDGET_USEC: float = 512.0 / 44100.0 * 1e6
## Each timing is the best of this many rounds.
const ROUNDS: int = 3
## Buffers per Odin timing round.
const ODIN_BUFFERS: int = 32
## Buffers per GDScript timing round.
const GD_BUFFERS: int = 8
## The largest voice count tried, so a timer fault cannot run the rows forever.
const VOICES_MAX: int = 1 << 20


## Returns how many checks failed, each printed as FAIL.
static func run(seed: int) -> int:
	var failures: int = 0
	var odin: SynthOdin = SynthOdin.new()
	var gd: SynthGd = SynthGd.new()
	odin.setup(EQUAL_VOICES, seed)
	gd.setup(EQUAL_VOICES, seed)
	var want: PackedVector2Array = odin.render(EQUAL_BUFFERS, true)
	var got: PackedVector2Array = gd.render(EQUAL_BUFFERS, true)
	var at: int = _first_difference(want, got)
	if at >= 0:
		print("FAIL: audio: GDScript's frame %d differs from Odin's" % at)
		failures += 1
	var zero: bool = true
	for f: Vector2 in want:
		zero = zero and f == Vector2.ZERO
	if zero:
		print("FAIL: audio: the synth rendered silence")
		failures += 1

	var odin_max: int = _rows(
		"Odin",
		func(v: int) -> float:
			return _odin_usec(odin, v, seed),
		1,
		4,
	)
	var gen: AudioStreamGenerator = AudioStreamGenerator.new()
	gen.mix_rate = 44100.0
	gen.buffer_length = 1.0
	var playback: AudioStreamGeneratorPlayback = gen.instantiate_playback()
	var frames: PackedVector2Array = []
	frames.resize(SynthGd.BUFFER)
	var a_max: int = _rows(
		"GDScript A (push_frame)",
		func(v: int) -> float:
			return _gd_usec(gd, playback, frames, v, seed, false),
		1,
		2,
	)
	var b_max: int = _rows(
		"GDScript B (push_buffer)",
		func(v: int) -> float:
			return _gd_usec(gd, playback, frames, v, seed, true),
		1,
		2,
	)
	if odin_max <= a_max or odin_max <= b_max:
		print(
			"FAIL: audio: Odin's %d voices are no more than GDScript's %d and %d"
			% [odin_max, a_max, b_max]
		)
		failures += 1
	print(
		(
			"audio: most voices under the %.0f us budget: Odin %d, GDScript A %d, GDScript B %d (%.0fx)"
			% [BUDGET_USEC, odin_max, a_max, b_max, float(odin_max) / maxi(maxi(a_max, b_max), 1)]
		)
	)
	print("audio: PASS" if failures == 0 else "audio: FAIL")
	return failures


## Prints one row per voice count, from `first` growing by `step` times, until `usec` (the time
## per buffer at a voice count) passes the budget. Then bisects between the last count under
## budget and the first over, and returns the most voices found under budget.
static func _rows(side: String, usec: Callable, first: int, step: int) -> int:
	var under: int = 0
	var over: int = first
	while over <= VOICES_MAX:
		var t: float = usec.call(over)
		print(
			"audio: %s: %d voices, %.1f us per buffer, %.1f%% of budget"
			% [side, over, t, t / BUDGET_USEC * 100.0]
		)
		if t > BUDGET_USEC:
			break
		under = over
		over *= step
	while over - under > maxi(under / 64, 1):
		var mid: int = (under + over) / 2
		if usec.call(mid) > BUDGET_USEC:
			over = mid
		else:
			under = mid
	print("audio: %s: about %d voices fit the budget" % [side, under])
	return under


## Odin's best time per buffer, synth and biquad, at `voices`.
static func _odin_usec(odin: SynthOdin, voices: int, seed: int) -> float:
	odin.setup(voices, seed)
	return odin.best_usec(ODIN_BUFFERS, ROUNDS)


## GDScript's best time per buffer at `voices`, mixed and pushed to `playback`: whole buffers
## through `frames` when `whole`, else one frame at a time.
static func _gd_usec(
	gd: SynthGd,
	playback: AudioStreamGeneratorPlayback,
	frames: PackedVector2Array,
	voices: int,
	seed: int,
	whole: bool,
) -> float:
	var best: float = INF
	for r: int in ROUNDS:
		gd.setup(voices, seed)
		playback.clear_buffer()
		var start: int = Time.get_ticks_usec()
		for b: int in GD_BUFFERS:
			if whole:
				gd.push_buffer(playback, frames)
			else:
				gd.push_frames(playback)
		best = minf(best, float(Time.get_ticks_usec() - start) / GD_BUFFERS)
	playback.clear_buffer()
	return best


## The first index where `a` and `b` differ, or -1 when they match.
static func _first_difference(a: PackedVector2Array, b: PackedVector2Array) -> int:
	if a.size() != b.size():
		return mini(a.size(), b.size())
	for i: int in a.size():
		if a[i] != b[i]:
			return i
	return -1
