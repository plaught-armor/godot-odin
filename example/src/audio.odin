// Real-time audio through godot/audio.odin, for audio_test.gd and the reload_test addon: a tone
// stream whose playback mixes on the audio thread under the real-time scope, a gain bus effect,
// control through Spsc_Rings (one from main, one from a worker), deliberate violations the scope
// counts, and lifetimes: an object the mix drops the last reference to, a player freed while it
// plays, effect instances made and freed with the bus.
package example

import "base:intrinsics"
import "core:fmt"
import "core:sync"
import "core:time"
import "../../godot"

// A stream that plays a triangle tone. Its playback copies the settings at instantiate and keeps
// no reference to the stream, so the stream can go while the playback plays.
Tone_Stream :: struct {
	// Hertz.
	frequency: f64 `range:"20,2000,1"`,
	// Peak level, 0 to 1.
	amplitude: f64 `range:"0,1,0.01"`,
}

Tone_Command_Kind :: enum u8 {
	// Set the frequency to `value`.
	Frequency,
	// Ask the guard allocator for memory: refused and counted.
	Allocate,
	// Log an error: refused and counted.
	Error,
	// Take more than AUDIO_TEMP_MAX from the temp arena: refused and counted.
	Overflow,
	// Drop the held object's last reference, on the mix thread.
	Drop_Held,
	// Return more frames than asked, once: clamped and counted.
	Over_Return,
	// Panic inside the mix: the library logs it, then stops the process.
	Panic,
}

Tone_Command :: struct {
	kind:  Tone_Command_Kind,
	value: f64,
}

// A sequence number the worker in audio_test.gd pushes, checked in order by the mix.
Tone_Seq :: struct {
	n: u64,
}

TONE_SEQ_RING :: 1024

// A ToneStream's playback: mixes the tone on the audio thread, takes commands from main and
// sequence numbers from a worker through two Spsc_Rings, and holds one ToneHeld.
Tone_Playback :: struct {
	// Kept across a hot reload (storage), so a playing tone keeps playing.
	playing:    bool `godot:"storage"`,
	frequency:  f64 `godot:"storage"`,
	amplitude:  f64 `godot:"storage"`,
	phase:      f64 `godot:"-"`,
	// Frames mixed, written by the mix, read from main.
	frames:     i64 `godot:"-"`,
	// The last sequence number the mix took, and how many came out of order.
	seq_last:   u64 `godot:"-"`,
	seq_errors: u64 `godot:"-"`,
	// A ToneHeld this playback holds one reference to until a Drop_Held command.
	held:       ^Tone_Held `godot:"-"`,
	commands:   godot.Spsc_Ring(Tone_Command, 64) `godot:"-"`,
	seqs:       godot.Spsc_Ring(Tone_Seq, TONE_SEQ_RING) `godot:"-"`,
}

// An object only a playback holds, to watch where its free runs.
Tone_Held :: struct {
	tag: i64,
}

// A bus effect that scales by `gain`. Its instances keep a reference to it and read the gain
// atomically on the audio thread.
Tone_Gain :: struct {
	gain: f32 `range:"0,2,0.01"`,
}

// A ToneGain's instance on a bus: scales each frame on the audio thread.
Tone_Gain_Instance :: struct {
	effect: ^Tone_Gain `godot:"-"`,
}

// What the checks read from main. Written on the audio thread with atomics.
@(private = "file")
audio_main_thread: int
@(private = "file")
audio_mix_thread: int
@(private = "file")
audio_mixes: u64
@(private = "file")
audio_held_frees: u64
@(private = "file")
audio_held_frees_on_mix: u64
@(private = "file")
audio_playback_frees: u64
@(private = "file")
audio_gain_made: i64
@(private = "file")
audio_gain_freed: i64
@(private = "file")
audio_gain_frames: u64
@(private = "file")
audio_gain_off_main: u64

@(private = "file")
tone_playback_class: ^godot.Class(Tone_Playback)

// AudioCheck: what audio_test.gd and the reload_test addon read of the real-time counts and of
// where the mixes, effect calls and frees ran. Registered with the tone classes.
register_audio :: proc() {
	audio_main_thread = sync.current_thread_id()
	s := godot.class(Tone_Stream, "ToneStream", "AudioStream")
	godot.fields(s, &Tone_Stream{frequency = 440, amplitude = 0.25})
	godot.override_audio_stream_instantiate_playback(s, tone_instantiate)

	p := godot.class(Tone_Playback, "TonePlayback", "AudioStreamPlayback", nil, godot.Options(Tone_Playback){destroy = tone_destroy})
	tone_playback_class = p
	godot.fields(p)
	godot.override_audio_stream_playback_start(p, tone_start)
	godot.override_audio_stream_playback_stop(p, tone_stop)
	godot.override_audio_stream_playback_is_playing(p, tone_is_playing)
	godot.override_audio_stream_playback_get_playback_position(p, tone_position)
	godot.audio_mix(p, tone_mix)
	godot.method(p, "push", tone_push, {"kind", "value"})
	godot.method(p, "pump", tone_pump, {"count"})
	godot.method(p, "mixed_frames", tone_mixed_frames)
	godot.method(p, "seq_last", tone_seq_last)
	godot.method(p, "seq_errors", tone_seq_errors)
	godot.method(p, "seq_misuse", tone_seq_misuse)
	godot.method(p, "holds", tone_holds)
	godot.constant(p, "FREQUENCY", i64(Tone_Command_Kind.Frequency))
	godot.constant(p, "ALLOCATE", i64(Tone_Command_Kind.Allocate))
	godot.constant(p, "ERROR", i64(Tone_Command_Kind.Error))
	godot.constant(p, "OVERFLOW", i64(Tone_Command_Kind.Overflow))
	godot.constant(p, "DROP_HELD", i64(Tone_Command_Kind.Drop_Held))
	godot.constant(p, "OVER_RETURN", i64(Tone_Command_Kind.Over_Return))
	godot.constant(p, "PANIC", i64(Tone_Command_Kind.Panic))

	godot.fields(godot.class(Tone_Held, "ToneHeld", "RefCounted", nil, godot.Options(Tone_Held){destroy = held_destroy}))

	g := godot.class(Tone_Gain, "ToneGain", "AudioEffect")
	godot.fields(g, &Tone_Gain{gain = 1})
	godot.override_audio_effect_instantiate(g, gain_instantiate)
	gi := godot.class(Tone_Gain_Instance, "ToneGainInstance", "AudioEffectInstance", nil, godot.Options(Tone_Gain_Instance){destroy = gain_instance_destroy})
	godot.fields(gi)
	godot.audio_process(gi, gain_process)

	c := godot.class(godot.Static, "AudioCheck", "Object")
	godot.method(c, "counts", audio_check_counts)
	godot.method(c, "report", audio_check_report)
	godot.method(c, "mix_off_main", audio_check_mix_off_main)
	godot.method(c, "mixes", audio_check_mixes)
	godot.method(c, "held_frees", audio_check_held_frees)
	godot.method(c, "held_frees_on_mix", audio_check_held_frees_on_mix)
	godot.method(c, "playback_frees", audio_check_playback_frees)
	godot.method(c, "gain_alive", audio_check_gain_alive)
	godot.method(c, "gain_made", audio_check_gain_made)
	godot.method(c, "gain_frames", audio_check_gain_frames)
	godot.method(c, "gain_off_main", audio_check_gain_off_main)
	godot.method(c, "ring_selftest", audio_ring_selftest)
}

tone_instantiate :: proc(self: ^Tone_Stream) -> godot.AudioStreamPlayback {
	p := godot.make_instance(Tone_Playback)
	p.frequency, p.amplitude = self.frequency, self.amplitude
	p.held = godot.make_instance(Tone_Held)
	return godot.AudioStreamPlayback(godot.object_of(p))
}

// Runs where the engine drops the playback's last reference: main, or the audio thread.
tone_destroy :: proc(self: ^Tone_Playback) {
	if self.held != nil { godot.release(godot.object_of(self.held)) }
	intrinsics.atomic_add_explicit(&audio_playback_frees, 1, .Relaxed)
}

held_destroy :: proc(self: ^Tone_Held) {
	intrinsics.atomic_add_explicit(&audio_held_frees, 1, .Relaxed)
	if sync.current_thread_id() == intrinsics.atomic_load_explicit(&audio_mix_thread, .Relaxed) {
		intrinsics.atomic_add_explicit(&audio_held_frees_on_mix, 1, .Relaxed)
	}
}

tone_start :: proc(self: ^Tone_Playback, from: f64) {
	intrinsics.atomic_store_explicit(&self.playing, true, .Release)
}

tone_stop :: proc(self: ^Tone_Playback) {
	intrinsics.atomic_store_explicit(&self.playing, false, .Release)
}

tone_is_playing :: proc(self: ^Tone_Playback) -> bool {
	return intrinsics.atomic_load_explicit(&self.playing, .Acquire)
}

tone_position :: proc(self: ^Tone_Playback) -> f64 {
	return f64(intrinsics.atomic_load_explicit(&self.frames, .Relaxed)) / 44100
}

// How many frames the mix wrote.
tone_mixed_frames :: proc(self: ^Tone_Playback) -> i64 {
	return intrinsics.atomic_load_explicit(&self.frames, .Relaxed)
}

// Main side of `commands`.
tone_push :: proc(self: ^Tone_Playback, kind: i64, value: f64) -> bool {
	if kind < 0 || kind > i64(max(Tone_Command_Kind)) { return false }
	return godot.ring_push(&self.commands, Tone_Command{Tone_Command_Kind(kind), value})
}

// Pushes 1 ..= count onto `seqs` from the calling thread (a WorkerThreadPool task), waiting
// while the ring is full; gives up after 10 s. Returns how many it pushed.
tone_pump :: proc(self: ^Tone_Playback, count: i64) -> i64 {
	start := time.tick_now()
	for n in 1 ..= u64(max(count, 0)) {
		for godot.ring_len(&self.seqs) == TONE_SEQ_RING {
			if time.tick_since(start) > 10 * time.Second { return i64(n - 1) }
			time.sleep(200 * time.Microsecond)
		}
		godot.ring_push(&self.seqs, Tone_Seq{n})
	}
	return count
}

tone_mix :: proc(self: ^Tone_Playback, buffer: []godot.Audio_Frame, rate_scale: f64) -> int {
	intrinsics.atomic_store_explicit(&audio_mix_thread, sync.current_thread_id(), .Relaxed)
	intrinsics.atomic_add_explicit(&audio_mixes, 1, .Relaxed)
	extra := 0
	for {
		cmd := godot.ring_pop(&self.commands) or_break
		switch cmd.kind {
		case .Frequency: self.frequency = cmd.value
		case .Allocate:
			p := new(int)
			if p != nil { free(p) }
		case .Error: godot.error("deliberate error inside a mix")
		case .Overflow:
			big := make([]u8, godot.AUDIO_TEMP_MAX + 1, context.temp_allocator)
			_ = big
		case .Drop_Held:
			held := intrinsics.atomic_exchange_explicit(&self.held, nil, .Acq_Rel)
			if held != nil { godot.release(godot.object_of(held)) }
		case .Over_Return: extra = 7
		case .Panic: panic("deliberate panic inside a mix")
		}
	}
	last := self.seq_last
	for {
		s := godot.ring_pop(&self.seqs) or_break
		if s.n != last + 1 { intrinsics.atomic_add_explicit(&self.seq_errors, 1, .Relaxed) }
		last = s.n
	}
	intrinsics.atomic_store_explicit(&self.seq_last, last, .Release)
	// Temp within the bound, every call: a scratch row of levels.
	level := make([]f32, len(buffer), context.temp_allocator)
	step := self.frequency * rate_scale / 44100
	for i in 0 ..< len(buffer) {
		tri := 4 * abs(self.phase - 0.5) - 1
		level[i] = f32(tri * self.amplitude)
		self.phase += step
		if self.phase >= 1 { self.phase -= 1 }
	}
	for &f, i in buffer { f = {level[i], level[i]} }
	intrinsics.atomic_add_explicit(&self.frames, i64(len(buffer)), .Relaxed)
	return len(buffer) + extra
}

gain_instantiate :: proc(self: ^Tone_Gain) -> godot.AudioEffectInstance {
	i := godot.make_instance(Tone_Gain_Instance)
	i.effect = godot.share(self)
	intrinsics.atomic_add_explicit(&audio_gain_made, 1, .Relaxed)
	return godot.AudioEffectInstance(godot.object_of(i))
}

gain_instance_destroy :: proc(self: ^Tone_Gain_Instance) {
	if self.effect != nil { godot.release(godot.object_of(self.effect)) }
	intrinsics.atomic_add_explicit(&audio_gain_freed, 1, .Relaxed)
}

gain_process :: proc(self: ^Tone_Gain_Instance, src, dst: []godot.Audio_Frame) {
	if sync.current_thread_id() != audio_main_thread { intrinsics.atomic_add_explicit(&audio_gain_off_main, 1, .Relaxed) }
	gain := transmute(f32)intrinsics.atomic_load_explicit((^u32)(&self.effect.gain), .Relaxed)
	for f, i in src { dst[i] = {f.left * gain, f.right * gain} }
	intrinsics.atomic_add_explicit(&audio_gain_frames, u64(len(src)), .Relaxed)
}

// The last sequence number the mix took from `seqs`.
tone_seq_last :: proc(self: ^Tone_Playback) -> i64 {
	return i64(intrinsics.atomic_load_explicit(&self.seq_last, .Acquire))
}

// How many sequence numbers the mix took out of order.
tone_seq_errors :: proc(self: ^Tone_Playback) -> i64 {
	return i64(intrinsics.atomic_load_explicit(&self.seq_errors, .Relaxed))
}

// How many pushes or pops on `seqs` came from a thread other than its first producer or consumer.
tone_seq_misuse :: proc(self: ^Tone_Playback) -> i64 {
	return i64(godot.ring_misuse(&self.seqs))
}

// Whether the playback still holds its ToneHeld (until a DROP_HELD command).
tone_holds :: proc(self: ^Tone_Playback) -> bool {
	return intrinsics.atomic_load_explicit(&self.held, .Acquire) != nil
}

// How many mixes ran.
audio_check_mixes :: proc() -> i64 {
	return i64(intrinsics.atomic_load_explicit(&audio_mixes, .Relaxed))
}

// How many ToneHeld objects were freed.
audio_check_held_frees :: proc() -> i64 {
	return i64(intrinsics.atomic_load_explicit(&audio_held_frees, .Relaxed))
}

// How many ToneHeld objects were freed on the mix thread.
audio_check_held_frees_on_mix :: proc() -> i64 {
	return i64(intrinsics.atomic_load_explicit(&audio_held_frees_on_mix, .Relaxed))
}

// How many TonePlayback objects were freed.
audio_check_playback_frees :: proc() -> i64 {
	return i64(intrinsics.atomic_load_explicit(&audio_playback_frees, .Relaxed))
}

// How many ToneGainInstance objects are alive.
audio_check_gain_alive :: proc() -> i64 {
	return intrinsics.atomic_load_explicit(&audio_gain_made, .Relaxed) - intrinsics.atomic_load_explicit(&audio_gain_freed, .Relaxed)
}

// How many ToneGainInstance objects were made.
audio_check_gain_made :: proc() -> i64 {
	return intrinsics.atomic_load_explicit(&audio_gain_made, .Relaxed)
}

// How many frames the gain instances processed.
audio_check_gain_frames :: proc() -> i64 {
	return i64(intrinsics.atomic_load_explicit(&audio_gain_frames, .Relaxed))
}

// Whether a gain instance processed off main.
audio_check_gain_off_main :: proc() -> bool {
	return intrinsics.atomic_load_explicit(&audio_gain_off_main, .Relaxed) > 0
}

// Whether the last mix ran on a thread other than main.
audio_check_mix_off_main :: proc() -> bool {
	t := intrinsics.atomic_load_explicit(&audio_mix_thread, .Relaxed)
	return t != 0 && t != audio_main_thread
}

// The real-time counts as "allocations frees temp_overflows errors busy ring_drops ring_misuse
// mix_clamps".
audio_check_counts :: proc() -> godot.String {
	n := godot.audio_realtime_counts()
	return godot.string_of(fmt.tprint(n.allocations, n.frees, n.temp_overflows, n.errors, n.busy, n.ring_drops, n.ring_misuse, n.mix_clamps))
}

// Logs one error per real-time count that grew since the last report, and returns their sum.
audio_check_report :: proc() -> i64 {
	n := godot.audio_realtime_report()
	return i64(n.allocations + n.frees + n.temp_overflows + n.errors + n.busy + n.ring_drops + n.ring_misuse + n.mix_clamps)
}

// One thread on both sides: five pushes into a ring of four keep the first four in order and
// refuse the fifth (one drop); popping all of them empties it. "PASS" or what went wrong.
audio_ring_selftest :: proc() -> godot.String {
	r: godot.Spsc_Ring(Tone_Seq, 4)
	for n in u64(1) ..= 5 {
		if godot.ring_push(&r, Tone_Seq{n}) != (n <= 4) { return godot.string_of("FAIL push") }
	}
	if godot.ring_drops(&r) != 1 || godot.ring_len(&r) != 4 { return godot.string_of("FAIL drops") }
	for n in u64(1) ..= 4 {
		s, ok := godot.ring_pop(&r)
		if !ok || s.n != n { return godot.string_of("FAIL order") }
	}
	if _, ok := godot.ring_pop(&r); ok { return godot.string_of("FAIL not empty") }
	if godot.ring_misuse(&r) != 0 { return godot.string_of("FAIL misuse") }
	return godot.string_of("PASS")
}
