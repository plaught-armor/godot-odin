# Getting started

This guide takes you from an empty folder to an extension that loads in the editor, rebuilds on
save and shows its own help pages. `example/` is the same thing finished, so keep it open beside
this guide.

- [What you need](#what-you-need)
- [Install the addon](#install-the-addon)
- [Set up a project](#set-up-a-project)
- [The entry point](#the-entry-point)
- [Build and load it](#build-and-load-it)
- [Your first class](#your-first-class)
- [Call it from GDScript](#call-it-from-gdscript)
- [Call the engine from Odin](#call-the-engine-from-odin)
- [Memory and ownership](#memory-and-ownership)
- [Editor-only classes](#editor-only-classes)
- [Hot reload and build on save](#hot-reload-and-build-on-save)
- [Export your game](#export-your-game)
- [Help pages from comments](#help-pages-from-comments)
- [The example, the benchmarks and the demos](#the-example-the-benchmarks-and-the-demos)
- [Another engine version](#another-engine-version)
- [Troubleshooting](#troubleshooting)

## What you need

- **Godot 4.7 or later**, the standard build (single-precision floats, 64-bit). The core uses
  interface functions that 4.7 added, so 4.6 will not load it.
- **Odin**, a recent `dev-` release.
- **Linux x86_64** is the tested platform. CI builds on Windows and macOS, but the library has
  not been loaded in Godot there, so treat them as untested. Elsewhere, change the library name and the
  `[libraries]` keys below to match your platform.

## Install the addon

The quickest route is the editor addon, which carries the bindings and a starter extension:

1. Download `godot-odin-addon-<tag>.zip` from the
   [latest release](https://github.com/plaught-armor/godot-odin/releases/latest).
2. Unzip it in your Godot project's folder. It holds a single folder, `addons/godot_odin/`.
3. Enable "Godot Odin" under Project Settings, Plugins. It needs `odin` on your `PATH`.

In a project with no `src/` folder and no `.gdextension`, the plugin copies the starter into `src/extension.odin` and
builds it into `bin/`. After the first good build it writes `extension.gdextension` beside
`project.godot` and the editor loads it, so the starter's `Counter` node is ready to add to a
scene. The build's output goes to the Output panel. If that build fails, because Odin is missing from
`PATH` or too old, put that right and open the editor again: it builds the starter once more.

```
project/
├── project.godot
├── extension.gdextension    written after the first good build
├── addons/godot_odin/       the plugin, the starter, and the bindings
│   ├── gdextension/
│   └── godot/
├── src/                     your extension's Odin package
│   └── extension.odin
└── bin/                     the built library
```

The starter imports the bindings from the addon:

```odin
import gde "../addons/godot_odin/gdextension"
import "../addons/godot_odin/godot"
```

From here, edit `src/extension.odin`. The plugin rebuilds and reloads it on save, as
[Build on save](#hot-reload-and-build-on-save) describes. The next two sections explain what the
starter already does, the entry point and the `.gdextension` file, for a project set up by hand.

## Set up a project

To set a project up by hand instead, put this repo beside your extension's sources, as a copy or
a git submodule. Then add a Godot project to hold the built library:

```
my_game/
├── godot-odin/              this repo
├── src/                     your extension's Odin package
│   └── my_ext.odin
└── project/                 the Godot project
    ├── project.godot
    ├── my_ext.gdextension
    └── bin/                 the built library goes here
```

The repo may also sit inside the Godot project. The `.gdignore` file at its root keeps the engine
out of it.

Your package imports two packages from the repo:

- `godot-odin/gdextension` is the raw C interface: function pointers and C types.
- `godot-odin/godot` is everything else: the builtin types, every engine class and its methods,
  and the core that registers your classes.

```odin
import gde "../godot-odin/gdextension"
import "../godot-odin/godot"
```

## The entry point

The engine loads the library and calls one exported C function. That function hands everything
to `godot.entry`:

```odin
package my_ext

import gde "../godot-odin/gdextension"
import "../godot-odin/godot"

@(export, link_name = "my_ext_init")
my_ext_init :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
	return godot.entry(gpa, lib, init, register)
}

register :: proc() {
	// Register classes here.
}
```

`godot.entry` takes these arguments:

| Argument | When it runs | What goes there |
|---|---|---|
| `register` | Once at load, at the scene level | Every class the game uses. |
| `unload` (optional) | At unload, before the classes go | Free whatever the library made: objects it constructed, memory it holds. |
| `docs` (optional) | At load, only in the editor | The help XML from `tools/odin_docgen.py`. See [Help pages](#help-pages-from-comments). |
| `editor` (optional) | At load, only in the editor | Classes only the editor uses, such as an EditorPlugin. See [Editor-only classes](#editor-only-classes). |

At unload the order is reversed: the editor classes go first, then the singletons, then `unload`
runs, then the game classes unregister in reverse order.

## Build and load it

Build a shared library into the project:

```sh
odin build src -build-mode:shared -out:project/bin/libmy_ext.linux.x86_64.so
```

Add `-debug` while you develop. For release builds, `-o:speed` is good, and `-o:aggressive` is
what the demos use. On their tight loops it was 6 to 12% faster than `-o:speed`.

Then tell the engine where the library is in `project/my_ext.gdextension`:

```ini
[configuration]
entry_symbol = "my_ext_init"
compatibility_minimum = "4.7"
reloadable = true

[libraries]
linux.debug.single.x86_64 = "res://bin/libmy_ext.linux.x86_64.so"
linux.release.single.x86_64 = "res://bin/libmy_ext.linux.x86_64.so"
```

`single` keeps a double-precision engine from loading a library built for the default one: the two
lay out a `Vector3` differently. Such an engine then reports that it found no library.

`entry_symbol` must match the `link_name` of your exported proc. `reloadable = true` lets the
editor reload the library when it changes; see [Hot reload](#hot-reload-and-build-on-save).

Import the project once before its first headless run, from `my_game/`:

```sh
godot-odin/tools/import_project.sh /path/to/godot project
```

A plain `godot --headless --import` of a fresh project crashes as it quits (see
[Troubleshooting](#troubleshooting)). The script writes `.godot/extension_list.cfg` first, which
avoids the crash, and exits with the engine's status.

## Your first class

A class is a plain Odin struct plus a `godot.class` call. Each instance carries one copy of the
struct, and the engine frees it with the object.

```odin
// A walker that counts its steps.
Walker :: struct {
	// Metres per second.
	speed: f64 `range:"0,10,0.1"`,
	steps: i64,
	// Odin-only scratch: not a property, never saved.
	trail: [dynamic]godot.Vector2 `godot:"-"`,
}

arrived: godot.TypedSignal(proc(steps: i64))

register :: proc() {
	c := godot.class(Walker, "Walker", "Node", nil, godot.Options(Walker){destroy = destroy})
	godot.fields(c, &Walker{speed = 1.5})           // fields become properties; the template sets defaults
	godot.method(c, "walk", walk, {"time"}, {1.0})  // parameter names, then defaults for the last ones
	arrived = godot.signal(c, "arrived", proc(steps: i64))
	godot.override_node_process(c, process)         // the class's _process
}

walk :: proc(self: ^Walker, time: f64) -> f64 {
	self.steps += 1
	godot.emit(self, arrived, self.steps)
	return self.speed * time
}

process :: proc(self: ^Walker, delta: f64) {
	walk(self, delta)
}

// Runs just before the instance is freed. The core frees properties, not Odin-only fields.
destroy :: proc(self: ^Walker) {
	delete(self.trail)
}
```

What each call does:

- **`godot.class(T, name, parent)`** registers `name` as a subclass of the engine class `parent`.
  The struct starts zeroed, or as the `fields` template sets it; a transform or `Color` property
  left all zeros starts as identity or opaque black, as in GDScript. An optional fourth argument
  receives the object's notifications. A fifth, `godot.Options(T){...}`, sets the extra hooks:
  `init` and `destroy`, dynamic properties, revert values, `_to_string` and runtime-only. See the
  [API outline](api/core.md#options).
- **`godot.fields(c, &template)`** makes every struct field a property, with a `get_<field>` and
  `set_<field>` method each, in field order. Tags change how a field shows. See
  [Field tags](api/core.md#field-tags).
- **`godot.method(c, name, proc, args, defaults)`** registers a method. If the proc's first
  parameter is `^Walker`, it is an instance method; otherwise it is static. The parameter and
  return types come from the signature. The proc must be a compile-time constant, a named proc
  or a proc literal, so each method gets its own entry points that call it directly. An
  `rpc = {mode = .ANY_PEER}` argument makes it callable over the network, as `@rpc` does. See
  [Methods and properties](api/core.md#methods-and-properties).
- **`godot.signal` / `godot.emit`** register a signal and emit it. The signal's proc type gives its
  parameter names and types, and the compiler checks each `emit` against them. `godot.connect`
  connects an Odin handler to it with the same check.
- **`godot.override_<class>_<virtual>`** procs, one per engine virtual (`override_node_process`,
  `override_node_ready`, `override_node_input`...), make your proc the override. The compiler
  checks its signature. A script that extends the class and defines the same virtual runs in place
  of yours: see [Engine virtuals](api/core.md#engine-virtuals).

Register a class before any method that takes it as a parameter (`^Walker`), and run
`godot.enumerate` before `fields` or `method` meets that enum.

A class that only holds static functions takes `godot.Static` as its type:

```odin
m := godot.class(godot.Static, "WalkMath", "Object")
godot.method(m, "distance", distance, {"speed", "time"})

distance :: proc "contextless" (speed, time: f64) -> f64 { return speed * time }
```

## Call it from GDScript

Once the library loads, the classes are ordinary engine classes:

```gdscript
var w := Walker.new()
add_child(w)
w.arrived.connect(func(steps: int): print("steps: ", steps))
print(w.walk(2.0))       # typed call: goes straight to the Odin proc
print(w.walk())          # leaves out `time`, so the default 1.0 fills it
print(WalkMath.distance(3.0, 4.0))
```

A typed GDScript call reaches the proc with no Variant boxing. An untyped call (a `Variant`
receiver, or `call("walk", ...)`) takes the Variant path, which checks and converts each argument
and fills in the defaults. Both work. The typed path is faster.

## Call the engine from Odin

Every engine class is a `distinct rawptr` (`godot.Node`, `godot.Resource`...). Its methods are
procs named `<class>_<method>`, and singletons are `<class>_singleton()`:

```odin
count := godot.node_get_child_count(node, false)
engine := godot.engine_singleton()
```

Methods take the class they were declared on, so pass a subclass with a cast:
`godot.node_get_child_count(godot.Node(my_node3d), false)`.

To get your struct from inside a method: `self` is the struct; `godot.object_of(self)` is its
engine object. Going the other way, `godot.instance_of(obj, c)` gives the struct behind an object
of class `c`, or nil. To check an engine class, `godot.cast_to(obj, godot.InputEventKey)` gives
the object typed as that class, or nil.

To reach a node of your scene, generate typed paths from the `.tscn` files and pass the scene's
root:

```sh
python3 tools/odin_scenegen.py --package game --classes src project src
```

```odin
sprite := godot.get_node(godot.object_of(self), player_body_sprite) // a godot.Sprite2D
```

A path that is not in the scene fails the build. See [Scene paths](api/core.md#scene-paths).

Vararg engine methods, such as `godot.object_call`, `godot.callable_call` and
`godot.signal_emit`, take their fixed arguments, then `..Variant`. A call the engine refuses, for a
missing method or the wrong arguments, logs an error with the method's name and the reason, and
answers null or the return type's zero. GDScript stops its function there; Odin code goes on.

## Memory and ownership

Engine values such as `String`, `StringName`, `Array`, `Dictionary` and packed arrays are
reference counted inside the engine. Odin does not track them, so these rules say who destroys
what:

- **Method parameters are borrowed.** A `String` that a method receives belongs to the caller.
  Don't destroy it.
- **Method returns are handed over.** Return a new `String` (`godot.string_of("text")`) and the
  engine takes it.
- **Values you make, you destroy.** `godot.string_of`, a Variant from `godot.variant(x)`, the
  return of a vararg engine call: destroy each with `gde.variant_destroy(&v)`, or
  `godot.destroy[.STRING](&s)` and the like, unless you hand it on.
- **`emit` and `call_script` destroy the Variants you give them.** The vararg engine methods
  (`object_call`, `callable_call`) do not: you keep yours and destroy them.
- **Free a node with `queue_free`**, as in GDScript: it goes at the end of the frame, once nothing
  is running on it. `gde.object_destroy` frees at once. Never call it on the object whose method
  or signal handler is running: GDScript's `free()` refuses that with "Object is locked", and this
  call does not check, so the rest of the method works on freed memory.
- **RefCounted objects.** `godot.construct(T)` and `godot.make_instance(T)` give you one
  reference. Drop it with `godot.release(obj)`, or return it from a method to hand it over. Use
  `godot.share(self)` or `godot.share_object(obj)` to return an object you are keeping.
- **Object fields written from Odin** go through `godot.hold(&self.field, obj)`, which takes a
  reference and drops the old one, as a script's assignment does. `godot.hold_name` does the
  same for StringName fields.
- **An object that is not RefCounted is not held.** A field of a Node class, or one of class
  `Object` with a plain object in it, is a bare pointer, and does not become null when the object is
  freed. Writing null or another object from a script is safe then, and so is freeing the record.
  Reading the field is not, from Odin or from a script. `godot.hold` reads the old object too, so
  where that one may be gone, set the field to nil first.
- **Where the object may be freed first**, make the field a `godot.Weak`. It keeps the object's
  instance id, and reads as null once the object is freed. To a script it is a property of the class,
  as the plain field is. Each read looks the object up:

  ```odin
  Turret :: struct {
  	target: godot.Weak(godot.Node2D),
  }

  turret_aim :: proc(self: ^Turret) {
  	target := godot.weak_get(self.target)
  	if target == nil { return } // none set, or freed
  	godot.node2d_look_at(godot.Node2D(godot.object_of(self)), godot.node2d_get_global_position(target))
  }
  ```

  From Odin, set it with `self.target = godot.weak(node)`.

**Temp memory is free to use.** Every call from the engine runs inside an `enter`/`leave` pair
that rolls the temp arena back when the call returns. So `fmt.tprintf` and
`context.temp_allocator` are safe inside any method, override or hook, with no cleanup. Don't
keep temp memory past the call.

**Threads.** Odin classes work from any thread GDScript classes do: a worker task, a threaded
resource load, a `Thread`. Instances can be made, set up, freed and called there, with their
fields, `_get`/`_set` hooks and `init`/`destroy`. Each thread has its own context and temp arena.
What stays on the main thread, in every build: coroutines and `await`, hot reload, editor plugins,
and the `ready` wiring (`@onready` fields, connections and groups). Off the main thread these stop
the process with an engine error naming the call.

## Editor-only classes

Some classes belong only in the editor: an EditorPlugin, an inspector plugin. Register them in
`entry`'s `editor` proc, which runs only when the editor loads the library:

```odin
return godot.entry(gpa, lib, init, register, editor = register_editor)

MyPlugin :: struct {}

register_editor :: proc() {
	p := godot.class(MyPlugin, "MyPlugin", "EditorPlugin")
	godot.override_editor_plugin_get_plugin_name(p, plugin_name)
	godot.editor_plugin(p)    // adds it to the editor; removed again at unload
}

plugin_name :: proc(self: ^MyPlugin) -> godot.String {
	return godot.string_of("Mine")
}
```

The opposite case is a class that must not run in the editor, as a script without `@tool`:
pass `godot.Options(T){runtime = true}` to `class`. In the editor its instances are placeholders.
A class that only scripts should extend, as GDScript's `@abstract` makes one, takes
`godot.Options(T){abstract = true}`: see [Options](api/core.md#options).

## Hot reload and build on save

**Hot reload.** With `reloadable = true` in the `.gdextension` file, the editor reloads the
library whenever the file changes. Live instances get a fresh struct, and the engine sets their
saved properties back. Fields with `godot:"-"` start over as zero, since the engine never saw them.

**Build on save.** `addons/godot_odin/` is an editor plugin that rebuilds the library when its
sources change. [Install the addon](#install-the-addon) covers getting it; in a project set up by
hand, copy `addons/godot_odin/` from this repo into the project's `addons/` folder and enable
"Godot Odin" under Project Settings, Plugins. Its three settings sit under Project Settings,
General, `godot_odin`:

| Setting | Default | Meaning |
|---|---|---|
| `godot_odin/watch_dir` | `src` | The Odin sources to watch, relative to the project or absolute. |
| `godot_odin/command` | `odin build src -build-mode:shared -collection:wire=addons/godot_odin/wire -collection:res=. -out:bin/libextension.linux.x86_64.so` | The build, run by the shell in the project folder. The `wire` collection is for `godot/Netsync`, which imports the net packages the addon ships beside the bindings, and `res`, the project itself, is for `godot.preload`. |
| `godot_odin/extension` | `res://extension.gdextension` | The `.gdextension` to load after the first good build and reload after every later one. Empty loads none. |

When a `.odin` file changes, the plugin runs the command on a worker thread, prints the output
in the Output panel and, if the build succeeds, loads or reloads the extension. A change that
arrives during a build starts another build once it ends.

If the plugin starts with its three settings at their defaults, no `src/` folder and no
`.gdextension` anywhere outside `addons/`, it copies the starter extension from `addons/godot_odin/template/` into it and builds it. It writes
`extension.gdextension` only after that build succeeds, so the editor never meets a
`.gdextension` whose library is missing, then rescans the project. The rescan loads the extension
and records it in `.godot/extension_list.cfg`, which the game reads at startup. When the first build
failed, the plugin finds the starter without a `.gdextension` at the next start and builds it again.
A project set up by hand already has its `.gdextension`, so it never gets the starter; point the three settings at
its sources (`../src` in the layout above), build command and `.gdextension`.

## Export your game

The export copies the library that the preset's `[libraries]` key names, and does not build it. In
the sample `.gdextension` above, the debug and release keys name the same file, so a release export
ships whatever you built last. Build for release just before you export, or give the two keys a file
each:

```ini
linux.debug.single.x86_64 = "res://bin/libmy_ext.debug.linux.x86_64.so"
linux.release.single.x86_64 = "res://bin/libmy_ext.linux.x86_64.so"
```

An Odin library holds the full paths of the source files it was built from, and your user name with
them if the project is in your home folder. Pick one of these for the library you ship:

| Build with | Library holds | Crash report shows |
|---|---|---|
| `-o:speed -source-code-locations:filename` | file names only | proc names |
| `-o:speed -debug -path-prefix-map:$PWD=. -path-prefix-map:$(odin root \| sed 's:/*$::')=odin` | paths from the project's folder | proc names, files and lines |

`-debug` makes the library several times larger (23 MB in place of 6.4 for the example), and
`-source-code-locations:filename` does not cover what it adds. To check a library, search it for your
home folder: `strings libmy_ext.linux.x86_64.so | grep "$HOME"` prints nothing.

If an exported game crashes, the report is in `user://odin_crash.<library file>.log`; see
[Crash reports](api/runtime.md#crash-reports).

**Test the exported release too.** The engine leaves out some checks there, for GDScript as well as
for Odin. One is easy to meet: an array or dictionary typed to an object class that still holds a
freed object. In the editor and in a debug export, an assignment to it, `find`, `count` or `has`
notices the freed object. In a release export the same call can crash. Take an object out of such a
container before you free it.

## Help pages from comments

The editor's help (F1, and the tooltips in the inspector) can show your own comments:

1. Write a comment above each class struct, field and registered proc.
2. Run `tools/odin_docgen.py src`. It writes `src/doc_classes.gen.xml`.
3. Embed the file and pass it to `entry`:

```odin
return godot.entry(gpa, lib, init, register, docs = #load("doc_classes.gen.xml", string))
```

Run the script again after you change the comments.

## Sync state over the network

`godot/Netsync` sends the game's entities from a server to its clients as snapshots, and the
clients' inputs back, over the addon's own UDP endpoint. [docs/api/netsync.md](api/netsync.md)
covers the codec, the endpoint and a whole tick. By default every client gets every entity. For
a large world, cull and cap each client:

```odin
Netsync.server_interest(&server, UNITS, 3, 100, max_groups = 16) // kind, dims, view radius
Netsync.set_positions_3d(&server, UNITS, positions)              // [][3]f32 by entity id

// when a client connects, and as its camera moves
Netsync.set_view(&server, conn, UNITS, eye)
Netsync.join_group(&server, conn, UNITS, team)         // every entity of its team, near or far
Netsync.set_budget(&server, &ep, conn, 8000)           // snapshot bytes a second

Netsync.group_add(&server, UNITS, team, id)            // an entity joins the team's group
Netsync.set_always(&server, UNITS, objective_id, true) // seen by every client
```

A client then gets the entities within its view, in the groups it joined, or always relevant,
and no more snapshot bytes than its budget: what does not fit goes in later ticks. Each input
packet carries the client's ack and a 4-byte mask of the snapshots it applied, so the server
knows exactly what each client holds under loss.

## The example, the benchmarks and the demos

Each folder has a `build.sh` that takes the path to a Godot binary:

| Command | What it does |
|---|---|
| `example/build.sh /path/to/godot` | Regenerates the example's help XML, builds `example/`, runs `test.gd` (which checks every feature of the core), compares the outputs with the golden files (see below), then checks in the editor that the plugin loads with no errors and that hot reload keeps state. Prints `example: PASS`, `editor: PASS`, `reload: PASS` and one `golden: PASS` line per golden file. |
| `bench/build.sh /path/to/godot` | Times the call paths the core owns against the engine's own: ptrcall, Variant calls, virtual overrides, object creation. Words after the engine path run only the rows whose label contains one of them. |
| `demos/build.sh /path/to/godot` | Builds the demos, checks the Odin and GDScript versions give identical output, and times both. With a display it also runs the compute particles check under each renderer (SKIP on Compatibility, which has no RenderingDevice). It also saves and loads 100000 entities through `godot.save_write` and `godot.save_load` and through two GDScript formats, checks all three give the same data, and prints their sizes and times. |
| `godot --path demos/project` | Runs the demo menu. |

`example/src/` is the best reference for real use. `example.odin` covers the basics, and
`extras.odin` covers the class hooks, flags, a typed Dictionary, script virtuals, a singleton, a
runtime-only class and an editor plugin.

### Golden files

`example/build.sh` compares these outputs with committed copies and prints the diff on a
mismatch:

| Verdict | Compares |
|---|---|
| `bindgen golden` | The bindings `tools/odin_bindgen.py` generates from `api/` with the committed `gen_` files. Runs even without an engine path. |
| `alias golden` | The alias packages `tools/odin_aliasgen.py` generates from the committed `godot/*.odin` with the committed `godot/*/` packages. Runs even without an engine path. |
| `bench golden` | The bench pairs `tools/bench_gen.py` generates with the committed `bench/src/gen_replaced.odin`. Runs even without an engine path. |
| `api check golden` | The tables `tools/api_check_gen.py` generates from `api/` with the committed `example/src/gen_api_check.odin`, and the page it writes with `docs/api/defaults.md`. Runs even without an engine path. |
| `scene golden` | The Scene_Path constants `tools/odin_scenegen.py` generates from the example's scenes with the committed `example/src/gen_scene_*.odin`. Runs even without an engine path. |
| `scene cases` | `tools/scenegen_test.py`: the constants and refusals for small scenes written as the editor writes them. Runs even without an engine path. |
| `scene typo` | A package that uses a mistyped scene path constant must fail to build with `Undeclared name`. Runs even without an engine path. |
| `gpu golden` | The std430 checks and GLSL struct `tools/odin_gpugen.py` generates from the example's `// std430` structs with the committed `example/src/gen_gpu.odin` and `example/project/compute_probe.glslinc`. Runs even without an engine path. |
| `gpu layout bad` | A struct whose 2-vector Odin puts at byte 4, where std430 puts it at 8, must fail to build, naming the field. Runs even without an engine path. |
| `gpu type bad` | `tools/odin_gpugen.py` must refuse an `f64` field, naming it. Runs even without an engine path. |
| `pod golden` | The layout strings and checks `tools/odin_podgen.py` generates from the example's `// pod` structs with the committed `example/src/gen_pod.odin`. Runs even without an engine path. |
| `pod string bad` | `tools/odin_podgen.py` must refuse a `string` field, naming it and pointing at `godot.Text_Column`. Runs even without an engine path. |
| `pod padding bad` | A `// pod` struct that Odin pads past the sum of its fields must fail to build, naming the struct. Runs even without an engine path. |
| `pod stale bad` | A `// pod` struct changed without rerunning `tools/odin_podgen.py` must fail to build with `rerun it`. Runs even without an engine path. |
| `docgen golden` | `example/golden/docgen.txt`: the help XML `tools/odin_docgen.py` writes for a small class with a signal, an enum and a two-paragraph comment. Runs even without an engine path. |
| `codec golden` | The codecs `tools/codecgen` generates for `wire/` and the example with the committed ones. Runs even without an engine path. |
| `plain golden` | `example/golden/plain.txt`: the warnings and errors that `example/plain`, a server and 160 clients in a program with no engine, raises on purpose. Runs even without an engine path. |
| `codec refuses` | `tools/codecgen` must refuse each type it cannot encode, with that case's message. Runs even without an engine path. |
| `codec stale` | A struct changed without rerunning `tools/codecgen` must fail to build with `rerun tools/codecgen`. Runs even without an engine path. |
| `pretty golden` | `example/golden/pretty.txt`: how `tools/godot_pretty.py` prints engine values in gdb. Needs gdb. |
| `classdb golden` | `example/golden/classdb.txt`: every class, property (with type, hint and usage), method, signal, enum and constant the example registers, written by `example/project/golden_classdb.gd`. |
| `trace golden` | `example/golden/trace.txt`: the result of setting every property and calling every method with arguments made from its registered types, written by `example/project/golden_trace.gd`. |
| `release-trace golden` | `example/golden/release-trace.txt`: the lines of `trace.txt` that differ in a game exported in release with an `-o:speed` library. Needs the engine's release template, beside the engine or installed for its version; without one the run prints `release export: SKIP`. |
| `errors-NAME-4.9 golden` | `example/golden/errors-NAME-4.9.txt`, one set per engine version: where the errors and warnings that a run raises on purpose come from, each kind, function and file with a count. One more error, or one from somewhere new, fails. The names: `main` (`test.gd`), `trace` and `growth` (`golden_trace.gd`), `release` (the trace in an exported game), `guard` (`task_guard_test.gd`), `bounds`, `args`, `walk`, `saveload`, `netsync`, `parent` and `audio` (the `_test.gd` of that name), `panic`, `mix_panic`, `tasks` and `peer_foreign` (modes of `crash_test.gd`), `csharp_editor` (`csharp_editor_test.gd`), and `compute` (the buffer `compute_render_test.gd` leaks under each renderer with a RenderingDevice). Every other run fails on any error or warning. |

Two kinds of check need no golden file. `growth` runs the trace's calls twice to fill the caches, then
three more times, and fails if the live object, resource or node count changes or the engine's
static memory grows at all over those three passes. So a String or array that one method leaks
on every call fails, even though it is freed at exit.

The report checks stop the process on purpose, and pass when the fatal-signal report names the Odin
proc's file and line:

- `crash report`: a coroutine started off the main thread.
- `bounds report`, `contextless bounds report`: an index out of range, in a proc with a context and
  in a `"contextless"` one.
- `panic report`, `mix panic report`: a panic in a method, and in an audio mix.
- `null report`, `overflow report`, `coroutine overflow report`: a write through a null pointer, and
  a stack overflow in a method and in a coroutine.
- `group`, `overrun`, `heap`, `tasks` and the `peer_` reports: a fault on many threads at once, a
  broken heap, a worker group with no threads, and several Odin libraries in one process.

After a change that is meant to alter one of them, check the diff, then rewrite the golden files
with `example/build.sh --update /path/to/godot`, once with each engine version for the errors
files, and commit them with the change. For the
bindings, run `tools/odin_bindgen.py` instead, then `tools/odin_aliasgen.py` to regenerate the
alias packages from the new bindings, and `tools/api_check_gen.py` for the tables of the check that
compares every constant and default argument with the engine's own, and for `docs/api/defaults.md`.

## Another engine version

The bindings come from the engine's API dumps in `api/`. To match another engine version or a
custom build:

```sh
tools/dump_api.sh /path/to/godot
```

This dumps `api/` from that binary and regenerates `gdextension/` and every `godot/gen_*` file.
Then run `tools/odin_aliasgen.py` and `tools/api_check_gen.py`.
The generated code is plain, so the diff shows what changed in the engine's API.
`godot/gen_skipped.txt` lists anything the generator could not bind. It is empty now.

A double-precision engine build (`precision=double`) also needs `CONFIG` changed in
`tools/odin_bindgen.py`, and `single` changed to `double` in the library keys of your `.gdextension`
file.

## Troubleshooting

**The first `--import` of a new project crashes.** This is an engine bug, seen in 4.7-stable
through 4.9-dev. It hits any extension that registers a class, and godot-cpp extensions too. With
no `.godot/extension_list.cfg`, the import loads the extension partway through its scan, which
starts a rebuild of the class docs on a thread. `--import` then quits, frees the docs, and runs
the rebuild's last step on the freed docs. `tools/import_project.sh` writes the list first, so the
engine loads the extension at startup and the import is clean. The build scripts import through
it.

**`godot_odin: this Odin type has no Variant type`.** A method parameter, return or field has a
type the engine cannot hold: a slice, a map, an Odin `string`. Use the engine type instead
(`godot.String`, `godot.Array`, a packed array), or tag the field `godot:"-"`.

**A field or parameter of my enum shows as a plain int.** Run `godot.enumerate(c, "Name", E)`
(or `enumerate_flags` for a `bit_set`) before the `fields` or `method` call that uses it.

**A method taking `^OtherClass` fails to register.** Register `OtherClass` first.

**Nothing loads, and the log says the entry symbol was not found.** The `entry_symbol` in the
`.gdextension` must equal the proc's `link_name`, and the proc needs `@(export)`.

**Changes don't show after a rebuild.** Set `reloadable = true`, or restart the editor. A running
game never reloads; restart it.
