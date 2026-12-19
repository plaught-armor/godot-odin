@tool
extends EditorPlugin

# Hot-reloads the example extension RELOADS times in a row under a live Walker and a ready Wired,
# and checks after the last one that the Walker keeps its state and its methods, the Wired its
# onready fields, and that the editor-level ExamplePlugin registers before and after. A ToneStream
# plays through the reloads (headless runs the Dummy audio driver, whose thread keeps mixing): the
# unload holds the audio server's lock, so no mix runs into the library while it goes, and after
# the last reload the new library's playback must still be playing and mixing off main. Reloading
# needs the editor, and it runs only when the editor is started with --reload-test after --, with
# --quit-after to end the run:
#   godot --headless -e --path example/project --quit-after 300 -- --reload-test
# Without --reload-test it reads AbstractShape's icon back once the first file scan is done: the
# icon the example.gdextension file's [icons] section names, as GDScript's `@icon` names one. Only
# engines whose EditorInterface has get_class_icon can read it back.
# An editor plugin rather than a -s script: with -e, a -s SceneTree replaces the one the editor
# made, which is never freed, so every such run leaks the whole tree.

# Frames to wait once the editor's first file scan is done, so the reload does not cut it short.
const SETTLE_FRAMES: int = 10
# Reloads in a row, one a frame. More than one: the library uses initial-exec TLS, so each load
# takes a block of glibc's static TLS surplus, and a reload that did not give the last one back
# would run out. One a frame: the engine removes ExamplePlugin from the editor at once on an unload
# but adds it back deferred, so a second reload in the same frame would find none to remove.
const RELOADS: int = 3
# Frames the scan may take before the run fails: --quit-after must stay above this.
const MAX_FRAMES: int = 200
# Frames to wait after the last reload for the new library's mix to run twice. The Dummy driver
# mixes about every 93 ms.
const AUDIO_FRAMES: int = 60
const ICON_CLASS: StringName = &"AbstractShape"
const ICON_PATH: String = "res://icons/abstract_shape.svg"

var _walker: Object
var _wired: Node
var _registered: bool = false
var _frames: int = 0
var _settled: int = 0
var _reload: bool = false
var _reloads: int = 0
var _player: AudioStreamPlayer
var _audio_wait: int = 0


func _ready() -> void:
	_reload = OS.get_cmdline_user_args().has("--reload-test")
	if not _reload:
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
	_player = AudioStreamPlayer.new()
	_player.stream = ClassDB.instantiate("ToneStream")
	add_child(_player)
	_player.play()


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
	if not _reload:
		print(_icon_verdict())
		set_process(false)
		return
	if _reloads < RELOADS:
		_reloads += 1
		var status: int = GDExtensionManager.reload_extension("res://example.gdextension")
		if status != GDExtensionManager.LOAD_STATUS_OK:
			print("reload: FAIL status %d on reload %d of %d" % [status, _reloads, RELOADS])
			_finish()
		return
	if _mixes() < 2 and _audio_wait < AUDIO_FRAMES:
		_audio_wait += 1
		return
	print(_verdict())
	_finish()


# Whether the editor shows AbstractShape with the icon [icons] gives it.
func _icon_verdict() -> String:
	if not EditorInterface.has_method(&"get_class_icon"):
		return "icon: SKIP no EditorInterface.get_class_icon"
	var icon: Texture2D = EditorInterface.call(&"get_class_icon", ICON_CLASS)
	if icon == null or icon.resource_path != ICON_PATH:
		return "icon: FAIL %s shows %s, not %s" % [
			ICON_CLASS,
			icon.resource_path if icon != null else "no icon",
			ICON_PATH,
		]
	return "icon: PASS"


# Says whether everything survived the reloads.
func _verdict() -> String:
	var moved: float = _walker.walk(Vector3(1, 0, 0), 1.0)
	var found: int = _wired.found()
	if not _registered:
		return "reload: FAIL ExamplePlugin not registered in the editor"
	if not ClassDB.class_exists(&"ExamplePlugin"):
		return "reload: FAIL ExamplePlugin gone after the reload"
	if (
		not is_equal_approx(_walker.speed, 3.0)
		or _walker.steps != 2 or not is_equal_approx(moved, 3.0)
	):
		return "reload: FAIL speed %s, steps %d, moved %s; not 3, 2, 3" % [
			_walker.speed,
			_walker.steps,
			moved,
		]
	if found != 3:
		return "reload: FAIL Wired found %d after the reload, not 3 (Body and Inner)" % found
	if not _player.playing:
		return "reload: FAIL the tone stopped across the reloads"
	if _mixes() < 2 or not ClassDB.class_call_static(&"AudioCheck", &"mix_off_main"):
		return "reload: FAIL the new library mixed %d times after the reloads, off main %s" % [
			_mixes(),
			ClassDB.class_call_static(&"AudioCheck", &"mix_off_main"),
		]
	return "reload: PASS"


# How many times the loaded library's mix ran: its counts start again at each load.
func _mixes() -> int:
	return ClassDB.class_call_static(&"AudioCheck", &"mixes")


# Frees what the test made and stops; --quit-after ends the run.
func _finish() -> void:
	_wired.free()
	_player.free()
	_walker = null
	set_process(false)
