# How the core works

What happens on each call path, and what it costs. The numbers come from `bench/`
(`bench/build.sh /path/to/godot`) on Linux x86_64.

## Generated and hand-written code

`tools/odin_bindgen.py` reads `api/extension_api.json` and `api/gdextension_interface.json`, which
the engine dumps, and writes:

| File | Holds |
|---|---|
| `gdextension/` | The C interface: function pointer types, structs, enums, and `load_interface`. |
| `godot/gen_types.odin` | Builtin types (`Vector2`, `String`...), engine class types and enums. |
| `godot/gen_builtins.odin` | Builtin methods, constructors, operators. |
| `godot/gen_classes.odin` | Every engine class method and singleton. |
| `godot/gen_constants.odin` | Every constant of a builtin type or an engine class. |
| `godot/gen_utility.odin` | `@GlobalScope` utility functions. |
| `godot/gen_virtuals.odin` | One `override_<class>_<virtual>` per engine virtual. |
| `godot/gen_calls.odin` | Per-arity call dispatch for registered methods. |
| `godot/gen_skipped.txt` | Anything the generator could not bind (empty now). |

`tools/gen_caps.py` writes the engine's case tables and letter ranges, which the API dumps do not
carry, from the engine source's `core/string/ucaps.h` and `core/string/char_range.cpp`. The case
tables let the case-insensitive String compares, `to_upper` and `to_lower` fold characters as the
engine does; the letter ranges let `capitalize` and the `to_*_case` methods split words as it does.

Each release whose tables differ has its own file, picked at load by `check_caps_version` in
`godot/access.odin`: `godot/gen_caps.odin` from 4.7-stable, and `godot/gen_caps_48.odin` from 4.8,
written by `tools/gen_caps.py ucaps.h char_range.cpp godot/gen_caps_48.odin _48`. When a later
release changes the tables, add a file with its own suffix and a case to `check_caps_version`.

The hand-written files are the rest of `godot/*.odin`. The core among them (`core.odin`, `class.odin`,
`fields.odin`, `variant.odin`, `callable.odin`, `dynamic.odin`, `access.odin`, `tasks.odin`) turns Odin structs and
procs into engine classes. The others hold the builtin types' methods written in Odin, the bulk procs
on the servers, and helpers such as saving and audio; the [API outline](api.md) lists them by job.
They use the generated code; the generated code calls back into `core.odin` only to look up its
engine pointers.

## Method calls

`method` takes the proc as a compile-time constant and reads its signature, so each method gets
its own two entry points that call the proc directly:

- **ptrcall.** A typed GDScript call, or a call from another extension, passes raw pointers to the
  arguments. The core reads each one as its Odin type and calls the proc. No Variant is built.
  It costs about the same as a call to an engine method of the same shape, or slightly less.
- **Variant call.** An untyped call passes Variants. The core checks each argument's type,
  converts where the engine's own binds would (int, float and bool into one another, an Array to
  a packed array and back, null to an object), and fills in defaults for
  missing trailing arguments. It costs about the same as the engine's own Variant call. A
  method with no Array or packed array parameter gets a leaner entry point, since none of its
  arguments can need a new value built.

Debug builds count each Variant call, method or field, in `variant_calls`, so a test can check that
a typed call site took ptrcall. Release builds skip the count.

A property access from GDScript, such as `b.rate` or `b.rate = x`, is slower than either. In
Godot 4.7 the GDScript compiler has no fast path for properties of engine or extension objects:
every access goes through `Object::get` or `Object::set`, which looks the property up by name and
then makes a Variant call to its getter or setter. An engine class's own property costs about 30 ns
to read and 24 ns to write.

The engine asks an extension class's `get_func` and `set_func` hooks before that lookup, so the
core registers them for every class. They compare the name with each field's property name by
pointer (equal StringNames share their data) and read or write the field directly: about 23 ns to
read and 16 ns to write, no more than the typed `get_rate()` and `set_rate(x)` calls. Any other
name falls through to the engine's lookup, after the class's own `get` and `set` hooks if it has
them. So does a value the field cannot take, so the engine's setter reports the error as before.

## Virtual overrides

`override_node_process(c, f)` takes `f` as a compile-time constant, so each override gets its own
small trampoline that calls `f` directly. The engine asks once per object which virtuals the class
overrides, then calls the trampoline by ptrcall. An Odin `_process` costs about 3 ns over a node
with no override. A GDScript `_process` costs about 41 ns.

## Finding the struct behind an object

A method that takes `^OtherClass` needs the Odin struct behind an engine object. The engine keeps
each object's class record and extension instance pointer as a pair near the head of its
`Object`. At the first instance, the core searches the object's first 16 words for the instance
pointer it just handed the engine. If it finds it exactly once, right after a set class record,
it reads that offset from then on. If not, it logs an engine error, since the engine's `Object`
no longer matches the layout measured, and falls back to an instance binding, which the engine
supports officially.

The fallback works but costs more: a binding allocates per object and takes a mutex on every
reference change. `Bench.new()` from GDScript takes about 170 ns in the editor without a binding,
and about 70 ns more with one.

The same first instance also finds the object's type record. The core compares the object's first
27 words (216 bytes, the smallest `Object` measured) from before and after `object_set_instance`.
If exactly one word changed besides the pair, that word is the type record: byte 144 in a 4.8
release build, byte 184 in a 4.7 one. If no word or more than one changed, it logs an engine error
and keeps making the engine's call. Every later instance of the class then gets the three words
written directly, which skips `object_set_instance`'s class table lookup, its lock and its
StringName copy. On a 4.7 release export template that takes `Bench.new()` from about 160 ns to
150 ns. An editor build always makes the engine's call, because there `object_set_instance` also
records each instance for hot reload.

`fields` notes whether any field needs work when an instance is made or freed: an Array, a
Dictionary, a String or other counted value, or an object it holds. A class with none, like
`Bench`, has its template copied in at create and nothing done at free, without entering the
Odin context. That takes `Bench.new()` on the release template to about 135 ns, against about
105 ns for `RefCounted.new()`.

## Variants

A Variant is 24 bytes: a type tag, then the value or a pointer to it. The core reads scalar
Variants (bool, int, float) inline, without a call into the engine. Vararg engine methods hand a
Callable or Signal to the engine in place instead of copying it, which makes
`godot.callable_call` slightly faster than GDScript's `Callable.call`. Both rely on the engine's
Variant layout, which the core checks at load and stops on if it differs.

## Temp memory

Every call from the engine into Odin runs between `enter` and `leave`. `enter` marks the temp
arena, and `leave` rolls it back when the call returns. Most calls take no temp memory, and
then the rollback is only a counter change. The rare real rollback sits in a call of its own, so a
proc that never reads the context does not keep a copy of it.

The arena is in a record that each thread has one of. In a shared library a thread-local read is a
`__tls_get_addr` call, about 1 ns, so `enter` avoids it on the main thread: it compares the thread
pointer (`%fs:0`, one load) with the one saved at load, and on a match takes the main thread's
record, a global. On any other thread it makes the one thread-local read. `leave` and the context
use the record `enter` found, so a call never pays for a second read.

## Hot reload

On reload, the engine asks the library to recreate each live instance. The core allocates a fresh
struct, sets up its fields, and the engine sets the saved properties back. Fields tagged
`godot:"-"` start over at zero.

## Unload order

1. Editor level: editor plugins leave the editor, then editor classes unregister in reverse.
2. Scene level: singletons unregister, `unload` runs, then game classes unregister in reverse.
