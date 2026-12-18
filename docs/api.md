# API outline

Every public proc and type in the `godot` package, grouped by job. The doc comment above each one
in the source is the full contract. This page tells you which one to reach for. See
[Getting started](getting-started.md) for a walkthrough. The [API reference](https://plaught-armor.github.io/godot-odin/)
site lists every declaration of every package, with search.

Each page below holds one group of sections. Open the one whose job you need.

| Page | Holds | Sections |
|---|---|---|
| [core](api/core.md) | Registering classes, options, methods, properties, fields and their tags, enums, signals, virtuals, singletons, instances. | [Entry](api/core.md#entry), [Classes](api/core.md#classes), [Options](api/core.md#options), [Methods and properties](api/core.md#methods-and-properties), [Fields](api/core.md#fields), [Enums, flags and constants](api/core.md#enums-flags-and-constants), [Signals and Callables](api/core.md#signals-and-callables), [Engine virtuals](api/core.md#engine-virtuals), [Script virtuals](api/core.md#script-virtuals), [Editor and singletons](api/core.md#editor-and-singletons), [Instances and objects](api/core.md#instances-and-objects) |
| [values](api/values.md) | Variants, Strings, StringNames, packed arrays, images and files. | [Variants](api/values.md#variants), [Strings and names](api/values.md#strings-and-names), [Packed arrays](api/values.md#packed-arrays), [Images and files](api/values.md#images-and-files) |
| [physics](api/physics.md) | Bulk physics bodies, joints, ray casts, shape queries, areas, navigation paths and avoidance agents. | [Physics bodies](api/physics.md#physics-bodies), [Physics joints](api/physics.md#physics-joints), [Ray casts](api/physics.md#ray-casts), [Shape queries](api/physics.md#shape-queries), [Areas](api/physics.md#areas), [Navigation paths](api/physics.md#navigation-paths), [Avoidance agents](api/physics.md#avoidance-agents) |
| [rendering](api/rendering.md) | MultiMesh batches and bulk RenderingServer instances, decals, fog, occluders, notifiers, cameras, skeletons, canvas items. | [MultiMesh batches](api/rendering.md#multimesh-batches), [Server instances](api/rendering.md#server-instances), [Server decals](api/rendering.md#server-decals), [Server fog volumes](api/rendering.md#server-fog-volumes), [Server occluders](api/rendering.md#server-occluders), [Server visibility notifiers](api/rendering.md#server-visibility-notifiers), [Server cameras](api/rendering.md#server-cameras), [Skeleton bones](api/rendering.md#skeleton-bones), [Canvas items](api/rendering.md#canvas-items) |
| [lighting](api/lighting.md) | Bulk RenderingServer lights, lightmaps, reflection probes and voxel GI. | [Server lights](api/lighting.md#server-lights), [Server lightmaps](api/lighting.md#server-lightmaps), [Server reflection probes](api/lighting.md#server-reflection-probes), [Server voxel GI](api/lighting.md#server-voxel-gi) |
| [particles](api/particles.md) | Bulk RenderingServer particles. | [Server particles](api/particles.md#server-particles) |
| [runtime](api/runtime.md) | Worker threads, temp memory, coroutines and waits, errors, generated bindings, alias packages, Odin-to-engine type mapping. | [Worker threads](api/runtime.md#worker-threads), [Temp memory and threads](api/runtime.md#temp-memory-and-threads), [Coroutines and waits](api/runtime.md#coroutines-and-waits), [Errors](api/runtime.md#errors), [Generated bindings](api/runtime.md#generated-bindings), [Alias packages](api/runtime.md#alias-packages), [Type mapping](api/runtime.md#type-mapping) |
