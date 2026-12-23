extends SceneTree

# Stops the process inside an Odin method in the way the first user argument names, for
# example/build.sh to check the report the library's fatal-signal handler leaves:
#   panic     an Odin `panic`, which the library's assertion proc logs first
#   null      a write through a null pointer
#   overflow  a recursion past the end of the main thread's stack
#   co_overflow  the same recursion past the end of a coroutine's stack
#   co_script  a script's recursion past the end of a coroutine's stack, called from the coroutine
#   co_stride  a recursion that touches one word in each 200 KiB of a coroutine's stack
#   pool_overflow, thread_overflow  the same past the end of a pool thread's stack, and of a script's Thread's
#   mix_panic an Odin `panic` inside a real-time `_mix` on the audio thread, logged first too
#   group     a write through a null pointer by every call of a worker group, on many threads, microseconds apart
#   overrun   a write past the end of a heap block, which glibc stops with `abort`
#   tasks     a worker group on no threads, which an assert refuses
#   heap      a corrupted heap on a pool thread, which faults inside `malloc` with its lock held
# Three Odin libraries share the process in these, this one, then peer, then peer2, each with its
# handlers over the ones before. One of them unloads, then another stops the process:
#   peer_under    peer unloads from between the others, and peer2 stops
#   peer_both     peer unloads, then peer2, and this one stops
#   peer_reload   peer reloads under peer2, which then unloads, and peer stops
#   peer_foreign  a handler of another kind lies over peer2's when that unloads, so its code stays and
#                 it cannot load again, and peer stops
# In peer_heap none unloads, and peer breaks the heap on a pool thread as `heap` does.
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
		"co_script":
			print(WalkMath.co_call(_deep_script().new().down.bind(1000)))
		"co_stride":
			print(b.misuse_co_stride(1 << 20))
		"pool_overflow":
			WorkerThreadPool.wait_for_task_completion(WorkerThreadPool.add_task(b.misuse_overflow.bind(1 << 20)))
		"thread_overflow":
			var thread: Thread = Thread.new()
			thread.start(b.misuse_overflow.bind(1 << 20))
			thread.wait_to_finish()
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
		"peer_heap":
			_peers()
			var peer: RefCounted = ClassDB.instantiate("PeerParent")
			var task: int = WorkerThreadPool.add_task(Callable(peer, "misuse_heap"))
			WorkerThreadPool.wait_for_task_completion(task)
		"peer_under":
			_peers()
			_unload("peer")
			_peer_call("PeerParent2", "misuse_null")
		"peer_both":
			_peers()
			_unload("peer")
			_unload("peer2")
			b.misuse_null(0)
		"peer_reload":
			_peers()
			_unload("peer")
			_load("peer")
			_unload("peer2")
			_peer_call("PeerParent", "misuse_null")
		"peer_foreign":
			_peers()
			_peer_call("PeerParent", "take_signal")
			_unload("peer2", true)
			_load("peer2", GDExtensionManager.LOAD_STATUS_FAILED)
			_peer_call("PeerParent", "misuse_null")
		_:
			print("crash: FAIL unknown mode '%s'" % mode)
			quit(1)
			return
	print("crash %s: FAIL no stop" % mode)
	quit(1)


# A script whose `down` keeps 1000 locals, about 24 KiB of stack a level, so that it fills a
# coroutine's stack before the engine's limit of 1024 script calls ends it.
func _deep_script() -> GDScript:
	var lines: PackedStringArray = ["extends RefCounted", "func down(n: int) -> int:"]
	for i: int in 1000:
		lines.append("\tvar v%d: int = n" % i)
	lines.append("\treturn 0 if n == 0 else v999 + down(n - 1)")
	var script: GDScript = GDScript.new()
	script.source_code = "\n".join(lines)
	script.reload()
	return script


func _peers() -> void:
	_load("peer")
	_load("peer2")


func _peer_path(peer: String) -> String:
	return ProjectSettings.globalize_path("res://../peer/%s.gdextension" % peer)


func _load(peer: String, expected: int = GDExtensionManager.LOAD_STATUS_OK) -> void:
	var status: int = GDExtensionManager.load_extension(_peer_path(peer))
	if status != expected or not _mapped(peer):
		print("crash: FAIL %s load status %d" % [peer, status])


# Unloads `peer` and checks that its code is gone from the process, or still there when it `stays`.
func _unload(peer: String, stays: bool = false) -> void:
	var status: int = GDExtensionManager.unload_extension(_peer_path(peer))
	if status != GDExtensionManager.LOAD_STATUS_OK or _mapped(peer) != stays:
		print("crash: FAIL %s unload status %d, mapped %s" % [peer, status, _mapped(peer)])


func _mapped(peer: String) -> bool:
	var maps: Array = []
	OS.execute("cat", ["/proc/%d/maps" % OS.get_process_id()], maps)
	return "/lib%s.linux." % peer in str(maps[0])


func _peer_call(cls: String, method: String) -> void:
	var peer: RefCounted = ClassDB.instantiate(cls)
	peer.call(method)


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
