# From GDScript

Part of the [API outline](../api.md). Where each global function and keyword of GDScript is in Odin.

- [Global functions](#global-functions)
- [Functions of GDScript itself](#functions-of-gdscript-itself)
- [Keywords and syntax](#keywords-and-syntax)

## Global functions

Every function the engine's help lists under `@GlobalScope` is `godot.utility_<name>`, with the
same arguments: `lerpf` is `godot.utility_lerpf`, `instance_from_id` is
`godot.utility_instance_from_id`. Some have a shorter form that takes Odin values:

| GDScript | Odin |
|---|---|
| `print(...)` | `godot.print(format, args...)` |
| `push_warning(...)`, `push_error(...)` | `godot.warn(format, args...)`, `godot.error(format, args...)` |

Those that take or return any type, such as `lerp` and `clamp`, work on Variants. For numbers, use
the typed ones (`utility_lerpf`, `utility_clampi`) or `core:math`.

## Functions of GDScript itself

The help lists these under `@GDScript`. The engine offers them to scripts only, so the bindings have
no proc of the same name.

| GDScript | Odin |
|---|---|
| `load(path)` | `godot.load(path, T)` for an engine class, `godot.load(path, c)` for a registered class `c`. Nil if the resource is not of that class. You own one reference. |
| `preload(path)` | `godot.preload(path, T)` or `godot.preload(path, c)`, with a constant path the build checks. It loads on the first call. See [Preloaded resources](core.md#preloaded-resources). |
| `is_instance_of(value, type)` | `godot.cast_to(obj, T) != nil` for an engine class, `godot.instance_of(obj, c) != nil` for a registered one. |
| `len(x)` | Odin's `len` on Odin data; the type's own size on engine values, such as `godot.array_size(&a)` and `godot.string_length(&s)`. |
| `range(a, b, step)` | `for i in a ..< b`, or `for i := a; i < b; i += step`. |
| `char(code)` | `godot.string_chr(code)` |
| `ord(char)` | `godot.string_unicode_at(&s, 0)`. For an Odin string, the first rune of `for r in s`. |
| `Color8(r, g, b, a)` | `godot.color_from_rgba8(r, g, b, a)` |
| `convert(what, type)` | `godot.utility_type_convert(v, type)` |
| `type_exists(name)` | `godot.class_db_class_exists(godot.class_db_singleton(), name)` |
| `assert(condition, message)` | Odin's `assert`. A failure stops the process with a crash report, where a script goes on. |
| `print_debug(...)` | `godot.print` with `#location()` as an argument. `godot.warn` and `godot.error` add file and line themselves. |
| `print_stack()`, `get_stack()` | None: those read the script's stack, which an Odin call is not on. |
| `inst_to_dict(x)`, `dict_to_inst(d)` | None: they work on script instances only. To save Odin data, see [saveload](saveload.md). |

## Keywords and syntax

| GDScript | Odin |
|---|---|
| `class_name Foo extends Node` | `godot.class(Foo, "Foo", "Node")`; see [Classes](core.md#classes) |
| `class Inner:` | A struct in the package. Scripts see it once `godot.class` registers it, under a name of its own: the engine has no `Outer.Inner` for extension classes. |
| `Foo.new()`, `Foo.new(args)` | `godot.make_instance(Foo)` for your struct, then set its fields; `godot.construct(T)` for an engine class. A script's `Foo.new()` takes no arguments for an Odin class: give the class a static method that takes them and returns `^Foo`. |
| `static func` | `godot.method` with a proc whose first parameter is not `^T` |
| `static var` | A variable of the package, which scripts reach through a static method. Free an engine value in it, such as a String, in `entry`'s `unload`. |
| `func(x): ...` (lambda) | A proc literal, which captures nothing. Bind what it needs, after the caller's arguments: `godot.callable(self, proc(self: ^T, x: i64, bonus: i64) {...}, godot.variant(bonus))`. `callable_data` binds a pointer to your own state; see [Signals and Callables](core.md#signals-and-callables). |
| `match x:` | `switch x`. By type: `switch godot.variant_tag(&v)`. The array and dictionary patterns have no counterpart. |
| `for x in v` | `for &x in godot.array_read(&a)` for an Array, `godot.variant_iter` for any Variant; see [Any Variant, as GDScript](values.md#any-variant-as-gdscript) |
| `_iter_init`, `_iter_next`, `_iter_get` | Methods of those names, and a script's `for` walks your object: `proc(self: ^T, iter: godot.Array) -> bool` for the first two, which keep the loop's place in `iter`'s element 0 and answer whether there is a value, and `proc(self: ^T, at: godot.Variant) -> V`, which gets that element. `Countdown` in `example/src/walk.odin` is one. |
| `"%s has %d" % [a, n]` | `fmt.tprintf("%s has %d", a, n)`, and `godot.temp_text(...)` around it where the engine takes a String. `godot.string_format` is `"{name}".format(values)`. |
| `x as T` | `godot.cast_to(x, T)`, `godot.instance_of(x, c)` |
| `a == b` on a String, Array, Dictionary, packed array or Variant | `godot.string_equal`, `godot.variant_eval`; see [Comparing](values.md#comparing) |
| `a * b` with a Transform2D, Transform3D, Basis, Quaternion or Projection | `godot.mul(a, b)`; see [Products](values.md#products). Odin's `*` does not compile there. |
| `$Path`, `get_node(path)` | `godot.get_node(node, "Path", T)`, or a field with an `onready:"Path"` tag |
| `%Name` | `godot.get_node(node, "%Name", T)`. [Scene paths](core.md#scene-paths) checks the name when the extension builds. |
| `Music` (an autoload) | `godot.get_node(node, "/root/Music", T)`, with `node` in the tree. To make your own Node class an autoload, make it the root of a scene and add the scene. `godot.register_singleton` gives scripts a global that is no node; see [Editor and singletons](core.md#editor-and-singletons). |
| `@export`, `@onready` | [Fields](core.md#fields) and their tags |
| `var x: set = f`, `var x: set(value): ...` | `godot.on_set(c, "x", hook)` before `godot.fields`: the hook runs after each write, with the value before; see [A hook on a write](core.md#a-hook-on-a-write). |
| `var x: get = f` | `godot.property(c, "x", get, set)`; see [Methods and properties](core.md#methods-and-properties) |
| `@rpc` | The `rpc` argument of `godot.method`; see [Methods and properties](core.md#methods-and-properties) |
| `f.rpc(x)`, `f.rpc_id(peer, x)` | `godot.rpc(self, f, x)`, `godot.rpc_id(self, peer, f, x)`, checked against `f`'s parameters |
| `obj.call("f", x)`, `obj.set("p", x)`, `call_deferred`, `set_deferred`, `call_group`, `tween_property` | The procs of the same names, with plain Odin values; see [Calls by name](core.md#calls-by-name) |
| `@abstract` | `Options.abstract`; see [Options](core.md#options) |
| `@icon` | The `[icons]` section of the `.gdextension` file; see [Class icons](core.md#class-icons) |
| `@tool` | The default. `Options.runtime` turns it off; see [Options](core.md#options). |
| `signal`, `emit`, `connect` | [Signals and Callables](core.md#signals-and-callables) |
| `s.disconnect(f)`, `s.is_connected(f)` | `godot.disconnect(from, s, self, f)`, `godot.is_connected(from, s, self, f)` |
| A signal a script declares | `godot.script_signal("hit", proc(amount: i64))`, for `connect`, `emit` and `await` |
| `await` | `godot.await`, `godot.wait_seconds`; see [Coroutines and waits](runtime.md#coroutines-and-waits) |
| `_ready`, `_process` and the like | [Engine virtuals](core.md#engine-virtuals) |
| `node.queue_free()` | `godot.node_queue_free(node)`: class, then method. The [alias packages](runtime.md#alias-packages) drop the class name. |
| `KEY_SPACE` | `godot.Key.KEY_SPACE`: the engine's own name, inside its enum |
| `enum`, `const` | Odin's own; `godot.enumerate` and `godot.constant` show them to scripts. See [Enums, flags and constants](core.md#enums-flags-and-constants). |
| `INT32_MAX`, `UINT8_MAX` and the like | Odin's `max(i32)`, `min(i32)`, `max(u8)` |
| `PI`, `TAU`, `INF`, `NAN` | `math.PI`, `math.TAU`, `math.INF_F64`, `math.nan_f64()` of `core:math` |
| `Vector3.UP`, `Color.RED`, `NOTIFICATION_READY` | `godot.Vector3_UP`, `godot.Color_RED`, `godot.Node_NOTIFICATION_READY`: the type or class that declares it, then the engine's name |
