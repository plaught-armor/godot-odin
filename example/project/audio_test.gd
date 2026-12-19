extends SceneTree

# Plays a ToneStream (godot/audio.odin's real-time scope) through the Dummy audio driver and
# checks the rules hold on the audio thread: the mix runs off main, a ToneGain bus effect
# processes off main and its instances are freed, 8192 sequence numbers pushed from a worker
# arrive in order through an Spsc_Ring, the last reference of an object dropped inside the mix
# frees it on the mix thread, and an allocation, an error and a temp overflow inside the mix are
# refused and counted without a log line. AudioCheck.report then logs one error per kind that
# grew: the count seen here must match. Run with --audio-driver Dummy.

const WAIT_CAP: float = 5.0
const SEQS: int = 8192


class ErrorCounter:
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
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace],
	) -> void:
		if error_type != ERROR_TYPE_ERROR:
			return
		_lock.lock()
		_count += 1
		_lock.unlock()


	func count() -> int:
		_lock.lock()
		var n: int = _count
		_lock.unlock()
		return n


func _initialize() -> void:
	_run()


# Waits until check returns true, polling each frame, for at most WAIT_CAP seconds.
func _until(check: Callable) -> bool:
	var start: int = Time.get_ticks_msec()
	while not check.call():
		if Time.get_ticks_msec() - start > int(WAIT_CAP * 1000.0):
			return false
		await process_frame
	return true


func _fail(what: String) -> void:
	print("audio: FAIL " + what)
	quit(1)


func _run() -> void:
	# The root enters the tree after _initialize returns; a player plays only inside it.
	await process_frame
	var counter: ErrorCounter = ErrorCounter.new()
	OS.add_logger(counter)
	var verdict: String = await _check(counter)
	OS.remove_logger(counter)
	if not verdict.is_empty():
		_fail(verdict)
		return
	print("audio: PASS")
	quit()


func _check(counter: ErrorCounter) -> String:
	if AudioCheck.counts() != "0 0 0 0 0 0 0 0":
		return "counts before play " + AudioCheck.counts()
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = ToneStream.new()
	root.add_child(player)
	player.play()
	var pb: TonePlayback = player.get_stream_playback() as TonePlayback
	if pb == null:
		return "no TonePlayback"
	if not await _until(
		func() -> bool:
			return AudioCheck.mixes() >= 4,
	):
		return "mix never ran"
	if not AudioCheck.mix_off_main():
		return "mix ran on main"
	if pb.mixed_frames() <= 0:
		return "no frames mixed"

	var gain: ToneGain = ToneGain.new()
	gain.gain = 0.5
	AudioServer.add_bus_effect(0, gain)
	if not await _until(
		func() -> bool:
			return AudioCheck.gain_frames() > 0,
	):
		return "gain never processed"
	if not AudioCheck.gain_off_main() or AudioCheck.gain_made() < 1:
		return "gain processed on main or never instanced"
	AudioServer.remove_bus_effect(0, 0)
	gain = null
	if not await _until(
		func() -> bool:
			return AudioCheck.gain_alive() == 0,
	):
		return "gain instances alive %d" % AudioCheck.gain_alive()

	var task: int = WorkerThreadPool.add_task(pb.pump.bind(SEQS))
	WorkerThreadPool.wait_for_task_completion(task)
	if not await _until(
		func() -> bool:
			return pb.seq_last() == SEQS,
	):
		return "seq_last %d" % pb.seq_last()
	if pb.seq_errors() != 0 or pb.seq_misuse() != 0:
		return "seq errors %d misuse %d" % [pb.seq_errors(), pb.seq_misuse()]

	if not pb.holds():
		return "playback holds nothing"
	pb.push(TonePlayback.DROP_HELD, 0.0)
	if not await _until(
		func() -> bool:
			return AudioCheck.held_frees_on_mix() == 1,
	):
		return "held freed %d, on mix %d" % [
			AudioCheck.held_frees(),
			AudioCheck.held_frees_on_mix(),
		]

	pb.push(TonePlayback.ALLOCATE, 0.0)
	pb.push(TonePlayback.ERROR, 0.0)
	pb.push(TonePlayback.OVERFLOW, 0.0)
	pb.push(TonePlayback.OVER_RETURN, 0.0)
	if not await _until(
		func() -> bool:
			return AudioCheck.counts() == "1 0 1 1 0 0 0 1",
	):
		return "counts after refusals " + AudioCheck.counts()
	if counter.count() != 0:
		return "%d errors logged inside the mix" % counter.count()
	if AudioCheck.ring_selftest() != "PASS":
		return "ring " + AudioCheck.ring_selftest()
	if AudioCheck.counts() != "1 0 1 1 0 1 0 1":
		return "counts after ring selftest " + AudioCheck.counts()
	# Allocations, temp overflows, errors, ring drops and mix clamps grew: one log line each.
	AudioCheck.report()
	if counter.count() != 5:
		return "report logged %d errors, want 5" % counter.count()

	var frees: int = AudioCheck.playback_frees()
	pb = null
	player.free()
	if not await _until(
		func() -> bool:
			return AudioCheck.playback_frees() > frees,
	):
		return "playback never freed"
	return ""
