# Classes, methods and objects

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

`c` below is the `^Class(T)` that `class` returns, and `self` is a `^T`.

## Entry

| Proc | Use |
|---|---|
| `entry(gpa, lib, init, register, unload = nil, docs = "", editor = nil) -> gde.Bool` | Return it from your exported init proc. `register` registers the game classes at the scene level. `unload` frees what the library holds. `docs` is help XML. `editor` registers editor-only classes. |
| `main_loop(startup = nil, shutdown = nil, frame = nil)` | Call it from `register`. The engine calls `startup` once its main loop is up, or at once if the library loads later, `frame` after each frame is drawn, and `shutdown` as the engine quits, or at unload if that comes first. Leave a proc `nil` to skip it. |
| `uses_classes(names: ..cstring)` | Names the engine classes the library calls, for the editor's build profile ("Detect from Project"). The parents of the registered classes are reported without it. |
| `classes_used_into(out: ^PackedStringArray)` | Appends what the editor is told: each engine parent once, then the `uses_classes` names. |

## Classes

| Proc / type | Use |
|---|---|
| `class(T, name, parent, notification = nil) -> ^Class(T)` | Registers `name` extending engine class `parent`. Each instance carries a `T`. `notification: proc(self: ^T, what: i64)` receives the object's notifications. |
| `class(T, name, parent, notification, options: Options(T))` | The same, with the hooks in [Options](#options). Pass `nil` for `notification` if you have none. |
| `Static` | Use as `T` for an abstract class of static methods only. |
| `Class(T)` | The registered class. Pass it to everything below. |
| `MAX_ARGS` | 13, the most parameters a method or signal takes. |

`parent` must be an engine class. An Odin class cannot extend an extension class, whether it is an
Odin class of the same library or a class of another GDExtension library, in Odin or C++: the
parent's instance would be built under the child's and then replaced, leaking one instance per
object. Such a registration is refused with an engine error that names both classes, and the
class is not registered; methods, properties and signals added to it afterwards fail in the
engine. A parent the engine does not know yet, such as an Odin class registered after its child,
is refused by the engine with its own error, and the class is not registered either. Use composition instead: give the child the parent's engine parent, embed the shared
struct in the child's struct, and call the shared procs from the child's `notification` and
`ready`.

A struct makes one class, since a `^T` parameter or field finds its class by the struct. A second
`class` call with the same `T` is refused with an engine error that names both classes, and the first
class stays as it is. For a second class of the same shape, use a `distinct` type or a struct that
embeds the first. Any number of classes can share `Static`.

### Class icons

An `[icons]` section in the `.gdextension` file stands in for GDScript's `@icon`. Each line names
a class and the image the editor shows for it, as a `res://` path:

```ini
[icons]

AbstractShape = "res://icons/abstract_shape.svg"
```

The editor loads the image when it first shows the class, in the Scene dock, the Create dialog
or the inspector. A path it cannot load gives a stand-in icon, with no error in the log.

## Options

`Options(T)` is a struct of optional hooks. The engine calls into Odin only for the hooks you set.

| Field | GDScript equivalent | Use |
|---|---|---|
| `runtime: bool` | a script without `@tool` | The class runs only in a game. In the editor its instances are placeholders. |
| `abstract: bool` | `@abstract` | Scripts extend the class, and the editor never offers it in its Create dialog or resource pickers. An instance that ends its first frame with no script attached logs an engine error naming the class. The engine cannot refuse the `.new()` itself, because a script's instance is made through that same call, so the error comes one frame later; an instance freed within the frame it was made in logs nothing. `ClassDB.can_instantiate` stays true, and `ClassDB.class_get_property_default_value` gives null for the class's properties. Not with `Static`, which is abstract already. |
| `init: proc(self)` | `_init` | Runs on each new instance once its struct is set and bound to its object, before `NOTIFICATION_POSTINITIALIZE`. A hot reload gives each live object a fresh struct and runs `init` on it, and then the engine sets the saved properties back. |
| `destroy: proc(self)` | `NOTIFICATION_PREDELETE` | Runs once on each instance, just before its fields are released and its memory is freed: when the object is deleted, after `NOTIFICATION_PREDELETE`, and when a hot reload frees the old struct. The object is still whole. Free here what `init` made. Both run on the thread that makes or frees the object, which may be any thread: a worker task, a threaded load. |
| `get: proc(self, name: StringName) -> (Variant, bool)` | `_get` | Reads a property that is not a field. Returns false for a name it does not own. |
| `set: proc(self, name: StringName, value: ^Variant) -> bool` | `_set` | Writes one. `value` is borrowed. |
| `property_list: proc(self, list: ^[dynamic]Property)` | `_get_property_list` | Appends the properties `get` and `set` serve. |
| `can_revert: proc(self, name) -> bool` | `_property_can_revert` | Shows the inspector's revert arrow. |
| `get_revert: proc(self, name) -> (Variant, bool)` | `_property_get_revert` | The value the arrow reverts to. |
| `validate: proc(self, info: ^gde.PropertyInfo)` | `_validate_property` | Changes how any property shows: `info.usage`, `info.hint`, or the hint text through `set_hint_string`. |
| `to_string: proc(self) -> string` | `_to_string` | The object's text for `print` and `str`. Temp memory is fine. |
| `groups: []string` | `add_to_group` in `_ready` | Groups each instance joins when it gets ready. Node classes only. |
| `connects: []Connect` | `connect` in `_ready` | `Connect{from, signal, method, flags}`: the signal of the node at `from` (`"."` for the node itself) is connected to the class's registered method `method` when the node gets ready. `flags` are the engine's `Object_ConnectFlags`, such as `Object_ConnectFlags_CONNECT_DEFERRED`, joined with `|`. A connection already made is kept as is. Node classes only. |

A Node class's `onready` fields, `groups` and `connects` are set up on
NOTIFICATION_POST_ENTER_TREE the first time the node enters the tree, and again after
`request_ready`: after its children are ready, and before NOTIFICATION_READY and any script's
`_ready`. A script's `_ready` cannot skip this.

| Helper | Use |
|---|---|
| `Property{name, type, hint, hint_string, usage, class_name}` | One entry of `property_list`. The text can be temp memory. `usage` 0 means `PROPERTY_USAGE_DEFAULT`. |
| `set_hint_string(info, text)` | Replaces a property's hint text inside `validate`. |

## Methods and properties

| Proc | Use |
|---|---|
| `method(c, name, f, args = nil, defaults = nil, rpc = {})` | Registers `f`, a compile-time constant proc (a named proc or a proc literal). If its first parameter is `^T`, it is an instance method; otherwise it is static. `args` names the parameters after `self`. `defaults` fills the last ones (bool, integer, float, string or a Variant) when a Variant call leaves them out. A last parameter `rest: []Variant` makes the method vararg: it gets the arguments past the others, borrowed for the call (`variant_copy` one to keep it), and has no ptrcall. `rpc` with a mode makes the method an RPC, as `@rpc` does in GDScript (see below). |
| `property(c, name, get, set, hint = .PROPERTY_HINT_NONE, hint_string = "", usage = DEFAULT)` | A property from a getter and a setter, registered as the methods `get_<name>` and `set_<name>`. Its type is the getter's return type. |
| `property_indexed(c, base, names, get, set, hint, hint_string, usage)` | One property per entry of `names`, such as `{"tint_r", "tint_g", "tint_b"}`, all served by `get(self, index: i64) -> V` and `set(self, index: i64, value: V)`, registered as `get_<base>` and `set_<base>`. The engine passes the name's position in `names` as `index`. |
| `variant_calls` | How many calls entered a registered method, or a struct field's getter or setter, through the Variant path since load. Debug builds count them; release builds leave it at 0. A test reads it to check that a typed call site takes ptrcall. |
| `library_path() -> String` | The absolute path of this library's file, to find data shipped beside it. You destroy it, or return it. |

An `RPC` given to `method` makes the method callable over the network with `rpc` and `rpc_id`, as
the `@rpc` annotation does in GDScript. Only an instance method of a class that extends Node can be
an RPC; anything else fails at registration. Each instance gets the config from `Node.rpc_config` as
it is made, before the engine can send or take an RPC for it, and again after a hot reload.

| `RPC` field | `@rpc` equivalent | Use |
|---|---|---|
| `mode: RPC_Mode` | `"authority"`, `"any_peer"` | `.AUTHORITY` lets only the node's multiplayer authority call it; `.ANY_PEER` lets any peer. `.NONE`, the zero value, makes no RPC. |
| `transfer: RPC_Transfer` | `"reliable"`, `"unreliable"`, `"unreliable_ordered"` | `.RELIABLE`, the zero value, `.UNRELIABLE` or `.UNRELIABLE_ORDERED`. |
| `call_local: bool` | `"call_local"` | The caller runs the method too. False by default, as `"call_remote"`. |
| `channel: i32` | the channel number | The transfer channel, 0 by default. It cannot be negative. |

```odin
godot.method(c, "ping", ping, {"n"}, rpc = {mode = .ANY_PEER, transfer = .UNRELIABLE_ORDERED, call_local = true, channel = 1})
```

`rpc(self, f, values...)` calls the RPC `f` on every connected peer, and `rpc_id(self, peer, f,
values...)` on one, as `f.rpc(values...)` and `f.rpc_id(peer, values...)` do in GDScript. `f` is the
proc given to `method`, and returns nothing. The compiler checks the values against its parameters,
so a wrong type or count fails the build. Both answer the engine's `Error`. A proc that `method` did
not register with an `rpc` mode logs an error and answers `.ERR_UNCONFIGURED`.

```odin
godot.rpc(self, ping, 5)
godot.rpc_id(self, 1, ping, 5) // the server
```

### Calls by name

For a method or property that Odin cannot name, such as a script's. The values are plain Odin
values, converted as `variant` does and copied, so you keep yours. `object` is an Odin instance or an
engine object, and every name is a constant. For a name made at run time, use `object_call` and the
other engine methods, which take Variants.

| Call | GDScript | Use |
|---|---|---|
| `call(object, "name", values...)` | `object.call("name", ...)` | Calls the method and drops its result. A missing method or a refused value logs an error. |
| `call_ret(object, "name", values...) -> Variant` | the same | Calls the method for its result, which you own: read it, then destroy it. |
| `call_deferred(object, "name", values...)` | `object.call_deferred("name", ...)` | Calls the method at the end of the frame, unless the object is freed first. |
| `call_group(tree, "group", "name", values...)` | `get_tree().call_group(...)` | Calls the method of every node in the group that has it. |
| `set(object, "name", value)` | `object.set("name", value)` | Sets the property. A property the object does not have is ignored. |
| `set_deferred(object, "name", value)` | `object.set_deferred("name", value)` | Sets it at the end of the frame. |
| `tween_property(tween, object, "path", value, seconds) -> PropertyTweener` | `tween.tween_property(...)` | Moves the property to `value`. `path` can name a part, such as `"position:x"`. `value` must have the property's own type, except that the engine converts between an integer and a float. You own the reference of the result: release it. |

```odin
godot.call(door, "open", 0.5, "key")
godot.set_deferred(shape, "disabled", true)
godot.release(godot.tween_property(tween, self, "position:x", 40.0, 0.5))
```

Ownership across a registered method:

- Counted parameters (String, Array...) are borrowed for the call. A return is handed to the caller.
- An Odin `string` parameter is a UTF-8 copy in temp memory, valid until the call returns; keep it
  past that with `strings.clone`.
- An Odin `string` return is copied into a new String, so temp memory (`fmt.tprintf`) is fine to
  return.
- Each `string` crossing costs a copy, about 20 ns more than a `String` for a short name: take
  `String` on a hot path.

### What a caller can pass

The engine hands a method, a signal handler, a Callable or a wait whatever the caller passed: a
script's values, or with an RPC open to any peer, a stranger's. An argument the parameter cannot
hold is refused before `f` runs, and the engine logs which argument it was.

- The Variant type must fit, by the rules of `converts` and `reshapes`.
- An object parameter takes null or a live object, never one already freed. A parameter of an
  engine class, `node: Node`, takes that class and those that inherit it, as a typed GDScript
  parameter does. `Object` takes any live object. `^T` of a registered class is nil for an object
  of another class, so check it for nil.
- A `TypedArray` or `TypedDictionary` parameter takes a container typed exactly so as it is. Any
  other is converted to a new one, element by element, as the engine's own methods do: what the
  proc writes to it, the caller does not see. One element that does not fit, or a freed object,
  refuses the whole container.
- An object sent over the network arrives as an `EncodedObjectAsID`, whatever it was: a `Node`
  parameter refuses it, and so does a container of nodes.
- A refused value ends an `await`, which answers false.
- An integer is cut to the size of the parameter and an enum takes any number, so check the range
  of what a stranger sends. The `rest: []Variant` of a vararg method and the elements of an untyped
  `Array` or `Dictionary` are not checked at all: a method open to any peer checks each itself.
- A container typed exactly so is not walked, so a node in it may have been freed since.

Script code whose types the GDScript compiler knows calls by ptrcall, which skips these checks as it
does for the engine's own methods: the compiler has checked the classes, but a freed object still
gets through. Typed containers are converted by this way in too, as the compiler lets an untyped
`Array` pass for a typed one. A ptrcall cannot be refused, so the proc then runs with an empty
container of its type, after the error.

## Fields

| Proc | Use |
|---|---|
| `fields(c, template = nil)` | Makes every field of `T` a property, in field order, with `get_<field>` and `set_<field>`. `template` (copied) is the value each new instance starts as. A transform, `Basis`, `Quaternion`, `Projection` or `Color` it leaves all zeros starts as in GDScript: identity, or opaque black. For a transparent `Color` or a zero transform, set the field in `init`. |
| `on_set(c, "field", hook)` | Runs `hook(self: ^T, old: F)` each time the engine has set the field, as a GDScript property's `set:` does. `F` is the field's type; the compiler checks the name and the types. Call it before `fields`. See [A hook on a write](#a-hook-on-a-write). |
| `hold(&self.field, obj)` | Writes an object field from Odin. It takes a reference to `obj` if RefCounted and drops the old one. Null clears. |
| `hold_name(&self.field, name)` | The same for a StringName field. |
| `Weak(T)` | A field type for an object that may be freed first: `target: godot.Weak(godot.Node2D)`. It keeps the instance id, holds nothing alive, and reads as null once the object is freed. A property of class `T` with the inspector, tags and scene paths of a plain `T` field. `T` is an engine class that is not RefCounted, or `godot.Object`, whose `class` tag works too; a field tagged `godot:"-"` takes any class. |
| `weak(obj) -> Weak(T)` | `obj`, alive or nil, for a `Weak` field: `self.target = godot.weak(node)`. |
| `weak_get(w) -> T` | The object, or nil when there is none or it is freed. |

### Field tags

| Tag | Effect |
|---|---|
| `range:"min,max,step"` | An inspector slider, on a number or a builtin made of numbers (a Vector3, a Rect2, a Transform3D). After the step may come the extras of `@export_range`: `or_greater`, `or_less`, `exp`, `radians_as_degrees`, `hide_slider`, `suffix:m`. On an `array` field or a packed array, a slider for each element. Not on an enum or a bit_set. |
| `hint:"kind"`, `hint:"kind:text"` | An inspector hint, each kind named as its GDScript `@export_*` annotation (see the table below). On an `array` field or a packed array, a hint for each element. |
| `usage:"FLAG,FLAG"` | The property's usage flags in place of the default, by the engine's names: `usage:"PROPERTY_USAGE_EDITOR,PROPERTY_USAGE_READ_ONLY"`. Not beside `godot:"storage"`, `"readonly"` or `"new"`, which set the usage. |
| `category:"Name"` | Opens an inspector category before this field. |
| `group:"Name"`, `subgroup:"Name"` | Opens an inspector group before this field. `group:"Name,prefix_"` is a group for the fields whose names start with `prefix_`: the inspector leaves the prefix off their labels and closes the group at a field without it. A name that has a comma ends with one more: `group:"Salt, pepper,"`. |
| `godot:"storage"` | Saved with the object but not shown in the inspector, whatever its type, as `@export_storage` does. |
| `godot:"readonly"` | A getter alone, no `set_<field>`: scripts read it, an assignment fails, `set` leaves it as it is. Shown greyed in the inspector and not saved. For a value the instance's own code keeps, such as a count. |
| `onready:"Path"` | Not a property. The field, an engine Node class or a `^T` of a registered class, is set to the node at `Path` before `_ready`, as GDScript's `@onready` does. A missing node, or one of another class, leaves it nil and logs an error. |
| `array:"Class"` | Types an `Array` field's elements to a class or a builtin (`array:"PackedInt32Array"`). Set to an array typed the same, the field holds that array itself, as a script's variable does; one of another type is converted to a new array, or refused with an error and the field left as it was. A saved scene keeps a Node element as the path to it, as for a GDScript export. |
| `dict:"Key,Value"` | Types a `Dictionary` field. Each side is a builtin, a class or `Variant`. Set and saved as an `array` field is. |
| `class:"Name"` | Types an Object field to an extension class. Read it back with `instance_of`. |
| `godot:"new"` | Gives each instance a new object of a RefCounted field's class, released at free. The property is not saved and not shown in the inspector; scripts read and write it. |
| `godot:"-"` | Odin only: not a property, never set up or destroyed by the core. |

A property has one hint, so a field takes one of `range` and `hint`, and neither beside `dict`. Beside
`array` they are the elements' hint, as in GDScript's `@export_range(0, 10) var a: Array[int]`. A tag
too many, or one that does not fit the field's type, stops registration with an error that names the
field. A `custom` hint is not checked: it replaces the hint of any field, one with `array` or `dict`
too, and the field keeps its type. A `hint` tag of kind `enum` or `flags` on a field of an Odin enum
or `bit_set` replaces the names taken from the type, to show other names or only some of them.

A class named by `array`, `dict` or `class` must be registered before the field is, or registration
stops with an error that names both. Call `godot.class` for every class first, then `godot.fields` for
each: two classes can then name each other. A script's `class_name` is not a registered class; type
the field to the engine class the script extends. Only the editor binary checks this, headless runs
included. In an exported game a field that names a class the export template lacks, such as an editor
class, registers without a picker, and the game runs.

A field is saved and shown in the inspector only if GDScript could export it. An Object field, or an
`array` or `dict` of objects, is so for a Resource class in any class, and for a Node class in a class
that derives from Node: a scene keeps the node as a path, which a resource's own file cannot. A node
in a Resource, or a `godot.Object` or `array:"RefCounted"` anywhere, is a property that scripts read
and write, but it is not saved, not shown and not copied by `duplicate`. A hot reload restores only
saved properties, so such a field is then as `init` leaves it. `godot:"storage"` saves it all the same.

| Hint kind | Field types | Text |
|---|---|---|
| `color_no_alpha` | Color | none |
| `multiline` | String, Dictionary | optional: `monospace`, `no_wrap` |
| `password`, `dir`, `global_dir` | String | none |
| `placeholder` | String, StringName | required: the placeholder |
| `file`, `file_path`, `global_file` | String | optional: filters, such as `*.png,*.jpg` |
| `input_name` | String, StringName | optional |
| `enum` | int, String, StringName | required: `A,B` or `A:1,B:5` |
| `flags` | int | required |
| `exp_easing` | float | optional: `attenuation`, `positive_only` |
| `layers_2d_render`, `layers_2d_physics`, `layers_2d_navigation`, `layers_3d_render`, `layers_3d_physics`, `layers_3d_navigation`, `layers_avoidance` | int | none |
| `node_path` | NodePath | required: the allowed classes |
| `tool_button` | Callable | required: `Text` or `Text,Icon`; shown, not saved |
| `custom` | any | required: `PROPERTY_HINT_NAME` or `PROPERTY_HINT_NAME:text`, any hint of the engine's, as `@export_custom` |

A hint on a field of another type, a missing or extra text, or an unknown kind stops registration.

Integers `u8` to `u64` read back unsigned. A `bit_set` field crosses as an integer of its bits and
shows as a flags checklist. Array and Dictionary fields always start empty.

### A hook on a write

`godot.on_set(c, "level", proc(self: ^Gauge, old: i64) { self.level = clamp(self.level, 0, 100) })`
runs its proc after each write to the property `level`: a script's assignment, the inspector, a tween,
a scene as it loads, `duplicate`. The new value is in the field already, and the hook may change it
again. `old` is the value before the write.

- `old` is not the hook's to destroy. What it holds, such as the last reference to a Resource, lives
  until the hook returns, so the hook can still disconnect from it. An object that is not RefCounted
  may have been freed before the write; give the field the type `Weak(T)` where that can happen.
- The hook runs on every write, one of the same value included. Compare with `old` to act on a change
  alone.
- A write from Odin runs no hook, and neither does the value a new instance starts with. Call the hook
  yourself where you want it.
- A value the property cannot take, such as a String for an `int`, is refused and runs no hook. The
  exception is an array or dictionary of the wrong element type in a typed field: the engine logs the
  error, the field stays as it was, and the hook runs.
- A field without a hook costs what it did before. One with a hook is set through its setter on every
  path, which adds a call to an untyped write.

## Enums, flags and constants

| Proc | Use |
|---|---|
| `enumerate(c, name, E)` | Registers enum `E` as `Class.name.VALUE`. Fields and parameters of type `E` then cross as that enum. Call it before `fields` or `method` meets `E`. |
| `enumerate_flags(c, name, E)` | Registers each value `v` of `E` as the bitfield constant `1 << v`, and makes `bit_set[E]` cross as that bitfield. `E` starts at 0 and stays below 64. |
| `mirror(E, "Class.Enum")` | Makes `E` cross as an enum a script class declares. It registers no constants. |
| `constant(c, name, value: i64)` | An integer constant `Class.name`. The engine has no float constants for extension classes. |
| `bits_of(set) -> i64`, `set_of(bit_set[E], bits) -> bit_set[E]` | Converts between a `bit_set` and its engine integer. |

## Signals and Callables

| Proc / type | Use |
|---|---|
| `TypedSignal(P)` | A signal typed by proc type `P`, such as `TypedSignal(proc(steps: i64, to: Vector3))`. `P`'s parameters, names included, are the signal's. |
| `signal(c, name, P) -> TypedSignal(P)` | Registers a typed signal. Every parameter of `P` needs a name, and `P` returns nothing. `proc()` is a signal without values. |
| `<class>_signal_<name>() -> TypedSignal(P)` | Engine class `<class>`'s own signal `<name>`, typed by its arguments: `BaseButton.signal_toggled()` is `TypedSignal(proc(toggled_on: bool))`, `Node.signal_tree_exited()` is `TypedSignal(proc())`. Each class's alias package has its signals as `signal_<name>`; an inherited signal is under the class that declares it. The first call makes the name and logs an engine error when the running engine lacks the signal. |
| `script_signal("name", P) -> TypedSignal(P)` | A signal that a script declares, for `connect`, `emit` and `await`: `script_signal("hit", proc(amount: i64))`. The compiler cannot see the script, so `P` is your word for it. A value that does not fit is refused when the signal comes, with an engine error. |
| `emit(self, s, values...)` | Emits typed signal `s` from `self`'s object, with one value per parameter of `P`. `self` is an Odin instance or an engine object, such as a `Button`. The compiler checks each value's type. |
| `connect(from, s, self, f, flags = 0) -> Error` | Connects typed signal `s` of `from`, an Odin instance or an engine object, to `f(self, values...)`. The compiler checks `f`'s parameters after `self` against `P`. The engine drops the connection when `self`'s object is freed. `flags` takes `Object_ConnectFlags_CONNECT_*` values. |
| `disconnect(from, s, self, f)` | Ends the connection `connect` made with the same four. The engine logs an error if there is none. Give the handler a name: a proc literal written out again is another proc. |
| `is_connected(from, s, self, f) -> bool` | Whether that connection stands. |
| `await(from, s) -> (values..., ok)` | Waits in a coroutine for typed signal `s` of `from`, as GDScript's `await`. See [Coroutines and waits](runtime.md#coroutines-and-waits). |
| `Arg{name, type}` | One argument of a signal whose types are only known at run time. |
| `signal(c, name, ..Arg) -> ^StringName` | Registers such a signal. Keep the returned name for `emit`. |
| `emit(self, signal, ..Variant)` | Emits it from `self`'s object. It destroys the args. |
| `callable(self, f, binds: ..Variant) -> Callable` | A Callable that calls `f(self, args..., binds...)`, for `connect`. The binds move in. The engine drops the connection when `self`'s object is freed. Destroy the Callable once it is connected. |
| `callable(f, binds: ..Variant) -> Callable` | The same for a plain proc with no instance. It lives as long as the Callable. |
| `callable_data(data, f, release, binds: ..Variant) -> Callable` | A Callable that calls `f(data, args..., binds...)`, where `data: ^D` is state of yours that is not a class instance. The binds move in. No object is behind it, so the engine never drops it on its own. See the ownership rules below. Destroy the Callable once it is connected. |
| `callable_odin_self(&c) -> (rawptr, bool)` | Whether `c` was made by this library's `callable` or `callable_data`, and if so the `self` it carries (nil for the plain form and for `callable_data`). False for any other Callable. |
| `call_deferred(self, f, binds: ..Variant)`, `call_deferred(f, binds: ..Variant)` | Calls `f` once at the end of the frame with `binds` as all its arguments, as GDScript's `call_deferred` does. The binds move in. The instance form is skipped if `self`'s object is freed first. |

`f` returns one value or none. A value is the call's result, for an engine method that asks a
Callable: `performance_add_custom_monitor`, `Array.sort_custom`, `Control.set_drag_forwarding`,
`MultiplayerSpawner.spawn_function`. It moves to the caller, as a method's result does.

Who owns the data of `callable_data`:

- With a `release: proc(data: ^D)`, the Callable owns `data`. Every copy of a Callable (a
  connection, a bind, a Variant) shares one engine object, which is freed when the last copy goes.
  `release` runs then, once, with `data`, on the thread that drops that copy, which may be any
  thread. Free `data` in `release`, and do not touch it from elsewhere once
  the Callable may be gone. Give each owned `data` to one `callable_data` only, or it is released
  twice.
- With `release` nil, you own `data`, and it must outlive every copy of the Callable that can
  still be called: global or static data, or data you free only after every connection that uses
  it is gone.

```odin
Counter :: struct { total: i64 }

counter_add :: proc(data: ^Counter, x: i64) { data.total += x }
counter_release :: proc(data: ^Counter) { free(data) }

data := new(Counter)
c := godot.callable_data(data, counter_add, counter_release) // c.call(5) adds 5 to data.total
```

## Engine virtuals

| Proc | Use |
|---|---|
| `override_<class>_<virtual>(c, f)` | Generated, one per engine virtual: `override_node_process`, `override_node_ready`, `override_editor_plugin_get_plugin_name`... The compiler checks `f`'s signature against the virtual. The class must extend `<class>` and override a virtual once; anything else stops at load with an error. |
| `override(c, engine_class, name, hash, f)` | The raw form the generated procs call. |

A script that extends the class and defines the same virtual replaces the override: only the script's
`_ready` or `_process` runs, with no error, and it cannot call yours, since `super()` does not compile
there. The engine treats every extension class so. What must run under any script goes in the class's
`notification` proc, which runs either way, as `onready` fields are filled either way. To give scripts
a hook of their own, declare a script virtual and call it from your override.

## Script virtuals

| Proc | Use |
|---|---|
| `script_virtual(c, name, P, args = nil, required = false) -> ^StringName` | Declares a virtual that a script extending the class can override, as `GDVIRTUAL` does in godot-cpp. `P` is its proc type, with `^T` first. The editor lists it with the overridable methods. `required` makes the engine warn if a script leaves it out. |
| `call_script(self, name, ..Variant) -> (ret: Variant, found: bool)` | Calls the script's override. It destroys the args. `found` is false when the script has none. You own `ret`. |

## Editor and singletons

| Proc | Use |
|---|---|
| `editor_plugin(c)` | Adds an EditorPlugin class to the editor. Call it from `entry`'s `editor` proc. |
| `register_singleton(name, object)` | Makes `object` a global in GDScript. Call it from `register`. The name is taken back at unload, and the object stays yours to free. A name that is taken or no identifier logs the engine's error and stays with whoever has it. |
| `singleton(name) -> gde.ObjectPtr` | Looks up an engine singleton by name. The generated `<class>_singleton()` procs are the usual way. |

## Instances and objects

| Proc | Use |
|---|---|
| `object_of(self) -> Object` | The engine object behind `self`. |
| `instance_of(obj, c) -> ^T` | The struct behind `obj` if it is an instance of `c`, else nil. |
| `make_instance(T) -> ^T` | A new instance of your class. A RefCounted one starts with one reference. Return it from a method or `release` it. |
| `share(self) -> ^T` | `self` with one more reference, for returning an instance you keep. |
| `construct(T) -> T` | A new engine object of class `T`. RefCounted: `release`. Otherwise `gde.object_destroy`. |
| `get_node(node, "Path", T) -> T` | The node at the path, as engine class `T`. Nil if there is no node there or it is not a `T`. Pass `object_of(self)` from your own Node class. |
| `get_node(node, "Path", c) -> ^T` | The same for a registered class `c`: the struct behind the node, or nil. |
| `get_node(node, path: NodePath, T or c)` | Either form with a NodePath, such as `intern_path("Body/Sprite")`, which skips parsing the path on each call. |
| `get_node(root, scene_path) -> T` | The node a `Scene_Path` constant from `tools/odin_scenegen.py` names, typed from the scene: an engine class, or `^T` for a registered class. `root` is the root of an instance of that scene. On a missing node or one of another class it logs an engine error and returns nil. See [Scene paths](#scene-paths). |
| `load(path, T) -> T` | The resource at `path` (`"res://..."` or `"user://..."`), as engine class `T`, through the resource cache. Nil, and the engine logs an error, if nothing loads there; nil if what loads is not a `T`. RefCounted: `release`. |
| `load(path, c) -> ^T` | The same for a resource of registered class `c`. Release it with `release(object_of(r))`. |
| `preload("res://...", T) -> T` | The resource at a constant path, as GDScript's `preload` gives it: the build fails when the project has no such file, and every call returns the same resource. You own no reference. See [Preloaded resources](#preloaded-resources). |
| `preload("res://...", c) -> ^T` | The same for a resource of registered class `c`. |
| `cast_to(obj, T) -> T` | `obj` as engine class `T` if it is one, else nil. Engine classes only. Use `instance_of` for yours. |
| `share_object(obj) -> T` | `obj` with one more reference, for returning an engine object you keep. |
| `release(obj)` | Drops one reference, and frees the object if that was the last. |
| `is_live(id: u64) -> bool` | Whether the object with that instance id still exists. |

### Preloaded resources

`godot.preload("res://enemy.tscn", godot.PackedScene)` needs to know where the project is while it
builds, so name the folder of `project.godot` in the build command:

```sh
odin build src -build-mode:shared -collection:res=project -out:project/bin/libmy_ext.linux.x86_64.so
```

A path that names no file, or does not start with `res://`, is then a build error at the call. A build
that calls `preload` nowhere needs no such flag.

- The first call loads the resource, and the calls after it cost one atomic read. GDScript loads with
  the script; call `preload` in `_ready`, or on a loading screen, to keep the load out of the game.
- The library keeps one reference until it unloads, after `unload` has run. Do not `release` what
  `preload` returns; return it from a method as `share_object(r)`, or `share(r)` for a struct.
- A file that does not load, or that holds a resource of another class, logs an engine error, and the
  call returns nil. The next call tries again.
- The compiler sees the file, not what an export takes. An export preset that packs only some
  resources needs this one among them.
- Any thread may call it.

## Scene paths

`tools/odin_scenegen.py` reads a project's `.tscn` files and writes one Scene_Path constant per
node, so a path is checked when the extension builds:

```sh
python3 tools/odin_scenegen.py --package game --classes src project src
```

That writes `src/gen_scene_<stem>.odin` for each scene, in package `game`; rerun it after
editing a scene. For `res://player.tscn` with a root Node2D, a Sprite2D at `Body/Sprite` and a
Label `Health` marked unique (`%Health`):

```odin
player_root        :: godot.Scene_Path(godot.Node2D, "res://player.tscn", "."){}
player_body_sprite :: godot.Scene_Path(godot.Sprite2D, "res://player.tscn", "Body/Sprite"){}
player_health      :: godot.Scene_Path(godot.Label, "res://player.tscn", "%Health"){}
```

```odin
sprite := godot.get_node(godot.object_of(self), player_body_sprite) // a godot.Sprite2D
```

- A mistyped or deleted path is a name the build cannot find (`Undeclared name`).
- The type comes from the node's `type=`. A node of a class your extension registers (found as
  `godot.class(Struct, "Name", ...)` in the `--classes` folder) gives `^Struct`. A node with only a
  GDScript script on it keeps its engine `type=`: the generator does not read scripts.
- An imported model (`.glb`, `.gltf`, `.blend`, `.fbx`) in a scene gives one constant, its root, with
  the class set in its import settings, `Node3D` by default. Its inner nodes get none. A binary
  `.scn` cannot be read: save it as `.tscn`.
- Pass the root of an instance of that scene, such as `object_of(self)` from the class on the
  scene's root. Paths are relative to it, and `%Name` resolves only among the nodes that instance
  owns.
- An instanced subscene's node takes the class of that scene's root. The nodes inside it are not
  listed: reach them with the subscene's own constants, from the subscene's root:
  `hero := godot.get_node(root, level_hero)`, then `godot.get_node(hero, player_health)`.
- An inherited scene (made with New Inherited Scene) lists its base scene's nodes, then its own.
- Constants are `<stem>_<path>` in snake case. Spaces, dots and other marks become `_`; a stem
  that starts with a digit gets `scene_` in front, and an Odin keyword gets `_` after it.
- Each constant's NodePath is interned once, on first use, as `intern_path` does, from whatever
  thread gets there first. A lookup costs the same as `get_node(node, intern_path(path), T)`.
- The scene can still change after the build, or the wrong root can be passed. Then the lookup
  logs an engine error naming the scene, the path, what it found and the base node's own scene,
  and returns nil:
  `odin: res://player.tscn has no Sprite2D at Body/Sprite (no node; base is res://level.tscn)`.

The generator stops with an error, naming the scene and node, rather than guess: an unknown
section, attribute or escape, a class it cannot map, a duplicate node, two names that mangle to
the same constant, or two scenes with the same stem in different folders. Scenes under `.godot/`
and `addons/` are skipped. `example/project/scenepaths/` holds the scenes the example's test uses.
