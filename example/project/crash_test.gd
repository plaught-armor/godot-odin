extends SceneTree

# Stops the process inside an Odin method in the way the first user argument names, for
# example/build.sh to check the report the library's fatal-signal handler leaves:
#   panic     an Odin `panic`, which the library's assertion proc logs first
#   null      a write through a null pointer
#   overflow  a recursion past the end of the main thread's stack
#   co_overflow  the same recursion past the end of a coroutine's stack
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
		_:
			print("crash: FAIL unknown mode '%s'" % mode)
			quit(1)
			return
	print("crash %s: FAIL no stop" % mode)
	quit(1)
