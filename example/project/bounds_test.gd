extends SceneTree

# Reads past the end of an Odin array. A debug build of the library stops the process on the bounds
# check; example/build.sh checks the report it leaves. Reaching the end is the failure.


func _initialize() -> void:
	var b: Bag = Bag.new()
	print(b.misuse_bounds(7))
	print("bounds: FAIL no stop")
	quit()
