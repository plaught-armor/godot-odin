extends SceneTree
## The synth demo played live through the AudioServer, with the Dummy driver:
##   godot --headless --audio-driver Dummy --path demos/project -s audio/audio_live.gd
## A SynthStream plays through a SynthBiquad on the Master bus. The frames its mix wrote must
## match SynthOdin's offline render bit for bit. Then a GDScript AudioStreamGenerator, fed from
## _process, plays the same voices, and a GDScript AudioStreamPlayback probe shows what a
## GDScript _mix gets. The Dummy driver mixes on its own thread and never underruns, so the live
## times show the mix's own cost, not where it would start to drop.

const SEED: int = 20261111
const VOICES: int = 64
## How many 512-frame buffers the live capture holds (SYNTH_CAPTURE in demos/src/audio.odin).
const CAPTURE_BUFFERS: int = 16
## How long each live part plays, in milliseconds.
const PLAY_MSEC: int = 1500
## How long a part may wait for the mix before it fails, in milliseconds.
const WAIT_MSEC: int = 5000

var _gate: ErrorGate = ErrorGate.new()
var _failures: int = 0


func _initialize() -> void:
	OS.add_logger(_gate)
	_run()


func _run() -> void:
	# The root enters the tree after _initialize returns; a player plays only inside it.
	await process_frame
	await _odin_part()
	await _gd_part()
	await _probe_part()
	OS.remove_logger(_gate)
	if _gate.count() > 0:
		_fail("%d errors or warnings above" % _gate.count())
	print("audio live: PASS" if _failures == 0 else "audio live: FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


## The SynthStream through the SynthBiquad: the capture against the offline render, and the
## live mix times.
func _odin_part() -> void:
	AudioServer.add_bus_effect(0, SynthBiquad.new())
	var effect: int = AudioServer.get_bus_effect_count(0) - 1
	var stream: SynthStream = SynthStream.new()
	stream.voices = VOICES
	stream.seed = SEED
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = stream
	root.add_child(player)
	player.play()
	var playback: SynthPlayback = player.get_stream_playback()
	var start: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < PLAY_MSEC:
		await process_frame
	var captured: PackedVector2Array = playback.captured()
	var odin: SynthOdin = SynthOdin.new()
	odin.setup(VOICES, SEED)
	if captured.size() != CAPTURE_BUFFERS * SynthGd.BUFFER:
		_fail(
			"the live mix captured %d frames, not %d"
			% [captured.size(), CAPTURE_BUFFERS * SynthGd.BUFFER]
		)
	elif captured != odin.render(CAPTURE_BUFFERS, false):
		_fail("the live mix differs from the offline render")
	var instance: SynthBiquadInstance = AudioServer.get_bus_effect_instance(0, effect)
	if instance.processes() == 0:
		_fail("the SynthBiquad never ran")
	print(
		(
			"audio live: Odin, %d voices: %d mixes, mean %.1f us, max %.1f us per 512 frames; %d biquad buffers"
			% [
				VOICES,
				playback.mixes(),
				playback.mix_usec_mean(),
				playback.mix_usec_max(),
				instance.processes(),
			]
		)
	)
	player.stop()
	player.free()
	AudioServer.remove_bus_effect(0, effect)


## The same voices from GDScript, pushed to an AudioStreamGenerator from _process.
func _gd_part() -> void:
	var gd: SynthGd = SynthGd.new()
	gd.setup(VOICES, SEED)
	var gen: AudioStreamGenerator = AudioStreamGenerator.new()
	gen.mix_rate = 44100.0
	gen.buffer_length = 0.5
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = gen
	root.add_child(player)
	player.play()
	var playback: AudioStreamGeneratorPlayback = player.get_stream_playback()
	var frames: PackedVector2Array = []
	frames.resize(SynthGd.BUFFER)
	var pushed: int = 0
	var busy: int = 0
	var start: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < PLAY_MSEC:
		var at: int = Time.get_ticks_usec()
		while playback.get_frames_available() >= SynthGd.BUFFER:
			gd.push_buffer(playback, frames)
			pushed += 1
		busy += Time.get_ticks_usec() - at
		await process_frame
	if pushed == 0:
		_fail("GDScript pushed no buffers")
	print(
		(
			"audio live: GDScript, %d voices: %d buffers pushed, %.1f us each, %d skips"
			% [VOICES, pushed, float(busy) / maxi(pushed, 1), playback.get_skips()]
		)
	)
	player.stop()
	player.free()


## What a GDScript _mix gets: how often it runs, on which thread, and its buffer's type.
func _probe_part() -> void:
	var probe: ProbeStream = ProbeStream.new()
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = probe
	root.add_child(player)
	player.play()
	var start: int = Time.get_ticks_msec()
	while probe.state.calls() == 0 and Time.get_ticks_msec() - start < WAIT_MSEC:
		await process_frame
	player.stop()
	player.free()
	var state: ProbeState = probe.state
	if state.calls() == 0:
		_fail("the GDScript _mix never ran")
		return
	print(
		(
			"audio live: GDScript _mix: %d calls, %d frames asked, buffer arrives as %s, %s"
			% [
				state.calls(),
				state.frames(),
				type_string(state.buffer_type()),
				"off main" if state.off_main() else "on main",
			]
		)
	)


func _fail(why: String) -> void:
	print("FAIL: audio live: " + why)
	_failures += 1


## Counts every error and warning the engine logs, from any thread.
class ErrorGate:
	extends Logger
	var _lock: Mutex = Mutex.new()
	var _count: int = 0


	func _log_error(
		_function: String,
		_file: String,
		_line: int,
		_code: String,
		_rationale: String,
		_editor_notify: bool,
		_error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		_lock.lock()
		_count += 1
		_lock.unlock()


	func count() -> int:
		_lock.lock()
		var n: int = _count
		_lock.unlock()
		return n


## What the probe's _mix saw, shared between the audio thread and main behind a Mutex.
class ProbeState:
	extends RefCounted
	var _lock: Mutex = Mutex.new()
	var _calls: int = 0
	var _frames: int = 0
	var _buffer_type: int = TYPE_NIL
	var _off_main: bool = false


	func record(buffer: Variant, frames: int) -> void:
		_lock.lock()
		_calls += 1
		_frames = frames
		_buffer_type = typeof(buffer)
		_off_main = OS.get_thread_caller_id() != OS.get_main_thread_id()
		_lock.unlock()


	func calls() -> int:
		_lock.lock()
		var n: int = _calls
		_lock.unlock()
		return n


	func frames() -> int:
		_lock.lock()
		var n: int = _frames
		_lock.unlock()
		return n


	func buffer_type() -> int:
		_lock.lock()
		var t: int = _buffer_type
		_lock.unlock()
		return t


	func off_main() -> bool:
		_lock.lock()
		var o: bool = _off_main
		_lock.unlock()
		return o


## A GDScript AudioStream whose playback only records its _mix calls.
class ProbeStream:
	extends AudioStream
	var state: ProbeState = ProbeState.new()


	func _instantiate_playback() -> AudioStreamPlayback:
		var p: ProbePlayback = ProbePlayback.new()
		p.state = state
		return p


## Records each _mix and writes nothing: a GDScript _mix cannot reach the frames its buffer
## points to. It mixes no frames, so the player ends after the first call.
class ProbePlayback:
	extends AudioStreamPlayback
	var state: ProbeState
	var _playing: bool = false


	func _start(_from_pos: float) -> void:
		_playing = true


	func _stop() -> void:
		_playing = false


	func _is_playing() -> bool:
		return _playing


	func _mix(buffer: Variant, _rate_scale: float, frames: int) -> int:
		state.record(buffer, frames)
		return 0
