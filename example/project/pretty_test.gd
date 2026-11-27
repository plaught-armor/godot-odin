extends SceneTree

# Hands Bag methods one value of each kind tools/godot_pretty.py shows. example/pretty_gdb.py runs
# this under gdb, prints each argument as the printers show it, and example/build.sh compares that
# with golden/pretty.txt.


func _initialize() -> void:
	var b: Bag = Bag.new()
	for v in [7, -2.5, true, null, "héllo\n\"wörld\"", &"nm", ^"/root/a:b", ^"rel/x", Vector2i(3, -4), Vector3(1, 2, 3), Color(1, 0, 0), [1, "x", [2, {"k": 3}]], {"a": 1, 2: [3]}, [[[["deep"]]]], PackedByteArray([0, 255]), PackedInt32Array([4, 5]), PackedFloat64Array([0.5]), PackedStringArray(["p", "q"]), PackedVector3Array([Vector3(1, 0, 0)])]:
		b.set(&"slot_1", v)
	b.total(PackedInt64Array([1, 2, 3]))
	b.vowels("Odin")
	b.second([10, "twenty", 30.5])
	var d: Dictionary[StringName, int] = {&"one": 1, &"two": 2}
	b.key_count(d)
	quit()
