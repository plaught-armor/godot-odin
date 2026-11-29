@tool
extends EditorPlugin

# Hot-reloads the example extension under a live Walker and a ready Wired, and checks the Walker
# keeps its state and its methods, the Wired its onready fields, and that the editor-level
# ExamplePlugin registers before and after. Reloading needs the editor, and it runs only when the
# editor is started with --reload-test after --, with --quit-after to end the run:
#   godot --headless -e --path example/project --quit-after 300 -- --reload-test
# An editor plugin rather than a -s script: with -e, a -s SceneTree replaces the one the editor
# made, which is never freed, so every such run leaks the whole tree.

# Frames to wait once the editor's first file scan is done, so the reload does not cut it short.
const SETTLE_FRAMES: int = 10
# Frames the scan may take before the run fails: --quit-after must stay above this.
const MAX_FRAMES: int = 200

var _walker: Object
var _wired: Node
var _registered: bool = false
var _frames: int = 0
var _settled: int = 0


func _ready() -> void:
	if not OS.get_cmdline_user_args().has("--reload-test"):
		set_process(false)
		return
	_registered = ClassDB.class_exists(&"ExamplePlugin")
	_walker = ClassDB.instantiate("Walker")
	_walker.speed = 3.0
	_walker.walk(Vector3(1, 0, 0), 2.0)
	_wired = ClassDB.instantiate("Wired")
	var body: Node3D = Node3D.new()
	body.name = &"Body"
	_wired.add_child(body)
	var inner: Node = ClassDB.instantiate("Ticker")
	inner.name = &"Inner"
	_wired.add_child(inner)
	add_child(_wired)


func _process(_delta: float) -> void:
	_frames += 1
	if _frames > MAX_FRAMES:
		print("reload: FAIL the first file scan took over %d frames" % MAX_FRAMES)
		_finish()
		return
	if EditorInterface.get_resource_filesystem().is_scanning():
		return
	_settled += 1
	if _settled < SETTLE_FRAMES:
		return
	print(_verdict())
	_finish()


# Reloads the extension and says whether everything survived it.
func _verdict() -> String:
	var status: int = GDExtensionManager.reload_extension("res://example.gdextension")
	var moved: float = _walker.walk(Vector3(1, 0, 0), 1.0)
	var found: int = _wired.found()
	if not _registered:
		return "reload: FAIL ExamplePlugin not registered in the editor"
	if status != GDExtensionManager.LOAD_STATUS_OK:
		return "reload: FAIL status %d" % status
	if not ClassDB.class_exists(&"ExamplePlugin"):
		return "reload: FAIL ExamplePlugin gone after the reload"
	if not is_equal_approx(_walker.speed, 3.0) or _walker.steps != 2 or not is_equal_approx(moved, 3.0):
		return "reload: FAIL speed %s, steps %d, moved %s; not 3, 2, 3" % [_walker.speed, _walker.steps, moved]
	if found != 3:
		return "reload: FAIL Wired found %d after the reload, not 3 (Body and Inner)" % found
	return "reload: PASS"


# Frees what the test made and stops; --quit-after ends the run.
func _finish() -> void:
	_wired.free()
	_walker = null
	set_process(false)
