package demos

import "base:intrinsics"
import "core:math"
import "../../godot"
import "../../godot/RenderingServer"

// One square of endless terrain: a 65 by 65 grid of vertices, one unit apart, from fractal Perlin
// noise sampled in world space, so two chunks that touch share their edge exactly. Built on a
// worker thread, read on the main thread once its task is done.
Terrain_Chunk :: struct {
	coord:    godot.Vector2i,
	vertices: godot.PackedVector3Array,
	normals:  godot.PackedVector3Array,
	colors:   godot.PackedColorArray,
	indices:  godot.PackedInt32Array,
}

// Grid squares per chunk side; a chunk spans this many units.
CHUNK_CELLS :: 64
CHUNK_VERTS :: CHUNK_CELLS + 1
// The heights a chunk samples: its vertices and a one-vertex apron, for the edge normals.
CHUNK_APRON :: CHUNK_VERTS + 2
CHUNK_OCTAVES :: 6
// World units per cycle of the first octave.
CHUNK_NOISE_SCALE :: 160.0
CHUNK_HEIGHT :: 24.0
// The most slots a stream holds: attached, built and queued chunks together.
CHUNK_SLOTS :: 512
// The largest view radius, in chunks, whose circle, one chunk wider for eviction, fits the slots
// with room for a full queue.
CHUNK_MAX_RADIUS :: 9
// The most chunks a stream attaches in one update, nearest first: each costs the engine a mesh
// upload, so a frame never pays for more than this many.
CHUNK_ATTACH_BUDGET :: 8

// The slot states. A worker moves a slot from QUEUED to BUILT; the main thread makes every other
// move. READY is a built slot whose task the main thread has waited for, waiting its turn to
// attach.
SLOT_FREE :: u32(0)
SLOT_QUEUED :: u32(1)
SLOT_BUILT :: u32(2)
SLOT_ATTACHED :: u32(3)
SLOT_READY :: u32(4)

// Mesh.ArrayType slots of a surface's arrays.
ARRAY_VERTEX :: 0
ARRAY_NORMAL :: 1
ARRAY_COLOR :: 3
ARRAY_INDEX :: 12
ARRAY_MAX :: 13

// Chunks made and not yet freed, and stream tasks queued and not yet waited for, across every
// stream: both 0 once every scene is gone.
live_chunks: i64
pending_tasks: i64

// Streams chunks around a moving point: each `update` attaches what finished building, frees what
// fell out of range and queues the nearest missing chunks, at most `cap` in flight. Each slot is one
// row of the columns below; `lookup` finds a coordinate's slot.
Chunk_Stream :: struct {
	// Chunks attached so far, and built so far, since the last reset; tasks now queued.
	attached:   i64,
	built:      i64,
	in_flight:  i64,

	coord:      [CHUNK_SLOTS]godot.Vector2i `godot:"-"`,
	// One of the SLOT_ states, read and written atomically.
	state:      [CHUNK_SLOTS]u32 `godot:"-"`,
	chunk:      [CHUNK_SLOTS]^Terrain_Chunk `godot:"-"`,
	task:       [CHUNK_SLOTS]i64 `godot:"-"`,
	mesh:       [CHUNK_SLOTS]godot.RID `godot:"-"`,
	instance:   [CHUNK_SLOTS]godot.RID `godot:"-"`,
	job:        [CHUNK_SLOTS]Chunk_Job `godot:"-"`,
	free_slots: [CHUNK_SLOTS]i32 `godot:"-"`,
	free_count: int `godot:"-"`,
	lookup:     map[godot.Vector2i]i32 `godot:"-"`,
	// Every offset within the radius, nearest first.
	offsets:    [dynamic]godot.Vector2i `godot:"-"`,
	perm:       [512]i32 `godot:"-"`,
	scenario:   godot.RID `godot:"-"`,
	material:   godot.RID `godot:"-"`,
	radius:     int `godot:"-"`,
	cap:        int `godot:"-"`,
}

// What one stream task builds: the chunk at `coord`, into `slot` of `stream`.
Chunk_Job :: struct {
	stream: ^Chunk_Stream,
	slot:   int,
	coord:  godot.Vector2i,
}

register_chunks :: proc() {
	c := godot.class(Terrain_Chunk, "TerrainChunk", "Resource", chunk_notification)
	godot.fields(c)
	s := godot.class(Chunk_Stream, "ChunkStreamOdin", "RefCounted", stream_notification)
	godot.fields(s)
	godot.method(s, "setup", stream_setup, {"seed", "radius", "cap", "scenario", "material"})
	godot.method(s, "update", stream_update, {"x", "z"})
	godot.method(s, "reset", stream_reset)
	godot.method(s, "build_set", stream_build_set, {"coords", "threaded"})
	godot.method(s, "live_chunks", stream_live_chunks)
	godot.method(s, "pending_tasks", stream_pending_tasks)
	godot.method(s, "attach_budget", stream_attach_budget)
}

chunk_notification :: proc(self: ^Terrain_Chunk, what: i64) {
	if what == godot.Object_NOTIFICATION_PREDELETE { intrinsics.atomic_sub(&live_chunks, 1) }
}

stream_notification :: proc(self: ^Chunk_Stream, what: i64) {
	if what == godot.Object_NOTIFICATION_PREDELETE {
		stream_reset(self)
		delete(self.lookup)
		delete(self.offsets)
	}
}

// A new chunk, counted in `live_chunks`. Safe on any thread.
chunk_make :: proc() -> ^Terrain_Chunk {
	c := godot.make_instance(Terrain_Chunk)
	intrinsics.atomic_add(&live_chunks, 1)
	return c
}

// Fills `c` with the chunk at `coord`: heights from noise permuted by `perm`, then vertices
// relative to the chunk's corner, water flattened to 0, normals from the neighbours' heights and
// colours by band.
chunk_fill :: proc(perm: ^[512]i32, c: ^Terrain_Chunk, coord: godot.Vector2i) #no_bounds_check {
	heights := make([]f64, CHUNK_APRON * CHUNK_APRON, context.temp_allocator)
	x0 := int(coord.x) * CHUNK_CELLS - 1
	z0 := int(coord.y) * CHUNK_CELLS - 1
	for j in 0 ..< CHUNK_APRON {
		for i in 0 ..< CHUNK_APRON {
			x := f64(x0 + i) / CHUNK_NOISE_SCALE
			z := f64(z0 + j) / CHUNK_NOISE_SCALE
			heights[j * CHUNK_APRON + i] = noise_fractal(perm, x, z, CHUNK_OCTAVES) * CHUNK_HEIGHT
		}
	}
	n :: CHUNK_VERTS
	verts := vectors_of(&c.vertices, n * n)
	norms := vectors_of(&c.normals, n * n)
	cols := colors_of(&c.colors, n * n)
	for j in 0 ..< n {
		for i in 0 ..< n {
			k := j * n + i
			a := (j + 1) * CHUNK_APRON + i + 1
			h := heights[a]
			verts[k] = {f32(i), f32(max(h, 0)), f32(j)}
			norms[k] = surface_normal(heights[a - 1], heights[a + 1], heights[a - CHUNK_APRON], heights[a + CHUNK_APRON], 1)
			cols[k] = band_color(h / CHUNK_HEIGHT)
		}
	}
	grid_indices(ints_of(&c.indices, CHUNK_CELLS * CHUNK_CELLS * 6), n)
	c.coord = coord
}

// Permutes the noise by `seed` (not 0) and frees every chunk, ready to stream within `radius`
// chunks (at most CHUNK_MAX_RADIUS) with at most `cap` (at least 1) tasks in flight. Instances go
// into `scenario`, drawn with `material` when it is a valid RID.
stream_setup :: proc(self: ^Chunk_Stream, seed, radius, cap: i64, scenario, material: godot.RID) {
	assert(seed != 0 && radius >= 0 && radius <= CHUNK_MAX_RADIUS && cap >= 1)
	stream_reset(self)
	noise_permute(&self.perm, u32(seed))
	self.radius, self.cap = int(radius), int(cap)
	self.scenario, self.material = scenario, material
	clear(&self.offsets)
	r := int(radius)
	for dz in -r ..= r {
		for dx in -r ..= r {
			if dx * dx + dz * dz <= r * r { append(&self.offsets, godot.Vector2i{i32(dx), i32(dz)}) }
		}
	}
	// Nearest first; ties in row order, as the GDScript stream sorts them.
	for i in 1 ..< len(self.offsets) {
		o := self.offsets[i]
		j := i
		for j > 0 && offset_before(o, self.offsets[j - 1]) {
			self.offsets[j] = self.offsets[j - 1]
			j -= 1
		}
		self.offsets[j] = o
	}
}

@(private = "file")
offset_before :: proc "contextless" (a, b: godot.Vector2i) -> bool {
	da := a.x * a.x + a.y * a.y
	db := b.x * b.x + b.y * b.y
	if da != db { return da < db }
	if a.y != b.y { return a.y < b.y }
	return a.x < b.x
}

// One frame of streaming around world point (`x`, `z`): takes in the chunks that finished
// building, frees those beyond one chunk past the radius, attaches at most CHUNK_ATTACH_BUDGET of
// the built ones, nearest first, and queues the nearest missing ones. Every slot in use holds a
// distinct coordinate: READY and ATTACHED ones lie within one chunk past the radius, so with at
// most `cap` queued the slots `setup` sizes for still hold them all.
stream_update :: proc(self: ^Chunk_Stream, x, z: f64) {
	cx := i32(math.floor(x / CHUNK_CELLS))
	cz := i32(math.floor(z / CHUNK_CELLS))
	keep := (self.radius + 1) * (self.radius + 1)
	for s in 0 ..< CHUNK_SLOTS {
		state := intrinsics.atomic_load_explicit(&self.state[s], .Acquire)
		if state == SLOT_BUILT {
			godot.wait_task(self.task[s])
			intrinsics.atomic_sub(&pending_tasks, 1)
			self.in_flight -= 1
			self.built += 1
			intrinsics.atomic_store_explicit(&self.state[s], SLOT_READY, .Relaxed)
			state = SLOT_READY
		}
		if (state == SLOT_READY || state == SLOT_ATTACHED) && out_of_range(self.coord[s], cx, cz, keep) {
			slot_free(self, s)
		}
	}
	budget := CHUNK_ATTACH_BUDGET
	for o in self.offsets {
		if budget == 0 { break }
		s, found := self.lookup[{cx + o.x, cz + o.y}]
		if !found || intrinsics.atomic_load_explicit(&self.state[s], .Relaxed) != SLOT_READY { continue }
		slot_attach(self, int(s))
		budget -= 1
	}
	for o in self.offsets {
		if int(self.in_flight) >= self.cap || self.free_count == 0 { break }
		at := godot.Vector2i{cx + o.x, cz + o.y}
		if at in self.lookup { continue }
		self.free_count -= 1
		s := int(self.free_slots[self.free_count])
		self.lookup[at] = i32(s)
		self.coord[s] = at
		self.job[s] = {stream = self, slot = s, coord = at}
		intrinsics.atomic_store_explicit(&self.state[s], SLOT_QUEUED, .Relaxed)
		intrinsics.atomic_add(&pending_tasks, 1)
		self.task[s] = godot.run_task(stream_task, &self.job[s], false, "chunk")
		self.in_flight += 1
	}
}

@(private = "file")
out_of_range :: proc "contextless" (at: godot.Vector2i, cx, cz: i32, keep: int) -> bool {
	dx, dz := int(at.x - cx), int(at.y - cz)
	return dx * dx + dz * dz > keep
}

// A worker builds one chunk and hands it to its slot.
@(private = "file")
stream_task :: proc(job: ^Chunk_Job) {
	c := chunk_make()
	chunk_fill(&job.stream.perm, c, job.coord)
	job.stream.chunk[job.slot] = c
	intrinsics.atomic_store_explicit(&job.stream.state[job.slot], SLOT_BUILT, .Release)
}

// Uploads slot `s`'s chunk as a mesh and puts an instance of it at the chunk's corner.
@(private = "file")
slot_attach :: proc(self: ^Chunk_Stream, s: int) {
	rs := RenderingServer.singleton()
	c := self.chunk[s]
	arrays := godot.array_new()
	godot.array_resize(&arrays, ARRAY_MAX)
	// The resize fills with nulls, which hold nothing to destroy.
	slots := godot.array_write(&arrays)
	slots[ARRAY_VERTEX] = godot.variant(c.vertices)
	slots[ARRAY_NORMAL] = godot.variant(c.normals)
	slots[ARRAY_COLOR] = godot.variant(c.colors)
	slots[ARRAY_INDEX] = godot.variant(c.indices)
	blend := godot.array_new()
	lods := godot.dictionary_new()
	mesh := RenderingServer.mesh_create(rs)
	RenderingServer.mesh_add_surface_from_arrays(rs, mesh, .PRIMITIVE_TRIANGLES, arrays, blend, lods, 0)
	godot.array_destroy(&arrays)
	godot.array_destroy(&blend)
	godot.dictionary_destroy(&lods)
	instance := RenderingServer.instance_create2(rs, mesh, self.scenario)
	corner := godot.Vector3{f32(c.coord.x * CHUNK_CELLS), 0, f32(c.coord.y * CHUNK_CELLS)}
	RenderingServer.instance_set_transform(rs, instance, {basis = godot.Basis_IDENTITY, origin = corner})
	if self.material != {} { RenderingServer.instance_geometry_set_material_override(rs, instance, self.material) }
	self.mesh[s], self.instance[s] = mesh, instance
	intrinsics.atomic_store_explicit(&self.state[s], SLOT_ATTACHED, .Relaxed)
	self.attached += 1
}

// Frees slot `s`, built or attached, back to the free stack.
@(private = "file")
slot_free :: proc(self: ^Chunk_Stream, s: int) {
	slot_clear(self, s)
	self.free_slots[self.free_count] = i32(s)
	self.free_count += 1
}

// Frees slot `s`'s instance, mesh and chunk, and marks it free.
@(private = "file")
slot_clear :: proc(self: ^Chunk_Stream, s: int) {
	rs := RenderingServer.singleton()
	if self.instance[s] != {} { RenderingServer.free_rid(rs, self.instance[s]) }
	if self.mesh[s] != {} { RenderingServer.free_rid(rs, self.mesh[s]) }
	self.instance[s], self.mesh[s] = {}, {}
	if self.chunk[s] != nil { godot.release(godot.object_of(self.chunk[s])) }
	self.chunk[s] = nil
	delete_key(&self.lookup, self.coord[s])
	intrinsics.atomic_store_explicit(&self.state[s], SLOT_FREE, .Relaxed)
}

// Waits for every queued task, then frees every chunk, leaving all slots free.
stream_reset :: proc(self: ^Chunk_Stream) {
	for s in 0 ..< CHUNK_SLOTS {
		state := intrinsics.atomic_load_explicit(&self.state[s], .Acquire)
		if state == SLOT_QUEUED || state == SLOT_BUILT {
			godot.wait_task(self.task[s])
			intrinsics.atomic_sub(&pending_tasks, 1)
		}
		if state != SLOT_FREE { slot_clear(self, s) }
	}
	// Slot 0 on top, so a fresh stream fills from the start.
	for s in 0 ..< CHUNK_SLOTS { self.free_slots[s] = i32(CHUNK_SLOTS - 1 - s) }
	self.free_count = CHUNK_SLOTS
	self.attached, self.built, self.in_flight = 0, 0, 0
}

// What `build_set` hands each group call: the coordinates, the chunks they fill, the noise.
@(private = "file")
Set_Job :: struct {
	coords: []godot.Vector2i,
	chunks: []^Terrain_Chunk,
	perm:   ^[512]i32,
}

// The chunks at `coords`, x and z in turn, in that order, with the noise `setup` permuted, built
// on the worker pool when `threaded`, else one by one on this thread.
stream_build_set :: proc(self: ^Chunk_Stream, coords: godot.PackedInt32Array, threaded: bool) -> godot.Array {
	flat := coords
	xs := ints_of(&flat, len_of(&flat))
	n := len(xs) / 2
	job := Set_Job {
		coords = make([]godot.Vector2i, n, context.temp_allocator),
		chunks = make([]^Terrain_Chunk, n, context.temp_allocator),
		perm   = &self.perm,
	}
	for i in 0 ..< n { job.coords[i] = {xs[2 * i], xs[2 * i + 1]} }
	build :: proc(j: ^Set_Job, i: int) {
		j.chunks[i] = chunk_make()
		chunk_fill(j.perm, j.chunks[i], j.coords[i])
	}
	if threaded {
		godot.wait_group(godot.run_group(build, &job, n, -1, false, "chunk set"))
	} else {
		for i in 0 ..< n { build(&job, i) }
	}
	out := godot.array_of(job.chunks)
	for c in job.chunks { godot.release(godot.object_of(c)) }
	return out
}

@(private = "file")
len_of :: proc "contextless" (a: ^godot.PackedInt32Array) -> int {
	return int(godot.packed_int32_array_size(a))
}

stream_live_chunks :: proc(self: ^Chunk_Stream) -> i64 {
	return intrinsics.atomic_load(&live_chunks)
}

stream_pending_tasks :: proc(self: ^Chunk_Stream) -> i64 {
	return intrinsics.atomic_load(&pending_tasks)
}

// CHUNK_ATTACH_BUDGET, for the scene and the check.
stream_attach_budget :: proc(self: ^Chunk_Stream) -> i64 {
	return CHUNK_ATTACH_BUDGET
}
