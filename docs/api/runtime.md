# Threads, handles, errors and generated bindings

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

## Worker threads

| Proc | Use |
|---|---|
| `run_task(f, &data) -> id` | Runs `f(&data)` once on the engine's WorkerThreadPool. `f` is a compile-time constant proc. |
| `run_group(f, &data, count) -> id` | Runs `f(&data, i)` for `i` in `0 ..< count`, spread over the pool. `tasks` caps the threads, 1 to 1024; -1 lets the engine choose. |
| `wait_task(id) -> bool` | Waits for a task to finish. Wait before `data` goes out of scope. False, with an engine error, when the engine refuses: a task can wait only for tasks queued after it, and once for each. The task may then still be running, so keep its `data`. |
| `wait_group(id)` | Waits for a group to finish. Never call it on a worker thread: see below. |
| `parallel_for(f, &data, count, chunk)` | Runs `f(&data, begin, end)` over `0 ..< count` in ranges of `chunk` items, spread over the pool, and waits for all of them. One range runs on the calling thread with no pool round trip. |

What `f` may do:

- Each worker call runs with the core's allocator and that worker thread's own temp allocator,
  rolled back when `f` returns. Once a thread's outermost call returns, its temp arena is emptied,
  down to one 4 MiB block, or to none after a call that needed more, so a large task does not keep
  its memory.
- It may make, call and free Odin class instances, as GDScript may from a task, along with engine
  calls the engine allows off the main thread. It must not touch what the main thread is changing.
- Coroutines and `await`, hot reload, editor plugins and the `ready` wiring stay on the main
  thread: a task that reaches one stops the process, in every build, with an engine error such as
  `odin: a coroutine started off the main thread`.

`run_group` then `wait_group` inside a task or a group call can hang the game. The engine's wait for a
group blocks its thread, and once every worker waits like this, no thread is left to run the groups.
GDScript has the same limit. Use `parallel_for` there, which does not hang.

Queueing and waiting cost the same as the engine's own `add_task` with a Callable, about 4 µs for
one task and 23 ns per group call; `f` itself runs as plain Odin, with no Variant or Callable in
between.

### parallel_for

`parallel_for` is the shape for a per-frame pass over flat data:

- Each call gets a whole range, so the loop inside it runs with no per-item call. Calls that write
  only their own range of a slice, or of an `#soa` slice's fields, never overlap.
- Give each range several microseconds of work, a few thousand light items, to cover the 23 ns per
  group call.
- The one-range path calls `f` with the caller's context, so its temp memory is the caller's.
- It may be called on a worker thread: inside a task, a group call, another `parallel_for`, or the
  `_process` of a node in a thread group of its own. That thread then takes ranges too, beside up to
  63 helper tasks, which are high priority whatever `high_priority` says. While it waits for them it
  may run other queued tasks, so hold no lock across the call. When those tasks call `parallel_for`
  too, their waits nest at most 8 deep on one thread; below that a call runs all its ranges itself.

Moving 1M particles one step (position plus velocity times the step) takes 0.82 ns per particle in
one loop and 0.24 ns with `parallel_for` in ranges of 16384, on 16 threads in Godot 4.7 and 4.8. The
pass is bound by memory, not by the threads.

## Temp memory and threads

| Proc | Use |
|---|---|
| `enter()` / `leave(mark)` | Marks and rolls back the temp arena. Every engine call into Odin already does this. Call them yourself only from your own `proc "c"` callbacks, after `context = ...`. |
| `temp_used() -> i64` | Bytes the temp arena holds now, for tests that check a call frees its temp. |

Each thread's `context.temp_allocator` is that thread's own arena, not the runtime's global one.
`runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD` and `runtime.default_temp_allocator_temp_begin` mark
only the global arena, so inside a call they do nothing: temps are freed when the call returns.
Use `enter`/`leave` for a mark of your own.

On Linux, a thread that ends, such as a script's `Thread`, gives back its temp arena and the rest of
what the library keeps for it. Each thread that calls Odin also gets a 64 KiB signal stack while the
crash report is on, so a stack overflow on a worker or on a script's `Thread` is reported as well.

Static TLS: never use the initial-exec model (`@(thread_local = "initialexec")`) in an extension.
One initial-exec access puts the library's whole thread-local block, the Odin runtime's included,
in the small static TLS surplus glibc keeps for libraries loaded after start. That surplus holds
about one Odin library's block: the runtime's random state alone is 1040 bytes. A second such
library in the process then fails to load with `cannot allocate memory in static TLS block`. The
bindings use the default model, general dynamic, for their one thread-local, a pointer to the
thread's record, so their block lives in dynamic TLS and any number of Odin extensions load
together; `example/build.sh` checks that no initial-exec relocation remains. Keep per-thread data
behind such a pointer too. The price is one `__tls_get_addr` call per call from the engine off
the main thread, about +1 ns: `enter` reads the pointer once and the rest of the call reaches the
record through the mark. The main thread skips it on Linux amd64: `initialize` saves its thread
pointer (`%fs:0`), and a call whose thread pointer matches takes the main record directly. Live
threads have distinct thread pointers and the main thread outlives the library, so a match is the
main thread. The TLSDESC dialect would remove the rest, served from static TLS while there is room
and from dynamic TLS after, once the Odin compiler can emit it; it has no option for it now.

## Coroutines and waits

Linux amd64 only. A coroutine runs an Odin proc on a stack of its own, so it can stop in the
middle and go on later, as a GDScript function does at an `await`.

| Proc | Use |
|---|---|
| `start(self, f) -> ^Coroutine` | Runs `f(self)` as a coroutine owned by `self`'s object, until it returns or first waits. Answers the coroutine while it waits, nil once `f` has returned. |
| `await(from, s) -> (values..., ok)` | Stops the running coroutine until `from`, an Odin instance or an engine object, emits typed signal `s`. Answers the signal's values, one per parameter of `s`'s proc type, and true. `steps, ok := await(walker, arrived)` |
| `wait_seconds(self, seconds) -> bool` | Stops the running coroutine for `seconds` of the scene tree's time. `self` is a node in the tree. |
| `coroutine_cancel(c)` | Cancels a coroutine: its wait answers false, and every later one answers false at once. |
| `coroutine_start(run, data) -> ^Coroutine` | Runs `run(data)` as a coroutine owned by no object. |
| `coroutine_suspend() -> bool` / `coroutine_resume(c) -> bool` | The bare switch under the waits, for a scheduler of your own. `coroutine_suspend` answers false once cancelled; `coroutine_resume` answers false once the coroutine is done. Never resume a coroutine that waits on a signal: it stops the process. |

A wait resumes the coroutine inside the signal's emission, as GDScript does. A wait that can no
longer come answers false, and zero values:

- the object that emits the signal is freed;
- the coroutine's owner, the object `start` ran it for, is freed;
- the signal came with a value the wait cannot take, a freed object or one of another class than the
  signal declares: the engine logs an error;
- the coroutine is cancelled, by `coroutine_cancel` or at unload, which cancels every coroutine
  still waiting before `on_unload` runs.

On false, return at once. Do not touch `self` or the signal's object: either can be half freed,
since the answer comes from inside the engine's free of it.

What a coroutine may hold across a wait:

- Its locals stay as they are. Temp memory does not: an Odin `string` from `await` lasts until the
  next wait.
- A String, an Array or any other counted value from `await` comes with a reference for you to
  destroy. An object comes without one.
- Wait only at the depth the coroutine was resumed at, in the proc `start` ran, not in a callback
  it calls into the engine.

Each coroutine has an 8 MiB stack, as the main thread does, so a scene load or a deep script
recursion works in one too. That is address space: a coroutine takes memory only for the pages it has
touched. An overflow stops the process with a crash report that says the coroutine's stack is full.
Stacks are pooled: a coroutine that ends gives its stack to the next.

## Handles and sets

`godot/handles.odin` keeps entities as dense columns behind handles that detect a stale reference,
and holds membership (alive, poisoned, selected) as presence in a set instead of a bool column.

A `Handle_Pool` keeps the live entities packed in rows `0 ..< count`. You keep your own columns,
one fixed slice of the pool's capacity each, so a per-tick loop runs over `0 ..< pool.count` with
no holes and no checks. A removal moves the last row into the freed one, and you apply that same
move to every column:

```odin
pool := godot.handle_pool_make(4096)
positions := make([]godot.Vector2, 4096)
lifetimes := make([]f64, 4096)

h, row, ok := godot.handle_pool_add(&pool)
if ok { positions[row], lifetimes[row] = spawn_at, 2 }

for i in 0 ..< pool.count { lifetimes[i] -= delta }

if to, from, removed := godot.handle_pool_remove(&pool, h); removed {
	godot.column_move(positions, to, from)
	godot.column_move(lifetimes, to, from)
}
```

A handle is its slot and that slot's generation, which each removal bumps. A handle kept after
its entity was removed, in an event or in another entity's column, then resolves to nothing,
not to the entity that reuses the slot. The zero `Handle` never resolves.

| Proc | Use |
|---|---|
| `handle_pool_make(cap) -> Handle_Pool` / `handle_pool_destroy(&p)` | A pool for `cap` entities, and its release. The capacity is fixed: the pool never grows, so your columns are never reallocated under a loop. |
| `handle_pool_add(&p) -> (h, dense, ok)` | Adds an entity. `dense` is its row, `count - 1`, for you to write in each column. A full pool answers ok = false and changes nothing; it logs nothing. |
| `handle_pool_remove(&p, h) -> (to, from, ok)` | Removes `h`'s entity: the last row `from` moves into its row `to`. Apply `column_move(col, to, from)` to every column. `to == from` when the removed row was the last. A stale or zero handle answers ok = false. |
| `handle_pool_dense(&p, h) -> (dense, ok)` / `handle_pool_live(&p, h) -> bool` | `h`'s row, or false for a stale or zero handle, or one past the capacity. |
| `handle_pool_handle(&p, dense) -> Handle` | The live handle of a row, for keeping in an event, a save or another column. The row must be in `0 ..< count`. |
| `handle_pool_cap(&p) -> int` | The capacity, the length every column needs. |
| `column_move(col, to, from)` | `col[to] = col[from]`, the move `handle_pool_remove` asks of each column. |
| `handle_set_make(cap) -> Handle_Set` / `handle_set_destroy(&s)` | A set for handles of a pool of capacity `cap`, and its release. |
| `handle_set_insert(&s, h) -> bool` | Adds `h`. False when it is there already, or when it is the zero handle. A stale handle of the same slot is replaced in place. |
| `handle_set_remove(&s, h) -> bool` | Removes `h`, moving the last item into its place. False when `h` is not there. |
| `handle_set_has(&s, h) -> bool` | Whether `h` itself, generation included, is in the set. |
| `handle_set_items(&s) -> []Handle` | The members, packed, for a pass that reads only them. |
| `handle_set_prune(&s, &p) -> int` | Drops every handle the pool no longer has live, and answers how many. |

A set does not see the pool's removals. Remove a handle from every set before
`handle_pool_remove`, or call `handle_set_prune` after. Until then `handle_set_items` can yield a
stale handle, and `handle_pool_dense` rejects it.

Every proc but make and destroy is contextless and allocates nothing. They assert only on a broken
precondition, such as a row out of range in `handle_pool_handle`. A stale handle is a normal answer,
not an error.

`Bag.handle_mismatches` in test.gd runs 20 000 random adds and removes on a pool of 64 against a
plain model. It also checks a full pool, the zero handle, slots past the capacity, and a forced
generation wrap, which skips 0. The Spawn churn demo (`demos/src/churn.odin`) draws its
projectiles from a pool and tints a tagged set's members.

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
- A `panic`, failed `assert`, failed type assertion or failed bounds or slice check goes through
  `assertion_failure`, which logs it as `error` and stops the process.
- A failed bounds or slice check in a `"contextless"` proc has no context to go through: Odin's
  runtime prints its index and range to stderr only, then traps, which the crash report below
  catches.

### Crash reports

On a fatal signal (SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGABRT), `godot/crash.odin` prints this library's frames
with their Odin file and line to stderr, then hands the signal to the engine's crash handler, which
prints its report as before.

- The trap that ends a failed assert, a `panic` or a bounds check raises SIGILL, so those report
  too. In a `-debug` build the report of a bounds check says so.
- SIGABRT is how glibc stops a program whose heap it found broken, by a double `delete` or a write
  past a block's end. The report shows where it was found, which may be long after the bug.
- A fault on a worker thread reports as one on the main thread does. When several threads fault at
  once, as one bug in a `run_group` or `parallel_for` makes them do, the first one reports.
- A fault inside `malloc` hangs the engine's own handler, which allocates. So 120 seconds after the
  fault a SIGALRM ends the process, if nothing else has. The report is on stderr long before that.
- Several Odin libraries can share the process and unload in any order: the one whose code faulted
  reports. When code of another kind took a signal after the library did, the library cannot leave
  safely. It stays in memory at its unload, and a later load is refused with an error that asks for a
  restart.
- The editor of a .NET build has no report of its own, since the .NET runtime takes the signals after
  the library did and no hot reload would work. Its games report, and that editor shows their reports.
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
| Class methods are `<class>_<method>(self, ...)` | `godot.node_add_child(node, child)` |
| An argument with a default value in Godot has the same default in Odin: leave it out, or name a later one. [Arguments without their default](defaults.md) lists the exceptions | `godot.node_add_child(node, child, internal = .INTERNAL_MODE_FRONT)` |
| Singletons are `<class>_singleton()` | `godot.engine_singleton()` |
| A class's own signals are `<class>_signal_<name>()`, a `TypedSignal` for `emit` and `connect` | `godot.base_button_signal_pressed()` |
| Builtin methods are `<type>_<method>(&self, ...)` | `godot.callable_call(&f, arg)` |
| Builtin constructors are `<type>_new(...)`, an overload group that picks the constructor by the argument types. Each member keeps its own name too: `<type>_new_default()` takes no arguments, `<type>_new_from_<types>(...)` the rest | `godot.transform3d_new(x, y, z, origin)` calls `godot.transform3d_new_from_vector3_vector3_vector3_vector3` |
| Typed Arrays and Dictionaries are `TypedArray(T)` and `TypedDictionary(K, V)`; one whose element is not bound is a plain `Array` or `Dictionary` | `godot.node_get_children(node, false) -> TypedArray(Node)` |
| Vararg methods end in `rest: ..Variant`, which the caller keeps | `godot.object_call(obj, name, a, b)` |
| Utility functions are `utility_<name>` | `godot.utility_print(v)`, the `@GlobalScope` functions |
| Enums are `<Class>_<Enum>` | `godot.Node_InternalMode` |
| Constants are `<Type>_<NAME>`, true Odin constants with the engine's values: a class's are untyped integers, a builtin type's have the type | `godot.Vector3_UP`, `godot.Color_RED`, `godot.Node_NOTIFICATION_READY` |
| Raw interface | `gde.*` in `gdextension/`: function pointers and C types |

Each binding resolves its engine pointer on its first call and caches it.

## Alias packages

Each builtin type and engine class also has a package of short names under `godot/<Type>/`:
`import "../../godot/Vector3"` then `Vector3.length(v)` is `godot.vector3_length(v)`. Every name
is a compile-time alias of the long proc, so a call costs the same. The packages import `godot`;
`godot` never imports them, and Odin checks only the packages a program imports.

| Pattern | Example |
|---|---|
| The package, folder and name both, is the type's Godot name; Odin's package-name check is case-sensitive, so none clashes with an Odin core package or type | `Node3D.get_global_transform(n)`, `PhysicsServer3DManager`, `String.length(&s)`, `OS` |
| The type itself is aliased under its own name | `Vector3.Vector3`, `Node.Node` |
| A builtin's constructor group is `new` | `Basis.new(axis, angle)` is `godot.basis_new(axis, angle)` |
| A singleton is `singleton`; a static class method keeps its own name | `PhysicsServer3D.singleton()`, `PhysicsRayQueryParameters3D.create(from, to)` |
| A signal is `signal_<name>`, under the class that declares it | `BaseButton.signal_toggled()`, `Node.signal_tree_exited()` |
| A constant keeps the engine's name, under the type that declares it | `Vector3.UP`, `Node.NOTIFICATION_READY` |
| A method named like an Odin keyword takes a trailing underscore | `Array.map_(&a, f)` |
| A class package holds only that class's own methods, not inherited ones | `Node3D.get_position(n)`, but `Node.get_name(godot.Node(n))` |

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

An engine virtual can also pass an address, which crosses as it is. Its `override_` proc names the
type:

| Odin | C | Example |
|---|---|---|
| `[^]T` | an array of `T`, whose length is another parameter | `[^]u8` in `_put_data`, `[^]godot.Glyph` in `_shaped_text_get_glyphs` |
| `^T` | one value to set, nil when the engine does not want it | `^i32` for `r_received`, `^godot.PhysicsServer3DExtensionRayResult` for `r_result` |
| `^[^]u8` | where to put the address of bytes you keep | `r_buffer` in `_get_packet` |
| `rawptr` | `void*` | `r_results` in `_collide_shape` |

The engine's native structures, such as `Glyph`, `CaretInfo`, `AudioFrame` and the results of the
physics servers, are Odin structs with the engine's C layout. An array the engine passes as
`const`, such as the `data` of `_put_data`, is read-only: Odin's types do not show it. A registered
method cannot take any of these.

Anything else, such as a slice or a map, has no engine type and fails to compile with
`godot_odin: this Odin type has no Variant type`. Fields take `String`, not `string`: a field is
stored in the engine's layout, and an Odin `string` field panics at register time.
