extends SceneTree

# Bag.compute_check's compute shader round trip, on a local RenderingDevice. example/build.sh runs
# it once per rendering method when a display is there. Compatibility has no RenderingDevice, so
# there it prints SKIP.


func _initialize() -> void:
	var rd: RenderingDevice = RenderingServer.create_local_rendering_device()
	if rd == null:
		print("compute render: SKIP no RenderingDevice (gl_compatibility)")
		quit()
		return
	var b: Bag = Bag.new()
	var verdict: String = b.compute_check(rd)
	rd.free()
	print("compute render: ", verdict)
	quit(0 if verdict == "PASS" else 1)
