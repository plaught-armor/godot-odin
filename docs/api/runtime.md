# Threads, errors and generated bindings

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

## Worker threads

| Proc | Use |
|---|---|
| `run_task(f, &data) -> id` | Runs `f(&data)` once on the engine's WorkerThreadPool. `f` is a compile-time constant proc. |
| `run_group(f, &data, count) -> id` | Runs `f(&data, i)` for `i` in `0 ..< count`, spread over the pool. `tasks` caps the threads; -1 lets the engine choose. |
| `wait_task(id)` / `wait_group(id)` | Waits for a task or group to finish. Wait before `data` goes out of scope. |
| `parallel_for(f, &data, count, chunk)` | Runs `f(&data, begin, end)` over `0 ..< count` in ranges of `chunk` items, spread over the pool, and waits for all of them. One range runs on the calling thread with no pool round trip. |

What `f` may do:

- Each worker call runs with the core's allocator and that worker thread's own temp allocator,
  rolled back when `f` returns. Once a thread's outermost call returns, its temp arena is emptied,
  down to one 4 MiB block, or to none after a call that needed more, so a large task does not keep
  its memory.
- It does not run `enter`. So `f` must not call Odin class callbacks, nor engine calls the engine
  does not allow off the main thread, and must not touch what the main thread is changing.
- A debug build stops with `godot_odin: a run_task or run_group proc called into an Odin class` when
  a task does, directly or through an engine call that reaches one. A release build does not check,
  and the call races the main thread's temp memory.

Queueing and waiting cost the same as the engine's own `add_task` with a Callable, about 4 µs for
one task and 23 ns per group call; `f` itself runs as plain Odin, with no Variant or Callable in
between.

### parallel_for

`parallel_for` is the shape for a per-frame pass over flat data:

- Each call gets a whole range, so the loop inside it runs with no per-item call. Calls that write
  only their own range of a slice, or of an `#soa` slice's fields, never overlap.
- Give each range several microseconds of work, a few thousand light items, to cover the 23 ns per
  group call.
- The one-range path calls `f` with the caller's context, so its temp memory is the caller's, and a
  debug build still stops when `f` calls into an Odin class.

Moving 1M particles one step (position plus velocity times the step) takes 0.82 ns per particle in
one loop and 0.24 ns with `parallel_for` in ranges of 16384, on 16 threads in Godot 4.7 and 4.8. The
pass is bound by memory, not by the threads.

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

### Odin's own reporting

The library's context sends Odin's own reporting to the engine too:

- `core:log` lines go through `engine_logger`: debug and info as `print`, warnings as `warn`, errors
  and fatal lines as `error`.
- A `panic`, failed `assert` or failed type assertion goes through `assertion_failure`, which logs
  it as `error` and stops the process.
- A failed bounds check skips the context: Odin's runtime prints its index and range to stderr only,
  then traps, which the crash report below catches.

### Crash reports

On a fatal signal (SIGSEGV, SIGBUS, SIGILL, SIGFPE), `godot/crash.odin` prints this library's frames
with their Odin file and line to stderr, then hands the signal to the engine's crash handler, which
prints its report as before.

- The trap that ends a failed assert, a `panic` or a bounds check raises SIGILL, so those report
  too. In a `-debug` build the report of a bounds check says so.
- Lines need a `-debug` build. No outside tool runs: at install, `godot/crash_lines.odin` reads the
  library's ELF symbol table and DWARF 2 to 5 line table into memory, and the handler looks the
  frames up there.
- A frame in code inlined into its proc, which `-o:speed -debug` builds have, names the innermost
  inlined proc with the inlined code's own line, then one ` (inlined by) <proc> at <file>:<line>`
  line for each call it was inlined at, outward to the proc, as `addr2line -i` prints it.
- Code of no line, such as what the compiler made up, shows `<file>:?`.

The editor shows none of a game's stderr, so the report is also written to a file:

- A game the editor runs, under its debugger, writes it to
  `res://.godot/odin_crash.<library file>.log`. The editor checks for that file every 60th main loop
  frame, shows it once in its Output as an error, then renames it to `.shown`.
- Any other game, an exported one among them, writes it to `user://odin_crash.<library file>.log`,
  names that file on stderr, and keeps it until the next crash writes over it.

### Debuggers

`tools/godot_pretty.py` shows `String`, `StringName`, `NodePath`, `Variant`, `Array`, `Dictionary`
and the packed arrays as their contents in gdb or lldb, such as `[1, "x", {"k": 3}]`, in place of
their `_opaque` words. It reads the engine's storage as 4.7 lays it out, and shows `<?>` for a value
it cannot read.

- **Terminal:** `tools/debug.sh gdb|lldb /path/to/godot args...` starts the engine with it loaded;
  otherwise `source` it in gdb or `command script import` it in lldb.
- **VS Code, CodeLLDB:** set `"debug.allowBreakpointsEverywhere": true` so breakpoints can go in
  `.odin` files, and load the printers from `initCommands` in `.vscode/launch.json`, with your
  engine and your copy of the bindings:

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

- **VS Code, Microsoft C/C++** (`"type": "cppdbg"`, gdb): add
  `"setupCommands": [{"text": "source ${workspaceFolder}/godot-odin/tools/godot_pretty.py"}]` instead.
- **CLion:** a Native Application run configuration starts the engine. Set its executable to your
  engine and its program arguments to `--path /path/to/your/project`, and leave the build target
  empty, since `odin build` makes the library. The Odin Support plugin binds breakpoints in `.odin`
  files. CLion's debugger reads `~/.gdbinit` or `~/.lldbinit`, whichever its toolchain uses, so put
  `source /path/to/godot-odin/tools/godot_pretty.py` in the first, or
  `command script import /path/to/godot-odin/tools/godot_pretty.py` in the second.
- **Rider** runs native executables but does not debug them; debug from a terminal with
  `tools/debug.sh`.

## Generated bindings

| Pattern | Example |
|---|---|
| Engine classes are `distinct rawptr` | `godot.Node`, `godot.InputEventKey` |
| Vectors and `Color` are `distinct [N]T` arrays, so arithmetic and swizzles work on them directly | `v := godot.Vector3{1, 2, 3}; v.xy * 2`, `c.rgb` |
| Class methods are `<class>_<method>(self, ...)` | `godot.node_add_child(node, child, false, .INTERNAL_MODE_DISABLED)` |
| Singletons are `<class>_singleton()` | `godot.engine_singleton()` |
| A class's own signals are `<class>_signal_<name>()`, a `TypedSignal` for `emit` and `connect` | `godot.base_button_signal_pressed()` |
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
| A signal is `signal_<name>`, under the class that declares it | `base_button.signal_toggled()`, `node.signal_tree_exited()` |
| A method named like an Odin keyword takes a trailing underscore | `array.map_(&a, f)` |
| A class package holds only that class's own methods, not inherited ones | `node_3d.get_position(n)`, but `node.get_name(godot.Node(n))` |

A local or parameter with a package's name hides that package inside its scope, so a proc that
imports `node` cannot call `node.f` on a parameter called `node`; rename the parameter.

`tools/odin_aliasgen.py` writes every package from the committed `godot/*.odin`. Run it after
`tools/odin_bindgen.py`; the `alias golden` check in `example/build.sh` fails when a package is
stale. Classes with no bound methods and no signals get no package.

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
