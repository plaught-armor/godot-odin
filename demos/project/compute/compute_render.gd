extends SceneTree
## The compute particles check with a window, where the renderer has a RenderingDevice:
## demos/build.sh runs it under each rendering method when a display is there.
##   godot --path demos/project --rendering-method forward_plus -s compute/compute_render.gd

const SEED: int = 20261111


func _initialize() -> void:
	quit(1 if ComputeCheck.run(SEED) > 0 else 0)
