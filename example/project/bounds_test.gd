extends SceneTree

# Reads past the end of an Odin array, in a proc with a context, or with "-- contextless" in a
# "contextless" one. A debug build of the library stops the process on the bounds check;
# example/build.sh checks the report it leaves. Reaching the end is the failure.


func _initialize() -> void:
	var b: Bag = Bag.new()
	if OS.get_cmdline_user_args().has("contextless"):
		print(b.misuse_bounds_contextless(7))
	else:
		print(b.misuse_bounds(7))
	print("bounds: FAIL no stop")
	quit()
