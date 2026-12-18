class_name SaveloadCheck
extends RefCounted
## The save and load check: SaveloadOdin's columns saved and loaded through godot/saveload.odin,
## against the same data saved from GDScript with store_var, as an Array of Dictionaries (A) and
## as a Dictionary of Packed arrays (B). Each loaded copy must match its source bit for bit, and A
## and B, read back into columns, must match Odin's. Prints each file's size and each side's best
## save and load time.

const COUNT: int = 100000
## Each save and load runs this many times, and the time printed is the best.
const ROUNDS: int = 3
const ODIN_PATH: String = "user://saveload_demo.save"
const A_PATH: String = "user://saveload_demo_a.var"
const B_PATH: String = "user://saveload_demo_b.var"


## Returns how many checks failed, each printed as FAIL.
static func run(seed: int) -> int:
	var failures: int = 0
	var odin: SaveloadOdin = SaveloadOdin.new()
	odin.setup(COUNT, seed)
	var source: Dictionary = _columns(odin)
	var want: PackedByteArray = var_to_bytes(source)
	var a: Dictionary = _rows(source)
	var a_bytes: PackedByteArray = var_to_bytes(a)
	var back: SaveloadOdin = SaveloadOdin.new()
	var best: Array[int] = [1 << 62, 1 << 62, 1 << 62, 1 << 62, 1 << 62, 1 << 62]
	var loaded_a: Variant = null
	var loaded_b: Variant = null
	for r: int in ROUNDS:
		var at: int = Time.get_ticks_usec()
		if not odin.save(ODIN_PATH):
			print("FAIL: saveload: the Odin save failed")
			return failures + 1
		best[0] = mini(best[0], Time.get_ticks_usec() - at)
		at = Time.get_ticks_usec()
		if not back.load(ODIN_PATH):
			print("FAIL: saveload: the Odin load failed")
			return failures + 1
		best[1] = mini(best[1], Time.get_ticks_usec() - at)
		at = Time.get_ticks_usec()
		_store(A_PATH, a)
		best[2] = mini(best[2], Time.get_ticks_usec() - at)
		at = Time.get_ticks_usec()
		loaded_a = _fetch(A_PATH)
		best[3] = mini(best[3], Time.get_ticks_usec() - at)
		at = Time.get_ticks_usec()
		_store(B_PATH, source)
		best[4] = mini(best[4], Time.get_ticks_usec() - at)
		at = Time.get_ticks_usec()
		loaded_b = _fetch(B_PATH)
		best[5] = mini(best[5], Time.get_ticks_usec() - at)
	if var_to_bytes(_columns(back)) != want:
		print("FAIL: saveload: the Odin load differs from what was saved")
		failures += 1
	if not loaded_a is Dictionary or var_to_bytes(loaded_a) != a_bytes:
		print("FAIL: saveload: GDScript A loaded something other than it saved")
		failures += 1
	elif var_to_bytes(_from_rows(loaded_a)) != want:
		print("FAIL: saveload: GDScript A's columns differ from Odin's")
		failures += 1
	if not loaded_b is Dictionary or var_to_bytes(loaded_b) != want:
		print("FAIL: saveload: GDScript B loaded something other than it saved")
		failures += 1
	var sizes: Array[int] = [_size(ODIN_PATH), _size(A_PATH), _size(B_PATH)]
	for path: String in [ODIN_PATH, A_PATH, B_PATH]:
		DirAccess.remove_absolute(path)
	odin.clear()
	back.clear()
	print("saveload: %d entities in a pool of %d slots, %d names" % [COUNT, source["pool"].size() / 3, source["names"].size()])
	var names: PackedStringArray = ["Odin columns", "GDScript A, Array of Dictionaries", "GDScript B, Dictionary of Packed arrays"]
	for i: int in 3:
		print(
			"saveload: %s: %.2f MB, save %.2f ms, load %.2f ms, best of %d"
			% [names[i], sizes[i] / 1e6, best[2 * i] / 1000.0, best[2 * i + 1] / 1000.0, ROUNDS]
		)
	print("saveload: PASS" if failures == 0 else "saveload: FAIL")
	return failures


## The entity's columns, as Packed arrays.
static func _columns(o: SaveloadOdin) -> Dictionary:
	return {
		"pos": o.positions(),
		"vel": o.velocities(),
		"hp": o.hps(),
		"kind": o.kinds(),
		"names": o.names(),
		"pool": o.pool(),
	}


## The same data, one Dictionary per entity, in plain Arrays.
static func _rows(c: Dictionary) -> Dictionary:
	var pos: PackedVector3Array = c["pos"]
	var vel: PackedVector3Array = c["vel"]
	var hp: PackedFloat32Array = c["hp"]
	var kind: PackedByteArray = c["kind"]
	var entities: Array = []
	entities.resize(pos.size())
	for i: int in pos.size():
		entities[i] = {"pos": pos[i], "vel": vel[i], "hp": hp[i], "kind": kind[i]}
	return {"entities": entities, "names": Array(c["names"]), "pool": Array(c["pool"])}


## Rows back into columns.
static func _from_rows(r: Dictionary) -> Dictionary:
	var entities: Array = r["entities"]
	var pos: PackedVector3Array = PackedVector3Array()
	var vel: PackedVector3Array = PackedVector3Array()
	var hp: PackedFloat32Array = PackedFloat32Array()
	var kind: PackedByteArray = PackedByteArray()
	for e: Dictionary in entities:
		pos.append(e["pos"])
		vel.append(e["vel"])
		hp.append(e["hp"])
		kind.append(e["kind"])
	return {
		"pos": pos,
		"vel": vel,
		"hp": hp,
		"kind": kind,
		"names": PackedStringArray(r["names"]),
		"pool": PackedInt32Array(r["pool"]),
	}


static func _store(path: String, value: Variant) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_var(value)
	f.close()


static func _fetch(path: String) -> Variant:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	var value: Variant = f.get_var()
	f.close()
	return value


static func _size(path: String) -> int:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	var n: int = f.get_length()
	f.close()
	return n
