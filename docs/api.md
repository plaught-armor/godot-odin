# API outline

Every public proc and type in the `godot` package, grouped by job. The doc comment above each one
in the source is the full contract. This page tells you which one to reach for. See
[Getting started](getting-started.md) for a walkthrough.

`c` below is the `^Class(T)` that `class` returns, and `self` is a `^T`.

- [Entry](#entry)
- [Classes](#classes)
- [Options](#options)
- [Methods and properties](#methods-and-properties)
- [Fields](#fields)
- [Enums, flags and constants](#enums-flags-and-constants)
- [Signals and Callables](#signals-and-callables)
- [Engine virtuals](#engine-virtuals)
- [Script virtuals](#script-virtuals)
- [Editor and singletons](#editor-and-singletons)
- [Instances and objects](#instances-and-objects)
- [Variants](#variants)
- [Strings and names](#strings-and-names)
- [Packed arrays](#packed-arrays)
- [Temp memory and threads](#temp-memory-and-threads)
- [Errors](#errors)
- [Generated bindings](#generated-bindings)
- [Alias packages](#alias-packages)
- [Type mapping](#type-mapping)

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

## Options

`Options(T)` is a struct of optional hooks. The engine calls into Odin only for the hooks you set.

| Field | GDScript equivalent | Use |
|---|---|---|
| `runtime: bool` | a script without `@tool` | The class runs only in a game. In the editor its instances are placeholders. |
| `get: proc(self, name: StringName) -> (Variant, bool)` | `_get` | Reads a property that is not a field. Returns false for a name it does not own. |
| `set: proc(self, name: StringName, value: ^Variant) -> bool` | `_set` | Writes one. `value` is borrowed. |
| `property_list: proc(self, list: ^[dynamic]Property)` | `_get_property_list` | Appends the properties `get` and `set` serve. |
| `can_revert: proc(self, name) -> bool` | `_property_can_revert` | Shows the inspector's revert arrow. |
| `get_revert: proc(self, name) -> (Variant, bool)` | `_property_get_revert` | The value the arrow reverts to. |
| `validate: proc(self, info: ^gde.PropertyInfo)` | `_validate_property` | Changes how any property shows: `info.usage`, `info.hint`, or the hint text through `set_hint_string`. |
| `to_string: proc(self) -> string` | `_to_string` | The object's text for `print` and `str`. Temp memory is fine. |
| `groups: []string` | `add_to_group` in `_ready` | Groups each instance joins when it gets ready. Node classes only. |
| `connects: []Connect` | `connect` in `_ready` | `Connect{from, signal, method}`: the signal of the node at `from` (`"."` for the node itself) is connected to the class's registered method `method` when the node gets ready. A connection already made is kept as is. Node classes only. |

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
| `method(c, name, f, args = nil, defaults = nil)` | Registers `f`, a compile-time constant proc (a named proc or a proc literal). If its first parameter is `^T`, it is an instance method; otherwise it is static. `args` names the parameters after `self`. `defaults` fills the last ones (bool, integer, float, string or a Variant) when a Variant call leaves them out. A last parameter `rest: []Variant` makes the method vararg: it gets the arguments past the others, borrowed for the call (`variant_copy` one to keep it), and has no ptrcall. |
| `property(c, name, get, set, hint = .PROPERTY_HINT_NONE, hint_string = "", usage = DEFAULT)` | A property from a getter and a setter, registered as the methods `get_<name>` and `set_<name>`. Its type is the getter's return type. |
| `property_indexed(c, base, names, get, set, hint, hint_string, usage)` | One property per entry of `names`, such as `{"tint_r", "tint_g", "tint_b"}`, all served by `get(self, index: i64) -> V` and `set(self, index: i64, value: V)`, registered as `get_<base>` and `set_<base>`. The engine passes the name's position in `names` as `index`. |
| `variant_calls` | How many calls entered a registered method, or a struct field's getter or setter, through the Variant path since load. Debug builds count them; release builds leave it at 0. A test reads it to check that a typed call site takes ptrcall. |
| `library_path() -> String` | The absolute path of this library's file, to find data shipped beside it. You destroy it, or return it. |

Counted parameters (String, Array...) are borrowed for the call. A return is handed to the caller.
An Odin `string` parameter is a UTF-8 copy in temp memory, valid until the call returns; keep it
past that with `strings.clone`. An Odin `string` return is copied into a new String, so temp memory
(`fmt.tprintf`) is fine to return. Each crossing costs a copy, about 20 ns more than a `String`
for a short name: take `String` on a hot path.

## Fields

| Proc | Use |
|---|---|
| `fields(c, template = nil)` | Makes every field of `T` a property, in field order, with `get_<field>` and `set_<field>`. `template` (copied) is the value each new instance starts as. |
| `hold(&self.field, obj)` | Writes an object field from Odin. It takes a reference to `obj` if RefCounted and drops the old one. Null clears. |
| `hold_name(&self.field, name)` | The same for a StringName field. |

### Field tags

| Tag | Effect |
|---|---|
| `range:"min,max,step"` | An inspector slider. |
| `hint:"kind"`, `hint:"kind:text"` | An inspector hint, each kind named as its GDScript `@export_*` annotation (see the table below). |
| `category:"Name"` | Opens an inspector category before this field. |
| `group:"Name"`, `subgroup:"Name"` | Opens an inspector group before this field. |
| `godot:"storage"` | Saved with the object but not shown in the inspector. |
| `godot:"readonly"` | A getter alone, no `set_<field>`: scripts read it, an assignment fails, `set` leaves it as it is. Shown greyed in the inspector and not saved. For a value the instance's own code keeps, such as a count. |
| `onready:"Path"` | Not a property. The field, an engine Node class or a `^T` of a registered class, is set to the node at `Path` before `_ready`, as GDScript's `@onready` does. A missing node, or one of another class, leaves it nil and logs an error. |
| `array:"Class"` | Types an `Array` field's elements to a class or a builtin (`array:"PackedInt32Array"`). |
| `dict:"Key,Value"` | Types a `Dictionary` field. Each side is a builtin, a class or `Variant`. |
| `class:"Name"` | Types an Object field to an extension class. Read it back with `instance_of`. |
| `godot:"new"` | Gives each instance a new object of a RefCounted field's class, released at free. The property is not saved and not shown in the inspector; scripts read and write it. |
| `godot:"-"` | Odin only: not a property, never set up or destroyed by the core. |

| Hint kind | Field types | Text |
|---|---|---|
| `color_no_alpha` | Color | none |
| `multiline`, `password`, `dir`, `global_dir` | String | none |
| `placeholder` | String, StringName | required: the placeholder |
| `file`, `file_path`, `global_file` | String | optional: filters, such as `*.png,*.jpg` |
| `input_name` | String, StringName | optional |
| `enum` | int, String | required: `A,B` or `A:1,B:5` |
| `flags` | int | required |
| `exp_easing` | float | optional: `attenuation`, `positive_only` |
| `layers_2d_render`, `layers_2d_physics`, `layers_2d_navigation`, `layers_3d_render`, `layers_3d_physics`, `layers_3d_navigation`, `layers_avoidance` | int | none |
| `node_path` | NodePath | required: the allowed classes |
| `tool_button` | Callable | required: `Text` or `Text,Icon`; shown, not saved |

A hint on a field of another type, a missing or extra text, or an unknown kind stops registration.

Integers `u8` to `u64` read back unsigned. A `bit_set` field crosses as an integer of its bits and
shows as a flags checklist. Array and Dictionary fields always start empty.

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
| `signal(c, name, P) -> TypedSignal(P)` | Registers a typed signal. Every parameter of `P` needs a name, and `P` returns nothing. |
| `emit(self, s, values...)` | Emits typed signal `s` from `self`'s object, with one value per parameter of `P`. The compiler checks each value's type. |
| `connect(from, s, self, f, flags = 0) -> Error` | Connects typed signal `s` of Odin instance `from` to `f(self, values...)`. The compiler checks `f`'s parameters after `self` against `P`. The engine drops the connection when `self`'s object is freed. `flags` takes `Object_ConnectFlags_CONNECT_*` values. |
| `Arg{name, type}` | One argument of a signal whose types are only known at run time. |
| `signal(c, name, ..Arg) -> ^StringName` | Registers such a signal. Keep the returned name for `emit`. |
| `emit(self, signal, ..Variant)` | Emits it from `self`'s object. It destroys the args. |
| `callable(self, f, binds: ..Variant) -> Callable` | A Callable that calls `f(self, args..., binds...)`, for `connect`. The binds move in. The engine drops the connection when `self`'s object is freed. Destroy the Callable once it is connected. |
| `callable(f, binds: ..Variant) -> Callable` | The same for a plain proc with no instance. It lives as long as the Callable. |
| `callable_odin_self(&c) -> (rawptr, bool)` | Whether `c` was made by this library's `callable`, and if so the `self` it carries (nil for the plain form). False for any other Callable. |
| `call_deferred(self, f, binds: ..Variant)`, `call_deferred(f, binds: ..Variant)` | Calls `f` once at the end of the frame with `binds` as all its arguments, as GDScript's `call_deferred` does. The binds move in. The instance form is skipped if `self`'s object is freed first. |

## Engine virtuals

| Proc | Use |
|---|---|
| `override_<class>_<virtual>(c, f)` | Generated, one per engine virtual: `override_node_process`, `override_node_ready`, `override_editor_plugin_get_plugin_name`... The compiler checks `f`'s signature against the virtual. |
| `override(c, name, hash, f)` | The raw form the generated procs call. |

## Script virtuals

| Proc | Use |
|---|---|
| `script_virtual(c, name, P, args = nil, required = false) -> ^StringName` | Declares a virtual that a script extending the class can override, as `GDVIRTUAL` does in godot-cpp. `P` is its proc type, with `^T` first. The editor lists it with the overridable methods. `required` makes the engine warn if a script leaves it out. |
| `call_script(self, name, ..Variant) -> (ret: Variant, found: bool)` | Calls the script's override. It destroys the args. `found` is false when the script has none. You own `ret`. |

## Editor and singletons

| Proc | Use |
|---|---|
| `editor_plugin(c)` | Adds an EditorPlugin class to the editor. Call it from `entry`'s `editor` proc. |
| `register_singleton(name, object)` | Makes `object` a global in GDScript. Call it from `register`. The name is taken back at unload, and the object stays yours to free. |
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
| `load(path, T) -> T` | The resource at `path` (`"res://..."` or `"user://..."`), as engine class `T`, through the resource cache. Nil, and the engine logs an error, if nothing loads there; nil if what loads is not a `T`. RefCounted: `release`. |
| `load(path, c) -> ^T` | The same for a resource of registered class `c`. Release it with `release(object_of(r))`. |
| `cast_to(obj, T) -> T` | `obj` as engine class `T` if it is one, else nil. Engine classes only. Use `instance_of` for yours. |
| `share_object(obj) -> T` | `obj` with one more reference, for returning an engine object you keep. |
| `release(obj)` | Drops one reference, and frees the object if that was the last. |
| `is_live(id: u64) -> bool` | Whether the object with that instance id still exists. |

## Variants

| Proc | Use |
|---|---|
| `variant(value) -> Variant` | A new Variant. Counted values are copied. An instance goes in as its object. A String or StringName takes its reference in place and an Odin `string` moves its new String in (see [replaced.md](replaced.md)): 3.0 ns against 5.0 for the engine's constructor for a String. Destroy it with `gde.variant_destroy`. |
| `variant_into(&out, value)` | The same, written in place. |
| `variant_int(&v)`, `variant_float(&v)`, `variant_bool(&v)` | Reads a Variant, converting between int, float and bool. |
| `from_variant(A, &v) -> A` | Reads any mapped type. |
| `variant_tag(&v) -> gde.VariantType` | The type a Variant holds. |
| `variant_type(A)`, `variant_meta(A)` | The Variant type and the width metadata an Odin type crosses as. |
| `converts(have, want)`, `reshapes(have, want)`, `reshape(&v, want, &out)` | The conversion rules a Variant call follows. |
| `destroy[type]` | Destructors by Variant type, for builtins: `destroy[.STRING](&s)`. |
| `array_at(&a, i) -> ^Variant` | Element `i` of an Array, borrowed: no copy, and you do not destroy it. Nil when `i` is out of range. About 2.7 ns for a String element, against 15 ns for `array_get` and its destroy. |
| `array_read(&a) -> []Variant` | An Array's elements as a slice over its storage, borrowed: valid until `a` changes. Do not write through it or destroy its elements. |
| `array_get`, `_front`, `_back`, `_find`, `_rfind`, `_count`, `_has`, `_size`, `_is_empty` | Replace the generated bindings of the engine's Array reads of the same names, with the same signatures and answers, errors included (see [replaced.md](replaced.md)): read in place, with the engine called only for values it compares itself or converts into a typed Array. `find` of an int among 64 takes about 24 ns against 109 for the engine call, of a String among 16 17 against 66, `get` 2.6 against 7.1, of a StringName 6.5 against 15.3, and of a String 5.1 against 14.5. |
| `dictionary_has`, `_has_all`, `_get`, `_size`, `_is_empty` | Replace the generated bindings of the engine's Dictionary reads of the same names, with the same signatures and answers (see [replaced.md](replaced.md)): looked up in place in the engine's hash map, with the engine called only for keys of a type whose hash it computes itself, or that a typed Dictionary would convert. `has` of an int among 64 takes about 8.8 ns against 16.0 for the engine call, `get` 11.6 against 23.3, `has` of a String among 16 10.2 against 19.1. |
| `dictionary_find_key`, `_keys`, `_values` | The generated bindings, which walk the engine's hash map in place first (see [replaced.md](replaced.md)), with the engine called for a value `find_key` does not compare itself and for the keys or values of a typed Dictionary. `find_key` of the 41st of 64 ints takes about 38 ns against 86 for the engine call, `keys` of 64 ints 186 against 412, `values` 198 against 357. |
| `string_name_length`, `_is_empty`, `_hash`, `_find`, `_findn`, `_rfind`, `_rfindn`, `_contains`, `_containsn`, `_count`, `_countn`, `_begins_with`, `_ends_with`, `_casecmp_to`, `_nocasecmp_to`, `_replace`, `_replacen`, `_split` | The generated bindings, which read the interned name in place first and pass it to the String proc of the same name (see [replaced.md](replaced.md)). `string_name_length` takes about 0.47 ns against 5.4 for the engine call, `string_name_hash` 1.2 against 2.3, and `string_name_find` of a word in a 43-character sentence 10.6 against 76. |
| `node_path_is_empty`, `_is_absolute`, `_get_name_count`, `_get_subname_count`, `_hash`, `_get_name`, `_get_subname`, `_get_concatenated_names`, `_get_concatenated_subnames` | The generated bindings, which read the NodePath's data in place first (see [replaced.md](replaced.md)): a name is copied by adding a reference to its interned data, and the engine is called where it prints an error or fills a cache. `node_path_get_name` takes about 3.7 ns against 10 for the engine call. |
| `name_copy(&n) -> StringName` | A copy of StringName `n`, which you destroy, made in place as the engine's copy constructor makes it: one more reference on its interned data (see [replaced.md](replaced.md)). About 2.8 ns against 12.7 for the engine's constructor; `hold_name` and the Array, Dictionary and NodePath reads copy StringNames this way. |
| `string_copy(&s) -> String` | A copy of String `s`, which you destroy, made in place as the engine's copy constructor makes it: one more reference on its copy-on-write storage (see [replaced.md](replaced.md)). About 2.5 ns against 12.7 for the engine's constructor; the Array, Dictionary and PackedStringArray reads copy Strings this way. |
| `layouts_proven() -> bool` | Whether every layout check at load passed, those of String, StringName, the packed arrays, Array, Dictionary and NodePath. Always true once loaded: when any check fails, the extension logs an engine error naming each failed check and stops the process at load. |
| `array_write(&a) -> []Variant` | The same, writable: about 1.8 ns per int element, against 10.5 ns for `array_set`. Nil for a typed or read-only Array, whose checks a direct write would skip; `array_write_typed` covers typed ones. Every holder of `a` sees the writes, as with `set`. Destroy an element before storing a new one in its place. |
| `array_of(xs) -> Array` | A new untyped Array from an Odin slice, each element converted as `variant` does, in one resize: about 0.9 ns per int, against 13 ns for one `push_back` each. You destroy it, or return it. |
| `array_typed_of(xs) -> TypedArray(T)` | A new Array typed to the slice's element type, as GDScript's `Array[T]`: an integer slice makes `Array[int]`, a float slice `Array[float]`, a slice of an engine class `Array[Node]`, a slice of `^S` for a registered struct `S` the Array of that class, and so on. Built in one resize, as `array_of` is: about 1.4 ns per int, against 13 ns for one `push_back` each. A registered class must register before its first typed Array. The result's Odin type follows the slice: `[]i32` gives `TypedArray(i32)`, which an engine method taking `TypedArray(i64)` takes only as `godot.TypedArray(i64){a.untyped}`. You destroy it, or return it. |
| `array_write_typed(&a, T) -> []Variant` | `array_write` for a typed Array: the slice when `a` is typed exactly to `T` and writable, else nil: about 1.7 ns per int element, against 10 ns for `set`. Store only `T` values in it, since the direct write skips the engine's type check. An `Array[Node]` takes `T` Node, not a subclass, and an Array typed to a script class gives nil. `T` may be `^S` of a registered struct `S`; read an element with `from_variant(^S, &v)`. |
| `dict_items(&d) -> (keys, values)` | A Dictionary's keys and values as two new Arrays in matching order, for reading with `array_read`: about 15 ns per entry to sum the values, against 26 ns for `keys()` and one `get` per key. You destroy both. |
| `dict_get(&d, key) -> (Variant, bool)` | The value `key` maps to, and whether `d` has it; `key` is a `^Variant`, a Variant or any Odin value `variant` converts. One hash lookup, in place where `dictionary_has` looks in place: about 22 ns for an int key, as fast as `dictionary_get`, which cannot tell a missing key from its default. You destroy the value. |
| `dict_get_into(&d, key, &out) -> bool` | The same, writing the value to `out` (which holds nothing): about 20 ns, as it skips copying the result back. |
| `dict_set(&d, key, value) -> bool` | `d[key] = value`, each side a Variant or any Odin value. False when `d` is read-only, or typed and a side does not fit. |
| `variant_get(&v, key) -> (Variant, bool)` / `variant_set(&v, key, value) -> bool` | `v[key]` on any Variant as GDScript reads and writes it: a Dictionary's value, an Array's element, an Object's property, a Vector2's `"x"`. A Dictionary, Array or Object shares its storage, so a set reaches every holder. You destroy what `variant_get` answers. |
| `variant_eval(op, &a, &b) -> (Variant, bool)` | `a op b` as GDScript evaluates it, for any operator in `gde.VariantOperator`: `.ADD`, `.EQUAL`, `.IN`. False when the types do not take it. A unary operator ignores `b`. |
| `variant_iter(&v) -> (Variant_Iter, bool)`, `variant_next(&it) -> (Variant, bool)`, `variant_iter_end(&it)` | Walks any Variant GDScript's `for` walks: `for x in godot.variant_next(&it)`. `variant_iter` is false when `v` cannot be walked. Destroy each value, and end the iterator either way. |
| `variant_call(&v, method, ..args)`, `variant_call_static(type, method, ..args) -> (Variant, gde.CallError)` | A method called by name on any Variant, or a builtin type's static method, such as `Color.html`. |
| `variant_has_method(&v, name)`, `variant_has_member(type, name)`, `variant_has_key(&v, &key) -> (has, valid)` | What a Variant answers to. `has_key` is not valid for a type that takes no keys. |
| `variant_get_named` / `_set_named(&v, name, ...)` | `v.name` for a builtin's member or an object's property. |
| `variant_get_index(&v, i) -> (Variant, valid, in_range)` / `variant_set_index(&v, i, &value) -> (valid, in_range)` | `v[i]`, with a negative `i` counted from the end. `in_range` tells an out-of-range `i` from a `v` that takes no index. |
| `variant_duplicate(&v, deep = false)`, `variant_booleanize(&v)`, `variant_stringify(&v) -> String`, `variant_hash(&v, nested = 0)` | GDScript's `duplicate`, `bool(v)`, `str(v)` and `hash(v)`. |
| `variant_can_convert(from, to, strict = false)` | The engine's `Variant::can_convert`, or `can_convert_strict`. It is wider than `converts`, which follows the rules of a bound call. |
| `dict_of(keys, values) -> Dictionary` | A new untyped Dictionary mapping `keys[i]` to `values[i]`, from two Odin slices of the same length. A repeated key keeps its last value. About as fast as one `set` per entry (58 against 62 ns per int entry), since the engine's hashing dominates. You destroy it, or return it. |
| `dict_typed_of(keys, values) -> TypedDictionary(K, V)` | The same, typed as GDScript's `Dictionary[K, V]`. Each side is a builtin, an engine class, or `Variant` for an untyped side. |
| `TypedArray(T)`, `TypedDictionary(K, V)` | An Array or Dictionary the engine types to `T`, or to `K` and `V`, as GDScript's `Array[T]` and `Dictionary[K, V]`. Each is its container through `using untyped`, so it passes wherever an `Array` or `^Array` (a `Dictionary` or `^Dictionary`) is taken, and `.untyped` names the container itself. An untyped container becomes one only by an explicit `godot.TypedArray(godot.Node){a}`, which states, and does not check, that the engine types `a` to `T`. |

## Strings and names

| Proc | Use |
|---|---|
| `string_of(s: string) -> String` | A new engine String. You destroy it, or return it. |
| `utf8(s: String / StringName / NodePath, allocator) -> string` | Engine text as Odin UTF-8, encoded in Odin from the String's characters read in place (layout checked at load): about 14 ns for a short String, most of it the allocation. A StringName or NodePath goes through a temporary String first. You delete it. |
| `string_of_utf16(units, big_endian = false) -> (String, bool)`, `string_of_utf32(chars)`, `string_of_latin1(bytes)` | A new String from other encodings, which you destroy. UTF-16 honors a byte order mark and is false for an unpaired surrogate. UTF-32 and Latin-1 end at the first 0. On Linux a `wchar_t` is UTF-32, so there is no separate wide form. |
| `utf16(s, allocator) -> []u16`, `utf32(s, allocator) -> []rune`, `latin1(s, allocator) -> []u8` | A String in other encodings, which you delete. UTF-16 is little-endian with no byte order mark. UTF-32 is copied from the characters in place. Latin-1 turns a code point past 255 into a space and logs an error, as the engine does. |
| `intern("literal") -> StringName` | The StringName for a constant, made on the first call and kept for the life of the process. Each later call is one load, about 0.4 ns against 31 ns for `name_of`, so use it inline: `input_is_action_pressed(input, intern("jump"), false)`. Do not destroy it. Safe from any thread. |
| `intern_path("Body/Sprite") -> NodePath` | The same for a constant NodePath: about 0.2 ns against 110 ns for `path_of`. Pass it to `get_node`. Do not destroy it. |
| `intern_text("literal") -> String` | The same for a constant String, such as an editor description or a label passed as a String parameter. Do not destroy it. |
| `temp_text(s: string) -> String` | A new String destroyed when the current call from the engine returns (or the innermost `enter()` scope ends), for passing run-time text, such as `fmt.tprintf` output, to a String parameter without a `defer destroy`. Only inside a call from the engine; asserts otherwise. Do not destroy it or keep it past the call. |
| `temp_texts_live() -> int` | The number of `temp_text` Strings not yet dropped; 0 between calls. For tests. |
| `static_name("literal") -> StringName` | A new StringName the engine keeps for the life of the process, made on each call. `intern` is the cached form. |
| `name_of(s: string) -> StringName` | A new StringName from any Odin text, about 31 ns for a short ASCII name (a hash lookup in the engine). You destroy it, or return it. For a constant, use `intern`. |
| `path_of(s: string) -> NodePath` | A new NodePath, such as `"Body/Sprite"` or `"Body:position"`, parsed each call (about 110 ns). You destroy it, or return it. For a constant, use `intern_path`. |
| `same_name(a, b) -> bool` | StringName equality. Names are interned, so this is one compare. |
| `array_name_at(&array, i) -> StringName` | Element `i` as a StringName, which you destroy. |
| `string_read(&s) -> []rune` | A String's characters as a slice over its storage, read in place: about 0.07 ns per character, against 4.4 ns for `unicode_at`. Valid until `s` changes. Do not write through it. |
| `string_equal(&a, &b) -> bool` | String equality. A String and its copy share storage and answer in about 1 ns; others reject on length from their headers, then compare four characters at a time: about 3.1 ns for a short identifier, against 3.7 for the engine's `==`. |
| `string_equal_text(&s, text) -> bool` | Whether `s` holds the characters of Odin text `text`, compared in place with no String made: about 1.9 ns for a short ASCII identifier, against 20 ns to build a String and use the engine's `==`. Invalid UTF-8 in `text` reads as U+FFFD. |
| `string_begins_with_text(&s, text) -> bool` / `string_ends_with_text(&s, text) -> bool` | Whether `s` starts or ends with Odin text `text`, compared in place: about 1.6 ns for a short ASCII part, against 10.7 for the engine's `String.begins_with` call even with its String cached. ASCII text compares with no branch per character; other text decodes. |
| `string_find`, `string_rfind`, `string_findn`, `string_rfindn` `(&s, what, from) -> i64` / `string_contains`, `string_containsn` `(&s, what) -> bool` / `string_count`, `string_countn` `(&s, what, from, to) -> i64` / `string_begins_with`, `string_ends_with` `(&s, text) -> bool` / `string_casecmp_to`, `string_nocasecmp_to` `(&s, to) -> i64` / `string_replace`, `string_replacen` `(&s, what, forwhat) -> String` / `string_split(&s, delimiter, allow_empty, maxsplit) -> PackedStringArray` | Replace the generated bindings of the engine's String methods of the same names, with the same signatures and answers (see [replaced.md](replaced.md)): both Strings read in place with no engine call, by the rules of the `_text` forms below. A short word found in a 43-character sentence takes about 12 ns for `string_find`, 13 for `string_rfind` and 19 for `string_findn`, against 75, 80 and 700 for the engine calls. `string_nocasecmp_to` takes about 18 ns against 360, `string_replace` 43 against 113, and `string_split` 215 against 336. |
| `string_find_text(&s, text, from = 0) -> i64` / `string_rfind_text(&s, text, from = -1) -> i64` / `string_contains_text(&s, text) -> bool` | The character index of the first `text` in `s` at or after `from` (or the last at or before it, for `rfind`), or -1, searched in place with the engine's rules: a negative `from` counts back from the last place `text` fits, a `from` past that place gives -1, and empty `text` gives -1. The scan tests four characters at a time for the first character of `text`: about 9 ns to find a short word in a 43-character sentence, against 75 to 80 for the engine's `String.find` and `String.rfind` calls, even with their String cached. |
| `string_equal_text_nocase(&s, text) -> bool` / `string_findn_text(&s, text, from = 0) -> i64` / `string_rfindn_text(&s, text, from = -1) -> i64` / `string_containsn_text(&s, text) -> bool` | The same ignoring case, folding each character through the engine's Unicode case tables as `nocasecmp_to`, `findn`, `rfindn` and `containsn` do, so `"\u0130stanbul"` matches `"istanbul"`. ASCII folds with arithmetic, four characters a step, other characters by a table search. About 3.2 ns to compare an 11-character name against 360 for the engine's `String.nocasecmp_to` call, and 14 ns to find a word in a sentence against 700 for the engine's `String.findn` call, both with their String cached. |
| `string_begins_with_text_nocase(&s, text) -> bool` / `string_ends_with_text_nocase(&s, text) -> bool` | Whether `s` starts or ends with `text` ignoring case, folding to lower case as `findn` does: the same answer as `s.to_lower().begins_with(text.to_lower())` with no String made. The engine has no such method. About 2.2 ns for a short ASCII part. |
| `string_count_text(&s, text, from = 0, to = 0) -> i64` / `string_countn_text(&s, text, from = 0, to = 0) -> i64` | How many times `text` appears in `s` between characters `from` and `to`, not overlapping, with case or without: the engine's `count` and `countn`, compared in place on the find scan. As there, `to` 0 means the end, and empty `text`, a negative bound or `from` at or past `to` gives 0. About 13 to 24 ns for a short word in a 43-character sentence, against 85 to 110 for the engine's `String.count` call with its String cached. |
| `string_replace_text(&s, what, forwhat) -> String` / `string_replacen_text(&s, what, forwhat) -> String` | A copy of `s` with every `what` replaced by `forwhat`, both Odin text, as `replace` and `replacen` do. Matches are found in place and the result is written once into a String made at its final length, with no String made for `what` or `forwhat`. About 33 ns to replace a word in a sentence, against 113 for the engine's `String.replace` call with its Strings cached. The caller destroys the result. |
| `string_split_text(&s, delimiter, allow_empty = true, maxsplit = 0) -> PackedStringArray` | The parts of `s` between each Odin text `delimiter`, as `split` gives them, with the same empty-delimiter, `allow_empty` and `maxsplit` rules. The parts are counted first so the array is sized once, keeping the bounds of up to 64 parts so they are not searched for again, and each part is copied straight from `s` without the check a String made from outside characters gets. About 225 ns to split a nine-word sentence on spaces, against 336 for the engine's `String.split` call with its delimiter cached; making the nine Strings is most of both. The caller destroys the result. |
| `string_split_parts(&s, delimiter) -> Split_Parts` / `split_next(&parts) -> ([]rune, bool)` | The parts `split` would give with `allow_empty` true, read one at a time as slices over `s`'s characters: `for part in godot.split_next(&parts)`. No String or array is made, so a parsing loop that never hands its parts to the engine pays only for the search: about 36 ns for the nine words of a sentence, against 225 for `string_split_text`. The slices stay valid until `s` is written or destroyed; `parts.chars[parts.from:]` is the rest after the part just read. |
| `runes_strip_edges(chars, left = true, right = true) -> []rune` / `string_of_runes(chars) -> String` | `runes_strip_edges` trims whitespace (any character up to 32, as `strip_edges` counts it) from either end of a part, as a slice of it, with no String made. `string_of_runes` makes a String from a part once one must go to the engine, copying the characters as they are without the check a String made from outside characters gets. The caller destroys the String. |
| `runes_equal_text(chars, text) -> bool` / `runes_equal_text_nocase(chars, text) -> bool` / `runes_to_int(chars) -> i64` | `string_equal_text` and its case-insensitive form on characters already read, such as a part from `split_next`, and the engine's `to_int` on them: up to the first `.`, every ASCII digit taken and anything else skipped, a `-` before the first nonzero digit flipping the sign, and a value past the 64-bit range clamped (the engine also prints an error there). `runes_to_int` takes about 3.3 ns for `"-12345"` read in place, against 7.6 for the engine's `String.to_int`; the generated `string_to_int` and `string_name_to_int` now call it on the text read in place, and call the engine only where it clamps, so the engine's error is still printed. |
| `runes_to_float(chars) -> f64` | The engine's `to_float` on characters already read, to the same bits: leading space, tab and newline skipped, a sign, digits with at most one `.`, then an exponent, reading stopping at the first character that does not fit. Mantissa digits past 18 are dropped and an exponent past 511 is taken as 511, as there. `runes_to_float` takes about 8.3 ns for `"-123.456e-2"` read in place, against 11 for the engine's `String.to_float`; the generated `string_to_float` and `string_name_to_float` now call it on the text read in place, and call the engine only for an exponent past 511, so the engine's warning is still printed. |
| `runes_is_valid_int(chars) -> bool` / `runes_is_valid_float(chars) -> bool` | The engine's `is_valid_int` and `is_valid_float` on characters already read. `runes_is_valid_int`: an optional sign followed by at least one ASCII digit and nothing else. `runes_is_valid_float`: an optional sign, at least one digit before any exponent, at most one `.` and only before the exponent, then `e` or `E` with an optional sign before its digits. The generated `string_is_valid_int`, `string_is_valid_float` and their `string_name_` forms call these on the text read in place; `is_valid_float` takes about 6.0 ns for `"-123.456e-2"`, against 8.4 for the engine call. |
| `string_of_int(number, base = 10, capitalize_hex = false) -> String` | The engine's `String.num_int64`: a `-` when negative, then the digits in `base` (2 to 36, asserted), letters past 9 lowercase unless `capitalize_hex`. Written straight into the String. About 17 ns for `-1234567` made and destroyed, against 24 for the engine's call. `string_num_int64` answers from it. |
| `string_of_uint(number, base = 10, capitalize_hex = false) -> String` | The engine's `String.num_uint64`: `string_of_int` for a `u64`, with no sign. `string_num_uint64` answers from it. |
| `string_of_float(number, decimals = -1) -> String` / `string_of_real(number, trailing = true) -> String` | The engine's `String.num` and `String.num_real`, the second being what `str` and printing use for a float. `string_of_float` gives `nan`, `inf` or `-inf`, or the number rounded to `decimals` places as C's `%.*f` rounds, with trailing zeros dropped down to one after the `.`. A negative `decimals` asks for the engine's default: 14 places, less the number's power of ten past 10. `string_of_real` writes a whole number in the 64-bit range as `string_of_int` does, adding `.0` when `trailing`. Up to 22 places of a number below about 2^74 are worked in 128-bit integers, and anything larger goes through `core:strconv`. About 52 ns for `-123.456` made and destroyed, against 174 for the engine's call. `string_num` is `string_of_float`. |
| `text_set(names) -> Text_Set(N)` / `string_which(&s, &set) -> int` | The index of the name `s` holds among a fixed `[N]string`, or -1: for mapping a String to an action or command. Each name keys on its length and first and last characters, so a lookup compares one integer per name and the characters of only the names that key matches: about 5 ns over 8 `player_*` names, against 23 for the engine's `==` on each in turn. Build the set once; it holds the names, which must outlive it. |
| `name_set(names) -> Name_Set(N)` / `name_which(name, &set) -> int` / `name_set_destroy(&set)` | The same for a StringName: the index of `name` among a fixed `[N]string`, or -1. The set holds its own reference to each name, so a lookup compares one integer per name: about 0.8 ns over 8 names, against 3.1 for `same_name` with `intern` on each in turn. Build it once, about 31 ns a name, and release it with `name_set_destroy`. |
| `string_write(&s) -> []rune` | The same, writable. A shared String gets storage of its own first. Only on a String you own. |
| `string_append(&s, x)` | Appends Odin text, a String or a rune to `s` in place. Text goes through the engine's UTF-8 parser, as `string_of` does, so the result matches a String built from the same bytes. Only on a String you own. |

## Packed arrays

| Proc | Use |
|---|---|
| `packed_read(&a) -> []E` | A packed array's elements as a slice over its storage, read in place: about 0.05 ns per element in a sum loop, against 2.8 ns for `packed_int64_array_size` and `packed_int64_array_get` each round. Valid until `a` changes. Do not write through it, since the storage may be shared. |
| `packed_write(&a) -> []E` | The same, writable. A shared array gets storage of its own first. Use it only on an array you own, such as a copy made with `packed_<type>_array_new_from_packed_<type>_array`, never on a borrowed parameter. |
| `packed_of(xs) -> PackedX` | A new packed array copied from an Odin slice in one resize and one copy, for any of the ten element types: about 0.14 ns per element, against 2 ns for one `set` each. A String element is copied as a new reference. You destroy it, or return it. |
| `packed_<type>_array_get`, `_has`, `_find`, `_rfind`, `_count`, `_bsearch`, `_size`, `_is_empty` | Replace the generated bindings of the engine's packed array reads of the same names, with the same signatures and answers, out-of-range error included (see [replaced.md](replaced.md)): read in place with no engine call. `find` of an int64 among 64 takes about 5.1 ns against 12.0 for the engine call, `size` 1.2 against 2.4, `get` 1.4 against 1.8. |

## Images and files

| Proc | Use |
|---|---|
| `image_read(img) -> []u8` | An Image's pixel bytes, read in place, laid out as `image_get_format` says. Valid until `img` changes. Do not write through it. |
| `image_write(img) -> []u8` | The same, writable: about 0.6 ns per RGBA8 pixel, against 5 ns for `image_set_pixel`. A texture made from `img` sees the writes only once updated from it. |
| `file_read(f, dst) -> int` | Reads up to `len(dst)` bytes of `f` into `dst` and returns how many it read, without a PackedByteArray: about 470 ns per 4 KiB, against 535 ns for `get_buffer`. |
| `file_write(f, src)` | Writes `src` to `f`. `file_access_get_error` reports a failure. |

## MultiMesh batches

`godot/multimesh.odin` writes every instance of a MultiMesh into one Odin-side float buffer and sends it
to the RenderingServer in one `multimesh_set_buffer` call, instead of one setter call per instance. On
Godot 4.7-stable it takes about 4.3 ns per instance on Forward+ and 5.5 ns on Compatibility, upload
included, against 12 ns for `multimesh_instance_set_transform` from Odin, which uploads later at draw
(`bench/project/multimesh_bench.gd`, by hand, as it needs a window).

| Proc | Use |
|---|---|
| `multimesh_batch_make(multimesh, count, is_2d, colors, custom, allocate, interpolated) -> Multimesh_Batch` | A batch for `count` instances of `multimesh` (a RID: `rendering_server_multimesh_create`, or a MultiMesh resource's `get_rid`). With `allocate`, the default, it sets the multimesh's data to that count and format first. Without it, the multimesh must already hold them, as an editor-made MultiMesh resource does. With `interpolated`, it turns on the multimesh's physics interpolation (below). |
| `multimesh_put_transform(&b, i, t)`, `_transform_2d`, `_origin`, `_origin_2d`, `_color`, `_custom` | One instance's transform, its origin alone (the basis left as last written), its color or its custom data, written to the buffer. |
| `multimesh_put_transforms(&b, first, ts)`, `_transforms_2d`, `_origins`, `_origins_2d`, `_colors`, `_customs` | The same for instances `first ..< first + len(xs)`. They take plain slices, so an `#soa` field serves as `entities.transform[:len(entities)]`, and disjoint ranges may be written from different `run_group` items at once. |
| `multimesh_batch_send(&b, visible = -1, teleport = false)` | Sends the buffer in one call. With `visible` of 0 or more, only that many instances, the first ones, are drawn. Writing for the next frame may start at once: the server copies, and a buffer it still shares is copied first. On an interpolated multimesh, `teleport` draws every instance at its new place from the next frame, with no blend. |
| `multimesh_batch_teleport(&b, i)` | After a send on an interpolated multimesh, draws instance `i` at its new place from the next frame, with no blend: a spawn or a teleport. |
| `multimesh_batch_destroy(&b)` | Frees the buffer. The multimesh keeps what it was last sent. |

The puts assert the batch has the format they write and the range fits. `_check_multimesh_batch` in
test.gd checks the layout headless, and that a buffer the server still holds is not written to.
`multimesh_render_test.gd`, which example/build.sh runs on Forward+, Mobile and Compatibility when a
display is there, checks the buffer the server hands back against the engine's own per-instance
setters.

For instances moved on the physics tick, such as bodies read with the procs of the next section, an
interpolated batch draws smoothly at any frame rate. Each send in `_physics_process` is that tick's
state; the server keeps the tick before it and blends the two by each frame's place between ticks,
as a MultiMeshInstance3D with physics interpolation does. Plain sends serve: no second buffer is
kept on the Odin side. It needs `physics/common/physics_interpolation` on in the project, and sends
from `_physics_process` alone. Send the first fill with `teleport`, or every instance slides up from
the origin over the first tick. `multimesh_interp_test.gd`, run by example/build.sh with the render
test, checks the blend, the first-fill teleport, and a teleport of one instance against another
left to blend.

## Physics bodies

`godot/physics.odin` reads and writes many physics bodies through their direct states. A body's
PhysicsDirectBodyState3D (or 2D) belongs to the body for its whole life, so it is fetched once into a
slice; each read or write after that is one ptrcall, with no RID lookup and no Variant, where
`body_get_state` and `body_set_state` pack each value into one. Reading a transform takes about 7 ns
per body this way, against 22 ns for `body_get_state` from Odin and about 50 ns from GDScript, with
Godot Physics on 4.7 and 4.8 (`bench/project/bench.gd`); with Jolt on 4.8 it is about 18 ns against 38 ns.

| Proc | Use |
|---|---|
| `physics_bodies_make_3d(space, shape, mode, at, out)`, `_2d` | Fills `out` with new bodies of `mode` in `space`, each with `shape` at its origin and body `i` at `at[i]`. A rigid body's basis comes back orthonormalized. |
| `physics_bodies_free_3d(rids)`, `_2d` | Frees each body; its direct state goes with it. |
| `physics_body_states_3d(bodies, states)`, `_2d` | Fills `states` with the direct state of each body. Each body must be in a space. |
| `physics_get_transforms_3d(states, out)`, `physics_set_transforms_3d(states, ts)`, `_2d` | Each body's transform, read into `out` or written from `ts`. |
| `physics_get_linear_velocities_3d(states, out)`, `physics_set_linear_velocities_3d(states, vs)`, `_2d` | The same for linear velocities. |
| `physics_get_angular_velocities_3d(states, out)`, `physics_set_angular_velocities_3d(states, ws)`, `_2d` | The same for angular velocities: a Vector3 in 3D, an `f32` in radians per second in 2D. |
| `physics_apply_central_impulses_3d(states, impulses)`, `_2d` | Applies one impulse to each body's center. |

The value at `i` belongs to the body at `i`, and the lengths must match; sub-slices of both serve for
a range of bodies. A state is only valid while its body exists, so fetch the states again after
freeing a body. With physics on a thread of its own, use them only where the engine allows direct
state access: in `_physics_process` or a state sync callback. A pass over server-only bodies, with no
nodes, pairs with a MultiMesh batch: read every transform, then put it with
`multimesh_put_transforms`. `Bag.physics_mismatches`, which test.gd runs, checks every proc against
the server's own `body_set_state`, `body_get_state` and `body_apply_central_impulse` on a twin of
each body, and that each made body sits where it was asked.

`Swarm` in example/src/swarm.odin puts the two together: a MultiMeshInstance3D that owns `count`
rigid spheres as server RIDs, with no node each, and in `_physics_process` reads their transforms
through direct states into one slice, puts the slice into a Multimesh_Batch, and sends it. The
MultiMeshInstance3D turns on its multimesh's interpolation when physics interpolation is on, so the
spheres draw smoothly between ticks; the first send goes with `teleport`. Per body and tick, on a
real renderer, that costs 7.5 to 8.9 ns with Godot Physics against 51 to 55 ns for `body_get_state`
and `multimesh_instance_set_transform`, and 32 ns against 69 ns with Jolt (`Bench.swarm_ns`, at 1000
and 10000 bodies, in `bench/project/multimesh_bench.gd`). test.gd checks each instance a sync sends
against the server's `body_get_state`.

## Physics joints

`godot/joints.odin` makes, tunes and frees bare PhysicsServer3D joints over slices: one joint RID
per pair of bodies, with no PinJoint3D, HingeJoint3D, SliderJoint3D, ConeTwistJoint3D or
Generic6DOFJoint3D node. Giving each hinge a new upper limit every frame costs, on 4.7-stable,
about 50 cycles a joint against 320 for HingeJoint3D nodes tuned from GDScript, at 1000 joints and
at 10000 alike (on the 4.8 debug build, 46 against 300 at 1000 and 340 at 10000). The numbers are
`perf stat -e cycles:u` over a run of each mode less a run of the same joints left alone, from
`bench/project/joint_bench.gd`, with every joint between the same two static bodies so the solver
does no work.

| Proc | Use |
|---|---|
| `joints_make_3d(type, bodies_a, bodies_b, frames_a, frames_b, out)` | Fills `out` with new joints of `type` (pin, hinge, slider, cone twist or 6DOF), joint `i` between `bodies_a[i]` and `bodies_b[i]`, anchored at `frames_a[i]` and `frames_b[i]` in each body's own space. A pin joint takes only the frames' origins. Any other type fails loudly. |
| `joints_free_3d(joints)` | Frees each joint. |
| `joints_disable_collisions_3d(joints, disable)` | Whether each joint's two bodies may collide with each other. |
| `pin_joints_set_params_3d` / `pin_joints_get_params_3d(joints, param, values)` | A pin joint parameter of each joint. |
| `hinge_joints_set_params_3d` / `hinge_joints_get_params_3d(joints, param, values)` | A hinge joint parameter of each joint. |
| `hinge_joints_set_flags_3d(joints, flag, enabled)` | A hinge joint flag of each joint. |
| `slider_joints_set_params_3d` / `slider_joints_get_params_3d(joints, param, values)` | A slider joint parameter of each joint. |
| `cone_twist_joints_set_params_3d` / `cone_twist_joints_get_params_3d(joints, param, values)` | A cone twist joint parameter of each joint. |
| `generic_6dof_joints_set_params_3d` / `generic_6dof_joints_get_params_3d(joints, axis, param, values)` | A 6DOF joint parameter of each joint, on `axis` of the joint's frame. |
| `generic_6dof_joints_set_flags_3d(joints, axis, flag, enabled)` | A 6DOF joint flag of each joint, on `axis`. |

The lengths must match in every proc, and angles are in radians. The server has no call that takes
many joints at once, so each proc is one call per joint; what it saves is the node's setter and,
from GDScript, the Variant call. Godot Physics on 4.7 cannot read a slider joint's parameters: its
getter checks for a cone twist joint, logs an error and returns 0. 4.8 fixed it. `Bag.joints_place`
and `Bag.joints_done`, which test.gd runs over physics ticks, make two joints of each type, each
between a static anchor and a rigid body hung below it, and set a parameter and a flag through the
bulk setters. A twin of each joint, set through the server's own single calls, must then read the
same through the bulk getters and the server's; the twins are freed before the space steps (the
slider is read back on 4.8 only). Every hung body starts falling at 5 units a second and must stay
within a tenth of a unit of where it started, while a body with no joint must fall.

The same file makes, tunes and frees bare PhysicsServer2D joints: pins, grooves and damped springs,
with no PinJoint2D, GrooveJoint2D or DampedSpringJoint2D node. Giving each spring a new stiffness
every frame costs, on 4.7-stable, about 50 cycles a joint against 960 for DampedSpringJoint2D nodes
tuned from GDScript at 1000 joints, and 1150 at 10000 (on the 4.8 debug build, 45 against 960 and
55 against 1025). The numbers come from the `2d` modes of the same bench, each spring between the
same two static bodies.

| Proc | Use |
|---|---|
| `joints_make_pins_2d(bodies_a, bodies_b, anchors, out)` | Fills `out` with pins, joint `i` holding `bodies_a[i]` to `bodies_b[i]` at `anchors[i]`. A zero `bodies_b[i]` pins the body to the point itself. |
| `joints_make_grooves_2d(bodies_a, bodies_b, groove_starts, groove_ends, anchors_b, out)` | Fills `out` with grooves, each holding `anchors_b[i]` of `bodies_b[i]` on the groove from `groove_starts[i]` to `groove_ends[i]` of `bodies_a[i]`. |
| `joints_make_springs_2d(bodies_a, bodies_b, anchors_a, anchors_b, out)` | Fills `out` with damped springs from `anchors_a[i]` of `bodies_a[i]` to `anchors_b[i]` of `bodies_b[i]`, each at rest at the distance between them. |
| `joints_free_2d(joints)` | Frees each joint. |
| `joints_disable_collisions_2d(joints, disable)` | Whether each joint's two bodies may collide with each other. |
| `joints_set_params_2d` / `joints_get_params_2d(joints, param, values)` | A bias or force parameter of each joint, of any type. |
| `pin_joints_set_params_2d` / `pin_joints_get_params_2d(joints, param, values)` | A pin joint parameter of each joint. |
| `pin_joints_set_flags_2d(joints, flag, enabled)` | A pin joint flag of each joint. |
| `spring_joints_set_params_2d` / `spring_joints_get_params_2d(joints, param, values)` | A damped spring parameter of each joint. |

Unlike the 3D makers, the 2D ones take every point in global coordinates, as the bodies stand when
the joint is made; the server keeps each in its body's own space from then on. A pin's angular
limit, enabled at its default bounds of 0 to 0, turned the test's hung bodies (circles half a pixel
across) to NaN within a few ticks on Godot Physics, so the test sets the bounds wide first. `Bag.joints_place_2d` and
`Bag.joints_done_2d` test the 2D procs as their 3D pair does, with two joints of each type: every
hung body starts falling at 300 pixels a second and must stay within 5 pixels of where it started,
while a body with no joint must fall at least 20.

## Ray casts

`godot/rays.odin` casts many rays through one query object. The caller sets the
PhysicsRayQueryParameters3D (or 2D) once, with its mask, exclusions and flags. Each ray then aims it
with two ptrcalls and reads the engine's answer Dictionary in place into a plain struct. The
Dictionary itself the engine still makes, as no other exposed call casts a ray.

| Proc | Use |
|---|---|
| `physics_intersect_rays_3d(space, query, from, to, out) -> int`, `_2d` | Casts a ray from `from[i]` to `to[i]` for each `i` and writes the answer to `out[i]`, a `Ray_Hit_3D` (or `_2D`): `hit`, `position`, `normal`, `collider` (its RID), `collider_id`, `shape`, and in 3D `face_index`. Returns how many rays hit. `space` is a World3D's `direct_space_state`, or `physics_server3d_space_get_direct_state` of a space. |

The lengths must match. `query` keeps the ends of the last ray. A miss leaves its struct zero, with
`face_index` -1. With physics on a thread of its own, cast only in `_physics_process`.

The cast itself costs most of the time: about 850 ns per ray at 1000 spheres with Godot Physics on
4.7-stable, most of it the broadphase and the engine building the answer. Against that, the batch
takes 892 ns per ray, a new query per ray from Odin takes 907 ns, and the usual GDScript loop,
`create` and `intersect_ray` per ray, takes 1140 ns (`bench/project/bench.gd`). What this proc mainly
gives is the shape: rays and hits as Odin slices. `Bag.ray_mismatches`, which test.gd runs, checks
each answer against the engine's own reading of its Dictionary, with rays that hit and rays that
miss.

## Shape queries

`godot/shapes.odin` runs many shape queries through one PhysicsShapeQueryParameters3D (or 2D), as
`physics_intersect_rays_3d` does for rays. The caller sets the query's shape, margin, mask,
exclusions and flags once; each query moves it with one ptrcall (two for a sweep), and each answer
is read from the engine's Array, Dictionaries or PackedFloat32Array in place into plain structs.

| Proc | Use |
|---|---|
| `physics_intersect_shapes_3d(space, query, at, out, counts) -> int`, `_2d` | Places the query's shape at `at[i]` for each `i` and writes the bodies and areas it overlaps, up to `len(out) / len(at)` of them, as `Shape_Hit`s (`collider`, its RID; `collider_id`; `shape`) from `out[i * len(out) / len(at)]` on, with their count in `counts[i]`. `len(out)` must be a nonzero multiple of `len(at)`. Returns the count of all of them. |
| `physics_cast_motions_3d(space, query, at, motion, out)`, `_2d` | Sweeps the query's shape from `at[i]` along `motion[i]` and writes how far it gets to `out[i]`, a `Shape_Cast`: `safe`, the most of the motion it can travel touching nothing, and `unsafe`, the least at which it touches. Both are 1 when it meets nothing. |

The query itself dominates. Placing a sphere on each of 1000 spheres costs about 455 ns a query on
4.7-stable, with the batch or with the same calls written out from Odin, and about 680 ns from
GDScript with one query object (`bench/project/bench.gd`). The batch saves the GDScript cost and the
answer-reading code; against a hand-written Odin loop it saves nothing measurable. An answer that is
not the shape the procs read stops the process with "odin: unexpected space query answer".
`Bag.shape_mismatches`, which test.gd runs, places and sweeps a sphere on and beside each of 19
static bodies, in 3D and 2D, and checks each answer against the engine's own.

## Areas

`godot/areas.odin` makes bare PhysicsServer areas, one RID per trigger, pickup or sensor, with no
Area3D (or Area2D) node. An Area node hears from the server through a monitor callback, a Callable
the server calls with five Variants per overlap change, and then emits a signal. These areas hear
through a custom Callable of this library instead, which writes each change as an `Area_Event` into
an `Area_Log` the caller owns: no signal, no node, no allocation per event.

Each change costs the main thread, beyond what moving the body costs and with the server's own
pairing included, about 450 cycles at 1000 areas and 810 at 10000 on 4.7-stable with Godot Physics,
against 860 and 1170 for a bare server area whose monitor callback is a GDScript method, and 3650
and 9900 for Area3D nodes whose `body_entered` and `body_exited` reach a GDScript method. A 4.8
debug build gives about 1060 and 3410, 2220 and 3980, and 4490 and 13490. Measured with
`bench/project/area_bench.gd`, by hand: a run that moves a kinematic sphere in or out of each area
every tick, less a run that leaves them still, from the main thread's `cycles:u` in `perf record`.
Whole-process counts mislead here, as the worker threads spin while the main thread works.

| Proc | Use |
|---|---|
| `physics_areas_make_3d(space, shape, at, log, out)`, `_2d` | Fills `out` with new areas in `space`, each with `shape` at its origin and area `i` at `at[i]`, monitoring bodies and areas on its mask, monitorable by other areas, and writing to `log`. |
| `physics_areas_free_3d(rids)`, `_2d` | Frees each area and its callbacks. An area freed while others overlap it writes no event for them. |
| `physics_areas_set_transforms_3d(rids, ts)`, `_2d` | Moves each area. The overlaps it makes or ends are written at the next step. |
| `area_log_events(log)`, `area_log_clear(log)` | The events written since the last clear, as a slice; then empty the log. |

An `Area_Event` names the other body or area (`other`, `other_id`, `other_shape`), the index of the
area in the slice it was made into (`area`) and its shape (`area_shape`), whether the overlap
began (`entered`), and whether the other is an area (`by_area`). `Area_Log.events` is the caller's
storage; a change past its end is not kept, and `dropped` counts it. The log must outlive every area
that writes to it. The server writes while it steps a space, on the physics thread when physics runs
on a thread of its own, so read the log in `_physics_process` and clear it there. Other area
settings (layer, mask, gravity and damping overrides) are the server's own `area_set_*` calls.
test.gd makes areas with bodies in them and two areas that overlap each other, lets physics step,
and checks every entry, then moves the areas apart and checks every exit (`Bag.areas_place`,
`areas_move`, `areas_done`).

## Navigation paths

`godot/navigation.odin` finds many paths through one query object. The engine's `map_get_path`
makes a new NavigationPathQueryParameters3D (or 2D) and a new NavigationPathQueryResult3D per path,
and a GDScript loop that calls `query_path` itself usually does too. Here one query object, whose
map, layers, algorithm, postprocessing and metadata flags the caller sets once, is aimed at each
path in turn with two ptrcalls, run into one result object, and each path's points are copied from
the result's packed array in place into one flat slice the caller owns.

The search itself dominates. On a grid of 1-unit squares on 4.7-stable, a path across 4 squares a
side costs about 1410 ns through the batch, against 1730 for `map_get_path` per path from Odin, 1810
for GDScript reusing one query object and 2050 for GDScript's `map_get_path`; across 16 squares a
side the search is about 17 µs, and the batch saves the same 300 to 600 ns. A 4.8 debug build gives
the same within a few percent. Measured with `bench/project/nav_bench.gd`, best of five rounds.

| Proc | Use |
|---|---|
| `navigation_query_paths_3d(query, result, from, to, points, out)`, `_2d` | Finds the path from `from[i]` to `to[i]` for each `i` through `query` and `result`, writes its points to `points` after the last path's, and where they sit to `out[i]`. Returns how many points were written. |

A `Nav_Path` holds `first` and `count`, where the path's points sit in `points`, `total`, how many
points the path has (above `count` when `points` ran out of room), and `length`, as the engine
measures the whole path. A path not found has no points and length 0. The lengths of `from`, `to`
and `out` must match. `query` keeps the ends of the last path; its other settings stay as the caller
set them, and with `metadata_flags` 0 the engine skips the path's types, RIDs and owner ids. The
query runs on the calling thread and is done when the call returns. The server syncs a map on a
later frame than its regions are set, and a region later than its map, so a map whose
`map_get_iteration_id` is above 0 may still be empty: wait until a point on the region finds it as
`map_get_closest_point_owner`, or for the server's `map_changed` signal. test.gd makes an L of three
squares in 3D and 2D and checks each path against the engine's own `map_get_path`, point for point,
with a points slice too short for the last paths (`Bag.paths_place`, `paths_done`).

## Avoidance agents

`godot/agents.odin` makes bare NavigationServer avoidance agents, one RID per unit of a crowd, with
no NavigationAgent3D (or 2D) node. A NavigationAgent node hears its safe velocity from the server
through an avoidance callback, a Callable the server calls with one Variant per agent each physics
step, and then emits `velocity_computed`. These agents hear through a custom Callable of this
library instead, which writes each safe velocity into an `Agent_Velocities_3D` (or `_2D`) the caller
owns, at the agent's index: no signal, no node, no allocation per agent.

Each agent's velocity costs the main thread, beyond what bare agents with avoidance on and no
callback cost, about 75 cycles a tick at 1000 agents and 87 at 10000 on 4.7-stable, against 372 and
406 for a bare agent whose avoidance callback is a GDScript method, and 884 and 1216 for
NavigationAgent3D nodes whose `velocity_computed` reaches a GDScript method. A 4.8 debug build gives
about 80 and 93, 363 and 416, and 909 and 1329. Measured with `bench/project/agent_bench.gd`, by
hand: 600 ticks of agents in rows 1.2 units apart that press on each other, less the same run with
no callbacks, from the main thread's `cycles:u` in `perf record`, least of three runs.

| Proc | Use |
|---|---|
| `navigation_agents_make_3d(map, at, radius, max_speed, sink, out)`, `_2d` | Fills `out` with new agents on `map`, avoidance on, agent `i` at `at[i]`, writing its safe velocity to `sink.velocities[i]`. |
| `navigation_agents_free_3d(rids)`, `_2d` | Frees each agent and its callback, before the server's next step. |
| `navigation_agents_set_3d(rids, at, velocities)`, `_2d` | Moves each agent and gives it the velocity it wants. The next step writes the safe velocities. |

`Agent_Velocities_3D.velocities` is the caller's storage, as long as the agents; `written` counts the
callbacks since the caller last set it to 0, one per agent per step, which tells a step that ran
from one that did not. It must outlive every agent that writes to it. The server calls the callbacks
on the main thread in its physics step, after `_physics_process`, so the velocities a tick reads are
the step before it's. 3D agents avoid on the xz plane, as the server's default is;
`agent_set_use_3d_avoidance` turns on full 3D. Other agent settings (neighbors, time horizons,
layers, mask, priority) are the server's own `agent_set_*` calls. test.gd sets two agents to close
on each other and one alone, lets the server step, and checks that every step wrote all three, that
the lone one got the velocity it wants and the pair another within its max speed
(`Bag.agents_place`, `agents_done`).

## Server instances

`godot/instances.odin` drives bare RenderingServer instances over slices: one RID per drawn object,
with no node. A MeshInstance3D moved every frame pays for the node's transform propagation and
notification before its instance is told where it is; an instance moved here is told directly. At
10000 objects each moved every frame, on 4.7-stable, that costs about 71 cycles an object against 316
for MeshInstance3D nodes moved from Odin and 1048 for the same nodes moved from GDScript (on the 4.8
debug build, 106, 155 and 780). The numbers are `perf stat -e cycles:u` over a run of each mode less a
run of the same objects standing still, from `bench/project/instance_bench.gd`, by hand, as it needs
a window: frame time there is pinned by the engine's sleep and says nothing.

| Proc | Use |
|---|---|
| `instances_make(base, scenario, out)` | Fills `out` with new instances of `base` (a mesh's RID, or another instanceable resource's) in `scenario` (a World3D's `scenario`), each at the identity transform. |
| `instances_set_transforms(rids, ts)` | Each instance's transform, from `ts`. The lengths must match. |
| `instances_set_visible(rids, visible)` | Shows or hides each instance. |
| `instances_free(rids)` | Frees each instance. |

The server has no call that takes many instances at once, so each proc is one call per instance;
what it saves is the node. For many copies of one mesh, a MultiMesh batch (above) costs less again,
one send for all of them; instances serve where objects differ in mesh, material, layer mask or
visibility. The server keeps no previous transform per instance, so there is no physics interpolation
here. `Bag.instance_mismatches`, which test.gd runs, places each instance and finds it again with
`instances_cull_aabb`, shown and hidden. Headless, a mesh has an empty AABB and culls to nothing, so
the test gives each instance a custom one.

## Server lights

`godot/lights.odin` makes and drives bare RenderingServer lights over slices: one light RID and one
instance RID per light, with no OmniLight3D, SpotLight3D, DirectionalLight3D or AreaLight3D node. The light holds
its look (color, energy, range, angles, shadow settings); its instance holds where it stands, moved
with `instances_set_transforms` (above). Moving each light and setting its energy every frame costs,
on 4.7-stable, about 125 cycles a light against 1515 for OmniLight3D nodes driven from GDScript at
1000 lights, and 320 against 1780 at 10000 (on the 4.8 debug build, 170 against 1455 and 305 against
1700). The numbers are `perf stat -e cycles:u` over a run of each mode less a run of the same lights
standing still, from `bench/project/light_bench.gd`, by hand, as it needs a window.

| Proc | Use |
|---|---|
| `lights_make(type, scenario, lights, instances)` | Fills `lights` with new directional, omni, spot or area lights, with the server's defaults (white, energy 1, range 1, and for an area light a 1 by 1 rectangle, normalized), and `instances` with an instance of each in `scenario`, at the identity transform. Any other type fails loudly. |
| `lights_free(lights, instances)` | Frees each instance, then each light. |
| `lights_set_colors(lights, colors)` | Each light's color. |
| `lights_set_params(lights, param, values)` | Each light's `param` (energy, range, spot angle, attenuation and the rest). |
| `lights_set_negatives(lights, negative)` | Whether each light takes its light away instead of adding it: a negative light of the same color and energy as a light beside it cancels it. |
| `lights_set_cull_masks(lights, masks)` | The render layers each light lights, one bit a layer: it lights an instance whose layers share a bit with the mask. Each starts on every layer. |
| `lights_set_distance_fades(lights, enabled, begins, shadows, lengths)` | Whether each omni or spot light fades with its distance from the camera: from `begins[i]` units out over `lengths[i]` more, and past them it is not drawn; its shadow fades from `shadows[i]` out over the same length. A directional light does not fade. |
| `lights_set_directional_sky_modes(lights, modes)` | What each directional light lights: the scene and the sky, the default; the scene only; or the sky only, drawn into sky shaders and lighting nothing. |
| `lights_set_area_sizes(lights, sizes)` | The width and height of each area light's rectangle, across its instance's X and Y; it shines along -Z. |
| `lights_set_area_normalize_energies(lights, normalize)` | Whether each area light divides its energy by its rectangle's area, so a larger one gives out no more light than a smaller one of the same energy. Each starts normalized. |
| `lights_set_shadows(lights, enabled)` | Whether each light casts shadows. Each starts without. A bare omni light starts in dual paraboloid shadow mode, which the Compatibility renderer does not draw and logs an error for every frame; set it to cube, as an OmniLight3D node starts. |
| `lights_set_shadow_caster_masks(lights, masks)` | The render layers whose instances cast each light's shadows, one bit a layer. Each starts on every layer. |
| `lights_set_reverse_cull_faces(lights, reverse)` | Whether each light's shadows are cast by the faces turned away from it instead of by the faces that face it, the default. The Mobile renderer ignores it. |
| `lights_set_projectors(lights, textures)` | The texture each omni or spot light projects, tinting what it lights; a zero RID projects none. On Forward+ and Mobile a spot light's projector draws only while the light casts shadows; the Compatibility renderer ignores projectors. |
| `lights_set_omni_shadow_modes(lights, modes)` | How each omni light draws its shadows: into two paraboloids, split along the plane through the light across its Z axis, or into a cube. A bare omni light starts dual paraboloid. |
| `lights_set_directional_shadow_modes(lights, modes)` | How each directional light splits its shadow: one orthogonal map over the whole shadow distance, or 2 or 4 splits sharper near the camera. A bare directional light starts orthogonal, where a DirectionalLight3D node starts with 4 splits. |
| `lights_set_directional_blend_splits(lights, blend)` | Whether each directional light blends its shadow splits into each other instead of switching sharply. |
| `lights_set_bake_modes(lights, modes)` | Which global illumination takes in each light: none, static (bakes, and SDFGI as it voxelizes its cascades), or dynamic (SDFGI frame by frame). |
| `lights_set_max_sdfgi_cascades(lights, cascades)` | The last SDFGI cascade each light bounces into, counted from 0; each starts at 2. |

The lengths must match in every proc. The server has no call that takes many lights at once, so each
proc is one call per light; what it saves is the node's setters and transform notifications. The
server has no light getters, so `example/project/light_render_test.gd`, which build.sh runs per
rendering method in a window, reads back what the lights lit: five omni lights over a white plane,
colored red, green and blue, one set to energy 0 and one moved away, each checked at its pixel. A
node light beside them proves the readback works; where it reads nothing, as on Compatibility, the
test reports SKIP. This test and every other readback render test below print their verdict through
`example/project/render_verdict.gd`, which also fails the test when the window drew fewer than half
the frames the scene tree processed. A minimized window, or one whose display has gone to sleep,
keeps processing frames without drawing them, and its readback is a stale frame that could fail or
pass the checks on its own. `example/project/area_light_render_test.gd` looks down on white floors,
each lit by one area light alone through render layers: a bare one at the defaults must light its
floor as an AreaLight3D node does, a 4 by 4 one not normalized must light more near the floor's
edge, and a normalized 4 by 4 one less in the middle than that. Every renderer draws area lights;
the server gives GDExtension no call to set an area light's texture.

The same file makes and drives bare canvas lights, the 2D kind, with no PointLight2D or
DirectionalLight2D node. A canvas light needs no instance: it stands where its own transform puts
it, on the canvas it is attached to. Moving each point light and setting its energy every frame
costs, on 4.7-stable, about 80 cycles a light against 1200 for PointLight2D nodes driven from
GDScript at 1000 lights, and 120 against 1950 at 10000 (on the 4.8 debug build, 80 against 1150 and
25 against 1300). The numbers come from the `2d` modes of the same bench, two runs each, every light
lighting a small white texture over a white rectangle.

| Proc | Use |
|---|---|
| `canvas_lights_make(mode, canvas, texture, lights)` | Fills `lights` with new point or directional canvas lights attached to `canvas`, at the identity transform, with the server's defaults (white, energy 1, texture scale 1). A point light lights only where `texture` covers; pass a zero RID for a directional light. |
| `canvas_lights_free(lights)` | Detaches each light from its canvas, then frees it: freeing an attached directional canvas light leaves it on the canvas's list of directional lights, which the next frame reads. |
| `canvas_lights_set_transforms(lights, ts)` | Where each light stands on its canvas. |
| `canvas_lights_set_colors(lights, colors)` | Each light's color. |
| `canvas_lights_set_energies(lights, energies)` | Each light's energy. |
| `canvas_lights_set_texture_scales(lights, scales)` | How far each point light's texture reaches, as a multiple of its pixel size. |
| `canvas_lights_set_enabled(lights, enabled)` | Whether each light shines. |

`example/project/canvas_light_render_test.gd` reads back what these lit, as the 3D test does: five
point lights over a white rectangle that a CanvasModulate turns black, colored red, green and blue,
one set to energy 0 and one turned off, each checked at its center, with one pixel past the first
light's reach that must stay black. A PointLight2D node beside them proves the readback works.

Bare canvas light occluders cast shadows from those lights with no LightOccluder2D node: each
occluder casts an occluder polygon, which many can share, where it stands on its canvas, for each
light with shadows on. Moving each occluder every frame costs, on 4.7-stable, about 10 ns an
occluder against 205 for LightOccluder2D nodes moved from GDScript at 1000 occluders, and 9.5
against 240 at 10000 (on the 4.8 debug build, 10 against 175 and 8.5 against 235). The shadow
redraw costs far more than the moves and varies between runs, so `bench/project/occluder_bench.gd`
times the moves alone, two runs each, under four shadowed lights.

| Proc | Use |
|---|---|
| `canvas_lights_set_shadows_enabled(lights, enabled)` | Whether each light casts shadows from the occluders on its canvas. |
| `canvas_occluder_polygon_make(shape, closed, cull)` | Makes one occluder polygon of `shape`'s points, closed back to the first when `closed`, `cull` picking which sides cast shadows. Free it with `rendering_server_free_rid` once no occluder uses it. |
| `canvas_occluders_make(canvas, polygon, occluders)` | Fills `occluders` with new occluders attached to `canvas`, each casting `polygon` at the identity transform. |
| `canvas_occluders_free(occluders)` | Frees each occluder, leaving its polygon. |
| `canvas_occluders_set_transforms(occluders, ts)` | Where each occluder stands on its canvas. |
| `canvas_occluders_set_polygons(occluders, polygons)` | The polygon each occluder casts. |
| `canvas_occluders_set_enabled(occluders, enabled)` | Whether each occluder casts. |

`example/project/canvas_occluder_render_test.gd` reads back the shadows: three red point lights
with an occluder bar beside each, which must shadow the rectangle behind it only where the bar is
on and its light has shadows on, while the side away from each bar stays lit. A PointLight2D node
beside them proves the readback works.

`example/project/light_kinds_render_test.gd` reads back the other kinds, each in a view of its
own: a red spot light pointing down must light the plane below it and not 2.5 units aside, and a
green one pointing up must leave the plane black; a blue directional light shining down must light
the plane blue and a red one shining up not at all; and a red directional canvas light must light
the rectangle red while a green one, turned off, adds nothing.

`example/project/light_looks_render_test.gd` reads back a white plane under omni lights seen from
above: a white one with a negative green one of the same energy beside it must light it magenta; a
red one on no render layer, and a red one fading from 2 units off the camera over 1 more, about 12
units off it, must leave it black. In a view of its own, a blue directional light shining down that
lights the sky only must leave the plane black.

`example/project/light_shadows_render_test.gd` reads back a white plane under omni lights in cube
shadow mode, over occluders drawn into shadows only: one casting shadows over a box must leave it
black; one casting only from layer 2, over a box on layer 1, must light it; one casting from faces
turned away from it, over a one-sided plane facing it, must light it, except on Mobile; one
projecting a green texture must light it green, except on Compatibility. In views of their own, an
omni light casting in cube mode past a pole must cast one unbroken shadow where dual paraboloid
mode splits it, and a directional light in 2 splits and one in 4 must shade the plane behind a
pole 0.5 units across that the orthogonal mode is too coarse to see. Blending the splits shows
nowhere a readback can tell, so `lights_set_directional_blend_splits` goes unchecked.

`example/project/light_gi_render_test.gd` reads back, on Forward+ only, a white ceiling that only
light bounced through SDFGI off a box below reaches: a spot light taking no global illumination
must leave it black, and so must one bouncing into cascade 0 only. One taking only static global
illumination, turned off once the bounce settles, must keep it lit, while a dynamic control light
turned off with it fades to black.

## Server lightmaps

`godot/lightmaps.odin` makes bare RenderingServer lightmaps over slices: one lightmap RID and one
instance RID per baked lightmap, with no LightmapGI node, and points geometry instances at them. A
geometry instance shows a lightmap only through `instances_set_lightmaps`, which names the
lightmap's instance, the part of its texture the geometry's UV2 spans, and the layer it reads. Static
geometry needs no probe bounds or probe data; those light dynamic objects: geometry instances with
dynamic GI on and no lightmap of their own. Such an instance whose box stands in a lightmap's probe
bounds takes, as its ambient light, the light the probes hold at its box's middle; under several, it
blends them, or takes an interior one's alone.

| Proc | Use |
|---|---|
| `lightmaps_make(scenario, lightmaps, instances)` | Fills `lightmaps` with new lightmaps, with no textures, and `instances` with an instance of each in `scenario`. |
| `lightmaps_free(lightmaps, instances)` | Frees each instance, then each lightmap. |
| `lightmaps_set_textures(lightmaps, textures, uses_sh)` | The Texture2DArray each lightmap holds, one layer per slice, or four layers to a slice of spherical harmonics when `uses_sh`. |
| `lightmaps_set_baked_exposure_normalizations(lightmaps, exposures)` | The exposure each lightmap was baked at: where the world's camera attributes set an exposure, the lightmap's light scales by that over this. Without camera attributes it changes nothing. |
| `lightmaps_set_probe_capture_data(lightmaps, points, point_sh, tetrahedra, bsp_tree)` | Gives every lightmap the same probe data, as LightmapGIData holds it: the points, 9 spherical harmonics colors a point, the tetrahedra they make, 4 point indices each, and the `LightmapProbeBSPNode` tree that finds a spot's tetrahedron; a sub-slice takes data of its own. |
| `lightmaps_set_probe_bounds(lightmaps, bounds)` | The box each lightmap's probes cover; a new lightmap's is empty, so lights no dynamic geometry. |
| `lightmaps_set_probe_interiors(lightmaps, interiors)` | Whether each lightmap is indoors: a dynamic instance under an interior lightmap takes its light alone, not blended with exterior ones. |
| `instances_set_lightmaps(instances, lightmaps, uv_scales, slices)` | Points each geometry instance at a lightmap's instance, reading the `uv_scales[i]` part of its texture, in 0 to 1, over UV2 0 to 1, from layer `slices[i]`. A zero RID takes it off its lightmap. |

The lengths must match in every proc. `example/project/lightmap_render_test.gd`, which build.sh runs
per rendering method in a window, reads back white planes with UV2 under no light, lit only by a
lightmap whose layer 0 is red on its left half and green on its right, and whose layer 1 is blue: a
plane reading all of layer 0 must show both colors, one reading its left half only red, and one on
layer 1 blue. In a view of its own with camera attributes, a plane reading a lightmap baked at
exposure 2 must show its red dimmed. An unshaded node-drawn plane proves the readback works.

A `LightmapProbeBSPNode` is a plane, normal then distance, and the nodes a point over it and under
it go to; a leaf is `-(t + 1)` for tetrahedron `t`, or `LIGHTMAP_PROBE_BSP_EMPTY_LEAF`.
`lightmaps_set_probe_capture_data` builds the packed arrays once for the whole slice; the server's
probe update speed is one setting for every lightmap, so no proc sets it.
`example/project/lightmap_probe_render_test.gd`, which build.sh runs per rendering method in a
window, reads back white boxes with dynamic GI under no light, lit only by probes: a box under one
red lightmap's probe bounds must show red, one under none nothing, one under a red and an interior
blue lightmap blue alone, and one under a red and an exterior blue lightmap both.

## Server decals

`godot/decals.odin` makes bare RenderingServer decals over slices: one decal RID and one instance
RID per decal, with no Decal node. A decal's look belongs to the decal; where it stands belongs to
its instance, which `instances_set_transforms` (above) moves, and it projects along the instance's
-Y onto the geometry its box holds. The Mobile renderer draws at most 8 decals on one geometry
instance and drops the rest. The Compatibility renderer on 4.7-stable draws no decals.

| Proc | Use |
|---|---|
| `decals_make(scenario, decals, instances)` | Fills `decals` with new decals, with the server's defaults (a 2 by 2 by 2 box, no textures), and `instances` with an instance of each in `scenario`. |
| `decals_free(decals, instances)` | Frees each instance, then each decal. |
| `decals_set_sizes(decals, sizes)` | Each decal's box, full width, height and depth. |
| `decals_set_textures(type, decals, textures)` | Each decal's albedo, normal, ORM or emission texture; a zero RID for none. |
| `decals_set_emission_energies(decals, energies)` | How bright each decal's emission shines. |
| `decals_set_albedo_mixes(decals, mixes)` | How much of each decal's albedo covers what it lands on, 0 to 1. |
| `decals_set_modulates(decals, colors)` | The tint on each decal's albedo and emission. |
| `decals_set_cull_masks(decals, masks)` | The render layers each decal lands on. |
| `decals_set_distance_fades(decals, enabled, begins, lengths)` | Whether each decal fades with camera distance, from `begins[i]` over `lengths[i]`. |
| `decals_set_fades(decals, aboves, belows)` | How each decal fades toward the top and bottom of its box; 0 is full strength to the edge. |
| `decals_set_normal_fades(decals, fades)` | How each decal fades on surfaces turned from its projection, 0 to 1. |

The lengths must match in every proc. `example/project/decal_render_test.gd`, which build.sh runs
per rendering method in a window, reads back white planes, one under each decal. Under a light
straight down, a red albedo decal must draw red out past where the default box ends, one tinted
green must draw green, and ones with no albedo mix, no layers or a distance fade must leave the
plane white. Of two decals with no upper fade, the one with lower fade 1 must draw paler than the one
with none; of two tilted decals, only the one with normal fade 0.999 must leave its plane white. With
no light, an emission decal at energy 0.25 must shine dimmer than one at 1. A Decal node proves
decals draw and the readback works; without it the test prints SKIP, which build.sh takes only from
the Compatibility renderer.

## Server reflection probes

`godot/reflection_probes.odin` makes bare RenderingServer reflection probes over slices: one probe
RID and one instance RID per probe, with no ReflectionProbe node. A probe's look belongs to the
probe; where it stands belongs to its instance, which `instances_set_transforms` moves. The Mobile
renderer reflects at most 8 probes on one geometry instance and drops the rest. The Compatibility
renderer draws no reflection probes. There is no bulk `reflection_probe_set_resolution`: the server
ignores it, since every probe takes its resolution from the reflection atlas.

| Proc | Does |
|---|---|
| `reflection_probes_make(scenario, probes, instances)` | Fills `probes` with new probes, with the server's defaults (a 20 by 20 by 20 box, updated once), and `instances` with an instance of each in `scenario`. |
| `reflection_probes_free(probes, instances)` | Frees each instance, then each probe. |
| `reflection_probes_set_update_modes(probes, modes)` | Whether each probe captures once or every frame. |
| `reflection_probes_set_intensities(probes, intensities)` | How strongly each probe's reflection shows, 0 to 1. |
| `reflection_probes_set_blend_distances(probes, distances)` | How far in from each box's faces its reflection fades out. |
| `reflection_probes_set_ambient_modes(probes, modes)` | Where each probe's ambient light comes from: none, the environment or its own color. |
| `reflection_probes_set_ambient_colors(probes, colors)` | Each probe's ambient color, for the color ambient mode. |
| `reflection_probes_set_ambient_energies(probes, energies)` | How bright each probe's ambient color shines. |
| `reflection_probes_set_max_distances(probes, distances)` | How far each probe captures; it always reaches its box faces, so this only reaches past them. |
| `reflection_probes_set_sizes(probes, sizes)` | Each probe's box, full width, height and depth; only geometry inside it reflects the probe. |
| `reflection_probes_set_origin_offsets(probes, offsets)` | Where each probe captures from, off its instance's origin; the box stays put. |
| `reflection_probes_set_as_interiors(probes, interiors)` | Whether each probe is indoors, capturing no sky or background. |
| `reflection_probes_set_box_projections(probes, enabled)` | Whether each probe projects its reflection onto its box. |
| `reflection_probes_set_shadows(probes, enabled)` | Whether each probe's capture draws shadows. |
| `reflection_probes_set_cull_masks(probes, masks)` | The render layers each probe captures. |
| `reflection_probes_set_reflection_masks(probes, masks)` | The render layers each probe lends its reflection to. |
| `reflection_probes_set_mesh_lod_thresholds(probes, thresholds)` | How coarse a mesh LOD each probe's capture may draw, in pixels. |

The lengths must match in every proc. `example/project/reflection_probe_render_test.gd`, which
build.sh runs per rendering method in a window, reads back 3 by 3 planes, one under each probe, most
of them mirrors under a red ceiling. It checks each setter by what the mirror shows: full red from
the plain probe and a dimmer red at intensity 0.25; black from a probe that captures no ceiling
layer, lends to no layer, sits in a box that misses its plane or captures from above its ceiling;
red past a short box only with max distance 10; a dimmer edge with blend distance 3; red on one side
only with box projection; blue ambient on rough planes, dimmer at energy 0.25; the old color from a
probe that updates once and the new one from a probe that updates always after the ceiling changes;
no background from an interior probe; the background through a ceiling whose coarse LOD is empty at
LOD threshold 1e6; and a dark ceiling, shadowed by the mirror, only from the probe that captures
shadows. A ReflectionProbe node proves probes draw and the readback works; without it the test
prints SKIP, which build.sh takes only from the Compatibility renderer. Reflection probes on
4.7-stable leak 7 Texture RIDs per view at exit (engine issue #122461); build.sh drops that one
warning on 4.7-stable alone.

## Server fog volumes

`godot/fog_volumes.odin` makes bare RenderingServer fog volumes over slices: one fog volume RID and
one instance RID per volume, with no FogVolume node. A volume's look belongs to the volume; where it
stands belongs to its instance, which `instances_set_transforms` moves. Fog volumes draw only in the
volumetric fog of the Forward+ renderer, in a view whose environment has volumetric fog on; the
Mobile and Compatibility renderers draw none.

| Proc | Does |
|---|---|
| `fog_volumes_make(scenario, volumes, instances)` | Fills `volumes` with new fog volumes, with the server's defaults (a 2 by 2 by 2 box, the default fog material: density 1, white albedo, no emission), and `instances` with an instance of each in `scenario`. |
| `fog_volumes_free(volumes, instances)` | Frees each instance, then each volume. |
| `fog_volumes_set_shapes(volumes, shapes)` | Each volume's shape: an ellipsoid, cone or cylinder fitting its box, the box itself, or the whole world. |
| `fog_volumes_set_sizes(volumes, sizes)` | Each volume's box, full width, height and depth. |
| `fog_volumes_set_materials(volumes, materials)` | Each volume's FogMaterial or fog ShaderMaterial, or an empty RID for the default. |

The lengths must match in every proc. `example/project/fog_volume_render_test.gd`, which build.sh
runs per rendering method in a window, looks down through volumetric fog of density 0, so only the
volumes draw, each by its material's emission. It sets the server's fog froxels to 256 by 64 with
no filter, so a volume's edge lands within a unit of where it is. A red 5 by 5 box must draw red
2.1 off its middle, which the default 2-wide box does not reach; a red 5 by 5 ellipsoid must draw
nothing there; a blue volume at the default size must draw blue at its middle and nothing 1.6 off
it. A FogVolume node proves fog draws and the readback works; without it the test prints SKIP,
which build.sh takes only from the Mobile and Compatibility renderers.

## Server occluders

`godot/occluders.odin` makes bare RenderingServer occluders over slices: one occluder RID and one
instance RID per occluder, with no OccluderInstance3D node. An occluder's mesh belongs to the
occluder; where it stands belongs to its instance, which `instances_set_transforms` moves. An
occluder draws nothing: it hides from a view the geometry it fully covers, only in a viewport with
occlusion culling on, under any renderer.

| Proc | Does |
|---|---|
| `occluders_make(scenario, occluders, instances)` | Fills `occluders` with new occluders, with no mesh, and `instances` with an instance of each in `scenario`. |
| `occluders_free(occluders, instances)` | Frees each instance, then each occluder. |
| `occluders_set_mesh(occluders, vertices, indices)` | Gives every occluder the same mesh, the triangles `indices` makes of `vertices`; a sub-slice takes a mesh of its own, and an empty mesh hides nothing. |

The lengths of `occluders` and `instances` must match; `indices` must make whole triangles of
`vertices`. `occluders_set_mesh` builds the packed arrays once for the whole slice.
`example/project/occluder_render_test.gd`, which build.sh runs per rendering method in a window,
looks down, with occlusion culling on, on red planes, one under each occluder: the plane under a
4 by 4 occluder must be hidden, and the planes under an occluder given a 1 by 1 mesh, or no mesh,
after it must show. It reads back after 16 frames, past the 9 the server waits with an instance
covered before it hides it. An OccluderInstance3D node proves culling runs and the readback works;
without it the test prints SKIP, which build.sh takes from no renderer.

## Server visibility notifiers

`godot/visibility_notifiers.odin` makes bare RenderingServer visibility notifiers over slices: one
notifier RID and one instance RID per notifier, with no VisibleOnScreenNotifier3D node. A
notifier's box and callbacks belong to the notifier; where it stands belongs to its instance, which
`instances_set_transforms` moves. A notifier draws nothing: the server calls its enter callback on
the first frame its box lands in some camera's view, and its exit callback on the first frame no
camera sees it after that, under any renderer.

| Proc | Does |
|---|---|
| `visibility_notifiers_make(scenario, notifiers, instances)` | Fills `notifiers` with new notifiers, with an empty box and no callbacks, and `instances` with an instance of each in `scenario`. |
| `visibility_notifiers_free(notifiers, instances)` | Frees each instance, then each notifier. |
| `visibility_notifiers_set_aabbs(notifiers, aabbs)` | Each notifier's box, in its instance's space. |
| `visibility_notifiers_set_callbacks(notifiers, enters, exits)` | What each notifier calls, with no arguments, as it comes into view and leaves it. |

All slices passed together must have the same length. The server keeps a copy of each Callable, so
the caller destroys its own once `visibility_notifiers_set_callbacks` returns.
`example/project/visibility_notifier_render_test.gd`, which build.sh runs per rendering method in a
window, places four notifiers, three in an orthographic camera's view and one out of it: the three
must each call their enter callback once and none its exit callback. Moving one out of view must
then make it alone call its exit callback, once. Every renderer must pass.

## Server cameras

`godot/cameras.odin` makes bare RenderingServer cameras over slices: one camera RID per camera, with
no Camera3D node. A camera draws nothing until a viewport is attached to it, and a viewport draws
through the camera attached to it last. A viewport with a current Camera3D node attaches that
node's camera whenever its current camera changes, so attach a bare camera to a viewport (a
SubViewport's `get_viewport_rid()`) with no Camera3D in it.

| Proc | Does |
|---|---|
| `cameras_make(cameras)` | Fills `cameras` with new cameras: perspective, 75 degrees tall, from 0.05 to 4000 units out, at the identity transform, seeing every layer, with no environment or camera attributes. |
| `cameras_free(cameras)` | Frees each camera. Detach the viewports that use them first. |
| `viewports_attach_cameras(viewports, cameras)` | Attaches each viewport to its camera; an empty RID detaches it. |
| `cameras_set_transforms(cameras, transforms)` | Where each camera stands; it looks down its -Z with +Y up. |
| `cameras_set_perspectives(cameras, fovs, nears, fars)` | A perspective projection, `fovs[i]` degrees tall, from `nears[i]` to `fars[i]` units out. |
| `cameras_set_orthogonals(cameras, sizes, nears, fars)` | An orthogonal projection, `sizes[i]` units tall. |
| `cameras_set_frustums(cameras, sizes, offsets, nears, fars)` | A frustum projection: a near plane `sizes[i]` units tall, its center shifted by `offsets[i]`. |
| `cameras_set_cull_masks(cameras, masks)` | The render layers each camera sees. |
| `cameras_set_environments(cameras, environments)` | The environment each camera draws with in place of its world's; an empty RID draws with the world's. |
| `cameras_set_attributes(cameras, attributes)` | The camera attributes (exposure, auto exposure, depth of field) each camera draws with in place of its world's. |
| `cameras_set_use_vertical_aspects(cameras, vertical)` | Whether each camera holds its field of view or size along the view's width, as Camera3D's `keep_aspect` KEEP_WIDTH. |

All slices passed together must have the same length. There is no bulk `camera_set_compositor`.
`example/project/camera_render_test.gd`, which build.sh runs per rendering method in a window, sets
up seven bare cameras (perspective, orthogonal, frustum, a cull mask, an environment, a vertical
aspect and camera attributes) and seven Camera3D nodes the same way over one world; each bare
camera's view must match its node's within 0.02 mean difference a channel, and each setup must
draw other than the perspective one. Every renderer must pass.

## Server voxel GI

`godot/voxel_gis.odin` makes bare RenderingServer voxel GIs over slices: one voxel GI RID and one
instance RID per voxel GI, with no VoxelGI node. A voxel GI's data and look belong to the voxel GI;
where it stands belongs to its instance, which `instances_set_transforms` moves. Only the Forward+
renderer draws voxel GI, only through a perspective camera, and at most 8 voxel GIs in a view; it
drops the rest. Only a VoxelGI node bakes: copy its VoxelGIData through the server's
`voxel_gi_get_*` getters into `voxel_gis_allocate_data`.

| Proc | Does |
|---|---|
| `voxel_gis_make(scenario, gis, instances)` | Fills `gis` with new voxel GIs, with no data and the server's defaults (dynamic range 2, energy 1, propagation 0.5, bias 1.4, normal bias 0, baked exposure 1, not interior, two bounces), and `instances` with an instance of each in `scenario`. |
| `voxel_gis_free(gis, instances)` | Frees each instance, then each voxel GI. |
| `voxel_gis_allocate_data(gis, to_cell_xform, bounds, octree_size, octree_cells, data_cells, distance_field, level_counts)` | Gives every voxel GI the same baked data, as VoxelGIData's `allocate`; a sub-slice takes data of its own. |
| `voxel_gis_set_dynamic_ranges(gis, ranges)` | The brightest light each holds. |
| `voxel_gis_set_propagations(gis, amounts)` | How far each one's light spreads from cell to cell, 0 to 1. |
| `voxel_gis_set_energies(gis, energies)` | How bright each one's light shines. |
| `voxel_gis_set_baked_exposure_normalizations(gis, exposures)` | The camera exposure each was baked at; it shows only through a camera with attributes, the lower the brighter. |
| `voxel_gis_set_biases(gis, biases)` | How far, in cells, each one's lookups start off the surface. |
| `voxel_gis_set_normal_biases(gis, biases)` | How far, in cells, each one's lookups start out along the normal. |
| `voxel_gis_set_interiors(gis, interiors)` | Whether each is indoors, not blending into the ambient light. |
| `voxel_gis_set_use_two_bounces(gis, enabled)` | Whether each bounces its light twice. |

The lengths must match in every proc; `octree_cells` must hold whole 32-byte cells and
`data_cells` 16 bytes for each. `voxel_gis_allocate_data` builds the packed arrays once for the
whole slice. There is no bulk `voxel_gi_set_quality`: the server's quality is one setting for every
voxel GI. `example/project/voxel_gi_render_test.gd`, which build.sh runs per rendering method in a
window, looks down through two views, since one draws at most 8, on ten cells, each a white floor
beside a red wall a sideways sun lights, so a floor shows only the red its voxel GI bounces. A
VoxelGI node bakes one cell; Bag copies its data into a bare voxel GI in each other cell. The one
at the node's defaults must light its floor as the node does; lower energy, dynamic range and
propagation, higher biases and one bounce must each light it less near the wall; interior and a
lower baked exposure must light it more. Without the node's light the test prints SKIP, which
build.sh takes only from the Mobile and Compatibility renderers.

## Server particles

`godot/particles.odin` makes and drives bare RenderingServer GPU particle systems over slices: one
particles RID and one instance RID per emitter, with no GPUParticles3D node. The server hands each
instance's transform to its system as where it emits from, so `instances_set_transforms` (above)
moves emitters; in world coordinates, the default, particles already out stay where they were
emitted. Moving each emitter every frame costs, on 4.7-stable, about 25 ns an emitter against 220
for GPUParticles3D nodes moved from GDScript at 1000 emitters (on the 4.8 debug build, 33 against
195). At 10000 the two land within run-to-run noise of each other (35 against 55 on 4.7, 70
against 50 on 4.8), the particle update of that many systems swamping the moves.
`bench/project/particle_bench.gd` times each frame from the script's `_process` to
`RenderingServer.frame_pre_draw`, which takes in the transform flush where a moved node reaches the
server, less a run of the same emitters standing still, two runs each.

| Proc | Use |
|---|---|
| `particles_make(scenario, process_material, mesh, amount, particles, instances)` | Fills `particles` with new 3D systems, each running `process_material` (a ParticleProcessMaterial's or particles shader's RID), keeping `amount` particles and drawing `mesh` once per particle, and `instances` with an instance of each in `scenario`, at the identity transform. Each starts not emitting, with a lifetime of 1 second. |
| `particles_free(particles, instances)` | Frees each instance, then each system. |
| `particles_set_amounts(particles, amounts)` | How many particles each system keeps out. A changed amount clears the particles it has out. |
| `particles_set_lifetimes(particles, lifetimes)` | How long each particle lives, in seconds. |
| `particles_set_emitting(particles, emitting)` | Whether each system emits; particles already out live out their lifetimes. |
| `particles_restart(particles)` | Clears each system's particles and starts its emission cycle again, so an emitting one emits afresh and a one-shot one bursts again; a stopped one stays empty. GPUParticles3D's and GPUParticles2D's `restart` also start the node emitting. |
| `particles_set_speed_scales(particles, scales)` | How fast each system's particles live: 2 is twice the speed, 0 freezes them. |
| `particles_request_process_times(particles, times)` | Runs each system `times[i]` seconds ahead on its next frame, at speed 1 whatever its speed scale, then goes on as before. GPUParticles3D's `request_particles_process` also turns emitting on; this leaves that to `particles_set_emitting`, so a stopped system moves only the particles already out. |
| `particles_request_process(particles)` | Has each system run a step on the next frame. The server runs a system only when a camera sees its instance, or when asked; one out of sight holds still until asked again, one frame at a time, as GPUParticles3D asks every frame it is visible in the tree. An inactive system is left alone. |
| `particles_get_emitting(particles, out)` | Fills `out` with whether each system is set emitting. |
| `particles_are_inactive(particles, out)` | Fills `out` with whether each system is inactive: not emitting, and run for over 1.2 lifetimes, at its speed scale, since it stopped or never started. The server neither runs nor draws an inactive system; setting it emitting starts it afresh. |
| `particles_get_current_aabbs(particles, out)` | Fills `out` with the box around each system's live particles, relative to its emission transform, grown by half the longest side of its largest draw pass mesh, as GPUParticles3D's `capture_aabb` reads it. Each read stalls for the GPU's particle buffer: for tools and tests. Compatibility fails on a system the server has never run. |
| `particles_set_one_shots(particles, one_shot)` | Whether each system emits for one cycle only, a lifetime long, as the nodes' `one_shot` say; the particles out live out their lifetimes. `particles_restart`, or emitting turned back on, runs another cycle. |
| `particles_set_pre_process_times(particles, times)` | How many seconds each system runs ahead when it starts afresh: when made, restarted, or given a new amount, fixed fps or trail setting, at its fixed fps or 30 steps a second and at speed 1. A system not emitting then runs nothing out. |
| `particles_set_explosiveness_ratios(particles, ratios)` | How much of each cycle's particles come out together, from 0, spread over the lifetime, to 1, all at its start. |
| `particles_set_randomness_ratios(particles, ratios)` | How far, from 0 to 1, each particle's emission is pushed later within its share of the cycle, by a fraction taken anew each cycle. |
| `particles_set_amount_ratios(particles, ratios)` | The share of each system's amount that emits, from 0 to 1, without clearing the particles out as a new amount does. A ParticleProcessMaterial drops each particle with the chance of `1 - ratio`; a particles shader reads it as AMOUNT_RATIO. |
| `particles_set_fixed_fps(particles, fps)` | How many steps a second each system runs at, whatever the frame rate; 0 runs one a frame. A bare system starts at 30. A change clears the particles out and starts afresh. |
| `particles_set_interpolations(particles, interpolate)` | Whether each system draws its particles moved on by their velocities between fixed-fps steps; otherwise they stand still from step to step. A bare system starts with it on. |
| `particles_set_fractional_deltas(particles, fractional)` | Whether a particle emitted within a step runs only the part of the step after its emission time, keeping particles emitted apart in time apart in space. A bare system starts with it off, where the nodes start with it on. |
| `particles_set_interp_to_ends(particles, factors)` | How far, from 0 to 1, each system's particles are pulled toward the end of their lives every step; 1 sets them there at once. A ParticleProcessMaterial shows them as its curves and ramps have them at that age; a particles shader reads it as INTERPOLATE_TO_END. |
| `particles_set_draw_orders(particles, orders)` | The order each system draws its particles in, which shows where they overlap under a material that writes no depth: by index, the default; by lifetime, oldest first, so the newest shows on top; by reverse lifetime, newest first; or by view depth, farthest first. |
| `particles_set_transform_aligns(particles, aligns)` | How each system turns its particles' bases as it draws them, keeping their scale: not at all, the default; z toward the camera; y along the velocity; both; or one axis kept, turning about it to face the camera. |
| `particles_set_transform_align_axes(particles, axes)` | Which axis, x or y (the default), a local-billboard system keeps. Forward+ and Mobile also turn it along the velocity under y-to-velocity alignment; Compatibility does not. |
| `particles_set_transform_align_channel_filters(particles, filters)` | Which CUSTOM channel, in radians, a z-billboard system turns each particle by about the view axis: x, the default, where a ParticleProcessMaterial keeps its angle, y, z, w, or none. |
| `particles_set_collision_base_sizes(particles, sizes)` | How large each system's particles are to its colliders, in units, as GPUParticles3D's `collision_base_size` says: a particle touches a sphere when its middle comes within that distance of the surface. Starts at 0.01; a process material's collision scale scales it by particle scale. |
| `particles_set_emitter_velocities(particles, velocities)` | How fast each system's emitter moves, which a process material's inherit velocity ratio adds to each particle's velocity as it is emitted. The nodes work it out from how far they moved each frame; a bare system keeps the last one given. A 2D system takes x and y. |
| `particles_set_local_coordinates(particles, local)` | Whether each system runs in local coordinates, the nodes' `local_coords`: its particles already out then move with its instance or item, where in world coordinates, the default, they stay where they were emitted. |
| `particles_set_draw_pass_counts(particles, counts, poses)` | How many meshes each system draws per particle, at least 1, the nodes' `draw_passes`: pass 0 is the mesh `particles_make` gave, and each further pass draws its own mesh over the same particles. Then resets the trail bind poses to `poses`, as `particles_set_draw_pass_meshes` does. |
| `particles_set_draw_pass_meshes(particles, pass, meshes, poses)` | The mesh each system draws in draw pass `pass`, which must be below its count; a zero RID draws nothing there. `poses` are the trail bind poses of the trail mesh the systems draw, or none. The server's draw pass setters do not tell the systems' instances, which would go on drawing the old meshes; resetting the bind poses does, which is how GPUParticles3D gets away with it, so this resets them too. |
| `particles_set_trails(particles, enabled, lifetimes)` | Whether each system draws trails, and how many seconds of each particle's path a trail covers, from 0.01 to 10, the nodes' `trail_enabled` and `trail_lifetime`. Either change clears the particles the system has out. A trail bends a TubeTrailMesh or RibbonTrailMesh whose material has `use_particle_trails` on along the path, through the bind poses. The Compatibility renderer draws no trails. |
| `particles_set_trail_bind_poses(particles, poses)` | Gives every system the trail bind poses `poses`, one per section boundary of its trail mesh. GPUParticles3D reads them off the mesh, which an extension cannot. |
| `particle_trail_bind_poses(section_length, poses)` | Fills `poses` with the bind poses of a TubeTrailMesh or RibbonTrailMesh of `len(poses) - 1` sections each `section_length` long, as the mesh would give them. |
| `particles_set_visibility_aabbs(particles, aabbs)` | Sets each system's visibility box, in its own space, GPUParticles3D's `visibility_aabb`. The server's default is 8 units wide around the emitter; particles that go further vanish when that box is out of view. |
| `particles_set_subemitters(particles, subemitters)` | Sets the system each system's particles spawn particles in, as its process material's sub-emitter mode says, GPUParticles3D's `sub_emitter`. A zero RID detaches; a system must not be its own. A sub-emitter stops its own emission and clears the first time it is handed particles. None on the Compatibility renderer. |
| `particles_emit(particles, flags, transforms, velocities, colors, customs)` | Emits one particle from each system, GPUParticles3D's `emit_particle`, taking what the `Particle_Emit_Flags` name from the value at each index: transform (in world space unless the system runs in local coordinates), velocity, color, custom data. A slice `flags` does not name must be empty, each other as long as `particles`. Stops and clears a system's own emission. Nothing on the Compatibility renderer. |

The lengths must match in every proc. Every amount must be at least 1, as GPUParticles3D demands, and
the procs fail loudly on less: the server makes a system with none, and on 4.8 Forward+ one that
emits so dies of a divide by zero in the next frame's particle update.

`example/project/particles_render_test.gd` reads back what four still systems drew, red unshaded
boxes over black seen from above: the three started must draw over themselves and the one never
started nothing; once the three are stopped, the one whose particles live 0.2 seconds must be gone
0.6 seconds later while one whose particles live 100 remains, and the other, given a new amount as
it stops, must be cleared. A GPUParticles3D node beside them
proves the readback works.

`example/project/particle_timing_render_test.gd` reads back four emitters each sending one box
right at 2 units a second: once the first is frozen at speed 0, the second sped to 3 and the third
run 3 seconds ahead, the first's box must not move, the second's must go about 3 times as far as
the fourth's, at speed 1, and the third's must lead the fourth's by about 6 units.
`example/project/particle_cycles_render_test.gd` reads back five emitters sending boxes right at 1
unit a second, each with one emission setting. Early on, the one-shot, explosive and random ones
must have a box half a unit out, the one preprocessed 3 seconds must have its box 3 units further,
and the one with an amount ratio of 0 must draw nothing. About 2.3 seconds in, where each of the
first three would otherwise have a fresh box a third of a unit out, none may; the explosive one's
two boxes must lie together, the preprocessed one's must still lead by 3 units, and the amount
ratio 0 one must still draw nothing.
`example/project/particle_steps_render_test.gd` reads back four emitters sending boxes right at 1
unit a second. Read every frame for a second, the box of one at 2 fixed steps a second, not
interpolated, must stand at 3 places at most, and that of one at 2 steps interpolated at 6 or more.
At 2.5 seconds, one at 1 step a second with fractional deltas must have its second box half a unit
clear of its first, and one interpolated to the end of its life under a scale curve ending at 0
must draw nothing.

`example/project/particle_orders_render_test.gd` reads back seven emitters seen from above. Three
draw a bar 2 units long along its y, turned 90 degrees by the process material's angle: aligned y
to velocity, it must lie along x; as a local billboard keeping x, and as a z billboard turned by no
CUSTOM channel, it must stand up the screen. Four draw two overlapping cubes rising toward the
camera under a blended material that writes no depth, red for the first half of their lives and
green for the second, the second emitted a second after the first: the cube drawn last must show
the colour each draw order puts on top, at 1.5 seconds and again at 2.5, after the first has been
emitted anew.

`example/project/particle_queries_render_test.gd` reads back seven emitters 1.5 seconds in. The
server must say the one set emitting is emitting and not inactive, and the one never set emitting
the reverse. One out of the camera's sight, sending its particle right at 1 unit a second and
asked to run every frame, must have a current box reaching over 1 unit right. Of two whose
particles vanish on contact beside a sphere 1.5 units off, the one 2 units large to colliders must
draw nothing and the one at the starting size red; of two inside a sphere, the one whose sphere
acts on no render layer must draw red and the other nothing.

`example/project/particle_emission_render_test.gd` reads back four emitters each emitting one
still box under a process material that hands each particle its emitter's whole velocity: once the
first two are moved 6 units, the first's box, in world coordinates, must stay where it was emitted
and the second's, in local coordinates, must go with its emitter; the third's, its emitter given a
velocity of 2 units a second, must leave the emitter going right, and the fourth's, its emitter
still, must stay on it.

`example/project/particle_draw_render_test.gd` reads back three emitters, each emitting one
particle: once the first's mesh is swapped for a green box, the second given a second draw pass
drawing that box, and the third's trails turned on, the first must draw green, the second green
past the edge of its first mesh, and the third's tube mesh, its particle moving at 4 units a second,
must stretch over 2.5 to 4.5 units of the path its 1-second trail covers. Its process material
aligns each particle's Y with its path, so that bind poses in the wrong place stretch the tube past
5 units, as seen from above. The Compatibility renderer, which has no trails and warns when asked for
them, gets none and skips the trail check.

`example/project/particle_subemit_render_test.gd` reads back two emitters that spawn particles into
sub-emitters, which send green boxes right: once the first is linked to its sub-emitter and the
second detached from its own, green must lie right of the first and not the second. Two more
emitters, placed off the view, are handed one particle each: one at a given position, which must
stand there, one with a position and a velocity, which must have gone that far a second on. Both
lie inside the visibility boxes the test gives those emitters, without which they go undrawn. The
Compatibility renderer, which has neither sub-emitters nor emitting, skips the test.

Bare particle colliders and attractors stand in for GPUParticlesCollisionSphere3D,
GPUParticlesCollisionBox3D, GPUParticlesCollisionHeightField3D, GPUParticlesCollisionSDF3D,
GPUParticlesAttractorSphere3D, GPUParticlesAttractorBox3D and GPUParticlesAttractorVectorField3D
nodes: one collision RID and one instance RID each. A collider acts on the 3D particles that touch it, as
their process material's collision mode says (bounce, stop, or vanish on contact). An attractor
pulls the particles inside it toward its center, or along its instance's -Z as its directionality
goes to 1, with a pull of its strength times `(1 - d)` raised to its attenuation, where `d` is how
far out toward its edge a particle is. A height field takes in, from above, the geometry inside
its box on the render layers its mask names, and a particle in the box collides where it lies
under that height; each system collides with one height field at most. An SDF collider reads a
3D texture over its box whose red channel is the signed distance to the surface, in units, 0 or
below inside, and a vector field attractor reads a 3D texture over its box whose color `c` pushes
along the instance's axes by `2c - 1` times its strength; both start with no texture, and the
Compatibility renderer has neither. The server takes the
geometry in when the height field's instance moves or its box changes, and when told to, but not
when the geometry moves. `instances_set_transforms` moves every kind and `instances_set_visible`
turns them off and on, as for emitters.

| Proc | Use |
|---|---|
| `particle_colliders_make(type, scenario, colliders, instances)` | Fills `colliders` with new sphere or box colliders or attractors (`PARTICLES_COLLISION_TYPE_SPHERE_COLLIDE`, `_BOX_COLLIDE`, `_SPHERE_ATTRACT`, `_BOX_ATTRACT`, `_HEIGHTFIELD_COLLIDE`, `_SDF_COLLIDE` or `_VECTOR_FIELD_ATTRACT`; other types fail loudly) and `instances` with an instance of each in `scenario`, at the identity transform. Each starts with a radius of 1 or half extents of 1, an attractor with a strength of 1, an attenuation of 1 and a directionality of 0, and a height field with a resolution of 1024 and a mask of the first 20 render layers. |
| `particle_colliders_free(colliders, instances)` | Frees each instance, then each collider. |
| `particle_colliders_set_sphere_radii(colliders, radii)` | Each sphere's radius, in units. |
| `particle_colliders_set_box_extents(colliders, extents)` | Each box's, height field's, SDF's or vector field's half extents, in units: half the node's size. A height field takes the geometry in anew. |
| `particle_height_fields_update(height_fields)` | Has each height field take in the geometry anew, as after the geometry moved. |
| `particle_height_fields_set_resolutions(height_fields, resolutions)` | Each height field's texture size, `PARTICLES_COLLISION_HEIGHTFIELD_RESOLUTION_256` to `_8192` (others fail loudly), then takes the geometry in anew at that size. |
| `particle_height_fields_set_masks(height_fields, masks)` | The render layers each height field takes in, one bit a layer from layer 1, then takes the geometry in anew, which the node leaves to its next update. |
| `particle_colliders_set_cull_masks(colliders, masks)` | The render layers whose systems each collider, attractor or field acts on, one bit a layer: a system feels it when its instance's layers share a bit with the mask. Each starts on every layer. |
| `particle_colliders_set_field_textures(colliders, textures)` | Each SDF collider's or vector field's 3D texture. The caller keeps the textures alive. Forward+ and Mobile take a system's field textures in once and again only when one of them is freed, so free a collider's old texture after setting its new one. |
| `particle_attractors_set_strengths(attractors, strengths)` | Each attractor's pull at its center, in units a second squared; negative pushes. |
| `particle_attractors_set_attenuations(attractors, attenuations)` | How fast each attractor's pull falls off toward its edge: the power `1 - d` is raised to. |
| `particle_attractors_set_directionalities(attractors, directionalities)` | From 0, pulling toward the center, to 1, pushing along the instance's -Z. |

`example/project/particle_colliders_render_test.gd` reads back four emitters whose particles vanish
on contact: one under a box must draw nothing and three beside a small sphere, a small box or
nothing must draw red; once the box moves to the emitter that had none and the sphere and the
other box grow to reach theirs, only the emitter the box left must draw red.
`example/project/particle_attractors_render_test.gd` reads back four emitters whose particles are
damped, under attractors at strength 0 that each emitter must still draw red over; once they pull
at 100, the particles under a sphere and a box 2 units off must have moved to their centers, the
one under a sphere of directionality 1 must have been pushed off it, and the one under a box of
attenuation 30, which all but zeroes the pull 2 units out, must have stayed.
`example/project/particle_height_fields_render_test.gd` reads back four emitters whose particles
vanish on contact, over height fields and walls on a layer the camera does not draw: at first the
one whose height field takes in its wall must draw nothing, and the one whose mask leaves its wall
out, and the two whose walls stand away, must draw red. Once both walls move in and the first
height field's resolution drops, the second's mask takes in its wall and the third is told to take
the geometry in, only the fourth, not told, must still draw red.
`example/project/particle_fields_render_test.gd` reads back three emitters whose particles vanish
on contact: one in an SDF collider whose texture lies all outside must draw red and one in an SDF
whose texture lies all inside must not, and the third, in a vector field pushing nowhere, must
draw nothing 1 unit beside itself. Once the first SDF's texture is swapped for one all inside and
its old one freed, the second's for one all outside with its old one kept, and the vector field's
for one pushing along -x, the first must draw nothing, the second, still reading its old texture,
nothing, and the third's particles must lie 1 unit left of it. The Compatibility renderer skips
the test.

Bare 2D systems, the GPUParticles2D kind, draw on a canvas item each. The server does not hand an
item's transform to its system, so `canvas_particles_set_transforms` sets both, as the node does:
the item's transform, and the same transform as the system's emission transform. Moving each 2D
emitter every frame costs, on 4.7-stable, about 44 ns an emitter against 275 for GPUParticles2D
nodes moved from GDScript at 1000 emitters, and 65 against 340 at 10000 (on the 4.8 debug build, 32
against 233 and 58 against 312), timed as above by `bench/project/canvas_particle_bench.gd`, one
run each.

| Proc | Use |
|---|---|
| `canvas_particles_make(canvas, process_material, mesh, texture, amount, particles, items)` | Fills `items` with new canvas items under `canvas` and `particles` with a 2D system drawn on each, running `process_material`, keeping `amount` particles and drawing `mesh`, in pixels, with `texture` (a zero RID for none). Each gets GPUParticles2D's default visibility rect, 100 pixels about its emitter. |
| `canvas_particles_free(particles, items)` | Frees each item, then each system. |
| `canvas_particles_set_transforms(particles, items, ts)` | Where each emitter stands on its canvas; particles already out stay where they were emitted. |

`particles_set_amounts`, `particles_set_lifetimes`, `particles_set_emitting` and `particles_restart`
serve 2D systems too. The items are plain canvas items, so `canvas_items_set_modulates` and `canvas_items_set_visible`
(above) tint and hide each system's particles. `example/project/canvas_particles_render_test.gd`
reads back four 2D systems' white squares, tinted through their items: the three started must draw
over themselves, two tinted red and green, and the one never started nothing; once the three are
stopped, the first moved away and the fourth restarted, the first's particles must stay where they
were emitted, the green one's, which live 0.2 seconds, must be gone, and the fourth's, which live
100, must be cleared. A GPUParticles2D node beside them proves the
readback works.

## Skeleton bones

`godot/skeletons.odin` reads and writes bones over slices, one element per bone: a Skeleton3D's
poses, a Skeleton2D's Bone2D nodes, or a bare 3D or 2D RenderingServer skeleton's bone transforms.
Neither the nodes nor the server have a call that takes many bones at once, so each proc is one
ptrcall per bone; what it saves is GDScript's per-call dispatch and argument packing. On 4.7-stable,
writing a Skeleton3D bone's position, rotation and scale costs about 11.5 ns here against 60 for
GDScript's three `set_bone_pose_*` calls, and reading its global pose 5 ns against 26 for
`get_bone_global_pose`, at 60 bones and at 1000 alike; a 4.8 debug build gives 11.5 against 55, and
7 against 27. The reads are timed on a skeleton whose poses are clean, so the global update itself,
which the first read after a write runs, is not in them. A Bone2D's position, rotation and scale
cost 90 ns here against 175 for GDScript setting the three properties at 60 bones, and 135 against
220 at 1000; 4.8 gives 135 against 195, and 185 against 255. Most of a Bone2D write is the engine's
own: each setter notifies the bone's subtree of the new transform, so the saving per bone is about
the same 60 to 85 ns, and it shrinks as a share as the tree grows. Measured with
`bench/project/skeleton_bench.gd` on a tree of fanout 3, best of five rounds.

| Proc | Use |
|---|---|
| `skeleton_set_bone_positions(skeleton, first, positions)`, `_rotations`, `_scales` | Sets that part of the pose of bones `first` to `first + len - 1`, the value at `i` for bone `first + i`. |
| `skeleton_get_bone_positions(skeleton, first, out)`, `_rotations`, `_scales` | Reads that part of the pose of the same range into `out`. |
| `skeleton_get_bone_global_poses(skeleton, first, out)` | Reads each bone's pose relative to the skeleton, its parents' applied. |
| `server_skeleton_set_bones(skeleton, first, ts)`, `server_skeleton_get_bones` | Sets or reads the skinning transforms of a bare server skeleton's bones. |
| `skeleton_get_bone_nodes_2d(skeleton, first, out)` | Fills `out` with a Skeleton2D's Bone2D nodes from bone `first`, in the skeleton's order. |
| `bones_set_positions_2d(bones, positions)`, `_rotations_2d`, `_scales_2d` | Sets that part of each Bone2D's pose, the value at `i` for `bones[i]`; rotations in radians. |
| `bones_get_positions_2d(bones, out)`, `_rotations_2d`, `_scales_2d` | Reads that part of each Bone2D's pose into `out`. |
| `server_skeleton_set_bones_2d(skeleton, first, ts)`, `server_skeleton_get_bones_2d` | Sets or reads the skinning transforms of a bare 2D server skeleton's bones. |

The range must lie within the skeleton's bones; the procs assert it. A pose is set as the engine
keeps it, a position, a rotation and a scale, each with its own setter, so a caller that animates
only rotations sends only rotations. Each setter marks the bone's subtree dirty, once; the skeleton
recomputes global poses when next asked. A bare server skeleton (`skeleton_create`, then
`skeleton_allocate_data`, attached with `instance_attach_skeleton`) takes each bone's final skinning
transform, its global pose times its inverse bind, with no Skeleton3D to compute it. test.gd hands
`Bag.skeleton_mismatches` a chain of three bones and a lone one, and checks each bulk write against
the node's per-bone getters, the reads against the writes, the global poses against the chain worked
out by hand, and a range write against the bones outside it.

A Skeleton2D's bones are Bone2D nodes, each posed by its own Node2D position, rotation and scale, so
the 2D procs take a slice of the nodes, resolved once with `skeleton_get_bone_nodes_2d` while the
skeleton's bones stay as they are, and a slice of values of the same length; the procs assert the
lengths match. A Skeleton2D finds its bones only inside the tree, and its `get_bone_count` is 0
outside it. A bare 2D server skeleton is allocated with `is_2d_skeleton` and attached to canvas items
with `canvas_item_attach_skeleton`. test.gd hands `Bag.skeleton_mismatches_2d` a Skeleton2D of a
chain of three Bone2D and a lone one on its first frame, once the skeleton is in the tree, and checks
the resolved nodes against `get_bone`, the bulk writes against the node getters, the bulk reads
against the writes, and a write to a slice of the bones against those outside it. The headless
renderer keeps no skeleton data, so `skeleton_render_test.gd` runs `Bag.server_skeleton_mismatches`,
which checks a bare 3D skeleton and then a 2D one, on each renderer with a window.

## Canvas items

`godot/canvas_items.odin` is the 2D counterpart of the server instances above: bare RenderingServer
canvas items driven over slices, one RID per drawn 2D object, with no node. A Node2D moved every
frame pays for the node's transform propagation and notification before its item is told where it
is; an item moved here is told directly. At 10000 objects each moved every frame, on 4.7-stable,
that costs about 40 cycles an object against 170 for Sprite2D nodes moved from Odin and 950 for the
same nodes moved from GDScript (on the 4.8 debug build, 40, 230 and 930). The numbers come from
`bench/project/canvas_bench.gd`, by hand, the same way as the instance numbers above.

| Proc | Use |
|---|---|
| `canvas_items_make(parent, out)` | Fills `out` with new items under `parent`: a canvas (a World2D's `canvas`, or a Viewport's through `viewport_attach_canvas`) or another canvas item. Each starts at the identity transform, drawing nothing. |
| `canvas_items_set_transforms(rids, ts)` | Each item's Transform2D, from `ts`. The lengths must match. |
| `canvas_items_set_modulates(rids, colors)` | Each item's modulate, the color its drawing and its children's are multiplied by. The lengths must match. |
| `canvas_items_set_visible(rids, visible)` | Shows or hides each item. |
| `canvas_items_set_visibility_notifiers(rids, areas, enters, exits)` | Gives each item a visibility notifier: `enters[i]` is called, with no arguments, on the first frame `areas[i]`, in the item's own space, lands in a viewport, and `exits[i]` on the first frame it does not after that. The lengths must match; the server copies each Callable. |
| `canvas_items_clear_visibility_notifiers(rids)` | Takes away each item's notifier; one seen when it goes calls no exit callback. |
| `canvas_items_free(rids)` | Frees each item. |

An item draws what it is given once, through the server's `canvas_item_add_*` calls (a texture rect
for a sprite), and keeps drawing it wherever it is moved. Each proc is one server call per item; for
many copies of one texture, a 2D MultiMesh batch costs less again. `example/project/canvas_render_test.gd`,
which example/build.sh runs per rendering method when a display is there, makes 29 items through
`Bag.canvas_place`, moves, tints, hides and shows them, and reads each spot back from a SubViewport.
A node-drawn control square that does not read back makes it print SKIP: on this host's Mesa with
Wayland, the Compatibility renderer hands back an empty image for every viewport.
`example/project/canvas_notifier_render_test.gd` gives four items notifiers, three in a viewport and
one out of it: the three must each call their enter callback once and none its exit callback. Then
one item's notifier is cleared and it and another move out of view: only the other may call its exit
callback, once. Every renderer must pass.

## Worker threads

| Proc | Use |
|---|---|
| `run_task(f, &data) -> id` | Runs `f(&data)` once on the engine's WorkerThreadPool. `f` is a compile-time constant proc. |
| `run_group(f, &data, count) -> id` | Runs `f(&data, i)` for `i` in `0 ..< count`, spread over the pool. `tasks` caps the threads; -1 lets the engine choose. |
| `wait_task(id)` / `wait_group(id)` | Waits for a task or group to finish. Wait before `data` goes out of scope. |
| `parallel_for(f, &data, count, chunk)` | Runs `f(&data, begin, end)` over `0 ..< count` in ranges of `chunk` items, spread over the pool, and waits for all of them. One range runs on the calling thread with no pool round trip. |

Each worker call runs with the core's allocator and that worker thread's own temp allocator, rolled
back when `f` returns. Once a thread's outermost call returns, its temp arena is emptied, down to one
4 MiB block, or to none after a call that needed more, so a large task does not keep its memory. It does not run `enter`: Odin class callbacks and engine calls the engine
does not allow off the main thread must not be made from `f`, and `f` must not touch what the main
thread is changing. A debug build stops with `godot_odin: a run_task or run_group proc called into
an Odin class` when a task does, directly or through an engine call that reaches one; a release
build does not check, and the call races the main thread's temp memory. Queueing and waiting cost the same as the engine's own `add_task` with a
Callable, about 4 µs for one task and 23 ns per group call; `f` itself runs as plain Odin, with no
Variant or Callable in between.

`parallel_for` is the shape for a per-frame pass over flat data: each call gets a whole range, so the
loop inside it runs with no per-item call, and calls that write only their own range of a slice, or
of an `#soa` slice's fields, never overlap. Give each range several microseconds of work, a few
thousand light items, to cover the 23 ns per group call. Moving 1M particles one step (position
plus velocity times the step) takes 0.82 ns per particle in one loop and 0.24 ns with
`parallel_for` in ranges of 16384, on 16 threads in Godot 4.7 and 4.8; the pass is bound by memory,
not by the threads. The one-range path calls `f` with the caller's context, so its temp memory is
the caller's, and a debug build still stops when `f` calls into an Odin class.

## Temp memory and threads

| Proc | Use |
|---|---|
| `enter()` / `leave(mark)` | Marks and rolls back the temp arena. Every engine call into Odin already does this. Call them yourself only from your own `proc "c"` callbacks, after `context = ...`. |
| `temp_used() -> i64` | Bytes the temp arena holds now, for tests that check a call frees its temp. |

## Errors

| Proc | Use |
|---|---|
| `print(format, ..args)` | Prints a formatted line to the engine's output, as GDScript's `print` does. `fmt.println` reaches stdout only, not the editor's Output panel. |
| `error(format, ..args, cause = "")` | `push_error` with the Odin file and line. It shows in the log and the debugger. A `cause`, such as the check that failed, goes beside the text, as `ERR_FAIL_COND_MSG` keeps its condition: the log prints the text, and a Logger and the editor's Errors panel get both. |
| `warn(format, ..args, cause = "")` | `push_warning`, the same way. |
| `script_error(file, line, function, format, ..args, cause = "")` | A `SCRIPT ERROR` placed in a script, such as `"res://player.gd"`, rather than in Odin. For a language or tool that runs scripts of its own. |
| `fail(message, what) -> !` | Stops the process with a message. For a binding the engine lacks. |

The library's context sends Odin's own reporting to the engine too. `core:log` lines go through
`engine_logger`: debug and info as `print`, warnings as `warn`, errors and fatal lines as `error`.
A `panic`, failed `assert` or failed type assertion goes through `assertion_failure`, which logs
it as `error` and stops the process. A failed bounds check skips the context: Odin's runtime prints
its index and range to stderr only, then traps, which the fatal-signal report below catches.

On a fatal signal (SIGSEGV, SIGBUS, SIGILL, SIGFPE), `godot/crash.odin` prints this library's
frames with their Odin file and line to stderr, then hands the signal to the
engine's crash handler, which prints its report as before. The trap that ends a failed assert, a
`panic` or a bounds check raises SIGILL, so those report too, and in a `-debug` build the report of a
bounds check says so. Lines need a `-debug` build. No outside tool runs: at install,
`godot/crash_lines.odin` reads the library's ELF symbol table and DWARF 2 to 5 line table into
memory, and the handler looks the frames up there. A frame in code inlined into its proc, which
`-o:speed -debug` builds have, names the innermost inlined proc with the inlined code's own line,
then one ` (inlined by) <proc> at <file>:<line>` line for each call it was inlined at, outward to
the proc, as `addr2line -i` prints it. Code of no line, such as what the compiler made up, shows
`<file>:?`.

The editor shows none of a game's stderr. So a game the editor runs, under its debugger, also writes
the report to `res://.godot/odin_crash.<library file>.log`, and the editor, which checks for that
file every 60th main loop frame, shows it once in its Output as an error, then renames it to
`.shown`. Any other game, an exported one among them, writes it to
`user://odin_crash.<library file>.log`, names that file on stderr, and keeps it until the next
crash writes over it.

In gdb or lldb, `tools/godot_pretty.py` shows `String`, `StringName`, `NodePath`, `Variant`,
`Array`, `Dictionary` and the packed arrays as their contents, such as `[1, "x", {"k": 3}]`, in
place of their `_opaque` words. `tools/debug.sh gdb|lldb /path/to/godot args...` starts the engine
with it loaded; otherwise `source` it in gdb or `command script import` it in lldb. It reads the
engine's storage as 4.7 lays it out, and shows `<?>` for a value it cannot read.

In VS Code, the CodeLLDB extension loads it from `initCommands`. Set
`"debug.allowBreakpointsEverywhere": true` so breakpoints can go in `.odin` files. Then add this to
`.vscode/launch.json`, with your engine and your copy of the bindings:

```json
{
	"version": "0.2.0",
	"configurations": [{
		"name": "Godot (Odin)",
		"type": "lldb",
		"request": "launch",
		"program": "/path/to/godot",
		"args": ["--path", "${workspaceFolder}"],
		"initCommands": ["command script import ${workspaceFolder}/godot-odin/tools/godot_pretty.py"]
	}]
}
```

With the Microsoft C/C++ extension (`"type": "cppdbg"`, gdb), add
`"setupCommands": [{"text": "source ${workspaceFolder}/godot-odin/tools/godot_pretty.py"}]` instead.

In CLion, a Native Application run configuration starts the engine: set its executable to your
engine and its program arguments to `--path /path/to/your/project`, and leave the build target
empty, since `odin build` makes the library. The Odin Support plugin binds breakpoints in `.odin`
files. CLion's debugger reads `~/.gdbinit` or `~/.lldbinit`, whichever its toolchain uses, so
`source /path/to/godot-odin/tools/godot_pretty.py` in the first, or
`command script import /path/to/godot-odin/tools/godot_pretty.py` in the second, loads the printers.
Rider runs native executables but does not debug them; debug from a terminal with `tools/debug.sh`.

## Generated bindings

| Pattern | Example |
|---|---|
| Engine classes are `distinct rawptr` | `godot.Node`, `godot.InputEventKey` |
| Vectors and `Color` are `distinct [N]T` arrays, so arithmetic and swizzles work on them directly | `v := godot.Vector3{1, 2, 3}; v.xy * 2`, `c.rgb` |
| Class methods are `<class>_<method>(self, ...)` | `godot.node_add_child(node, child, false, .INTERNAL_MODE_DISABLED)` |
| Singletons are `<class>_singleton()` | `godot.engine_singleton()` |
| Builtin methods are `<type>_<method>(&self, ...)` | `godot.callable_call(&f, arg)` |
| Builtin constructors are `<type>_new(...)`, an overload group that picks the constructor by the argument types. Each member keeps its own name too: `<type>_new_default()` takes no arguments, `<type>_new_from_<types>(...)` the rest | `godot.transform3d_new(x, y, z, origin)` calls `godot.transform3d_new_from_vector3_vector3_vector3_vector3` |
| Typed Arrays and Dictionaries are `TypedArray(T)` and `TypedDictionary(K, V)`; one whose element is not bound is a plain `Array` or `Dictionary` | `godot.node_get_children(node, false) -> TypedArray(Node)` |
| Vararg methods end in `rest: ..Variant`, which the caller keeps | `godot.object_call(obj, name, a, b)` |
| Utility functions are `utility_<name>` | `godot.utility_print(v)`, the `@GlobalScope` functions |
| Enums are `<Class>_<Enum>` | `godot.Node_InternalMode` |
| Raw interface | `gde.*` in `gdextension/`: function pointers and C types |

Each binding resolves its engine pointer on its first call and caches it.

## Alias packages

Each builtin type and engine class also has a package of short names under `godot/<pkg>/`:
`import "../../godot/vector3"` then `vector3.length(v)` is `godot.vector3_length(v)`. Every name
is a compile-time alias of the long proc, so a call costs the same. The packages import `godot`;
`godot` never imports them, and Odin checks only the packages a program imports.

| Pattern | Example |
|---|---|
| The package name is the long names' prefix, with each `1d`, `2d` or `3d` split off as `_1d`, `_2d`, `_3d` | `node_3d.get_global_transform(n)`, `physics_server_3d_manager`, `texture_2d_rd` |
| A class whose snake name is an Odin core package takes its class name instead; Odin's package-name check is case-sensitive, so both can be imported together | `OS`, `Thread`, `Time`, `Image`, `Crypto`, `Noise`, `TextEdit` |
| `String` is capitalized for the same reason, beside Odin's `string` type | `String.length(&s)` |
| The type itself is aliased under its own name | `vector3.Vector3`, `node.Node` |
| A builtin's constructor group is `new` | `basis.new(axis, angle)` is `godot.basis_new(axis, angle)` |
| A singleton is `singleton`; a static class method keeps its own name | `physics_server_3d.singleton()`, `physics_ray_query_parameters_3d.create(from, to)` |
| A method named like an Odin keyword takes a trailing underscore | `array.map_(&a, f)` |
| A class package holds only that class's own methods, not inherited ones | `node_3d.get_position(n)`, but `node.get_name(godot.Node(n))` |

A local or parameter with a package's name hides that package inside its scope, so a proc that
imports `node` cannot call `node.f` on a parameter called `node`; rename the parameter.

`tools/odin_aliasgen.py` writes every package from the committed `godot/*.odin`. Run it after
`tools/odin_bindgen.py`; the `alias golden` check in `example/build.sh` fails when a package is
stale. Classes with no bound methods get no package.

## Type mapping

How an Odin type crosses to the engine, for parameters, returns and fields:

| Odin | Engine |
|---|---|
| `bool` | `bool` |
| any integer | `int`. `u8` to `u64` are flagged unsigned. |
| an enum | `int`, or the enum `enumerate` registered |
| `bit_set[E]` | `int`, or the bitfield `enumerate_flags` registered |
| `f32`, `f64` | `float` |
| `string` | `String`, copied each way (see Methods and properties) |
| `String`, `StringName`, `NodePath`, `Vector2`...`Projection`, `Color`, `RID`, `Callable`, `Signal`, `Dictionary`, `Array`, packed arrays | the builtin of the same name |
| `TypedArray(T)`, `TypedDictionary(K, V)` | `Array[T]`, `Dictionary[K, V]`: a registered method's parameter or return carries the element types, so GDScript types its call site. A class element must register before the method. Not a field type; a field takes the `array` or `dict` tag. |
| an engine class (`Node`...) or any `distinct rawptr` | `Object` |
| `^T` of a registered class | `Object` of that class |
| `Variant` | any value |

Anything else, such as a slice or a map, has no engine type and fails to compile with
`godot_odin: this Odin type has no Variant type`. Fields take `String`, not `string`: a field is
stored in the engine's layout, and an Odin `string` field panics at register time.
