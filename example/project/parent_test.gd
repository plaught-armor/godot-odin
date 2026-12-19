extends SceneTree

# Runs Bag.misuse_odin_parent three ways. OdinChild's parent Bag is an Odin class of this library,
# and OdinPeerChild's parent PeerParent is a class of a second library, example/peer, loaded here:
# each is refused with one engine error. OdinOrphan's parent is not a class yet, as when a child
# is registered before its Odin parent: the engine refuses it with its own error. The engine never
# learns any of them, and unload has none to unregister.


func _init() -> void:
	var peer_path: String = ProjectSettings.globalize_path("res://../peer/peer.gdextension")
	var loaded: int = GDExtensionManager.load_extension(peer_path)
	if loaded != GDExtensionManager.LOAD_STATUS_OK:
		print("parent: FAIL peer load status %d" % loaded)
		quit(1)
		return
	var b: Bag = Bag.new()
	b.misuse_odin_parent("OdinChild", "Bag")
	b.misuse_odin_parent("OdinPeerChild", "PeerParent")
	b.misuse_odin_parent("OdinOrphan", "OdinLater")
	var bad: PackedStringArray = []
	for c: String in ["OdinChild", "OdinPeerChild", "OdinOrphan"]:
		if ClassDB.class_exists(c):
			bad.append(c)
	if not ClassDB.class_exists(&"PeerParent"):
		bad.append("PeerParent missing")
	print("parent: PASS" if bad.is_empty() else "parent: FAIL %s" % ", ".join(bad))
	quit(0 if bad.is_empty() else 1)
