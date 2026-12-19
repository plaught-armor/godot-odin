# Real-time audio

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

`godot/audio.odin` runs an Odin AudioStreamPlayback's `_mix` and an Odin AudioEffectInstance's
`_process` on the engine's audio thread under real-time rules: no allocation, no logging, a fixed
temp arena, and counts of every rule broken. `godot/ring.odin` carries messages to and from the
mix without a lock.

## Mix and process

Register the two real-time virtuals with `audio_mix` and `audio_process`, in place of the
generated `override_audio_stream_playback_mix` and `override_audio_effect_instance_process`:

```odin
Tone_Playback :: struct {
	playing: bool `godot:"storage"`,
	phase:   f64 `godot:"-"`,
}

tone_mix :: proc(self: ^Tone_Playback, buffer: []godot.Audio_Frame, rate_scale: f64) -> int {
	for &f in buffer {
		s := f32(math.sin(self.phase) * 0.1)
		f = {s, s}
		self.phase += 2 * math.PI * 440 / 44100 * rate_scale
	}
	return len(buffer)
}

p := godot.class(Tone_Playback, "TonePlayback", "AudioStreamPlayback")
godot.audio_mix(p, tone_mix)
```

`_mix` writes up to `len(buffer)` frames and returns how many it wrote; fewer means the stream
ended. A return below 0 or past `len(buffer)` reaches the engine clamped into that range and
counts as a violation. `_process(self, src, dst)` reads `src` and writes `dst`, both the same length. The engine
asks for 512 frames at a time. `Audio_Frame` is the engine's AudioFrame, `{left, right: f32}`.

The other playback virtuals (`_start`, `_stop`, `_is_playing` and the rest) are ordinary
overrides. They run on main or on the audio thread in a normal context, so keep them to atomic
loads and stores of fields the mix reads.

## The real-time scope

Each `_mix` and `_process` call runs in a real-time scope:

- `context.allocator` is a guard. It refuses every allocation with `.Out_Of_Memory` and counts
  it, and it counts every free that reaches it.
- `context.temp_allocator` is a fixed arena of `AUDIO_TEMP_MAX` (64 KiB) in the library's static
  data, reset at each call's start. A request past its end fails and is counted. One thread holds
  the arena at a time. A second thread that enters a scope meanwhile gets the guard as its temp
  allocator, and the scope is counted as busy.
- Every log path in the bindings returns before it formats anything and counts the line. That
  covers `error`, `warn`, `print`, `script_error`, `core:log` through the engine logger, and the
  bindings' own engine log calls. Formatting allocates, and the engine's log takes a lock.

The rest of the rules are the caller's. Make no engine call that locks or allocates, and most do.
Run no unbounded loop.

## Counts

`audio_realtime_counts()` returns an `Audio_Counts`, from any thread. It holds allocations,
frees, temp overflows, log lines refused, busy scopes, ring drops, ring misuse, clamped `_mix`
returns and calls since the library loaded. All zero except `calls` means every real-time call kept the rules, as far as the
bindings can see. `audio_realtime_report()`, on main, logs one engine error for each kind of
violation that grew since the last report, with how many. A game can call it once a frame, or in
its tests.

## Rings

`Spsc_Ring(T, N)` is a bounded single-producer, single-consumer queue of plain structs. `N` is a
power of two. `ring_push` and `ring_pop` never block, allocate or log, so either side may run in
a real-time scope. A full ring refuses the push and counts a drop. In debug builds, a push or pop
from a second thread on one side counts as misuse. `ring_len` gives how many items wait. The
counts land in `Audio_Counts` too.

```odin
Note :: struct { pitch: f32, velocity: f32 }

Synth_Playback :: struct {
	notes: godot.Spsc_Ring(Note, 64) `godot:"-"`,
	// ...
}

// Main: godot.ring_push(&p.notes, Note{440, 0.8})
// Mix:  for n in godot.ring_pop(&self.notes) { ... }
```

T must be plain data. It must hold no pointer the consumer would follow into memory the producer
may free, and no strings or maps.

## Threads

- The first call the engine makes into Odin on a thread allocates that thread's record, once per
  thread. That is not once per stream or per call. The audio thread's first `_mix` therefore
  allocates once, outside the guard, before the scope starts.
- In editor builds, the engine's own virtual-method tracker allocates on the first call of each
  virtual. That allocation is the engine's, not the bindings'.
- An engine call back into Odin from inside the scope runs in the thread's normal context. A free
  the mix code caused is one example. A free there is a real free, but the log check still
  applies to it.
- The engine may drop a playback's or an effect instance's last reference on the audio thread,
  and free it there. `Options.destroy` runs there in the normal context, so it must be safe on
  any thread.

## Hot reload

A library with real-time classes holds the AudioServer's lock across its unload. The lock waits
out a mix in progress and keeps the next one from starting while the engine frees the Odin
instances, unmaps the library and, on a hot reload, makes the instances again. The engine
unlocks it with a deferred `AudioServer.unlock`, which runs at the main thread's next message
flush. A stream playing through a reload goes on playing; `example/project/addons/reload_test`
checks that across three reloads. The lock is skipped at engine shutdown.

## Speed

The synth demo in `demos/` mixes sine voices, each with an envelope, a state-variable filter and
a pan, then runs a biquad lowpass. The Odin and GDScript sides compute the same frames bit for
bit. Both are timed per 512-frame buffer, offline on Godot 4.9. One buffer plays for 11 610 us:

| Voices | Odin | GDScript A, `push_frame` | GDScript B, `push_buffer` |
|---|---|---|---|
| 1 | 6.6 us | 317 us | 320 us |
| 64 | 168 us | 6 313 us | 5 669 us |
| 1 024 | 2 615 us | | |
| Most under budget | about 4 500 | about 127 | about 130 |

These are offline numbers, the most voices one core can render in real time. Live, with the
Dummy driver, the Odin mix of 64 voices ran 177 us mean and 391 us max per buffer on the audio
thread. GDScript feeding an AudioStreamGenerator from `_process` with the same 64 voices took
7.1 ms a buffer on main and skipped 20 times in 1.5 s. The Dummy driver never underruns, so a
live run cannot show where a side starts to drop: the voice counts come from the offline measure.

GDScript cannot write a real-time mix of its own. A GDScript `_mix` runs on the audio thread, but
its buffer arrives as an `int`, the address of the frames, which GDScript cannot write through.
