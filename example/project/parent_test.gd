extends SceneTree

# Runs Bag.misuse_odin_parent five ways. OdinChild's parent Bag is an Odin class of this library,
# and OdinPeerChild's parent PeerParent is a class of a second library, example/peer, loaded here
# with a third, the same source built as PeerParent2:
# each is refused with one engine error. OdinOrphan's parent is not a class yet, as when a child
# is registered before its Odin parent: the engine refuses it with its own error. The engine never
# learns any of them, and unload has none to unregister. OdinFirst extends Node and registers, so
# OdinSecond, which carries the same struct, is refused with an engine error naming both, and
# OdinFirst stays.


func _init() -> void:
	# Two Odin libraries loaded after start, three in all: none may need static TLS.
	for file: String in ["peer.gdextension", "peer2.gdextension"]:
		var path: String = ProjectSettings.globalize_path("res://../peer/" + file)
		var loaded: int = GDExtensionManager.load_extension(path)
		if loaded != GDExtensionManager.LOAD_STATUS_OK:
			print("parent: FAIL %s load status %d" % [file, loaded])
			quit(1)
			return
	var b: Bag = Bag.new()
	b.misuse_odin_parent("OdinChild", "Bag")
	b.misuse_odin_parent("OdinPeerChild", "PeerParent")
	b.misuse_odin_parent("OdinOrphan", "OdinLater")
	b.misuse_odin_parent("OdinFirst", "Node")
	b.misuse_odin_parent("OdinSecond", "Node")
	var bad: PackedStringArray = []
	for c: String in ["OdinChild", "OdinPeerChild", "OdinOrphan", "OdinSecond"]:
		if ClassDB.class_exists(c):
			bad.append(c)
	for c: String in ["PeerParent", "PeerParent2", "OdinFirst"]:
		if not ClassDB.class_exists(c):
			bad.append(c + " missing")
	print("parent: PASS" if bad.is_empty() else "parent: FAIL %s" % ", ".join(bad))
	quit(0 if bad.is_empty() else 1)
