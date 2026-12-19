class_name SynthGd
extends RefCounted
## The audio demo's synth and biquad in GDScript, step for step as demos/src/audio.odin does them,
## so both sides render the same bits: f64 columns, the same order of every add and multiply, the
## same integer note generator, and no transcendental call.

const RATE: float = 44100.0
const BUFFER: int = 512
const ATTACK: float = 1.0 / 441.0
const DECAY: float = 1.0 / 4410.0
const SUSTAIN: float = 0.6
const RELEASE: float = 1.0 / 8820.0
const DAMPING: float = 0.5
const GAIN: float = 0.05
const RATIOS: PackedFloat64Array = [
	1.0,
	16.0 / 15.0,
	9.0 / 8.0,
	6.0 / 5.0,
	5.0 / 4.0,
	4.0 / 3.0,
	45.0 / 32.0,
	3.0 / 2.0,
	8.0 / 5.0,
	5.0 / 3.0,
	9.0 / 5.0,
	15.0 / 8.0,
]
const B0: float = 0.034786037441738284
const B1: float = 0.06957207488347657
const B2: float = 0.034786037441738284
const A1: float = -1.4075053439151433
const A2: float = 0.5466494936820964
enum Stage {
	ATTACK,
	DECAY,
	SUSTAIN,
	RELEASE,
}

var _rng: int = 0
var _phase: PackedFloat64Array
var _inc: PackedFloat64Array
var _env: PackedFloat64Array
var _cut: PackedFloat64Array
var _pan: PackedFloat64Array
var _low: PackedFloat64Array
var _band: PackedFloat64Array
var _hold: PackedInt64Array
var _stage: PackedInt32Array
var _acc_l: PackedFloat64Array
var _acc_r: PackedFloat64Array
## x1, x2, y1, y2 for the left channel, then for the right.
var _biquad: PackedFloat64Array


## Makes `voices` voices from `seed`, and a fresh biquad.
func setup(voices: int, seed: int) -> void:
	_rng = seed & 0x7fffffff
	_phase = _zeros(voices)
	_inc = _zeros(voices)
	_env = _zeros(voices)
	_cut = _zeros(voices)
	_pan = _zeros(voices)
	_low = _zeros(voices)
	_band = _zeros(voices)
	_hold = []
	_hold.resize(voices)
	_stage = []
	_stage.resize(voices)
	_acc_l = _zeros(BUFFER)
	_acc_r = _zeros(BUFFER)
	_biquad = _zeros(8)
	for v: int in voices:
		_trigger(v)


## Renders `buffers` buffers of 512 frames, through the biquad when `filtered`.
func render(buffers: int, filtered: bool) -> PackedVector2Array:
	var out: PackedVector2Array = []
	out.resize(buffers * BUFFER)
	for b: int in buffers:
		mix_buffer()
		for i: int in BUFFER:
			out[b * BUFFER + i] = _frame(i, filtered)
	return out


## Side A: one buffer pushed to `playback` a frame at a time with push_frame.
func push_frames(playback: AudioStreamGeneratorPlayback) -> void:
	mix_buffer()
	for i: int in BUFFER:
		playback.push_frame(_frame(i, true))


## Side B: one buffer filled into `frames` (BUFFER long) and pushed with push_buffer.
func push_buffer(playback: AudioStreamGeneratorPlayback, frames: PackedVector2Array) -> void:
	mix_buffer()
	for i: int in BUFFER:
		frames[i] = _frame(i, true)
	playback.push_buffer(frames)


## Mixes every voice into the accumulators, voice by voice, as the Odin side does.
func mix_buffer() -> void:
	_acc_l.fill(0.0)
	_acc_r.fill(0.0)
	for v: int in _phase.size():
		var phase: float = _phase[v]
		var dt: float = _inc[v]
		var env: float = _env[v]
		var cut: float = _cut[v]
		var low: float = _low[v]
		var band: float = _band[v]
		var hold: int = _hold[v]
		var stage: int = _stage[v]
		var gain_l: float = GAIN * (1 - _pan[v])
		var gain_r: float = GAIN * _pan[v]
		for i: int in BUFFER:
			if stage == Stage.ATTACK:
				env += ATTACK
				if env >= 1:
					env = 1
					stage = Stage.DECAY
			elif stage == Stage.DECAY:
				env -= DECAY
				if env <= SUSTAIN:
					env = SUSTAIN
					stage = Stage.SUSTAIN
			elif stage == Stage.SUSTAIN:
				hold -= 1
				if hold <= 0:
					stage = Stage.RELEASE
			else:
				env -= RELEASE
				if env <= 0:
					env = 0
					_trigger(v)
					dt = _inc[v]
					cut = _cut[v]
					hold = _hold[v]
					stage = _stage[v]
					gain_l = GAIN * (1 - _pan[v])
					gain_r = GAIN * _pan[v]
			var t: float = phase
			var saw: float = 2 * t - 1
			if t < dt:
				var x: float = t / dt
				saw -= x + x - x * x - 1
			elif t > 1 - dt:
				var x: float = (t - 1) / dt
				saw -= x * x + x + x + 1
			phase += dt
			if phase >= 1:
				phase -= 1
			low += cut * band
			var high: float = saw - low - DAMPING * band
			band += cut * high
			var y: float = low * env
			_acc_l[i] += y * gain_l
			_acc_r[i] += y * gain_r
		_phase[v] = phase
		_env[v] = env
		_low[v] = low
		_band[v] = band
		_hold[v] = hold
		_stage[v] = stage


func _frame(i: int, filtered: bool) -> Vector2:
	var f: Vector2 = Vector2(_acc_l[i], _acc_r[i])
	if not filtered:
		return f
	return Vector2(_biquad_step(0, f.x), _biquad_step(4, f.y))


func _biquad_step(c: int, x: float) -> float:
	var y: float = (
		B0 * x + B1 * _biquad[c] + B2 * _biquad[c + 1] - A1 * _biquad[c + 2] - A2 * _biquad[c + 3]
	)
	_biquad[c + 1] = _biquad[c]
	_biquad[c] = x
	_biquad[c + 3] = _biquad[c + 2]
	_biquad[c + 2] = y
	return y


func _rand() -> int:
	_rng = (_rng * 1103515245 + 12345) & 0x7fffffff
	return _rng


func _trigger(v: int) -> void:
	var note: int = _rand() % 24
	var octave: float = 2.0 if note >= 12 else 1.0
	_inc[v] = 55.0 * RATIOS[note % 12] * octave / RATE
	_pan[v] = float(_rand() % 1001) / 1000.0
	_cut[v] = 0.02 + float(_rand() % 1000) * 0.0003
	_hold[v] = 4410 + _rand() % 22050
	_stage[v] = Stage.ATTACK


static func _zeros(n: int) -> PackedFloat64Array:
	var a: PackedFloat64Array = []
	a.resize(n)
	a.fill(0.0)
	return a
