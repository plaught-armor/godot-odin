@tool
extends EditorPlugin

# Rebuilds the Odin extension when a .odin file under the watched directory changes, then reloads
# the extension, so live instances pick up the new code without restarting the editor. The build
# runs on a worker thread; its output goes to the Output panel. Set under Project Settings, Godot Odin:
#   godot_odin/watch_dir  the Odin sources, relative to the project directory or absolute
#   godot_odin/command    the build command, run by the shell in the project directory
#   godot_odin/extension  the .gdextension file to load or reload after a good build; empty loads none
# The extension must set `reloadable = true`.
#
# In a project with the default settings, no src/ directory and no .gdextension, the plugin copies a starter extension
# from template/ into src/ and builds it. It writes extension.gdextension only after that build
# succeeds, so the editor never meets a .gdextension whose library is missing. When that build failed
# (no Odin on PATH, for example), the next start of the editor finds the starter without its
# .gdextension and builds it again.

const WATCH_DIR: String = "godot_odin/watch_dir"
const COMMAND: String = "godot_odin/command"
const EXTENSION: String = "godot_odin/extension"
const DEFAULT_WATCH_DIR: String = "src"
const DEFAULT_COMMAND: String = "odin build src -build-mode:shared -collection:wire=addons/godot_odin/wire -collection:res=. -out:bin/libextension.linux.x86_64.so"
# Where the starter extension's .gdextension goes, and the default for EXTENSION.
const STARTER_EXTENSION: String = "res://extension.gdextension"
const TEMPLATE: String = "res://addons/godot_odin/template/"
# Seconds between scans of the watched directory.
const POLL_SECONDS: float = 1.0

var _timer: Timer
var _thread: Thread
# Newest modification time (Unix seconds) among the watched .odin files at the last scan.
var _stamp: int = 0
# A change arrived while a build ran: build again once it ends.
var _dirty: bool = false
# Ticks (ms) when the running build started.
var _started: int = 0
# The starter is in the watched directory and its .gdextension is not written yet.
var _scaffolding: bool = false


func _enter_tree() -> void:
	_add_setting(WATCH_DIR, DEFAULT_WATCH_DIR)
	_add_setting(COMMAND, DEFAULT_COMMAND)
	_add_setting(EXTENSION, STARTER_EXTENSION)
	if _unconfigured() and not _has_extension("res://"):
		if DirAccess.dir_exists_absolute(_watch_root()):
			_scaffolding = _is_starter(_watch_root())
		else:
			_scaffold()
	_stamp = _newest(_watch_root())
	_timer = Timer.new()
	_timer.wait_time = POLL_SECONDS
	_timer.timeout.connect(_poll)
	add_child(_timer)
	_timer.start()
	if _scaffolding:
		_start_build()


func _exit_tree() -> void:
	_timer.queue_free()
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


func _add_setting(name: String, default: String) -> void:
	if not ProjectSettings.has_setting(name):
		ProjectSettings.set_setting(name, default)
	ProjectSettings.set_initial_value(name, default)
	ProjectSettings.add_property_info({"name": name, "type": TYPE_STRING})


# True while every setting holds its default, which the starter's paths assume. A project that
# set its own never gets the starter.
func _unconfigured() -> bool:
	return ProjectSettings.get_setting(WATCH_DIR) == DEFAULT_WATCH_DIR \
		and ProjectSettings.get_setting(COMMAND) == DEFAULT_COMMAND \
		and ProjectSettings.get_setting(EXTENSION) == STARTER_EXTENSION


# Copies the starter sources into the watched directory and makes the library's folder. The
# .gdextension waits for the first good build (see _built).
func _scaffold() -> void:
	var root: String = _watch_root()
	var err: Error = DirAccess.make_dir_recursive_absolute(root)
	if err == OK:
		err = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://bin"))
	if err == OK:
		err = DirAccess.copy_absolute(TEMPLATE + "src/extension.odin", root.path_join("extension.odin"))
	if err != OK:
		push_error("godot_odin: writing the starter extension into %s failed: %s" % [root, error_string(err)])
		return
	print("godot_odin: wrote a starter extension to %s" % root)
	_scaffolding = true


# True if `root` holds the starter, edited or not: its file, with the entry point that the
# starter's .gdextension names.
func _is_starter(root: String) -> bool:
	var path: String = root.path_join("extension.odin")
	return FileAccess.file_exists(path) and FileAccess.get_file_as_string(path).contains("\"extension_init\"")


func _watch_root() -> String:
	var dir: String = ProjectSettings.get_setting(WATCH_DIR)
	if dir.is_absolute_path():
		return dir
	return ProjectSettings.globalize_path("res://").path_join(dir).simplify_path()


func _poll() -> void:
	var newest: int = _newest(_watch_root())
	if newest <= _stamp:
		return
	_stamp = newest
	if _thread != null:
		_dirty = true
		return
	_start_build()


func _start_build() -> void:
	var command: String = ProjectSettings.get_setting(COMMAND)
	var dir: String = ProjectSettings.globalize_path("res://")
	print("godot_odin: building")
	_started = Time.get_ticks_msec()
	_thread = Thread.new()
	_thread.start(_compile.bind(command, dir))


# Runs on the worker thread: `command` through the shell in `dir`, then hands the exit code and
# the combined output to the main thread.
func _compile(command: String, dir: String) -> void:
	var output: Array = []
	var code: int
	if OS.get_name() == "Windows":
		code = OS.execute("cmd.exe", ["/c", "cd /d \"%s\" && %s" % [dir, command]], output, true)
	else:
		var quoted: String = "'%s'" % dir.replace("'", "'\\''")
		code = OS.execute("sh", ["-c", "cd %s && %s" % [quoted, command]], output, true)
	_built.call_deferred(code, "".join(output))


func _built(code: int, output: String) -> void:
	_thread.wait_to_finish()
	_thread = null
	var ms: int = Time.get_ticks_msec() - _started
	if not output.strip_edges().is_empty():
		print(output.strip_edges())
	if code != 0:
		push_error("godot_odin: build failed (exit %d) after %d ms" % [code, ms])
	else:
		print("godot_odin: built in %d ms" % ms)
		if _scaffolding:
			_finish_scaffold()
		else:
			_reload()
	if _dirty:
		_dirty = false
		_start_build()


# The starter's first build succeeded: write the .gdextension that points at its library, then
# rescan. The scan loads it and adds it to .godot/extension_list.cfg, which the game reads at
# startup; GDExtensionManager.load_extension alone would leave the list out.
func _finish_scaffold() -> void:
	_scaffolding = false
	if FileAccess.file_exists(STARTER_EXTENSION):
		_reload()
		return
	var err: Error = DirAccess.copy_absolute(TEMPLATE + "extension.gdextension", ProjectSettings.globalize_path(STARTER_EXTENSION))
	if err != OK:
		push_error("godot_odin: writing %s failed: %s" % [STARTER_EXTENSION, error_string(err)])
		return
	GDExtensionManager.extension_loaded.connect(_starter_loaded, CONNECT_ONE_SHOT)
	EditorInterface.get_resource_filesystem().scan()


func _starter_loaded(_extension: GDExtension) -> void:
	print("godot_odin: loaded %s" % STARTER_EXTENSION)


# Loads the extension after its first good build, and reloads it after every later one.
func _reload() -> void:
	var extension: String = ProjectSettings.get_setting(EXTENSION)
	if extension.is_empty():
		return
	if not FileAccess.file_exists(extension):
		push_error("godot_odin: %s does not exist; set godot_odin/extension to the extension's .gdextension" % extension)
		return
	var verb: String = "reloaded"
	var status: GDExtensionManager.LoadStatus
	if GDExtensionManager.is_extension_loaded(extension):
		status = GDExtensionManager.reload_extension(extension)
	else:
		verb = "loaded"
		status = GDExtensionManager.load_extension(extension)
	if status != GDExtensionManager.LOAD_STATUS_OK:
		push_error("godot_odin: loading %s failed (status %d)" % [extension, status])
	else:
		print("godot_odin: %s %s" % [verb, extension])


# True if a .gdextension file lies under `dir`, searched recursively, skipping addons/ and hidden
# folders: a project set up by hand has one, and never gets the starter.
func _has_extension(dir: String) -> bool:
	var access: DirAccess = DirAccess.open(dir)
	if access == null:
		return false
	for file: String in access.get_files():
		if file.get_extension() == "gdextension":
			return true
	for sub: String in access.get_directories():
		if not sub.begins_with(".") and sub != "addons" and _has_extension(dir.path_join(sub)):
			return true
	return false


# Newest modification time among the .odin files under `dir`, searched recursively; 0 for none.
func _newest(dir: String) -> int:
	var access: DirAccess = DirAccess.open(dir)
	if access == null:
		return 0
	var newest: int = 0
	for file: String in access.get_files():
		if file.get_extension() == "odin":
			newest = maxi(newest, FileAccess.get_modified_time(dir.path_join(file)))
	for sub: String in access.get_directories():
		if not sub.begins_with("."):
			newest = maxi(newest, _newest(dir.path_join(sub)))
	return newest
