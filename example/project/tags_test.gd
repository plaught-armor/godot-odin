extends SceneTree

# What the field tags of Tagged (src/tags.odin) register, held against the same fields as GDScript
# exports, and what a scene saved with them holds.


# Tagged's fields as a script exports them, with the accessors a script would write for them.
class Twin:
	extends Node
	@export var nodes: Array[Node2D] = []
	@export var curves: Array[Curve] = []
	@export var ints: Array[int] = []
	@export var by_name: Dictionary[String, Node2D] = {}
	@export var by_node: Dictionary[Node2D, int] = {}
	@export var looks: Dictionary[String, Curve] = {}
	@export var loose: Dictionary[String, Variant] = {}
	@export var bytes: PackedByteArray = []
	@export_storage var temper: Tagged.Temper = Tagged.CALM
	@export_range(0, 10, 1) var steps: Array[int] = []
	@export_range(0, 1, 0.1, "or_greater") var weights: PackedFloat32Array = []
	@export_file("*.png") var images: PackedStringArray = []
	@export_multiline("monospace", "no_wrap") var pages: PackedStringArray = []
	@export_multiline("monospace") var page: String = ""
	@export_multiline var table: Dictionary = {}
	@export_custom(PROPERTY_HINT_RANGE, "0,1,0.1,suffix:m:s", PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY) var ratio: float = 0.0
	@export_custom(PROPERTY_HINT_ARRAY_TYPE, "int") var slots: Array[int] = []
	@export_custom(PROPERTY_HINT_LINK, "") var chain: float = 0.0

	func get_nodes() -> Array[Node2D]:
		return nodes

	func set_nodes(value: Array[Node2D]) -> void:
		nodes = value

	func get_curves() -> Array[Curve]:
		return curves

	func set_curves(value: Array[Curve]) -> void:
		curves = value

	func get_ints() -> Array[int]:
		return ints

	func set_ints(value: Array[int]) -> void:
		ints = value

	func get_by_name() -> Dictionary[String, Node2D]:
		return by_name

	func set_by_name(value: Dictionary[String, Node2D]) -> void:
		by_name = value

	func get_by_node() -> Dictionary[Node2D, int]:
		return by_node

	func set_by_node(value: Dictionary[Node2D, int]) -> void:
		by_node = value

	func get_looks() -> Dictionary[String, Curve]:
		return looks

	func set_looks(value: Dictionary[String, Curve]) -> void:
		looks = value

	func get_loose() -> Dictionary[String, Variant]:
		return loose

	func set_loose(value: Dictionary[String, Variant]) -> void:
		loose = value

	func get_bytes() -> PackedByteArray:
		return bytes

	func set_bytes(value: PackedByteArray) -> void:
		bytes = value


const CONTAINERS: PackedStringArray = ["nodes", "curves", "ints", "by_name", "by_node", "looks", "loose", "bytes"]
# Fields with a hint of their own: the property alone is compared, usage too.
const HINTED: PackedStringArray = ["steps", "weights", "images", "pages", "page", "table", "ratio", "slots", "chain"]
const SCENE: String = "user://tags_test.tscn"
const CARD: String = "user://tags_test.tres"

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	_check_hints()
	_check_hinted()
	_check_groups()
	_check_usage()
	_check_analyzer()
	_check_scene()
	_check_unsaved()
	_check_card()
	_check_freed()
	_check_weak()
	_check_weak_scene()
	# The root is in the tree only once this returns, and a node gets ready there.
	await process_frame
	_check_connect()
	if _failures == 0:
		print("tags: PASS %d checks" % _checks)
	else:
		print("tags: FAIL %d of %d checks" % [_failures, _checks])
	quit()


func _expect(what: String, got: Variant, want: Variant) -> void:
	_checks += 1
	if got == want:
		return
	_failures += 1
	print("tags: %s gave %s, not %s" % [what, got, want])


# What a property, an argument or a return states of its type.
func _stated(p: Dictionary) -> Array:
	return [p.type, p.hint, p.hint_string, p.class_name]


func _named(list: Array[Dictionary], what: String) -> Dictionary:
	for d: Dictionary in list:
		if d.name == what:
			return d
	return {}


# The property states what the inspector and a saved scene read, the getter and the setter what the
# analyzer reads: each as GDScript states it.
func _check_hints() -> void:
	var twin: Twin = Twin.new()
	var tagged: Tagged = Tagged.new()
	for field: String in CONTAINERS:
		_expect(
			field,
			_stated(_named(tagged.get_property_list(), field)),
			_stated(_named(twin.get_property_list(), field)),
		)
		var getter: String = "get_" + field
		_expect(
			getter,
			_stated(_named(tagged.get_method_list(), getter)["return"]),
			_stated(_named(twin.get_method_list(), getter)["return"]),
		)
		var setter: String = "set_" + field
		_expect(
			setter,
			_stated(_named(tagged.get_method_list(), setter).args[0]),
			_stated(_named(twin.get_method_list(), setter).args[0]),
		)
	_expect("refs", _stated(_named(tagged.get_property_list(), "refs")), [TYPE_ARRAY, PROPERTY_HINT_TYPE_STRING, "24:RefCounted", &""])
	_expect(
		"get_refs",
		_stated(_named(tagged.get_method_list(), "get_refs")["return"]),
		[TYPE_ARRAY, PROPERTY_HINT_ARRAY_TYPE, "RefCounted", &""],
	)
	# A hint tag on an enum or a bit_set field gives its own names, not the type's.
	var mine: Array[Dictionary] = tagged.get_property_list()
	_expect("shown", _stated(_named(mine, "shown")), [TYPE_INT, PROPERTY_HINT_ENUM, "Quiet:0,Loud:1", &""])
	_expect("picked", _stated(_named(mine, "picked")), [TYPE_INT, PROPERTY_HINT_FLAGS, "Timid:1", &""])
	# Two classes that name each other, both registered before their fields, each find the other.
	var peer: TaggedPeer = TaggedPeer.new()
	var theirs: Array[Dictionary] = peer.get_property_list()
	_expect("peer", _stated(_named(mine, "peer")), [TYPE_OBJECT, PROPERTY_HINT_NODE_TYPE, "TaggedPeer", &"TaggedPeer"])
	_expect("peers", _stated(_named(mine, "peers")), [TYPE_ARRAY, PROPERTY_HINT_TYPE_STRING, "24/34:TaggedPeer", &""])
	_expect("owned_by", _stated(_named(theirs, "owned_by")), [TYPE_OBJECT, PROPERTY_HINT_NODE_TYPE, "Tagged", &"Tagged"])
	_expect("by_owner", _stated(_named(theirs, "by_owner")), [TYPE_DICTIONARY, PROPERTY_HINT_TYPE_STRING, "24/34:Tagged;24/34:TaggedPeer", &""])
	peer.free()
	twin.free()
	tagged.free()


# A hint on an element or a value, and a hint and a usage given raw, as GDScript's annotations state them.
func _check_hinted() -> void:
	var twin: Twin = Twin.new()
	var tagged: Tagged = Tagged.new()
	for field: String in HINTED:
		_check_twin_hint(field, tagged, twin)
	var tagged_list: Array[Dictionary] = tagged.get_property_list()
	_expect("picks", _stated(_named(tagged_list, "picks")), [TYPE_ARRAY, PROPERTY_HINT_TYPE_STRING, "21/2:Red,Green", &""])
	_expect("pick", _stated(_named(tagged_list, "pick")), [TYPE_STRING_NAME, PROPERTY_HINT_ENUM, "Red,Green", &""])
	if Engine.get_version_info().hex >= 0x040800:
		var enum_twin: Node = (load("res://tags_enum_twin.gd") as GDScript).new()
		for field: String in ["picks", "pick"]:
			_check_twin_hint(field, tagged, enum_twin)
		enum_twin.free()
	# A raw hint leaves the elements' type with the accessors, and an element's hint does not reach them.
	for field: String in ["steps", "slots"]:
		_expect(
			"get_" + field,
			_stated(_named(tagged.get_method_list(), "get_" + field)["return"]),
			[TYPE_ARRAY, PROPERTY_HINT_ARRAY_TYPE, "int", &""],
		)
		_expect(field + " typed", (tagged.get(field) as Array).get_typed_builtin(), TYPE_INT)
	_expect("hue usage", _named(tagged.get_property_list(), "hue").usage, PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_CLASS_IS_ENUM)
	twin.free()
	tagged.free()


# One field's property against the same field of a script's, usage too.
func _check_twin_hint(field: String, tagged: Tagged, twin: Node) -> void:
	var mine: Dictionary = _named(tagged.get_property_list(), field)
	var theirs: Dictionary = _named(twin.get_property_list(), field)
	_expect(field, _stated(mine), _stated(theirs))
	_expect(field + " usage", mine.usage, theirs.usage & ~PROPERTY_USAGE_SCRIPT_VARIABLE)


# A group's name and prefix, which the engine keeps as the hint text of a property.
func _check_groups() -> void:
	var tagged: Tagged = Tagged.new()
	var groups: Array = []
	for p: Dictionary in tagged.get_property_list():
		if p.usage in [PROPERTY_USAGE_GROUP, PROPERTY_USAGE_SUBGROUP] and p.name in ["Fur, and skin", "Top", "Bare", "Salt, pepper"]:
			groups.append([p.name, p.hint_string, p.usage])
	_expect("groups", groups, [
		["Fur, and skin", "fur_", PROPERTY_USAGE_GROUP],
		["Top", "fur_t", PROPERTY_USAGE_SUBGROUP],
		["Bare", "", PROPERTY_USAGE_GROUP],
		["Salt, pepper", "", PROPERTY_USAGE_GROUP],
	])
	tagged.free()


func _check_connect() -> void:
	var peer: TaggedPeer = TaggedPeer.new()
	root.add_child(peer)
	var made: Array[Dictionary] = peer.get_signal_connection_list(&"renamed")
	_expect("connections", made.size(), 1)
	if made.size() == 1:
		_expect("connection flags", made[0].flags, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
	peer.free()


# A property out of the inspector or out of the scene still says that it is an enum or a bitfield.
func _check_usage() -> void:
	var twin: Twin = Twin.new()
	var tagged: Tagged = Tagged.new()
	var mine: Array[Dictionary] = tagged.get_property_list()
	var stored: Dictionary = _named(twin.get_property_list(), "temper")
	_expect("temper", _named(mine, "temper").class_name, stored.class_name)
	_expect("temper usage", _named(mine, "temper").usage, stored.usage & ~PROPERTY_USAGE_SCRIPT_VARIABLE)
	var shown: int = PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY
	_expect("seen usage", _named(mine, "seen").usage, shown | PROPERTY_USAGE_CLASS_IS_ENUM)
	_expect("traits usage", _named(mine, "traits").usage, PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_CLASS_IS_BITFIELD)
	_expect("marked usage", _named(mine, "marked").usage, shown | PROPERTY_USAGE_CLASS_IS_BITFIELD)
	twin.free()
	tagged.free()


# A script infers an element's type from the field, which the analyzer refuses for an element of
# no known type.
func _check_analyzer() -> void:
	for line: String in [
		"var v := t.nodes[0]",
		"var v := t.curves[0]",
		"var v := t.ints[0]",
		"var v := t.by_name[\"a\"]",
		"var v := t.looks[\"a\"]",
	]:
		var script: GDScript = GDScript.new()
		script.source_code = "static func f(t: Tagged) -> void:\n\t%s\n\tprint(v)\n" % line
		_expect(line, script.reload(), OK)


# A scene keeps a node in a field as the path to it, and finds its own node there again.
func _check_scene() -> void:
	var before: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var root: Node2D = Node2D.new()
	var kid: Node2D = Node2D.new()
	kid.name = "Kid"
	root.add_child(kid)
	kid.owner = root
	var tagged: Tagged = Tagged.new()
	tagged.name = "Tagged"
	root.add_child(tagged)
	tagged.owner = root
	tagged.nodes = [kid]
	tagged.by_name = {"kid": kid}
	tagged.by_node = {kid: 3}
	var packed: PackedScene = PackedScene.new()
	_expect("pack", packed.pack(root), OK)
	_expect("save", ResourceSaver.save(packed, SCENE), OK)
	root.free()
	packed = null
	var text: String = FileAccess.get_file_as_string(SCENE)
	_expect("node paths in the scene", text.count("NodePath(\"../Kid\")"), 3)
	_expect("objects in the scene", text.count("Object("), 0)

	packed = ResourceLoader.load(SCENE, "", ResourceLoader.CACHE_MODE_IGNORE)
	var back: Node = packed.instantiate()
	packed = null
	var own: Node = back.get_node(^"Kid")
	var loaded: Tagged = back.get_node(^"Tagged")
	_expect("nodes of the loaded scene", loaded.nodes, [own])
	_expect("by_name of the loaded scene", loaded.by_name, {"kid": own})
	_expect("by_node of the loaded scene", loaded.by_node, {own: 3})
	back.free()
	_expect("objects left", int(Performance.get_monitor(Performance.OBJECT_COUNT)) - before, 0)
	DirAccess.remove_absolute(SCENE)


# A field that a file cannot hold is neither saved nor shown, as GDScript refuses to export it: an
# object that is neither a resource nor a node, and a node in a class that is no node.
func _check_unsaved() -> void:
	var tagged: Tagged = Tagged.new()
	var card: TaggedCard = TaggedCard.new()
	var mine: Array[Dictionary] = tagged.get_property_list()
	_expect("usage of a node class's nodes", _named(mine, "nodes").usage, PROPERTY_USAGE_DEFAULT)
	_expect("usage of a node class's peer", _named(mine, "peer").usage, PROPERTY_USAGE_DEFAULT)
	_expect("usage of refs", _named(mine, "refs").usage, PROPERTY_USAGE_NONE)
	var theirs: Array[Dictionary] = card.get_property_list()
	for field: String in ["curve", "curves"]:
		_expect("usage of a card's " + field, _named(theirs, field).usage, PROPERTY_USAGE_DEFAULT)
	for field: String in ["who", "all", "by_name", "by_node", "any", "refs"]:
		_expect("usage of a card's " + field, _named(theirs, field).usage, PROPERTY_USAGE_NONE)
	_expect("usage of a card's forced", _named(theirs, "forced").usage, PROPERTY_USAGE_STORAGE)
	_expect("usage of a card's hidden", _named(theirs, "hidden").usage, PROPERTY_USAGE_STORAGE)
	_expect("usage of a card's seen", _named(theirs, "seen").usage, PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY)
	_expect("class of a card's who", _named(theirs, "who").class_name, &"Node2D")
	tagged.free()


# A field of class Object may hold what someone else frees. Writing over it and freeing the instance
# then leave the freed object alone, and a counted object in it is held as ever.
func _check_freed() -> void:
	var card: TaggedCard = TaggedCard.new()
	var kept: RefCounted = RefCounted.new()
	for next: Object in [null, Curve.new(), root]:
		var plain: Node2D = Node2D.new()
		card.any = plain
		plain.free()
		card.any = next
		_expect("what replaced a freed object", card.any, next)
	card.any = kept
	_expect("references to a kept object", kept.get_reference_count(), 2)
	var last: Object = Object.new()
	card.any = last
	_expect("references once it is replaced", kept.get_reference_count(), 1)
	last.free()
	card = null
	card = TaggedCard.new()
	card.any = kept
	card = null
	_expect("references once the card is gone", kept.get_reference_count(), 1)


# A Weak field is stated as a plain field of its class is, holds nothing alive, and is null once its
# object is freed, also when a new object stands at the same address.
func _check_weak() -> void:
	var watch: TaggedWatch = TaggedWatch.new()
	var tagged: Tagged = Tagged.new()
	var theirs: Array[Dictionary] = watch.get_property_list()
	_expect("a Weak target", _stated(_named(theirs, "target")), [TYPE_OBJECT, PROPERTY_HINT_NODE_TYPE, "Node2D", &"Node2D"])
	_expect("a Weak peer", _stated(_named(theirs, "peer")), _stated(_named(tagged.get_property_list(), "peer")))
	tagged.free()
	_expect("a new Weak", [watch.target, watch.peer, watch.any, watch.seen, watch.read_target() == null], [null, null, null, null, true])

	var hero: Node2D = Node2D.new()
	watch.target = hero
	watch.any = hero
	watch.look(hero)
	_expect("a live Weak", [watch.target, watch.any, watch.seen, watch.read_target()], [hero, hero, hero, hero])
	_expect("a live Weak by name", [watch.get("target"), watch.call("get_target")], [hero, hero])
	watch.set_target(null)
	_expect("a Weak cleared by its setter", watch.get_target() == null, true)
	watch.set_target(hero)
	_expect("a Weak by its accessors", watch.get_target(), hero)
	hero.free()
	_expect("a freed Weak by its getter", watch.get_target() == null, true)
	var reused: int = 0
	var crowd: Array[Node2D] = []
	for i: int in 64:
		crowd.append(Node2D.new())
		if watch.target != null or watch.any != null or watch.seen != null or watch.read_target() != null:
			reused += 1
	_expect("freed Weaks that name a new object", reused, 0)
	_expect("a freed Weak by name", [watch.get("target"), watch.call("get_target")], [null, null])
	watch.target = crowd[0]
	_expect("a Weak written over a freed one", watch.target, crowd[0])
	watch.target = null
	_expect("a cleared Weak", [watch.target, watch.read_target() == null], [null, true])
	for node: Node2D in crowd:
		node.free()

	var other: Node3D = Node3D.new()
	var peer: TaggedPeer = TaggedPeer.new()
	watch.peer = peer
	watch.set("peer", other)
	watch.set("target", other)
	watch.set("seen", peer)
	_expect("a Weak given another class", [watch.peer, watch.target, watch.seen], [peer, null, null])
	other.free()
	peer.free()

	# In class Object a counted object is not kept either.
	var kept: RefCounted = RefCounted.new()
	watch.any = kept
	_expect("references beside a Weak", kept.get_reference_count(), 1)
	_expect("a counted Weak", watch.any, kept)
	# The accessors, called with their types known, take another way in than the property.
	for i: int in 4:
		_expect("a counted Weak by its getter", watch.get_any(), kept)
		watch.set_any(kept)
	_expect("references after the reads", kept.get_reference_count(), 1)
	kept = null
	_expect("a counted Weak once released", watch.any, null)
	watch.free()


# A scene saves a Weak node as its path, and a copy of the branch names the copied node.
func _check_weak_scene() -> void:
	var top: Node = Node.new()
	var kid: Node2D = Node2D.new()
	kid.name = "Kid"
	top.add_child(kid)
	kid.owner = top
	var watch: TaggedWatch = TaggedWatch.new()
	watch.name = "Watch"
	top.add_child(watch)
	watch.owner = top
	watch.target = kid
	var twin: Node = top.duplicate()
	_expect("a Weak in a copy", twin.get_node(^"Watch").target, twin.get_node(^"Kid"))
	twin.free()
	var packed: PackedScene = PackedScene.new()
	_expect("pack a Weak", packed.pack(top), OK)
	_expect("save a Weak", ResourceSaver.save(packed, SCENE), OK)
	top.free()
	packed = null
	_expect("a Weak's path in the scene", FileAccess.get_file_as_string(SCENE).count("NodePath(\"../Kid\")"), 1)
	packed = ResourceLoader.load(SCENE, "", ResourceLoader.CACHE_MODE_IGNORE)
	var back: Node = packed.instantiate()
	_expect("a Weak of the loaded scene", back.get_node(^"Watch").target, back.get_node(^"Kid"))
	back.free()
	DirAccess.remove_absolute(SCENE)


# A resource's node fields work from a script, and its file holds none of them.
func _check_card() -> void:
	var before: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var hero: Node2D = Node2D.new()
	var card: TaggedCard = TaggedCard.new()
	card.curve = Curve.new()
	card.who = hero
	card.all = [hero]
	card.by_name = {"hero": hero}
	card.by_node = {hero: 1}
	card.any = hero
	_expect("who", card.who, hero)
	_expect("all", card.all, [hero])
	_expect("by_name", card.by_name, {"hero": hero})
	_expect("by_node", card.by_node, {hero: 1})
	_expect("any", card.any, hero)
	_expect("save a card", ResourceSaver.save(card, CARD), OK)
	card = null
	var text: String = FileAccess.get_file_as_string(CARD)
	_expect("objects in the card's file", text.count("Object("), 0)
	for field: String in ["who", "all", "by_name", "by_node", "any"]:
		_expect(field + " in the card's file", text.contains("\n%s = " % field), false)
	_expect("curve in the card's file", text.contains("\ncurve = SubResource("), true)

	card = ResourceLoader.load(CARD, "", ResourceLoader.CACHE_MODE_IGNORE)
	_expect("curve of the loaded card", card.curve is Curve, true)
	_expect("who of the loaded card", card.who, null)
	card = null
	hero.free()
	_expect("objects left by the card", int(Performance.get_monitor(Performance.OBJECT_COUNT)) - before, 0)
	DirAccess.remove_absolute(CARD)
