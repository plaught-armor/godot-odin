// The audio demo: a polyphonic synth (a polyBLEP saw per voice, a linear ADSR and a Chamberlin
// state-variable lowpass, all in f64) and a biquad lowpass bus effect, mixed on the audio thread
// through godot/audio.odin's real-time scope. `project/audio/audio_check.gd` renders the same
// notes from GDScript and compares them sample for sample, then times both per 512-frame buffer,
// the size the engine mixes; `project/audio/audio_live.gd` plays them through the Dummy driver.
//
// Both sides get the same bits because every step is an f64 add, subtract, multiply or divide in
// the same order (Odin does not fuse a multiply and an add here), the notes come from the same
// integer generator, and no step calls a transcendental, whose last bit libraries differ on:
// pitches are rational ratios and the filter coefficients are literals.
package demos

import "base:intrinsics"
import "core:time"
import "../../godot"

SYNTH_RATE :: 44100.0
// The engine mixes a playback 512 frames at a time; the offline render does too.
SYNTH_BUFFER :: 512
SYNTH_ATTACK :: 1.0 / 441.0
SYNTH_DECAY :: 1.0 / 4410.0
SYNTH_SUSTAIN :: 0.6
SYNTH_RELEASE :: 1.0 / 8820.0
SYNTH_DAMPING :: 0.5
SYNTH_GAIN :: 0.05
// Just-intonation ratios over A 55 Hz.
SYNTH_RATIOS := [12]f64{1, 16.0 / 15.0, 9.0 / 8.0, 6.0 / 5.0, 5.0 / 4.0, 4.0 / 3.0, 45.0 / 32.0, 3.0 / 2.0, 8.0 / 5.0, 5.0 / 3.0, 9.0 / 5.0, 15.0 / 8.0}
// RBJ lowpass, 3 kHz, Q 1/sqrt(2), at 44.1 kHz, normalized by a0.
BIQUAD_B0 :: 0.034786037441738284
BIQUAD_B1 :: 0.06957207488347657
BIQUAD_B2 :: 0.034786037441738284
BIQUAD_A1 :: -1.4075053439151433
BIQUAD_A2 :: 0.5466494936820964

Synth_Stage :: enum u8 { Attack, Decay, Sustain, Release }

// One synth's voices as columns, and the f64 accumulators one buffer mixes into.
Synth :: struct {
	rng:   i64,
	phase: []f64,
	inc:   []f64,
	env:   []f64,
	cut:   []f64,
	pan:   []f64,
	low:   []f64,
	band:  []f64,
	hold:  []i64,
	stage: []Synth_Stage,
	acc_l: [SYNTH_BUFFER]f64,
	acc_r: [SYNTH_BUFFER]f64,
}

Biquad_Channel :: struct { x1, x2, y1, y2: f64 }

synth_rand :: proc "contextless" (s: ^Synth) -> i64 {
	s.rng = (s.rng * 1103515245 + 12345) & 0x7fffffff
	return s.rng
}

// Starts voice v on a new note: its phase and filter carry on, so the new note starts smooth.
synth_trigger :: proc "contextless" (s: ^Synth, v: int) {
	note := synth_rand(s) % 24
	freq := 55.0 * SYNTH_RATIOS[note % 12] * f64(1 + note / 12)
	s.inc[v] = freq / SYNTH_RATE
	s.pan[v] = f64(synth_rand(s) % 1001) / 1000.0
	s.cut[v] = 0.02 + f64(synth_rand(s) % 1000) * 0.0003
	s.hold[v] = 4410 + synth_rand(s) % 22050
	s.stage[v] = .Attack
}

synth_make :: proc(s: ^Synth, voices: int, seed: i64) {
	synth_free(s)
	s.rng = seed & 0x7fffffff
	s.phase = make([]f64, voices); s.inc = make([]f64, voices); s.env = make([]f64, voices)
	s.cut = make([]f64, voices); s.pan = make([]f64, voices); s.low = make([]f64, voices)
	s.band = make([]f64, voices); s.hold = make([]i64, voices); s.stage = make([]Synth_Stage, voices)
	for v in 0 ..< voices { synth_trigger(s, v) }
}

synth_free :: proc(s: ^Synth) {
	delete(s.phase); delete(s.inc); delete(s.env); delete(s.cut); delete(s.pan)
	delete(s.low); delete(s.band); delete(s.hold); delete(s.stage)
	s^ = {}
}

// Mixes every voice into out, SYNTH_BUFFER frames at a time, voice by voice: each frame's sum
// adds the voices in order, as the GDScript side does. No allocation, no lock, no log.
synth_render :: proc "contextless" (s: ^Synth, out: []godot.Audio_Frame) {
	for start := 0; start < len(out); start += SYNTH_BUFFER {
		n := min(SYNTH_BUFFER, len(out) - start)
		for i in 0 ..< n { s.acc_l[i] = 0; s.acc_r[i] = 0 }
		for v in 0 ..< len(s.phase) {
			phase, dt, env, cut := s.phase[v], s.inc[v], s.env[v], s.cut[v]
			low, band, hold, stage := s.low[v], s.band[v], s.hold[v], s.stage[v]
			gain_l := SYNTH_GAIN * (1 - s.pan[v])
			gain_r := SYNTH_GAIN * s.pan[v]
			for i in 0 ..< n {
				switch stage {
				case .Attack:
					env += SYNTH_ATTACK
					if env >= 1 { env = 1; stage = .Decay }
				case .Decay:
					env -= SYNTH_DECAY
					if env <= SYNTH_SUSTAIN { env = SYNTH_SUSTAIN; stage = .Sustain }
				case .Sustain:
					hold -= 1
					if hold <= 0 { stage = .Release }
				case .Release:
					env -= SYNTH_RELEASE
					if env <= 0 {
						env = 0
						synth_trigger(s, v)
						dt, cut, hold, stage = s.inc[v], s.cut[v], s.hold[v], s.stage[v]
						gain_l = SYNTH_GAIN * (1 - s.pan[v])
						gain_r = SYNTH_GAIN * s.pan[v]
					}
				}
				t := phase
				saw := 2 * t - 1
				if t < dt {
					x := t / dt
					saw -= x + x - x * x - 1
				} else if t > 1 - dt {
					x := (t - 1) / dt
					saw -= x * x + x + x + 1
				}
				phase += dt
				if phase >= 1 { phase -= 1 }
				low += cut * band
				high := saw - low - SYNTH_DAMPING * band
				band += cut * high
				y := low * env
				s.acc_l[i] += y * gain_l
				s.acc_r[i] += y * gain_r
			}
			s.phase[v], s.env[v], s.low[v], s.band[v], s.hold[v], s.stage[v] = phase, env, low, band, hold, stage
		}
		for i in 0 ..< n { out[start + i] = {f32(s.acc_l[i]), f32(s.acc_r[i])} }
	}
}

biquad_step :: #force_inline proc "contextless" (c: ^Biquad_Channel, x: f64) -> f64 {
	y := BIQUAD_B0 * x + BIQUAD_B1 * c.x1 + BIQUAD_B2 * c.x2 - BIQUAD_A1 * c.y1 - BIQUAD_A2 * c.y2
	c.x2, c.x1, c.y2, c.y1 = c.x1, x, c.y1, y
	return y
}

// Filters src into dst, which may be src.
biquad_run :: proc "contextless" (b: ^[2]Biquad_Channel, src, dst: []godot.Audio_Frame) {
	for f, i in src {
		dst[i] = {f32(biquad_step(&b[0], f64(f.left))), f32(biquad_step(&b[1], f64(f.right)))}
	}
}

// The offline side: renders and times the synth and the biquad with no engine in the loop.
Synth_Odin :: struct {
	synth:  Synth `godot:"-"`,
	biquad: [2]Biquad_Channel `godot:"-"`,
	voices: i64 `godot:"-"`,
	seed:   i64 `godot:"-"`,
}

// A stream that plays `voices` synth voices from `seed`. Its playback makes its own synth at
// instantiate, on main, so the mix allocates nothing.
Synth_Stream :: struct {
	voices: i64 `range:"1,4096,1"`,
	seed:   i64,
}

// How many frames of a live playback's own output it keeps, for audio_live.gd to compare with
// the offline render.
SYNTH_CAPTURE :: 16 * SYNTH_BUFFER

// A SynthStream's playback: the mix renders the synth and times itself. Its first SYNTH_CAPTURE
// frames are kept, so the live output can be checked against the offline render.
Synth_Playback :: struct {
	playing:   bool `godot:"storage"`,
	synth:     Synth `godot:"-"`,
	capture:   []godot.Audio_Frame `godot:"-"`,
	captured:  i64 `godot:"-"`,
	mixes:     i64 `godot:"-"`,
	mix_ns:    i64 `godot:"-"`,
	mix_ns_max: i64 `godot:"-"`,
}

// A bus effect that runs the biquad lowpass.
Synth_Biquad :: struct {}

// A SynthBiquad's instance on a bus: one biquad per channel.
Synth_Biquad_Instance :: struct {
	state:     [2]Biquad_Channel `godot:"-"`,
	processes: i64 `godot:"-"`,
}

// SynthOdin, SynthStream, SynthPlayback, SynthBiquad and SynthBiquadInstance.
register_audio :: proc() {
	c := godot.class(Synth_Odin, "SynthOdin", "RefCounted", nil, godot.Options(Synth_Odin){destroy = synth_odin_destroy})
	godot.method(c, "setup", synth_odin_setup, {"voices", "seed"})
	godot.method(c, "render", synth_odin_render, {"buffers", "filtered"})
	godot.method(c, "best_usec", synth_odin_best_usec, {"buffers", "rounds"})

	s := godot.class(Synth_Stream, "SynthStream", "AudioStream")
	godot.fields(s, &Synth_Stream{voices = 64, seed = 1})
	godot.override_audio_stream_instantiate_playback(s, synth_instantiate)

	p := godot.class(Synth_Playback, "SynthPlayback", "AudioStreamPlayback", nil, godot.Options(Synth_Playback){destroy = synth_playback_destroy})
	godot.fields(p)
	godot.override_audio_stream_playback_start(p, synth_start)
	godot.override_audio_stream_playback_stop(p, synth_stop)
	godot.override_audio_stream_playback_is_playing(p, synth_is_playing)
	godot.audio_mix(p, synth_mix)
	godot.method(p, "mixes", synth_playback_mixes)
	godot.method(p, "mix_usec_mean", synth_playback_mean)
	godot.method(p, "mix_usec_max", synth_playback_max)
	godot.method(p, "captured", synth_playback_captured)

	godot.override_audio_effect_instantiate(godot.class(Synth_Biquad, "SynthBiquad", "AudioEffect"), biquad_instantiate)
	bi := godot.class(Synth_Biquad_Instance, "SynthBiquadInstance", "AudioEffectInstance")
	godot.fields(bi)
	godot.audio_process(bi, biquad_process)
	godot.method(bi, "processes", biquad_processes)
}

synth_odin_destroy :: proc(self: ^Synth_Odin) { synth_free(&self.synth) }

// Makes `voices` voices from `seed`, and a fresh biquad.
synth_odin_setup :: proc(self: ^Synth_Odin, voices, seed: i64) {
	synth_make(&self.synth, int(max(voices, 0)), seed)
	self.biquad = {}
	self.voices, self.seed = voices, seed
}

// Renders `buffers` buffers of 512 frames through the synth, and then the biquad when
// `filtered`, as (left, right).
synth_odin_render :: proc(self: ^Synth_Odin, buffers: i64, filtered: bool) -> godot.PackedVector2Array {
	frames := make([]godot.Audio_Frame, int(max(buffers, 0)) * SYNTH_BUFFER, context.temp_allocator)
	synth_render(&self.synth, frames)
	if filtered { biquad_run(&self.biquad, frames, frames) }
	return godot.packed_of_vector2(transmute([]godot.Vector2)frames)
}

// The best of `rounds` runs of `buffers` buffers, in microseconds per buffer, synth and biquad.
// Each round starts again from setup's voices and seed.
synth_odin_best_usec :: proc(self: ^Synth_Odin, buffers, rounds: i64) -> f64 {
	frames := make([]godot.Audio_Frame, SYNTH_BUFFER, context.temp_allocator)
	best := max(f64)
	for _ in 0 ..< max(rounds, 1) {
		synth_odin_setup(self, self.voices, self.seed)
		start := time.tick_now()
		for _ in 0 ..< max(buffers, 1) {
			synth_render(&self.synth, frames)
			biquad_run(&self.biquad, frames, frames)
		}
		best = min(best, time.duration_microseconds(time.tick_since(start)) / f64(max(buffers, 1)))
	}
	return best
}

synth_instantiate :: proc(self: ^Synth_Stream) -> godot.AudioStreamPlayback {
	p := godot.make_instance(Synth_Playback)
	synth_make(&p.synth, int(max(self.voices, 0)), self.seed)
	p.capture = make([]godot.Audio_Frame, SYNTH_CAPTURE)
	return godot.AudioStreamPlayback(godot.object_of(p))
}

// Runs where the engine drops the playback's last reference: main, or the audio thread, in the
// normal context either way.
synth_playback_destroy :: proc(self: ^Synth_Playback) {
	synth_free(&self.synth)
	delete(self.capture)
}

synth_start :: proc(self: ^Synth_Playback, from: f64) { intrinsics.atomic_store_explicit(&self.playing, true, .Release) }
synth_stop :: proc(self: ^Synth_Playback) { intrinsics.atomic_store_explicit(&self.playing, false, .Release) }
synth_is_playing :: proc(self: ^Synth_Playback) -> bool { return intrinsics.atomic_load_explicit(&self.playing, .Acquire) }

synth_mix :: proc(self: ^Synth_Playback, buffer: []godot.Audio_Frame, rate_scale: f64) -> int {
	start := time.tick_now()
	synth_render(&self.synth, buffer)
	ns := i64(time.tick_since(start))
	captured := intrinsics.atomic_load_explicit(&self.captured, .Relaxed)
	if captured < SYNTH_CAPTURE {
		n := copy(self.capture[captured:], buffer)
		intrinsics.atomic_store_explicit(&self.captured, captured + i64(n), .Release)
	}
	intrinsics.atomic_add_explicit(&self.mix_ns, ns, .Relaxed)
	if ns > intrinsics.atomic_load_explicit(&self.mix_ns_max, .Relaxed) { intrinsics.atomic_store_explicit(&self.mix_ns_max, ns, .Relaxed) }
	intrinsics.atomic_add_explicit(&self.mixes, 1, .Release)
	return len(buffer)
}

// How many mixes ran.
synth_playback_mixes :: proc(self: ^Synth_Playback) -> i64 { return intrinsics.atomic_load_explicit(&self.mixes, .Acquire) }

// The mean time one mix took, in microseconds.
synth_playback_mean :: proc(self: ^Synth_Playback) -> f64 {
	n := intrinsics.atomic_load_explicit(&self.mixes, .Acquire)
	return n > 0 ? f64(intrinsics.atomic_load_explicit(&self.mix_ns, .Relaxed)) / f64(n) / 1000 : 0
}

// The longest one mix took, in microseconds.
synth_playback_max :: proc(self: ^Synth_Playback) -> f64 { return f64(intrinsics.atomic_load_explicit(&self.mix_ns_max, .Relaxed)) / 1000 }

// The first frames the mix wrote, as (left, right): all SYNTH_CAPTURE of them once that many mixed.
synth_playback_captured :: proc(self: ^Synth_Playback) -> godot.PackedVector2Array {
	n := intrinsics.atomic_load_explicit(&self.captured, .Acquire)
	return godot.packed_of_vector2(transmute([]godot.Vector2)self.capture[:n])
}

biquad_instantiate :: proc(self: ^Synth_Biquad) -> godot.AudioEffectInstance {
	return godot.AudioEffectInstance(godot.object_of(godot.make_instance(Synth_Biquad_Instance)))
}

biquad_process :: proc(self: ^Synth_Biquad_Instance, src, dst: []godot.Audio_Frame) {
	biquad_run(&self.state, src, dst)
	intrinsics.atomic_add_explicit(&self.processes, 1, .Relaxed)
}

// How many buffers this instance filtered.
biquad_processes :: proc(self: ^Synth_Biquad_Instance) -> i64 { return intrinsics.atomic_load_explicit(&self.processes, .Relaxed) }
