extends SceneTree

# Runs Bag.misuse_odin_parent, which registers OdinChild with Bag, an Odin class, as its parent.
# The registration is refused with one engine error, and the engine never learns the class.


func _init() -> void:
	var b: Bag = Bag.new()
	b.misuse_odin_parent()
	var ok: bool = not ClassDB.class_exists(&"OdinChild") and ClassDB.class_exists(&"Bag")
	print("parent: PASS" if ok else "parent: FAIL OdinChild registered")
	quit(0 if ok else 1)
