extends SceneTree

# Hot-reloads the example extension under a live Walker and a ready Wired, and checks the Walker
# keeps its state and its methods, the Wired its onready fields, and that the editor-level
# ExamplePlugin registers before and after. Reloading needs the editor:
#   godot --headless -e --path example/project -s reload_test.gd

var _walker: Object
var _wired: Node
var _registered: bool = false


func _initialize() -> void:
	_registered = ClassDB.class_exists(&"ExamplePlugin")
	_walker = ClassDB.instantiate("Walker")
	_walker.speed = 3.0
	_walker.walk(Vector3(1, 0, 0), 2.0)
	# The root enters the tree after _initialize: the Wired gets ready before the first frame.
	_wired = ClassDB.instantiate("Wired")
	var body: Node3D = Node3D.new()
	body.name = &"Body"
	_wired.add_child(body)
	var inner: Node = ClassDB.instantiate("Ticker")
	inner.name = &"Inner"
	_wired.add_child(inner)
	root.add_child(_wired)


func _process(_delta: float) -> bool:
	var status: int = GDExtensionManager.reload_extension("res://example.gdextension")
	var moved: float = _walker.walk(Vector3(1, 0, 0), 1.0)
	var found: int = _wired.found()
	if not _registered:
		print("reload: FAIL ExamplePlugin not registered in the editor")
	elif status != GDExtensionManager.LOAD_STATUS_OK:
		print("reload: FAIL status %d" % status)
	elif not ClassDB.class_exists(&"ExamplePlugin"):
		print("reload: FAIL ExamplePlugin gone after the reload")
	elif not is_equal_approx(_walker.speed, 3.0) or _walker.steps != 2 or not is_equal_approx(moved, 3.0):
		print("reload: FAIL speed %s, steps %d, moved %s; not 3, 2, 3" % [_walker.speed, _walker.steps, moved])
	elif found != 3:
		print("reload: FAIL Wired found %d after the reload, not 3 (Body and Inner)" % found)
	else:
		print("reload: PASS")
	_wired.free()
	quit(0)
	return true
