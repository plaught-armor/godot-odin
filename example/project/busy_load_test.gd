extends SceneTree
# A library that loads while other threads allocate and free without a pause, as an editor's do when it
# scans the project. Its layout checks read the process's memory count, and must not take the other
# threads' bytes for a leak of their own, which would stop the process.
#
#   godot --headless --path project -s busy_load_test.gd

const THREADS: int = 3

var _stop: bool = false


func _initialize() -> void:
	var threads: Array[Thread] = []
	for i: int in THREADS:
		var thread: Thread = Thread.new()
		thread.start(_churn.bind(i))
		threads.append(thread)
	OS.delay_msec(100)
	var path: String = ProjectSettings.globalize_path("res://../peer/peer.gdextension")
	var status: int = GDExtensionManager.load_extension(path)
	_stop = true
	for thread: Thread in threads:
		thread.wait_to_finish()
	if status == GDExtensionManager.LOAD_STATUS_OK:
		print("busy load: PASS")
	else:
		print("busy load: FAIL load status %d" % status)
	quit()


# Keeps 64 blocks of changing sizes, so the count is almost never the same twice.
func _churn(id: int) -> void:
	var kept: Array[PackedByteArray] = []
	kept.resize(64)
	var step: int = id
	while not _stop:
		step += 1
		var bytes: PackedByteArray = PackedByteArray()
		bytes.resize(16 + (step * 7919) % 4001)
		kept[step % 64] = bytes
