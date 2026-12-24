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
| `x as T` | `godot.cast_to(x, T)`, `godot.instance_of(x, c)` |
| `a == b` on a String, Array, Dictionary, packed array or Variant | `godot.string_equal`, `godot.variant_eval`; see [Comparing](values.md#comparing) |
| `a * b` with a Transform2D, Transform3D, Basis, Quaternion or Projection | `godot.mul(a, b)`; see [Products](values.md#products). Odin's `*` does not compile there. |
| `$Path`, `get_node(path)` | `godot.get_node(node, "Path", T)`, or a field with an `onready:"Path"` tag |
| `@export`, `@onready` | [Fields](core.md#fields) and their tags |
| `var x: set = f`, `var x: set(value): ...` | `godot.on_set(c, "x", hook)` before `godot.fields`: the hook runs after each write, with the value before; see [A hook on a write](core.md#a-hook-on-a-write). |
| `var x: get = f` | `godot.property(c, "x", get, set)`; see [Methods and properties](core.md#methods-and-properties) |
| `@rpc` | The `rpc` argument of `godot.method`; see [Methods and properties](core.md#methods-and-properties) |
| `f.rpc(x)`, `f.rpc_id(peer, x)` | `godot.rpc(self, f, x)`, `godot.rpc_id(self, peer, f, x)`, checked against `f`'s parameters |
| `obj.call("f", x)`, `obj.set("p", x)`, `call_deferred`, `set_deferred`, `call_group`, `tween_property` | The procs of the same names, with plain Odin values; see [Calls by name](core.md#calls-by-name) |
| `@tool` | The default. `Options.runtime` turns it off; see [Options](core.md#options). |
| `signal`, `emit`, `connect` | [Signals and Callables](core.md#signals-and-callables) |
| `await` | `godot.await`, `godot.wait_seconds`; see [Coroutines and waits](runtime.md#coroutines-and-waits) |
| `_ready`, `_process` and the like | [Engine virtuals](core.md#engine-virtuals) |
| `node.queue_free()` | `godot.node_queue_free(node)`: class, then method. The [alias packages](runtime.md#alias-packages) drop the class name. |
| `KEY_SPACE` | `godot.Key.KEY_SPACE`: the engine's own name, inside its enum |
| `Vector3.UP`, `Color.RED`, `NOTIFICATION_READY` | `godot.Vector3_UP`, `godot.Color_RED`, `godot.Node_NOTIFICATION_READY`: the type or class that declares it, then the engine's name |
