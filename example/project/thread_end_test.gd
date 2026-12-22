extends SceneTree
# Threads that call the library and end give back what it keeps for each: the alternate signal
# stack, the temp memory, the text conversions and the record. After a first batch has filled what
# the process keeps for good, a larger one must leave the process's writable memory as it was.
#
#   godot --headless --path project -s thread_end_test.gd

const WARM: int = 200
const THREADS: int = 4000
# The smallest leak, the record alone, is about 1000 KiB for 4000 threads. With none the size does not
# move at all.
const LIMIT_KIB: int = 512


func _initialize() -> void:
	var b: Bag = Bag.new()
	if not _run(b, WARM):
		return
	var before: int = _writable_kib()
	if not _run(b, THREADS):
		return
	var grown: int = _writable_kib() - before
	if before <= 0 or grown > LIMIT_KIB:
		print("thread end: FAIL %d threads left %d KiB over %d KiB" % [THREADS, grown, before])
		quit(1)
		return
	print("thread end: PASS")
	quit(0)


# Runs `count` threads one after the other, each of which fills every part of its record.
func _run(b: Bag, count: int) -> bool:
	var node: Node = Node.new()
	for i: int in count:
		var thread: Thread = Thread.new()
		thread.start(_calls.bind(b, node))
		if thread.wait_to_finish() == 0:
			print("thread end: FAIL wrong answer from thread %d" % i)
			node.free()
			quit(1)
			return false
	node.free()
	return true


# Takes temp memory, then a String for the length of the call, then opens a text conversion. 0 when
# an answer is wrong.
func _calls(b: Bag, node: Node) -> int:
	if not b.parallel_visits(8, 8) or b.describe(node, 1) != 21:
		return 0
	return b.multibyte("añb", &"añb", PackedByteArray([97]), "ISO-8859-1").size()


# The process's writable private memory in KiB, 0 when the kernel does not say. VmSize would hide a small
# leak: it counts the 64 MiB that glibc reserves for each heap a thread allocates from.
func _writable_kib() -> int:
	var file: FileAccess = FileAccess.open("/proc/self/status", FileAccess.READ)
	while file != null and not file.eof_reached():
		var line: String = file.get_line()
		if line.begins_with("VmData:"):
			return line.trim_prefix("VmData:").trim_suffix("kB").strip_edges().to_int()
	return 0
