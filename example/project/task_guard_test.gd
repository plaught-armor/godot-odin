extends SceneTree

# Starts an Odin coroutine from a worker task, which only the main thread may do. The library stops
# the process with its own message; example/build.sh checks for it. Reaching the end is the failure.


func _initialize() -> void:
	var b: Bag = Bag.new()
	b.misuse_task()
	print("task guard: FAIL no stop")
	quit()
