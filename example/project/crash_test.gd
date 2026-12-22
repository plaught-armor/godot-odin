extends SceneTree

# Stops the process inside an Odin method in the way the first user argument names, for
# example/build.sh to check the report the library's fatal-signal handler leaves:
#   panic     an Odin `panic`, which the library's assertion proc logs first
#   null      a write through a null pointer
#   overflow  a recursion past the end of the main thread's stack
#   co_overflow  the same recursion past the end of a coroutine's stack
#   mix_panic an Odin `panic` inside a real-time `_mix` on the audio thread, logged first too
#   group     a write through a null pointer by every call of a worker group, on many threads, microseconds apart
#   overrun   a write past the end of a heap block, which glibc stops with `abort`
#   tasks     a worker group on no threads, which an assert refuses
#   heap      a corrupted heap on a pool thread, which faults inside `malloc` with its lock held
# Reaching the end is the failure.


func _initialize() -> void:
	var b: Bag = Bag.new()
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var mode: String = args[0] if args.size() > 0 else ""
	match mode:
		"panic":
			b.misuse_panic("crash_test panic")
		"null":
			b.misuse_null(0)
		"overflow":
			print(b.misuse_overflow(1 << 20))
		"co_overflow":
			print(b.misuse_co_overflow(1 << 20))
		"mix_panic":
			_mix_panic()
			return
		"group":
			# The threads meet at one moment, then fault 20 microseconds apart: some fault while the
			# first one's report is written.
			var start: int = Time.get_ticks_usec() + 20000
			var each: Callable = func(i: int) -> void:
				while Time.get_ticks_usec() < start + i * 20:
					pass
				b.misuse_null(0)
			WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(each, 64))
		"overrun":
			b.misuse_overrun()
		"tasks":
			b.misuse_tasks()
		"heap":
			WorkerThreadPool.wait_for_task_completion(WorkerThreadPool.add_task(b.misuse_heap))
		_:
			print("crash: FAIL unknown mode '%s'" % mode)
			quit(1)
			return
	print("crash %s: FAIL no stop" % mode)
	quit(1)


# Plays a tone and asks its mix to panic. The player plays only once the root is in the tree.
func _mix_panic() -> void:
	await process_frame
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = ToneStream.new()
	root.add_child(player)
	player.play()
	var pb: TonePlayback = player.get_stream_playback() as TonePlayback
	if pb == null:
		print("crash mix_panic: FAIL no TonePlayback")
		quit(1)
		return
	pb.push(TonePlayback.PANIC, 0.0)
	await create_timer(5.0).timeout
	print("crash mix_panic: FAIL no stop")
	quit(1)
