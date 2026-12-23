// Timing loops for the paths the bindings own: engine-to-Odin method calls (driven from bench.gd)
// and Odin-to-engine calls and construction (driven here, so GDScript's own cost stays out).
package bench

import "base:intrinsics"
import "core:mem"
import "core:reflect"
import "core:strings"
import "core:time"
import gde "../../gdextension"
import "../../godot"
import "../../godot/AABB"
import "../../godot/Array"
import "../../godot/Basis"
import "../../godot/Callable"
import "../../godot/Color"
import "../../godot/Dictionary"
import "../../godot/FileAccess"
import "../../godot/Image"
import "../../godot/NavigationMesh"
import "../../godot/NavigationPathQueryParameters3D"
import "../../godot/NavigationServer3D"
import "../../godot/Node"
import "../../godot/Node2D"
import "../../godot/Node3D"
import "../../godot/NodePath"
import "../../godot/PackedByteArray"
import "../../godot/PackedColorArray"
import "../../godot/PackedFloat32Array"
import "../../godot/PackedFloat64Array"
import "../../godot/PackedInt32Array"
import "../../godot/PackedInt64Array"
import "../../godot/PackedStringArray"
import "../../godot/PackedVector2Array"
import "../../godot/PackedVector3Array"
import "../../godot/PackedVector4Array"
import "../../godot/PhysicsDirectSpaceState3D"
import "../../godot/PhysicsRayQueryParameters3D"
import "../../godot/PhysicsServer2D"
import "../../godot/PhysicsServer3D"
import "../../godot/PhysicsShapeQueryParameters3D"
import "../../godot/Plane"
import "../../godot/Projection"
import "../../godot/Quaternion"
import "../../godot/Rect2"
import "../../godot/Rect2i"
import "../../godot/RefCounted"
import "../../godot/RenderingServer"
import "../../godot/Signal"
import "../../godot/Skeleton2D"
import "../../godot/Skeleton3D"
import "../../godot/String"
import "../../godot/StringName"
import "../../godot/Transform2D"
import "../../godot/Transform3D"
import "../../godot/Vector3"
import "../../godot/Vector3i"

@(export, link_name = "bench_init")
bench_init :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
	return godot.entry(gpa, lib, init, register)
}

// A counter GDScript calls in a loop, typed (ptrcall) and untyped (Variant call).
Bench :: struct {
	total: i64,
	// A float property GDScript reads and writes in a loop.
	rate:  f64,
	// The objects `instance_move` moves: MeshInstance3D children grabbed by `instance_grab`, or
	// bare RenderingServer instances made by `instance_make`.
	nodes: [dynamic]godot.Node3D `godot:"-"`,
	rids:  [dynamic]godot.RID `godot:"-"`,
	places: [dynamic]godot.Transform3D `godot:"-"`,
	// The 2D objects `canvas_move` moves: Sprite2D children grabbed by `canvas_grab`, or bare
	// canvas items made by `canvas_make`.
	sprites: [dynamic]godot.Node2D `godot:"-"`,
	items:   [dynamic]godot.RID `godot:"-"`,
	spots:   [dynamic]godot.Transform2D `godot:"-"`,
	// The spheres the ray benches cast at, made by `ray_bodies_make`.
	ray_bodies: []godot.RID `godot:"-"`,
	ray_shape:  godot.RID `godot:"-"`,
	// The kinematic spheres of the area bench and, when it makes them, the areas they move in and
	// out of, made by `area_make`; the log the areas write to, and its storage.
	area_rids:   []godot.RID `godot:"-"`,
	area_bodies: []godot.RID `godot:"-"`,
	area_states: []godot.PhysicsDirectBodyState3D `godot:"-"`,
	area_places: []godot.Transform3D `godot:"-"`,
	area_shape:  godot.RID `godot:"-"`,
	area_events: []godot.Area_Event `godot:"-"`,
	area_log:    godot.Area_Log `godot:"-"`,
	// The navigation map of the path bench, a square grid of `nav_side` squares a side, made by
	// `nav_map_make`, with its one region and mesh.
	nav_map:    godot.RID `godot:"-"`,
	nav_region: godot.RID `godot:"-"`,
	nav_mesh:   godot.NavigationMesh `godot:"-"`,
	nav_side:   int `godot:"-"`,
	// The avoidance agents of the agent bench, made by `agent_make` or handed over by `agent_adopt`,
	// where they stand and what they want, and where their callbacks write when the library made them.
	agent_rids:       [dynamic]godot.RID `godot:"-"`,
	agent_at:         [dynamic]godot.Vector3 `godot:"-"`,
	agent_wants:      [dynamic]godot.Vector3 `godot:"-"`,
	agent_velocities: []godot.Vector3 `godot:"-"`,
	agent_sink:       godot.Agent_Velocities_3D `godot:"-"`,
	agent_owned:      bool `godot:"-"`,
	// The bare omni lights of the light bench, made by `light_make`, with their instances, or its
	// bare canvas lights, made by `canvas_light_make`, where they stand and what energy each has
	// this frame.
	light_rids:      [dynamic]godot.RID `godot:"-"`,
	light_instances: [dynamic]godot.RID `godot:"-"`,
	light_places:    [dynamic]godot.Transform3D `godot:"-"`,
	light_places_2d: [dynamic]godot.Transform2D `godot:"-"`,
	light_energies:  [dynamic]f32 `godot:"-"`,
	// The bare canvas light occluders of the occluder bench, made by `occluder_make`, all casting
	// one square polygon, and where each stands this frame.
	occluder_rids:    [dynamic]godot.RID `godot:"-"`,
	occluder_places:  [dynamic]godot.Transform2D `godot:"-"`,
	occluder_polygon: godot.RID `godot:"-"`,
	// The bare particle systems of the particle bench, made by `particle_make`, with their
	// instances, and where each emitter stands this frame.
	particle_rids:      [dynamic]godot.RID `godot:"-"`,
	particle_instances: [dynamic]godot.RID `godot:"-"`,
	particle_places:    [dynamic]godot.Transform3D `godot:"-"`,
	// The bare 2D particle systems of the canvas particle bench, made by `canvas_particle_make`,
	// with their canvas items and where `canvas_particle_move` last put them.
	canvas_particle_rids:   [dynamic]godot.RID `godot:"-"`,
	canvas_particle_items:  [dynamic]godot.RID `godot:"-"`,
	canvas_particle_places: [dynamic]godot.Transform2D `godot:"-"`,
	// The bare joints of the joint bench, hinges made by `joint_make` or springs by `spring_make`
	// between two static bodies, the value each has this frame, and the bodies and their shape.
	joint_rids:   [dynamic]godot.RID `godot:"-"`,
	joint_limits: [dynamic]f32 `godot:"-"`,
	joint_bodies: [2]godot.RID `godot:"-"`,
	joint_shape:  godot.RID `godot:"-"`,
}

// A class with many fields, for timing how a property name finds its field: GDScript reads the
// last one, and asks for `script`, which no field answers.
Wide :: struct {
	f00: i64,
	f01: i64,
	f02: i64,
	f03: i64,
	f04: i64,
	f05: i64,
	f06: i64,
	f07: i64,
	f08: i64,
	f09: i64,
	f10: i64,
	f11: i64,
	f12: i64,
	f13: i64,
	f14: i64,
	f15: i64,
	f16: i64,
	f17: i64,
	f18: i64,
	f19: i64,
	f20: i64,
	f21: i64,
	f22: i64,
	f23: i64,
	f24: i64,
	f25: i64,
	f26: i64,
	f27: i64,
	f28: i64,
	f29: i64,
	f30: i64,
	f31: i64,
	f32: i64,
	f33: i64,
	f34: i64,
	f35: i64,
	f36: i64,
	f37: i64,
	f38: i64,
	f39: i64,
}

// `Bench.ping(x)`, emitted from Odin with no connections.
ping: ^godot.StringName

// A node whose `_process` override counts calls, for timing the engine's virtual dispatch into Odin.
Ticker :: struct {
	ticks: i64,
}

register :: proc() {
	t := godot.class(Ticker, "BenchTicker", "Node")
	godot.override_node_process(t, tick)
	c := godot.class(Bench, "Bench", "RefCounted")
	godot.fields(c)
	godot.fields(godot.class(Wide, "BenchWide", "RefCounted"))
	ping = godot.signal(c, "ping", godot.Arg{name = "x", type = .INT})
	godot.method(c, "emit_ns", emit_ns, {"n"})
	godot.method(c, "odin_callable", odin_callable)
	godot.method(c, "odin_callable_plain", odin_callable_plain)
	godot.method(c, "add", add, {"x"})
	godot.method(c, "add3", add3, {"a", "b", "c"})
	godot.method(c, "construct_ns", construct_ns, {"n"})
	godot.method(c, "engine_call_ns", engine_call_ns, {"n"})
	godot.method(c, "packed_get_ns", packed_get_ns, {"xs", "n"})
	godot.method(c, "packed_read_ns", packed_read_ns, {"xs", "n"})
	godot.method(c, "packed_build_ns", packed_build_ns, {"fast", "n"})
	godot.method(c, "string_scan_ns", string_scan_ns, {"s", "fast", "n"})
	godot.method(c, "array_read_ns", array_read_ns, {"xs", "fast", "n"})
	godot.method(c, "array_build_ns", array_build_ns, {"typed", "fast", "n"})
	godot.method(c, "array_write_ns", array_write_ns, {"typed", "fast", "n"})
	godot.method(c, "dict_iter_ns", dict_iter_ns, {"d", "fast", "n"})
	godot.method(c, "dict_build_ns", dict_build_ns, {"fast", "n"})
	godot.method(c, "dict_get_ns", dict_get_ns, {"kind", "n"})
	godot.method(c, "image_fill_ns", image_fill_ns, {"fast", "n"})
	godot.method(c, "multimesh_ns", multimesh_ns, {"multimesh", "count", "fast", "n"})
	godot.method(c, "file_read_ns", file_read_ns, {"path", "fast", "n"})
	godot.method(c, "task_ns", task_ns, {"n"})
	godot.method(c, "group_item_ns", group_item_ns, {"n"})
	godot.method(c, "parallel_for_ns", parallel_for_ns, {"parallel", "n"})
	godot.method(c, "body_read_ns", body_read_ns, {"space", "count", "fast", "n"})
	godot.method(c, "ray_bodies_make", ray_bodies_make, {"space", "count"})
	godot.method(c, "ray_bodies_free", ray_bodies_free)
	godot.method(c, "ray_cast_ns", ray_cast_ns, {"space", "batch", "n"})
	godot.method(c, "shape_query_ns", shape_query_ns, {"space", "batch", "n"})
	godot.method(c, "nav_map_make", nav_map_make, {"side"})
	godot.method(c, "nav_map_ready", nav_map_ready)
	godot.method(c, "agent_spot", agent_spot, {"i"})
	godot.method(c, "agent_make", agent_make, {"map", "count", "logged"})
	godot.method(c, "agent_adopt", agent_adopt, {"agent"})
	godot.method(c, "agent_rid", agent_rid, {"i"})
	godot.method(c, "agent_push", agent_push, {"tick"})
	godot.method(c, "agent_drain", agent_drain)
	godot.method(c, "agent_free", agent_free)
	godot.method(c, "nav_map_free", nav_map_free)
	godot.method(c, "nav_paths_ns", nav_paths_ns, {"count", "batch", "n"})
	godot.method(c, "skeleton_ns", skeleton_ns, {"skeleton", "write", "n"})
	godot.method(c, "skeleton_2d_ns", skeleton_2d_ns, {"skeleton", "n"})
	godot.method(c, "swarm_ns", swarm_ns, {"space", "multimesh", "count", "fast", "n"})
	godot.method(c, "instance_grab", instance_grab, {"parent"})
	godot.method(c, "instance_make", instance_make, {"mesh", "scenario", "count"})
	godot.method(c, "instance_move", instance_move, {"t"})
	godot.method(c, "instance_free", instance_free)
	godot.method(c, "canvas_grab", canvas_grab, {"parent"})
	godot.method(c, "canvas_make", canvas_make, {"canvas", "texture", "count"})
	godot.method(c, "canvas_move", canvas_move, {"t"})
	godot.method(c, "canvas_free", canvas_free)
	godot.method(c, "light_make", light_make, {"scenario", "count"})
	godot.method(c, "light_move", light_move, {"t"})
	godot.method(c, "light_free", light_free)
	godot.method(c, "canvas_light_make", canvas_light_make, {"canvas", "texture", "count"})
	godot.method(c, "canvas_light_move", canvas_light_move, {"t"})
	godot.method(c, "canvas_light_free", canvas_light_free)
	godot.method(c, "occluder_make", occluder_make, {"canvas", "count"})
	godot.method(c, "particle_make", particle_make, {"scenario", "process_material", "mesh", "count"})
	godot.method(c, "particle_move", particle_move, {"t"})
	godot.method(c, "particle_free", particle_free)
	godot.method(c, "canvas_particle_make", canvas_particle_make, {"canvas", "process_material", "mesh", "count"})
	godot.method(c, "canvas_particle_move", canvas_particle_move, {"t"})
	godot.method(c, "canvas_particle_free", canvas_particle_free)
	godot.method(c, "occluder_move", occluder_move, {"t"})
	godot.method(c, "occluder_free", occluder_free)
	godot.method(c, "joint_make", joint_make, {"space", "count"})
	godot.method(c, "joint_tune", joint_tune, {"t"})
	godot.method(c, "joint_free", joint_free)
	godot.method(c, "spring_make", spring_make, {"space", "count"})
	godot.method(c, "spring_tune", spring_tune, {"t"})
	godot.method(c, "spring_free", spring_free)
	godot.method(c, "area_make", area_make, {"space", "count", "areas", "logged"})
	godot.method(c, "area_rid", area_rid, {"i"})
	godot.method(c, "area_body", area_body, {"i"})
	godot.method(c, "area_toggle", area_toggle, {"tick"})
	godot.method(c, "area_drain", area_drain)
	godot.method(c, "area_free", area_free)
	godot.method(c, "callable_call_ns", callable_call_ns, {"f", "n"})
	godot.method(c, "ident_ns", ident_ns, {"kind", "n"})
	godot.method(c, "scene_path_ns", scene_path_ns, {"root", "scene", "n"})
	godot.method(c, "vector_ns", vector_ns, {"kind", "n"})
	godot.method(c, "vectori_ns", vectori_ns, {"kind", "n"})
	godot.method(c, "color_ns", color_ns, {"kind", "n"})
	godot.method(c, "basis_ns", basis_ns, {"kind", "n"})
	godot.method(c, "transform_ns", transform_ns, {"kind", "n"})
	godot.method(c, "string_ns", string_ns, {"kind", "n"})
	godot.method(c, "quaternion_ns", quaternion_ns, {"kind", "n"})
	godot.method(c, "product_ns", product_ns, {"kind", "n"})
	godot.method(c, "plane_ns", plane_ns, {"kind", "n"})
	godot.method(c, "aabb_ns", aabb_ns, {"kind", "n"})
	godot.method(c, "rect2_ns", rect2_ns, {"kind", "n"})
	godot.method(c, "projection_ns", projection_ns, {"kind", "n"})
	godot.method(c, "utility_ns", utility_ns, {"kind", "n"})
	godot.method(c, "variant_utility_ns", variant_utility_ns, {"kind", "n"})
	godot.method(c, "packed_ns", packed_ns, {"kind", "n"})
	godot.method(c, "packed_sort_ns", packed_sort_ns, {"kind", "size", "n"})
	godot.method(c, "array_ns", array_ns, {"kind", "n"})
	godot.method(c, "dict_ns", dict_ns, {"kind", "n"})
	godot.method(c, "replaced_count", replaced_count)
	godot.method(c, "replaced_label", replaced_label, {"index", "engine"})
	godot.method(c, "replaced_ns", replaced_ns, {"index", "engine", "n"})
	godot.method(c, "text_len", text_len, {"s"})
	godot.method(c, "string_len", string_len, {"s"})
}

// Adds `x` to the total and answers the new total.
add :: proc(self: ^Bench, x: i64) -> i64 {
	self.total += x
	return self.total
}

// Adds `a`, `b` and `c` to the total and answers the new total.
add3 :: proc(self: ^Bench, a, b, c: i64) -> i64 {
	self.total += a + b + c
	return self.total
}

// Nanoseconds per `godot.construct` of a RefCounted and its release, over `n` rounds.
construct_ns :: proc(self: ^Bench, n: i64) -> f64 {
	start := time.tick_now()
	for _ in 0 ..< n {
		godot.release(godot.construct(godot.RefCounted))
	}
	return f64(time.tick_since(start)) / f64(n)
}

// Nanoseconds per engine method call by ptrcall (RefCounted.get_reference_count), over `n` rounds.
engine_call_ns :: proc(self: ^Bench, n: i64) -> f64 {
	rc := godot.construct(godot.RefCounted)
	defer godot.release(rc)
	sum: i64
	start := time.tick_now()
	for _ in 0 ..< n {
		sum += RefCounted.get_reference_count(rc)
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += sum
	return ns
}

// Nanoseconds per element to sum `xs` with `packed_int64_array_get`, over `n` rounds.
packed_get_ns :: proc(self: ^Bench, xs: godot.PackedInt64Array, n: i64) -> f64 {
	xs := xs
	sum: i64
	start := time.tick_now()
	for _ in 0 ..< n {
		for i in 0 ..< PackedInt64Array.size(&xs) { sum += PackedInt64Array.get(&xs, i) }
	}
	ns := f64(time.tick_since(start)) / f64(n * PackedInt64Array.size(&xs))
	self.total += sum
	return ns
}

// Nanoseconds per element to sum `xs` through `packed_read`, over `n` rounds.
packed_read_ns :: proc(self: ^Bench, xs: godot.PackedInt64Array, n: i64) -> f64 {
	xs := xs
	sum: i64
	start := time.tick_now()
	for _ in 0 ..< n {
		for x in godot.packed_read(&xs) { sum += x }
	}
	ns := f64(time.tick_since(start)) / f64(n * PackedInt64Array.size(&xs))
	self.total += sum
	return ns
}

// Nanoseconds per element to build a 1000-element PackedInt64Array: from a slice with `packed_of`
// when `fast`, else by `resize` and one `set` per element. Over `n` rounds.
packed_build_ns :: proc(self: ^Bench, fast: bool, n: i64) -> f64 {
	src: [1000]i64
	for &x, i in src { x = i64(i) }
	start := time.tick_now()
	for _ in 0 ..< n {
		out: godot.PackedInt64Array
		if fast {
			out = godot.packed_of(src[:])
		} else {
			out = PackedInt64Array.new()
			PackedInt64Array.resize(&out, len(src))
			for x, i in src { PackedInt64Array.set(&out, i64(i), x) }
		}
		self.total += PackedInt64Array.size(&out)
		PackedInt64Array.destroy(&out)
	}
	return f64(time.tick_since(start)) / f64(n * len(src))
}

// Nanoseconds per character to sum the code points of `s`: in place with `string_read` when `fast`,
// else by one `unicode_at` per character. Over `n` rounds.
string_scan_ns :: proc(self: ^Bench, s: godot.String, fast: bool, n: i64) -> f64 {
	s := s
	sum: i64
	start := time.tick_now()
	for _ in 0 ..< n {
		if fast {
			for c in String.read(&s) { sum += i64(c) }
		} else {
			for i in 0 ..< String.length(&s) { sum += String.unicode_at(&s, i) }
		}
	}
	ns := f64(time.tick_since(start)) / f64(n * String.length(&s))
	self.total += sum
	return ns
}

// Nanoseconds per element to read each element of `xs`: borrowed with `array_at` when `fast`, else
// as a copy from `array_get`, destroyed after. Over `n` rounds.
array_read_ns :: proc(self: ^Bench, xs: godot.Array, fast: bool, n: i64) -> f64 {
	xs := xs
	count := Array.size(&xs)
	sum: i64
	start := time.tick_now()
	for _ in 0 ..< n {
		for i in 0 ..< count {
			if fast {
				sum += i64(godot.variant_tag(Array.at(&xs, i)))
			} else {
				v := Array.get(&xs, i)
				sum += i64(godot.variant_tag(&v))
				gde.variant_destroy(&v)
			}
		}
	}
	ns := f64(time.tick_since(start)) / f64(n * count)
	self.total += sum
	return ns
}

// Nanoseconds per element to build a 1000-int Array, an Array[int] when `typed`: from a slice with
// Nanoseconds per lookup in a Dictionary of 1000 int keys, `n` rounds of 1000: by the generated
// `dictionary_get` (kind 0), `dict_get` (1) or `dict_get_into` (2).
dict_get_ns :: proc(self: ^Bench, kind: i64, n: i64) -> f64 {
	keys: [1000]i64
	for &x, i in keys { x = i64(i) }
	d := godot.dict_of(keys[:], keys[:])
	defer godot.destroy[.DICTIONARY](&d)
	sum: i64
	start := time.tick_now()
	for _ in 0 ..< n {
		for k in keys {
			key := godot.variant(k)
			out: godot.Variant
			switch kind {
			case 0:
				out = Dictionary.get(&d, key, {})
			case 1:
				out, _ = godot.dict_get(&d, &key)
			case:
				godot.dict_get_into(&d, &key, &out)
			}
			sum += godot.variant_int(&out)
		}
	}
	ns := f64(time.tick_since(start)) / f64(n * len(keys))
	self.total += sum
	return ns
}

// Nanoseconds per entry to build a Dictionary of 1000 int keys to int values, `n` times: one
// `set` per entry, or `dict_of`.
dict_build_ns :: proc(self: ^Bench, fast: bool, n: i64) -> f64 {
	keys: [1000]i64
	for &x, i in keys { x = i64(i) }
	start := time.tick_now()
	for _ in 0 ..< n {
		out: godot.Dictionary
		if fast {
			out = godot.dict_of(keys[:], keys[:])
		} else {
			out = Dictionary.new()
			for x in keys { Dictionary.set(&out, godot.variant(x), godot.variant(x)) }
		}
		self.total += Dictionary.size(&out)
		godot.destroy[.DICTIONARY](&out)
	}
	return f64(time.tick_since(start)) / f64(n * len(keys))
}

// `array_of` or `array_typed_of` when `fast`, else by one `push_back` each. Over `n` rounds.
array_build_ns :: proc(self: ^Bench, typed, fast: bool, n: i64) -> f64 {
	src: [1000]i64
	for &x, i in src { x = i64(i) }
	start := time.tick_now()
	for _ in 0 ..< n {
		out: godot.Array
		if fast && typed {
			out = Array.typed_of(src[:])
		} else if fast {
			out = Array.of(src[:])
		} else {
			out = Array.new()
			if typed { type_ints(&out) }
			for x in src { Array.push_back(&out, godot.variant(x)) }
		}
		self.total += Array.size(&out)
		Array.destroy(&out)
	}
	return f64(time.tick_since(start)) / f64(n * len(src))
}

// Nanoseconds per element to overwrite every element of a 1000-int Array, an Array[int] when
// `typed`, with an int: through `array_write` or `array_write_typed` when `fast`, else by one `set`
// each. Over `n` rounds.
array_write_ns :: proc(self: ^Bench, typed, fast: bool, n: i64) -> f64 {
	src: [1000]i64
	a := Array.typed_of(src[:]).untyped if typed else Array.of(src[:])
	defer Array.destroy(&a)
	start := time.tick_now()
	for r in 0 ..< n {
		if fast {
			slots := Array.write_typed(&a, i64) if typed else Array.write(&a)
			for &v in slots {
				gde.variant_destroy(&v)
				godot.variant_into(&v, r)
			}
		} else {
			for i in 0 ..< i64(len(src)) { Array.set(&a, i, godot.variant(r)) }
		}
	}
	ns := f64(time.tick_since(start)) / f64(n * len(src))
	self.total += godot.variant_int(Array.at(&a, 0))
	return ns
}

// Types the empty Array `a` to int, as `Array[int]`.
type_ints :: proc "contextless" (a: ^godot.Array) {
	class: godot.StringName
	script: godot.Variant
	gde.array_set_typed(a, .INT, &class, &script)
}

// Nanoseconds per entry to sum the int values of `d`: over `dict_items` read in place when `fast`,
// else by `keys()` and one `get` per key. Over `n` rounds.
dict_iter_ns :: proc(self: ^Bench, d: godot.Dictionary, fast: bool, n: i64) -> f64 {
	d := d
	sum: i64
	start := time.tick_now()
	for _ in 0 ..< n {
		if fast {
			keys, values := godot.dict_items(&d)
			for &v in Array.read(&values) { sum += godot.variant_int(&v) }
			Array.destroy(&keys)
			Array.destroy(&values)
		} else {
			keys := Dictionary.keys(&d)
			for &k in Array.read(&keys) {
				v := Dictionary.get(&d, k, {})
				sum += godot.variant_int(&v)
				gde.variant_destroy(&v)
			}
			Array.destroy(&keys)
		}
	}
	ns := f64(time.tick_since(start)) / f64(n * Dictionary.size(&d))
	self.total += sum
	return ns
}

// Nanoseconds per pixel to fill a 64x64 RGBA8 Image: through `image_write` when `fast`, else by
// one `set_pixel` per pixel. Over `n` rounds.
image_fill_ns :: proc(self: ^Bench, fast: bool, n: i64) -> f64 {
	SIDE :: 64
	img := Image.create_empty(SIDE, SIDE, false, .FORMAT_RGBA8)
	defer godot.release(img)
	start := time.tick_now()
	for r in 0 ..< n {
		if fast {
			px := godot.image_write(img)
			for i := 0; i < len(px); i += 4 { px[i], px[i + 1], px[i + 2], px[i + 3] = u8(r), 0, 0, 255 }
		} else {
			c := godot.Color{f32(r & 255) / 255, 0, 0, 1}
			for y in 0 ..< i64(SIDE) {
				for x in 0 ..< i64(SIDE) { Image.set_pixel(img, x, y, c) }
			}
		}
	}
	ns := f64(time.tick_since(start)) / f64(n * SIDE * SIDE)
	self.total += Image.get_data_size(img)
	return ns
}

// Nanoseconds per instance to write the transforms of all `count` 3D instances of `multimesh`,
// a new set each round, over `n` rounds: in one `multimesh_batch_send` of a Multimesh_Batch when
// `fast`, else one RenderingServer.multimesh_instance_set_transform each. multimesh_bench.gd runs
// it on a real renderer; the headless one does nothing with either.
multimesh_ns :: proc(self: ^Bench, multimesh: godot.RID, count: i64, fast: bool, n: i64) -> f64 {
	rs := RenderingServer.singleton()
	b := godot.multimesh_batch_make(multimesh, int(count))
	defer godot.multimesh_batch_destroy(&b)
	start := time.tick_now()
	for r in 0 ..< n {
		for i in 0 ..< int(count) {
			t := godot.Transform3D{basis = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, origin = {f32(i), f32(r), 0}}
			if fast { godot.multimesh_put_transform(&b, i, t) } else { RenderingServer.multimesh_instance_set_transform(rs, multimesh, i64(i), t) }
		}
		if fast { godot.multimesh_batch_send(&b) }
	}
	return f64(time.tick_since(start)) / f64(n * count)
}

// Nanoseconds per 4 KiB chunk to read the file at `path` from start to end: into an Odin buffer with
// `file_read` when `fast`, else as a new PackedByteArray from `get_buffer`, read in place and
// destroyed. Over `n` rounds.
file_read_ns :: proc(self: ^Bench, path: godot.String, fast: bool, n: i64) -> f64 {
	CHUNK :: 4096
	f := FileAccess.open(path, .READ)
	if f == nil { return -1 }
	defer godot.release(f)
	buf: [CHUNK]u8
	sum, chunks: i64
	start := time.tick_now()
	for _ in 0 ..< n {
		FileAccess.seek(f, 0)
		for {
			got: int
			if fast {
				got = godot.file_read(f, buf[:])
				sum += i64(buf[0])
			} else {
				b := FileAccess.get_buffer(f, CHUNK)
				bytes := godot.packed_read(&b)
				got = len(bytes)
				if got > 0 { sum += i64(bytes[0]) }
				PackedByteArray.destroy(&b)
			}
			chunks += 1
			if got < CHUNK { break }
		}
	}
	ns := f64(time.tick_since(start)) / f64(chunks)
	self.total += sum
	return ns
}

// Bumps one counter, as a worker task.
bump_task :: proc(x: ^i64) { x^ += 1 }

// Bumps the counter for index `i`, as one call of a group.
bump_item :: proc(xs: ^[1024]i64, i: int) { xs[i] += 1 }

// Nanoseconds per task to queue one `run_task` and wait for it, `n` times in a row.
task_ns :: proc(self: ^Bench, n: i64) -> f64 {
	x: i64
	start := time.tick_now()
	for _ in 0 ..< n { godot.wait_task(godot.run_task(bump_task, &x)) }
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += x
	return ns
}

// Nanoseconds per call of a 1024-call `run_group`, waited for, over `n` groups.
group_item_ns :: proc(self: ^Bench, n: i64) -> f64 {
	xs: [1024]i64
	start := time.tick_now()
	for _ in 0 ..< n { godot.wait_group(godot.run_group(bump_item, &xs, len(xs))) }
	ns := f64(time.tick_since(start)) / f64(n * len(xs))
	self.total += xs[0]
	return ns
}

PARTICLES :: 1 << 20

// Particles moved by one step: each position plus its velocity times the step.
Particles :: struct {
	pos, vel: []godot.Vector3,
}

move_particles :: proc(p: ^Particles, begin, end: int) {
	for i in begin ..< end { p.pos[i] += p.vel[i] * (1.0 / 60.0) }
}

// Nanoseconds per particle to move `PARTICLES` of them one step, `n` steps, in one serial loop or
// with `parallel_for` in chunks of 16384.
parallel_for_ns :: proc(self: ^Bench, parallel: bool, n: i64) -> f64 {
	p := Particles{pos = make([]godot.Vector3, PARTICLES), vel = make([]godot.Vector3, PARTICLES)}
	defer delete(p.pos)
	defer delete(p.vel)
	for &v, i in p.vel { v = {f32(i & 7), 1, -1} }
	start := time.tick_now()
	for _ in 0 ..< n {
		if parallel { godot.parallel_for(move_particles, &p, PARTICLES, 16384) } else { move_particles(&p, 0, PARTICLES) }
	}
	ns := f64(time.tick_since(start)) / f64(n * PARTICLES)
	self.total += i64(p.pos[PARTICLES - 1].x)
	return ns
}

// Where object `i` of a grid of 100 a row stands at time `t`, the same for nodes and instances, so
// instance_bench.gd prices the two paths on one motion.
instance_at :: #force_inline proc "contextless" (i: int, t: f32) -> godot.Transform3D {
	x := f32(i % 100) * 2
	z := f32(i / 100) * 2
	return {basis = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, origin = {x, 0.5 + 0.25 * f32(i % 7) * t, z}}
}

// Takes every child of `parent` as a node `instance_move` moves through set_global_transform.
instance_grab :: proc(self: ^Bench, parent: godot.Node) {
	n := Node.get_child_count(parent, false)
	for i in 0 ..< n { append(&self.nodes, godot.Node3D(Node.get_child(parent, i, false))) }
}

// Makes `count` bare RenderingServer instances of `mesh` in `scenario`, with no node each, through
// `instances_make`.
instance_make :: proc(self: ^Bench, mesh, scenario: godot.RID, count: i64) {
	resize(&self.rids, int(count))
	resize(&self.places, int(count))
	godot.instances_make(mesh, scenario, self.rids[:])
	for &t, i in self.places { t = instance_at(i, 0) }
	godot.instances_set_transforms(self.rids[:], self.places[:])
}

// Moves every grabbed node, then every made instance, to its place at `t`: the instances through
// `instances_set_transforms`, from one slice of places written first.
instance_move :: proc(self: ^Bench, t: f64) {
	for nd, i in self.nodes { Node3D.set_global_transform(nd, instance_at(i, f32(t))) }
	for &p, i in self.places { p = instance_at(i, f32(t)) }
	godot.instances_set_transforms(self.rids[:], self.places[:])
}

// Lets go of the grabbed nodes, which their parent still owns, and frees the made instances.
instance_free :: proc(self: ^Bench) {
	godot.instances_free(self.rids[:])
	clear(&self.nodes)
	clear(&self.rids)
	clear(&self.places)
}

// The energy light `i` of the light bench flickers to at time `t`, the same for nodes and bare
// lights, so light_bench.gd prices the two paths on one flicker.
light_energy :: #force_inline proc "contextless" (i: int, t: f32) -> f32 {
	return 1 + 0.5 * f32(i % 5) * t
}

// Makes `count` bare omni lights of range 3 in `scenario`, with no node each, through `lights_make`,
// each where instance `i` of the instance bench stands at time 0.
light_make :: proc(self: ^Bench, scenario: godot.RID, count: i64) {
	n := int(count)
	resize(&self.light_rids, n)
	resize(&self.light_instances, n)
	resize(&self.light_places, n)
	resize(&self.light_energies, n)
	godot.lights_make(.LIGHT_OMNI, scenario, self.light_rids[:], self.light_instances[:])
	for &e in self.light_energies { e = 3 }
	godot.lights_set_params(self.light_rids[:], .LIGHT_PARAM_RANGE, self.light_energies[:])
	for &t, i in self.light_places { t = instance_at(i, 0) }
	for &e, i in self.light_energies { e = light_energy(i, 0) }
	godot.instances_set_transforms(self.light_instances[:], self.light_places[:])
	godot.lights_set_params(self.light_rids[:], .LIGHT_PARAM_ENERGY, self.light_energies[:])
}

// Moves every made light to its place at `t` and gives it its energy at `t`, from one slice of
// places and one of energies written first.
light_move :: proc(self: ^Bench, t: f64) {
	for &p, i in self.light_places { p = instance_at(i, f32(t)) }
	for &e, i in self.light_energies { e = light_energy(i, f32(t)) }
	godot.instances_set_transforms(self.light_instances[:], self.light_places[:])
	godot.lights_set_params(self.light_rids[:], .LIGHT_PARAM_ENERGY, self.light_energies[:])
}

light_free :: proc(self: ^Bench) {
	godot.lights_free(self.light_rids[:], self.light_instances[:])
	clear(&self.light_rids)
	clear(&self.light_instances)
	clear(&self.light_places)
	clear(&self.light_energies)
}

// Makes `count` bare canvas point lights on `canvas`, with no node each, through
// `canvas_lights_make`, each lighting where `texture` covers, where 2D object `i` of the canvas
// bench stands at time 0.
canvas_light_make :: proc(self: ^Bench, canvas, texture: godot.RID, count: i64) {
	n := int(count)
	resize(&self.light_rids, n)
	resize(&self.light_places_2d, n)
	resize(&self.light_energies, n)
	godot.canvas_lights_make(.CANVAS_LIGHT_MODE_POINT, canvas, texture, self.light_rids[:])
	canvas_light_move(self, 0)
}

// Moves every made canvas light to its place at `t` and gives it its energy at `t`, from one slice
// of places and one of energies written first.
canvas_light_move :: proc(self: ^Bench, t: f64) {
	for &p, i in self.light_places_2d { p = canvas_at(i, f32(t)) }
	for &e, i in self.light_energies { e = light_energy(i, f32(t)) }
	godot.canvas_lights_set_transforms(self.light_rids[:], self.light_places_2d[:])
	godot.canvas_lights_set_energies(self.light_rids[:], self.light_energies[:])
}

canvas_light_free :: proc(self: ^Bench) {
	godot.canvas_lights_free(self.light_rids[:])
	clear(&self.light_rids)
	clear(&self.light_places_2d)
	clear(&self.light_energies)
}

// Makes `count` bare canvas light occluders on `canvas`, with no node each, through
// `canvas_occluders_make`, all casting one closed 4 by 4 square, where 2D object `i` of the canvas
// bench stands at time 0.
occluder_make :: proc(self: ^Bench, canvas: godot.RID, count: i64) {
	n := int(count)
	resize(&self.occluder_rids, n)
	resize(&self.occluder_places, n)
	square := [4]godot.Vector2{{-2, -2}, {2, -2}, {2, 2}, {-2, 2}}
	self.occluder_polygon = godot.canvas_occluder_polygon_make(square[:], true, .CANVAS_OCCLUDER_POLYGON_CULL_DISABLED)
	godot.canvas_occluders_make(canvas, self.occluder_polygon, self.occluder_rids[:])
	occluder_move(self, 0)
}

// Moves every made occluder to its place at `t`, from one slice of places written first.
occluder_move :: proc(self: ^Bench, t: f64) {
	for &p, i in self.occluder_places { p = canvas_at(i, f32(t)) }
	godot.canvas_occluders_set_transforms(self.occluder_rids[:], self.occluder_places[:])
}

occluder_free :: proc(self: ^Bench) {
	godot.canvas_occluders_free(self.occluder_rids[:])
	RenderingServer.free_rid(RenderingServer.singleton(), self.occluder_polygon)
	self.occluder_polygon = {}
	clear(&self.occluder_rids)
	clear(&self.occluder_places)
}

// Makes `count` bare particle systems in `scenario`, with no node each, through `particles_make`,
// each running `process_material`, drawing `mesh` and keeping 8 particles of a second out, as a
// GPUParticles3D node does by default, emitting from where instance `i` of the instance bench
// stands at time 0.
particle_make :: proc(self: ^Bench, scenario, process_material, mesh: godot.RID, count: i64) {
	n := int(count)
	resize(&self.particle_rids, n)
	resize(&self.particle_instances, n)
	resize(&self.particle_places, n)
	godot.particles_make(scenario, process_material, mesh, 8, self.particle_rids[:], self.particle_instances[:])
	for &p, i in self.particle_places { p = instance_at(i, 0) }
	godot.instances_set_transforms(self.particle_instances[:], self.particle_places[:])
	emitting := make([]bool, n, context.temp_allocator)
	for &e in emitting { e = true }
	godot.particles_set_emitting(self.particle_rids[:], emitting)
}

// Moves every made emitter to its place at `t`, from one slice of transforms.
particle_move :: proc(self: ^Bench, t: f64) {
	for &p, i in self.particle_places { p = instance_at(i, f32(t)) }
	godot.instances_set_transforms(self.particle_instances[:], self.particle_places[:])
}

particle_free :: proc(self: ^Bench) {
	godot.particles_free(self.particle_rids[:], self.particle_instances[:])
	clear(&self.particle_rids)
	clear(&self.particle_instances)
	clear(&self.particle_places)
}

// Makes `count` bare 2D particle systems on `canvas`, with no node each, through
// `canvas_particles_make`, each running `process_material`, drawing `mesh` with no texture and
// keeping 8 particles of a second out, as a GPUParticles2D does by default, where 2D object `i`
// stands at time 0, all emitting. Free with `canvas_particle_free`.
canvas_particle_make :: proc(self: ^Bench, canvas, process_material, mesh: godot.RID, count: i64) {
	n := int(count)
	resize(&self.canvas_particle_rids, n)
	resize(&self.canvas_particle_items, n)
	resize(&self.canvas_particle_places, n)
	godot.canvas_particles_make(canvas, process_material, mesh, {}, 8, self.canvas_particle_rids[:], self.canvas_particle_items[:])
	canvas_particle_move(self, 0)
	emitting := make([]bool, n, context.temp_allocator)
	for &e in emitting { e = true }
	godot.particles_set_emitting(self.canvas_particle_rids[:], emitting)
}

// Moves every made 2D emitter to its place at `t`, from one slice of places written first.
canvas_particle_move :: proc(self: ^Bench, t: f64) {
	for &p, i in self.canvas_particle_places { p = canvas_at(i, f32(t)) }
	godot.canvas_particles_set_transforms(self.canvas_particle_rids[:], self.canvas_particle_items[:], self.canvas_particle_places[:])
}

canvas_particle_free :: proc(self: ^Bench) {
	godot.canvas_particles_free(self.canvas_particle_rids[:], self.canvas_particle_items[:])
	clear(&self.canvas_particle_rids)
	clear(&self.canvas_particle_items)
	clear(&self.canvas_particle_places)
}

// The upper limit hinge `i` of the joint bench swings to at time `t`, in radians, the same for
// nodes and bare joints, so joint_bench.gd prices the two paths on one sweep.
joint_limit :: #force_inline proc "contextless" (i: int, t: f64) -> f32 { return f32(0.5 + 0.1 * f64(i % 7) * t) }

// Makes two static bodies in `space` and `count` bare hinge joints between them, with no node each,
// through `joints_make_3d`. Static bodies keep the solver out of the bench. Free with `joint_free`.
joint_make :: proc(self: ^Bench, space: godot.RID, count: i64) {
	ps := PhysicsServer3D.singleton()
	self.joint_shape = PhysicsServer3D.sphere_shape_create(ps)
	PhysicsServer3D.shape_set_data(ps, self.joint_shape, godot.variant(f64(0.5)))
	at := [2]godot.Transform3D{{Basis.new(), {0, 0, 0}}, {Basis.new(), {0, -1.5, 0}}}
	godot.physics_bodies_make_3d(space, self.joint_shape, .BODY_MODE_STATIC, at[:], self.joint_bodies[:])
	n := int(count)
	resize(&self.joint_rids, n)
	resize(&self.joint_limits, n)
	as := make([]godot.RID, n, context.temp_allocator)
	bs := make([]godot.RID, n, context.temp_allocator)
	fa := make([]godot.Transform3D, n, context.temp_allocator)
	fb := make([]godot.Transform3D, n, context.temp_allocator)
	for i in 0 ..< n {
		as[i], bs[i] = self.joint_bodies[0], self.joint_bodies[1]
		fa[i], fb[i] = {Basis.new(), {0, -0.75, 0}}, {Basis.new(), {0, 0.75, 0}}
	}
	godot.joints_make_3d(.JOINT_TYPE_HINGE, as, bs, fa, fb, self.joint_rids[:])
	joint_tune(self, 0)
}

// Gives every made joint its upper limit at `t`, from one slice of values.
joint_tune :: proc(self: ^Bench, t: f64) {
	for &l, i in self.joint_limits { l = joint_limit(i, t) }
	godot.hinge_joints_set_params_3d(self.joint_rids[:], .HINGE_JOINT_LIMIT_UPPER, self.joint_limits[:])
}

joint_free :: proc(self: ^Bench) {
	godot.joints_free_3d(self.joint_rids[:])
	godot.physics_bodies_free_3d(self.joint_bodies[:])
	PhysicsServer3D.free_rid(PhysicsServer3D.singleton(), self.joint_shape)
	clear(&self.joint_rids)
	clear(&self.joint_limits)
}

// Makes two static bodies in the 2D `space` and `count` bare damped springs between them, with no
// node each, through `joints_make_springs_2d`. Free with `spring_free`.
spring_make :: proc(self: ^Bench, space: godot.RID, count: i64) {
	ps := PhysicsServer2D.singleton()
	self.joint_shape = PhysicsServer2D.circle_shape_create(ps)
	PhysicsServer2D.shape_set_data(ps, self.joint_shape, godot.variant(f64(8)))
	at := [2]godot.Transform2D{{x = {1, 0}, y = {0, 1}}, {x = {1, 0}, y = {0, 1}, origin = {0, 50}}}
	godot.physics_bodies_make_2d(space, self.joint_shape, .BODY_MODE_STATIC, at[:], self.joint_bodies[:])
	n := int(count)
	resize(&self.joint_rids, n)
	resize(&self.joint_limits, n)
	as := make([]godot.RID, n, context.temp_allocator)
	bs := make([]godot.RID, n, context.temp_allocator)
	pa := make([]godot.Vector2, n, context.temp_allocator)
	pb := make([]godot.Vector2, n, context.temp_allocator)
	for i in 0 ..< n {
		as[i], bs[i] = self.joint_bodies[0], self.joint_bodies[1]
		pa[i], pb[i] = at[0].origin, at[1].origin
	}
	godot.joints_make_springs_2d(as, bs, pa, pb, self.joint_rids[:])
	spring_tune(self, 0)
}

// Gives every made spring its stiffness at `t`, the hinge bench's limit sweep, from one slice.
spring_tune :: proc(self: ^Bench, t: f64) {
	for &l, i in self.joint_limits { l = joint_limit(i, t) }
	godot.spring_joints_set_params_2d(self.joint_rids[:], .DAMPED_SPRING_STIFFNESS, self.joint_limits[:])
}

spring_free :: proc(self: ^Bench) {
	godot.joints_free_2d(self.joint_rids[:])
	godot.physics_bodies_free_2d(self.joint_bodies[:])
	PhysicsServer2D.free_rid(PhysicsServer2D.singleton(), self.joint_shape)
	clear(&self.joint_rids)
	clear(&self.joint_limits)
}

// Where 2D object `i` of a grid of 100 a row stands at time `t`, the same for sprites and canvas
// items, so canvas_bench.gd prices the two paths on one motion.
canvas_at :: #force_inline proc "contextless" (i: int, t: f32) -> godot.Transform2D {
	x := 8 + f32(i % 100) * 6
	y := 8 + f32(i / 100) * 6 + 0.25 * f32(i % 7) * t
	return {x = {1, 0}, y = {0, 1}, origin = {x, y}}
}

// Takes every child of `parent` as a node `canvas_move` moves through set_global_transform.
canvas_grab :: proc(self: ^Bench, parent: godot.Node) {
	n := Node.get_child_count(parent, false)
	for i in 0 ..< n { append(&self.sprites, godot.Node2D(Node.get_child(parent, i, false))) }
}

// Makes `count` bare canvas items under `canvas`, with no node each, through `canvas_items_make`,
// each drawing `texture` 4 pixels square about its origin, as a Sprite2D of it would.
canvas_make :: proc(self: ^Bench, canvas, texture: godot.RID, count: i64) {
	resize(&self.items, int(count))
	resize(&self.spots, int(count))
	godot.canvas_items_make(canvas, self.items[:])
	rs := RenderingServer.singleton()
	for r in self.items {
		RenderingServer.canvas_item_add_texture_rect(rs, r, {{-2, -2}, {4, 4}}, texture, false, {1, 1, 1, 1}, false)
	}
	for &t, i in self.spots { t = canvas_at(i, 0) }
	godot.canvas_items_set_transforms(self.items[:], self.spots[:])
}

// Moves every grabbed sprite, then every made item, to its place at `t`: the items through
// `canvas_items_set_transforms`, from one slice of places written first.
canvas_move :: proc(self: ^Bench, t: f64) {
	for nd, i in self.sprites { Node2D.set_global_transform(nd, canvas_at(i, f32(t))) }
	for &p, i in self.spots { p = canvas_at(i, f32(t)) }
	godot.canvas_items_set_transforms(self.items[:], self.spots[:])
}

// Lets go of the grabbed sprites, which their parent still owns, and frees the made items.
canvas_free :: proc(self: ^Bench) {
	godot.canvas_items_free(self.items[:])
	clear(&self.sprites)
	clear(&self.items)
	clear(&self.spots)
}

// Where area `i` of the area bench stands, four units from the next, so no two touch. Its body is
// there on odd ticks of `area_toggle` and two units off, touching nothing, before and on even ones.
area_spot :: #force_inline proc "contextless" (i: int) -> godot.Vector3 {
	return {f32(i % 100) * 4, f32(i / 100 % 100) * 4, -200}
}

// Makes `count` kinematic spheres of radius 0.5 in `space`, each two units off its spot, and with
// `areas` a sphere area of the same size at each spot: through `physics_areas_make_3d`, writing to
// the bench's log, when `logged`, else with no monitor callback, for GDScript to set its own. Free
// with `area_free`.
area_make :: proc(self: ^Bench, space: godot.RID, count: i64, areas, logged: bool) {
	ps := PhysicsServer3D.singleton()
	n := int(count)
	self.area_shape = PhysicsServer3D.sphere_shape_create(ps)
	radius := godot.variant(f64(0.5))
	PhysicsServer3D.shape_set_data(ps, self.area_shape, radius)
	self.area_bodies = make([]godot.RID, n)
	self.area_states = make([]godot.PhysicsDirectBodyState3D, n)
	self.area_places = make([]godot.Transform3D, n)
	for &t, i in self.area_places { t = {Basis.new(), area_spot(i) + {2, 0, 0}} }
	godot.physics_bodies_make_3d(space, self.area_shape, .BODY_MODE_KINEMATIC, self.area_places, self.area_bodies)
	godot.physics_body_states_3d(self.area_bodies, self.area_states)
	if !areas { return }
	self.area_rids = make([]godot.RID, n)
	at := make([]godot.Transform3D, n, context.temp_allocator)
	for &t, i in at { t = {Basis.new(), area_spot(i)} }
	if logged {
		self.area_events = make([]godot.Area_Event, 2 * n)
		self.area_log = {events = self.area_events}
		godot.physics_areas_make_3d(space, self.area_shape, at, &self.area_log, self.area_rids)
		return
	}
	for &a, i in self.area_rids {
		a = PhysicsServer3D.area_create(ps)
		PhysicsServer3D.area_add_shape(ps, a, self.area_shape, Transform3D.new(), false)
		PhysicsServer3D.area_set_transform(ps, a, at[i])
		PhysicsServer3D.area_set_space(ps, a, space)
	}
}

area_rid :: proc(self: ^Bench, i: i64) -> godot.RID { return self.area_rids[i] }
area_body :: proc(self: ^Bench, i: i64) -> godot.RID { return self.area_bodies[i] }

// Moves every body into its area on odd ticks, out of it on even ones, through its direct state.
area_toggle :: proc(self: ^Bench, tick: i64) {
	off := godot.Vector3{0, 0, 0} if tick % 2 == 1 else {2, 0, 0}
	for &t, i in self.area_places { t.origin = area_spot(i) + off }
	godot.physics_set_transforms_3d(self.area_states, self.area_places)
}

// How many changes the log holds, which it then forgets, after adding up their object ids as a
// reader would touch them.
area_drain :: proc(self: ^Bench) -> i64 {
	for e in godot.area_log_events(&self.area_log) { self.total += i64(e.other_id) + i64(e.area) }
	n := i64(self.area_log.count)
	godot.area_log_clear(&self.area_log)
	return n
}

area_free :: proc(self: ^Bench) {
	ps := PhysicsServer3D.singleton()
	godot.physics_areas_free_3d(self.area_rids)
	godot.physics_bodies_free_3d(self.area_bodies)
	PhysicsServer3D.free_rid(ps, self.area_shape)
	delete(self.area_rids)
	delete(self.area_bodies)
	delete(self.area_states)
	delete(self.area_places)
	delete(self.area_events)
	self.area_rids, self.area_bodies, self.area_states, self.area_places, self.area_events = nil, nil, nil, nil, nil
	self.area_log = {}
}

// `count` rigid spheres of radius 0.5 in `space`, two units apart on a grid, so no two touch and the
// broadphase pairs none, and the shape they share. Free with `free_spheres`.
make_spheres :: proc(space: godot.RID, count: i64) -> (bodies: []godot.RID, shape: godot.RID) {
	ps := PhysicsServer3D.singleton()
	shape = PhysicsServer3D.sphere_shape_create(ps)
	radius := godot.variant(f64(0.5))
	PhysicsServer3D.shape_set_data(ps, shape, radius)
	bodies = make([]godot.RID, count)
	at := make([]godot.Transform3D, count)
	defer delete(at)
	for &t, i in at { t = {Basis.new(), {f32(i % 100) * 2, f32(i / 100 % 100) * 2, f32(i / 10000) * 2}} }
	godot.physics_bodies_make_3d(space, shape, .BODY_MODE_RIGID, at, bodies)
	return
}

free_spheres :: proc(bodies: []godot.RID, shape: godot.RID) {
	godot.physics_bodies_free_3d(bodies)
	PhysicsServer3D.free_rid(PhysicsServer3D.singleton(), shape)
	delete(bodies)
}

// Nanoseconds per body to draw `count` rigid spheres in `space` as instances of the interpolated
// `multimesh`, `n` rounds of what one physics tick does: with `fast`, as Swarm does, reading every
// transform through direct states fetched once and sending them in one Multimesh_Batch; else one
// body_get_state and one RenderingServer.multimesh_instance_set_transform per body.
// multimesh_bench.gd runs it on a real renderer.
swarm_ns :: proc(self: ^Bench, space, multimesh: godot.RID, count: i64, fast: bool, n: i64) -> f64 {
	ps := PhysicsServer3D.singleton()
	rs := RenderingServer.singleton()
	bodies, shape := make_spheres(space, count)
	defer free_spheres(bodies, shape)
	states := make([]godot.PhysicsDirectBodyState3D, count)
	ts := make([]godot.Transform3D, count)
	defer delete(states)
	defer delete(ts)
	godot.physics_body_states_3d(bodies, states)
	b := godot.multimesh_batch_make(multimesh, int(count), interpolated = true)
	defer godot.multimesh_batch_destroy(&b)
	start := time.tick_now()
	for _ in 0 ..< n {
		if fast {
			godot.physics_get_transforms_3d(states, ts)
			godot.multimesh_put_transforms(&b, 0, ts)
			godot.multimesh_batch_send(&b)
		} else {
			for body, i in bodies {
				v := PhysicsServer3D.body_get_state(ps, body, .BODY_STATE_TRANSFORM)
				RenderingServer.multimesh_instance_set_transform(rs, multimesh, i64(i), godot.from_variant(godot.Transform3D, &v))
				gde.variant_destroy(&v)
			}
		}
	}
	return f64(time.tick_since(start)) / f64(n * count)
}

// Nanoseconds per body to read the transforms of `count` rigid spheres in `space`, `n` rounds:
// through body_get_state's Variant, or with `fast` through `physics_get_transforms_3d` on direct
// states fetched once.
body_read_ns :: proc(self: ^Bench, space: godot.RID, count: i64, fast: bool, n: i64) -> f64 {
	ps := PhysicsServer3D.singleton()
	bodies, shape := make_spheres(space, count)
	defer free_spheres(bodies, shape)
	states := make([]godot.PhysicsDirectBodyState3D, count)
	out := make([]godot.Transform3D, count)
	defer delete(states)
	defer delete(out)
	godot.physics_body_states_3d(bodies, states)
	sum: f32
	start := time.tick_now()
	for _ in 0 ..< n {
		if fast {
			godot.physics_get_transforms_3d(states, out)
			for t in out { sum += t.origin.x }
		} else {
			for b in bodies {
				v := PhysicsServer3D.body_get_state(ps, b, .BODY_STATE_TRANSFORM)
				sum += godot.from_variant(godot.Transform3D, &v).origin.x
				gde.variant_destroy(&v)
			}
		}
	}
	ns := f64(time.tick_since(start)) / f64(n * count)
	self.total += i64(sum)
	return ns
}

// `count` spheres in `space` for the ray benches, from `make_spheres`. Free with `ray_bodies_free`.
ray_bodies_make :: proc(self: ^Bench, space: godot.RID, count: i64) {
	self.ray_bodies, self.ray_shape = make_spheres(space, count)
}

ray_bodies_free :: proc(self: ^Bench) {
	free_spheres(self.ray_bodies, self.ray_shape)
	self.ray_bodies = nil
}

// Where the ray at `i` starts and ends: straight down the z axis through the sphere at `i` of
// `make_spheres`, so every ray hits.
ray_ends :: proc(i: int) -> (from, to: godot.Vector3) {
	at := godot.Vector3{f32(i % 100) * 2, f32(i / 100 % 100) * 2, f32(i / 10000) * 2}
	return at + {0, 0, 5}, at - {0, 0, 5}
}

// Nanoseconds per ray to cast one ray at each sphere of `ray_bodies_make` in `space`, `n` rounds,
// reading where each hit: with `batch`, through `physics_intersect_rays_3d` and one query object;
// else as the bindings give it, a new query per ray, aimed with set_from and set_to, and
// the hit's `position` read with dictionary_get.
ray_cast_ns :: proc(self: ^Bench, space: godot.RID, batch: bool, n: i64) -> f64 {
	ps := PhysicsServer3D.singleton()
	state := PhysicsServer3D.space_get_direct_state(ps, space)
	count := len(self.ray_bodies)
	from := make([]godot.Vector3, count)
	to := make([]godot.Vector3, count)
	hits := make([]godot.Ray_Hit_3D, count)
	defer delete(from)
	defer delete(to)
	defer delete(hits)
	for i in 0 ..< count { from[i], to[i] = ray_ends(i) }
	query := godot.construct(godot.PhysicsRayQueryParameters3D)
	defer godot.release(query)
	key := godot.variant(godot.static_name("position"))
	sum: f32
	start := time.tick_now()
	for _ in 0 ..< n {
		if batch {
			godot.physics_intersect_rays_3d(state, query, from, to, hits)
			for h in hits { sum += h.position.z }
		} else {
			for f, i in from {
				q := godot.construct(godot.PhysicsRayQueryParameters3D)
				PhysicsRayQueryParameters3D.set_from(q, f)
				PhysicsRayQueryParameters3D.set_to(q, to[i])
				d := PhysicsDirectSpaceState3D.intersect_ray(state, q)
				v := Dictionary.get(&d, key, {})
				sum += godot.from_variant(godot.Vector3, &v).z
				Dictionary.destroy(&d)
				godot.release(q)
			}
		}
	}
	ns := f64(time.tick_since(start)) / f64(n * i64(count))
	self.total += i64(sum)
	return ns
}

// Nanoseconds per query to place a sphere the size of each sphere of `ray_bodies_make` on it in
// `space`, `n` rounds, reading the id of the one body each overlaps: with `batch`, through
// `physics_intersect_shapes_3d` and one query object; else one intersect_shape call per query through
// the same query object, the answer's first Dictionary taken with array_get and its `collider_id`
// read with dictionary_get.
shape_query_ns :: proc(self: ^Bench, space: godot.RID, batch: bool, n: i64) -> f64 {
	ps := PhysicsServer3D.singleton()
	state := PhysicsServer3D.space_get_direct_state(ps, space)
	count := len(self.ray_bodies)
	at := make([]godot.Transform3D, count)
	hits := make([]godot.Shape_Hit, count)
	counts := make([]i32, count)
	defer delete(at)
	defer delete(hits)
	defer delete(counts)
	for i in 0 ..< count {
		from, to := ray_ends(i)
		at[i] = {basis = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}, origin = (from + to) / 2}
	}
	query := godot.construct(godot.PhysicsShapeQueryParameters3D)
	defer godot.release(query)
	PhysicsShapeQueryParameters3D.set_shape_rid(query, self.ray_shape)
	key := godot.variant(godot.static_name("collider_id"))
	sum: u64
	start := time.tick_now()
	for _ in 0 ..< n {
		if batch {
			godot.physics_intersect_shapes_3d(state, query, at, hits, counts)
			for h in hits { sum += h.collider_id }
		} else {
			for t in at {
				PhysicsShapeQueryParameters3D.set_transform(query, t)
				a := PhysicsDirectSpaceState3D.intersect_shape(state, query, 1)
				d := Array.get(&a, 0)
				dict := godot.from_variant(godot.Dictionary, &d)
				v := Dictionary.get(&dict, key, {})
				sum += u64(godot.from_variant(i64, &v))
				Dictionary.destroy(&dict)
				gde.variant_destroy(&d)
				Array.destroy(&a)
			}
		}
	}
	ns := f64(time.tick_since(start)) / f64(n * i64(count))
	self.total += i64(sum)
	return ns
}

// Counts one `_process` call.
tick :: proc(self: ^Ticker, delta: f64) {
	self.ticks += 1
}

// Nanoseconds per Callable.call of `f` with one int argument, over `n` rounds.
callable_call_ns :: proc(self: ^Bench, f: godot.Callable, n: i64) -> f64 {
	f := f
	arg := godot.variant(i64(1))
	start := time.tick_now()
	for _ in 0 ..< n {
		r := Callable.call(&f, arg)
		gde.variant_destroy(&r)
	}
	return f64(time.tick_since(start)) / f64(n)
}



// Nanoseconds per `godot.emit` of `ping` with one int argument and no connections, over `n` rounds.
emit_ns :: proc(self: ^Bench, n: i64) -> f64 {
	start := time.tick_now()
	for i in 0 ..< n {
		godot.emit(self, ping, godot.variant(i))
	}
	return f64(time.tick_since(start)) / f64(n)
}

// A Callable of `bump` on this instance, for GDScript to call in a loop.
odin_callable :: proc(self: ^Bench) -> godot.Callable {
	return godot.callable(self, bump)
}

// A Callable of `bump_one` on this instance, a proc with no parameters, for GDScript to call in a loop.
odin_callable_plain :: proc(self: ^Bench) -> godot.Callable {
	return godot.callable(self, bump_one)
}

// Adds 1 to the total.
bump_one :: proc(self: ^Bench) {
	self.total += 1
}

// Adds `x` to the total.
bump :: proc(self: ^Bench, x: i64) {
	self.total += x
}

// The Vector3 methods `vector_ns` times: each _CALL row calls the engine's method through its
// builtin method pointer, as the bindings did before godot/vector.odin replaced it, and the row
// after it the in-place proc.
Vector_Op :: enum i64 {
	LENGTH_CALL,     // the engine's Vector3.length
	LENGTH,          // vector3_length
	NORMALIZED_CALL, // the engine's Vector3.normalized
	NORMALIZED,      // vector3_normalized
	DOT_CALL,        // the engine's Vector3.dot
	DOT,             // vector3_dot
	LERP_CALL,       // the engine's Vector3.lerp at weight 0.25
	LERP,            // vector3_lerp at weight 0.25
}

// Nanoseconds per `kind` round on a Vector3 reread through a volatile load each round, so no
// result is hoisted out of the loop, over `n` rounds.
vector_ns :: proc(self: ^Bench, kind: Vector_Op, n: i64) -> f64 {
	v := godot.Vector3{1.5, -2.25, 3}
	to := godot.Vector3{-0.5, 4, 2}
	weight := f64(0.25)
	ref := &v
	length_fn := godot.builtin_method(.VECTOR3, "length", 466405837)
	normalized_fn := godot.builtin_method(.VECTOR3, "normalized", 1776574132)
	dot_fn := godot.builtin_method(.VECTOR3, "dot", 1047977935)
	lerp_fn := godot.builtin_method(.VECTOR3, "lerp", 1682608829)
	sum: f32
	start := time.tick_now()
	switch kind {
	case .LENGTH_CALL:
		for _ in 0 ..< n {
			r: f64
			length_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += f32(r)
		}
	case .LENGTH:
		for _ in 0 ..< n { sum += f32(Vector3.length(intrinsics.volatile_load(&ref))) }
	case .NORMALIZED_CALL:
		for _ in 0 ..< n {
			r: godot.Vector3
			normalized_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r.x
		}
	case .NORMALIZED:
		for _ in 0 ..< n { sum += Vector3.normalized(intrinsics.volatile_load(&ref)).x }
	case .DOT_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&to}
			r: f64
			dot_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += f32(r)
		}
	case .DOT:
		for _ in 0 ..< n { sum += f32(Vector3.dot(intrinsics.volatile_load(&ref), to)) }
	case .LERP_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&to, &weight}
			r: godot.Vector3
			lerp_fn(intrinsics.volatile_load(&ref), &args[0], &r, 2)
			sum += r.x
		}
	case .LERP:
		for _ in 0 ..< n { sum += Vector3.lerp(intrinsics.volatile_load(&ref), to, weight).x }
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns
}

// The constant `scene_path_ns` reaches, as tools/odin_scenegen.py writes one, for the tree bench.gd builds.
@(private = "file")
bench_sprite :: godot.Scene_Path(godot.Sprite2D, "res://bench.tscn", "Body/Sprite"){}

// get_node of the Sprite2D at Body/Sprite under `root`, `n` times: through a scene path constant when
// `scene` is set, else through intern_path and a class argument, the path the constant must match.
scene_path_ns :: proc(self: ^Bench, root: godot.Node, scene: bool, n: i64) -> f64 {
	assert(root != nil)
	sum: i64
	start := time.tick_now()
	if scene {
		for _ in 0 ..< n {
			sum += i64(uintptr(godot.get_node(root, bench_sprite)))
		}
	} else {
		for _ in 0 ..< n {
			sum += i64(uintptr(godot.get_node(root, godot.intern_path("Body/Sprite"), godot.Sprite2D)))
		}
	}
	ns := f64(time.duration_nanoseconds(time.tick_since(start))) / f64(n)
	self.total += sum
	return ns
}

// The identifier and text paths `ident_ns` times.
Ident :: enum i64 {
	NAME_OF,  // name_of + destroy, a StringName from Odin text
	PATH_OF,  // path_of + destroy, a NodePath from Odin text
	STRING_OF, // string_of + destroy, a String from Odin text
	UTF8,      // utf8, a String as Odin text
	INTERN,    // intern, a cached StringName
	INTERN_PATH, // intern_path, a cached NodePath
	INTERN_TEXT, // intern_text, a cached String
	TEMP_TEXT,   // temp_text in a nested engine-call scope, dropped at its end
	LENGTH,      // string_length of a String, read from its header
	EQUAL_ENGINE, // the engine's String == evaluator, two equal Strings in separate storage
	EQUAL,        // string_equal on the same pair
	EQUAL_TEXT,   // string_equal_text against the same Odin text
	EQUAL_ENGINE_COPY, // the engine's String == on a String and its copy, which share storage
	EQUAL_COPY,        // string_equal on the same pair
	EQUAL_ENGINE_TEXT, // string_of the Odin text, the engine's String ==, destroy
	BEGINS_ENGINE,     // the generated string_begins_with, its prefix a cached String
	BEGINS_TEXT,       // string_begins_with_text, its prefix Odin text
	ENDS_TEXT,         // string_ends_with_text, its suffix Odin text
	WHICH_ENGINE,      // the engine's String == over 8 cached Strings, the match last
	WHICH_LOOP,        // string_equal_text over the same 8 names
	WHICH,             // string_which on a Text_Set of them
	FIND_ENGINE,       // the generated string_find of a cached String in a 43-character sentence
	FIND_TEXT,         // string_find_text of the same Odin text
	NAME_CHAIN,        // same_name against intern of each of the 8 names in turn, the match last
	NAME_WHICH,        // name_which on a Name_Set of them
	RFIND_ENGINE,      // the generated string_rfind of a cached String near the start of the sentence
	RFIND_TEXT,        // string_rfind_text of the same Odin text
	FINDN_ENGINE,      // the generated string_findn of a cached String, in other case, in the sentence
	FINDN_TEXT,        // string_findn_text of the same Odin text
	NOCASE_ENGINE,     // string_nocasecmp_to against a cached String in other case
	EQUAL_NOCASE,      // string_equal_text_nocase of the same Odin text
	COUNT_ENGINE,      // the generated string_count of a cached String in the sentence
	COUNT_TEXT,        // string_count_text of the same Odin text
	BEGINS_NOCASE,     // string_begins_with_text_nocase of "PLAYER_" on the identifier
	REPLACE_ENGINE,    // string_replace of cached Strings in the sentence
	REPLACE_TEXT,      // string_replace_text of the same Odin text
	SPLIT_ENGINE,      // string_split of the sentence on a cached " "
	SPLIT_TEXT,        // string_split_text of the sentence on Odin " "
	SPLIT_PARTS,       // string_split_parts of the same, each part read and none made
	TO_INT_ENGINE,     // the generated string_to_int of a cached "-12345", which reads it in place
	TO_INT_RUNES,      // runes_to_int of the same String's characters
	TO_FLOAT_ENGINE,   // the generated string_to_float of a cached "-123.456e-2", which reads it in place
	TO_FLOAT_RUNES,    // runes_to_float of the same String's characters
	INT_TEXT_ENGINE,   // the engine's String.num_int64 of -1234567, made and destroyed
	INT_TEXT,          // string_of_int of the same number
	FLOAT_TEXT_ENGINE, // the engine's String.num of -123.456 at the default places
	FLOAT_TEXT,        // string_of_float of the same number
	FIND_CALL,         // the engine's String.find, called as the bindings did before string_find replaced it
	RFIND_CALL,        // the engine's String.rfind the same way
	FINDN_CALL,        // the engine's String.findn the same way
	NOCASE_CALL,       // the engine's String.nocasecmp_to the same way
	REPLACE_CALL,      // the engine's String.replace the same way
	SPLIT_CALL,        // the engine's String.split the same way
	NAME_LENGTH_CALL,  // the engine's StringName.length on the identifier, called as the bindings did before
	NAME_LENGTH,       // the generated string_name_length, read from the interned name
	NAME_HASH_CALL,    // the engine's StringName.hash the same way
	NAME_HASH,         // the generated string_name_hash, read from the interned name
	NAME_FIND_CALL,    // the engine's StringName.find of a cached String in the sentence as a StringName
	NAME_FIND,         // the generated string_name_find of the same
	TO_INT_CALL,       // the engine's String.to_int of "-12345", called as the bindings did before
	TO_FLOAT_CALL,     // the engine's String.to_float of "-123.456e-2" the same way
	VALID_FLOAT_CALL,  // the engine's String.is_valid_float of "-123.456e-2" the same way
	VALID_FLOAT,       // the generated string_is_valid_float of the same, which reads it in place
	PATH_COUNT_CALL,   // the engine's NodePath.get_name_count of "Body/Sprite:position", called as the bindings did before
	PATH_COUNT,        // the generated node_path_get_name_count of the same, read from its data
	PATH_HASH_CALL,    // the engine's NodePath.hash of the same, its cache filled, the same way
	PATH_HASH,         // the generated node_path_hash of the same, read from its data
	PATH_NAME_CALL,    // the engine's NodePath.get_name(1) of the same, the StringName destroyed, the same way
	PATH_NAME,         // the generated node_path_get_name(1), copied from its data
	NAME_GET_CALL,     // the engine's Array.get(0) of a one-StringName Array, the Variant destroyed, called as the bindings did before
	NAME_GET,          // the generated array_get(0) of the same, the StringName copied in place
	NAME_COPY_CALL,    // the engine's StringName copy constructor and destructor, from variant_get_ptr_constructor
	NAME_COPY,         // name_copy of the same StringName
	STRING_GET_CALL,   // the engine's Array.get(0) of a one-String Array, the Variant destroyed, called as the bindings did before
	STRING_GET,        // the generated array_get(0) of the same, the String copied in place
	STRING_COPY_CALL,  // the engine's String copy constructor and destructor, from variant_get_ptr_constructor
	STRING_COPY,       // string_copy of the same String
	NAME_VARIANT_CALL, // the engine's STRING_NAME Variant constructor, from_type, the Variant destroyed
	NAME_VARIANT,      // variant() of the same StringName, its reference taken in place
	STRING_VARIANT_CALL, // the engine's STRING Variant constructor, from_type, the Variant destroyed
	STRING_VARIANT,    // variant() of the same String, its reference taken in place
	TEXT_VARIANT_CALL, // an Odin string made a String and then a STRING Variant, as variant() did before
	TEXT_VARIANT,      // variant() of the same Odin string, its new String moved into the Variant
	DECODE_U32_CALL,   // the engine's PackedByteArray.decode_u32(4) of 16 bytes, called as the bindings did before
	DECODE_U32,        // the generated packed_byte_array_decode_u32 of the same, read from its storage
	DECODE_HALF_CALL,  // the engine's PackedByteArray.decode_half(4) of the same, the same way
	DECODE_HALF,       // the generated packed_byte_array_decode_half of the same
	UNICODE_AT_CALL,   // the engine's String.unicode_at(3) of "7fffABCD1234", the same way
	UNICODE_AT,        // the generated string_unicode_at of the same
	HEX_INT_CALL,      // the engine's String.hex_to_int of the same, the same way
	HEX_INT,           // the generated string_hex_to_int of the same, parsed in place
	STRING_HASH_CALL,  // the engine's String.hash of the same, the same way
	STRING_HASH,       // the generated string_hash of the same
	FILENAME_CALL,     // the engine's String.is_valid_filename of the same, the same way
	FILENAME,          // the generated string_is_valid_filename of the same
	ARRAY_TYPED_CALL,  // the engine's Array.is_typed of an empty Array, the same way
	ARRAY_TYPED,       // the generated array_is_typed of the same, read from its data
	HTML_COLOR_CALL,   // the engine's String.is_valid_html_color of "#7fffABCD", the same way
	HTML_COLOR,        // the generated string_is_valid_html_color of the same
	IP_ADDRESS_CALL,   // the engine's String.is_valid_ip_address of "2001:db8:85a3::8a2e:370:7334", the same way
	IP_ADDRESS,        // the generated string_is_valid_ip_address of the same
	ARRAY_SAME_CALL,   // the engine's Array.is_same_typed of two empty Arrays, the same way
	ARRAY_SAME,        // the generated array_is_same_typed of the same, read from their data
	DICT_SAME_CALL,    // the engine's Dictionary.is_same_typed of two empty Dictionaries, the same way
	DICT_SAME,         // the generated dictionary_is_same_typed of the same, read from their data
	CALLABLE_NULL_CALL, // the engine's Callable.is_null of a Callable naming a method, the same way
	CALLABLE_NULL,      // the generated callable_is_null of the same, read from its two words
	CALLABLE_ID_CALL,   // the engine's Callable.get_object_id of the same
	CALLABLE_ID,        // the generated callable_get_object_id of the same
	SIGNAL_NULL_CALL,   // the engine's Signal.is_null of a Signal naming a signal of an object
	SIGNAL_NULL,        // the generated signal_is_null of the same
	PACKED_SET_CALL,    // the engine's PackedInt64Array.set at index 4 of 16, the storage not shared
	PACKED_SET,         // the generated packed_int64_array_set of the same, stored in place
	PACKED_SET_V3_CALL, // the engine's PackedVector3Array.set the same way
	PACKED_SET_V3,      // the generated packed_vector3_array_set of the same
	ENCODE_U32_CALL,    // the engine's PackedByteArray.encode_u32 at offset 4 of 16 bytes, the storage not shared
	ENCODE_U32,         // the generated packed_byte_array_encode_u32 of the same, stored in place
	ENCODE_HALF_CALL,   // the engine's PackedByteArray.encode_half the same way
	ENCODE_HALF,        // the generated packed_byte_array_encode_half of the same
	BSWAP32_CALL,       // the engine's PackedByteArray.bswap32 of 2 values at offset 4 of 16 bytes, the storage not shared
	BSWAP32,            // the generated packed_byte_array_bswap32 of the same, swapped in place
	BSWAP16_LONG_CALL,  // the engine's PackedByteArray.bswap16 of all 4096 bytes, the storage not shared
	BSWAP16_LONG,       // the generated packed_byte_array_bswap16 of the same
	SLICE_COUNT_CALL,   // the engine's String.get_slice_count of "/" in "res://scenes/level_01.tscn"
	SLICE_COUNT,        // string_get_slice_count of the same
	MATCH_CALL,         // the engine's String.match of that path with "res://*level_??.tscn"
	MATCH,              // string_match of the same
	MATCHN_CALL,        // the engine's String.matchn of that path with "RES://*LEVEL_??.TSCN"
	MATCHN,             // string_matchn of the same
	SUBSEQ_CALL,        // the engine's String.is_subsequence_of of "lvl01" in that path
	SUBSEQ,             // string_is_subsequence_of of the same
	SUBSEQN_CALL,       // the engine's String.is_subsequence_ofn of "LVL01" in that path
	SUBSEQN,            // string_is_subsequence_ofn of the same
	PACKED_FILL_CALL,   // the engine's PackedInt64Array.fill of 16, the storage not shared
	PACKED_FILL,        // the generated packed_int64_array_fill of the same, stored in place
	PACKED_REVERSE_CALL, // the engine's PackedInt64Array.reverse of 16
	PACKED_REVERSE,     // the generated packed_int64_array_reverse of the same
	BYTES_FILL_CALL,    // the engine's PackedByteArray.fill of 256
	BYTES_FILL,         // the generated packed_byte_array_fill of the same
	VAR_DECODE_CALL,    // the engine's PackedByteArray.decode_var(0) of a Vector3's 16-byte encoding, the Variant destroyed
	VAR_DECODE,         // the generated packed_byte_array_decode_var of the same, read from its storage
	VAR_ENCODE_CALL,    // the engine's PackedByteArray.encode_var(0) of a Vector3 into 16 bytes, the storage not shared
	VAR_ENCODE,         // the generated packed_byte_array_encode_var of the same, stored in place
	RECAST_CALL,        // the engine's PackedByteArray.to_float32_array of 64 bytes, the result destroyed
	RECAST,             // the generated packed_byte_array_to_float32_array of the same
	TO_BYTES_CALL,      // the engine's PackedVector3Array.to_byte_array of 16 vectors, the result destroyed
	TO_BYTES,           // the generated packed_vector3_array_to_byte_array of the same
	STRINGS_BYTES_CALL, // the engine's PackedStringArray.to_byte_array of 3 short Strings, one not ASCII
	STRINGS_BYTES,      // the generated packed_string_array_to_byte_array of the same
	MOVE_CALL,          // the engine's PackedInt32Array.insert then remove_at at 32 of 64 elements, the storage not shared
	MOVE,               // the generated packed_int32_array_insert and remove_at of the same, moved in place
	ERASE_CALL,         // the engine's PackedInt32Array.erase of a value none of 64 elements is
	ERASE,              // the generated packed_int32_array_erase of the same, searched in its storage
	ARRAY_MOVE_CALL,    // the engine's Array.push_back of 7 then pop_back on 64 ints, the storage not shared
	ARRAY_MOVE,         // the generated array_push_back and array_pop_back of the same, moved in place
	ARRAY_GROW_CALL,    // the engine's Array.push_back of 64 ints onto an empty Array, then clear
	ARRAY_GROW,         // the generated array_push_back of the same, the engine called to grow, then clear
	GROW_RAW,           // mem_realloc2 through the capacities CowData grows 64 Variants by, then mem_free2
	SHARED_PUSH_CALL,   // the engine's PackedInt32Array.push_back onto a copy sharing 64 elements, then the copy destroyed
	SHARED_PUSH,        // the generated packed_int32_array_push_back of the same, the storage forked in house
	ARRAY_FORK_CALL,    // the engine's Array.push_back onto a shallow duplicate of 64 ints, then the duplicate destroyed
	ARRAY_FORK,         // the generated array_push_back of the same, the storage forked in house
	STRINGS_EDIT_CALL,  // the engine's PackedStringArray.set at 32, push_back and remove_at of the last, on 64 Strings
	STRINGS_EDIT,       // the generated packed_string_array_set, push_back and remove_at of the same, references counted in house
	STRINGS_FORK_CALL,  // the engine's PackedStringArray.push_back onto a copy sharing 64 Strings, then the copy destroyed
	STRINGS_FORK,       // the generated packed_string_array_push_back of the same, the storage forked in house
	ARRAY_COPY_CALL,    // the engine's Array.duplicate of 64 ints, shallow, then the copy destroyed
	ARRAY_COPY,         // the generated array_duplicate of the same, made in house
	ARRAY_SLICE_CALL,   // the engine's Array.slice of every other one of 64 ints, then the slice destroyed
	ARRAY_SLICE,        // the generated array_slice of the same, made in house
	ARRAY_RESIZE_CALL,  // the engine's Array.resize of an Array[int] from empty to 64, then clear
	ARRAY_RESIZE,       // the generated array_resize and array_clear of the same, in house
	INTS_FORK_CALL,     // the engine's Array.push_back onto a shallow duplicate of an Array[int] of 64, then the duplicate destroyed
	INTS_FORK,          // the generated array_push_back of the same, the storage forked in house
	ARRAY_JOIN_CALL,    // the engine's Array.push_back, append_array of an Array[int] of 64 and clear, on an Array[int]
	ARRAY_JOIN,         // the generated array_push_back, array_append_array and array_clear of the same, in house
	ARRAY_ASSIGN_CALL,  // the engine's Array.assign of one of two Arrays of 64 in turn
	ARRAY_ASSIGN,       // the generated array_assign of the same, in house
	ARRAY_MIN_CALL,     // the engine's Array.min of an Array of 64 ints
	ARRAY_MIN,          // the generated array_min of the same, in house
	ARRAY_SORT_CALL,    // the engine's Array.sort of an Array of 64 ints in no order, assigned before each in house
	ARRAY_SORT,         // the generated array_sort of the same, in house
	TEXTS_SORT_CALL,    // the engine's Array.sort of an Array of 64 Strings in no order, assigned before each in house
	TEXTS_SORT,         // the generated array_sort of the same, in house
	ARRAY_BSEARCH_CALL, // the engine's Array.bsearch of an int in a sorted Array of 64 ints
	ARRAY_BSEARCH,      // the generated array_bsearch of the same, in house
	ARRAY_HASH_CALL,    // the engine's Array.hash of an Array of 64 ints
	ARRAY_HASH,         // the generated array_hash of the same, in house
	ARRAY_CLASS_CALL,   // the engine's Array.get_typed_class_name of an Array typed to RefCounted, destroyed
	ARRAY_CLASS,        // the generated array_get_typed_class_name of the same, in house
	ARRAY_FREEZE_CALL,  // the engine's Array.make_read_only of a new Array, then destroyed
	ARRAY_FREEZE,       // the generated array_make_read_only of the same, in house
	ARRAY_DEEP_CALL,    // the engine's Array.duplicate_deep of an Array of 64 ints, destroyed
	ARRAY_DEEP,         // the generated array_duplicate_deep of the same, in house
	DICT_HASH_CALL,     // the engine's Dictionary.hash of a Dictionary of 64 ints to ints
	DICT_HASH,          // the generated dictionary_hash of the same, in house
	DICT_CLASS_CALL,    // the engine's Dictionary.get_typed_key_class_name of keys typed to RefCounted, destroyed
	DICT_CLASS,         // the generated dictionary_get_typed_key_class_name of the same, in house
	DICT_FREEZE_CALL,   // the engine's Dictionary.make_read_only of a new Dictionary, then destroyed
	DICT_FREEZE,        // the generated dictionary_make_read_only of the same, in house
	ARRAY_PICK_CALL,    // the engine's Array.pick_random of an Array of 64 ints
	ARRAY_PICK,         // the generated array_pick_random of the same, in house but for the draw
	PACKED_DUP_CALL,    // the engine's PackedInt64Array.duplicate of 64 ints, then destroyed
	PACKED_DUP,         // the generated packed_int64_array_duplicate of the same, in house
	CALLABLE_HASH_CALL, // the engine's Callable.hash of a Callable naming a method of an object
	CALLABLE_HASH,      // the generated callable_hash of the same, from its two words
	CALLABLE_METHOD_CALL, // the engine's Callable.get_method of the same, then destroyed
	CALLABLE_METHOD,    // the generated callable_get_method of the same
	CALLABLE_BOUND_CALL, // the engine's Callable.get_bound_arguments_count of the same
	CALLABLE_BOUND,     // the generated callable_get_bound_arguments_count of the same
	SIGNAL_NAME_CALL,   // the engine's Signal.get_name of a Signal naming a signal of an object, then destroyed
	SIGNAL_NAME,        // the generated signal_get_name of the same
	CALLABLE_CREATE_CALL, // the engine's Callable.create of an Object Variant and a method name, then destroyed
	CALLABLE_CREATE,      // the generated callable_create of the same
	DECOMP_SMALL_CALL,    // the engine's PackedByteArray.decompress of 300 bytes of deflated text, then destroyed
	DECOMP_SMALL,         // the generated packed_byte_array_decompress of the same, in house
	DECOMP_DEFLATE_CALL,  // the engine's PackedByteArray.decompress of 200000 bytes of deflated text
	DECOMP_DEFLATE,       // the generated packed_byte_array_decompress of the same
	DECOMP_GZIP_CALL,     // the engine's PackedByteArray.decompress of the same text gzipped
	DECOMP_GZIP,          // the generated packed_byte_array_decompress of the same
	DECOMP_FASTLZ_CALL,   // the engine's PackedByteArray.decompress of the same text in FastLZ
	DECOMP_FASTLZ,        // the generated packed_byte_array_decompress of the same
	DECOMP_GROW_CALL,     // the engine's PackedByteArray.decompress_dynamic of the deflated text, no limit
	DECOMP_GROW,          // the generated packed_byte_array_decompress_dynamic of the same
	NAME_FROM_TEXT_CALL,  // the engine's StringName(String) constructor of "player_jump", a name it holds, then destroyed
	NAME_FROM_TEXT,       // the generated string_name_new_from_string of the same, from the name cache
	ARRAY_INSERT_CALL,    // the engine's Array.insert then remove_at at 32 of 64 ints, the storage not shared
	ARRAY_INSERT,         // the generated array_insert and array_remove_at of the same, moved in place
}

// The decompress rows: text of words picked by a fixed LCG, compressed once by the engine, then
// decoded n times by the engine call or the generated wrapper.
decompress_rows :: proc(kind: Ident, n: i64) -> (sum: i64) {
	words := [8]string{"the ", "player ", "jumps ", "over ", "a ", "crate, ", "then ", "runs.\n"}
	size := i64(300) if kind == .DECOMP_SMALL_CALL || kind == .DECOMP_SMALL else 200000
	mode := i64(1)
	#partial switch kind {
	case .DECOMP_GZIP_CALL, .DECOMP_GZIP: mode = 3
	case .DECOMP_FASTLZ_CALL, .DECOMP_FASTLZ: mode = 0
	}
	text := PackedByteArray.new()
	defer godot.destroy[.PACKED_BYTE_ARRAY](&text)
	PackedByteArray.resize(&text, size)
	seed := u32(12345)
	at := i64(0)
	for at < size {
		seed = seed * 1103515245 + 12345
		word := words[(seed >> 16) & 7]
		for k in 0 ..< len(word) {
			if at == size { break }
			PackedByteArray.set(&text, at, i64(word[k]))
			at += 1
		}
	}
	packed := PackedByteArray.compress(&text, mode)
	defer godot.destroy[.PACKED_BYTE_ARRAY](&packed)
	p := &packed
	grow := kind == .DECOMP_GROW_CALL || kind == .DECOMP_GROW
	limit := i64(-1) if grow else size
	#partial switch kind {
	case .DECOMP_SMALL, .DECOMP_DEFLATE, .DECOMP_GZIP, .DECOMP_FASTLZ, .DECOMP_GROW:
		for _ in 0 ..< n {
			a := intrinsics.volatile_load(&p)
			r := PackedByteArray.decompress_dynamic(a, limit, mode) if grow else PackedByteArray.decompress(a, limit, mode)
			sum += PackedByteArray.size(&r)
			godot.destroy[.PACKED_BYTE_ARRAY](&r)
		}
	case:
		fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "decompress_dynamic" if grow else "decompress", 2278869132)
		args := [2]gde.ConstTypePtr{&limit, &mode}
		for _ in 0 ..< n {
			r: godot.PackedByteArray
			fn(intrinsics.volatile_load(&p), &args[0], &r, 2)
			sum += engine_take(.PACKED_BYTE_ARRAY, &r)
		}
	}
	return sum
}

// Action names for the `string_which` rows, the bench's identifier last, others of its length and
// first character among them.
WHICH_NAMES :: [8]string{"player_jum", "player_run", "player_walk", "player_dash", "pause", "player_crouch", "player_jumq", "player_jump"}

// The NodePath the path rows read.
BENCH_PATH :: "Body/Sprite:position"

// The text the find rows search, for "lazy" near its end.
FIND_HAY :: "the quick brown fox jumps over the lazy dog"

// `n` calls of the engine's String method `method`, taking a String and a from and giving an int,
// through its builtin method pointer as the bindings called it before replacing it: on FIND_HAY,
// for `what` from `from`.
call_find_method :: proc(method: cstring, $what: string, from: i64, n: i64) -> (sum: i64) {
	hay := String.of(FIND_HAY)
	defer godot.destroy[.STRING](&hay)
	h := &hay
	needle := godot.intern_text(what)
	fn := godot.builtin_method(.STRING, method, 1760645412)
	from := from
	for _ in 0 ..< n {
		args := [2]gde.ConstTypePtr{&needle, &from}
		r: i64
		fn(intrinsics.volatile_load(&h), &args[0], &r, 2)
		sum += r
	}
	return
}

// Nanoseconds per `kind` round on a short identifier, over `n` rounds.
ident_ns :: proc(self: ^Bench, kind: Ident, n: i64) -> f64 {
	engine_tables_load()
	text := "player_jump"
	str := String.of(text)
	defer godot.destroy[.STRING](&str)
	// Read through a volatile load each round, so the compare is not hoisted out of the loop.
	ref := &str
	buf: [64]u8
	arena: mem.Arena
	mem.arena_init(&arena, buf[:])
	sum: i64
	start := time.tick_now()
	switch kind {
	case .NAME_OF:
		for _ in 0 ..< n {
			sn := godot.name_of(text)
			sum += i64(u8(sn._opaque[0]))
			godot.destroy[.STRING_NAME](&sn)
		}
	case .PATH_OF:
		for _ in 0 ..< n {
			np := godot.path_of("Body/Sprite")
			sum += i64(u8(np._opaque[0]))
			godot.destroy[.NODE_PATH](&np)
		}
	case .STRING_OF:
		for _ in 0 ..< n {
			s := String.of(text)
			sum += i64(u8(s._opaque[0]))
			godot.destroy[.STRING](&s)
		}
	case .UTF8:
		for _ in 0 ..< n {
			free_all(mem.arena_allocator(&arena))
			sum += i64(len(godot.utf8(str, mem.arena_allocator(&arena))))
		}
	case .INTERN:
		for _ in 0 ..< n {
			sn := godot.intern("player_jump")
			sum += i64(u8(sn._opaque[0]))
		}
	case .INTERN_PATH:
		for _ in 0 ..< n {
			np := godot.intern_path("Body/Sprite")
			sum += i64(u8(np._opaque[0]))
		}
	case .INTERN_TEXT:
		for _ in 0 ..< n {
			t := godot.intern_text("player_jump")
			sum += i64(u8(t._opaque[0]))
		}
	case .TEMP_TEXT:
		for _ in 0 ..< n {
			godot.enter()
			t := godot.temp_text(text)
			sum += i64(u8(t._opaque[0]))
		}
	case .LENGTH:
		t := godot.intern_text("player_jump")
		for _ in 0 ..< n {
			sum += String.length(&t)
		}
	case .EQUAL_ENGINE:
		eq := gde.variant_get_ptr_operator_evaluator(.EQUAL, .STRING, .STRING)
		other := String.of(text)
		defer engine_free(.STRING, &other)
		for _ in 0 ..< n {
			r: u8
			eq(intrinsics.volatile_load(&ref), &other, &r)
			sum += i64(r)
		}
	case .EQUAL:
		other := String.of(text)
		defer godot.destroy[.STRING](&other)
		for _ in 0 ..< n {
			sum += i64(String.equal(intrinsics.volatile_load(&ref), &other))
		}
	case .EQUAL_TEXT:
		for _ in 0 ..< n {
			sum += i64(String.equal_text(intrinsics.volatile_load(&ref), text))
		}
	case .EQUAL_ENGINE_COPY:
		eq := gde.variant_get_ptr_operator_evaluator(.EQUAL, .STRING, .STRING)
		copied := godot.string_new_from_string(str)
		defer godot.destroy[.STRING](&copied)
		for _ in 0 ..< n {
			r: u8
			eq(intrinsics.volatile_load(&ref), &copied, &r)
			sum += i64(r)
		}
	case .EQUAL_COPY:
		copied := godot.string_new_from_string(str)
		defer godot.destroy[.STRING](&copied)
		for _ in 0 ..< n {
			sum += i64(String.equal(intrinsics.volatile_load(&ref), &copied))
		}
	case .EQUAL_ENGINE_TEXT:
		eq := gde.variant_get_ptr_operator_evaluator(.EQUAL, .STRING, .STRING)
		for _ in 0 ..< n {
			other := String.of(text)
			r: u8
			eq(intrinsics.volatile_load(&ref), &other, &r)
			sum += i64(r)
			godot.destroy[.STRING](&other)
		}
	case .BEGINS_ENGINE:
		prefix := godot.intern_text("player_")
		for _ in 0 ..< n {
			sum += i64(String.begins_with(intrinsics.volatile_load(&ref), prefix))
		}
	case .BEGINS_TEXT:
		for _ in 0 ..< n {
			sum += i64(String.begins_with_text(intrinsics.volatile_load(&ref), "player_"))
		}
	case .ENDS_TEXT:
		for _ in 0 ..< n {
			sum += i64(String.ends_with_text(intrinsics.volatile_load(&ref), "_jump"))
		}
	case .WHICH_ENGINE:
		eq := gde.variant_get_ptr_operator_evaluator(.EQUAL, .STRING, .STRING)
		cached: [len(WHICH_NAMES)]godot.String
		for name, i in WHICH_NAMES { cached[i] = String.of(name) }
		defer for &c in cached { engine_free(.STRING, &c) }
		for _ in 0 ..< n {
			r := intrinsics.volatile_load(&ref)
			for &c, i in cached {
				hit: u8
				eq(r, &c, &hit)
				if hit != 0 { sum += i64(i); break }
			}
		}
	case .WHICH_LOOP:
		for _ in 0 ..< n {
			r := intrinsics.volatile_load(&ref)
			for name, i in WHICH_NAMES {
				if String.equal_text(r, name) { sum += i64(i); break }
			}
		}
	case .WHICH:
		set := godot.text_set(WHICH_NAMES)
		for _ in 0 ..< n {
			sum += i64(String.which(intrinsics.volatile_load(&ref), &set))
		}
	case .FIND_ENGINE:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		needle := godot.intern_text("lazy")
		for _ in 0 ..< n {
			sum += String.find(intrinsics.volatile_load(&h), needle, 0)
		}
	case .FIND_CALL:
		sum += call_find_method("find", "lazy", 0, n)
	case .NAME_LENGTH_CALL, .NAME_HASH_CALL:
		name := godot.name_of(text)
		defer engine_free(.STRING_NAME, &name)
		r := &name
		fn := godot.builtin_method(.STRING_NAME, "length" if kind == .NAME_LENGTH_CALL else "hash", 3173160232)
		for _ in 0 ..< n {
			v: i64
			fn(intrinsics.volatile_load(&r), nil, &v, 0)
			sum += v
		}
	case .NAME_LENGTH:
		name := godot.name_of(text)
		defer godot.destroy[.STRING_NAME](&name)
		r := &name
		for _ in 0 ..< n { sum += StringName.length(intrinsics.volatile_load(&r)) }
	case .NAME_HASH:
		name := godot.name_of(text)
		defer godot.destroy[.STRING_NAME](&name)
		r := &name
		for _ in 0 ..< n { sum += StringName.hash(intrinsics.volatile_load(&r)) }
	case .NAME_FIND_CALL:
		hay := godot.name_of(FIND_HAY)
		defer engine_free(.STRING_NAME, &hay)
		h := &hay
		needle := godot.intern_text("lazy")
		fn := godot.builtin_method(.STRING_NAME, "find", 1760645412)
		from := i64(0)
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&needle, &from}
			r: i64
			fn(intrinsics.volatile_load(&h), &args[0], &r, 2)
			sum += r
		}
	case .NAME_FIND:
		hay := godot.name_of(FIND_HAY)
		defer godot.destroy[.STRING_NAME](&hay)
		h := &hay
		needle := godot.intern_text("lazy")
		for _ in 0 ..< n {
			sum += StringName.find(intrinsics.volatile_load(&h), needle, 0)
		}
	case .RFIND_CALL:
		sum += call_find_method("rfind", "quick", -1, n)
	case .FINDN_CALL:
		sum += call_find_method("findn", "LAZY", 0, n)
	case .NOCASE_CALL:
		other := godot.intern_text("PLAYER_JUMP")
		fn := godot.builtin_method(.STRING, "nocasecmp_to", 2920860731)
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&other}
			r: i64
			fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += r
		}
	case .REPLACE_CALL:
		hay := String.of(FIND_HAY)
		defer engine_free(.STRING, &hay)
		h := &hay
		what, with := String.of("the"), String.of("a")
		defer engine_free(.STRING, &what)
		defer engine_free(.STRING, &with)
		fn := godot.builtin_method(.STRING, "replace", 1340436205)
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&what, &with}
			r: godot.String
			fn(intrinsics.volatile_load(&h), &args[0], &r, 2)
			sum += engine_take(.STRING, &r)
		}
	case .SPLIT_CALL:
		hay := String.of(FIND_HAY)
		defer engine_free(.STRING, &hay)
		h := &hay
		space := String.of(" ")
		defer engine_free(.STRING, &space)
		allow_empty, maxsplit := u8(1), i64(0)
		fn := godot.builtin_method(.STRING, "split", 1252735785)
		for _ in 0 ..< n {
			args := [3]gde.ConstTypePtr{&space, &allow_empty, &maxsplit}
			r: godot.PackedStringArray
			fn(intrinsics.volatile_load(&h), &args[0], &r, 3)
			sum += engine_take(.PACKED_STRING_ARRAY, &r)
		}
	case .FIND_TEXT:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		for _ in 0 ..< n {
			sum += String.find_text(intrinsics.volatile_load(&h), "lazy")
		}
	case .RFIND_ENGINE:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		needle := godot.intern_text("quick")
		for _ in 0 ..< n {
			sum += String.rfind(intrinsics.volatile_load(&h), needle, -1)
		}
	case .RFIND_TEXT:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		for _ in 0 ..< n {
			sum += String.rfind_text(intrinsics.volatile_load(&h), "quick")
		}
	case .FINDN_ENGINE:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		needle := godot.intern_text("LAZY")
		for _ in 0 ..< n {
			sum += String.findn(intrinsics.volatile_load(&h), needle, 0)
		}
	case .FINDN_TEXT:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		for _ in 0 ..< n {
			sum += String.findn_text(intrinsics.volatile_load(&h), "LAZY")
		}
	case .NOCASE_ENGINE:
		other := godot.intern_text("PLAYER_JUMP")
		for _ in 0 ..< n {
			sum += String.nocasecmp_to(intrinsics.volatile_load(&ref), other)
		}
	case .EQUAL_NOCASE:
		for _ in 0 ..< n {
			sum += i64(String.equal_text_nocase(intrinsics.volatile_load(&ref), "PLAYER_JUMP"))
		}
	case .COUNT_ENGINE:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		needle := godot.intern_text("the")
		for _ in 0 ..< n {
			sum += String.count(intrinsics.volatile_load(&h), needle, 0, 0)
		}
	case .COUNT_TEXT:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		for _ in 0 ..< n {
			sum += String.count_text(intrinsics.volatile_load(&h), "the")
		}
	case .BEGINS_NOCASE:
		for _ in 0 ..< n {
			sum += i64(String.begins_with_text_nocase(intrinsics.volatile_load(&ref), "PLAYER_"))
		}
	case .REPLACE_ENGINE:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		what, with := String.of("the"), String.of("a")
		defer godot.destroy[.STRING](&what)
		defer godot.destroy[.STRING](&with)
		for _ in 0 ..< n {
			r := String.replace(intrinsics.volatile_load(&h), what, with)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .REPLACE_TEXT:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		for _ in 0 ..< n {
			r := String.replace_text(intrinsics.volatile_load(&h), "the", "a")
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .SPLIT_ENGINE:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		space := String.of(" ")
		defer godot.destroy[.STRING](&space)
		for _ in 0 ..< n {
			r := String.split(intrinsics.volatile_load(&h), space, true, 0)
			sum += PackedStringArray.size(&r)
			godot.destroy[.PACKED_STRING_ARRAY](&r)
		}
	case .SPLIT_TEXT:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		for _ in 0 ..< n {
			r := String.split_text(intrinsics.volatile_load(&h), " ")
			sum += PackedStringArray.size(&r)
			godot.destroy[.PACKED_STRING_ARRAY](&r)
		}
	case .SPLIT_PARTS:
		hay := String.of(FIND_HAY)
		defer godot.destroy[.STRING](&hay)
		h := &hay
		for _ in 0 ..< n {
			parts := String.split_parts(intrinsics.volatile_load(&h), " ")
			for p in godot.split_next(&parts) { sum += i64(len(p)) }
		}
	case .TO_INT_ENGINE:
		num := String.of("-12345")
		defer godot.destroy[.STRING](&num)
		p := &num
		for _ in 0 ..< n { sum += String.to_int(intrinsics.volatile_load(&p)) }
	case .TO_INT_CALL:
		num := String.of("-12345")
		defer engine_free(.STRING, &num)
		p := &num
		fn := godot.builtin_method(.STRING, "to_int", 3173160232)
		for _ in 0 ..< n {
			v: i64
			fn(intrinsics.volatile_load(&p), nil, &v, 0)
			sum += v
		}
	case .TO_FLOAT_CALL:
		num := String.of("-123.456e-2")
		defer engine_free(.STRING, &num)
		p := &num
		fn := godot.builtin_method(.STRING, "to_float", 466405837)
		for _ in 0 ..< n {
			v: f64
			fn(intrinsics.volatile_load(&p), nil, &v, 0)
			sum += i64(v)
		}
	case .PATH_COUNT_CALL, .PATH_HASH_CALL:
		path := godot.path_of(BENCH_PATH)
		defer engine_free(.NODE_PATH, &path)
		r := &path
		fn := godot.builtin_method(.NODE_PATH, "get_name_count" if kind == .PATH_COUNT_CALL else "hash", 3173160232)
		for _ in 0 ..< n {
			v: i64
			fn(intrinsics.volatile_load(&r), nil, &v, 0)
			sum += v
		}
	case .PATH_COUNT:
		path := godot.path_of(BENCH_PATH)
		defer godot.destroy[.NODE_PATH](&path)
		r := &path
		for _ in 0 ..< n { sum += NodePath.get_name_count(intrinsics.volatile_load(&r)) }
	case .PATH_HASH:
		path := godot.path_of(BENCH_PATH)
		defer godot.destroy[.NODE_PATH](&path)
		r := &path
		NodePath.hash(r)
		for _ in 0 ..< n { sum += NodePath.hash(intrinsics.volatile_load(&r)) }
	case .PATH_NAME_CALL:
		path := godot.path_of(BENCH_PATH)
		defer engine_free(.NODE_PATH, &path)
		r := &path
		fn := godot.builtin_method(.NODE_PATH, "get_name", 2948586938)
		idx := i64(1)
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&idx}
			v: godot.StringName
			fn(intrinsics.volatile_load(&r), &args[0], &v, 1)
			sum += i64(uintptr((^rawptr)(&v)^) & 1)
			engine_free(.STRING_NAME, &v)
		}
	case .PATH_NAME:
		path := godot.path_of(BENCH_PATH)
		defer godot.destroy[.NODE_PATH](&path)
		r := &path
		for _ in 0 ..< n {
			v := NodePath.get_name(intrinsics.volatile_load(&r), 1)
			sum += i64(uintptr((^rawptr)(&v)^) & 1)
			godot.destroy[.STRING_NAME](&v)
		}
	case .NAME_GET_CALL, .NAME_GET, .STRING_GET_CALL, .STRING_GET:
		a := Array.new()
		defer godot.destroy[.ARRAY](&a)
		nv: godot.Variant
		if kind == .NAME_GET_CALL || kind == .NAME_GET {
			name := godot.name_of("player_jump")
			nv = godot.variant(name)
			godot.destroy[.STRING_NAME](&name)
		} else {
			text := String.of("player_jump")
			nv = godot.variant(text)
			godot.destroy[.STRING](&text)
		}
		Array.push_back(&a, nv)
		gde.variant_destroy(&nv)
		r := &a
		fn := godot.builtin_method(.ARRAY, "get", 708700221)
		idx := i64(0)
		for _ in 0 ..< n {
			v: godot.Variant
			if kind == .NAME_GET_CALL || kind == .STRING_GET_CALL {
				args := [1]gde.ConstTypePtr{&idx}
				fn(intrinsics.volatile_load(&r), &args[0], &v, 1)
			} else {
				v = Array.get(intrinsics.volatile_load(&r), idx)
			}
			sum += i64(engine_read(&v)) if kind == .NAME_GET_CALL || kind == .STRING_GET_CALL else i64(v._opaque[1] & 1)
			gde.variant_destroy(&v)
		}
	case .NAME_COPY_CALL:
		name := godot.name_of("player_jump")
		defer engine_free(.STRING_NAME, &name)
		r := &name
		ctor := gde.variant_get_ptr_constructor(.STRING_NAME, 1)
		dtor := gde.variant_get_ptr_destructor(.STRING_NAME)
		for _ in 0 ..< n {
			v: godot.StringName
			args := [1]gde.ConstTypePtr{intrinsics.volatile_load(&r)}
			ctor(&v, &args[0])
			sum += i64(uintptr((^rawptr)(&v)^) & 1)
			dtor(&v)
		}
	case .NAME_COPY:
		name := godot.name_of("player_jump")
		defer godot.destroy[.STRING_NAME](&name)
		r := &name
		for _ in 0 ..< n {
			v := godot.name_copy(intrinsics.volatile_load(&r))
			sum += i64(uintptr((^rawptr)(&v)^) & 1)
			godot.destroy[.STRING_NAME](&v)
		}
	case .STRING_COPY_CALL:
		text := String.of("player_jump")
		defer engine_free(.STRING, &text)
		r := &text
		ctor := gde.variant_get_ptr_constructor(.STRING, 1)
		dtor := gde.variant_get_ptr_destructor(.STRING)
		for _ in 0 ..< n {
			v: godot.String
			args := [1]gde.ConstTypePtr{intrinsics.volatile_load(&r)}
			ctor(&v, &args[0])
			sum += i64(uintptr((^rawptr)(&v)^) & 1)
			dtor(&v)
		}
	case .NAME_VARIANT_CALL, .NAME_VARIANT:
		name := godot.name_of("player_jump")
		defer godot.destroy[.STRING_NAME](&name)
		r := &name
		for _ in 0 ..< n {
			v: godot.Variant
			if kind == .NAME_VARIANT_CALL {
				godot.from_type[.STRING_NAME](&v, intrinsics.volatile_load(&r))
			} else {
				v = godot.variant(intrinsics.volatile_load(&r)^)
			}
			sum += i64(engine_read(&v)) if kind == .NAME_VARIANT_CALL else i64(v._opaque[1] & 1)
			gde.variant_destroy(&v)
		}
	case .STRING_VARIANT_CALL, .STRING_VARIANT:
		text := String.of("player_jump")
		defer godot.destroy[.STRING](&text)
		r := &text
		for _ in 0 ..< n {
			v: godot.Variant
			if kind == .STRING_VARIANT_CALL {
				godot.from_type[.STRING](&v, intrinsics.volatile_load(&r))
			} else {
				v = godot.variant(intrinsics.volatile_load(&r)^)
			}
			sum += i64(engine_read(&v)) if kind == .STRING_VARIANT_CALL else i64(v._opaque[1] & 1)
			gde.variant_destroy(&v)
		}
	case .TEXT_VARIANT_CALL, .TEXT_VARIANT:
		r := &text
		for _ in 0 ..< n {
			v: godot.Variant
			if kind == .TEXT_VARIANT_CALL {
				s := String.of(intrinsics.volatile_load(&r)^)
				godot.from_type[.STRING](&v, &s)
				godot.destroy[.STRING](&s)
			} else {
				v = godot.variant(intrinsics.volatile_load(&r)^)
			}
			sum += i64(v._opaque[1] & 1)
			gde.variant_destroy(&v)
		}
	case .STRING_COPY:
		text := String.of("player_jump")
		defer godot.destroy[.STRING](&text)
		r := &text
		for _ in 0 ..< n {
			v := String.copy(intrinsics.volatile_load(&r))
			sum += i64(uintptr((^rawptr)(&v)^) & 1)
			godot.destroy[.STRING](&v)
		}
	case .DECODE_U32_CALL, .DECODE_HALF_CALL:
		bytes := PackedByteArray.new()
		defer engine_free(.PACKED_BYTE_ARRAY, &bytes)
		for k in 0 ..< 16 { PackedByteArray.append(&bytes, i64(k * 17)) }
		p := &bytes
		at := i64(4)
		args := [1]gde.ConstTypePtr{&at}
		if kind == .DECODE_U32_CALL {
			fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "decode_u32", 4103005248)
			for _ in 0 ..< n {
				v: i64
				fn(intrinsics.volatile_load(&p), &args[0], &v, 1)
				sum += v
			}
		} else {
			fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "decode_half", 1401583798)
			for _ in 0 ..< n {
				v: f64
				fn(intrinsics.volatile_load(&p), &args[0], &v, 1)
				sum += i64(v)
			}
		}
	case .DECODE_U32, .DECODE_HALF:
		bytes := PackedByteArray.new()
		defer godot.destroy[.PACKED_BYTE_ARRAY](&bytes)
		for k in 0 ..< 16 { PackedByteArray.append(&bytes, i64(k * 17)) }
		p := &bytes
		if kind == .DECODE_U32 {
			for _ in 0 ..< n { sum += PackedByteArray.decode_u32(intrinsics.volatile_load(&p), 4) }
		} else {
			for _ in 0 ..< n { sum += i64(PackedByteArray.decode_half(intrinsics.volatile_load(&p), 4)) }
		}
	case .UNICODE_AT_CALL, .HEX_INT_CALL, .STRING_HASH_CALL:
		text := String.of("7fffABCD1234")
		defer engine_free(.STRING, &text)
		p := &text
		at := i64(3)
		args := [1]gde.ConstTypePtr{&at}
		if kind == .UNICODE_AT_CALL {
			fn := godot.builtin_method(.STRING, "unicode_at", 4103005248)
			for _ in 0 ..< n {
				v: i64
				fn(intrinsics.volatile_load(&p), &args[0], &v, 1)
				sum += v
			}
		} else {
			fn := godot.builtin_method(.STRING, "hex_to_int" if kind == .HEX_INT_CALL else "hash", 3173160232)
			for _ in 0 ..< n {
				v: i64
				fn(intrinsics.volatile_load(&p), nil, &v, 0)
				sum += v
			}
		}
	case .UNICODE_AT, .HEX_INT, .STRING_HASH:
		text := String.of("7fffABCD1234")
		defer godot.destroy[.STRING](&text)
		p := &text
		#partial switch kind {
		case .UNICODE_AT:
			for _ in 0 ..< n { sum += String.unicode_at(intrinsics.volatile_load(&p), 3) }
		case .HEX_INT:
			for _ in 0 ..< n { sum += String.hex_to_int(intrinsics.volatile_load(&p)) }
		case:
			for _ in 0 ..< n { sum += String.hash(intrinsics.volatile_load(&p)) }
		}
	case .FILENAME_CALL:
		text := String.of("7fffABCD1234")
		defer engine_free(.STRING, &text)
		p := &text
		fn := godot.builtin_method(.STRING, "is_valid_filename", 3918633141)
		for _ in 0 ..< n {
			v: u8
			fn(intrinsics.volatile_load(&p), nil, &v, 0)
			sum += i64(v)
		}
	case .FILENAME:
		text := String.of("7fffABCD1234")
		defer godot.destroy[.STRING](&text)
		p := &text
		for _ in 0 ..< n { sum += i64(String.is_valid_filename(intrinsics.volatile_load(&p))) }
	case .ARRAY_TYPED_CALL:
		a := Array.new()
		defer engine_free(.ARRAY, &a)
		p := &a
		fn := godot.builtin_method(.ARRAY, "is_typed", 3918633141)
		for _ in 0 ..< n {
			v: u8
			fn(intrinsics.volatile_load(&p), nil, &v, 0)
			sum += i64(v)
		}
	case .ARRAY_TYPED:
		a := Array.new()
		defer godot.destroy[.ARRAY](&a)
		p := &a
		for _ in 0 ..< n { sum += i64(Array.is_typed(intrinsics.volatile_load(&p))) }
	case .HTML_COLOR_CALL, .IP_ADDRESS_CALL:
		text := String.of("#7fffABCD" if kind == .HTML_COLOR_CALL else "2001:db8:85a3::8a2e:370:7334")
		defer engine_free(.STRING, &text)
		p := &text
		fn := godot.builtin_method(.STRING, "is_valid_html_color" if kind == .HTML_COLOR_CALL else "is_valid_ip_address", 3918633141)
		for _ in 0 ..< n {
			v: u8
			fn(intrinsics.volatile_load(&p), nil, &v, 0)
			sum += i64(v)
		}
	case .ARRAY_SAME_CALL, .ARRAY_SAME:
		a, o := Array.new(), Array.new()
		defer godot.destroy[.ARRAY](&a)
		defer godot.destroy[.ARRAY](&o)
		p, q := &a, &o
		if kind == .ARRAY_SAME {
			for _ in 0 ..< n { sum += i64(Array.is_same_typed(intrinsics.volatile_load(&p), intrinsics.volatile_load(&q)^)) }
			break
		}
		fn := godot.builtin_method(.ARRAY, "is_same_typed", 2988181878)
		for _ in 0 ..< n {
			v: u8
			args := [1]gde.ConstTypePtr{intrinsics.volatile_load(&q)}
			fn(intrinsics.volatile_load(&p), &args[0], &v, 1)
			sum += i64(v)
		}
	case .CALLABLE_HASH_CALL, .CALLABLE_HASH, .CALLABLE_METHOD_CALL, .CALLABLE_METHOD, .CALLABLE_BOUND_CALL,
	     .CALLABLE_BOUND, .SIGNAL_NAME_CALL, .SIGNAL_NAME:
		engine := engine_side(kind)
		obj := godot.construct(godot.Object)
		defer gde.object_destroy(gde.ObjectPtr(obj))
		name := godot.name_of("free")
		defer godot.destroy[.STRING_NAME](&name)
		c := godot.callable_new_from_object_string_name(obj, name)
		defer godot.destroy[.CALLABLE](&c)
		s := godot.signal_new_from_object_string_name(obj, name)
		defer godot.destroy[.SIGNAL](&s)
		p, q := &c, &s
		#partial switch kind {
		case .CALLABLE_HASH:
			for _ in 0 ..< n { sum += Callable.hash(intrinsics.volatile_load(&p)) & 1 }
		case .CALLABLE_BOUND:
			for _ in 0 ..< n { sum += Callable.get_bound_arguments_count(intrinsics.volatile_load(&p)) }
		case .CALLABLE_METHOD:
			for _ in 0 ..< n {
				r := Callable.get_method(intrinsics.volatile_load(&p))
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				godot.destroy[.STRING_NAME](&r)
			}
		case .SIGNAL_NAME:
			for _ in 0 ..< n {
				r := Signal.get_name(intrinsics.volatile_load(&q))
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				if engine { engine_free(.STRING_NAME, &r) } else { godot.destroy[.STRING_NAME](&r) }
			}
		case .CALLABLE_HASH_CALL, .CALLABLE_BOUND_CALL:
			fn := godot.builtin_method(.CALLABLE, "hash" if kind == .CALLABLE_HASH_CALL else "get_bound_arguments_count",
				3173160232)
			for _ in 0 ..< n {
				v: i64
				fn(intrinsics.volatile_load(&p), nil, &v, 0)
				sum += v & 1
			}
		case:
			of: rawptr = p if kind == .CALLABLE_METHOD_CALL else q
			fn := godot.builtin_method(.CALLABLE if kind == .CALLABLE_METHOD_CALL else .SIGNAL,
				"get_method" if kind == .CALLABLE_METHOD_CALL else "get_name", 1825232092)
			for _ in 0 ..< n {
				r: godot.StringName
				fn(intrinsics.volatile_load(&of), nil, &r, 0)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				if engine { engine_free(.STRING_NAME, &r) } else { godot.destroy[.STRING_NAME](&r) }
			}
		}
	case .CALLABLE_CREATE_CALL, .CALLABLE_CREATE:
		obj := godot.construct(godot.Object)
		defer gde.object_destroy(gde.ObjectPtr(obj))
		name := godot.name_of("free")
		defer godot.destroy[.STRING_NAME](&name)
		v: godot.Variant
		o := rawptr(obj)
		godot.from_type[.OBJECT](&v, &o)
		defer gde.variant_destroy(&v)
		p := &v
		if kind == .CALLABLE_CREATE {
			for _ in 0 ..< n {
				c := Callable.create(intrinsics.volatile_load(&p)^, name)
				sum += i64((^[2]uintptr)(&c)[1] & 1)
				godot.destroy[.CALLABLE](&c)
			}
		} else {
			fn := godot.builtin_method(.CALLABLE, "create", 1709381114)
			for _ in 0 ..< n {
				args := [2]gde.ConstTypePtr{intrinsics.volatile_load(&p), &name}
				c: godot.Callable
				fn(nil, &args[0], &c, 2)
				sum += i64((^[2]uintptr)(&c)[1] & 1)
				engine_free(.CALLABLE, &c)
			}
		}
	case .NAME_FROM_TEXT_CALL, .NAME_FROM_TEXT:
		engine := engine_side(kind)
		held := godot.name_of("player_jump")
		defer godot.destroy[.STRING_NAME](&held)
		text := String.of("player_jump")
		defer godot.destroy[.STRING](&text)
		r := &text
		fn := gde.variant_get_ptr_constructor(.STRING_NAME, 2)
		for _ in 0 ..< n {
			v: godot.StringName
			if kind == .NAME_FROM_TEXT_CALL {
				args := [1]gde.ConstTypePtr{intrinsics.volatile_load(&r)}
				fn(&v, &args[0])
			} else {
				v = godot.string_name_new_from_string(intrinsics.volatile_load(&r)^)
			}
			sum += i64(uintptr((^rawptr)(&v)^) & 1)
			if engine { engine_free(.STRING_NAME, &v) } else { godot.destroy[.STRING_NAME](&v) }
		}
	case .DECOMP_SMALL_CALL, .DECOMP_SMALL, .DECOMP_DEFLATE_CALL, .DECOMP_DEFLATE, .DECOMP_GZIP_CALL, .DECOMP_GZIP,
	     .DECOMP_FASTLZ_CALL, .DECOMP_FASTLZ, .DECOMP_GROW_CALL, .DECOMP_GROW:
		sum += decompress_rows(kind, n)
	case .CALLABLE_NULL_CALL, .CALLABLE_NULL, .CALLABLE_ID_CALL, .CALLABLE_ID, .SIGNAL_NULL_CALL, .SIGNAL_NULL:
		obj := godot.construct(godot.Object)
		defer gde.object_destroy(gde.ObjectPtr(obj))
		name := godot.name_of("free")
		defer godot.destroy[.STRING_NAME](&name)
		c := godot.callable_new_from_object_string_name(obj, name)
		defer godot.destroy[.CALLABLE](&c)
		s := godot.signal_new_from_object_string_name(obj, name)
		defer godot.destroy[.SIGNAL](&s)
		p, q := &c, &s
		#partial switch kind {
		case .CALLABLE_NULL:
			for _ in 0 ..< n { sum += i64(Callable.is_null(intrinsics.volatile_load(&p))) }
		case .CALLABLE_ID:
			for _ in 0 ..< n { sum += Callable.get_object_id(intrinsics.volatile_load(&p)) & 1 }
		case .SIGNAL_NULL:
			for _ in 0 ..< n { sum += i64(Signal.is_null(intrinsics.volatile_load(&q))) }
		case .CALLABLE_ID_CALL:
			fn := godot.builtin_method(.CALLABLE, "get_object_id", 3173160232)
			for _ in 0 ..< n {
				v: i64
				fn(intrinsics.volatile_load(&p), nil, &v, 0)
				sum += v & 1
			}
		case:
			of: rawptr = p if kind == .CALLABLE_NULL_CALL else q
			fn := godot.builtin_method(.CALLABLE if kind == .CALLABLE_NULL_CALL else .SIGNAL, "is_null", 3918633141)
			for _ in 0 ..< n {
				v: u8
				fn(intrinsics.volatile_load(&of), nil, &v, 0)
				sum += i64(v)
			}
		}
	case .PACKED_SET_CALL, .PACKED_SET:
		a := PackedInt64Array.new()
		defer PackedInt64Array.destroy(&a)
		PackedInt64Array.resize(&a, 16)
		p := &a
		if kind == .PACKED_SET {
			for i in 0 ..< n { PackedInt64Array.set(intrinsics.volatile_load(&p), 4, i) }
		} else {
			fn := godot.builtin_method(.PACKED_INT64_ARRAY, "set", 3638975848)
			for i in 0 ..< n {
				index, value: i64 = 4, i
				args := [2]gde.ConstTypePtr{&index, &value}
				fn(intrinsics.volatile_load(&p), &args[0], nil, 2)
			}
		}
		sum += PackedInt64Array.get(&a, 4)
	case .PACKED_FILL_CALL, .PACKED_FILL, .PACKED_REVERSE_CALL, .PACKED_REVERSE:
		a := PackedInt64Array.new()
		defer PackedInt64Array.destroy(&a)
		PackedInt64Array.resize(&a, 16)
		PackedInt64Array.set(&a, 3, 9)
		p := &a
		#partial switch kind {
		case .PACKED_FILL:
			for i in 0 ..< n { PackedInt64Array.fill(intrinsics.volatile_load(&p), i) }
		case .PACKED_FILL_CALL:
			fn := godot.builtin_method(.PACKED_INT64_ARRAY, "fill", 2823966027)
			for i in 0 ..< n {
				value := i
				args := [1]gde.ConstTypePtr{&value}
				fn(intrinsics.volatile_load(&p), &args[0], nil, 1)
			}
		case .PACKED_REVERSE:
			for _ in 0 ..< n { PackedInt64Array.reverse(intrinsics.volatile_load(&p)) }
		case:
			fn := godot.builtin_method(.PACKED_INT64_ARRAY, "reverse", 3218959716)
			for _ in 0 ..< n { fn(intrinsics.volatile_load(&p), nil, nil, 0) }
		}
		sum += PackedInt64Array.get(&a, 4)
	case .BYTES_FILL_CALL, .BYTES_FILL:
		a := PackedByteArray.new()
		defer PackedByteArray.destroy(&a)
		PackedByteArray.resize(&a, 256)
		p := &a
		if kind == .BYTES_FILL {
			for i in 0 ..< n { PackedByteArray.fill(intrinsics.volatile_load(&p), i) }
		} else {
			fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "fill", 2823966027)
			for i in 0 ..< n {
				value := i
				args := [1]gde.ConstTypePtr{&value}
				fn(intrinsics.volatile_load(&p), &args[0], nil, 1)
			}
		}
		sum += PackedByteArray.get(&a, 4)
	case .VAR_DECODE_CALL, .VAR_DECODE, .VAR_ENCODE_CALL, .VAR_ENCODE:
		v := godot.variant(godot.Vector3{1.5, -2.25, 3})
		a := godot.utility_var_to_bytes(v)
		defer PackedByteArray.destroy(&a)
		p := &a
		at, objects := i64(0), u8(0)
		#partial switch kind {
		case .VAR_DECODE:
			for _ in 0 ..< n {
				r := PackedByteArray.decode_var(intrinsics.volatile_load(&p), 0, false)
				sum += i64(gde.variant_get_type(&r))
				gde.variant_destroy(&r)
			}
		case .VAR_DECODE_CALL:
			fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "decode_var", 1740420038)
			args := [2]gde.ConstTypePtr{&at, &objects}
			for _ in 0 ..< n {
				r: godot.Variant
				fn(intrinsics.volatile_load(&p), &args[0], &r, 2)
				sum += i64(gde.variant_get_type(&r))
				gde.variant_destroy(&r)
			}
		case .VAR_ENCODE:
			for _ in 0 ..< n { sum += PackedByteArray.encode_var(intrinsics.volatile_load(&p), 0, v, false) }
		case:
			fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "encode_var", 2604460497)
			args := [3]gde.ConstTypePtr{&at, &v, &objects}
			for _ in 0 ..< n {
				r: i64
				fn(intrinsics.volatile_load(&p), &args[0], &r, 3)
				sum += r
			}
		}
	case .RECAST_CALL, .RECAST:
		engine := engine_side(kind)
		a := PackedByteArray.new()
		defer PackedByteArray.destroy(&a)
		PackedByteArray.resize(&a, 64)
		p := &a
		fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "to_float32_array", 3575107827)
		for _ in 0 ..< n {
			r: godot.PackedFloat32Array
			if kind == .RECAST { r = PackedByteArray.to_float32_array(intrinsics.volatile_load(&p)) } else { fn(intrinsics.volatile_load(&p), nil, &r, 0) }
			if engine { sum += engine_take(.PACKED_FLOAT32_ARRAY, &r) } else { sum += PackedFloat32Array.size(&r); PackedFloat32Array.destroy(&r) }
		}
	case .TO_BYTES_CALL, .TO_BYTES:
		engine := engine_side(kind)
		a := PackedVector3Array.new()
		defer PackedVector3Array.destroy(&a)
		PackedVector3Array.resize(&a, 16)
		p := &a
		fn := godot.builtin_method(.PACKED_VECTOR3_ARRAY, "to_byte_array", 247621236)
		for _ in 0 ..< n {
			r: godot.PackedByteArray
			if kind == .TO_BYTES { r = PackedVector3Array.to_byte_array(intrinsics.volatile_load(&p)) } else { fn(intrinsics.volatile_load(&p), nil, &r, 0) }
			if engine { sum += engine_take(.PACKED_BYTE_ARRAY, &r) } else { sum += PackedByteArray.size(&r); PackedByteArray.destroy(&r) }
		}
	case .STRINGS_BYTES_CALL, .STRINGS_BYTES:
		engine := engine_side(kind)
		texts := [3]godot.String{String.of("alpha"), String.of("na\u00efve"), String.of("gamma ray")}
		a := godot.packed_of_string(texts[:])
		defer PackedStringArray.destroy(&a)
		for &t in texts { godot.destroy[.STRING](&t) }
		p := &a
		fn := godot.builtin_method(.PACKED_STRING_ARRAY, "to_byte_array", 247621236)
		for _ in 0 ..< n {
			r: godot.PackedByteArray
			if kind == .STRINGS_BYTES { r = PackedStringArray.to_byte_array(intrinsics.volatile_load(&p)) } else { fn(intrinsics.volatile_load(&p), nil, &r, 0) }
			if engine { sum += engine_take(.PACKED_BYTE_ARRAY, &r) } else { sum += PackedByteArray.size(&r); PackedByteArray.destroy(&r) }
		}
	case .MOVE_CALL, .MOVE, .ERASE_CALL, .ERASE:
		a := PackedInt32Array.new()
		defer PackedInt32Array.destroy(&a)
		PackedInt32Array.resize(&a, 64)
		p := &a
		at, value := i64(32), i64(7)
		#partial switch kind {
		case .MOVE:
			for _ in 0 ..< n {
				sum += PackedInt32Array.insert(intrinsics.volatile_load(&p), at, value)
				PackedInt32Array.remove_at(intrinsics.volatile_load(&p), at)
			}
		case .MOVE_CALL:
			insert := godot.builtin_method(.PACKED_INT32_ARRAY, "insert", 1487112728)
			remove_at := godot.builtin_method(.PACKED_INT32_ARRAY, "remove_at", 2823966027)
			args := [2]gde.ConstTypePtr{&at, &value}
			for _ in 0 ..< n {
				r: i64
				insert(intrinsics.volatile_load(&p), &args[0], &r, 2)
				remove_at(intrinsics.volatile_load(&p), &args[0], nil, 1)
				sum += r
			}
		case .ERASE:
			for _ in 0 ..< n { sum += i64(PackedInt32Array.erase(intrinsics.volatile_load(&p), value)) }
		case:
			fn := godot.builtin_method(.PACKED_INT32_ARRAY, "erase", 694024632)
			args := [1]gde.ConstTypePtr{&value}
			for _ in 0 ..< n {
				r: bool
				fn(intrinsics.volatile_load(&p), &args[0], &r, 1)
				sum += i64(r)
			}
		}
	case .ARRAY_MOVE_CALL, .ARRAY_MOVE:
		a := Array.new()
		defer Array.destroy(&a)
		Array.resize(&a, 64)
		p := &a
		value := godot.variant(i64(7))
		if kind == .ARRAY_MOVE {
			for _ in 0 ..< n {
				Array.push_back(intrinsics.volatile_load(&p), value)
				r := Array.pop_back(intrinsics.volatile_load(&p))
				sum += i64(godot.variant_tag(&r))
			}
		} else {
			push := godot.builtin_method(.ARRAY, "push_back", 3316032543)
			pop := godot.builtin_method(.ARRAY, "pop_back", 1321915136)
			args := [1]gde.ConstTypePtr{&value}
			for _ in 0 ..< n {
				r: godot.Variant
				push(intrinsics.volatile_load(&p), &args[0], nil, 1)
				pop(intrinsics.volatile_load(&p), nil, &r, 0)
				sum += i64(godot.variant_tag(&r))
			}
		}
	case .ARRAY_INSERT_CALL, .ARRAY_INSERT:
		a := Array.new()
		defer Array.destroy(&a)
		Array.resize(&a, 64)
		p := &a
		at := i64(32)
		value := godot.variant(i64(7))
		if kind == .ARRAY_INSERT {
			for _ in 0 ..< n {
				sum += Array.insert(intrinsics.volatile_load(&p), at, value)
				Array.remove_at(intrinsics.volatile_load(&p), at)
			}
		} else {
			insert := godot.builtin_method(.ARRAY, "insert", 3176316662)
			remove_at := godot.builtin_method(.ARRAY, "remove_at", 2823966027)
			args := [2]gde.ConstTypePtr{&at, &value}
			for _ in 0 ..< n {
				r: i64
				insert(intrinsics.volatile_load(&p), &args[0], &r, 2)
				remove_at(intrinsics.volatile_load(&p), &args[0], nil, 1)
				sum += r
			}
		}
	case .ARRAY_GROW_CALL, .ARRAY_GROW:
		engine := engine_side(kind)
		a := Array.new()
		defer Array.destroy(&a)
		p := &a
		value := godot.variant(i64(7))
		push := godot.builtin_method(.ARRAY, "push_back", 3316032543)
		clear := godot.builtin_method(.ARRAY, "clear", 3218959716)
		args := [1]gde.ConstTypePtr{&value}
		for _ in 0 ..< n {
			if kind == .ARRAY_GROW {
				for _ in 0 ..< 64 { Array.push_back(intrinsics.volatile_load(&p), value) }
			} else {
				for _ in 0 ..< 64 { push(intrinsics.volatile_load(&p), &args[0], nil, 1) }
			}
			sum += engine_size(.ARRAY, p) if engine else Array.size(p)
			if engine { clear(intrinsics.volatile_load(&p), nil, nil, 0) } else { Array.clear(intrinsics.volatile_load(&p)) }
		}
	case .SHARED_PUSH_CALL, .SHARED_PUSH:
		engine := engine_side(kind)
		a := PackedInt32Array.new()
		defer PackedInt32Array.destroy(&a)
		PackedInt32Array.resize(&a, 64)
		push := godot.builtin_method(.PACKED_INT32_ARRAY, "push_back", 694024632)
		value := i64(7)
		copy_ctor := gde.variant_get_ptr_constructor(.PACKED_INT32_ARRAY, 1)
		from := [1]gde.ConstTypePtr{&a}
		args := [1]gde.ConstTypePtr{&value}
		for _ in 0 ..< n {
			c: godot.PackedInt32Array
			if engine { copy_ctor(&c, &from[0]) } else { c = godot.packed_int32_array_new_from_packed_int32_array(a) }
			p := &c
			if kind == .SHARED_PUSH {
				PackedInt32Array.push_back(intrinsics.volatile_load(&p), value)
			} else {
				r: u8
				push(intrinsics.volatile_load(&p), &args[0], &r, 1)
			}
			sum += engine_size(.PACKED_INT32_ARRAY, p) if engine else PackedInt32Array.size(p)
			if engine { engine_free(.PACKED_INT32_ARRAY, &c) } else { PackedInt32Array.destroy(&c) }
		}
	case .ARRAY_FORK_CALL, .ARRAY_FORK, .INTS_FORK_CALL, .INTS_FORK:
		engine := engine_side(kind)
		a := Array.typed_of([]i64{}).untyped if kind == .INTS_FORK_CALL || kind == .INTS_FORK else Array.new()
		defer Array.destroy(&a)
		value := godot.variant(i64(7))
		for _ in 0 ..< 64 { Array.push_back(&a, value) }
		push := godot.builtin_method(.ARRAY, "push_back", 3316032543)
		dup := godot.builtin_method(.ARRAY, "duplicate", 636440122)
		deep := u8(0)
		dup_args := [1]gde.ConstTypePtr{&deep}
		args := [1]gde.ConstTypePtr{&value}
		for _ in 0 ..< n {
			c: godot.Array
			if engine { dup(&a, &dup_args[0], &c, 1) } else { c = Array.duplicate(&a, false) }
			p := &c
			if kind == .ARRAY_FORK || kind == .INTS_FORK {
				Array.push_back(intrinsics.volatile_load(&p), value)
			} else {
				push(intrinsics.volatile_load(&p), &args[0], nil, 1)
			}
			sum += engine_size(.ARRAY, p) if engine else Array.size(p)
			if engine { engine_free(.ARRAY, &c) } else { Array.destroy(&c) }
		}
	case .STRINGS_EDIT_CALL, .STRINGS_EDIT:
		engine := engine_side(kind)
		a := PackedStringArray.new()
		defer PackedStringArray.destroy(&a)
		value := String.of("seven")
		defer godot.destroy[.STRING](&value)
		for _ in 0 ..< 64 { PackedStringArray.push_back(&a, value) }
		p := &a
		set := godot.builtin_method(.PACKED_STRING_ARRAY, "set", 725585539)
		push := godot.builtin_method(.PACKED_STRING_ARRAY, "push_back", 816187996)
		remove := godot.builtin_method(.PACKED_STRING_ARRAY, "remove_at", 2823966027)
		at, last := i64(32), i64(64)
		set_args := [2]gde.ConstTypePtr{&at, &value}
		push_args := [1]gde.ConstTypePtr{&value}
		remove_args := [1]gde.ConstTypePtr{&last}
		for _ in 0 ..< n {
			if kind == .STRINGS_EDIT {
				PackedStringArray.set(intrinsics.volatile_load(&p), at, value)
				PackedStringArray.push_back(intrinsics.volatile_load(&p), value)
				PackedStringArray.remove_at(intrinsics.volatile_load(&p), last)
			} else {
				r: u8
				set(intrinsics.volatile_load(&p), &set_args[0], nil, 2)
				push(intrinsics.volatile_load(&p), &push_args[0], &r, 1)
				remove(intrinsics.volatile_load(&p), &remove_args[0], nil, 1)
			}
			sum += engine_size(.PACKED_STRING_ARRAY, p) if engine else PackedStringArray.size(p)
		}
	case .STRINGS_FORK_CALL, .STRINGS_FORK:
		engine := engine_side(kind)
		a := PackedStringArray.new()
		defer PackedStringArray.destroy(&a)
		value := String.of("seven")
		defer godot.destroy[.STRING](&value)
		for _ in 0 ..< 64 { PackedStringArray.push_back(&a, value) }
		push := godot.builtin_method(.PACKED_STRING_ARRAY, "push_back", 816187996)
		copy_ctor := gde.variant_get_ptr_constructor(.PACKED_STRING_ARRAY, 1)
		from := [1]gde.ConstTypePtr{&a}
		args := [1]gde.ConstTypePtr{&value}
		for _ in 0 ..< n {
			c: godot.PackedStringArray
			if engine { copy_ctor(&c, &from[0]) } else { c = godot.packed_string_array_new_from_packed_string_array(a) }
			p := &c
			if kind == .STRINGS_FORK {
				PackedStringArray.push_back(intrinsics.volatile_load(&p), value)
			} else {
				r: u8
				push(intrinsics.volatile_load(&p), &args[0], &r, 1)
			}
			sum += engine_size(.PACKED_STRING_ARRAY, p) if engine else PackedStringArray.size(p)
			if engine { engine_free(.PACKED_STRING_ARRAY, &c) } else { PackedStringArray.destroy(&c) }
		}
	case .ARRAY_COPY_CALL, .ARRAY_COPY, .ARRAY_SLICE_CALL, .ARRAY_SLICE:
		engine := engine_side(kind)
		a := Array.new()
		defer Array.destroy(&a)
		value := godot.variant(i64(7))
		for _ in 0 ..< 64 { Array.push_back(&a, value) }
		p := &a
		copy_fn := godot.builtin_method(.ARRAY, "duplicate", 636440122)
		slice_fn := godot.builtin_method(.ARRAY, "slice", 1393718243)
		deep := u8(0)
		begin, end, step := i64(0), i64(64), i64(2)
		copy_args := [1]gde.ConstTypePtr{&deep}
		slice_args := [4]gde.ConstTypePtr{&begin, &end, &step, &deep}
		for _ in 0 ..< n {
			c: godot.Array
			#partial switch kind {
			case .ARRAY_COPY: c = Array.duplicate(intrinsics.volatile_load(&p), false)
			case .ARRAY_SLICE: c = Array.slice(intrinsics.volatile_load(&p), begin, end, step, false)
			case .ARRAY_COPY_CALL: copy_fn(intrinsics.volatile_load(&p), &copy_args[0], &c, 1)
			case: slice_fn(intrinsics.volatile_load(&p), &slice_args[0], &c, 4)
			}
			if engine { sum += engine_take(.ARRAY, &c) } else { sum += Array.size(&c); Array.destroy(&c) }
		}
	case .ARRAY_RESIZE_CALL, .ARRAY_RESIZE:
		a := Array.typed_of([]i64{}).untyped
		defer Array.destroy(&a)
		p := &a
		resize := godot.builtin_method(.ARRAY, "resize", 848867239)
		clear := godot.builtin_method(.ARRAY, "clear", 3218959716)
		size := i64(64)
		args := [1]gde.ConstTypePtr{&size}
		for _ in 0 ..< n {
			if kind == .ARRAY_RESIZE {
				Array.resize(intrinsics.volatile_load(&p), size)
				sum += Array.size(p)
				Array.clear(intrinsics.volatile_load(&p))
			} else {
				r: i64
				resize(intrinsics.volatile_load(&p), &args[0], &r, 1)
				sum += engine_size(.ARRAY, p)
				clear(intrinsics.volatile_load(&p), nil, nil, 0)
			}
		}
	case .ARRAY_JOIN_CALL, .ARRAY_JOIN:
		a := Array.typed_of([]i64{}).untyped
		defer Array.destroy(&a)
		b := Array.typed_of([]i64{}).untyped
		defer Array.destroy(&b)
		value := godot.variant(i64(7))
		for _ in 0 ..< 64 { Array.push_back(&b, value) }
		p := &a
		push := godot.builtin_method(.ARRAY, "push_back", 3316032543)
		join := godot.builtin_method(.ARRAY, "append_array", 2307260970)
		clear := godot.builtin_method(.ARRAY, "clear", 3218959716)
		push_args := [1]gde.ConstTypePtr{&value}
		join_args := [1]gde.ConstTypePtr{&b}
		for _ in 0 ..< n {
			if kind == .ARRAY_JOIN {
				Array.push_back(intrinsics.volatile_load(&p), value)
				Array.append_array(intrinsics.volatile_load(&p), b)
				sum += Array.size(p)
				Array.clear(intrinsics.volatile_load(&p))
			} else {
				push(intrinsics.volatile_load(&p), &push_args[0], nil, 1)
				join(intrinsics.volatile_load(&p), &join_args[0], nil, 1)
				sum += engine_size(.ARRAY, p)
				clear(intrinsics.volatile_load(&p), nil, nil, 0)
			}
		}
	case .ARRAY_ASSIGN_CALL, .ARRAY_ASSIGN:
		engine := engine_side(kind)
		a := Array.new()
		defer Array.destroy(&a)
		sources := [2]godot.Array{Array.new(), Array.new()}
		defer for &x in sources { Array.destroy(&x) }
		value := godot.variant(i64(7))
		for &x in sources { for _ in 0 ..< 64 { Array.push_back(&x, value) } }
		p := &a
		assign := godot.builtin_method(.ARRAY, "assign", 2307260970)
		for i in 0 ..< n {
			from := &sources[i & 1]
			if kind == .ARRAY_ASSIGN {
				Array.assign(intrinsics.volatile_load(&p), from^)
			} else {
				args := [1]gde.ConstTypePtr{from}
				assign(intrinsics.volatile_load(&p), &args[0], nil, 1)
			}
			sum += engine_size(.ARRAY, p) if engine else Array.size(p)
		}
	case .ARRAY_MIN_CALL, .ARRAY_MIN, .ARRAY_BSEARCH_CALL, .ARRAY_BSEARCH:
		a := Array.new()
		defer Array.destroy(&a)
		for i in 0 ..< 64 {
			x := i64(i * 2) if kind == .ARRAY_BSEARCH_CALL || kind == .ARRAY_BSEARCH else i64(i * 37 % 101)
			Array.push_back(&a, godot.variant(x))
		}
		p := &a
		least := godot.builtin_method(.ARRAY, "min", 1460142086)
		bsearch := godot.builtin_method(.ARRAY, "bsearch", 3372222236)
		for i in 0 ..< n {
			#partial switch kind {
			case .ARRAY_MIN:
				r := Array.min(intrinsics.volatile_load(&p))
				sum += (^i64)(&r._opaque[1])^
			case .ARRAY_MIN_CALL:
				r: godot.Variant
				least(intrinsics.volatile_load(&p), nil, &r, 0)
				sum += engine_int(&r)
			case .ARRAY_BSEARCH:
				sum += Array.bsearch(intrinsics.volatile_load(&p), godot.variant(i64(i & 127)), true)
			case:
				v := engine_variant(i64(i & 127))
				before := u8(1)
				args := [2]gde.ConstTypePtr{&v, &before}
				r: i64
				bsearch(intrinsics.volatile_load(&p), &args[0], &r, 2)
				sum += r
			}
		}
	case .ARRAY_SORT_CALL, .ARRAY_SORT, .TEXTS_SORT_CALL, .TEXTS_SORT:
		engine := engine_side(kind)
		a := Array.new()
		defer Array.destroy(&a)
		src := Array.new()
		defer Array.destroy(&src)
		texts := kind == .TEXTS_SORT_CALL || kind == .TEXTS_SORT
		for i in 0 ..< 64 {
			x := i64(i * 37 % 101)
			if texts {
				t := godot.utility_str(godot.variant(x))
				v := godot.variant(t)
				Array.push_back(&src, v)
				gde.variant_destroy(&v)
				if engine { engine_free(.STRING, &t) } else { String.destroy(&t) }
			} else {
				Array.push_back(&src, godot.variant(x))
			}
		}
		p := &a
		sort := godot.builtin_method(.ARRAY, "sort", 3218959716)
		assign := godot.builtin_method(.ARRAY, "assign", 2307260970)
		assign_args := [1]gde.ConstTypePtr{&src}
		for _ in 0 ..< n {
			if engine { assign(intrinsics.volatile_load(&p), &assign_args[0], nil, 1) } else { Array.assign(intrinsics.volatile_load(&p), src) }
			if kind == .ARRAY_SORT || kind == .TEXTS_SORT {
				Array.sort(intrinsics.volatile_load(&p))
			} else {
				sort(intrinsics.volatile_load(&p), nil, nil, 0)
			}
			sum += engine_size(.ARRAY, p) if engine else Array.size(p)
		}
	case .ARRAY_HASH_CALL, .ARRAY_HASH, .ARRAY_DEEP_CALL, .ARRAY_DEEP:
		a := Array.new()
		defer Array.destroy(&a)
		for i in 0 ..< 64 { Array.push_back(&a, godot.variant(i64(i * 37 % 101))) }
		p := &a
		hash := godot.builtin_method(.ARRAY, "hash", 3173160232)
		deep := godot.builtin_method(.ARRAY, "duplicate_deep", 1949240801)
		size_fn := godot.builtin_method(.ARRAY, "size", 3173160232)
		dtor := gde.variant_get_ptr_destructor(.ARRAY)
		for _ in 0 ..< n {
			#partial switch kind {
			case .ARRAY_HASH:
				sum += Array.hash(intrinsics.volatile_load(&p))
			case .ARRAY_HASH_CALL:
				r: i64
				hash(intrinsics.volatile_load(&p), nil, &r, 0)
				sum += r
			case .ARRAY_DEEP:
				d := Array.duplicate_deep(intrinsics.volatile_load(&p), 0)
				sum += Array.size(&d)
				Array.destroy(&d)
			case:
				mode := i64(0)
				args := [1]gde.ConstTypePtr{&mode}
				d: godot.Array
				deep(intrinsics.volatile_load(&p), &args[0], &d, 1)
				size: i64
				size_fn(&d, nil, &size, 0)
				sum += size
				dtor(&d)
			}
		}
	case .ARRAY_CLASS_CALL, .ARRAY_CLASS:
		a := Array.new()
		defer Array.destroy(&a)
		class := godot.name_of("RefCounted")
		defer godot.destroy[.STRING_NAME](&class)
		no_script: godot.Variant
		gde.array_set_typed(&a, .OBJECT, &class, &no_script)
		p := &a
		get := godot.builtin_method(.ARRAY, "get_typed_class_name", 1825232092)
		name_dtor := gde.variant_get_ptr_destructor(.STRING_NAME)
		for _ in 0 ..< n {
			r: godot.StringName
			if kind == .ARRAY_CLASS {
				r = Array.get_typed_class_name(intrinsics.volatile_load(&p))
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				godot.destroy[.STRING_NAME](&r)
			} else {
				get(intrinsics.volatile_load(&p), nil, &r, 0)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				name_dtor(&r)
			}
		}
	case .ARRAY_FREEZE_CALL, .ARRAY_FREEZE:
		freeze := godot.builtin_method(.ARRAY, "make_read_only", 3218959716)
		frozen := godot.builtin_method(.ARRAY, "is_read_only", 3918633141)
		ctor := gde.variant_get_ptr_constructor(.ARRAY, 0)
		dtor := gde.variant_get_ptr_destructor(.ARRAY)
		for _ in 0 ..< n {
			a: godot.Array
			p := &a
			if kind == .ARRAY_FREEZE {
				a = Array.new()
				Array.make_read_only(intrinsics.volatile_load(&p))
				sum += i64(Array.is_read_only(&a))
				Array.destroy(&a)
			} else {
				ctor(&a, nil)
				freeze(intrinsics.volatile_load(&p), nil, nil, 0)
				r: gde.Bool
				frozen(&a, nil, &r, 0)
				sum += i64(r)
				dtor(&a)
			}
		}
	case .DICT_HASH_CALL, .DICT_HASH:
		d := Dictionary.new()
		defer godot.destroy[.DICTIONARY](&d)
		for i in 0 ..< 64 { godot.dict_set(&d, i64(i), i64(i * 37 % 101)) }
		p := &d
		hash := godot.builtin_method(.DICTIONARY, "hash", 3173160232)
		for _ in 0 ..< n {
			if kind == .DICT_HASH {
				sum += Dictionary.hash(intrinsics.volatile_load(&p))
			} else {
				r: i64
				hash(intrinsics.volatile_load(&p), nil, &r, 0)
				sum += r
			}
		}
	case .DICT_CLASS_CALL, .DICT_CLASS:
		d := Dictionary.new()
		defer godot.destroy[.DICTIONARY](&d)
		class := godot.name_of("RefCounted")
		defer godot.destroy[.STRING_NAME](&class)
		no_class: godot.StringName
		no_script: godot.Variant
		gde.dictionary_set_typed(&d, .OBJECT, &class, &no_script, .INT, &no_class, &no_script)
		p := &d
		get := godot.builtin_method(.DICTIONARY, "get_typed_key_class_name", 1825232092)
		name_dtor := gde.variant_get_ptr_destructor(.STRING_NAME)
		for _ in 0 ..< n {
			r: godot.StringName
			if kind == .DICT_CLASS {
				r = Dictionary.get_typed_key_class_name(intrinsics.volatile_load(&p))
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				godot.destroy[.STRING_NAME](&r)
			} else {
				get(intrinsics.volatile_load(&p), nil, &r, 0)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				name_dtor(&r)
			}
		}
	case .DICT_FREEZE_CALL, .DICT_FREEZE:
		freeze := godot.builtin_method(.DICTIONARY, "make_read_only", 3218959716)
		frozen := godot.builtin_method(.DICTIONARY, "is_read_only", 3918633141)
		ctor := gde.variant_get_ptr_constructor(.DICTIONARY, 0)
		dtor := gde.variant_get_ptr_destructor(.DICTIONARY)
		for _ in 0 ..< n {
			d: godot.Dictionary
			p := &d
			if kind == .DICT_FREEZE {
				d = Dictionary.new()
				Dictionary.make_read_only(intrinsics.volatile_load(&p))
				sum += i64(Dictionary.is_read_only(&d))
				godot.destroy[.DICTIONARY](&d)
			} else {
				ctor(&d, nil)
				freeze(intrinsics.volatile_load(&p), nil, nil, 0)
				r: gde.Bool
				frozen(&d, nil, &r, 0)
				sum += i64(r)
				dtor(&d)
			}
		}
	case .ARRAY_PICK_CALL, .ARRAY_PICK:
		engine := engine_side(kind)
		a := Array.new()
		defer Array.destroy(&a)
		for i in 0 ..< 64 { Array.push_back(&a, godot.variant(i64(i))) }
		p := &a
		pick := godot.builtin_method(.ARRAY, "pick_random", 1460142086)
		for _ in 0 ..< n {
			v: godot.Variant
			if kind == .ARRAY_PICK {
				v = Array.pick_random(intrinsics.volatile_load(&p))
			} else {
				pick(intrinsics.volatile_load(&p), nil, &v, 0)
			}
			sum += engine_int(&v) if engine else godot.from_variant(i64, &v)
		}
	case .PACKED_DUP_CALL, .PACKED_DUP:
		a := PackedInt64Array.new()
		defer PackedInt64Array.destroy(&a)
		for i in 0 ..< 64 { PackedInt64Array.push_back(&a, i64(i)) }
		p := &a
		dup := godot.builtin_method(.PACKED_INT64_ARRAY, "duplicate", 1961294120)
		// Two loops, not one with a branch: the copies the branch merges are stored a byte at a time.
		if kind == .PACKED_DUP {
			for _ in 0 ..< n {
				d := PackedInt64Array.duplicate(intrinsics.volatile_load(&p))
				sum += i64(uintptr((^rawptr)(&d)^) & 1)
				PackedInt64Array.destroy(&d)
			}
		} else {
			for _ in 0 ..< n {
				d: godot.PackedInt64Array
				dup(intrinsics.volatile_load(&p), nil, &d, 0)
				sum += i64(uintptr((^rawptr)(&d)^) & 1)
				engine_free(.PACKED_INT64_ARRAY, &d)
			}
		}
	case .GROW_RAW:
		for _ in 0 ..< n {
			m: rawptr
			c: uint = 0
			for c < 64 {
				c = max(2, c + ((1 + c) >> 1))
				m = gde.mem_realloc2(intrinsics.volatile_load(&m), c * size_of(godot.Variant) + 32, 0) if m != nil else gde.mem_alloc2(c * size_of(godot.Variant) + 32, 0)
			}
			sum += i64(uintptr(m) & 1)
			gde.mem_free2(m, 0)
		}
	case .PACKED_SET_V3_CALL, .PACKED_SET_V3:
		a := PackedVector3Array.new()
		defer PackedVector3Array.destroy(&a)
		PackedVector3Array.resize(&a, 16)
		p := &a
		if kind == .PACKED_SET_V3 {
			for i in 0 ..< n { PackedVector3Array.set(intrinsics.volatile_load(&p), 4, godot.Vector3{f32(i), 1, 2}) }
		} else {
			fn := godot.builtin_method(.PACKED_VECTOR3_ARRAY, "set", 3975343409)
			for i in 0 ..< n {
				index: i64 = 4
				value := godot.Vector3{f32(i), 1, 2}
				args := [2]gde.ConstTypePtr{&index, &value}
				fn(intrinsics.volatile_load(&p), &args[0], nil, 2)
			}
		}
		sum += i64(PackedVector3Array.get(&a, 4)[0])
	case .ENCODE_U32_CALL, .ENCODE_U32:
		a := PackedByteArray.new()
		defer PackedByteArray.destroy(&a)
		PackedByteArray.resize(&a, 16)
		p := &a
		if kind == .ENCODE_U32 {
			for i in 0 ..< n { PackedByteArray.encode_u32(intrinsics.volatile_load(&p), 4, i) }
		} else {
			fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "encode_u32", 3638975848)
			for i in 0 ..< n {
				at, value: i64 = 4, i
				args := [2]gde.ConstTypePtr{&at, &value}
				fn(intrinsics.volatile_load(&p), &args[0], nil, 2)
			}
		}
		sum += PackedByteArray.decode_u32(&a, 4)
	case .ENCODE_HALF_CALL, .ENCODE_HALF:
		a := PackedByteArray.new()
		defer PackedByteArray.destroy(&a)
		PackedByteArray.resize(&a, 16)
		p := &a
		if kind == .ENCODE_HALF {
			for i in 0 ..< n { PackedByteArray.encode_half(intrinsics.volatile_load(&p), 4, f64(i & 1023)) }
		} else {
			fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "encode_half", 1113000516)
			for i in 0 ..< n {
				at: i64 = 4
				value := f64(i & 1023)
				args := [2]gde.ConstTypePtr{&at, &value}
				fn(intrinsics.volatile_load(&p), &args[0], nil, 2)
			}
		}
		sum += PackedByteArray.decode_u16(&a, 4)
	case .BSWAP32_CALL, .BSWAP32, .BSWAP16_LONG_CALL, .BSWAP16_LONG:
		long := kind == .BSWAP16_LONG_CALL || kind == .BSWAP16_LONG
		a := PackedByteArray.new()
		defer PackedByteArray.destroy(&a)
		PackedByteArray.resize(&a, long ? 4096 : 16)
		PackedByteArray.encode_u32(&a, 4, 0x01020304)
		p := &a
		offset, count: i64 = long ? 0 : 4, long ? -1 : 2
		#partial switch kind {
		case .BSWAP32:
			for _ in 0 ..< n { PackedByteArray.bswap32(intrinsics.volatile_load(&p), offset, count) }
		case .BSWAP16_LONG:
			for _ in 0 ..< n { PackedByteArray.bswap16(intrinsics.volatile_load(&p), offset, count) }
		case:
			fn := godot.builtin_method(.PACKED_BYTE_ARRAY, long ? "bswap16" : "bswap32", 3638975848)
			args := [2]gde.ConstTypePtr{&offset, &count}
			for _ in 0 ..< n { fn(intrinsics.volatile_load(&p), &args[0], nil, 2) }
		}
		sum += PackedByteArray.decode_u32(&a, 4)
	case .SLICE_COUNT_CALL, .SLICE_COUNT, .MATCH_CALL, .MATCH, .MATCHN_CALL, .MATCHN, .SUBSEQ_CALL, .SUBSEQ, .SUBSEQN_CALL, .SUBSEQN:
		path := String.of("res://scenes/level_01.tscn")
		defer godot.destroy[.STRING](&path)
		// The Strings each row takes: the one the method is called on, then its argument.
		other: string
		name: cstring
		on_path := true
		#partial switch kind {
		case .SLICE_COUNT_CALL, .SLICE_COUNT: other, name = "/", "get_slice_count"
		case .MATCH_CALL, .MATCH:             other, name = "res://*level_??.tscn", "match"
		case .MATCHN_CALL, .MATCHN:           other, name = "RES://*LEVEL_??.TSCN", "matchn"
		case .SUBSEQ_CALL, .SUBSEQ:           other, name, on_path = "lvl01", "is_subsequence_of", false
		case:                                 other, name, on_path = "LVL01", "is_subsequence_ofn", false
		}
		arg := String.of(other)
		defer godot.destroy[.STRING](&arg)
		self_text, arg_text := path, arg
		if !on_path { self_text, arg_text = arg, path }
		p := &self_text
		#partial switch kind {
		case .SLICE_COUNT:
			for _ in 0 ..< n { sum += String.get_slice_count(intrinsics.volatile_load(&p), arg_text) }
		case .MATCH:
			for _ in 0 ..< n { sum += i64(String.match(intrinsics.volatile_load(&p), arg_text)) }
		case .MATCHN:
			for _ in 0 ..< n { sum += i64(String.matchn(intrinsics.volatile_load(&p), arg_text)) }
		case .SUBSEQ:
			for _ in 0 ..< n { sum += i64(String.is_subsequence_of(intrinsics.volatile_load(&p), arg_text)) }
		case .SUBSEQN:
			for _ in 0 ..< n { sum += i64(String.is_subsequence_ofn(intrinsics.volatile_load(&p), arg_text)) }
		case .SLICE_COUNT_CALL:
			fn := godot.builtin_method(.STRING, "get_slice_count", 2920860731)
			args := [1]gde.ConstTypePtr{&arg_text}
			for _ in 0 ..< n {
				v: i64
				fn(intrinsics.volatile_load(&p), &args[0], &v, 1)
				sum += v
			}
		case:
			fn := godot.builtin_method(.STRING, name, 2566493496)
			args := [1]gde.ConstTypePtr{&arg_text}
			for _ in 0 ..< n {
				v: bool
				fn(intrinsics.volatile_load(&p), &args[0], &v, 1)
				sum += i64(v)
			}
		}
	case .DICT_SAME_CALL, .DICT_SAME:
		a, o := Dictionary.new(), Dictionary.new()
		defer godot.destroy[.DICTIONARY](&a)
		defer godot.destroy[.DICTIONARY](&o)
		p, q := &a, &o
		if kind == .DICT_SAME {
			for _ in 0 ..< n { sum += i64(Dictionary.is_same_typed(intrinsics.volatile_load(&p), intrinsics.volatile_load(&q)^)) }
			break
		}
		fn := godot.builtin_method(.DICTIONARY, "is_same_typed", 3471775634)
		for _ in 0 ..< n {
			v: u8
			args := [1]gde.ConstTypePtr{intrinsics.volatile_load(&q)}
			fn(intrinsics.volatile_load(&p), &args[0], &v, 1)
			sum += i64(v)
		}
	case .HTML_COLOR, .IP_ADDRESS:
		text := String.of("#7fffABCD" if kind == .HTML_COLOR else "2001:db8:85a3::8a2e:370:7334")
		defer godot.destroy[.STRING](&text)
		p := &text
		if kind == .HTML_COLOR {
			for _ in 0 ..< n { sum += i64(String.is_valid_html_color(intrinsics.volatile_load(&p))) }
		} else {
			for _ in 0 ..< n { sum += i64(String.is_valid_ip_address(intrinsics.volatile_load(&p))) }
		}
	case .VALID_FLOAT_CALL:
		num := String.of("-123.456e-2")
		defer engine_free(.STRING, &num)
		p := &num
		fn := godot.builtin_method(.STRING, "is_valid_float", 3918633141)
		for _ in 0 ..< n {
			v: u8
			fn(intrinsics.volatile_load(&p), nil, &v, 0)
			sum += i64(v)
		}
	case .VALID_FLOAT:
		num := String.of("-123.456e-2")
		defer godot.destroy[.STRING](&num)
		p := &num
		for _ in 0 ..< n { sum += i64(String.is_valid_float(intrinsics.volatile_load(&p))) }
	case .TO_INT_RUNES:
		num := String.of("-12345")
		defer godot.destroy[.STRING](&num)
		p := &num
		for _ in 0 ..< n { sum += godot.runes_to_int(String.read(intrinsics.volatile_load(&p))) }
	case .TO_FLOAT_ENGINE:
		num := String.of("-123.456e-2")
		defer godot.destroy[.STRING](&num)
		p := &num
		for _ in 0 ..< n { sum += i64(String.to_float(intrinsics.volatile_load(&p))) }
	case .TO_FLOAT_RUNES:
		num := String.of("-123.456e-2")
		defer godot.destroy[.STRING](&num)
		p := &num
		for _ in 0 ..< n { sum += i64(godot.runes_to_float(String.read(intrinsics.volatile_load(&p)))) }
	case .INT_TEXT_ENGINE:
		v, base, caps := i64(-1234567), i64(10), u8(0)
		args := [3]gde.ConstTypePtr{&v, &base, &caps}
		fn := godot.builtin_method(.STRING, "num_int64", 2111271071)
		length_fn := godot.builtin_method(.STRING, "length", 3173160232)
		dtor := gde.variant_get_ptr_destructor(.STRING)
		for _ in 0 ..< n {
			s: godot.String
			fn(nil, &args[0], &s, 3)
			size: i64
			length_fn(&s, nil, &size, 0)
			sum += size
			dtor(&s)
		}
	case .INT_TEXT:
		v := i64(-1234567)
		for _ in 0 ..< n {
			s := String.of_int(intrinsics.volatile_load(&v))
			sum += i64(String.length(&s))
			godot.destroy[.STRING](&s)
		}
	case .FLOAT_TEXT_ENGINE:
		v, places := -123.456, i64(-1)
		args := [2]gde.ConstTypePtr{&v, &places}
		fn := godot.builtin_method(.STRING, "num", 1555901022)
		length_fn := godot.builtin_method(.STRING, "length", 3173160232)
		dtor := gde.variant_get_ptr_destructor(.STRING)
		for _ in 0 ..< n {
			s: godot.String
			fn(nil, &args[0], &s, 2)
			size: i64
			length_fn(&s, nil, &size, 0)
			sum += size
			dtor(&s)
		}
	case .FLOAT_TEXT:
		v := -123.456
		for _ in 0 ..< n {
			s := String.of_float(intrinsics.volatile_load(&v))
			sum += i64(String.length(&s))
			godot.destroy[.STRING](&s)
		}
	case .NAME_CHAIN:
		sn := godot.name_of(text)
		defer godot.destroy[.STRING_NAME](&sn)
		r := &sn
		for _ in 0 ..< n {
			name := intrinsics.volatile_load(&r)^
			switch {
			case godot.same_name(name, godot.intern("player_jum")):    sum += 0
			case godot.same_name(name, godot.intern("player_run")):    sum += 1
			case godot.same_name(name, godot.intern("player_walk")):   sum += 2
			case godot.same_name(name, godot.intern("player_dash")):   sum += 3
			case godot.same_name(name, godot.intern("pause")):         sum += 4
			case godot.same_name(name, godot.intern("player_crouch")): sum += 5
			case godot.same_name(name, godot.intern("player_jumq")):   sum += 6
			case godot.same_name(name, godot.intern("player_jump")):   sum += 7
			}
		}
	case .NAME_WHICH:
		sn := godot.name_of(text)
		defer godot.destroy[.STRING_NAME](&sn)
		r := &sn
		set := godot.name_set(WHICH_NAMES)
		defer godot.name_set_destroy(&set)
		for _ in 0 ..< n {
			sum += i64(godot.name_which(intrinsics.volatile_load(&r)^, &set))
		}
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += sum
	return ns
}

// The byte length of `s`, taken as Odin text: the cost of a string parameter.
text_len :: proc(self: ^Bench, s: string) -> i64 {
	return i64(len(s))
}

// The length of `s`, taken as an engine String.
string_len :: proc(self: ^Bench, s: godot.String) -> i64 {
	s := s
	return String.length(&s)
}

// The Vector3i methods `vectori_ns` times, paired the same way as Vector_Op.
Vectori_Op :: enum i64 {
	LENGTH_CALL,        // the engine's Vector3i.length
	LENGTH,             // vector3i_length
	DISTANCE_SQ_CALL,   // the engine's Vector3i.distance_squared_to
	DISTANCE_SQ,        // vector3i_distance_squared_to
	SNAPPED_CALL,       // the engine's Vector3i.snapped
	SNAPPED,            // vector3i_snapped
}

// Nanoseconds per `kind` round on a Vector3i reread through a volatile load each round, as in
// vector_ns.
vectori_ns :: proc(self: ^Bench, kind: Vectori_Op, n: i64) -> f64 {
	v := godot.Vector3i{7, -12, 30}
	to := godot.Vector3i{-5, 4, 2}
	step := godot.Vector3i{4, 5, 6}
	ref := &v
	length_fn := godot.builtin_method(.VECTOR3I, "length", 466405837)
	distance_fn := godot.builtin_method(.VECTOR3I, "distance_squared_to", 2947717320)
	snapped_fn := godot.builtin_method(.VECTOR3I, "snapped", 1989319750)
	sum: i64
	start := time.tick_now()
	switch kind {
	case .LENGTH_CALL:
		for _ in 0 ..< n {
			r: f64
			length_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += i64(r)
		}
	case .LENGTH:
		for _ in 0 ..< n { sum += i64(Vector3i.length(intrinsics.volatile_load(&ref))) }
	case .DISTANCE_SQ_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&to}
			r: i64
			distance_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += r
		}
	case .DISTANCE_SQ:
		for _ in 0 ..< n { sum += Vector3i.distance_squared_to(intrinsics.volatile_load(&ref), to) }
	case .SNAPPED_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&step}
			r: godot.Vector3i
			snapped_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += i64(r.x)
		}
	case .SNAPPED:
		for _ in 0 ..< n { sum += i64(Vector3i.snapped(intrinsics.volatile_load(&ref), step).x) }
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += sum
	return ns
}

// The Color methods `color_ns` times, paired the same way as Vector_Op.
Color_Op :: enum i64 {
	TO_RGBA32_CALL,      // the engine's Color.to_rgba32
	TO_RGBA32,           // color_to_rgba32
	LERP_CALL,           // the engine's Color.lerp at weight 0.25
	LERP,                // color_lerp at weight 0.25
	LINEAR_TO_SRGB_CALL, // the engine's Color.linear_to_srgb
	LINEAR_TO_SRGB,      // color_linear_to_srgb
	FROM_HSV_CALL,       // the engine's Color.from_hsv
	FROM_HSV,            // color_from_hsv
	TO_HTML_CALL,        // the engine's Color.to_html with alpha
	TO_HTML,             // color_to_html with alpha
	FROM_STRING_CALL,    // the engine's Color.from_string on a name with spaces
	FROM_STRING,         // color_from_string on a name with spaces
	FROM_OK_HSL_CALL,    // the engine's Color.from_ok_hsl
	FROM_OK_HSL,         // color_from_ok_hsl
}

// Nanoseconds per `kind` round on a Color reread through a volatile load each round, as in
// vector_ns.
color_ns :: proc(self: ^Bench, kind: Color_Op, n: i64) -> f64 {
	engine_tables_load()
	v := godot.Color{0.25, 0.5, 0.75, 1}
	to := godot.Color{0.9, 0.1, 0.4, 0.5}
	weight, h, s, val, alpha := f64(0.25), f64(0.6), f64(0.5), f64(0.8), f64(1)
	ref := &v
	rgba_fn := godot.builtin_method(.COLOR, "to_rgba32", 3173160232)
	lerp_fn := godot.builtin_method(.COLOR, "lerp", 402949615)
	srgb_fn := godot.builtin_method(.COLOR, "linear_to_srgb", 3334027602)
	hsv_fn := godot.builtin_method(.COLOR, "from_hsv", 1573799446)
	html_fn := godot.builtin_method(.COLOR, "to_html", 3429816538)
	from_string_fn := godot.builtin_method(.COLOR, "from_string", 3755044230)
	ok_hsl_fn := godot.builtin_method(.COLOR, "from_ok_hsl", 1573799446)
	with_alpha := true
	name := String.of("Dark Olive Green")
	defer godot.destroy[.STRING](&name)
	sum: f32
	start := time.tick_now()
	switch kind {
	case .TO_RGBA32_CALL:
		for _ in 0 ..< n {
			r: i64
			rgba_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += f32(r & 0xFF)
		}
	case .TO_RGBA32:
		for _ in 0 ..< n { sum += f32(Color.to_rgba32(intrinsics.volatile_load(&ref)) & 0xFF) }
	case .LERP_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&to, &weight}
			r: godot.Color
			lerp_fn(intrinsics.volatile_load(&ref), &args[0], &r, 2)
			sum += r.r
		}
	case .LERP:
		for _ in 0 ..< n { sum += Color.lerp(intrinsics.volatile_load(&ref), to, weight).r }
	case .LINEAR_TO_SRGB_CALL:
		for _ in 0 ..< n {
			r: godot.Color
			srgb_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r.r
		}
	case .LINEAR_TO_SRGB:
		for _ in 0 ..< n { sum += Color.linear_to_srgb(intrinsics.volatile_load(&ref)).r }
	case .FROM_HSV_CALL:
		for _ in 0 ..< n {
			hue := f64(intrinsics.volatile_load(&ref).r) + h
			args := [4]gde.ConstTypePtr{&hue, &s, &val, &alpha}
			r: godot.Color
			hsv_fn(nil, &args[0], &r, 4)
			sum += r.r
		}
	case .FROM_HSV:
		for _ in 0 ..< n { sum += Color.from_hsv(f64(intrinsics.volatile_load(&ref).r) + h, s, val, alpha).r }
	case .TO_HTML_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&with_alpha}
			r: godot.String
			html_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += f32(gde.string_operator_index_const(&r, 1)[0])
			engine_free(.STRING, &r)
		}
	case .TO_HTML:
		for _ in 0 ..< n {
			r := Color.to_html(intrinsics.volatile_load(&ref), with_alpha)
			sum += f32(String.read(&r)[1])
			godot.destroy[.STRING](&r)
		}
	case .FROM_STRING_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&name, intrinsics.volatile_load(&ref)}
			r: godot.Color
			from_string_fn(nil, &args[0], &r, 2)
			sum += r.r
		}
	case .FROM_STRING:
		for _ in 0 ..< n { sum += Color.from_string(name, intrinsics.volatile_load(&ref)^).r }
	case .FROM_OK_HSL_CALL:
		for _ in 0 ..< n {
			hue := f64(intrinsics.volatile_load(&ref).r) + h
			args := [4]gde.ConstTypePtr{&hue, &s, &val, &alpha}
			r: godot.Color
			ok_hsl_fn(nil, &args[0], &r, 4)
			sum += r.r
		}
	case .FROM_OK_HSL:
		for _ in 0 ..< n { sum += Color.from_ok_hsl(f64(intrinsics.volatile_load(&ref).r) + h, s, val, alpha).r }
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns
}

// The Basis methods `basis_ns` times, paired the same way as Vector_Op.
Basis_Op :: enum i64 {
	INVERSE_CALL,   // the engine's Basis.inverse
	INVERSE,        // basis_inverse
	ROTATED_CALL,   // the engine's Basis.rotated about a unit axis
	ROTATED,        // basis_rotated about a unit axis
	GET_EULER_CALL, // the engine's Basis.get_euler in YXZ order
	GET_EULER,      // basis_get_euler in YXZ order
	SLERP_CALL,     // the engine's Basis.slerp at weight 0.25
	SLERP,          // basis_slerp at weight 0.25
}

// Nanoseconds per `kind` round on a rotation reread through a volatile load each round, as in
// vector_ns.
basis_ns :: proc(self: ^Bench, kind: Basis_Op, n: i64) -> f64 {
	v := Basis.from_euler(godot.Vector3{0.3, -1.2, 2.0}, 2)
	to := Basis.from_euler(godot.Vector3{-0.7, 0.4, 1.1}, 2)
	axis := godot.Vector3{0.6, 0, 0.8}
	angle, weight, order := f64(0.7), f64(0.25), i64(2)
	ref := &v
	inverse_fn := godot.builtin_method(.BASIS, "inverse", 594669093)
	rotated_fn := godot.builtin_method(.BASIS, "rotated", 1998708965)
	euler_fn := godot.builtin_method(.BASIS, "get_euler", 1394941017)
	slerp_fn := godot.builtin_method(.BASIS, "slerp", 3118673011)
	sum: f32
	start := time.tick_now()
	switch kind {
	case .INVERSE_CALL:
		for _ in 0 ..< n {
			r: godot.Basis
			inverse_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r.x.x
		}
	case .INVERSE:
		for _ in 0 ..< n { sum += Basis.inverse(intrinsics.volatile_load(&ref)).x.x }
	case .ROTATED_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&axis, &angle}
			r: godot.Basis
			rotated_fn(intrinsics.volatile_load(&ref), &args[0], &r, 2)
			sum += r.x.x
		}
	case .ROTATED:
		// The angle is reread too, or the compiler hoists the sine and cosine out of the loop.
		ang := &angle
		for _ in 0 ..< n { sum += Basis.rotated(intrinsics.volatile_load(&ref), axis, intrinsics.volatile_load(ang)).x.x }
	case .GET_EULER_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&order}
			r: godot.Vector3
			euler_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += r.x
		}
	case .GET_EULER:
		for _ in 0 ..< n { sum += Basis.get_euler(intrinsics.volatile_load(&ref), order).x }
	case .SLERP_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&to, &weight}
			r: godot.Basis
			slerp_fn(intrinsics.volatile_load(&ref), &args[0], &r, 2)
			sum += r.x.x
		}
	case .SLERP:
		for _ in 0 ..< n { sum += Basis.slerp(intrinsics.volatile_load(&ref), to, weight).x.x }
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns
}

// The Transform2D and Transform3D methods `transform_ns` times, paired the same way as Vector_Op.
Transform_Op :: enum i64 {
	T2_AFFINE_INVERSE_CALL, // the engine's Transform2D.affine_inverse
	T2_AFFINE_INVERSE,      // transform2d_affine_inverse
	T2_INTERPOLATE_CALL,    // the engine's Transform2D.interpolate_with at weight 0.25
	T2_INTERPOLATE,         // transform2d_interpolate_with at weight 0.25
	T3_AFFINE_INVERSE_CALL, // the engine's Transform3D.affine_inverse
	T3_AFFINE_INVERSE,      // transform3d_affine_inverse
	T3_INTERPOLATE_CALL,    // the engine's Transform3D.interpolate_with at weight 0.25
	T3_INTERPOLATE,         // transform3d_interpolate_with at weight 0.25
}

// Nanoseconds per `kind` round on a scaled, skewed transform reread through a volatile load each
// round, as in vector_ns.
transform_ns :: proc(self: ^Bench, kind: Transform_Op, n: i64) -> f64 {
	a2 := godot.transform2d_new_from_float_vector2_float_vector2(0.7, {2, -0.5}, 0.3, {1, 2})
	b2 := godot.transform2d_new_from_float_vector2_float_vector2(-1.1, {1.5, 0.8}, -0.2, {-3, 0.5})
	r := Basis.from_euler(godot.Vector3{0.3, -1.2, 2.0}, 2)
	a3 := godot.Transform3D{Basis.scaled(&r, {2, 0.5, 3}), {1, 2, 3}}
	b3 := godot.Transform3D{Basis.from_euler(godot.Vector3{-0.7, 0.4, 1.1}, 2), {-2, 0, 1}}
	weight := f64(0.25)
	ref2, ref3 := &a2, &a3
	to2, to3 := &b2, &b3
	inv2_fn := godot.builtin_method(.TRANSFORM2D, "affine_inverse", 1420440541)
	lerp2_fn := godot.builtin_method(.TRANSFORM2D, "interpolate_with", 359399686)
	inv3_fn := godot.builtin_method(.TRANSFORM3D, "affine_inverse", 3816817146)
	lerp3_fn := godot.builtin_method(.TRANSFORM3D, "interpolate_with", 1786453358)
	sum: f32
	start := time.tick_now()
	switch kind {
	case .T2_AFFINE_INVERSE_CALL:
		for _ in 0 ..< n {
			t: godot.Transform2D
			inv2_fn(intrinsics.volatile_load(&ref2), nil, &t, 0)
			sum += t.x.x
		}
	case .T2_AFFINE_INVERSE:
		for _ in 0 ..< n { sum += Transform2D.affine_inverse(intrinsics.volatile_load(&ref2)).x.x }
	case .T2_INTERPOLATE_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&b2, &weight}
			t: godot.Transform2D
			lerp2_fn(intrinsics.volatile_load(&ref2), &args[0], &t, 2)
			sum += t.x.x
		}
	case .T2_INTERPOLATE:
		for _ in 0 ..< n { sum += Transform2D.interpolate_with(intrinsics.volatile_load(&ref2), intrinsics.volatile_load(&to2)^, weight).x.x }
	case .T3_AFFINE_INVERSE_CALL:
		for _ in 0 ..< n {
			t: godot.Transform3D
			inv3_fn(intrinsics.volatile_load(&ref3), nil, &t, 0)
			sum += t.basis.x.x
		}
	case .T3_AFFINE_INVERSE:
		for _ in 0 ..< n { sum += Transform3D.affine_inverse(intrinsics.volatile_load(&ref3)).basis.x.x }
	case .T3_INTERPOLATE_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&b3, &weight}
			t: godot.Transform3D
			lerp3_fn(intrinsics.volatile_load(&ref3), &args[0], &t, 2)
			sum += t.basis.x.x
		}
	case .T3_INTERPOLATE:
		for _ in 0 ..< n { sum += Transform3D.interpolate_with(intrinsics.volatile_load(&ref3), intrinsics.volatile_load(&to3)^, weight).basis.x.x }
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns
}

// The String methods `string_ns` times that `ident_ns` does not, paired the same way as Vector_Op:
// the engine's method through its builtin method pointer, as the bindings called it before, then
// its replacement on the same Strings.
String_Op :: enum i64 {
	RFINDN_CALL,    // the engine's String.rfindn of "QUICK" in the sentence
	RFINDN,         // string_rfindn of the same
	CONTAINS_CALL,  // the engine's String.contains of "lazy" in the sentence
	CONTAINS,       // string_contains of the same
	CONTAINSN_CALL, // the engine's String.containsn of "LAZY" in the sentence
	CONTAINSN,      // string_containsn of the same
	COUNT_CALL,     // the engine's String.count of "the" in the sentence
	COUNT,          // string_count of the same
	COUNTN_CALL,    // the engine's String.countn of "THE" in the sentence
	COUNTN,         // string_countn of the same
	BEGINS_CALL,    // the engine's String.begins_with of "the quick" on the sentence
	BEGINS,         // string_begins_with of the same
	ENDS_CALL,      // the engine's String.ends_with of "lazy dog" on the sentence
	ENDS,           // string_ends_with of the same
	CASECMP_CALL,   // the engine's String.casecmp_to of the sentence and a copy in separate storage
	CASECMP,        // string_casecmp_to of the same
	REPLACEN_CALL,  // the engine's String.replacen of "THE" by "a" in the sentence, the result destroyed
	REPLACEN,       // string_replacen of the same
	SUBSTR_CALL,    // the engine's String.substr of 5 characters from 4 of the sentence, the result destroyed
	SUBSTR,         // string_substr of the same
	LEFT_CALL,      // the engine's String.left of 9 characters of the sentence, the result destroyed
	LEFT,           // string_left of the same
	RIGHT_CALL,     // the engine's String.right of 8 characters of the sentence, the result destroyed
	RIGHT,          // string_right of the same
	TO_UPPER_CALL,  // the engine's String.to_upper of the sentence, the result destroyed
	TO_UPPER,       // string_to_upper of the same
	TO_LOWER_CALL,  // the engine's String.to_lower of the sentence, the result destroyed
	TO_LOWER,       // string_to_lower of the same
	GET_SLICE_CALL,   // the engine's String.get_slice of part 3 of the sentence split on spaces, the result destroyed
	GET_SLICE,        // string_get_slice of the same
	TRIM_PREFIX_CALL, // the engine's String.trim_prefix of the sentence's first two words, the result destroyed
	TRIM_PREFIX,      // string_trim_prefix of the same
	TRIM_SUFFIX_CALL, // the engine's String.trim_suffix of the sentence's last two words, the result destroyed
	TRIM_SUFFIX,      // string_trim_suffix of the same
	STRIP_EDGES_CALL, // the engine's String.strip_edges of the sentence with two spaces before it and a tab and a newline after, the result destroyed
	STRIP_EDGES,      // string_strip_edges of the same
	LSTRIP_CALL,      // the engine's String.lstrip of the characters of "the " from the sentence, the result destroyed
	LSTRIP,           // string_lstrip of the same
	RSTRIP_CALL,      // the engine's String.rstrip of the characters of "dog " from the sentence, the result destroyed
	RSTRIP,           // string_rstrip of the same
	CAPITALIZE_CALL, // the engine's String.capitalize of the sentence, the result destroyed
	CAPITALIZE, // string_capitalize of the same
	CAMEL_CALL, // the engine's String.to_camel_case of the sentence, the result destroyed
	CAMEL, // string_to_camel_case of the same
	PASCAL_CALL, // the engine's String.to_pascal_case of the sentence, the result destroyed
	PASCAL, // string_to_pascal_case of the same
	SNAKE_CALL, // the engine's String.to_snake_case of the sentence, the result destroyed
	SNAKE, // string_to_snake_case of the same
	KEBAB_CALL, // the engine's String.to_kebab_case of the sentence, the result destroyed
	KEBAB, // string_to_kebab_case of the same
	EXTENSION_CALL, // the engine's String.get_extension of "res://scenes/level_01.tscn", the result destroyed
	EXTENSION, // string_get_extension of the same
	BASENAME_CALL, // the engine's String.get_basename of "res://scenes/level_01.tscn", the result destroyed
	BASENAME, // string_get_basename of the same
	FILE_CALL, // the engine's String.get_file of "res://scenes/level_01.tscn", the result destroyed
	FILE, // string_get_file of the same
	BASE_DIR_CALL, // the engine's String.get_base_dir of "res://scenes/level_01.tscn", the result destroyed
	BASE_DIR, // string_get_base_dir of the same
	NATURAL_CALL, // the engine's String.naturalcasecmp_to of "_scene_010_boss_fight.tscn" to "_scene_10_boss_fight.tscn"
	NATURAL, // string_naturalcasecmp_to of the same
	NATURALN_CALL, // the engine's String.naturalnocasecmp_to of "_scene_010_boss_fight.tscn" to "_scene_10_boss_fight.tscn"
	NATURALN, // string_naturalnocasecmp_to of the same
	FILECMP_CALL, // the engine's String.filecasecmp_to of "_scene_010_boss_fight.tscn" to "_scene_10_boss_fight.tscn"
	FILECMP, // string_filecasecmp_to of the same
	FILECMPN_CALL, // the engine's String.filenocasecmp_to of "_scene_010_boss_fight.tscn" to "_scene_10_boss_fight.tscn"
	FILECMPN, // string_filenocasecmp_to of the same
	PATH_JOIN_CALL, // the engine's String.path_join of "res://scenes" and "level_01.tscn", the result destroyed
	PATH_JOIN, // string_path_join of the same
	SIMPLIFY_CALL, // the engine's String.simplify_path of "res://scenes/../levels/./level_01.tscn", the result destroyed
	SIMPLIFY, // string_simplify_path of the same
	SIMPLIFY_SAME_CALL, // the engine's String.simplify_path of "res://scenes/level_01.tscn", which is simple already
	SIMPLIFY_SAME, // string_simplify_path of the same
	REPEAT_CALL, // the engine's String.repeat of "res://scenes/level_01.tscn" 4 times, the result destroyed
	REPEAT, // string_repeat of the same
	REVERSE_CALL, // the engine's String.reverse of "res://scenes/level_01.tscn", the result destroyed
	REVERSE, // string_reverse of the same
	INSERT_CALL, // the engine's String.insert of "level_01.tscn" at 6 of "res://scenes/level_01.tscn", the result destroyed
	INSERT, // string_insert of the same
	ERASE_CALL, // the engine's String.erase of 7 characters at 6 of "res://scenes/level_01.tscn", the result destroyed
	ERASE, // string_erase of the same
	REPLACE_CHAR_CALL, // the engine's String.replace_char of '/' by '\' in "res://scenes/level_01.tscn", the result destroyed
	REPLACE_CHAR, // string_replace_char of the same
	REMOVE_CHAR_CALL, // the engine's String.remove_char of '/' from "res://scenes/level_01.tscn", the result destroyed
	REMOVE_CHAR, // string_remove_char of the same
	REPLACE_CHARS_CALL, // the engine's String.replace_chars of "/_" by '-' in "res://scenes/level_01.tscn", the result destroyed
	REPLACE_CHARS, // string_replace_chars of the same
	REMOVE_CHARS_CALL, // the engine's String.remove_chars of "/_" from "res://scenes/level_01.tscn", the result destroyed
	REMOVE_CHARS, // string_remove_chars of the same
	REMOVE_CHARS_LONG_CALL, // the engine's String.remove_chars of "/_" from that path 40 times over, 1040 characters
	REMOVE_CHARS_LONG, // string_remove_chars of the same
	REMOVE_CHAR_LONG_CALL, // the engine's String.remove_char of '/' from the same 1040 characters
	REMOVE_CHAR_LONG, // string_remove_char of the same
	LPAD_CALL, // the engine's String.lpad of "12.5" to 10 characters with "0", the result destroyed
	LPAD, // string_lpad of the same
	RPAD_CALL, // the engine's String.rpad of "12.5" to 10 characters with "0", the result destroyed
	RPAD, // string_rpad of the same
	PAD_ZEROS_CALL, // the engine's String.pad_zeros of "12.5" to 6 digits, the result destroyed
	PAD_ZEROS, // string_pad_zeros of the same
	PAD_DECIMALS_CALL, // the engine's String.pad_decimals of "12.5" to 4 digits, the result destroyed
	PAD_DECIMALS, // string_pad_decimals of the same
	INDENT_CALL, // the engine's String.indent of four lines of code with a tab, the result destroyed
	INDENT, // string_indent of the same
	DEDENT_CALL, // the engine's String.dedent of the four lines, the result destroyed
	DEDENT, // string_dedent of the same
	STRIP_ESCAPES_CALL, // the engine's String.strip_escapes of the four lines, the result destroyed
	STRIP_ESCAPES, // string_strip_escapes of the same
	GET_SLICEC_CALL, // the engine's String.get_slicec of part 3 of the scene path split on `/`, the result destroyed
	GET_SLICEC, // string_get_slicec of the same
	INDENT_LONG_CALL, // the engine's String.indent of the four lines 40 times over, the result destroyed
	INDENT_LONG, // string_indent of the same
	DEDENT_LONG_CALL, // the engine's String.dedent of the four lines 40 times over, the result destroyed
	DEDENT_LONG, // string_dedent of the same
	STRIP_ESCAPES_LONG_CALL, // the engine's String.strip_escapes of the four lines 40 times over, the result destroyed
	STRIP_ESCAPES_LONG, // string_strip_escapes of the same
	BIGRAMS_CALL, // the engine's String.bigrams of the file name, the result destroyed
	BIGRAMS, // string_bigrams of the same
	SIMILARITY_CALL, // the engine's String.similarity of the scene path to the file name
	SIMILARITY, // string_similarity of the same
	RSPLIT_CALL, // the engine's String.rsplit of the sentence on " ", the result destroyed
	RSPLIT, // string_rsplit of the same
	SPLIT_FLOATS_CALL, // the engine's String.split_floats of five numbers on ","
	SPLIT_FLOATS, // string_split_floats of the same
	JOIN_CALL, // the engine's String.join of the sentence's nine words with ", "
	JOIN, // string_join of the same
	VALIDATE_NODE_CALL, // the engine's String.validate_node_name of a name it keeps
	VALIDATE_NODE, // string_validate_node_name of the same
	VALIDATE_NODE_BAD_CALL, // the engine's String.validate_node_name of a name with 2 characters to replace
	VALIDATE_NODE_BAD, // string_validate_node_name of the same
	VALIDATE_FILE_CALL, // the engine's String.validate_filename of a padded name with 2 characters to replace
	VALIDATE_FILE, // string_validate_filename of the same
	UNICODE_ID_CALL, // the engine's String.is_valid_unicode_identifier of a name with 2 accented letters
	UNICODE_ID, // string_is_valid_unicode_identifier of the same
	NUM_INT_CALL, // the engine's String.num_int64 of -1234567 in base 16, made and destroyed
	NUM_INT, // string_num_int64 of the same
	NUM_UINT_CALL, // the engine's String.num_uint64 of the same number, which is 16 digits
	NUM_UINT, // string_num_uint64 of the same
	NUM_CALL, // the engine's String.num of -123.456 at the default places
	NUM, // string_num of the same
	CHR_CALL, // the engine's String.chr of U+00E9
	CHR, // string_chr of the same
	NUM_SCI_CALL, // the engine's String.num_scientific of -123.456
	NUM_SCI, // string_num_scientific of the same
	C_ESCAPE_CALL, // the engine's String.c_escape of a line with 5 characters to escape
	C_ESCAPE, // string_c_escape of the same
	JSON_ESCAPE_CALL, // the engine's String.json_escape of the same line
	JSON_ESCAPE, // string_json_escape of the same
	XML_ESCAPE_CALL, // the engine's String.xml_escape, quotes too, of a tag with 8 characters to escape
	XML_ESCAPE, // string_xml_escape of the same
	C_UNESCAPE_CALL, // the engine's String.c_unescape of a line with 5 escapes
	C_UNESCAPE, // string_c_unescape of the same
	XML_UNESCAPE_CALL, // the engine's String.xml_unescape of a tag with 8 entities
	XML_UNESCAPE, // string_xml_unescape of the same
	URI_ENCODE_CALL, // the engine's String.uri_encode of a file name with 7 characters to encode
	URI_ENCODE, // string_uri_encode of the same
	URI_DECODE_CALL, // the engine's String.uri_decode of a file name with 7 escapes
	URI_DECODE, // string_uri_decode of the same
	URI_FILE_DECODE_CALL, // the engine's String.uri_file_decode of the same file name
	URI_FILE_DECODE, // string_uri_file_decode of the same
	HEX_DECODE_CALL, // the engine's String.hex_decode of 24 digits
	HEX_DECODE, // string_hex_decode of the same
	ASCII_BUFFER_CALL, // the engine's String.to_ascii_buffer of a 24-character ASCII line
	ASCII_BUFFER, // string_to_ascii_buffer of the same
	UTF8_BUFFER_CALL, // the engine's String.to_utf8_buffer of a 24-character line, 3 of them not ASCII
	UTF8_BUFFER, // string_to_utf8_buffer of the same
	UTF16_BUFFER_CALL, // the engine's String.to_utf16_buffer of the same line
	UTF16_BUFFER, // string_to_utf16_buffer of the same
	UTF32_BUFFER_CALL, // the engine's String.to_utf32_buffer of the same line
	UTF32_BUFFER, // string_to_utf32_buffer of the same
	WCHAR_BUFFER_CALL, // the engine's String.to_wchar_buffer of the same line
	WCHAR_BUFFER, // string_to_wchar_buffer of the same
	BYTES_ASCII_CALL, // the engine's PackedByteArray.get_string_from_ascii of a 24-character ASCII line
	BYTES_ASCII, // packed_byte_array_get_string_from_ascii of the same
	BYTES_UTF8_CALL, // the engine's PackedByteArray.get_string_from_utf8 of a 24-character line, 3 of them not ASCII
	BYTES_UTF8, // packed_byte_array_get_string_from_utf8 of the same
	BYTES_UTF16_CALL, // the engine's PackedByteArray.get_string_from_utf16 of the same line
	BYTES_UTF16, // packed_byte_array_get_string_from_utf16 of the same
	BYTES_UTF32_CALL, // the engine's PackedByteArray.get_string_from_utf32 of the same line
	BYTES_UTF32, // packed_byte_array_get_string_from_utf32 of the same
	BYTES_WCHAR_CALL, // the engine's PackedByteArray.get_string_from_wchar of the same line
	BYTES_WCHAR, // packed_byte_array_get_string_from_wchar of the same
	BYTES_HEX_CALL, // the engine's PackedByteArray.hex_encode of 12 bytes
	BYTES_HEX, // packed_byte_array_hex_encode of the same
	MD5_TEXT_CALL, // the engine's String.md5_text of a 24-character line, 3 of them not ASCII
	MD5_TEXT, // string_md5_text of the same
	SHA1_TEXT_CALL, // the engine's String.sha1_text of the same line
	SHA1_TEXT, // string_sha1_text of the same
	SHA256_TEXT_CALL, // the engine's String.sha256_text of the same line
	SHA256_TEXT, // string_sha256_text of the same
	MD5_BUFFER_CALL, // the engine's String.md5_buffer of the same line
	MD5_BUFFER, // string_md5_buffer of the same
	SHA1_BUFFER_CALL, // the engine's String.sha1_buffer of the same line
	SHA1_BUFFER, // string_sha1_buffer of the same
	SHA256_BUFFER_CALL, // the engine's String.sha256_buffer of the same line
	SHA256_BUFFER, // string_sha256_buffer of the same
	HUMANIZE_BYTES_CALL, // the engine's String.humanize_size of 100, in bytes
	HUMANIZE_BYTES, // string_humanize_size of the same
	HUMANIZE_KIB_CALL, // the engine's String.humanize_size of 1536, in KiB with two decimals
	HUMANIZE_KIB, // string_humanize_size of the same
	PATH_SLICE_CALL, // the engine's NodePath.slice(1, 4) of "/root/Main/Sprite:position:x"
	PATH_SLICE, // node_path_slice of the same
	PROPERTY_PATH_CALL, // the engine's NodePath.get_as_property_path of "Sprite:position"
	PROPERTY_PATH, // node_path_get_as_property_path of the same
	PROPERTY_PATHS_CALL, // the engine's NodePath.get_as_property_path of "Main/Sprite:position"
	PROPERTY_PATHS, // node_path_get_as_property_path of the same
	FORMAT_CALL, // the engine's String.format of "{0} is level {1}" with ["Godette", 7]
	FORMAT, // string_format of the same
	FORMAT_DICT_CALL, // the engine's String.format of "{name} is level {level}" with the same as a Dictionary
	FORMAT_DICT, // string_format of the same
	MULTIBYTE_CALL, // the engine's String.to_multibyte_char_buffer of "café crème, s'il vous plaît" in CP1252
	MULTIBYTE, // string_to_multibyte_char_buffer of the same
	MULTIBYTE_TEXT_CALL, // the engine's PackedByteArray.get_string_from_multibyte_char of those bytes from CP1252
	MULTIBYTE_TEXT, // packed_byte_array_get_string_from_multibyte_char of the same
	PATH_TEXT_CALL, // the engine's String(NodePath) of "/root/Main/Sprite:position:x"
	PATH_TEXT, // string_new_from_node_path of the same
	PATH_COPY_CALL, // the engine's NodePath copy constructor and destructor of the same
	PATH_COPY, // node_path_new_from_node_path and node_path_destroy of the same
	PATH_PARSE_CALL, // the engine's NodePath(String) of the same text
	PATH_PARSE, // node_path_new_from_string of the same
	PACKED_COPY_CALL, // the engine's PackedInt64Array copy constructor and destructor of 16 numbers
	PACKED_COPY, // packed_int64_array_new_from_packed_int64_array and packed_int64_array_destroy of the same
	PACKED_FROM_ARRAY_CALL, // the engine's PackedInt64Array constructor from an Array of 16 ints, and its destructor
	PACKED_FROM_ARRAY, // packed_int64_array_new_from_array and packed_int64_array_destroy of the same
	ARRAY_FROM_PACKED_CALL, // the engine's Array constructor from a PackedInt64Array of 16 numbers, and its destructor
	ARRAY_FROM_PACKED, // array_new_from_packed_int64_array and array_destroy of the same
	ARRAY_COPY_CALL, // the engine's Array copy constructor and destructor of an Array of 16 ints
	ARRAY_COPY, // array_new_from_array and array_destroy of the same
	ARRAY_NEW_CALL, // the engine's Array default constructor and destructor
	ARRAY_NEW, // array_new and array_destroy
	DICT_COPY_CALL, // the engine's Dictionary copy constructor and destructor of a Dictionary of 16 ints
	DICT_COPY, // dictionary_new_from_dictionary and dictionary_destroy of the same
	DICT_NEW_CALL, // the engine's Dictionary default constructor, its set of 16 ints, its size and its destructor
	DICT_NEW, // dictionary_new, dictionary_set of the same and dictionary_destroy
	DICT_EMPTY_CALL, // the engine's Dictionary default constructor and destructor
	DICT_EMPTY, // dictionary_new and dictionary_destroy
	ARRAY_TYPED_CALL, // the engine's typed Array constructor to INT of an untyped Array of 16 ints, and its destructor
	ARRAY_TYPED, // array_new_from_array_int_string_name_variant and array_destroy of the same
	DICT_TYPED_CALL, // the engine's typed Dictionary constructor to INT keys and values of a Dictionary of 16 ints, and its destructor
	DICT_TYPED, // dictionary_new_from_dictionary_int_string_name_variant_int_string_name_variant and dictionary_destroy of the same
	ARRAY_FLOATS_CALL, // the engine's typed Array constructor to FLOAT of an untyped Array of 16 ints, and its destructor
	ARRAY_FLOATS, // array_new_from_array_int_string_name_variant and array_destroy of the same
	DICT_FLOATS_CALL, // the engine's typed Dictionary constructor to FLOAT keys and values of a Dictionary of 16 ints, and its destructor
	DICT_FLOATS, // dictionary_new_from_dictionary_int_string_name_variant_int_string_name_variant and dictionary_destroy of the same
	ARRAY_CONVERT_CALL, // the engine's Array.assign of an untyped Array of 16 ints into an Array typed to FLOAT
	ARRAY_CONVERT, // array_assign of the same
	DICT_CONVERT_CALL, // the engine's Dictionary.assign of an untyped Dictionary of 16 ints into one typed to FLOAT keys and values
	DICT_CONVERT, // dictionary_assign of the same
	ARRAY_OBJECTS_CALL, // the engine's Array.assign of an untyped Array of 16 RefCounted into an Array typed to RefCounted
	ARRAY_OBJECTS, // array_assign of the same
	DICT_OBJECTS_CALL, // the engine's Dictionary.assign of an untyped Dictionary of 16 RefCounted to RefCounted into one typed to RefCounted keys and values
	DICT_OBJECTS, // dictionary_assign of the same
}

// Nanoseconds per `kind` round on FIND_HAY, reread through a volatile load each round, over `n`
// rounds.
// The engine's own size method and destructor per type, for the engine column of a row: its
// read-back and cleanup then run no in-house lifetime or layout code. `engine_tables_load` fills
// them once, before the first row that uses them.
engine_sizes: [gde.VariantType]gde.PtrBuiltInMethod
engine_dtors: [gde.VariantType]gde.PtrDestructor

engine_tables_load :: proc "contextless" () {
	if engine_dtors[.STRING] != nil { return }
	for t in gde.VariantType.BOOL ..< gde.VariantType.VARIANT_MAX {
		engine_dtors[t] = gde.variant_get_ptr_destructor(t)
	}
	// Every one of these has the same hash: an int returned by a const method that takes nothing.
	engine_sizes[.STRING] = godot.builtin_method(.STRING, "length", 3173160232)
	engine_sizes[.NODE_PATH] = godot.builtin_method(.NODE_PATH, "get_subname_count", 3173160232)
	for t in ([?]gde.VariantType{.ARRAY, .DICTIONARY, .PACKED_BYTE_ARRAY, .PACKED_INT32_ARRAY, .PACKED_INT64_ARRAY,
		.PACKED_FLOAT32_ARRAY, .PACKED_FLOAT64_ARRAY, .PACKED_STRING_ARRAY, .PACKED_VECTOR2_ARRAY,
		.PACKED_VECTOR3_ARRAY, .PACKED_COLOR_ARRAY, .PACKED_VECTOR4_ARRAY}) {
		engine_sizes[t] = godot.builtin_method(t, "size", 3173160232)
	}
}

// The size of `r` through the engine's own method, which `r` must have, and then `r` destroyed by
// the engine's own destructor.
engine_take :: #force_inline proc "contextless" (t: gde.VariantType, r: rawptr) -> i64 {
	size: i64
	engine_sizes[t](r, nil, &size, 0)
	engine_dtors[t](r)
	return size
}

// The size of `r` through the engine's own method, which `r` must have.
engine_size :: #force_inline proc "contextless" (t: gde.VariantType, r: rawptr) -> i64 {
	size: i64
	engine_sizes[t](r, nil, &size, 0)
	return size
}

// `r` destroyed by the engine's own destructor.
engine_free :: #force_inline proc "contextless" (t: gde.VariantType, r: rawptr) {
	engine_dtors[t](r)
}

// A Variant made by the engine's own from-type constructor, which `godot.variant` would write in
// place for a scalar.
// A Variant's value read through the engine, so the sink depends on it.
engine_read :: #force_inline proc "contextless" (v: ^godot.Variant) -> u64 {
	return u64(gde.variant_booleanize(v))
}

engine_variant :: #force_inline proc "contextless" (value: $A) -> (out: godot.Variant) {
	v := value
	godot.from_type[godot.variant_type(A)](&out, &v)
	return
}

// The int a Variant holds, through the engine's own to-type constructor.
engine_int :: #force_inline proc "contextless" (v: ^godot.Variant) -> (out: i64) {
	godot.to_type[.INT](&out, v)
	return
}

// Whether `kind` names a row's engine column: its name ends in _CALL.
engine_side :: proc(kind: $E) -> bool {
	name, ok := reflect.enum_name_from_value(kind)
	if !ok { godot.fail("bench: kind has no name", "engine_side") }
	return strings.has_suffix(name, "_CALL")
}

string_ns :: proc(self: ^Bench, kind: String_Op, n: i64) -> f64 {
	engine_tables_load()
	hay, same := String.of(FIND_HAY), String.of(FIND_HAY)
	defer godot.destroy[.STRING](&hay)
	defer godot.destroy[.STRING](&same)
	h := &hay
	quick, lazy, lazy_upper := godot.intern_text("QUICK"), godot.intern_text("lazy"), godot.intern_text("LAZY")
	the, the_upper, a := godot.intern_text("the"), godot.intern_text("THE"), godot.intern_text("a")
	head, tail := godot.intern_text("the quick"), godot.intern_text("lazy dog")
	from, to := i64(0), i64(0)
	last := i64(-1)
	slice_from, slice_len, left_len, right_len := i64(4), i64(5), i64(9), i64(8)
	padded := String.of("  " + FIND_HAY + "\t\n")
	defer godot.destroy[.STRING](&padded)
	p := &padded
	space := godot.intern_text(" ")
	part := i64(3)
	both := true
	the_set, dog_set := godot.intern_text("the "), godot.intern_text("dog ")
	scene := String.of("res://scenes/level_01.tscn")
	defer godot.destroy[.STRING](&scene)
	sc := &scene
	numbered, numbered_to := String.of("_scene_010_boss_fight.tscn"), String.of("_scene_10_boss_fight.tscn")
	defer godot.destroy[.STRING](&numbered)
	defer godot.destroy[.STRING](&numbered_to)
	nu := &numbered
	dir, leaf := String.of("res://scenes"), String.of("level_01.tscn")
	defer godot.destroy[.STRING](&dir)
	defer godot.destroy[.STRING](&leaf)
	keys := String.of("/_")
	number, zero := String.of("12.5"), String.of("0")
	defer godot.destroy[.STRING](&number)
	defer godot.destroy[.STRING](&zero)
	code, tab := String.of("\t\tif ready:\n\t\t\tstart()\n\n\t\treturn total\n"), String.of("\t")
	code_long := String.repeat(&code, 40)
	defer godot.destroy[.STRING](&code)
	defer godot.destroy[.STRING](&tab)
	defer godot.destroy[.STRING](&code_long)
	long := String.repeat(sc, 40)
	defer godot.destroy[.STRING](&long)
	defer godot.destroy[.STRING](&keys)
	d := &dir
	dotted := String.of("res://scenes/../levels/./level_01.tscn")
	defer godot.destroy[.STRING](&dotted)
	dt := &dotted
	sum: i64
	start := time.tick_now()
	switch kind {
	case .RFINDN_CALL:
		fn := godot.builtin_method(.STRING, "rfindn", 1760645412)
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&quick, &last}
			r: i64
			fn(intrinsics.volatile_load(&h), &args[0], &r, 2)
			sum += r
		}
	case .RFINDN:
		for _ in 0 ..< n { sum += String.rfindn(intrinsics.volatile_load(&h), quick, last) }
	case .CONTAINS_CALL, .CONTAINSN_CALL, .BEGINS_CALL, .ENDS_CALL:
		method: cstring
		what: ^godot.String
		#partial switch kind {
		case .CONTAINS_CALL:  method, what = "contains", &lazy
		case .CONTAINSN_CALL: method, what = "containsn", &lazy_upper
		case .BEGINS_CALL:    method, what = "begins_with", &head
		case .ENDS_CALL:      method, what = "ends_with", &tail
		}
		fn := godot.builtin_method(.STRING, method, 2566493496)
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{what}
			r: u8
			fn(intrinsics.volatile_load(&h), &args[0], &r, 1)
			sum += i64(r)
		}
	case .CONTAINS:
		for _ in 0 ..< n { sum += i64(String.contains(intrinsics.volatile_load(&h), lazy)) }
	case .CONTAINSN:
		for _ in 0 ..< n { sum += i64(String.containsn(intrinsics.volatile_load(&h), lazy_upper)) }
	case .COUNT_CALL, .COUNTN_CALL:
		what := &the if kind == .COUNT_CALL else &the_upper
		fn := godot.builtin_method(.STRING, "count" if kind == .COUNT_CALL else "countn", 2343087891)
		for _ in 0 ..< n {
			args := [3]gde.ConstTypePtr{what, &from, &to}
			r: i64
			fn(intrinsics.volatile_load(&h), &args[0], &r, 3)
			sum += r
		}
	case .COUNT:
		for _ in 0 ..< n { sum += String.count(intrinsics.volatile_load(&h), the, from, to) }
	case .COUNTN:
		for _ in 0 ..< n { sum += String.countn(intrinsics.volatile_load(&h), the_upper, from, to) }
	case .BEGINS:
		for _ in 0 ..< n { sum += i64(String.begins_with(intrinsics.volatile_load(&h), head)) }
	case .ENDS:
		for _ in 0 ..< n { sum += i64(String.ends_with(intrinsics.volatile_load(&h), tail)) }
	case .CASECMP_CALL:
		fn := godot.builtin_method(.STRING, "casecmp_to", 2920860731)
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&same}
			r: i64
			fn(intrinsics.volatile_load(&h), &args[0], &r, 1)
			sum += r
		}
	case .CASECMP:
		for _ in 0 ..< n { sum += String.casecmp_to(intrinsics.volatile_load(&h), same) }
	case .REPLACEN_CALL:
		fn := godot.builtin_method(.STRING, "replacen", 1340436205)
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&the_upper, &a}
			r: godot.String
			fn(intrinsics.volatile_load(&h), &args[0], &r, 2)
			sum += engine_take(.STRING, &r)
		}
	case .REPLACEN:
		for _ in 0 ..< n {
			r := String.replacen(intrinsics.volatile_load(&h), the_upper, a)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .SUBSTR_CALL:
		fn := godot.builtin_method(.STRING, "substr", 787537301)
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&slice_from, &slice_len}
			r: godot.String
			fn(intrinsics.volatile_load(&h), &args[0], &r, 2)
			sum += engine_take(.STRING, &r)
		}
	case .SUBSTR:
		for _ in 0 ..< n {
			r := String.substr(intrinsics.volatile_load(&h), slice_from, slice_len)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .LEFT_CALL, .RIGHT_CALL:
		count := &left_len if kind == .LEFT_CALL else &right_len
		fn := godot.builtin_method(.STRING, "left" if kind == .LEFT_CALL else "right", 2162347432)
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{count}
			r: godot.String
			fn(intrinsics.volatile_load(&h), &args[0], &r, 1)
			sum += engine_take(.STRING, &r)
		}
	case .LEFT:
		for _ in 0 ..< n {
			r := String.left(intrinsics.volatile_load(&h), left_len)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .RIGHT:
		for _ in 0 ..< n {
			r := String.right(intrinsics.volatile_load(&h), right_len)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .TO_UPPER_CALL, .TO_LOWER_CALL:
		fn := godot.builtin_method(.STRING, "to_upper" if kind == .TO_UPPER_CALL else "to_lower", 3942272618)
		for _ in 0 ..< n {
			r: godot.String
			fn(intrinsics.volatile_load(&h), nil, &r, 0)
			sum += engine_take(.STRING, &r)
		}
	case .TO_UPPER:
		for _ in 0 ..< n {
			r := String.to_upper(intrinsics.volatile_load(&h))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .TO_LOWER:
		for _ in 0 ..< n {
			r := String.to_lower(intrinsics.volatile_load(&h))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .GET_SLICE_CALL:
		fn := godot.builtin_method(.STRING, "get_slice", 3535100402)
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&space, &part}
			r: godot.String
			fn(intrinsics.volatile_load(&h), &args[0], &r, 2)
			sum += engine_take(.STRING, &r)
		}
	case .GET_SLICE:
		for _ in 0 ..< n {
			r := String.get_slice(intrinsics.volatile_load(&h), space, part)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .TRIM_PREFIX_CALL, .TRIM_SUFFIX_CALL:
		other := &head if kind == .TRIM_PREFIX_CALL else &tail
		fn := godot.builtin_method(.STRING, "trim_prefix" if kind == .TRIM_PREFIX_CALL else "trim_suffix", 3134094431)
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{other}
			r: godot.String
			fn(intrinsics.volatile_load(&h), &args[0], &r, 1)
			sum += engine_take(.STRING, &r)
		}
	case .TRIM_PREFIX:
		for _ in 0 ..< n {
			r := String.trim_prefix(intrinsics.volatile_load(&h), head)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .TRIM_SUFFIX:
		for _ in 0 ..< n {
			r := String.trim_suffix(intrinsics.volatile_load(&h), tail)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .STRIP_EDGES_CALL:
		fn := godot.builtin_method(.STRING, "strip_edges", 907855311)
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&both, &both}
			r: godot.String
			fn(intrinsics.volatile_load(&p), &args[0], &r, 2)
			sum += engine_take(.STRING, &r)
		}
	case .STRIP_EDGES:
		for _ in 0 ..< n {
			r := String.strip_edges(intrinsics.volatile_load(&p), both, both)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .LSTRIP_CALL, .RSTRIP_CALL:
		set := &the_set if kind == .LSTRIP_CALL else &dog_set
		fn := godot.builtin_method(.STRING, "lstrip" if kind == .LSTRIP_CALL else "rstrip", 3134094431)
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{set}
			r: godot.String
			fn(intrinsics.volatile_load(&h), &args[0], &r, 1)
			sum += engine_take(.STRING, &r)
		}
	case .LSTRIP:
		for _ in 0 ..< n {
			r := String.lstrip(intrinsics.volatile_load(&h), the_set)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .RSTRIP:
		for _ in 0 ..< n {
			r := String.rstrip(intrinsics.volatile_load(&h), dog_set)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .CAPITALIZE_CALL, .CAMEL_CALL, .PASCAL_CALL, .SNAKE_CALL, .KEBAB_CALL:
		name: cstring
		#partial switch kind {
		case .CAPITALIZE_CALL: name = "capitalize"
		case .CAMEL_CALL: name = "to_camel_case"
		case .PASCAL_CALL: name = "to_pascal_case"
		case .SNAKE_CALL: name = "to_snake_case"
		case .KEBAB_CALL: name = "to_kebab_case"
		}
		fn := godot.builtin_method(.STRING, name, 3942272618)
		for _ in 0 ..< n {
			r: godot.String
			fn(intrinsics.volatile_load(&h), nil, &r, 0)
			sum += engine_take(.STRING, &r)
		}
	case .CAPITALIZE:
		for _ in 0 ..< n {
			r := String.capitalize(intrinsics.volatile_load(&h))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .CAMEL:
		for _ in 0 ..< n {
			r := String.to_camel_case(intrinsics.volatile_load(&h))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .PASCAL:
		for _ in 0 ..< n {
			r := String.to_pascal_case(intrinsics.volatile_load(&h))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .SNAKE:
		for _ in 0 ..< n {
			r := String.to_snake_case(intrinsics.volatile_load(&h))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .KEBAB:
		for _ in 0 ..< n {
			r := String.to_kebab_case(intrinsics.volatile_load(&h))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .NATURAL_CALL, .NATURALN_CALL, .FILECMP_CALL, .FILECMPN_CALL:
		name: cstring
		#partial switch kind {
		case .NATURAL_CALL: name = "naturalcasecmp_to"
		case .NATURALN_CALL: name = "naturalnocasecmp_to"
		case .FILECMP_CALL: name = "filecasecmp_to"
		case .FILECMPN_CALL: name = "filenocasecmp_to"
		}
		fn := godot.builtin_method(.STRING, name, 2920860731)
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&numbered_to}
			r: i64
			fn(intrinsics.volatile_load(&nu), &args[0], &r, 1)
			sum += r
		}
	case .NATURAL:
		for _ in 0 ..< n { sum += String.naturalcasecmp_to(intrinsics.volatile_load(&nu), numbered_to) }
	case .NATURALN:
		for _ in 0 ..< n { sum += String.naturalnocasecmp_to(intrinsics.volatile_load(&nu), numbered_to) }
	case .FILECMP:
		for _ in 0 ..< n { sum += String.filecasecmp_to(intrinsics.volatile_load(&nu), numbered_to) }
	case .FILECMPN:
		for _ in 0 ..< n { sum += String.filenocasecmp_to(intrinsics.volatile_load(&nu), numbered_to) }
	case .SIMPLIFY_CALL, .SIMPLIFY_SAME_CALL:
		fn := godot.builtin_method(.STRING, "simplify_path", 3942272618)
		src := dt if kind == .SIMPLIFY_CALL else sc
		for _ in 0 ..< n {
			r: godot.String
			fn(intrinsics.volatile_load(&src), nil, &r, 0)
			sum += engine_take(.STRING, &r)
		}
	case .SIMPLIFY, .SIMPLIFY_SAME:
		src := dt if kind == .SIMPLIFY else sc
		for _ in 0 ..< n {
			r := String.simplify_path(intrinsics.volatile_load(&src))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .PATH_JOIN_CALL:
		fn := godot.builtin_method(.STRING, "path_join", 3134094431)
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&leaf}
			r: godot.String
			fn(intrinsics.volatile_load(&d), &args[0], &r, 1)
			sum += engine_take(.STRING, &r)
		}
	case .PATH_JOIN:
		for _ in 0 ..< n {
			r := String.path_join(intrinsics.volatile_load(&d), leaf)
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .REPEAT_CALL, .REVERSE_CALL, .INSERT_CALL, .ERASE_CALL, .REPLACE_CHAR_CALL, .REMOVE_CHAR_CALL, .REPLACE_CHARS_CALL,
	     .REMOVE_CHARS_CALL, .REMOVE_CHARS_LONG_CALL, .REMOVE_CHAR_LONG_CALL:
		x, y: i64 = 6, 7
		args := [2]gde.ConstTypePtr{&x, &y}
		name: cstring
		hash: i64
		argc: i32
		#partial switch kind {
		case .REPEAT_CALL: name, hash, argc, x = "repeat", 2162347432, 1, 4
		case .REVERSE_CALL: name, hash, argc = "reverse", 3942272618, 0
		case .INSERT_CALL:
			name, hash, argc = "insert", 248737229, 2
			args[1] = &leaf
		case .ERASE_CALL: name, hash, argc = "erase", 787537301, 2
		case .REPLACE_CHAR_CALL: name, hash, argc, x, y = "replace_char", 787537301, 2, '/', '\\'
		case .REMOVE_CHAR_CALL, .REMOVE_CHAR_LONG_CALL: name, hash, argc, x = "remove_char", 2162347432, 1, '/'
		case .REPLACE_CHARS_CALL:
			name, hash, argc, y = "replace_chars", 3535100402, 2, '-'
			args[0] = &keys
		case .REMOVE_CHARS_CALL, .REMOVE_CHARS_LONG_CALL:
			name, hash, argc = "remove_chars", 3134094431, 1
			args[0] = &keys
		}
		fn := godot.builtin_method(.STRING, name, hash)
		text := &long if kind == .REMOVE_CHARS_LONG_CALL || kind == .REMOVE_CHAR_LONG_CALL else sc
		for _ in 0 ..< n {
			r: godot.String
			fn(intrinsics.volatile_load(&text), &args[0], &r, argc)
			sum += engine_take(.STRING, &r)
		}
	case .REPEAT, .REVERSE, .INSERT, .ERASE, .REPLACE_CHAR, .REMOVE_CHAR, .REPLACE_CHARS, .REMOVE_CHARS, .REMOVE_CHARS_LONG,
	     .REMOVE_CHAR_LONG:
		text := &long if kind == .REMOVE_CHARS_LONG || kind == .REMOVE_CHAR_LONG else sc
		for _ in 0 ..< n {
			s := intrinsics.volatile_load(&text)
			r: godot.String
			#partial switch kind {
			case .REPEAT: r = String.repeat(s, 4)
			case .REVERSE: r = String.reverse(s)
			case .INSERT: r = String.insert(s, 6, leaf)
			case .ERASE: r = String.erase(s, 6, 7)
			case .REPLACE_CHAR: r = String.replace_char(s, '/', '\\')
			case .REMOVE_CHAR, .REMOVE_CHAR_LONG: r = String.remove_char(s, '/')
			case .REPLACE_CHARS: r = String.replace_chars(s, keys, '-')
			case .REMOVE_CHARS, .REMOVE_CHARS_LONG: r = String.remove_chars(s, keys)
			}
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .INDENT_CALL, .DEDENT_CALL, .STRIP_ESCAPES_CALL, .GET_SLICEC_CALL, .INDENT_LONG_CALL, .DEDENT_LONG_CALL,
	     .STRIP_ESCAPES_LONG_CALL:
		x, y: i64 = '/', 3
		args := [2]gde.ConstTypePtr{&x, &y}
		name: cstring = "get_slicec"
		hash: i64 = 787537301
		argc: i32 = 2
		text := sc
		#partial switch kind {
		case .INDENT_CALL, .INDENT_LONG_CALL: name, hash, argc, args[0] = "indent", 3134094431, 1, &tab
		case .DEDENT_CALL, .DEDENT_LONG_CALL: name, hash, argc = "dedent", 3942272618, 0
		case .STRIP_ESCAPES_CALL, .STRIP_ESCAPES_LONG_CALL: name, hash, argc = "strip_escapes", 3942272618, 0
		}
		#partial switch kind {
		case .INDENT_CALL, .DEDENT_CALL, .STRIP_ESCAPES_CALL: text = &code
		case .INDENT_LONG_CALL, .DEDENT_LONG_CALL, .STRIP_ESCAPES_LONG_CALL: text = &code_long
		}
		fn := godot.builtin_method(.STRING, name, hash)
		for _ in 0 ..< n {
			r: godot.String
			fn(intrinsics.volatile_load(&text), &args[0], &r, argc)
			sum += engine_take(.STRING, &r)
		}
	case .INDENT, .DEDENT, .STRIP_ESCAPES, .GET_SLICEC, .INDENT_LONG, .DEDENT_LONG, .STRIP_ESCAPES_LONG:
		text := sc
		#partial switch kind {
		case .INDENT, .DEDENT, .STRIP_ESCAPES: text = &code
		case .INDENT_LONG, .DEDENT_LONG, .STRIP_ESCAPES_LONG: text = &code_long
		}
		for _ in 0 ..< n {
			s := intrinsics.volatile_load(&text)
			r: godot.String
			#partial switch kind {
			case .INDENT, .INDENT_LONG: r = String.indent(s, tab)
			case .DEDENT, .DEDENT_LONG: r = String.dedent(s)
			case .STRIP_ESCAPES, .STRIP_ESCAPES_LONG: r = String.strip_escapes(s)
			case .GET_SLICEC: r = String.get_slicec(s, '/', 3)
			}
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .BIGRAMS_CALL:
		fn := godot.builtin_method(.STRING, "bigrams", 747180633)
		text := &leaf
		for _ in 0 ..< n {
			r: godot.PackedStringArray
			fn(intrinsics.volatile_load(&text), nil, &r, 0)
			engine_free(.PACKED_STRING_ARRAY, &r)
		}
	case .BIGRAMS:
		text := &leaf
		for _ in 0 ..< n {
			r := String.bigrams(intrinsics.volatile_load(&text))
			godot.destroy[.PACKED_STRING_ARRAY](&r)
		}
	case .SIMILARITY_CALL:
		fn := godot.builtin_method(.STRING, "similarity", 2697460964)
		text := sc
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&leaf}
			r: f64
			fn(intrinsics.volatile_load(&text), &args[0], &r, 1)
			sum += i64(r * 100)
		}
	case .SIMILARITY:
		text := sc
		for _ in 0 ..< n { sum += i64(String.similarity(intrinsics.volatile_load(&text), leaf) * 100) }
	case .VALIDATE_NODE_CALL, .VALIDATE_NODE, .VALIDATE_NODE_BAD_CALL, .VALIDATE_NODE_BAD, .VALIDATE_FILE_CALL, .VALIDATE_FILE:
		engine := engine_side(kind)
		source := "PlayerCharacter2D"
		name: cstring = "validate_node_name"
		#partial switch kind {
		case .VALIDATE_NODE_BAD_CALL, .VALIDATE_NODE_BAD: source = "Player.Body:1"
		case .VALIDATE_FILE_CALL, .VALIDATE_FILE: source, name = " my file: draft?.txt ", "validate_filename"
		}
		subject := String.of(source)
		defer godot.destroy[.STRING](&subject)
		text := &subject
		fn := godot.builtin_method(.STRING, name, 3942272618)
		for _ in 0 ..< n {
			s := intrinsics.volatile_load(&text)
			r: godot.String
			#partial switch kind {
			case .VALIDATE_NODE, .VALIDATE_NODE_BAD: r = String.validate_node_name(s)
			case .VALIDATE_FILE: r = String.validate_filename(s)
			case: fn(s, nil, &r, 0)
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .NUM_INT_CALL, .NUM_INT, .NUM_UINT_CALL, .NUM_UINT:
		engine := engine_side(kind)
		v, base, caps := i64(-1234567), i64(16), u8(0)
		args := [3]gde.ConstTypePtr{&v, &base, &caps}
		unsigned := kind == .NUM_UINT_CALL || kind == .NUM_UINT
		fn := godot.builtin_method(.STRING, "num_uint64" if unsigned else "num_int64", 2111271071)
		length_fn := godot.builtin_method(.STRING, "length", 3173160232)
		dtor := gde.variant_get_ptr_destructor(.STRING)
		for _ in 0 ..< n {
			r: godot.String
			#partial switch kind {
			case .NUM_INT: r = String.num_int64(intrinsics.volatile_load(&v), intrinsics.volatile_load(&base), false)
			case .NUM_UINT: r = String.num_uint64(intrinsics.volatile_load(&v), intrinsics.volatile_load(&base), false)
			case:
				fn(nil, &args[0], &r, 3)
				size: i64
				length_fn(&r, nil, &size, 0)
				sum += size
				dtor(&r)
				continue
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .NUM_CALL, .NUM:
		v, places := -123.456, i64(-1)
		args := [2]gde.ConstTypePtr{&v, &places}
		fn := godot.builtin_method(.STRING, "num", 1555901022)
		length_fn := godot.builtin_method(.STRING, "length", 3173160232)
		dtor := gde.variant_get_ptr_destructor(.STRING)
		for _ in 0 ..< n {
			r: godot.String
			if kind == .NUM {
				r = String.num(intrinsics.volatile_load(&v), intrinsics.volatile_load(&places))
				sum += String.stored_length(&r)
				godot.destroy[.STRING](&r)
			} else {
				fn(nil, &args[0], &r, 2)
				size: i64
				length_fn(&r, nil, &size, 0)
				sum += size
				dtor(&r)
			}
		}
	case .C_ESCAPE_CALL, .C_ESCAPE, .JSON_ESCAPE_CALL, .JSON_ESCAPE, .XML_ESCAPE_CALL, .XML_ESCAPE, .C_UNESCAPE_CALL,
	     .C_UNESCAPE, .XML_UNESCAPE_CALL, .XML_UNESCAPE, .URI_ENCODE_CALL, .URI_ENCODE, .URI_DECODE_CALL, .URI_DECODE,
	     .URI_FILE_DECODE_CALL, .URI_FILE_DECODE:
		engine := engine_side(kind)
		source := "a line\twith \"quotes\" and a \\ in it\n"
		name: cstring = "c_escape"
		#partial switch kind {
		case .JSON_ESCAPE_CALL, .JSON_ESCAPE: name = "json_escape"
		case .XML_ESCAPE_CALL, .XML_ESCAPE: source, name = "<a href=\"x\">Tom & Jerry's</a>", "xml_escape"
		case .C_UNESCAPE_CALL, .C_UNESCAPE: source, name = "a line\\twith \\\"quotes\\\" and a \\\\ in it\\n", "c_unescape"
		case .XML_UNESCAPE_CALL, .XML_UNESCAPE:
			source, name = "&lt;a href=&quot;x&quot;&gt;Tom &amp; Jerry&#39;s&lt;/a&gt;", "xml_unescape"
		case .URI_ENCODE_CALL, .URI_ENCODE: source, name = "a file name (1) \u00e9.txt", "uri_encode"
		case .URI_DECODE_CALL, .URI_DECODE: source, name = "a%20file%20name%20%281%29%20%C3%A9.txt", "uri_decode"
		case .URI_FILE_DECODE_CALL, .URI_FILE_DECODE:
			source, name = "a%20file%20name%20%281%29%20%C3%A9.txt", "uri_file_decode"
		}
		subject := String.of(source)
		defer godot.destroy[.STRING](&subject)
		text := &subject
		quotes := u8(1)
		args := [1]gde.ConstTypePtr{&quotes}
		fn: gde.PtrBuiltInMethod
		argc := i32(0)
		if kind == .XML_ESCAPE_CALL || kind == .XML_ESCAPE {
			fn, argc = godot.builtin_method(.STRING, name, 3429816538), 1
		} else {
			fn = godot.builtin_method(.STRING, name, 3942272618)
		}
		for _ in 0 ..< n {
			s := intrinsics.volatile_load(&text)
			r: godot.String
			#partial switch kind {
			case .C_ESCAPE: r = String.c_escape(s)
			case .JSON_ESCAPE: r = String.json_escape(s)
			case .XML_ESCAPE: r = String.xml_escape(s, true)
			case .C_UNESCAPE: r = String.c_unescape(s)
			case .XML_UNESCAPE: r = String.xml_unescape(s)
			case .URI_ENCODE: r = String.uri_encode(s)
			case .URI_DECODE: r = String.uri_decode(s)
			case .URI_FILE_DECODE: r = String.uri_file_decode(s)
			case: fn(s, &args[0], &r, argc)
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .HEX_DECODE_CALL, .HEX_DECODE, .ASCII_BUFFER_CALL, .ASCII_BUFFER, .UTF8_BUFFER_CALL, .UTF8_BUFFER, .UTF16_BUFFER_CALL,
	     .UTF16_BUFFER, .UTF32_BUFFER_CALL, .UTF32_BUFFER, .WCHAR_BUFFER_CALL, .WCHAR_BUFFER, .MD5_BUFFER_CALL, .MD5_BUFFER,
	     .SHA1_BUFFER_CALL, .SHA1_BUFFER, .SHA256_BUFFER_CALL, .SHA256_BUFFER:
		engine := engine_side(kind)
		source := "a line of text, na\u00efve \u65e5\u672c"
		name: cstring = "to_utf8_buffer"
		#partial switch kind {
		case .HEX_DECODE_CALL, .HEX_DECODE: source, name = "00112233445566778899aAbB", "hex_decode"
		case .ASCII_BUFFER_CALL, .ASCII_BUFFER: source, name = "a line of text, as ASCII", "to_ascii_buffer"
		case .UTF16_BUFFER_CALL, .UTF16_BUFFER: name = "to_utf16_buffer"
		case .UTF32_BUFFER_CALL, .UTF32_BUFFER: name = "to_utf32_buffer"
		case .WCHAR_BUFFER_CALL, .WCHAR_BUFFER: name = "to_wchar_buffer"
		case .MD5_BUFFER_CALL, .MD5_BUFFER: name = "md5_buffer"
		case .SHA1_BUFFER_CALL, .SHA1_BUFFER: name = "sha1_buffer"
		case .SHA256_BUFFER_CALL, .SHA256_BUFFER: name = "sha256_buffer"
		}
		subject := String.of(source)
		defer godot.destroy[.STRING](&subject)
		text := &subject
		fn := godot.builtin_method(.STRING, name, 247621236)
		for _ in 0 ..< n {
			s := intrinsics.volatile_load(&text)
			r: godot.PackedByteArray
			#partial switch kind {
			case .HEX_DECODE: r = String.hex_decode(s)
			case .ASCII_BUFFER: r = String.to_ascii_buffer(s)
			case .UTF8_BUFFER: r = String.to_utf8_buffer(s)
			case .UTF16_BUFFER: r = String.to_utf16_buffer(s)
			case .UTF32_BUFFER: r = String.to_utf32_buffer(s)
			case .WCHAR_BUFFER: r = String.to_wchar_buffer(s)
			case .MD5_BUFFER: r = String.md5_buffer(s)
			case .SHA1_BUFFER: r = String.sha1_buffer(s)
			case .SHA256_BUFFER: r = String.sha256_buffer(s)
			case: fn(s, nil, &r, 0)
			}
			if engine { sum += engine_take(.PACKED_BYTE_ARRAY, &r) } else { sum += godot.packed_stored_size(&r); godot.destroy[.PACKED_BYTE_ARRAY](&r) }
		}
	case .HUMANIZE_BYTES_CALL, .HUMANIZE_BYTES, .HUMANIZE_KIB_CALL, .HUMANIZE_KIB:
		engine := engine_side(kind)
		size: i64 = 100 if kind == .HUMANIZE_BYTES_CALL || kind == .HUMANIZE_BYTES else 1536
		fn := godot.builtin_method(.STRING, "humanize_size", 897497541)
		for _ in 0 ..< n {
			a := intrinsics.volatile_load(&size)
			r: godot.String
			if kind == .HUMANIZE_BYTES || kind == .HUMANIZE_KIB {
				r = String.humanize_size(a)
			} else {
				args := [1]gde.ConstTypePtr{&a}
				fn(nil, &args[0], &r, 1)
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .FORMAT_CALL, .FORMAT, .FORMAT_DICT_CALL, .FORMAT_DICT:
		engine := engine_side(kind)
		by_name := kind == .FORMAT_DICT_CALL || kind == .FORMAT_DICT
		subject := String.of("{name} is level {level}" if by_name else "{0} is level {1}")
		defer godot.destroy[.STRING](&subject)
		name, level, key_name, key_level := godot.variant("Godette"), godot.variant(i64(7)), godot.variant("name"), godot.variant("level")
		defer for &v in ([]godot.Variant{name, key_name, key_level}) { gde.variant_destroy(&v) }
		values: godot.Variant
		if by_name {
			d := Dictionary.new()
			Dictionary.set(&d, key_name, name)
			Dictionary.set(&d, key_level, level)
			values = godot.variant(d)
			godot.destroy[.DICTIONARY](&d)
		} else {
			a := Array.new()
			Array.append(&a, name)
			Array.append(&a, level)
			values = godot.variant(a)
			godot.destroy[.ARRAY](&a)
		}
		defer gde.variant_destroy(&values)
		placeholder := String.of("{_}")
		defer godot.destroy[.STRING](&placeholder)
		text := &subject
		fn := godot.builtin_method(.STRING, "format", 3212199029)
		for _ in 0 ..< n {
			s := intrinsics.volatile_load(&text)
			r: godot.String
			if kind == .FORMAT || kind == .FORMAT_DICT {
				r = String.format(s, values, placeholder)
			} else {
				args := [2]gde.ConstTypePtr{&values, &placeholder}
				fn(s, &args[0], &r, 2)
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .MULTIBYTE_CALL, .MULTIBYTE, .MULTIBYTE_TEXT_CALL, .MULTIBYTE_TEXT:
		engine := engine_side(kind)
		subject := String.of("café crème, s'il vous plaît")
		defer godot.destroy[.STRING](&subject)
		encoding := String.of("CP1252")
		defer godot.destroy[.STRING](&encoding)
		bytes := String.to_multibyte_char_buffer(&subject, encoding)
		defer godot.destroy[.PACKED_BYTE_ARRAY](&bytes)
		text, data := &subject, &bytes
		buffer_fn := godot.builtin_method(.STRING, "to_multibyte_char_buffer", 3055765187)
		text_fn := godot.builtin_method(.PACKED_BYTE_ARRAY, "get_string_from_multibyte_char", 3134094431)
		args := [1]gde.ConstTypePtr{&encoding}
		for _ in 0 ..< n {
			if kind == .MULTIBYTE || kind == .MULTIBYTE_CALL {
				s := intrinsics.volatile_load(&text)
				r: godot.PackedByteArray
				if kind == .MULTIBYTE { r = String.to_multibyte_char_buffer(s, encoding) } else { buffer_fn(s, &args[0], &r, 1) }
				if engine { sum += engine_take(.PACKED_BYTE_ARRAY, &r) } else { sum += i64(len(godot.packed_read(&r))); godot.destroy[.PACKED_BYTE_ARRAY](&r) }
			} else {
				b := intrinsics.volatile_load(&data)
				r: godot.String
				if kind == .MULTIBYTE_TEXT { r = PackedByteArray.get_string_from_multibyte_char(b, encoding) } else { text_fn(b, &args[0], &r, 1) }
				if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
			}
		}
	case .PATH_SLICE_CALL, .PATH_SLICE, .PROPERTY_PATH_CALL, .PROPERTY_PATH, .PROPERTY_PATHS_CALL, .PROPERTY_PATHS:
		engine := engine_side(kind)
		text := "/root/Main/Sprite:position:x"
		#partial switch kind {
		case .PROPERTY_PATH_CALL, .PROPERTY_PATH: text = "Sprite:position"
		case .PROPERTY_PATHS_CALL, .PROPERTY_PATHS: text = "Main/Sprite:position"
		}
		subject := godot.path_of(text)
		defer godot.destroy[.NODE_PATH](&subject)
		path := &subject
		slice_fn := godot.builtin_method(.NODE_PATH, "slice", 421628484)
		property_fn := godot.builtin_method(.NODE_PATH, "get_as_property_path", 1598598043)
		begin, end: i64 = 1, 4
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&path)
			r: godot.NodePath
			#partial switch kind {
			case .PATH_SLICE: r = NodePath.slice(p, begin, end)
			case .PROPERTY_PATH, .PROPERTY_PATHS: r = NodePath.get_as_property_path(p)
			case .PATH_SLICE_CALL:
				args := [2]gde.ConstTypePtr{&begin, &end}
				slice_fn(p, &args[0], &r, 2)
			case: property_fn(p, nil, &r, 0)
			}
			if engine { sum += engine_take(.NODE_PATH, &r) } else { sum += NodePath.get_subname_count(&r); godot.destroy[.NODE_PATH](&r) }
		}
	case .PATH_TEXT_CALL, .PATH_TEXT:
		engine := engine_side(kind)
		subject := godot.path_of("/root/Main/Sprite:position:x")
		defer godot.destroy[.NODE_PATH](&subject)
		path := &subject
		ctor := gde.variant_get_ptr_constructor(.STRING, 3)
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&path)
			r: godot.String
			if kind == .PATH_TEXT {
				r = godot.string_new_from_node_path(p^)
			} else {
				args := [1]gde.ConstTypePtr{p}
				ctor(&r, &args[0])
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .PATH_PARSE_CALL, .PATH_PARSE:
		engine := engine_side(kind)
		subject := String.of("/root/Main/Sprite:position:x")
		defer godot.destroy[.STRING](&subject)
		text := &subject
		ctor := gde.variant_get_ptr_constructor(.NODE_PATH, 2)
		for _ in 0 ..< n {
			t := intrinsics.volatile_load(&text)
			r: godot.NodePath
			if kind == .PATH_PARSE {
				r = godot.node_path_new_from_string(t^)
			} else {
				args := [1]gde.ConstTypePtr{t}
				ctor(&r, &args[0])
			}
			if engine { sum += engine_take(.NODE_PATH, &r) } else { sum += NodePath.get_subname_count(&r); godot.destroy[.NODE_PATH](&r) }
		}
	case .PACKED_FROM_ARRAY_CALL, .PACKED_FROM_ARRAY:
		subject := Array.new()
		defer godot.destroy[.ARRAY](&subject)
		for k in 0 ..< i64(16) { Array.push_back(&subject, godot.variant(k)) }
		arr := &subject
		ctor := gde.variant_get_ptr_constructor(.PACKED_INT64_ARRAY, 2)
		dtor := gde.variant_get_ptr_destructor(.PACKED_INT64_ARRAY)
		for _ in 0 ..< n {
			a := intrinsics.volatile_load(&arr)
			r: godot.PackedInt64Array
			if kind == .PACKED_FROM_ARRAY {
				r = godot.packed_int64_array_new_from_array(a^)
				sum += i64(uintptr(([^]rawptr)(&r)[1]) & 1)
				PackedInt64Array.destroy(&r)
			} else {
				args := [1]gde.ConstTypePtr{a}
				ctor(&r, &args[0])
				sum += i64(uintptr(([^]rawptr)(&r)[1]) & 1)
				dtor(&r)
			}
		}
	case .ARRAY_COPY_CALL, .ARRAY_COPY:
		subject := Array.new()
		defer godot.destroy[.ARRAY](&subject)
		for k in 0 ..< i64(16) { Array.push_back(&subject, godot.variant(k)) }
		arr := &subject
		ctor := gde.variant_get_ptr_constructor(.ARRAY, 1)
		dtor := gde.variant_get_ptr_destructor(.ARRAY)
		for _ in 0 ..< n {
			a := intrinsics.volatile_load(&arr)
			r: godot.Array
			if kind == .ARRAY_COPY {
				r = godot.array_new_from_array(a^)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				Array.destroy(&r)
			} else {
				args := [1]gde.ConstTypePtr{a}
				ctor(&r, &args[0])
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				dtor(&r)
			}
		}
	case .DICT_COPY_CALL, .DICT_COPY:
		subject := Dictionary.new()
		defer Dictionary.destroy(&subject)
		for i in 0 ..< 16 { Dictionary.set(&subject, godot.variant(i64(i)), godot.variant(i64(i))) }
		dict := &subject
		ctor := gde.variant_get_ptr_constructor(.DICTIONARY, 1)
		dtor := gde.variant_get_ptr_destructor(.DICTIONARY)
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&dict)
			r: godot.Dictionary
			if kind == .DICT_COPY {
				r = godot.dictionary_new_from_dictionary(p^)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				Dictionary.destroy(&r)
			} else {
				args := [1]gde.ConstTypePtr{p}
				ctor(&r, &args[0])
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				dtor(&r)
			}
		}
	case .ARRAY_TYPED_CALL, .ARRAY_TYPED, .ARRAY_FLOATS_CALL, .ARRAY_FLOATS:
		subject := Array.new()
		defer Array.destroy(&subject)
		for i in 0 ..< 16 { Array.push_back(&subject, godot.variant(i64(i))) }
		arr := &subject
		no_class: godot.StringName
		no_script: godot.Variant
		floats := kind == .ARRAY_FLOATS_CALL || kind == .ARRAY_FLOATS
		type_ := i64(gde.VariantType.FLOAT if floats else gde.VariantType.INT)
		ctor := gde.variant_get_ptr_constructor(.ARRAY, 2)
		dtor := gde.variant_get_ptr_destructor(.ARRAY)
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&arr)
			r: godot.Array
			if kind == .ARRAY_TYPED || kind == .ARRAY_FLOATS {
				r = godot.array_new_from_array_int_string_name_variant(p^, type_, no_class, no_script)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				Array.destroy(&r)
			} else {
				args := [4]gde.ConstTypePtr{p, &type_, &no_class, &no_script}
				ctor(&r, &args[0])
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				dtor(&r)
			}
		}
	case .DICT_TYPED_CALL, .DICT_TYPED, .DICT_FLOATS_CALL, .DICT_FLOATS:
		subject := Dictionary.new()
		defer Dictionary.destroy(&subject)
		for i in 0 ..< 16 { Dictionary.set(&subject, godot.variant(i64(i)), godot.variant(i64(i))) }
		dict := &subject
		no_class: godot.StringName
		no_script: godot.Variant
		floats := kind == .DICT_FLOATS_CALL || kind == .DICT_FLOATS
		type_ := i64(gde.VariantType.FLOAT if floats else gde.VariantType.INT)
		ctor := gde.variant_get_ptr_constructor(.DICTIONARY, 2)
		dtor := gde.variant_get_ptr_destructor(.DICTIONARY)
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&dict)
			r: godot.Dictionary
			if kind == .DICT_TYPED || kind == .DICT_FLOATS {
				r = godot.dictionary_new_from_dictionary_int_string_name_variant_int_string_name_variant(p^, type_, no_class, no_script, type_, no_class, no_script)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				Dictionary.destroy(&r)
			} else {
				args := [7]gde.ConstTypePtr{p, &type_, &no_class, &no_script, &type_, &no_class, &no_script}
				ctor(&r, &args[0])
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				dtor(&r)
			}
		}
	case .ARRAY_CONVERT_CALL, .ARRAY_CONVERT:
		engine := engine_side(kind)
		subject := Array.new()
		defer Array.destroy(&subject)
		for i in 0 ..< 16 { Array.push_back(&subject, godot.variant(i64(i))) }
		no_class: godot.StringName
		no_script: godot.Variant
		r := godot.array_new_from_array_int_string_name_variant(subject, i64(gde.VariantType.FLOAT), no_class, no_script)
		defer Array.destroy(&r)
		p := &r
		assign := godot.builtin_method(.ARRAY, "assign", 2307260970)
		for _ in 0 ..< n {
			if kind == .ARRAY_CONVERT {
				Array.assign(intrinsics.volatile_load(&p), subject)
			} else {
				args := [1]gde.ConstTypePtr{&subject}
				assign(intrinsics.volatile_load(&p), &args[0], nil, 1)
			}
			sum += engine_size(.ARRAY, p) if engine else Array.size(p)
		}
	case .DICT_CONVERT_CALL, .DICT_CONVERT:
		engine := engine_side(kind)
		subject := Dictionary.new()
		defer Dictionary.destroy(&subject)
		for i in 0 ..< 16 { Dictionary.set(&subject, godot.variant(i64(i)), godot.variant(i64(i))) }
		no_class: godot.StringName
		no_script: godot.Variant
		float_ := i64(gde.VariantType.FLOAT)
		r := godot.dictionary_new_from_dictionary_int_string_name_variant_int_string_name_variant(subject, float_, no_class, no_script, float_, no_class, no_script)
		defer Dictionary.destroy(&r)
		p := &r
		assign := godot.builtin_method(.DICTIONARY, "assign", 3642266950)
		for _ in 0 ..< n {
			if kind == .DICT_CONVERT {
				Dictionary.assign(intrinsics.volatile_load(&p), subject)
			} else {
				args := [1]gde.ConstTypePtr{&subject}
				assign(intrinsics.volatile_load(&p), &args[0], nil, 1)
			}
			sum += engine_size(.DICTIONARY, p) if engine else Dictionary.size(p)
		}
	case .ARRAY_OBJECTS_CALL, .ARRAY_OBJECTS:
		engine := engine_side(kind)
		subject := Array.new()
		defer Array.destroy(&subject)
		for _ in 0 ..< 16 {
			o := godot.construct(godot.RefCounted)
			v := godot.variant(o)
			Array.push_back(&subject, v)
			gde.variant_destroy(&v)
			godot.release(o)
		}
		class := godot.name_of("RefCounted")
		defer godot.destroy[.STRING_NAME](&class)
		no_script: godot.Variant
		r := Array.new()
		defer Array.destroy(&r)
		gde.array_set_typed(&r, .OBJECT, &class, &no_script)
		p := &r
		assign := godot.builtin_method(.ARRAY, "assign", 2307260970)
		for _ in 0 ..< n {
			if kind == .ARRAY_OBJECTS {
				Array.assign(intrinsics.volatile_load(&p), subject)
			} else {
				args := [1]gde.ConstTypePtr{&subject}
				assign(intrinsics.volatile_load(&p), &args[0], nil, 1)
			}
			sum += engine_size(.ARRAY, p) if engine else Array.size(p)
		}
	case .DICT_OBJECTS_CALL, .DICT_OBJECTS:
		engine := engine_side(kind)
		subject := Dictionary.new()
		defer Dictionary.destroy(&subject)
		for _ in 0 ..< 16 {
			o := godot.construct(godot.RefCounted)
			v := godot.variant(o)
			Dictionary.set(&subject, v, v)
			gde.variant_destroy(&v)
			godot.release(o)
		}
		class := godot.name_of("RefCounted")
		defer godot.destroy[.STRING_NAME](&class)
		no_script: godot.Variant
		object_ := i64(gde.VariantType.OBJECT)
		empty := Dictionary.new()
		defer Dictionary.destroy(&empty)
		r := godot.dictionary_new_from_dictionary_int_string_name_variant_int_string_name_variant(empty, object_, class, no_script, object_, class, no_script)
		defer Dictionary.destroy(&r)
		p := &r
		assign := godot.builtin_method(.DICTIONARY, "assign", 3642266950)
		for _ in 0 ..< n {
			if kind == .DICT_OBJECTS {
				Dictionary.assign(intrinsics.volatile_load(&p), subject)
			} else {
				args := [1]gde.ConstTypePtr{&subject}
				assign(intrinsics.volatile_load(&p), &args[0], nil, 1)
			}
			sum += engine_size(.DICTIONARY, p) if engine else Dictionary.size(p)
		}
	case .DICT_EMPTY_CALL, .DICT_EMPTY:
		ctor := gde.variant_get_ptr_constructor(.DICTIONARY, 0)
		dtor := gde.variant_get_ptr_destructor(.DICTIONARY)
		for _ in 0 ..< n {
			r: godot.Dictionary
			if kind == .DICT_EMPTY {
				r = Dictionary.new()
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				Dictionary.destroy(&r)
			} else {
				ctor(&r, nil)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				dtor(&r)
			}
		}
	case .DICT_NEW_CALL, .DICT_NEW:
		ctor := gde.variant_get_ptr_constructor(.DICTIONARY, 0)
		dtor := gde.variant_get_ptr_destructor(.DICTIONARY)
		set_fn := godot.builtin_method(.DICTIONARY, "set", 2175348267)
		size_fn := godot.builtin_method(.DICTIONARY, "size", 3173160232)
		for _ in 0 ..< n {
			r: godot.Dictionary
			if kind == .DICT_NEW {
				r = Dictionary.new()
				for i in 0 ..< 16 { Dictionary.set(&r, godot.variant(i64(i)), godot.variant(i64(i))) }
				sum += i64(Dictionary.size(&r))
				Dictionary.destroy(&r)
			} else {
				ctor(&r, nil)
				for i in 0 ..< 16 {
					k := engine_variant(i64(i))
					args := [2]gde.ConstTypePtr{&k, &k}
					stored: gde.Bool
					set_fn(&r, &args[0], &stored, 2)
				}
				size: i64
				size_fn(&r, nil, &size, 0)
				sum += size
				dtor(&r)
			}
		}
	case .ARRAY_NEW_CALL, .ARRAY_NEW:
		ctor := gde.variant_get_ptr_constructor(.ARRAY, 0)
		dtor := gde.variant_get_ptr_destructor(.ARRAY)
		for _ in 0 ..< n {
			r: godot.Array
			if kind == .ARRAY_NEW {
				r = Array.new()
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				Array.destroy(&r)
			} else {
				ctor(&r, nil)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				dtor(&r)
			}
		}
	case .ARRAY_FROM_PACKED_CALL, .ARRAY_FROM_PACKED:
		subject := PackedInt64Array.new()
		defer godot.destroy[.PACKED_INT64_ARRAY](&subject)
		PackedInt64Array.resize(&subject, 16)
		packed := &subject
		ctor := gde.variant_get_ptr_constructor(.ARRAY, 5)
		dtor := gde.variant_get_ptr_destructor(.ARRAY)
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&packed)
			r: godot.Array
			if kind == .ARRAY_FROM_PACKED {
				r = godot.array_new_from_packed_int64_array(p^)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				Array.destroy(&r)
			} else {
				args := [1]gde.ConstTypePtr{p}
				ctor(&r, &args[0])
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				dtor(&r)
			}
		}
	case .PACKED_COPY_CALL, .PACKED_COPY:
		subject := PackedInt64Array.new()
		defer godot.destroy[.PACKED_INT64_ARRAY](&subject)
		PackedInt64Array.resize(&subject, 16)
		packed := &subject
		ctor := gde.variant_get_ptr_constructor(.PACKED_INT64_ARRAY, 1)
		dtor := gde.variant_get_ptr_destructor(.PACKED_INT64_ARRAY)
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&packed)
			r: godot.PackedInt64Array
			if kind == .PACKED_COPY {
				r = godot.packed_int64_array_new_from_packed_int64_array(p^)
				sum += i64(uintptr(([^]rawptr)(&r)[1]) & 1)
				PackedInt64Array.destroy(&r)
			} else {
				args := [1]gde.ConstTypePtr{p}
				ctor(&r, &args[0])
				sum += i64(uintptr(([^]rawptr)(&r)[1]) & 1)
				dtor(&r)
			}
		}
	case .PATH_COPY_CALL, .PATH_COPY:
		subject := godot.path_of("/root/Main/Sprite:position:x")
		defer godot.destroy[.NODE_PATH](&subject)
		path := &subject
		ctor := gde.variant_get_ptr_constructor(.NODE_PATH, 1)
		dtor := gde.variant_get_ptr_destructor(.NODE_PATH)
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&path)
			r: godot.NodePath
			if kind == .PATH_COPY {
				r = godot.node_path_new_from_node_path(p^)
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				NodePath.destroy(&r)
			} else {
				args := [1]gde.ConstTypePtr{p}
				ctor(&r, &args[0])
				sum += i64(uintptr((^rawptr)(&r)^) & 1)
				dtor(&r)
			}
		}
	case .MD5_TEXT_CALL, .MD5_TEXT, .SHA1_TEXT_CALL, .SHA1_TEXT, .SHA256_TEXT_CALL, .SHA256_TEXT:
		engine := engine_side(kind)
		name: cstring = "md5_text"
		#partial switch kind {
		case .SHA1_TEXT_CALL, .SHA1_TEXT: name = "sha1_text"
		case .SHA256_TEXT_CALL, .SHA256_TEXT: name = "sha256_text"
		}
		subject := String.of("a line of text, na\u00efve \u65e5\u672c")
		defer godot.destroy[.STRING](&subject)
		text := &subject
		fn := godot.builtin_method(.STRING, name, 3942272618)
		for _ in 0 ..< n {
			s := intrinsics.volatile_load(&text)
			r: godot.String
			#partial switch kind {
			case .MD5_TEXT: r = String.md5_text(s)
			case .SHA1_TEXT: r = String.sha1_text(s)
			case .SHA256_TEXT: r = String.sha256_text(s)
			case: fn(s, nil, &r, 0)
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .BYTES_ASCII_CALL, .BYTES_ASCII, .BYTES_UTF8_CALL, .BYTES_UTF8, .BYTES_UTF16_CALL, .BYTES_UTF16, .BYTES_UTF32_CALL,
	     .BYTES_UTF32, .BYTES_WCHAR_CALL, .BYTES_WCHAR, .BYTES_HEX_CALL, .BYTES_HEX:
		engine := engine_side(kind)
		line := String.of("a line of text, na\u00efve \u65e5\u672c")
		defer godot.destroy[.STRING](&line)
		subject: godot.PackedByteArray
		name: cstring
		#partial switch kind {
		case .BYTES_ASCII_CALL, .BYTES_ASCII:
			plain := String.of("a line of text, as ASCII")
			subject, name = String.to_ascii_buffer(&plain), "get_string_from_ascii"
			godot.destroy[.STRING](&plain)
		case .BYTES_UTF8_CALL, .BYTES_UTF8: subject, name = String.to_utf8_buffer(&line), "get_string_from_utf8"
		case .BYTES_UTF16_CALL, .BYTES_UTF16: subject, name = String.to_utf16_buffer(&line), "get_string_from_utf16"
		case .BYTES_UTF32_CALL, .BYTES_UTF32: subject, name = String.to_utf32_buffer(&line), "get_string_from_utf32"
		case .BYTES_WCHAR_CALL, .BYTES_WCHAR: subject, name = String.to_wchar_buffer(&line), "get_string_from_wchar"
		case:
			digits := String.of("00112233445566778899aAbB")
			subject, name = String.hex_decode(&digits), "hex_encode"
			godot.destroy[.STRING](&digits)
		}
		defer godot.destroy[.PACKED_BYTE_ARRAY](&subject)
		bytes := &subject
		fn := godot.builtin_method(.PACKED_BYTE_ARRAY, name, 3942272618)
		for _ in 0 ..< n {
			a := intrinsics.volatile_load(&bytes)
			r: godot.String
			#partial switch kind {
			case .BYTES_ASCII: r = PackedByteArray.get_string_from_ascii(a)
			case .BYTES_UTF8: r = PackedByteArray.get_string_from_utf8(a)
			case .BYTES_UTF16: r = PackedByteArray.get_string_from_utf16(a)
			case .BYTES_UTF32: r = PackedByteArray.get_string_from_utf32(a)
			case .BYTES_WCHAR: r = PackedByteArray.get_string_from_wchar(a)
			case .BYTES_HEX: r = PackedByteArray.hex_encode(a)
			case: fn(a, nil, &r, 0)
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .NUM_SCI_CALL, .NUM_SCI:
		engine := engine_side(kind)
		v := -123.456
		args := [1]gde.ConstTypePtr{&v}
		fn := godot.builtin_method(.STRING, "num_scientific", 2710373411)
		for _ in 0 ..< n {
			r: godot.String
			if kind == .NUM_SCI {
				r = String.num_scientific(intrinsics.volatile_load(&v))
			} else {
				fn(nil, &args[0], &r, 1)
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .CHR_CALL, .CHR:
		engine := engine_side(kind)
		code := i64(0xE9)
		args := [1]gde.ConstTypePtr{&code}
		fn := godot.builtin_method(.STRING, "chr", 897497541)
		for _ in 0 ..< n {
			r: godot.String
			if kind == .CHR {
				r = String.chr(intrinsics.volatile_load(&code))
			} else {
				fn(nil, &args[0], &r, 1)
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .UNICODE_ID_CALL, .UNICODE_ID:
		subject := String.of("héllo_wörld2")
		defer godot.destroy[.STRING](&subject)
		text := &subject
		fn := godot.builtin_method(.STRING, "is_valid_unicode_identifier", 3918633141)
		for _ in 0 ..< n {
			if kind == .UNICODE_ID_CALL {
				r: u8
				fn(intrinsics.volatile_load(&text), nil, &r, 0)
				sum += i64(r)
			} else {
				sum += i64(String.is_valid_unicode_identifier(intrinsics.volatile_load(&text)))
			}
		}
	case .RSPLIT_CALL:
		allow_empty, maxsplit := u8(1), i64(0)
		fn := godot.builtin_method(.STRING, "rsplit", 1252735785)
		for _ in 0 ..< n {
			args := [3]gde.ConstTypePtr{&space, &allow_empty, &maxsplit}
			r: godot.PackedStringArray
			fn(intrinsics.volatile_load(&h), &args[0], &r, 3)
			sum += engine_take(.PACKED_STRING_ARRAY, &r)
		}
	case .RSPLIT:
		for _ in 0 ..< n {
			r := String.rsplit(intrinsics.volatile_load(&h), space, true, 0)
			sum += PackedStringArray.size(&r)
			godot.destroy[.PACKED_STRING_ARRAY](&r)
		}
	case .SPLIT_FLOATS_CALL, .SPLIT_FLOATS:
		engine := engine_side(kind)
		numbers, comma := String.of("1.5,2,3.25,-4e2,0.125"), String.of(",")
		defer godot.destroy[.STRING](&numbers)
		defer godot.destroy[.STRING](&comma)
		text := &numbers
		allow_empty := u8(1)
		fn := godot.builtin_method(.STRING, "split_floats", 2092079095)
		for _ in 0 ..< n {
			r: godot.PackedFloat64Array
			if kind == .SPLIT_FLOATS_CALL {
				args := [2]gde.ConstTypePtr{&comma, &allow_empty}
				fn(intrinsics.volatile_load(&text), &args[0], &r, 2)
			} else {
				r = String.split_floats(intrinsics.volatile_load(&text), comma, true)
			}
			if engine { sum += engine_take(.PACKED_FLOAT64_ARRAY, &r) } else { sum += PackedFloat64Array.size(&r); godot.destroy[.PACKED_FLOAT64_ARRAY](&r) }
		}
	case .JOIN_CALL, .JOIN:
		engine := engine_side(kind)
		words, between := String.split(h, space, true, 0), String.of(", ")
		defer godot.destroy[.PACKED_STRING_ARRAY](&words)
		defer godot.destroy[.STRING](&between)
		text := &between
		fn := godot.builtin_method(.STRING, "join", 3595973238)
		for _ in 0 ..< n {
			r: godot.String
			if kind == .JOIN_CALL {
				args := [1]gde.ConstTypePtr{&words}
				fn(intrinsics.volatile_load(&text), &args[0], &r, 1)
			} else {
				r = String.join(intrinsics.volatile_load(&text), words)
			}
			if engine { sum += engine_take(.STRING, &r) } else { sum += String.stored_length(&r); godot.destroy[.STRING](&r) }
		}
	case .LPAD_CALL, .RPAD_CALL, .PAD_ZEROS_CALL, .PAD_DECIMALS_CALL:
		x: i64 = 10
		args := [2]gde.ConstTypePtr{&x, &zero}
		name: cstring
		hash: i64 = 248737229
		argc: i32 = 2
		#partial switch kind {
		case .LPAD_CALL: name = "lpad"
		case .RPAD_CALL: name = "rpad"
		case .PAD_ZEROS_CALL: name, hash, argc, x = "pad_zeros", 2162347432, 1, 6
		case .PAD_DECIMALS_CALL: name, hash, argc, x = "pad_decimals", 2162347432, 1, 4
		}
		fn := godot.builtin_method(.STRING, name, hash)
		text := &number
		for _ in 0 ..< n {
			r: godot.String
			fn(intrinsics.volatile_load(&text), &args[0], &r, argc)
			sum += engine_take(.STRING, &r)
		}
	case .LPAD, .RPAD, .PAD_ZEROS, .PAD_DECIMALS:
		text := &number
		for _ in 0 ..< n {
			s := intrinsics.volatile_load(&text)
			r: godot.String
			#partial switch kind {
			case .LPAD: r = String.lpad(s, 10, zero)
			case .RPAD: r = String.rpad(s, 10, zero)
			case .PAD_ZEROS: r = String.pad_zeros(s, 6)
			case .PAD_DECIMALS: r = String.pad_decimals(s, 4)
			}
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .EXTENSION_CALL, .BASENAME_CALL, .FILE_CALL, .BASE_DIR_CALL:
		name: cstring
		#partial switch kind {
		case .EXTENSION_CALL: name = "get_extension"
		case .BASENAME_CALL: name = "get_basename"
		case .FILE_CALL: name = "get_file"
		case .BASE_DIR_CALL: name = "get_base_dir"
		}
		fn := godot.builtin_method(.STRING, name, 3942272618)
		for _ in 0 ..< n {
			r: godot.String
			fn(intrinsics.volatile_load(&sc), nil, &r, 0)
			sum += engine_take(.STRING, &r)
		}
	case .EXTENSION:
		for _ in 0 ..< n {
			r := String.get_extension(intrinsics.volatile_load(&sc))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .BASENAME:
		for _ in 0 ..< n {
			r := String.get_basename(intrinsics.volatile_load(&sc))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .FILE:
		for _ in 0 ..< n {
			r := String.get_file(intrinsics.volatile_load(&sc))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	case .BASE_DIR:
		for _ in 0 ..< n {
			r := String.get_base_dir(intrinsics.volatile_load(&sc))
			sum += String.stored_length(&r)
			godot.destroy[.STRING](&r)
		}
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += sum
	return ns
}

// The Quaternion methods `quaternion_ns` times, paired the same way as Vector_Op.
Quaternion_Op :: enum i64 {
	SLERP_CALL,     // the engine's Quaternion.slerp at weight 0.25
	SLERP,          // quaternion_slerp at weight 0.25
	CUBIC_CALL,     // the engine's Quaternion.spherical_cubic_interpolate at weight 0.25
	CUBIC,          // quaternion_spherical_cubic_interpolate at weight 0.25
	GET_EULER_CALL, // the engine's Quaternion.get_euler in YXZ order
	GET_EULER,      // quaternion_get_euler in YXZ order
	INVERSE_CALL,   // the engine's Quaternion.inverse
	INVERSE,        // quaternion_inverse
	LOG_CALL,       // the engine's Quaternion.log
	LOG,            // quaternion_log
	EXP_CALL,       // the engine's Quaternion.exp of that logarithm
	EXP,            // quaternion_exp of the same
	CUBIC_TIME_CALL, // the engine's Quaternion.spherical_cubic_interpolate_in_time at weight 0.25
	CUBIC_TIME,     // quaternion_spherical_cubic_interpolate_in_time at weight 0.25
}

// Nanoseconds per `kind` round on a unit quaternion reread through a volatile load each round, as
// in vector_ns.
quaternion_ns :: proc(self: ^Bench, kind: Quaternion_Op, n: i64) -> f64 {
	a := Quaternion.from_euler(godot.Vector3{0.3, -1.2, 2.0})
	b := Quaternion.from_euler(godot.Vector3{-0.7, 0.4, 1.1})
	pre := Quaternion.from_euler(godot.Vector3{0.1, -1.0, 2.4})
	post := Quaternion.from_euler(godot.Vector3{-0.9, 0.6, 0.8})
	weight := f64(0.25)
	order := i64(2)
	ref := &a
	slerp_fn := godot.builtin_method(.QUATERNION, "slerp", 1773590316)
	cubic_fn := godot.builtin_method(.QUATERNION, "spherical_cubic_interpolate", 2150967576)
	euler_fn := godot.builtin_method(.QUATERNION, "get_euler", 1394941017)
	inverse_fn := godot.builtin_method(.QUATERNION, "inverse", 4274879941)
	ln := Quaternion.log(&a)
	b_t, pre_t, post_t := f64(0.1), f64(-0.1), f64(0.2)
	sum: f32
	start := time.tick_now()
	switch kind {
	case .SLERP_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&b, &weight}
			r: godot.Quaternion
			slerp_fn(intrinsics.volatile_load(&ref), &args[0], &r, 2)
			sum += r.x
		}
	case .SLERP:
		for _ in 0 ..< n { sum += Quaternion.slerp(intrinsics.volatile_load(&ref), b, weight).x }
	case .CUBIC_CALL:
		for _ in 0 ..< n {
			args := [4]gde.ConstTypePtr{&b, &pre, &post, &weight}
			r: godot.Quaternion
			cubic_fn(intrinsics.volatile_load(&ref), &args[0], &r, 4)
			sum += r.x
		}
	case .CUBIC:
		for _ in 0 ..< n { sum += Quaternion.spherical_cubic_interpolate(intrinsics.volatile_load(&ref), b, pre, post, weight).x }
	case .GET_EULER_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&order}
			r: godot.Vector3
			euler_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += r.x
		}
	case .GET_EULER:
		for _ in 0 ..< n { sum += Quaternion.get_euler(intrinsics.volatile_load(&ref), order).x }
	case .INVERSE_CALL:
		for _ in 0 ..< n {
			r: godot.Quaternion
			inverse_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r.x
		}
	case .INVERSE:
		for _ in 0 ..< n { sum += Quaternion.inverse(intrinsics.volatile_load(&ref)).x }
	case .LOG_CALL, .EXP_CALL:
		if kind == .EXP_CALL { ref = &ln }
		fn := godot.builtin_method(.QUATERNION, "log" if kind == .LOG_CALL else "exp", 4274879941)
		for _ in 0 ..< n {
			r: godot.Quaternion
			fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r.x
		}
	case .LOG:
		for _ in 0 ..< n { sum += Quaternion.log(intrinsics.volatile_load(&ref)).x }
	case .EXP:
		ref = &ln
		for _ in 0 ..< n { sum += Quaternion.exp(intrinsics.volatile_load(&ref)).x }
	case .CUBIC_TIME_CALL:
		fn := godot.builtin_method(.QUATERNION, "spherical_cubic_interpolate_in_time", 1436023539)
		for _ in 0 ..< n {
			args := [7]gde.ConstTypePtr{&b, &pre, &post, &weight, &b_t, &pre_t, &post_t}
			r: godot.Quaternion
			fn(intrinsics.volatile_load(&ref), &args[0], &r, 7)
			sum += r.x
		}
	case .CUBIC_TIME:
		for _ in 0 ..< n {
			sum += Quaternion.spherical_cubic_interpolate_in_time(intrinsics.volatile_load(&ref), b, pre, post, weight, b_t, pre_t, post_t).x
		}
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns
}

// The products `product_ns` times, each first as the engine's operator, then as godot.mul.
Product_Op :: enum i64 {
	T2_T2_CALL, T2_T2,         // Transform2D * Transform2D
	T2_RECT_CALL, T2_RECT,     // Transform2D * Rect2
	T2_ARRAY_CALL, T2_ARRAY,   // Transform2D * PackedVector2Array of 64
	T3_T3_CALL, T3_T3,         // Transform3D * Transform3D
	T3_VECTOR_CALL, T3_VECTOR, // Transform3D * Vector3
	T3_AABB_CALL, T3_AABB,     // Transform3D * AABB
	AABB_T3_CALL, AABB_T3,     // AABB * Transform3D
	T3_PLANE_CALL, T3_PLANE,   // Transform3D * Plane
	T3_ARRAY_CALL, T3_ARRAY,   // Transform3D * PackedVector3Array of 64
	ARRAY_T3_CALL, ARRAY_T3,   // PackedVector3Array of 64 * Transform3D
	Q_Q_CALL, Q_Q,             // Quaternion * Quaternion
	Q_VECTOR_CALL, Q_VECTOR,   // Quaternion * Vector3
	P_P_CALL, P_P,             // Projection * Projection
	P_VECTOR_CALL, P_VECTOR,   // Projection * Vector4
}

// Nanoseconds per `kind` round, the left side reread through a volatile load each round, as in
// vector_ns.
product_ns :: proc(self: ^Bench, kind: Product_Op, n: i64) -> f64 {
	t2 := godot.Transform2D{{0.8, 0.6}, {-0.6, 0.8}, {3, -2}}
	b3 := godot.basis_from_euler({0.3, -1.2, 2.0}, 2)
	t3 := godot.Transform3D{b3, {3, -2, 1}}
	q := Quaternion.from_euler(godot.Vector3{0.3, -1.2, 2.0})
	v := godot.Vector3{0.3, -1.2, 2.0}
	rect := godot.Rect2{{-1, 2}, {3, 4}}
	box := godot.AABB{{-1, 2, 0.5}, {3, 4, 5}}
	plane := godot.Plane{{0.48, 0.6, 0.64}, 1.5}
	proj := Projection.create_perspective(75, 16.0 / 9.0, 0.05, 4000, false)
	v4 := godot.Vector4{0.3, -1.2, 2.0, 1}
	points2: [64]godot.Vector2
	points3: [64]godot.Vector3
	for i in 0 ..< 64 {
		f := f32(i)
		points2[i], points3[i] = {f, 1 - f}, {f, 1 - f, 0.5 * f}
	}
	a2 := godot.packed_of_vector2(points2[:])
	defer godot.packed_vector2_array_destroy(&a2)
	a3 := godot.packed_of_vector3(points3[:])
	defer godot.packed_vector3_array_destroy(&a3)
	switch kind {
	case .T2_T2_CALL, .T2_T2:         return product_pair_ns(self, &t2, &t2, godot.Transform2D, .TRANSFORM2D, .TRANSFORM2D, kind == .T2_T2_CALL, n)
	case .T2_RECT_CALL, .T2_RECT:     return product_pair_ns(self, &t2, &rect, godot.Rect2, .TRANSFORM2D, .RECT2, kind == .T2_RECT_CALL, n)
	case .T2_ARRAY_CALL, .T2_ARRAY:   return product_pair_ns(self, &t2, &a2, godot.PackedVector2Array, .TRANSFORM2D, .PACKED_VECTOR2_ARRAY, kind == .T2_ARRAY_CALL, n)
	case .T3_T3_CALL, .T3_T3:         return product_pair_ns(self, &t3, &t3, godot.Transform3D, .TRANSFORM3D, .TRANSFORM3D, kind == .T3_T3_CALL, n)
	case .T3_VECTOR_CALL, .T3_VECTOR: return product_pair_ns(self, &t3, &v, godot.Vector3, .TRANSFORM3D, .VECTOR3, kind == .T3_VECTOR_CALL, n)
	case .T3_AABB_CALL, .T3_AABB:     return product_pair_ns(self, &t3, &box, godot.AABB, .TRANSFORM3D, .AABB, kind == .T3_AABB_CALL, n)
	case .AABB_T3_CALL, .AABB_T3:     return product_pair_ns(self, &box, &t3, godot.AABB, .AABB, .TRANSFORM3D, kind == .AABB_T3_CALL, n)
	case .T3_PLANE_CALL, .T3_PLANE:   return product_pair_ns(self, &t3, &plane, godot.Plane, .TRANSFORM3D, .PLANE, kind == .T3_PLANE_CALL, n)
	case .T3_ARRAY_CALL, .T3_ARRAY:   return product_pair_ns(self, &t3, &a3, godot.PackedVector3Array, .TRANSFORM3D, .PACKED_VECTOR3_ARRAY, kind == .T3_ARRAY_CALL, n)
	case .ARRAY_T3_CALL, .ARRAY_T3:   return product_pair_ns(self, &a3, &t3, godot.PackedVector3Array, .PACKED_VECTOR3_ARRAY, .TRANSFORM3D, kind == .ARRAY_T3_CALL, n)
	case .Q_Q_CALL, .Q_Q:             return product_pair_ns(self, &q, &q, godot.Quaternion, .QUATERNION, .QUATERNION, kind == .Q_Q_CALL, n)
	case .Q_VECTOR_CALL, .Q_VECTOR:   return product_pair_ns(self, &q, &v, godot.Vector3, .QUATERNION, .VECTOR3, kind == .Q_VECTOR_CALL, n)
	case .P_P_CALL, .P_P:             return product_pair_ns(self, &proj, &proj, godot.Projection, .PROJECTION, .PROJECTION, kind == .P_P_CALL, n)
	case .P_VECTOR_CALL, .P_VECTOR:   return product_pair_ns(self, &proj, &v4, godot.Vector4, .PROJECTION, .VECTOR4, kind == .P_VECTOR_CALL, n)
	}
	return 0
}

// Each round makes one product. A packed one is destroyed too: by the engine's operator when it
// writes the next over it, by the Odin row in the round. The volatile store keeps every component
// of the product in use.
product_pair_ns :: proc(self: ^Bench, a: ^$A, b: ^$B, $R: typeid, at, bt: gde.VariantType, engine: bool, n: i64) -> f64 {
	a, b := a, b
	sink: R
	start := time.tick_now()
	if engine {
		fn := gde.variant_get_ptr_operator_evaluator(.MULTIPLY, at, bt)
		r: R
		for _ in 0 ..< n {
			fn(intrinsics.volatile_load(&a), intrinsics.volatile_load(&b), &r)
			intrinsics.volatile_store(&sink, r)
		}
		when R == godot.PackedVector2Array { godot.packed_vector2_array_destroy(&r) }
		when R == godot.PackedVector3Array { godot.packed_vector3_array_destroy(&r) }
	} else {
		for _ in 0 ..< n {
			r := godot.mul(intrinsics.volatile_load(&a)^, intrinsics.volatile_load(&b)^)
			intrinsics.volatile_store(&sink, r)
			when R == godot.PackedVector2Array { godot.packed_vector2_array_destroy(&r) }
			when R == godot.PackedVector3Array { godot.packed_vector3_array_destroy(&r) }
		}
	}
	ns := f64(time.tick_since(start)) / f64(n)
	return ns
}

// The Plane methods `plane_ns` times, paired the same way as Vector_Op.
Plane_Op :: enum i64 {
	NORMALIZED_CALL,     // the engine's Plane.normalized
	NORMALIZED,          // plane_normalized
	DISTANCE_TO_CALL,    // the engine's Plane.distance_to
	DISTANCE_TO,         // plane_distance_to
	INTERSECT_3_CALL,    // the engine's Plane.intersect_3
	INTERSECT_3,         // plane_intersect_3
	INTERSECTS_RAY_CALL, // the engine's Plane.intersects_ray
	INTERSECTS_RAY,      // plane_intersects_ray
}

// Nanoseconds per `kind` round on a plane reread through a volatile load each round, as in
// vector_ns. The intersections hit, so each returns a Vector3 Variant.
plane_ns :: proc(self: ^Bench, kind: Plane_Op, n: i64) -> f64 {
	a := godot.Plane{{0.48, 0.6, 0.64}, 1.5}
	b := godot.Plane{{0, 1, 0}, -0.5}
	c := godot.Plane{{0.6, 0, -0.8}, 0.25}
	point := godot.Vector3{0.3, -1.2, 2.0}
	dir := -a.normal
	ref := &a
	normalized_fn := godot.builtin_method(.PLANE, "normalized", 1051796340)
	distance_fn := godot.builtin_method(.PLANE, "distance_to", 1047977935)
	intersect_fn := godot.builtin_method(.PLANE, "intersect_3", 2012052692)
	ray_fn := godot.builtin_method(.PLANE, "intersects_ray", 2048133369)
	sum: f32
	start := time.tick_now()
	switch kind {
	case .NORMALIZED_CALL:
		for _ in 0 ..< n {
			r: godot.Plane
			normalized_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r.d
		}
	case .NORMALIZED:
		for _ in 0 ..< n { sum += Plane.normalized(intrinsics.volatile_load(&ref)).d }
	case .DISTANCE_TO_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&point}
			r: f64
			distance_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += f32(r)
		}
	case .DISTANCE_TO:
		for _ in 0 ..< n { sum += f32(Plane.distance_to(intrinsics.volatile_load(&ref), point)) }
	case .INTERSECT_3_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&b, &c}
			r: godot.Variant
			intersect_fn(intrinsics.volatile_load(&ref), &args[0], &r, 2)
			sum += f32(engine_read(&r))
		}
	case .INTERSECT_3:
		for _ in 0 ..< n {
			r := Plane.intersect_3(intrinsics.volatile_load(&ref), b, c)
			sum += f32(u8(r._opaque[1]))
		}
	case .INTERSECTS_RAY_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&point, &dir}
			r: godot.Variant
			ray_fn(intrinsics.volatile_load(&ref), &args[0], &r, 2)
			sum += f32(engine_read(&r))
		}
	case .INTERSECTS_RAY:
		for _ in 0 ..< n {
			r := Plane.intersects_ray(intrinsics.volatile_load(&ref), point, dir)
			sum += f32(u8(r._opaque[1]))
		}
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns
}

// The AABB methods `aabb_ns` times, paired the same way as Vector_Op.
AABB_Op :: enum i64 {
	MERGE_CALL,            // the engine's AABB.merge
	MERGE,                 // aabb_merge
	INTERSECTS_CALL,       // the engine's AABB.intersects
	INTERSECTS,            // aabb_intersects
	INTERSECTS_PLANE_CALL, // the engine's AABB.intersects_plane
	INTERSECTS_PLANE,      // aabb_intersects_plane
	INTERSECTS_RAY_CALL,   // the engine's AABB.intersects_ray
	INTERSECTS_RAY,        // aabb_intersects_ray
}

// Nanoseconds per `kind` round on a box reread through a volatile load each round, as in
// vector_ns. The tests all pass, and the ray hits from outside, so it returns a Vector3 Variant.
aabb_ns :: proc(self: ^Bench, kind: AABB_Op, n: i64) -> f64 {
	a := godot.AABB{{-1, -2, -3}, {2, 4, 6}}
	b := godot.AABB{{0.5, 0.5, 0.5}, {3, 1, 2}}
	plane := godot.Plane{{0.48, 0.6, 0.64}, 0.5}
	from := godot.Vector3{-4, 0.5, 1}
	dir := godot.Vector3{1, 0.1, -0.2}
	ref := &a
	merge_fn := godot.builtin_method(.AABB, "merge", 1271470306)
	intersects_fn := godot.builtin_method(.AABB, "intersects", 299946684)
	plane_fn := godot.builtin_method(.AABB, "intersects_plane", 1150170233)
	ray_fn := godot.builtin_method(.AABB, "intersects_ray", 2048133369)
	sum: f32
	start := time.tick_now()
	switch kind {
	case .MERGE_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&b}
			r: godot.AABB
			merge_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += r.size.x
		}
	case .MERGE:
		for _ in 0 ..< n { sum += AABB.merge(intrinsics.volatile_load(&ref), b).size.x }
	case .INTERSECTS_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&b}
			r: bool
			intersects_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += f32(int(r))
		}
	case .INTERSECTS:
		for _ in 0 ..< n { sum += f32(int(AABB.intersects(intrinsics.volatile_load(&ref), b))) }
	case .INTERSECTS_PLANE_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&plane}
			r: bool
			plane_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += f32(int(r))
		}
	case .INTERSECTS_PLANE:
		for _ in 0 ..< n { sum += f32(int(AABB.intersects_plane(intrinsics.volatile_load(&ref), plane))) }
	case .INTERSECTS_RAY_CALL:
		for _ in 0 ..< n {
			args := [2]gde.ConstTypePtr{&from, &dir}
			r: godot.Variant
			ray_fn(intrinsics.volatile_load(&ref), &args[0], &r, 2)
			sum += f32(engine_read(&r))
		}
	case .INTERSECTS_RAY:
		for _ in 0 ..< n {
			r := AABB.intersects_ray(intrinsics.volatile_load(&ref), from, dir)
			sum += f32(u8(r._opaque[1]))
		}
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns
}

// The Rect2 and Rect2i methods `rect2_ns` times, paired the same way as Vector_Op.
Rect2_Op :: enum i64 {
	HAS_POINT_CALL,      // the engine's Rect2.has_point
	HAS_POINT,           // rect2_has_point
	INTERSECTION_CALL,   // the engine's Rect2.intersection
	INTERSECTION,        // rect2_intersection
	MERGE_CALL,          // the engine's Rect2.merge
	MERGE,               // rect2_merge
	I_INTERSECTION_CALL, // the engine's Rect2i.intersection
	I_INTERSECTION,      // rect2i_intersection
}

// Nanoseconds per `kind` round on a rect reread through a volatile load each round, as in
// vector_ns. The point lies inside and the rects overlap, so every test passes.
rect2_ns :: proc(self: ^Bench, kind: Rect2_Op, n: i64) -> f64 {
	a := godot.Rect2{{-1, -2}, {2, 4}}
	b := godot.Rect2{{0.5, 0.5}, {3, 1}}
	ai := godot.Rect2i{{-1, -2}, {2, 4}}
	bi := godot.Rect2i{{0, 1}, {3, 1}}
	point := godot.Vector2{0.25, 1}
	ref, refi := &a, &ai
	has_point_fn := godot.builtin_method(.RECT2, "has_point", 3190634762)
	intersection_fn := godot.builtin_method(.RECT2, "intersection", 2282977743)
	merge_fn := godot.builtin_method(.RECT2, "merge", 2282977743)
	i_intersection_fn := godot.builtin_method(.RECT2I, "intersection", 717431873)
	sum: f32
	start := time.tick_now()
	switch kind {
	case .HAS_POINT_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&point}
			r: bool
			has_point_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += f32(int(r))
		}
	case .HAS_POINT:
		for _ in 0 ..< n { sum += f32(int(Rect2.has_point(intrinsics.volatile_load(&ref), point))) }
	case .INTERSECTION_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&b}
			r: godot.Rect2
			intersection_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += r.size.x
		}
	case .INTERSECTION:
		for _ in 0 ..< n { sum += Rect2.intersection(intrinsics.volatile_load(&ref), b).size.x }
	case .MERGE_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&b}
			r: godot.Rect2
			merge_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += r.size.x
		}
	case .MERGE:
		for _ in 0 ..< n { sum += Rect2.merge(intrinsics.volatile_load(&ref), b).size.x }
	case .I_INTERSECTION_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&bi}
			r: godot.Rect2i
			i_intersection_fn(intrinsics.volatile_load(&refi), &args[0], &r, 1)
			sum += f32(r.size.x)
		}
	case .I_INTERSECTION:
		for _ in 0 ..< n { sum += f32(Rect2i.intersection(intrinsics.volatile_load(&refi), bi).size.x) }
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns
}

// The packed array reads `packed_ns` times, paired the same way as Vector_Op.
Packed_Op :: enum i64 {
	SIZE_CALL,        // the engine's PackedInt64Array.size
	SIZE,             // packed_int64_array_size
	GET_CALL,         // the engine's PackedInt64Array.get
	GET,              // packed_int64_array_get
	FIND_CALL,        // the engine's PackedInt64Array.find
	FIND,             // packed_int64_array_find
	STRING_FIND_CALL, // the engine's PackedStringArray.find
	STRING_FIND,      // packed_string_array_find
	SLICE_CALL,       // the engine's PackedInt64Array.slice of elements 8 to 40
	SLICE,            // packed_int64_array_slice of the same
	PUSH_CALL,        // the engine's PackedInt64Array.push_back within the capacity
	PUSH,             // packed_int64_array_push_back of the same
	RESIZE_CALL,      // the engine's PackedInt64Array.resize between 32 and 40 within the capacity
	RESIZE,           // packed_int64_array_resize of the same
	APPEND_ARRAY_CALL, // the engine's PackedInt64Array.append_array of 8 elements within the capacity
	APPEND_ARRAY,     // packed_int64_array_append_array of the same
	STRING_SLICE_CALL, // the engine's PackedStringArray.slice of Strings 2 to 14 of 16
	STRING_SLICE,     // packed_string_array_slice of the same
}

// The packed array sorts and clears `packed_sort_ns` times, paired the same way as Vector_Op.
Packed_Sort_Op :: enum i64 {
	INT32_CALL,   // the engine's PackedInt32Array.sort
	INT32,        // packed_int32_array_sort
	FLOAT32_CALL, // the engine's PackedFloat32Array.sort
	FLOAT32,      // packed_float32_array_sort
	INT64_CALL,   // the engine's PackedInt64Array.sort
	INT64,        // packed_int64_array_sort
	FLOAT64_CALL, // the engine's PackedFloat64Array.sort
	FLOAT64,      // packed_float64_array_sort
	BYTE_CALL,    // the engine's PackedByteArray.sort
	BYTE,         // packed_byte_array_sort
	CLEAR_CALL,   // the engine's PackedInt32Array.clear, then a resize back
	CLEAR,        // packed_int32_array_clear, then the same resize
	STRING_CALL,  // the engine's PackedStringArray.sort of the numbers below 101 in no order, as text
	STRING,       // packed_string_array_sort of the same
	VECTOR2_CALL, // the engine's PackedVector2Array.sort
	VECTOR2,      // packed_vector2_array_sort
	VECTOR3_CALL, // the engine's PackedVector3Array.sort
	VECTOR3,      // packed_vector3_array_sort
	COLOR_CALL,   // the engine's PackedColorArray.sort
	COLOR,        // packed_color_array_sort
	VECTOR4_CALL, // the engine's PackedVector4Array.sort
	VECTOR4,      // packed_vector4_array_sort
}

// Nanoseconds per `kind` round on a packed array of `size` elements: a sort rewrites the array
// with the same seeded random values first, the same copy for both sides, and a clear is followed
// by a resize back to `size`.
packed_sort_ns :: proc(self: ^Bench, kind: Packed_Sort_Op, size: i64, n: i64) -> f64 {
	engine_tables_load()
	switch kind {
	case .INT32_CALL, .INT32:
		return packed_sort_rounds(self, i32, godot.PackedInt32Array, .PACKED_INT32_ARRAY, kind == .INT32_CALL, size, n)
	case .FLOAT32_CALL, .FLOAT32:
		return packed_sort_rounds(self, f32, godot.PackedFloat32Array, .PACKED_FLOAT32_ARRAY, kind == .FLOAT32_CALL, size, n)
	case .INT64_CALL, .INT64:
		return packed_sort_rounds(self, i64, godot.PackedInt64Array, .PACKED_INT64_ARRAY, kind == .INT64_CALL, size, n)
	case .FLOAT64_CALL, .FLOAT64:
		return packed_sort_rounds(self, f64, godot.PackedFloat64Array, .PACKED_FLOAT64_ARRAY, kind == .FLOAT64_CALL, size, n)
	case .BYTE_CALL, .BYTE:
		return packed_sort_rounds(self, u8, godot.PackedByteArray, .PACKED_BYTE_ARRAY, kind == .BYTE_CALL, size, n)
	case .VECTOR2_CALL, .VECTOR2:
		return packed_sort_rounds(self, godot.Vector2, godot.PackedVector2Array, .PACKED_VECTOR2_ARRAY, kind == .VECTOR2_CALL, size, n)
	case .VECTOR3_CALL, .VECTOR3:
		return packed_sort_rounds(self, godot.Vector3, godot.PackedVector3Array, .PACKED_VECTOR3_ARRAY, kind == .VECTOR3_CALL, size, n)
	case .COLOR_CALL, .COLOR:
		return packed_sort_rounds(self, godot.Color, godot.PackedColorArray, .PACKED_COLOR_ARRAY, kind == .COLOR_CALL, size, n)
	case .VECTOR4_CALL, .VECTOR4:
		return packed_sort_rounds(self, godot.Vector4, godot.PackedVector4Array, .PACKED_VECTOR4_ARRAY, kind == .VECTOR4_CALL, size, n)
	case .STRING_CALL, .STRING:
		a: godot.PackedStringArray
		defer godot.destroy[.PACKED_STRING_ARRAY](&a)
		for i in 0 ..< size {
			t := godot.utility_str(godot.variant(i * 37 % 101))
			PackedStringArray.push_back(&a, t)
			String.destroy(&t)
		}
		sort_fn := godot.builtin_method(.PACKED_STRING_ARRAY, "sort", 3218959716)
		// Owned storage, which neither sort moves; each round puts the same Strings back in the
		// first order, so no reference count changes.
		ys := godot.packed_write(&a)
		source := make([]godot.String, len(ys))
		defer delete(source)
		copy(source, ys)
		start := time.tick_now()
		for _ in 0 ..< n {
			copy(ys, source)
			if kind == .STRING_CALL { sort_fn(&a, nil, nil, 0) } else { PackedStringArray.sort(&a) }
		}
		ns := f64(time.tick_since(start)) / f64(n)
		copy(ys, source)
		self.total += i64(len(ys))
		return ns
	case .CLEAR_CALL, .CLEAR:
		a: godot.PackedInt32Array
		defer godot.destroy[.PACKED_INT32_ARRAY](&a)
		clear_fn := godot.builtin_method(.PACKED_INT32_ARRAY, "clear", 3218959716)
		resize_fn := godot.builtin_method(.PACKED_INT32_ARRAY, "resize", 848867239)
		size := size
		args := [1]gde.ConstTypePtr{&size}
		start := time.tick_now()
		for _ in 0 ..< n {
			if kind == .CLEAR_CALL {
				clear_fn(&a, nil, nil, 0)
				r: i64
				resize_fn(&a, &args[0], &r, 1)
			} else {
				PackedInt32Array.clear(&a)
				PackedInt32Array.resize(&a, size)
			}
		}
		ns := f64(time.tick_since(start)) / f64(n)
		self.total += godot.packed_stored_size(&a)
		return ns
	}
	return 0
}

// The sort rounds of `packed_sort_ns` on elements of `E`, each byte from a xorshift seeded the
// same for both sides, with the engine's call when `call`.
packed_sort_rounds :: proc(self: ^Bench, $E: typeid, $A: typeid, $T: gde.VariantType, call: bool, size: i64, n: i64) -> f64 {
	source := make([]E, size)
	defer delete(source)
	bytes := ([^]u8)(raw_data(source))[:len(source) * size_of(E)]
	seed := u32(2463534242)
	for &b in bytes {
		seed ~= seed << 13
		seed ~= seed >> 17
		seed ~= seed << 5
		b = u8(seed >> 24)
	}
	// Keeps floats finite: no NaN, whose place follows the engine's steps.
	when E == f32 {
		for &f in source { f = f32(transmute(u32)f >> 9) / 1024 - 4096 }
	} else when E == f64 {
		for &f in source { f = f64(transmute(u64)f >> 12) / 1048576 - 2147483648 }
	} else when intrinsics.type_is_array(E) {
		for &x in source { for &f in x { f = f32(transmute(u32)f >> 9) / 1024 - 4096 } }
	}
	a := godot.packed_of(source)
	defer godot.destroy[T](&a)
	sort_fn := godot.builtin_method(T, "sort", 3218959716)
	// Owned storage, which neither sort moves.
	ys := godot.packed_write(&a)
	start := time.tick_now()
	for _ in 0 ..< n {
		intrinsics.mem_copy_non_overlapping(raw_data(ys), raw_data(source), len(source) * size_of(E))
		if call { sort_fn(&a, nil, nil, 0) } else { godot_sort(E, &a) }
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(ys[0] == source[0])
	return ns
}

// The bindings' sort of `a`, a packed array of `E`.
godot_sort :: #force_inline proc "contextless" ($E: typeid, a: rawptr) {
	when E == i32 { PackedInt32Array.sort((^godot.PackedInt32Array)(a)) }
	else when E == f32 { PackedFloat32Array.sort((^godot.PackedFloat32Array)(a)) }
	else when E == i64 { PackedInt64Array.sort((^godot.PackedInt64Array)(a)) }
	else when E == f64 { PackedFloat64Array.sort((^godot.PackedFloat64Array)(a)) }
	else when E == godot.Vector2 { PackedVector2Array.sort((^godot.PackedVector2Array)(a)) }
	else when E == godot.Vector3 { PackedVector3Array.sort((^godot.PackedVector3Array)(a)) }
	else when E == godot.Color { PackedColorArray.sort((^godot.PackedColorArray)(a)) }
	else when E == godot.Vector4 { PackedVector4Array.sort((^godot.PackedVector4Array)(a)) }
	else { PackedByteArray.sort((^godot.PackedByteArray)(a)) }
}

// Nanoseconds per `kind` round on 0 to 63 in a PackedInt64Array and "0" to "15" in a
// PackedStringArray: get reads index 40, find looks for 40 and for "12", the index or value reread
// through a volatile load each round, as in vector_ns.
packed_ns :: proc(self: ^Bench, kind: Packed_Op, n: i64) -> f64 {
	engine_tables_load()
	xs: [64]i64
	for &x, i in xs { x = i64(i) }
	a := godot.packed_of(xs[:])
	defer godot.destroy[.PACKED_INT64_ARRAY](&a)
	words: [16]godot.String
	for &w, i in words { w = String.of_int(i64(i)) }
	sa := godot.packed_of(words[:])
	defer godot.destroy[.PACKED_STRING_ARRAY](&sa)
	for &w in words { godot.destroy[.STRING](&w) }
	key := String.of_int(12)
	defer godot.destroy[.STRING](&key)
	ref := &a
	at, from := i64(40), i64(0)
	size_fn := godot.builtin_method(.PACKED_INT64_ARRAY, "size", 3173160232)
	get_fn := godot.builtin_method(.PACKED_INT64_ARRAY, "get", 4103005248)
	find_fn := godot.builtin_method(.PACKED_INT64_ARRAY, "find", 2984303840)
	string_find_fn := godot.builtin_method(.PACKED_STRING_ARRAY, "find", 1760645412)
	sum: i64
	start := time.tick_now()
	switch kind {
	case .SIZE_CALL:
		for _ in 0 ..< n {
			r: i64
			size_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r
		}
	case .SIZE:
		for _ in 0 ..< n { sum += PackedInt64Array.size(intrinsics.volatile_load(&ref)) }
	case .GET_CALL:
		for _ in 0 ..< n {
			i := intrinsics.volatile_load(&at)
			args := [1]gde.ConstTypePtr{&i}
			r: i64
			get_fn(&a, &args[0], &r, 1)
			sum += r
		}
	case .GET:
		for _ in 0 ..< n { sum += PackedInt64Array.get(&a, intrinsics.volatile_load(&at)) }
	case .FIND_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&at)
			args := [2]gde.ConstTypePtr{&v, &from}
			r: i64
			find_fn(&a, &args[0], &r, 2)
			sum += r
		}
	case .FIND:
		for _ in 0 ..< n { sum += PackedInt64Array.find(&a, intrinsics.volatile_load(&at), from) }
	case .STRING_FIND_CALL:
		for _ in 0 ..< n {
			f := intrinsics.volatile_load(&from)
			args := [2]gde.ConstTypePtr{&key, &f}
			r: i64
			string_find_fn(&sa, &args[0], &r, 2)
			sum += r
		}
	case .STRING_FIND:
		for _ in 0 ..< n { sum += PackedStringArray.find(&sa, key, intrinsics.volatile_load(&from)) }
	case .SLICE_CALL, .SLICE:
		engine := engine_side(kind)
		slice_fn := godot.builtin_method(.PACKED_INT64_ARRAY, "slice", 1726550804)
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&ref)
			begin, end := i64(8), intrinsics.volatile_load(&at)
			r: godot.PackedInt64Array
			if kind == .SLICE {
				r = PackedInt64Array.slice(p, begin, end)
			} else {
				args := [2]gde.ConstTypePtr{&begin, &end}
				slice_fn(p, &args[0], &r, 2)
			}
			if engine { sum += engine_take(.PACKED_INT64_ARRAY, &r) } else { sum += godot.packed_stored_size(&r); godot.destroy[.PACKED_INT64_ARRAY](&r) }
		}
	case .STRING_SLICE_CALL, .STRING_SLICE:
		engine := engine_side(kind)
		slice_fn := godot.builtin_method(.PACKED_STRING_ARRAY, "slice", 2094601407)
		sref := &sa
		last := i64(14)
		for _ in 0 ..< n {
			p := intrinsics.volatile_load(&sref)
			begin, end := i64(2), intrinsics.volatile_load(&last)
			r: godot.PackedStringArray
			if kind == .STRING_SLICE {
				r = PackedStringArray.slice(p, begin, end)
			} else {
				args := [2]gde.ConstTypePtr{&begin, &end}
				slice_fn(p, &args[0], &r, 2)
			}
			if engine { sum += engine_take(.PACKED_STRING_ARRAY, &r) } else { sum += godot.packed_stored_size(&r); godot.destroy[.PACKED_STRING_ARRAY](&r) }
		}
	case .PUSH_CALL, .PUSH, .RESIZE_CALL, .RESIZE, .APPEND_ARRAY_CALL, .APPEND_ARRAY:
		// The written array holds 32 to 64 elements in storage for 64, so no round allocates. One
		// that reaches an end is resized back, by the engine in an engine row and by the bindings in
		// an Odin row.
		engine := engine_side(kind)
		w := godot.packed_of(xs[:])
		defer godot.destroy[.PACKED_INT64_ARRAY](&w)
		PackedInt64Array.resize(&w, 32)
		eight := godot.packed_of(xs[:8])
		defer godot.destroy[.PACKED_INT64_ARRAY](&eight)
		subject := &w
		push_fn := godot.builtin_method(.PACKED_INT64_ARRAY, "push_back", 694024632)
		resize_fn := godot.builtin_method(.PACKED_INT64_ARRAY, "resize", 848867239)
		append_array_fn := godot.builtin_method(.PACKED_INT64_ARRAY, "append_array", 2090311302)
		half := i64(32)
		half_args := [1]gde.ConstTypePtr{&half}
		for i in 0 ..< n {
			p := intrinsics.volatile_load(&subject)
			value := i
			#partial switch kind {
			case .PUSH_CALL, .PUSH:
				if engine {
					if engine_size(.PACKED_INT64_ARRAY, p) == 64 { r: i64; resize_fn(p, &half_args[0], &r, 1) }
				} else if godot.packed_stored_size(p) == 64 { PackedInt64Array.resize(p, 32) }
				if kind == .PUSH {
					sum += i64(PackedInt64Array.push_back(p, value))
				} else {
					r: u8
					args := [1]gde.ConstTypePtr{&value}
					push_fn(p, &args[0], &r, 1)
					sum += i64(r)
				}
			case .RESIZE_CALL, .RESIZE:
				size := 32 + 8 * (i & 1)
				if kind == .RESIZE {
					sum += PackedInt64Array.resize(p, size)
				} else {
					r: i64
					args := [1]gde.ConstTypePtr{&size}
					resize_fn(p, &args[0], &r, 1)
					sum += r
				}
			case .APPEND_ARRAY_CALL, .APPEND_ARRAY:
				if engine {
					if engine_size(.PACKED_INT64_ARRAY, p) == 64 { r: i64; resize_fn(p, &half_args[0], &r, 1) }
				} else if godot.packed_stored_size(p) == 64 { PackedInt64Array.resize(p, 32) }
				if kind == .APPEND_ARRAY {
					PackedInt64Array.append_array(p, eight)
				} else {
					args := [1]gde.ConstTypePtr{&eight}
					append_array_fn(p, &args[0], nil, 1)
				}
			}
			sum += engine_size(.PACKED_INT64_ARRAY, p) if engine else godot.packed_stored_size(p)
		}
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += sum
	return ns
}

// The Array reads `array_ns` times, paired the same way as Vector_Op.
Array_Op :: enum i64 {
	SIZE_CALL,        // the engine's Array.size
	SIZE,             // array_size
	GET_CALL,         // the engine's Array.get
	GET,              // array_get
	FIND_CALL,        // the engine's Array.find, on ints
	FIND,             // array_find, on ints
	STRING_FIND_CALL, // the engine's Array.find, on Strings
	STRING_FIND,      // array_find, on Strings
	SET_CALL,         // the engine's Array.set, an int over an int
	SET,              // array_set of the same
	SET_STRING_CALL,  // the engine's Array.set, a String over an int and then the int back
	SET_STRING,       // array_set of the same; the int back releases the String, so the engine stores it
	SET_NAME_CALL,    // the engine's Array.set, a StringName over an int and then the int back
	SET_NAME,         // array_set of the same
	FILL_CALL,        // the engine's Array.fill, an int over 64 ints
	FILL,             // array_fill of the same
	FILL_LATE_CALL,   // the engine's Array.fill of an int after a String was set as the last of the 64
	FILL_LATE,        // array_fill of the same, which releases the String through the engine
	REVERSE_CALL,     // the engine's Array.reverse of 64 ints
	REVERSE,          // array_reverse of the same
	SET_OBJECT_CALL,  // the engine's Array.set, a RefCounted over another in an Array[RefCounted] of 64
	SET_OBJECT,       // array_set of the same
}

// Nanoseconds per `kind` round on the ints 0 to 63 in one Array and the Strings "0" to "15" in
// another: get reads index 40, find looks for 40 and for "12", the index, value or start reread
// through a volatile load each round, as in packed_ns.
array_ns :: proc(self: ^Bench, kind: Array_Op, n: i64) -> f64 {
	engine_tables_load()
	xs: [64]i64
	for &x, i in xs { x = i64(i) }
	a := Array.of(xs[:])
	defer godot.destroy[.ARRAY](&a)
	words: [16]godot.String
	for &w, i in words { w = String.of_int(i64(i)) }
	sa := Array.of(words[:])
	defer godot.destroy[.ARRAY](&sa)
	for &w in words { godot.destroy[.STRING](&w) }
	key := String.of_int(12)
	defer godot.destroy[.STRING](&key)
	kv := godot.variant(key)
	defer gde.variant_destroy(&kv)
	ref := &a
	at, from := i64(40), i64(0)
	size_fn := godot.builtin_method(.ARRAY, "size", 3173160232)
	get_fn := godot.builtin_method(.ARRAY, "get", 708700221)
	find_fn := godot.builtin_method(.ARRAY, "find", 2336346817)
	sum: i64
	start := time.tick_now()
	switch kind {
	case .SIZE_CALL:
		for _ in 0 ..< n {
			r: i64
			size_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r
		}
	case .SIZE:
		for _ in 0 ..< n { sum += Array.size(intrinsics.volatile_load(&ref)) }
	case .GET_CALL:
		for _ in 0 ..< n {
			i := intrinsics.volatile_load(&at)
			args := [1]gde.ConstTypePtr{&i}
			r: godot.Variant
			get_fn(&a, &args[0], &r, 1)
			sum += engine_int(&r)
		}
	case .GET:
		for _ in 0 ..< n {
			r := Array.get(&a, intrinsics.volatile_load(&at))
			sum += godot.from_variant(i64, &r)
		}
	case .FIND_CALL:
		for _ in 0 ..< n {
			v := engine_variant(intrinsics.volatile_load(&at))
			args := [2]gde.ConstTypePtr{&v, &from}
			r: i64
			find_fn(&a, &args[0], &r, 2)
			sum += r
		}
	case .FIND:
		for _ in 0 ..< n { sum += Array.find(&a, godot.variant(intrinsics.volatile_load(&at)), from) }
	case .STRING_FIND_CALL:
		for _ in 0 ..< n {
			f := intrinsics.volatile_load(&from)
			args := [2]gde.ConstTypePtr{&kv, &f}
			r: i64
			find_fn(&sa, &args[0], &r, 2)
			sum += r
		}
	case .STRING_FIND:
		for _ in 0 ..< n { sum += Array.find(&sa, kv, intrinsics.volatile_load(&from)) }
	case .SET_CALL:
		set_fn := godot.builtin_method(.ARRAY, "set", 3798478031)
		for _ in 0 ..< n {
			i := intrinsics.volatile_load(&at)
			v := engine_variant(i)
			args := [2]gde.ConstTypePtr{&i, &v}
			set_fn(intrinsics.volatile_load(&ref), &args[0], nil, 2)
		}
		sum += Array.size(&a)
	case .SET:
		for _ in 0 ..< n {
			i := intrinsics.volatile_load(&at)
			Array.set(intrinsics.volatile_load(&ref), i, godot.variant(i))
		}
		sum += Array.size(&a)
	case .SET_STRING_CALL, .SET_STRING, .SET_NAME_CALL, .SET_NAME:
		name := godot.name_of("12")
		defer godot.destroy[.STRING_NAME](&name)
		nv := godot.variant(name)
		defer gde.variant_destroy(&nv)
		held := nv if kind == .SET_NAME_CALL || kind == .SET_NAME else kv
		if kind == .SET_STRING_CALL || kind == .SET_NAME_CALL {
			set_fn := godot.builtin_method(.ARRAY, "set", 3798478031)
			for _ in 0 ..< n {
				i := intrinsics.volatile_load(&at)
				v := engine_variant(i)
				args := [2]gde.ConstTypePtr{&i, &held}
				set_fn(intrinsics.volatile_load(&ref), &args[0], nil, 2)
				args[1] = &v
				set_fn(intrinsics.volatile_load(&ref), &args[0], nil, 2)
			}
		} else {
			for _ in 0 ..< n {
				i := intrinsics.volatile_load(&at)
				Array.set(intrinsics.volatile_load(&ref), i, held)
				Array.set(intrinsics.volatile_load(&ref), i, godot.variant(i))
			}
		}
		sum += Array.size(&a)
	case .FILL_CALL, .FILL, .FILL_LATE_CALL, .FILL_LATE:
		fill_fn := godot.builtin_method(.ARRAY, "fill", 3316032543)
		set_fn := godot.builtin_method(.ARRAY, "set", 3798478031)
		late := kind == .FILL_LATE_CALL || kind == .FILL_LATE
		last := i64(63)
		set_args := [2]gde.ConstTypePtr{&last, &kv}
		for i in 0 ..< n {
			if kind == .FILL || kind == .FILL_LATE {
				if late { Array.set(&a, 63, kv) }
				Array.fill(intrinsics.volatile_load(&ref), godot.variant(i))
			} else {
				if late { set_fn(&a, &set_args[0], nil, 2) }
				v := engine_variant(i)
				args := [1]gde.ConstTypePtr{&v}
				fill_fn(intrinsics.volatile_load(&ref), &args[0], nil, 1)
			}
		}
		sum += Array.size(&a)
	case .REVERSE_CALL:
		reverse_fn := godot.builtin_method(.ARRAY, "reverse", 3218959716)
		for _ in 0 ..< n { reverse_fn(intrinsics.volatile_load(&ref), nil, nil, 0) }
		sum += Array.size(&a)
	case .REVERSE:
		for _ in 0 ..< n { Array.reverse(intrinsics.volatile_load(&ref)) }
		sum += Array.size(&a)
	case .SET_OBJECT_CALL, .SET_OBJECT:
		sum += array_set_object_rounds(kind, n)
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += sum
	return ns
}

// Runs `n` rounds of SET_OBJECT_CALL or SET_OBJECT: 64 RefCounted in an Array[RefCounted], and
// index 40 set to each of two held RefCounted in turn, so every round takes one reference and
// releases another. Returns the Array's size, for the caller's sum.
array_set_object_rounds :: proc(kind: Array_Op, n: i64) -> i64 {
	class := godot.name_of("RefCounted")
	defer godot.destroy[.STRING_NAME](&class)
	no_script: godot.Variant
	base := Array.new()
	a := godot.array_new_from_array_int_string_name_variant(base, i64(gde.VariantType.OBJECT), class, no_script)
	Array.destroy(&base)
	defer Array.destroy(&a)
	for _ in 0 ..< 64 {
		o := godot.construct(godot.RefCounted)
		v := godot.variant(o)
		Array.push_back(&a, v)
		gde.variant_destroy(&v)
		godot.release(o)
	}
	held: [2]godot.Variant
	for &h in held {
		o := godot.construct(godot.RefCounted)
		h = godot.variant(o)
		godot.release(o)
	}
	defer for &h in held { gde.variant_destroy(&h) }
	ref := &a
	at := i64(40)
	set_fn := godot.builtin_method(.ARRAY, "set", 3798478031)
	for r in 0 ..< n {
		i := intrinsics.volatile_load(&at)
		v := &held[r & 1]
		if kind == .SET_OBJECT {
			Array.set(intrinsics.volatile_load(&ref), i, v^)
		} else {
			args := [2]gde.ConstTypePtr{&i, v}
			set_fn(intrinsics.volatile_load(&ref), &args[0], nil, 2)
		}
	}
	return Array.size(&a)
}

// The Dictionary reads `dict_ns` times, paired the same way as Vector_Op.
Dict_Op :: enum i64 {
	SIZE_CALL,       // the engine's Dictionary.size
	SIZE,            // dictionary_size
	HAS_CALL,        // the engine's Dictionary.has, on ints
	HAS,             // dictionary_has, on ints
	GET_CALL,        // the engine's Dictionary.get, on ints
	GET,             // dictionary_get, on ints
	STRING_HAS_CALL, // the engine's Dictionary.has, on Strings
	STRING_HAS,      // dictionary_has, on Strings
	KEYS_CALL,       // the engine's Dictionary.keys, of 64 ints
	KEYS,            // dictionary_keys, of 64 ints
	VALUES_CALL,     // the engine's Dictionary.values, of 64 ints
	VALUES,          // dictionary_values, of 64 ints
	FIND_KEY_CALL,   // the engine's Dictionary.find_key, of the 41st value of 64 ints
	FIND_KEY,        // dictionary_find_key, of the 41st value of 64 ints
	SET_CALL,        // the engine's Dictionary.set, of an int at a key present
	SET,             // dictionary_set, of an int at a key present
	GET_OR_ADD_CALL, // the engine's Dictionary.get_or_add, at a key present
	GET_OR_ADD,      // dictionary_get_or_add, at a key present
	FILL_CALL,       // the engine's Dictionary.set of the ints 0 to 63, each new, then its clear
	FILL,            // dictionary_set and dictionary_clear of the same
	ERASE_CALL,      // the engine's Dictionary.erase of a key present, then its set of it again
	ERASE,           // dictionary_erase and dictionary_set of the same
	DUPLICATE_CALL,  // the engine's Dictionary.duplicate, of 64 ints
	DUPLICATE,       // dictionary_duplicate, of 64 ints
	MERGE_CALL,      // the engine's Dictionary.merge, overwriting, of 16 Strings already present
	MERGE,           // dictionary_merge of the same
	ASSIGN_CALL,     // the engine's Dictionary.assign, of 64 ints into a Dictionary of 64 ints
	ASSIGN,          // dictionary_assign of the same
	SORT_CALL,       // the engine's Dictionary.sort, of 64 ints with key 40 erased and set back last
	SORT,            // dictionary_sort of the same, the key moved by in-house calls
	EQUAL_CALL,      // the engine's Dictionary.recursive_equal, of 64 ints and a duplicate of them
	EQUAL,           // dictionary_recursive_equal of the same
	OBJECT_HAS_CALL, // the engine's Dictionary.has, of the 13th of 16 RefCounted keys typed to RefCounted
	OBJECT_HAS,      // dictionary_has of the same
}

// Nanoseconds per `kind` round on a Dictionary of the ints 0 to 63, each mapped to three times
// itself, and one of the Strings "0" to "15": has and get look up 40 and "12", the key reread
// through a volatile load each round, as in packed_ns.
dict_ns :: proc(self: ^Bench, kind: Dict_Op, n: i64) -> f64 {
	engine_tables_load()
	d := Dictionary.new()
	defer godot.destroy[.DICTIONARY](&d)
	for i in 0 ..< i64(64) { godot.dict_set(&d, i, i * 3) }
	sd := Dictionary.new()
	defer godot.destroy[.DICTIONARY](&sd)
	for i in 0 ..< i64(16) {
		w := String.of_int(i)
		godot.dict_set(&sd, w, i)
		godot.destroy[.STRING](&w)
	}
	key := String.of_int(12)
	defer godot.destroy[.STRING](&key)
	kv := godot.variant(key)
	defer gde.variant_destroy(&kv)
	skey := &kv
	ref := &d
	at := i64(40)
	nothing: godot.Variant
	size_fn := godot.builtin_method(.DICTIONARY, "size", 3173160232)
	has_fn := godot.builtin_method(.DICTIONARY, "has", 3680194679)
	get_fn := godot.builtin_method(.DICTIONARY, "get", 2205440559)
	keys_fn := godot.builtin_method(.DICTIONARY, "keys", 4144163970)
	values_fn := godot.builtin_method(.DICTIONARY, "values", 4144163970)
	find_key_fn := godot.builtin_method(.DICTIONARY, "find_key", 1988825835)
	set_fn := godot.builtin_method(.DICTIONARY, "set", 2175348267)
	get_or_add_fn := godot.builtin_method(.DICTIONARY, "get_or_add", 1052551076)
	clear_fn := godot.builtin_method(.DICTIONARY, "clear", 3218959716)
	erase_fn := godot.builtin_method(.DICTIONARY, "erase", 1776646889)
	duplicate_fn := godot.builtin_method(.DICTIONARY, "duplicate", 830099069)
	merge_fn := godot.builtin_method(.DICTIONARY, "merge", 2079548978)
	assign_fn := godot.builtin_method(.DICTIONARY, "assign", 3642266950)
	sort_fn := godot.builtin_method(.DICTIONARY, "sort", 3218959716)
	equal_fn := godot.builtin_method(.DICTIONARY, "recursive_equal", 1404404751)
	twin := Dictionary.duplicate(&d, false)
	defer godot.destroy[.DICTIONARY](&twin)
	if kind == .MERGE_CALL || kind == .MERGE { Dictionary.merge(&d, sd, true) }
	okeys := Dictionary.new()
	defer Dictionary.destroy(&okeys)
	okey: godot.Variant
	defer gde.variant_destroy(&okey)
	okp := &okey
	if kind == .OBJECT_HAS_CALL || kind == .OBJECT_HAS {
		class := godot.name_of("RefCounted")
		defer godot.destroy[.STRING_NAME](&class)
		no_class: godot.StringName
		no_script: godot.Variant
		base := okeys
		okeys = godot.dictionary_new_from_dictionary_int_string_name_variant_int_string_name_variant(base, i64(gde.VariantType.OBJECT), class, no_script, i64(gde.VariantType.NIL), no_class, no_script)
		Dictionary.destroy(&base)
		for i in 0 ..< i64(16) {
			o := godot.construct(godot.RefCounted)
			v := godot.variant(o)
			Dictionary.set(&okeys, v, godot.variant(i))
			if i == 12 { gde.variant_new_copy(&okey, &v) }
			gde.variant_destroy(&v)
			godot.release(o)
		}
	}
	value := i64(120)
	sum: i64
	start := time.tick_now()
	switch kind {
	case .SIZE_CALL:
		for _ in 0 ..< n {
			r: i64
			size_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r
		}
	case .SIZE:
		for _ in 0 ..< n { sum += Dictionary.size(intrinsics.volatile_load(&ref)) }
	case .HAS_CALL:
		for _ in 0 ..< n {
			v := engine_variant(intrinsics.volatile_load(&at))
			args := [1]gde.ConstTypePtr{&v}
			r: bool
			has_fn(&d, &args[0], &r, 1)
			sum += i64(r)
		}
	case .HAS:
		for _ in 0 ..< n { sum += i64(Dictionary.has(&d, godot.variant(intrinsics.volatile_load(&at)))) }
	case .GET_CALL:
		for _ in 0 ..< n {
			v := engine_variant(intrinsics.volatile_load(&at))
			args := [2]gde.ConstTypePtr{&v, &nothing}
			r: godot.Variant
			get_fn(&d, &args[0], &r, 2)
			sum += engine_int(&r)
		}
	case .GET:
		for _ in 0 ..< n {
			r := Dictionary.get(&d, godot.variant(intrinsics.volatile_load(&at)), nothing)
			sum += godot.from_variant(i64, &r)
		}
	case .STRING_HAS_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{intrinsics.volatile_load(&skey)}
			r: bool
			has_fn(&sd, &args[0], &r, 1)
			sum += i64(r)
		}
	case .STRING_HAS:
		for _ in 0 ..< n { sum += i64(Dictionary.has(&sd, intrinsics.volatile_load(&skey)^)) }
	case .OBJECT_HAS_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{intrinsics.volatile_load(&okp)}
			r: bool
			has_fn(&okeys, &args[0], &r, 1)
			sum += i64(r)
		}
	case .OBJECT_HAS:
		for _ in 0 ..< n { sum += i64(Dictionary.has(&okeys, intrinsics.volatile_load(&okp)^)) }
	case .KEYS_CALL, .VALUES_CALL:
		fn := keys_fn if kind == .KEYS_CALL else values_fn
		for _ in 0 ..< n {
			r: godot.Array
			fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += engine_take(.ARRAY, &r)
		}
	case .KEYS, .VALUES:
		for _ in 0 ..< n {
			r := Dictionary.keys(intrinsics.volatile_load(&ref)) if kind == .KEYS else Dictionary.values(intrinsics.volatile_load(&ref))
			sum += Array.size(&r)
			godot.destroy[.ARRAY](&r)
		}
	case .FIND_KEY_CALL:
		for _ in 0 ..< n {
			v := engine_variant(intrinsics.volatile_load(&value))
			args := [1]gde.ConstTypePtr{&v}
			r: godot.Variant
			find_key_fn(&d, &args[0], &r, 1)
			sum += engine_int(&r)
		}
	case .FIND_KEY:
		for _ in 0 ..< n {
			r := Dictionary.find_key(&d, godot.variant(intrinsics.volatile_load(&value)))
			sum += godot.from_variant(i64, &r)
		}
	case .SET_CALL:
		for i in 0 ..< n {
			k, v := engine_variant(intrinsics.volatile_load(&at)), engine_variant(i)
			args := [2]gde.ConstTypePtr{&k, &v}
			r: u8
			set_fn(&d, &args[0], &r, 2)
			sum += i64(r)
		}
	case .SET:
		for i in 0 ..< n {
			sum += i64(Dictionary.set(&d, godot.variant(intrinsics.volatile_load(&at)), godot.variant(i)))
		}
	case .GET_OR_ADD_CALL:
		for _ in 0 ..< n {
			v := engine_variant(intrinsics.volatile_load(&at))
			args := [2]gde.ConstTypePtr{&v, &nothing}
			r: godot.Variant
			get_or_add_fn(&d, &args[0], &r, 2)
			sum += engine_int(&r)
		}
	case .GET_OR_ADD:
		for _ in 0 ..< n {
			r := Dictionary.get_or_add(&d, godot.variant(intrinsics.volatile_load(&at)), nothing)
			sum += godot.from_variant(i64, &r)
		}
	case .FILL_CALL:
		for _ in 0 ..< n {
			for i in 0 ..< i64(64) {
				k := engine_variant(intrinsics.volatile_load(&at) + i)
				args := [2]gde.ConstTypePtr{&k, &k}
				r: u8
				set_fn(&sd, &args[0], &r, 2)
			}
			sum += engine_size(.DICTIONARY, &sd)
			clear_fn(&sd, nil, nil, 0)
		}
	case .FILL:
		for _ in 0 ..< n {
			for i in 0 ..< i64(64) {
				k := godot.variant(intrinsics.volatile_load(&at) + i)
				Dictionary.set(&sd, k, k)
			}
			sum += Dictionary.size(&sd)
			Dictionary.clear(&sd)
		}
	case .ERASE_CALL:
		for i in 0 ..< n {
			k, v := engine_variant(intrinsics.volatile_load(&at)), engine_variant(i)
			args := [2]gde.ConstTypePtr{&k, &v}
			r: u8
			erase_fn(&d, &args[0], &r, 1)
			sum += i64(r)
			set_fn(&d, &args[0], &r, 2)
		}
	case .ERASE:
		for i in 0 ..< n {
			k := godot.variant(intrinsics.volatile_load(&at))
			sum += i64(Dictionary.erase(&d, k))
			Dictionary.set(&d, k, godot.variant(i))
		}
	case .DUPLICATE_CALL:
		for _ in 0 ..< n {
			deep := false
			args := [1]gde.ConstTypePtr{&deep}
			r: godot.Dictionary
			duplicate_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += engine_take(.DICTIONARY, &r)
		}
	case .DUPLICATE:
		for _ in 0 ..< n {
			r := Dictionary.duplicate(intrinsics.volatile_load(&ref), false)
			sum += Dictionary.size(&r)
			godot.destroy[.DICTIONARY](&r)
		}
	case .MERGE_CALL:
		for _ in 0 ..< n {
			overwrite := true
			args := [2]gde.ConstTypePtr{&sd, &overwrite}
			merge_fn(intrinsics.volatile_load(&ref), &args[0], nil, 2)
			sum += engine_size(.DICTIONARY, &d)
		}
	case .MERGE:
		for _ in 0 ..< n {
			Dictionary.merge(intrinsics.volatile_load(&ref), sd, true)
			sum += Dictionary.size(&d)
		}
	case .ASSIGN_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&d}
			assign_fn(&twin, &args[0], nil, 1)
			sum += engine_size(.DICTIONARY, &twin)
		}
	case .ASSIGN:
		for _ in 0 ..< n {
			Dictionary.assign(&twin, intrinsics.volatile_load(&ref)^)
			sum += Dictionary.size(&twin)
		}
	case .SORT_CALL:
		for i in 0 ..< n {
			k, v := engine_variant(intrinsics.volatile_load(&at)), engine_variant(i)
			args := [2]gde.ConstTypePtr{&k, &v}
			r: u8
			erase_fn(&d, &args[0], &r, 1)
			set_fn(&d, &args[0], &r, 2)
			sort_fn(&d, nil, nil, 0)
			sum += engine_size(.DICTIONARY, &d)
		}
	case .SORT:
		for i in 0 ..< n {
			k := godot.variant(intrinsics.volatile_load(&at))
			Dictionary.erase(&d, k)
			Dictionary.set(&d, k, godot.variant(i))
			Dictionary.sort(&d)
			sum += Dictionary.size(&d)
		}
	case .EQUAL_CALL:
		for _ in 0 ..< n {
			count := i64(0)
			args := [2]gde.ConstTypePtr{&twin, &count}
			r: bool
			equal_fn(intrinsics.volatile_load(&ref), &args[0], &r, 2)
			sum += i64(r)
		}
	case .EQUAL:
		for _ in 0 ..< n { sum += i64(Dictionary.recursive_equal(intrinsics.volatile_load(&ref), twin, 0)) }
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += sum
	return ns
}

// The Projection methods `projection_ns` times, paired the same way as Vector_Op.
Projection_Op :: enum i64 {
	INVERSE_CALL,     // the engine's Projection.inverse
	INVERSE,          // projection_inverse
	DETERMINANT_CALL, // the engine's Projection.determinant
	DETERMINANT,      // projection_determinant
	PLANE_CALL,       // the engine's Projection.get_projection_plane
	PLANE,            // projection_get_projection_plane
	PERSPECTIVE_CALL, // the engine's Projection.create_perspective
	PERSPECTIVE,      // projection_create_perspective
}

// Nanoseconds per `kind` round on a perspective projection reread through a volatile load each
// round, as in vector_ns. create_perspective rereads its field of view the same way.
projection_ns :: proc(self: ^Bench, kind: Projection_Op, n: i64) -> f64 {
	p := Projection.create_perspective(75, 16.0 / 9.0, 0.05, 4000, false)
	ref := &p
	fov, aspect, near, far := f64(75), f64(16.0 / 9.0), f64(0.05), f64(4000)
	flip := u8(0)
	plane := i64(godot.Projection_Planes.PLANE_LEFT)
	inverse_fn := godot.builtin_method(.PROJECTION, "inverse", 4212530932)
	determinant_fn := godot.builtin_method(.PROJECTION, "determinant", 466405837)
	plane_fn := godot.builtin_method(.PROJECTION, "get_projection_plane", 1551184160)
	perspective_fn := godot.builtin_method(.PROJECTION, "create_perspective", 390915442)
	sum: f32
	start := time.tick_now()
	switch kind {
	case .INVERSE_CALL:
		for _ in 0 ..< n {
			r: godot.Projection
			inverse_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += r.x.x
		}
	case .INVERSE:
		for _ in 0 ..< n { sum += Projection.inverse(intrinsics.volatile_load(&ref)).x.x }
	case .DETERMINANT_CALL:
		for _ in 0 ..< n {
			r: f64
			determinant_fn(intrinsics.volatile_load(&ref), nil, &r, 0)
			sum += f32(r)
		}
	case .DETERMINANT:
		for _ in 0 ..< n { sum += f32(Projection.determinant(intrinsics.volatile_load(&ref))) }
	case .PLANE_CALL:
		for _ in 0 ..< n {
			args := [1]gde.ConstTypePtr{&plane}
			r: godot.Plane
			plane_fn(intrinsics.volatile_load(&ref), &args[0], &r, 1)
			sum += r.d
		}
	case .PLANE:
		for _ in 0 ..< n { sum += Projection.get_projection_plane(intrinsics.volatile_load(&ref), plane).d }
	case .PERSPECTIVE_CALL:
		for _ in 0 ..< n {
			f := intrinsics.volatile_load(&fov)
			args := [5]gde.ConstTypePtr{&f, &aspect, &near, &far, &flip}
			r: godot.Projection
			perspective_fn(nil, &args[0], &r, 5)
			sum += r.x.x
		}
	case .PERSPECTIVE:
		for _ in 0 ..< n { sum += Projection.create_perspective(intrinsics.volatile_load(&fov), aspect, near, far, false).x.x }
	}
	ns := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns
}

// How many replaced methods gen_replaced.odin times, for bench.gd to list.
replaced_count :: proc(self: ^Bench) -> i64 {
	return len(replaced_benches)
}

// The name of replaced method `index`: the engine's, as "Vector2.angle", or the Odin proc's.
replaced_label :: proc(self: ^Bench, index: i64, engine: bool) -> godot.String {
	if index < 0 || index >= len(replaced_benches) { return {} }
	b := replaced_benches[index]
	return String.of(b.engine if engine else b.odin)
}

// Nanoseconds per call of replaced method `index` over `n` rounds, through the engine's ptrcall
// or through the Odin proc, on a value reread through a volatile load each round.
replaced_ns :: proc(self: ^Bench, index: i64, engine: bool, n: i64) -> f64 {
	if index < 0 || index >= len(replaced_benches) { return 0 }
	engine_tables_load()
	return replaced_benches[index].run(engine, n)
}

// Makes an active navigation map of one region, a square grid of `side` by `side` squares 1 unit
// a side on the xz plane, and returns it. It syncs on a later frame. Free with `nav_map_free`.
nav_map_make :: proc(self: ^Bench, side: i64) -> godot.RID {
	n := int(side)
	ns := NavigationServer3D.singleton()
	at := make([]godot.Vector3, (n + 1) * (n + 1))
	defer delete(at)
	for z in 0 ..= n { for x in 0 ..= n { at[z * (n + 1) + x] = {f32(x), 0, f32(z)} } }
	self.nav_mesh = godot.construct(godot.NavigationMesh)
	vs := godot.packed_of_vector3(at)
	NavigationMesh.set_vertices(self.nav_mesh, vs)
	godot.destroy[.PACKED_VECTOR3_ARRAY](&vs)
	v :: proc(x, z, n: int) -> i32 { return i32(z * (n + 1) + x) }
	for z in 0 ..< n {
		for x in 0 ..< n {
			// The winding NavigationMesh wants: from the far z edge to the near one.
			square := [4]i32{v(x, z + 1, n), v(x + 1, z + 1, n), v(x + 1, z, n), v(x, z, n)}
			p := godot.packed_of_int32(square[:])
			NavigationMesh.add_polygon(self.nav_mesh, p)
			godot.destroy[.PACKED_INT32_ARRAY](&p)
		}
	}
	polygons := NavigationMesh.get_polygon_count(self.nav_mesh)
	assert(polygons == i64(n * n), "nav_map_make: the mesh lost polygons")
	self.nav_map = NavigationServer3D.map_create(ns)
	NavigationServer3D.map_set_active(ns, self.nav_map, true)
	self.nav_region = NavigationServer3D.region_create(ns)
	NavigationServer3D.region_set_navigation_mesh(ns, self.nav_region, self.nav_mesh)
	NavigationServer3D.region_set_map(ns, self.nav_region, self.nav_map)
	self.nav_side = n
	return self.nav_map
}

// True once the map has synced with its region in it: the server syncs a region on a later frame
// than the map, so a map that has synced once may still be empty.
nav_map_ready :: proc(self: ^Bench) -> bool {
	ns := NavigationServer3D.singleton()
	if NavigationServer3D.map_get_iteration_id(ns, self.nav_map) == 0 { return false }
	half := f32(self.nav_side) / 2
	return NavigationServer3D.map_get_closest_point_owner(ns, self.nav_map, {half, 0, half}) == self.nav_region
}

nav_map_free :: proc(self: ^Bench) {
	ns := NavigationServer3D.singleton()
	NavigationServer3D.free_rid(ns, self.nav_region)
	NavigationServer3D.free_rid(ns, self.nav_map)
	godot.release(self.nav_mesh)
}

// Where path `i` of the path bench starts and ends on a grid `side` squares a side: from a square
// on the near edge to one on the far edge, across the grid.
nav_path_ends :: proc(i, side: int) -> (from, to: godot.Vector3) {
	x := f32(i % side) + 0.5
	return {x, 0, 0.5}, {f32(side) - x, 0, f32(side) - 0.5}
}

// Nanoseconds per path to find `count` paths across the map of `nav_map_make`, `n` rounds, summing
// their point counts: with `batch`, through `navigation_query_paths_3d`, one query object and one
// result object, with no metadata; else as the bindings give it, `map_get_path` per path.
nav_paths_ns :: proc(self: ^Bench, count: i64, batch: bool, n: i64) -> f64 {
	ns := NavigationServer3D.singleton()
	from := make([]godot.Vector3, count)
	to := make([]godot.Vector3, count)
	out := make([]godot.Nav_Path, count)
	// A path keeps a point per square edge it crosses: at most two per square of its row and column.
	points := make([]godot.Vector3, i64(4 * self.nav_side + 8) * count)
	defer delete(from)
	defer delete(to)
	defer delete(out)
	defer delete(points)
	for i in 0 ..< int(count) { from[i], to[i] = nav_path_ends(i, self.nav_side) }
	query := godot.construct(godot.NavigationPathQueryParameters3D)
	defer godot.release(query)
	result := godot.construct(godot.NavigationPathQueryResult3D)
	defer godot.release(result)
	NavigationPathQueryParameters3D.set_map(query, self.nav_map)
	NavigationPathQueryParameters3D.set_metadata_flags(query, 0)
	sum: int
	start := time.tick_now()
	for _ in 0 ..< n {
		if batch {
			sum += godot.navigation_query_paths_3d(query, result, from, to, points, out)
		} else {
			for f, i in from {
				path := NavigationServer3D.map_get_path(ns, self.nav_map, f, to[i], true, 1)
				sum += len(godot.packed_read_vector3(&path))
				godot.destroy[.PACKED_VECTOR3_ARRAY](&path)
			}
		}
	}
	ns_per := f64(time.tick_since(start)) / f64(n * count)
	self.total += i64(sum)
	return ns_per
}

// Where agent `i` of the agent bench stands: rows of 100 on the xz plane, 1.2 units apart, so each
// agent of radius 0.5 has neighbors close enough to avoid.
agent_spot :: proc(self: ^Bench, i: i64) -> godot.Vector3 {
	return {f32(i % 100) * 1.2, 0, f32(i / 100) * 1.2}
}

// Makes `count` avoidance agents on `map_`, at `agent_spot`. With `logged`, through
// `navigation_agents_make_3d`, writing their safe velocities to the bench; else bare, with avoidance
// on and no callback, for the caller to give one or none. Free with `agent_free`.
agent_make :: proc(self: ^Bench, map_: godot.RID, count: i64, logged: bool) {
	n := int(count)
	resize(&self.agent_rids, n)
	resize(&self.agent_at, n)
	resize(&self.agent_wants, n)
	for &p, i in self.agent_at { p = agent_spot(self, i64(i)) }
	self.agent_owned = true
	if logged {
		self.agent_velocities = make([]godot.Vector3, n)
		self.agent_sink = {velocities = self.agent_velocities}
		godot.navigation_agents_make_3d(map_, self.agent_at[:], 0.5, 2, &self.agent_sink, self.agent_rids[:])
		return
	}
	ns := NavigationServer3D.singleton()
	for &a, i in self.agent_rids {
		a = NavigationServer3D.agent_create(ns)
		NavigationServer3D.agent_set_radius(ns, a, 0.5)
		NavigationServer3D.agent_set_max_speed(ns, a, 2)
		NavigationServer3D.agent_set_position(ns, a, self.agent_at[i])
		NavigationServer3D.agent_set_avoidance_enabled(ns, a, true)
		NavigationServer3D.agent_set_map(ns, a, map_)
	}
}

// Takes a NavigationAgent3D's agent as the bench's next one, at the next `agent_spot`, which its
// node must stand at. The node frees it.
agent_adopt :: proc(self: ^Bench, agent: godot.RID) {
	append(&self.agent_at, agent_spot(self, i64(len(self.agent_rids))))
	append(&self.agent_rids, agent)
	append(&self.agent_wants, godot.Vector3{})
}

agent_rid :: proc(self: ^Bench, i: i64) -> godot.RID {
	return self.agent_rids[i]
}

// Gives every agent the velocity it wants this tick, along x, each row of 100 turning about every
// 20 ticks and its neighbors the other way, so the crowd keeps pressing on itself.
agent_push :: proc(self: ^Bench, tick: i64) {
	for &w, i in self.agent_wants { w = {1 if (i64(i) + tick / 20) % 2 == 0 else -1, 0, 0} }
	godot.navigation_agents_set_3d(self.agent_rids[:], self.agent_at[:], self.agent_wants[:])
}

// The callbacks written since the last drain, the velocities they wrote summed into the total.
agent_drain :: proc(self: ^Bench) -> i64 {
	for v in self.agent_velocities { self.total += i64(v.x * 1000) }
	n := i64(self.agent_sink.written)
	self.agent_sink.written = 0
	return n
}

agent_free :: proc(self: ^Bench) {
	if self.agent_owned { godot.navigation_agents_free_3d(self.agent_rids[:]) }
	delete(self.agent_velocities)
	self.agent_velocities = nil
	clear(&self.agent_rids)
	clear(&self.agent_at)
	clear(&self.agent_wants)
}

// Nanoseconds per bone for `n` rounds over every bone of `skeleton`, through skeletons.odin: with
// `write`, setting each bone's position, rotation and scale; without, reading each global pose. The
// poses written are the ones skeleton_bench.gd writes from GDScript.
skeleton_ns :: proc(self: ^Bench, skeleton: godot.Skeleton3D, write: bool, n: i64) -> f64 {
	bones := int(Skeleton3D.get_bone_count(skeleton))
	positions := make([]godot.Vector3, bones)
	rotations := make([]godot.Quaternion, bones)
	scales := make([]godot.Vector3, bones)
	globals := make([]godot.Transform3D, bones)
	defer delete(positions)
	defer delete(rotations)
	defer delete(scales)
	defer delete(globals)
	for i in 0 ..< bones {
		positions[i] = {0, 0.1, 0}
		rotations[i] = Quaternion.from_euler({0, 0, 0.01 * f32(i)})
		scales[i] = {1, 1, 1}
	}
	sum: f32
	start := time.tick_now()
	for _ in 0 ..< n {
		if write {
			godot.skeleton_set_bone_positions(skeleton, 0, positions)
			godot.skeleton_set_bone_rotations(skeleton, 0, rotations)
			godot.skeleton_set_bone_scales(skeleton, 0, scales)
		} else {
			godot.skeleton_get_bone_global_poses(skeleton, 0, globals)
			sum += globals[bones - 1].origin.y
		}
	}
	ns_per := f64(time.tick_since(start)) / f64(n * i64(bones))
	self.total += i64(sum)
	return ns_per
}

// Nanoseconds per bone to write every Bone2D of `skeleton` a position, a rotation and a scale through
// bones_set_positions_2d, _rotations_2d and _scales_2d, the bones resolved once before the clock.
skeleton_2d_ns :: proc(self: ^Bench, skeleton: godot.Skeleton2D, n: i64) -> f64 {
	count := int(Skeleton2D.get_bone_count(skeleton))
	bones := make([]godot.Bone2D, count)
	positions := make([]godot.Vector2, count)
	rotations := make([]f32, count)
	scales := make([]godot.Vector2, count)
	defer delete(bones)
	defer delete(positions)
	defer delete(rotations)
	defer delete(scales)
	godot.skeleton_get_bone_nodes_2d(skeleton, 0, bones)
	for i in 0 ..< count {
		positions[i] = {0, 10}
		rotations[i] = 0.01 * f32(i)
		scales[i] = {1, 1}
	}
	start := time.tick_now()
	for _ in 0 ..< n {
		godot.bones_set_positions_2d(bones, positions)
		godot.bones_set_rotations_2d(bones, rotations)
		godot.bones_set_scales_2d(bones, scales)
	}
	return f64(time.tick_since(start)) / f64(n * i64(count))
}

// The scalar utility functions `utility_ns` times: each engine call through its utility function
// pointer, then the generated utility_<name> of the same, which godot/utility.odin computes.
Utility_Op :: enum i64 {
	SIN_CALL, // the engine's sin
	SIN,
	ASIN_CALL, // the engine's asin
	ASIN,
	ATAN2_CALL, // the engine's atan2
	ATAN2,
	FPOSMOD_CALL, // the engine's fposmod
	FPOSMOD,
	POSMOD_CALL, // the engine's posmod
	POSMOD,
	FLOORI_CALL, // the engine's floori
	FLOORI,
	SNAPPEDF_CALL, // the engine's snappedf
	SNAPPEDF,
	POW_CALL, // the engine's pow
	POW,
	EASE_CALL, // the engine's ease
	EASE,
	STEP_DECIMALS_CALL, // the engine's step_decimals
	STEP_DECIMALS,
	CUBIC_INTERPOLATE_IN_TIME_CALL, // the engine's cubic_interpolate_in_time
	CUBIC_INTERPOLATE_IN_TIME,
	CUBIC_INTERPOLATE_ANGLE_CALL, // the engine's cubic_interpolate_angle
	CUBIC_INTERPOLATE_ANGLE,
	BEZIER_INTERPOLATE_CALL, // the engine's bezier_interpolate
	BEZIER_INTERPOLATE,
	SMOOTHSTEP_CALL, // the engine's smoothstep
	SMOOTHSTEP,
	ROTATE_TOWARD_CALL, // the engine's rotate_toward
	ROTATE_TOWARD,
	WRAPF_CALL, // the engine's wrapf
	WRAPF,
	WRAPI_CALL, // the engine's wrapi
	WRAPI,
	PINGPONG_CALL, // the engine's pingpong
	PINGPONG,
	CLAMPF_CALL, // the engine's clampf
	CLAMPF,
	NEAREST_PO2_CALL, // the engine's nearest_po2
	NEAREST_PO2,
	IS_EQUAL_APPROX_CALL, // the engine's is_equal_approx
	IS_EQUAL_APPROX,
}

// Nanoseconds per `kind` round, the arguments reread through a volatile load each round: eight
// floats and three ints, mixed in sign and size so no branch of a clamp settles.
utility_ns :: proc(self: ^Bench, kind: Utility_Op, n: i64) -> f64 {
	xs := [8]f64{0.7, 2.3, -1.1, 3.4, 0.35, 1.5, -0.5, 2.0}
	ns := [3]i64{-37, 10, 100}
	xp, np := &xs, &ns
	name, hash := cstring(""), i64(0)
	switch kind {
	case .SIN_CALL, .SIN: name, hash = "sin", 2140049587
	case .ASIN_CALL, .ASIN: name, hash = "asin", 2140049587
	case .ATAN2_CALL, .ATAN2: name, hash = "atan2", 92296394
	case .FPOSMOD_CALL, .FPOSMOD: name, hash = "fposmod", 92296394
	case .POSMOD_CALL, .POSMOD: name, hash = "posmod", 3133453818
	case .FLOORI_CALL, .FLOORI: name, hash = "floori", 2780425386
	case .SNAPPEDF_CALL, .SNAPPEDF: name, hash = "snappedf", 92296394
	case .POW_CALL, .POW: name, hash = "pow", 92296394
	case .EASE_CALL, .EASE: name, hash = "ease", 92296394
	case .STEP_DECIMALS_CALL, .STEP_DECIMALS: name, hash = "step_decimals", 2780425386
	case .CUBIC_INTERPOLATE_IN_TIME_CALL, .CUBIC_INTERPOLATE_IN_TIME: name, hash = "cubic_interpolate_in_time", 388121036
	case .CUBIC_INTERPOLATE_ANGLE_CALL, .CUBIC_INTERPOLATE_ANGLE: name, hash = "cubic_interpolate_angle", 1090965791
	case .BEZIER_INTERPOLATE_CALL, .BEZIER_INTERPOLATE: name, hash = "bezier_interpolate", 1090965791
	case .SMOOTHSTEP_CALL, .SMOOTHSTEP: name, hash = "smoothstep", 998901048
	case .ROTATE_TOWARD_CALL, .ROTATE_TOWARD: name, hash = "rotate_toward", 998901048
	case .WRAPF_CALL, .WRAPF: name, hash = "wrapf", 998901048
	case .WRAPI_CALL, .WRAPI: name, hash = "wrapi", 650295447
	case .PINGPONG_CALL, .PINGPONG: name, hash = "pingpong", 92296394
	case .CLAMPF_CALL, .CLAMPF: name, hash = "clampf", 998901048
	case .NEAREST_PO2_CALL, .NEAREST_PO2: name, hash = "nearest_po2", 2157319888
	case .IS_EQUAL_APPROX_CALL, .IS_EQUAL_APPROX: name, hash = "is_equal_approx", 1400789633
	}
	fn := godot.utility_function(name, hash)
	sum: f64
	start := time.tick_now()
	switch kind {
	case .SIN_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [1]gde.ConstTypePtr{&x[0]}
			r: f64
			fn(&r, &args[0], 1)
			sum += r
		}
	case .SIN:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_sin(x[0])
		}
	case .ASIN_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [1]gde.ConstTypePtr{&x[0]}
			r: f64
			fn(&r, &args[0], 1)
			sum += r
		}
	case .ASIN:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_asin(x[0])
		}
	case .ATAN2_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [2]gde.ConstTypePtr{&x[0], &x[1]}
			r: f64
			fn(&r, &args[0], 2)
			sum += r
		}
	case .ATAN2:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_atan2(x[0], x[1])
		}
	case .FPOSMOD_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [2]gde.ConstTypePtr{&x[0], &x[1]}
			r: f64
			fn(&r, &args[0], 2)
			sum += r
		}
	case .FPOSMOD:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_fposmod(x[0], x[1])
		}
	case .POSMOD_CALL:
		for _ in 0 ..< n {
			m := intrinsics.volatile_load(&np)^
			args := [2]gde.ConstTypePtr{&m[0], &m[1]}
			r: i64
			fn(&r, &args[0], 2)
			sum += f64(r)
		}
	case .POSMOD:
		for _ in 0 ..< n {
			m := intrinsics.volatile_load(&np)^
			sum += f64(godot.utility_posmod(m[0], m[1]))
		}
	case .FLOORI_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [1]gde.ConstTypePtr{&x[0]}
			r: i64
			fn(&r, &args[0], 1)
			sum += f64(r)
		}
	case .FLOORI:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += f64(godot.utility_floori(x[0]))
		}
	case .SNAPPEDF_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [2]gde.ConstTypePtr{&x[0], &x[1]}
			r: f64
			fn(&r, &args[0], 2)
			sum += r
		}
	case .SNAPPEDF:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_snappedf(x[0], x[1])
		}
	case .POW_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [2]gde.ConstTypePtr{&x[0], &x[1]}
			r: f64
			fn(&r, &args[0], 2)
			sum += r
		}
	case .POW:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_pow(x[0], x[1])
		}
	case .EASE_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [2]gde.ConstTypePtr{&x[0], &x[1]}
			r: f64
			fn(&r, &args[0], 2)
			sum += r
		}
	case .EASE:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_ease(x[0], x[1])
		}
	case .STEP_DECIMALS_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [1]gde.ConstTypePtr{&x[0]}
			r: i64
			fn(&r, &args[0], 1)
			sum += f64(r)
		}
	case .STEP_DECIMALS:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += f64(godot.utility_step_decimals(x[0]))
		}
	case .CUBIC_INTERPOLATE_IN_TIME_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [8]gde.ConstTypePtr{&x[0], &x[1], &x[2], &x[3], &x[4], &x[5], &x[6], &x[7]}
			r: f64
			fn(&r, &args[0], 8)
			sum += r
		}
	case .CUBIC_INTERPOLATE_IN_TIME:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_cubic_interpolate_in_time(x[0], x[1], x[2], x[3], x[4], x[5], x[6], x[7])
		}
	case .CUBIC_INTERPOLATE_ANGLE_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [5]gde.ConstTypePtr{&x[0], &x[1], &x[2], &x[3], &x[4]}
			r: f64
			fn(&r, &args[0], 5)
			sum += r
		}
	case .CUBIC_INTERPOLATE_ANGLE:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_cubic_interpolate_angle(x[0], x[1], x[2], x[3], x[4])
		}
	case .BEZIER_INTERPOLATE_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [5]gde.ConstTypePtr{&x[0], &x[1], &x[2], &x[3], &x[4]}
			r: f64
			fn(&r, &args[0], 5)
			sum += r
		}
	case .BEZIER_INTERPOLATE:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_bezier_interpolate(x[0], x[1], x[2], x[3], x[4])
		}
	case .SMOOTHSTEP_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [3]gde.ConstTypePtr{&x[0], &x[1], &x[2]}
			r: f64
			fn(&r, &args[0], 3)
			sum += r
		}
	case .SMOOTHSTEP:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_smoothstep(x[0], x[1], x[2])
		}
	case .ROTATE_TOWARD_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [3]gde.ConstTypePtr{&x[0], &x[1], &x[2]}
			r: f64
			fn(&r, &args[0], 3)
			sum += r
		}
	case .ROTATE_TOWARD:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_rotate_toward(x[0], x[1], x[2])
		}
	case .WRAPF_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [3]gde.ConstTypePtr{&x[0], &x[1], &x[2]}
			r: f64
			fn(&r, &args[0], 3)
			sum += r
		}
	case .WRAPF:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_wrapf(x[0], x[1], x[2])
		}
	case .WRAPI_CALL:
		for _ in 0 ..< n {
			m := intrinsics.volatile_load(&np)^
			args := [3]gde.ConstTypePtr{&m[0], &m[1], &m[2]}
			r: i64
			fn(&r, &args[0], 3)
			sum += f64(r)
		}
	case .WRAPI:
		for _ in 0 ..< n {
			m := intrinsics.volatile_load(&np)^
			sum += f64(godot.utility_wrapi(m[0], m[1], m[2]))
		}
	case .PINGPONG_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [2]gde.ConstTypePtr{&x[0], &x[1]}
			r: f64
			fn(&r, &args[0], 2)
			sum += r
		}
	case .PINGPONG:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_pingpong(x[0], x[1])
		}
	case .CLAMPF_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [3]gde.ConstTypePtr{&x[0], &x[1], &x[2]}
			r: f64
			fn(&r, &args[0], 3)
			sum += r
		}
	case .CLAMPF:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += godot.utility_clampf(x[0], x[1], x[2])
		}
	case .NEAREST_PO2_CALL:
		for _ in 0 ..< n {
			m := intrinsics.volatile_load(&np)^
			args := [1]gde.ConstTypePtr{&m[0]}
			r: i64
			fn(&r, &args[0], 1)
			sum += f64(r)
		}
	case .NEAREST_PO2:
		for _ in 0 ..< n {
			m := intrinsics.volatile_load(&np)^
			sum += f64(godot.utility_nearest_po2(m[0]))
		}
	case .IS_EQUAL_APPROX_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			args := [2]gde.ConstTypePtr{&x[0], &x[1]}
			r: u8
			fn(&r, &args[0], 2)
			sum += f64(r)
		}
	case .IS_EQUAL_APPROX:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&xp)^
			sum += f64(u8(godot.utility_is_equal_approx(x[0], x[1])))
		}
	}
	ns_per := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sum)
	return ns_per
}

// The Variant utility functions `variant_utility_ns` times: each engine call through its utility
// function pointer, then the generated utility_<name> of the same, which godot/utility_variant.odin
// computes.
Variant_Utility_Op :: enum i64 {
	FLOOR_CALL, // the engine's floor of a float
	FLOOR,
	LERP_CALL, // the engine's lerp of two Vector3 by a float
	LERP,
	CLAMP_CALL, // the engine's clamp of three ints
	CLAMP,
	MAX_CALL, // the engine's max of three floats
	MAX,
	WRAP_CALL, // the engine's wrap of three ints
	WRAP,
	SNAPPED_CALL, // the engine's snapped of a Vector2 by a Vector2
	SNAPPED,
	TYPEOF_CALL, // the engine's typeof of a Vector3
	TYPEOF,
	IS_SAME_CALL, // the engine's is_same of two equal Vector3
	IS_SAME,
	IS_INSTANCE_VALID_CALL, // the engine's is_instance_valid of this Bench
	IS_INSTANCE_VALID,
	TYPE_STRING_CALL, // the engine's type_string of TYPE_VECTOR3, its String destroyed each round
	TYPE_STRING,
	STR_FLOAT_CALL, // the engine's str of a fractional float, its String destroyed each round
	STR_FLOAT,
	STR_VECTOR3_CALL, // the engine's str of a Vector3
	STR_VECTOR3,
	STR_ARRAY_CALL, // the engine's str of [1, "a", 2.5]
	STR_ARRAY,
	CONVERT_INT_CALL, // the engine's type_convert of a float to TYPE_INT
	CONVERT_INT,
	CONVERT_VECTOR_CALL, // the engine's type_convert of a Vector2i to TYPE_VECTOR3
	CONVERT_VECTOR,
	CONVERT_ARRAY_CALL, // the engine's type_convert of a PackedInt32Array of 3 to TYPE_ARRAY, its Array destroyed each round
	CONVERT_ARRAY,
	VAR_FLOAT_CALL, // the engine's var_to_str of a fractional float, its String destroyed each round
	VAR_FLOAT,
	VAR_VECTOR3_CALL, // the engine's var_to_str of a Vector3
	VAR_VECTOR3,
	VAR_DICTIONARY_CALL, // the engine's var_to_str of {"b": 2.5, "a": 1}
	VAR_DICTIONARY,
	PARSE_FLOAT_CALL, // the engine's str_to_var of "-2.375", its Variant destroyed each round
	PARSE_FLOAT,
	PARSE_VECTOR3_CALL, // the engine's str_to_var of "Vector3(1.5, -2, 0.25)"
	PARSE_VECTOR3,
	PARSE_DICTIONARY_CALL, // the engine's str_to_var of what var_to_str writes for {"b": 2.5, "a": 1}
	PARSE_DICTIONARY,
	HASH_VECTOR3_CALL, // the engine's hash of a Vector3
	HASH_VECTOR3,
	HASH_BYTES_CALL, // the engine's hash of a PackedByteArray of 64 bytes
	HASH_BYTES,
	HASH_ARRAY_CALL, // the engine's hash of an Array of 8 Vector2
	HASH_ARRAY,
	BYTES_VECTOR3_CALL, // the engine's var_to_bytes of a Vector3, its PackedByteArray destroyed each round
	BYTES_VECTOR3,
	BYTES_STRING_CALL, // the engine's var_to_bytes of a String of 33 ASCII characters
	BYTES_STRING,
	BYTES_DICTIONARY_CALL, // the engine's var_to_bytes of {"b": 2.5, "a": 1}
	BYTES_DICTIONARY,
	UNBYTES_VECTOR3_CALL, // the engine's bytes_to_var of what var_to_bytes writes for the Vector3
	UNBYTES_VECTOR3,
	UNBYTES_STRING_CALL, // the engine's bytes_to_var of what var_to_bytes writes for the String
	UNBYTES_STRING,
	UNBYTES_DICTIONARY_CALL, // the engine's bytes_to_var of what var_to_bytes writes for the Dictionary
	UNBYTES_DICTIONARY,
	GET_PACKED_CALL, // the engine's variant_get_indexed of [3] on a PackedFloat32Array of 8
	GET_PACKED,
	GET_ARRAY_CALL, // the engine's variant_get_indexed of [-2] on an Array of 8 floats
	GET_ARRAY,
	SET_PACKED_CALL, // the engine's variant_set_indexed of [3] = 2.5 on the PackedFloat32Array
	SET_PACKED,
	BOOLEANIZE_CALL, // the engine's variant_booleanize of a String
	BOOLEANIZE,
	CAN_CONVERT_CALL, // the engine's variant_can_convert_strict from String to int
	CAN_CONVERT,
	HAS_MEMBER_CALL, // the engine's variant_has_member of Vector2 for "y"
	HAS_MEMBER,
	GET_NAMED_CALL, // the engine's variant_get_named of Vector2 for "y"
	GET_NAMED,
	SET_NAMED_CALL, // the engine's variant_set_named of Color for "r8" to 200
	SET_NAMED,
	GET_NAMED_DICTIONARY_CALL, // the engine's variant_get_named of a Dictionary of 8 String keys for "y"
	GET_NAMED_DICTIONARY,
	HAS_KEY_CALL, // the engine's variant_has_key of a Dictionary of 8 String keys for "y"
	HAS_KEY,
	DUPLICATE_ARRAY_CALL, // the engine's variant_duplicate, shallow, of an Array of 8 floats
	DUPLICATE_ARRAY,
	DUPLICATE_DICTIONARY_CALL, // the engine's variant_duplicate, shallow, of a Dictionary of 8 String keys
	DUPLICATE_DICTIONARY,
	DUPLICATE_STRING_CALL, // the engine's variant_duplicate of a String
	DUPLICATE_STRING,
	EVAL_ADD_CALL, // the engine's variant_evaluate of int 7 + int 35
	EVAL_ADD,
	EVAL_MULTIPLY_CALL, // the engine's variant_evaluate of float 2.5 * int 4
	EVAL_MULTIPLY,
	EVAL_LESS_CALL, // the engine's variant_evaluate of float 0.7 < float 2.3
	EVAL_LESS,
	EVAL_EQUAL_CALL, // the engine's variant_evaluate of int 4 == float 4.0
	EVAL_EQUAL,
	EVAL_VECTOR_ADD_CALL, // the engine's variant_evaluate of Vector2 + Vector2
	EVAL_VECTOR_ADD,
	EVAL_VECTOR_SCALE_CALL, // the engine's variant_evaluate of Vector3 * float 0.5
	EVAL_VECTOR_SCALE,
	EVAL_VECTOR_LESS_CALL, // the engine's variant_evaluate of Vector2i < Vector2i, equal first components
	EVAL_VECTOR_LESS,
	EVAL_STRING_ADD_CALL, // the engine's variant_evaluate of String + String
	EVAL_STRING_ADD,
	EVAL_STRING_EQUAL_CALL, // the engine's variant_evaluate of String == StringName, equal text
	EVAL_STRING_EQUAL,
	EVAL_STRING_IN_CALL, // the engine's variant_evaluate of "b" in String
	EVAL_STRING_IN,
}

// Nanoseconds per `kind` round, the Variant arguments reread through a volatile load each round.
// Every argument and result but the Array of type_convert and a String sum holds its value in place,
// so neither side destroys one; the result's first payload word feeds the sink.
variant_utility_ns :: proc(self: ^Bench, kind: Variant_Utility_Op, n: i64) -> f64 {
	engine_tables_load()
	vs: [3]godot.Variant
	text: godot.String
	count := 0
	name, hash := cstring(""), i64(0)
	t := i64(gde.VariantType.VECTOR3)
	switch kind {
	case .FLOOR_CALL, .FLOOR:
		vs, count, name, hash = {godot.variant(f64(-2.3)), {}, {}}, 1, "floor", 4776452
	case .LERP_CALL, .LERP:
		vs = {godot.variant(godot.Vector3{1, 2, 3}), godot.variant(godot.Vector3{-4, 5, 0.5}), godot.variant(f64(0.25))}
		count, name, hash = 3, "lerp", 3389874542
	case .CLAMP_CALL, .CLAMP:
		vs, count, name, hash = {godot.variant(i64(37)), godot.variant(i64(-10)), godot.variant(i64(20))}, 3, "clamp", 3389874542
	case .MAX_CALL, .MAX:
		vs, count, name, hash = {godot.variant(f64(0.7)), godot.variant(f64(2.3)), godot.variant(f64(-1.1))}, 3, "max", 3896050336
	case .WRAP_CALL, .WRAP:
		vs, count, name, hash = {godot.variant(i64(-37)), godot.variant(i64(10)), godot.variant(i64(100))}, 3, "wrap", 3389874542
	case .SNAPPED_CALL, .SNAPPED:
		vs = {godot.variant(godot.Vector2{1.37, -2.61}), godot.variant(godot.Vector2{0.25, 0.5}), {}}
		count, name, hash = 2, "snapped", 459914704
	case .TYPEOF_CALL, .TYPEOF:
		vs, count, name, hash = {godot.variant(godot.Vector3{1, 2, 3}), {}, {}}, 1, "typeof", 326422594
	case .IS_SAME_CALL, .IS_SAME:
		vs = {godot.variant(godot.Vector3{1, 2, 3}), godot.variant(godot.Vector3{1, 2, 3}), {}}
		count, name, hash = 2, "is_same", 1409423524
	case .IS_INSTANCE_VALID_CALL, .IS_INSTANCE_VALID:
		vs, count, name, hash = {godot.variant(self), {}, {}}, 1, "is_instance_valid", 996128841
	case .TYPE_STRING_CALL, .TYPE_STRING:
		count, name, hash = 1, "type_string", 942708242
	case .STR_FLOAT_CALL, .STR_FLOAT:
		vs, count, name, hash = {godot.variant(f64(-2.375)), {}, {}}, 1, "str", 32569176
	case .STR_VECTOR3_CALL, .STR_VECTOR3:
		vs, count, name, hash = {godot.variant(godot.Vector3{1.5, -2, 0.25}), {}, {}}, 1, "str", 32569176
	case .STR_ARRAY_CALL, .STR_ARRAY:
		a := Array.new()
		text := godot.variant("a")
		Array.push_back(&a, godot.variant(i64(1)))
		Array.push_back(&a, text)
		Array.push_back(&a, godot.variant(f64(2.5)))
		gde.variant_destroy(&text)
		vs, count, name, hash = {godot.variant(a), {}, {}}, 1, "str", 32569176
		Array.destroy(&a)
	case .CONVERT_INT_CALL, .CONVERT_INT:
		vs, count, name, hash = {godot.variant(f64(-2.75)), {}, {}}, 2, "type_convert", 2453062746
		t = i64(gde.VariantType.INT)
	case .CONVERT_VECTOR_CALL, .CONVERT_VECTOR:
		vs, count, name, hash = {godot.variant(godot.Vector2i{3, -4}), {}, {}}, 2, "type_convert", 2453062746
		t = i64(gde.VariantType.VECTOR3)
	case .CONVERT_ARRAY_CALL, .CONVERT_ARRAY:
		p := PackedInt32Array.new()
		PackedInt32Array.push_back(&p, 1)
		PackedInt32Array.push_back(&p, 2)
		PackedInt32Array.push_back(&p, 3)
		vs, count, name, hash = {godot.variant(p), {}, {}}, 2, "type_convert", 2453062746
		t = i64(gde.VariantType.ARRAY)
		godot.destroy[.PACKED_INT32_ARRAY](&p)
	case .VAR_FLOAT_CALL, .VAR_FLOAT:
		vs, count, name, hash = {godot.variant(f64(-2.375)), {}, {}}, 1, "var_to_str", 866625479
	case .VAR_VECTOR3_CALL, .VAR_VECTOR3:
		vs, count, name, hash = {godot.variant(godot.Vector3{1.5, -2, 0.25}), {}, {}}, 1, "var_to_str", 866625479
	case .VAR_DICTIONARY_CALL, .VAR_DICTIONARY:
		d := Dictionary.new()
		k, x := godot.variant("b"), godot.variant(f64(2.5))
		Dictionary.set(&d, k, x)
		gde.variant_destroy(&k)
		k, x = godot.variant("a"), godot.variant(i64(1))
		Dictionary.set(&d, k, x)
		gde.variant_destroy(&k)
		vs, count, name, hash = {godot.variant(d), {}, {}}, 1, "var_to_str", 866625479
		Dictionary.destroy(&d)
	case .PARSE_FLOAT_CALL, .PARSE_FLOAT:
		text, count, name, hash = String.of("-2.375"), 1, "str_to_var", 1891498491
	case .PARSE_VECTOR3_CALL, .PARSE_VECTOR3:
		text, count, name, hash = String.of("Vector3(1.5, -2, 0.25)"), 1, "str_to_var", 1891498491
	case .PARSE_DICTIONARY_CALL, .PARSE_DICTIONARY:
		text, count, name, hash = String.of("{\n\"b\": 2.5,\n\"a\": 1\n}"), 1, "str_to_var", 1891498491
	case .HASH_VECTOR3_CALL, .HASH_VECTOR3:
		vs, count, name, hash = {godot.variant(godot.Vector3{1.5, -2, 0.25}), {}, {}}, 1, "hash", 326422594
	case .HASH_BYTES_CALL, .HASH_BYTES:
		p := PackedByteArray.new()
		for i in 0 ..< 64 { PackedByteArray.push_back(&p, i64(i * 37 + 11) & 255) }
		vs, count, name, hash = {godot.variant(p), {}, {}}, 1, "hash", 326422594
		godot.destroy[.PACKED_BYTE_ARRAY](&p)
	case .HASH_ARRAY_CALL, .HASH_ARRAY:
		a := Array.new()
		for i in 0 ..< 8 {
			x := godot.variant(godot.Vector2{f32(i) * 0.5, -f32(i)})
			Array.push_back(&a, x)
		}
		vs, count, name, hash = {godot.variant(a), {}, {}}, 1, "hash", 326422594
		Array.destroy(&a)
	case .BYTES_VECTOR3_CALL, .BYTES_VECTOR3, .UNBYTES_VECTOR3_CALL, .UNBYTES_VECTOR3:
		vs, count, name, hash = {godot.variant(godot.Vector3{1.5, -2, 0.25}), {}, {}}, 1, "var_to_bytes", 2947269930
	case .BYTES_STRING_CALL, .BYTES_STRING, .UNBYTES_STRING_CALL, .UNBYTES_STRING:
		vs = {godot.variant("the quick brown fox jumps over it"), {}, {}}
		count, name, hash = 1, "var_to_bytes", 2947269930
	case .BYTES_DICTIONARY_CALL, .BYTES_DICTIONARY, .UNBYTES_DICTIONARY_CALL, .UNBYTES_DICTIONARY:
		d := Dictionary.new()
		k, x := godot.variant("b"), godot.variant(f64(2.5))
		Dictionary.set(&d, k, x)
		gde.variant_destroy(&k)
		k, x = godot.variant("a"), godot.variant(i64(1))
		Dictionary.set(&d, k, x)
		gde.variant_destroy(&k)
		vs, count, name, hash = {godot.variant(d), {}, {}}, 1, "var_to_bytes", 2947269930
		Dictionary.destroy(&d)
	case .GET_PACKED_CALL, .GET_PACKED, .SET_PACKED_CALL, .SET_PACKED:
		p := PackedFloat32Array.new()
		for i in 0 ..< 8 { PackedFloat32Array.push_back(&p, f64(i) * 0.5) }
		vs = {godot.variant(p), godot.variant(f64(2.5)), {}}
		godot.destroy[.PACKED_FLOAT32_ARRAY](&p)
	case .GET_ARRAY_CALL, .GET_ARRAY, .DUPLICATE_ARRAY_CALL, .DUPLICATE_ARRAY:
		a := Array.new()
		for i in 0 ..< 8 {
			x := godot.variant(f64(i) * 0.5)
			Array.push_back(&a, x)
		}
		vs = {godot.variant(a), {}, {}}
		Array.destroy(&a)
	case .BOOLEANIZE_CALL, .BOOLEANIZE:
		vs = {godot.variant("not empty"), {}, {}}
	case .CAN_CONVERT_CALL, .CAN_CONVERT, .HAS_MEMBER_CALL, .HAS_MEMBER:
	case .GET_NAMED_CALL, .GET_NAMED:
		vs = {godot.variant(godot.Vector2{1.5, -2}), {}, {}}
	case .SET_NAMED_CALL, .SET_NAMED:
		vs = {godot.variant(godot.Color{0.25, 0.5, 1, 0.75}), godot.variant(i64(200)), {}}
	case .GET_NAMED_DICTIONARY_CALL, .GET_NAMED_DICTIONARY, .HAS_KEY_CALL, .HAS_KEY, .DUPLICATE_DICTIONARY_CALL,
	     .DUPLICATE_DICTIONARY:
		d := Dictionary.new()
		for key in ([?]string{"a", "b", "c", "d", "e", "f", "x", "y"}) {
			Dictionary.set(&d, godot.variant(key), godot.variant(f64(len(key))))
		}
		vs = {godot.variant(d), godot.variant("y"), {}}
		Dictionary.destroy(&d)
	case .DUPLICATE_STRING_CALL, .DUPLICATE_STRING:
		vs = {godot.variant("a String of some length"), {}, {}}
	case .EVAL_ADD_CALL, .EVAL_ADD:
		vs = {godot.variant(i64(7)), godot.variant(i64(35)), {}}
	case .EVAL_MULTIPLY_CALL, .EVAL_MULTIPLY:
		vs = {godot.variant(f64(2.5)), godot.variant(i64(4)), {}}
	case .EVAL_LESS_CALL, .EVAL_LESS:
		vs = {godot.variant(f64(0.7)), godot.variant(f64(2.3)), {}}
	case .EVAL_EQUAL_CALL, .EVAL_EQUAL:
		vs = {godot.variant(i64(4)), godot.variant(f64(4)), {}}
	case .EVAL_VECTOR_ADD_CALL, .EVAL_VECTOR_ADD:
		vs = {godot.variant(godot.Vector2{1.5, -2}), godot.variant(godot.Vector2{0.25, 8}), {}}
	case .EVAL_VECTOR_SCALE_CALL, .EVAL_VECTOR_SCALE:
		vs = {godot.variant(godot.Vector3{1.5, -2, 3}), godot.variant(f64(0.5)), {}}
	case .EVAL_VECTOR_LESS_CALL, .EVAL_VECTOR_LESS:
		vs = {godot.variant(godot.Vector2i{4, 7}), godot.variant(godot.Vector2i{4, 9}), {}}
	case .EVAL_STRING_ADD_CALL, .EVAL_STRING_ADD:
		vs = {godot.variant("a String of "), godot.variant("some length"), {}}
	case .EVAL_STRING_EQUAL_CALL, .EVAL_STRING_EQUAL:
		name := godot.name_of("some_name")
		vs = {godot.variant("some_name"), godot.variant(name), {}}
		godot.destroy[.STRING_NAME](&name)
	case .EVAL_STRING_IN_CALL, .EVAL_STRING_IN:
		vs = {godot.variant("b"), godot.variant("a String of some length"), {}}
	}
	eval_op := gde.VariantOperator.ADD
	#partial switch kind {
	case .EVAL_MULTIPLY_CALL, .EVAL_MULTIPLY: eval_op = .MULTIPLY
	case .EVAL_LESS_CALL, .EVAL_LESS: eval_op = .LESS
	case .EVAL_EQUAL_CALL, .EVAL_EQUAL: eval_op = .EQUAL
	case .EVAL_VECTOR_SCALE_CALL, .EVAL_VECTOR_SCALE: eval_op = .MULTIPLY
	case .EVAL_VECTOR_LESS_CALL, .EVAL_VECTOR_LESS: eval_op = .LESS
	case .EVAL_STRING_EQUAL_CALL, .EVAL_STRING_EQUAL: eval_op = .EQUAL
	case .EVAL_STRING_IN_CALL, .EVAL_STRING_IN: eval_op = .IN
	}
	member := godot.name_of("r8" if kind == .SET_NAMED_CALL || kind == .SET_NAMED else "y")
	defer godot.destroy[.STRING_NAME](&member)
	mp := &member
	// The bytes_to_var rounds decode the bytes of the value the var_to_bytes rounds encode.
	#partial switch kind {
	case .UNBYTES_VECTOR3_CALL, .UNBYTES_VECTOR3, .UNBYTES_STRING_CALL, .UNBYTES_STRING, .UNBYTES_DICTIONARY_CALL, .UNBYTES_DICTIONARY:
		b := godot.utility_var_to_bytes(vs[0])
		gde.variant_destroy(&vs[0])
		vs[0] = godot.variant(b)
		godot.destroy[.PACKED_BYTE_ARRAY](&b)
		name, hash = "bytes_to_var", 4249819452
	}
	defer gde.variant_destroy(&vs[0])
	defer gde.variant_destroy(&vs[1])
	defer godot.destroy[.STRING](&text)
	sp := &text
	// The index, booleanize, can_convert and has_member rounds call no utility function.
	fn: gde.PtrUtilityFunction
	if name != "" { fn = godot.utility_function(name, hash) }
	vp := &vs
	tp := &t
	sink: u64
	start := time.tick_now()
	switch kind {
	case .FLOOR_CALL, .LERP_CALL, .CLAMP_CALL, .MAX_CALL, .WRAP_CALL, .SNAPPED_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			args := [3]gde.ConstTypePtr{&v[0], &v[1], &v[2]}
			r: godot.Variant
			fn(&r, &args[0], i32(count))
			sink ~= engine_read(&r)
		}
	case .FLOOR:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			sink ~= godot.utility_floor(v[0])._opaque[1]
		}
	case .LERP:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			sink ~= godot.utility_lerp(v[0], v[1], v[2])._opaque[1]
		}
	case .CLAMP:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			sink ~= godot.utility_clamp(v[0], v[1], v[2])._opaque[1]
		}
	case .MAX:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			sink ~= godot.utility_max(v[0], v[1], v[2])._opaque[1]
		}
	case .WRAP:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			sink ~= godot.utility_wrap(v[0], v[1], v[2])._opaque[1]
		}
	case .SNAPPED:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			sink ~= godot.utility_snapped(v[0], v[1])._opaque[1]
		}
	case .TYPEOF_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			args := [1]gde.ConstTypePtr{&v[0]}
			r: i64
			fn(&r, &args[0], 1)
			sink ~= u64(r)
		}
	case .TYPEOF:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			sink ~= u64(godot.utility_typeof(v[0]))
		}
	case .IS_SAME_CALL, .IS_INSTANCE_VALID_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			args := [2]gde.ConstTypePtr{&v[0], &v[1]}
			r: u8
			fn(&r, &args[0], i32(count))
			sink ~= u64(r)
		}
	case .IS_SAME:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			sink ~= u64(godot.utility_is_same(v[0], v[1]))
		}
	case .IS_INSTANCE_VALID:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			sink ~= u64(godot.utility_is_instance_valid(v[0]))
		}
	case .TYPE_STRING_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&tp)^
			args := [1]gde.ConstTypePtr{&x}
			r: godot.String
			fn(&r, &args[0], 1)
			sink ~= u64(engine_take(.STRING, &r))
		}
	case .TYPE_STRING:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&tp)^
			r := godot.utility_type_string(x)
			sink ~= r._opaque[0]
			godot.destroy[.STRING](&r)
		}
	case .STR_FLOAT_CALL, .STR_VECTOR3_CALL, .STR_ARRAY_CALL, .VAR_FLOAT_CALL, .VAR_VECTOR3_CALL, .VAR_DICTIONARY_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			args := [1]gde.ConstTypePtr{&v[0]}
			r: godot.String
			fn(&r, &args[0], 1)
			sink ~= u64(engine_take(.STRING, &r))
		}
	case .STR_FLOAT, .STR_VECTOR3, .STR_ARRAY:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			r := godot.utility_str(v[0])
			sink ~= r._opaque[0]
			godot.destroy[.STRING](&r)
		}
	case .VAR_FLOAT, .VAR_VECTOR3, .VAR_DICTIONARY:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			r := godot.utility_var_to_str(v[0])
			sink ~= r._opaque[0]
			godot.destroy[.STRING](&r)
		}
	case .PARSE_FLOAT_CALL, .PARSE_VECTOR3_CALL, .PARSE_DICTIONARY_CALL:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&sp)
			args := [1]gde.ConstTypePtr{x}
			r: godot.Variant
			fn(&r, &args[0], 1)
			sink ~= engine_read(&r)
			gde.variant_destroy(&r)
		}
	case .HASH_VECTOR3_CALL, .HASH_BYTES_CALL, .HASH_ARRAY_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			args := [1]gde.ConstTypePtr{&v[0]}
			r: i64
			fn(&r, &args[0], 1)
			sink ~= u64(r)
		}
	case .HASH_VECTOR3, .HASH_BYTES, .HASH_ARRAY:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			sink ~= u64(godot.utility_hash(v[0]))
		}
	case .BYTES_VECTOR3_CALL, .BYTES_STRING_CALL, .BYTES_DICTIONARY_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			args := [1]gde.ConstTypePtr{&v[0]}
			r: godot.PackedByteArray
			fn(&r, &args[0], 1)
			sink ~= u64(engine_take(.PACKED_BYTE_ARRAY, &r))
		}
	case .BYTES_VECTOR3, .BYTES_STRING, .BYTES_DICTIONARY:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r := godot.utility_var_to_bytes(v[0])
			sink ~= r._opaque[1]
			godot.destroy[.PACKED_BYTE_ARRAY](&r)
		}
	case .UNBYTES_VECTOR3_CALL, .UNBYTES_STRING_CALL, .UNBYTES_DICTIONARY_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			b: godot.PackedByteArray
			godot.to_type[.PACKED_BYTE_ARRAY](&b, &v[0])
			args := [1]gde.ConstTypePtr{&b}
			r: godot.Variant
			fn(&r, &args[0], 1)
			sink ~= engine_read(&r)
			gde.variant_destroy(&r)
			engine_free(.PACKED_BYTE_ARRAY, &b)
		}
	case .UNBYTES_VECTOR3, .UNBYTES_STRING, .UNBYTES_DICTIONARY:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r := godot.utility_bytes_to_var(godot.from_variant(godot.PackedByteArray, &v[0]))
			sink ~= r._opaque[1]
			gde.variant_destroy(&r)
		}
	case .PARSE_FLOAT, .PARSE_VECTOR3, .PARSE_DICTIONARY:
		for _ in 0 ..< n {
			x := intrinsics.volatile_load(&sp)
			r := godot.utility_str_to_var(x^)
			sink ~= r._opaque[1]
			gde.variant_destroy(&r)
		}
	case .CONVERT_INT_CALL, .CONVERT_VECTOR_CALL, .CONVERT_ARRAY_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			x := intrinsics.volatile_load(&tp)^
			args := [2]gde.ConstTypePtr{&v[0], &x}
			r: godot.Variant
			fn(&r, &args[0], 2)
			sink ~= engine_read(&r)
			if kind == .CONVERT_ARRAY_CALL { gde.variant_destroy(&r) }
		}
	case .CONVERT_INT, .CONVERT_VECTOR, .CONVERT_ARRAY:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)^
			x := intrinsics.volatile_load(&tp)^
			r := godot.utility_type_convert(v[0], x)
			sink ~= r._opaque[1]
			if kind == .CONVERT_ARRAY { gde.variant_destroy(&r) }
		}
	case .GET_PACKED_CALL, .GET_ARRAY_CALL:
		at := gde.Int(kind == .GET_PACKED_CALL ? 3 : -2)
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r: godot.Variant
			ok, oob: gde.Bool
			gde.variant_get_indexed(&v[0], at, &r, &ok, &oob)
			sink ~= engine_read(&r) ~ u64(ok)
		}
	case .GET_PACKED, .GET_ARRAY:
		at := kind == .GET_PACKED ? 3 : -2
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r, ok, _ := godot.variant_get_index(&v[0], at)
			sink ~= r._opaque[1] ~ u64(ok)
		}
	case .SET_PACKED_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			ok, oob: gde.Bool
			gde.variant_set_indexed(&v[0], 3, &v[1], &ok, &oob)
			sink ~= u64(ok)
		}
	case .SET_PACKED:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			ok, _ := godot.variant_set_index(&v[0], 3, &v[1])
			sink ~= u64(ok)
		}
	case .BOOLEANIZE_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			sink ~= u64(gde.variant_booleanize(&v[0]))
		}
	case .BOOLEANIZE:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			sink ~= u64(godot.variant_booleanize(&v[0]))
		}
	case .CAN_CONVERT_CALL:
		for _ in 0 ..< n {
			from := gde.VariantType(intrinsics.volatile_load(&tp)^) - .VECTOR3 + .STRING
			sink ~= u64(gde.variant_can_convert_strict(from, .INT))
		}
	case .CAN_CONVERT:
		for _ in 0 ..< n {
			from := gde.VariantType(intrinsics.volatile_load(&tp)^) - .VECTOR3 + .STRING
			sink ~= u64(godot.variant_can_convert(from, .INT, true))
		}
	case .HAS_MEMBER_CALL:
		for _ in 0 ..< n {
			m := intrinsics.volatile_load(&mp)
			sink ~= u64(gde.variant_has_member(.VECTOR2, m))
		}
	case .HAS_MEMBER:
		for _ in 0 ..< n {
			m := intrinsics.volatile_load(&mp)
			sink ~= u64(godot.variant_has_member(.VECTOR2, m^))
		}
	case .GET_NAMED_CALL, .GET_NAMED_DICTIONARY_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			m := intrinsics.volatile_load(&mp)
			r: godot.Variant
			ok: gde.Bool
			gde.variant_get_named(&v[0], m, &r, &ok)
			sink ~= engine_read(&r) ~ u64(ok)
		}
	case .GET_NAMED, .GET_NAMED_DICTIONARY:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			m := intrinsics.volatile_load(&mp)
			r, ok := godot.variant_get_named(&v[0], m^)
			sink ~= r._opaque[1] ~ u64(ok)
		}
	case .SET_NAMED_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			m := intrinsics.volatile_load(&mp)
			ok: gde.Bool
			gde.variant_set_named(&v[0], m, &v[1], &ok)
			sink ~= u64(ok)
		}
	case .SET_NAMED:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			m := intrinsics.volatile_load(&mp)
			sink ~= u64(godot.variant_set_named(&v[0], m^, &v[1]))
		}
	case .HAS_KEY_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			ok: gde.Bool
			sink ~= u64(gde.variant_has_key(&v[0], &v[1], &ok)) ~ u64(ok)
		}
	case .HAS_KEY:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			has, ok := godot.variant_has_key(&v[0], &v[1])
			sink ~= u64(has) ~ u64(ok)
		}
	case .DUPLICATE_ARRAY_CALL, .DUPLICATE_DICTIONARY_CALL, .DUPLICATE_STRING_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r: godot.Variant
			gde.variant_duplicate(&v[0], &r, 0)
			sink ~= engine_read(&r)
			gde.variant_destroy(&r)
		}
	case .DUPLICATE_ARRAY, .DUPLICATE_DICTIONARY, .DUPLICATE_STRING:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r := godot.variant_duplicate(&v[0])
			sink ~= r._opaque[1]
			gde.variant_destroy(&r)
		}
	case .EVAL_ADD_CALL, .EVAL_MULTIPLY_CALL, .EVAL_LESS_CALL, .EVAL_EQUAL_CALL, .EVAL_VECTOR_ADD_CALL,
	     .EVAL_VECTOR_SCALE_CALL, .EVAL_VECTOR_LESS_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r: godot.Variant
			ok: gde.Bool
			gde.variant_evaluate(eval_op, &v[0], &v[1], &r, &ok)
			sink ~= engine_read(&r) ~ u64(ok)
		}
	case .EVAL_STRING_ADD_CALL, .EVAL_STRING_EQUAL_CALL, .EVAL_STRING_IN_CALL:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r: godot.Variant
			ok: gde.Bool
			gde.variant_evaluate(eval_op, &v[0], &v[1], &r, &ok)
			sink ~= engine_read(&r) ~ u64(ok)
			if kind == .EVAL_STRING_ADD_CALL { gde.variant_destroy(&r) }
		}
	case .EVAL_ADD, .EVAL_MULTIPLY, .EVAL_LESS, .EVAL_EQUAL, .EVAL_VECTOR_ADD, .EVAL_VECTOR_SCALE, .EVAL_VECTOR_LESS:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r, ok := godot.variant_eval(eval_op, &v[0], &v[1])
			sink ~= r._opaque[1] ~ u64(ok)
		}
	case .EVAL_STRING_ADD, .EVAL_STRING_EQUAL, .EVAL_STRING_IN:
		for _ in 0 ..< n {
			v := intrinsics.volatile_load(&vp)
			r, ok := godot.variant_eval(eval_op, &v[0], &v[1])
			sink ~= r._opaque[1] ~ u64(ok)
			if kind == .EVAL_STRING_ADD { gde.variant_destroy(&r) }
		}
	}
	ns_per := f64(time.tick_since(start)) / f64(n)
	self.total += i64(sink & 1)
	return ns_per
}
