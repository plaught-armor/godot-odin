<p align="center"><img src="docs/assets/banner.png" alt="godot-odin: Godot × Odin. Write Godot games in Odin"></p>

<p align="center">
  <a href="https://github.com/plaught-armor/godot-odin/actions/workflows/ci.yml"><img src="https://github.com/plaught-armor/godot-odin/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://plaught-armor.github.io/godot-odin/"><img src="https://img.shields.io/badge/docs-API_reference-2a62b8" alt="API reference"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <a href="https://odin-lang.org"><img src="https://img.shields.io/badge/Odin-dev--2026--12-1e6ec8" alt="Odin dev-2026-12"></a>
  <a href="https://godotengine.org"><img src="https://img.shields.io/badge/Godot-4.7%2B-478cbf" alt="Godot 4.7+"></a>
</p>

# godot-odin: Godot 4 bindings for the Odin programming language

Godot 4 GDExtension bindings for [Odin](https://odin-lang.org), with no C or C++ shim. Write Godot
nodes, engine classes and game logic in Odin as native code: every class, builtin and utility
method of the Godot API is bound, and the bundled demos run 26 to 218 times faster than the same
algorithms in GDScript.

GDExtension is a C ABI, and Odin speaks C natively. `tools/odin_bindgen.py` generates the bindings
from the engine's own API dumps (`extension_api.json` and `gdextension_interface.json`), and a small
hand-written core turns plain Odin structs and procs into engine classes.

They run in a shipping-bound Godot game whose simulation layer is about 14k lines of Odin across 80
registered classes.

## Quick start

The quickest route is the editor addon. Download `godot-odin-addon-<tag>.zip` from the
[latest release](https://github.com/plaught-armor/godot-odin/releases/latest), unzip it in your
project folder, and enable "Godot Odin" under Project Settings, Plugins. It needs `odin` on your
`PATH`. In a project with no `src/` folder and no `.gdextension`, the plugin writes a starter
extension there, builds it and loads it. After that it rebuilds and reloads the extension whenever
a file under `src/` changes.

Without the addon, put this repo beside your sources and write the entry point yourself:

```odin
package my_ext

import gde "../godot-odin/gdextension"
import "../godot-odin/godot"

@(export, link_name = "my_ext_init")
my_ext_init :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
	return godot.entry(gpa, lib, init, register)
}

Walker :: struct {
	speed: f64 `range:"0,10,0.1"`,
	steps: i64,
}

register :: proc() {
	c := godot.class(Walker, "Walker", "Resource")
	godot.fields(c, &Walker{speed = 1.5})              // struct fields become properties
	godot.method(c, "walk", walk, {"time"}, {1.0})    // arg names, then defaults
}

walk :: proc(self: ^Walker, time: f64) -> f64 {
	self.steps += 1
	return self.speed * time
}
```

```sh
odin build my_ext -build-mode:shared -out:bin/libmy_ext.linux.x86_64.so
```

Point a `.gdextension` file at the library, and `Walker` is an engine class GDScript can use.
[Getting started](docs/getting-started.md) walks through the whole setup.

## Features

- Classes from plain structs, methods from typed procs, properties from struct fields with tags
  for hints, groups, typed arrays and typed dictionaries.
- Typed GDScript calls reach the proc by ptrcall with no Variant boxing.
- Engine virtual overrides, checked against the virtual's signature at compile time.
- Enums, bitfields (`bit_set`), constants, signals, Callables from Odin procs.
- Class hooks: dynamic properties, revert values, property validation, `_to_string`,
  runtime-only classes.
- Virtuals that scripts override, engine singletons, editor plugins.
- Hot reload, a build-on-save editor plugin, and editor help pages from your comments.
- `await` in Odin: typed signals, timers and coroutines on stacks of their own (Linux x86_64).
- Odin classes and `parallel_for` on any thread, with temp memory per thread.
- Data-oriented tools: generational handle pools and sets over dense columns, and bulk calls for
  physics bodies, MultiMesh and RenderingServer instances with no node each.
- Compute shaders with std430 layouts checked at build time, and typed node paths generated from
  your scenes.
- Bulk save and load of whole tables in one checked file, with versioned columns.
- Real-time audio: `_mix` and `_process` on the audio thread with no allocation or logging,
  checked and counted, lock-free rings to talk to them, and hot reload while they play.
- Server-authoritative netcode: encrypted UDP, quantized snapshot deltas, interest culling,
  prediction and reconciliation, room codes with NAT traversal and a relay, connect tokens, cheat
  flags with clips, and live network graphs (sockets are Linux only). See
  [snapshot sync](docs/api/netsync.md).
- Errors and warnings logged with the Odin file and line, and a crash report with the Odin stack.

## Status

- **Engine:** Godot **4.7** or later. The core uses interface functions that 4.7 added
  (`classdb_construct_object3`, `classdb_register_extension_class6`, `variant_get_type_by_name`),
  so 4.6 and older will not load it. The bindings in `godot/gen_*` are generated from the
  latest **4.9-dev** master (`1d0a6fe97e`, 2026-12-22); the example's tests pass on 4.7-stable,
  4.8-stable and that 4.9-dev build. CI tests on 4.8-stable, the newest official release.
- **Compiler:** Odin **dev-2026-12**. Older releases fail to build the core: it uses the
  `core:simd/x86` carry-less multiply, the `strconv` float flags and the pointer variants of
  `runtime.Type_Info` that dev-2026-12 brought.
- **Build configuration:** `float_64` (single-precision `real_t`, 64-bit pointers), the default
  engine build. A double-precision build needs a change to `CONFIG` in `tools/odin_bindgen.py` and
  `double` for `single` in the `.gdextension` library keys; until then it refuses the library.
- **Platforms:** developed and tested on Linux x86_64. CI also builds the core and the example on
  Windows and macOS, but no one has loaded the library in Godot there.
- **Coverage:** every class, builtin and utility method in the API is bound. Anything the bindgen
  cannot bind goes in `godot/gen_skipped.txt`, which is empty for 4.9-dev.
- **Known engine issue:** in Godot 4.7-stable through 4.9-dev, the first `--import` of a project
  with no `.godot/extension_list.cfg` crashes as it quits if any GDExtension registers an exposed
  class (a godot-cpp extension crashes there too). `tools/import_project.sh` writes the list
  first, which avoids the crash; the build scripts import through it.

### Versions

Each tag names the Odin release it builds with and the engine its bindings come from.

| Tag | Odin | Bindings from | Loads on |
|---|---|---|---|
| v0.4.0 | dev-2026-12 | 4.9-dev (`1d0a6fe97e`) | 4.7 or later |
| v0.3.0 | dev-2026-12 | 4.9-dev (`4e91a806c8`) | 4.7 or later |
| v0.2.0 | dev-2026-12 | 4.8-stable | 4.7 or later |
| v0.1.0 | dev-2026-10 | 4.7.2-stable | 4.7 or later |

## Layout

| Path | What |
|---|---|
| `gdextension/` | The raw interface: function pointers and C types. Generated. |
| `godot/gen_*.odin` | Builtin types, engine classes, utility functions, per-arity call dispatch. Generated. |
| `godot/class.odin`, `fields.odin`, `variant.odin`, `callable.odin`, `core.odin` | The hand-written core: entry point, class registration, methods, properties, signals, Variant conversion. |
| `docs/` | Getting started, the API outline, how the core works. |
| `api/` | The API dumps the generated files come from. |
| `tools/odin_bindgen.py` | Regenerates `gdextension/` and `godot/gen_*` from `api/`. |
| `tools/dump_api.sh` | Dumps `api/` from a Godot binary, then runs the bindgen. |
| `tools/odin_docgen.py` | Turns a package's comments into class reference XML for the editor's help. |
| `tools/import_project.sh` | Imports a project headless, writing `.godot/extension_list.cfg` first to avoid an engine crash. |
| `tools/package_addon.sh` | Packs `addons/godot_odin/` with the bindings into the release zip: `tools/package_addon.sh OUT.zip`. |
| `tools/docsite.sh`, `tools/docsite/` | Builds the API reference site from the source: `tools/docsite.sh OUT`. CI publishes it to GitHub Pages. |
| `tools/check_strict.sh` | Checks that a project built with `-strict-style` and the full `-vet` flags can use the bindings. CI and `example/build.sh` run it. |
| `tools/check_vet.sh` | Checks every package with `-vet`. CI and `example/build.sh` run it. |
| `tools/check_docs.py`, `tools/doccheck/` | Compiles every Odin block of this page and `docs/`: `tools/check_docs.py CODECGEN`. `example/build.sh` runs it. |
| `tools/api_check_gen.py` | Writes the tables of the check that compares every constant and default argument of the bindings with the engine's own: `example/project/api_test.gd`. Writes [the list of arguments without their default](docs/api/defaults.md) too. |
| `tools/check_library_keys.py` | Checks that every library key of a `.gdextension` file names the float precision the bindings are built for. `example/build.sh` runs it. |
| `tools/proofs.sh`, `tools/proofs/` | Checks the Lean proofs about the codec's arithmetic, or those of a directory you give it, and the code against them. Needs Lean; building does not. |
| `tools/test_addon.sh` | Tests the packed addon end to end in a fresh project: `tools/test_addon.sh /path/to/godot`. |
| `example/` | A minimal extension, a project that loads it, and a test. |
| `addons/godot_odin/` | An editor plugin that rebuilds and reloads the extension when its Odin sources change, and a starter extension it writes into a new project. |
| `bench/` | Timing loops for the call paths the core owns. `bench/build.sh /path/to/godot` runs them. |
| `demos/` | In-game demos, each one algorithm written in Odin and in GDScript, switchable at runtime. |

## Docs

| Doc | For |
|---|---|
| [Getting started](docs/getting-started.md) | Setting up a project, the entry point, building, your first class, ownership rules, editor classes, hot reload, build on save, help pages, exporting a game, troubleshooting. |
| [API reference](https://plaught-armor.github.io/godot-odin/) | Every declaration of every package, with its source and doc comment, and search. Built from the source on each push. |
| [API outline](docs/api.md) | Every public proc grouped by job across [docs/api/](docs/api/), field tags, and how Odin types map to engine types. |
| [How the core works](docs/internals.md) | The call paths and what they cost, the generated files, temp memory, unload order. |

## Demos

`demos/project` is a Godot project with demo scenes behind a menu. Each scene runs one algorithm
in Odin (`demos/src`) and again in GDScript, from the same seed and in the same operation order, so
both produce identical output. The readout shows how long each frame's work took.

```sh
demos/build.sh /path/to/godot   # builds the extension, then checks both backends match and times them
godot --path demos/project      # runs the menu
```

In every demo: Tab switches Odin/GDScript, R resets, Esc goes back to the menu (Esc there quits).

| Demo | What it exercises | Controls |
|---|---|---|
| Boids swarm | Float math in a tight loop: neighbours through a uniform grid | Up/Down double/halve the flock, left mouse pushes, right mouse pulls |
| Falling sand | Byte reads and writes over a 480 by 270 grid, every cell every frame | Left mouse paints, right mouse erases, 1-4 pick sand/water/wall/erase, wheel sets the radius, E toggles the emitters |
| Pathfinding swarm | Dijkstra over 37 000 cells with a heap, rebuilt while the target moves | Hold left mouse to drag the target, Up/Down double/halve the units |
| Procedural terrain | Fractal Perlin noise, normals and colours for up to 262 000 vertices | Right mouse drag orbits, wheel zooms, sliders rebuild, M morphs every frame |
| Rigid body swarm | Thousands of physics server bodies with no node each, their transforms read through direct states and sent as one MultiMesh buffer each tick, blended by physics interpolation. Only that sync is timed: the physics step is the engine's on both sides | Up/Down double/halve the bodies |
| Spawn churn | Thousands of short-lived projectiles spawned and despawned every frame: a handle pool over dense columns with swap-remove, a handle set for the ones a sweeping zone tagged, drawn as one MultiMesh batch. GDScript keeps packed arrays with an id to row Dictionary and a Dictionary for the tagged set | Up/Down double/halve the spawn rate |
| Endless terrain | Worker threads: chunks of 65 by 65 vertices built as Odin class instances inside `run_task` tasks (GDScript: `WorkerThreadPool.add_task` with a Mutex-guarded done list), streamed in around a camera on a fixed flight and attached as bare RenderingServer instances, at most 8 a frame, nearest first, with at most twice the pool's threads in flight. Neighbouring chunks share their edges exactly | Up/Down double/halve the flight speed |

What `demos/build.sh` measured here (`-o:aggressive`, output identical bit for bit on both sides):

| Demo | Work | Odin | GDScript | Ratio |
|---|---|---|---|---|
| Boids | 2000 boids, 60 steps | 14.8 ms | 381 ms | 26x |
| Falling sand | 120 steps | 14.0 ms | 3054 ms | 218x |
| Pathfinding | 4000 units, 120 steps | 18.8 ms | 1699 ms | 90x |
| Terrain | 256 by 256 vertices, 6 octaves | 4.14 ms | 340 ms | 82x |
| Swarm | 10 000 bodies, 60 syncs | 5.69 ms | 198 ms | 35x |
| Spawn churn | 1200 spawns per step on a pool of 65 536, 120 steps | 46.6 ms | 2197 ms | 47x |
| Endless terrain | 64 chunks of 65 by 65 vertices, 6 octaves, on the worker pool | 7.14 ms | 739 ms | 104x |

The chunk row runs both backends on 16 worker threads; Odin on one thread takes 21.4 ms. The same
build also flies each stream for 120 frames held to 60 a second and keeps the slowest main-thread
frame: 2.39 ms on Odin, 1.27 ms on GDScript. Each stream attaches at most 8 finished chunks a
frame, nearest first, and keeps the rest for later frames, so the slowest frame is mostly the
engine uploading meshes: about 0.25 ms a chunk, on either side, even headless on the dummy renderer
this run uses. Odin finishes chunks faster than it may attach them, so its first frames each
attach the full 8; GDScript's chunks arrive a few at a time. Over Godot 4.7, 4.8 and 4.9 the slowest
frame ranged from 1.7 to 2.4 ms on Odin and 0.6 to 1.3 ms on GDScript.

`demos/build.sh` also runs a compute check, with no scene of its own: 65 536 particles stepped by
one compute shader for 120 frames, under forward_plus and mobile (`compute/compute_render.gd`;
headless and gl_compatibility have no RenderingDevice). Odin uploads and reads back its
std430-checked `[]Particle` as is; GDScript packs and decodes the same bytes field by field. Both
read back the same bytes. On Godot 4.9, forward_plus:

| Step | Odin | GDScript | Ratio |
|---|---|---|---|
| Pack and upload | 2.2 to 4.9 ms | 87 ms | 18 to 40x |
| Dispatch and wait, per frame, best of 6 rounds | 0.036 ms | 0.036 ms | 1x |
| Read back and unpack | 0.4 to 0.9 ms | 8.3 to 9.4 ms | 9 to 20x |

The GPU step is the same shader on both sides, so its time is too. Each side's best round counts
because the side that runs first pays for the driver's warm-up; with Odin always first, it showed
0.048 ms against 0.037.

It also runs a save and load check (`saveload/saveload_check.gd`): 100 000 entities with
positions, velocities, stats, names and a pool, saved and loaded through `godot.save_write` and
`godot.save_load`, through an Array of Dictionaries with `store_var` (A), and through a Dictionary
of packed arrays (B). All three load back the same data. On Godot 4.9, best of 3 rounds:

| Format | File | Save | Load |
|---|---|---|---|
| Odin `save_write` / `save_load` | 4.77 MB | 1.1 ms | 1.45 ms |
| A: Array of Dictionaries | 13.55 MB | 38 ms | 68 ms |
| B: Dictionary of packed arrays | 4.47 MB | 1.84 ms | 1.61 ms |

B is about as fast as Odin and a little smaller, since the Odin stats struct pads 3 bytes per
entity; Odin also checks every element, the layout and a crc on load, and loads all or nothing.
See [saveload](docs/api/saveload.md).

It also runs a synth check (`audio/audio_check.gd`). Sine voices, each with an envelope, a filter
and a pan, go through a biquad lowpass, with the Odin and GDScript sides bit for bit the same. Each
side is timed per 512-frame buffer as the voices grow, until a buffer takes longer than the
11.6 ms it plays. On Godot 4.9, offline:

| Side | 64 voices | Most voices under budget |
|---|---|---|
| Odin `godot.audio_mix` | 0.17 ms | about 4 500 |
| GDScript, `push_frame` to an AudioStreamGenerator | 6.3 ms | about 127 |
| GDScript, `push_buffer` | 5.7 ms | about 130 |

`audio/audio_live.gd` plays it through the AudioServer. The Odin mix's frames match the offline
render, and the GDScript generator fed from `_process` skips. The headless runs use the Dummy
driver, which never underruns, so the voice counts above come from the offline measure, not from
a live run. On the audio thread, the first call into Odin allocates that thread's record once,
and an editor build's virtual-method tracker allocates on each virtual's first call; nothing in
the mix allocates after that. See [audio](docs/api/audio.md).

## Another engine version or a custom build

`tools/dump_api.sh /path/to/godot` regenerates the bindings from that binary. See
[Getting started](docs/getting-started.md#another-engine-version).

## Prior art

[dresswithpockets/odin-godot](https://github.com/dresswithpockets/odin-godot) is the other Odin
binding. This one is generated from the interface JSON the engine dumps rather than from the C
header, needs no class preprocessor, and registers classes from plain structs and procs at
runtime.

## License

MIT. See `LICENSE`. Some parts are ported from Godot and other projects, whose notices are in
[`THIRD_PARTY.md`](THIRD_PARTY.md).

The banner above and the repository's social preview image use the Godot logo by Andrea Calabró,
licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), and the Odin logo from the
[Odin project](https://github.com/odin-lang/Odin). godot-odin is a community project, not affiliated
with or endorsed by the Godot Engine or Odin projects.
