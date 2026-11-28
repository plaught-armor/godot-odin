extends SceneTree

# Bag.server_skeleton_mismatches on a real renderer, which keeps a bare 3D or 2D skeleton's bone
# transforms as the headless one does not. example/build.sh runs it once per rendering method when
# a display is there.


func _initialize() -> void:
	var b: Bag = Bag.new()
	var bad: int = b.server_skeleton_mismatches()
	if bad != 0:
		print("FAIL: the bulk server skeleton procs got %d bones wrong" % bad)
	print("skeleton render: ", "PASS" if bad == 0 else "FAIL")
	quit()
