@tool
extends SceneTree
# A library that loads into a .NET build, told by its class CSharpScript, which example/peer registers
# here when PEER_CSHARP is set. In the editor the library, peer2, leaves the fatal signals alone, so it
# reloads under a handler of another kind, and still shows the report a game left. In a game it reports.
# Ends with a fault in peer2, for example/build.sh to look for the report.
#
#   PEER_CSHARP=1 godot --headless [--editor] --path project -s csharp_editor_test.gd

const REPORT: String = "res://.godot/odin_crash.libpeer2.linux.x86_64.so.log"


func _initialize() -> void:
	_load("peer")
	if not ClassDB.class_exists("CSharpScript"):
		print("csharp: FAIL no class CSharpScript")
	_load("peer2")
	if Engine.is_editor_hint():
		var peer: RefCounted = ClassDB.instantiate("PeerParent")
		peer.call("take_signal")
		peer = null
		var status: int = GDExtensionManager.unload_extension(_path("peer2"))
		if status != GDExtensionManager.LOAD_STATUS_OK:
			print("csharp: FAIL peer2 unload status %d" % status)
		_load("peer2")
		var file: FileAccess = FileAccess.open(REPORT, FileAccess.WRITE)
		file.store_string("csharp_editor_test report")
		file.close()
		for i: int in 200:
			await process_frame
		if FileAccess.file_exists(REPORT):
			print("csharp: FAIL the editor did not take the report")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(REPORT + ".shown"))
	print("csharp: fault")
	var last: RefCounted = ClassDB.instantiate("PeerParent2")
	last.call("misuse_null")
	print("csharp: FAIL no stop")
	quit(1)


func _path(peer: String) -> String:
	return ProjectSettings.globalize_path("res://../peer/%s.gdextension" % peer)


func _load(peer: String) -> void:
	var status: int = GDExtensionManager.load_extension(_path(peer))
	if status != GDExtensionManager.LOAD_STATUS_OK:
		print("csharp: FAIL %s load status %d" % [peer, status])
