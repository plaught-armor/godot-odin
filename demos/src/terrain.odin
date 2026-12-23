package demos

import "../../godot"

// A heightmap mesh from fractal Perlin noise: `build` fills the vertex, normal, colour and index
// arrays an ArrayMesh surface takes. Below 0 is water, drawn flat.
Terrain :: struct {
	vertices:   godot.PackedVector3Array,
	normals:    godot.PackedVector3Array,
	colors:     godot.PackedColorArray,
	indices:    godot.PackedInt32Array,

	heights:    []f64 `godot:"-"`,
	perm:       [512]i32 `godot:"-"`,
	// The size `indices` was built for; they depend on nothing else.
	index_size: int `godot:"-"`,
}

// The mesh spans this many units on each side.
EXTENT :: 100.0

register_terrain :: proc() {
	c := godot.class(Terrain, "TerrainOdin", "RefCounted", terrain_notification)
	godot.fields(c)
	godot.method(c, "build", terrain_build, {"size", "octaves", "frequency", "height", "seed"})
}

terrain_notification :: proc(self: ^Terrain, what: i64) {
	if what == godot.Object_NOTIFICATION_PREDELETE {
		delete(self.heights)
		self.heights = nil
	}
}

// Fills the mesh arrays for a `size` by `size` grid of vertices: `octaves` layers of noise, the
// first at `frequency` cycles across the mesh, scaled to `height` units, permuted by `seed` (not 0).
terrain_build :: proc(self: ^Terrain, size, octaves: i64, frequency, height: f64, seed: i64) {
	assert(size >= 2 && size <= 1024 && octaves >= 1 && octaves <= 12 && frequency > 0 && seed != 0)
	n := int(size)
	noise_permute(&self.perm, u32(seed))
	if len(self.heights) != n * n {
		delete(self.heights)
		self.heights = make([]f64, n * n)
	}
	terrain_heights(self, n, int(octaves), frequency, height)
	terrain_surface(self, n, height)
	if self.index_size != n { terrain_indices(self, n) }
}

@(private = "file")
terrain_heights :: proc(self: ^Terrain, n, octaves: int, frequency, height: f64) #no_bounds_check {
	for j in 0 ..< n {
		for i in 0 ..< n {
			x := f64(i) / f64(n - 1) * frequency
			z := f64(j) / f64(n - 1) * frequency
			self.heights[j * n + i] = noise_fractal(&self.perm, x, z, octaves) * height
		}
	}
}

// Vertices with water flattened to 0, normals from the neighbours' heights, colours by band.
@(private = "file")
terrain_surface :: proc(self: ^Terrain, n: int, height: f64) #no_bounds_check {
	verts := vectors_of(&self.vertices, n * n)
	norms := vectors_of(&self.normals, n * n)
	cols := colors_of(&self.colors, n * n)
	spacing := EXTENT / f64(n - 1)
	mid := f64(n - 1) * 0.5
	for j in 0 ..< n {
		for i in 0 ..< n {
			k := j * n + i
			h := self.heights[k]
			verts[k] = {f32((f64(i) - mid) * spacing), f32(max(h, 0)), f32((f64(j) - mid) * spacing)}
			norms[k] = surface_normal(
				self.heights[j * n + max(i - 1, 0)], self.heights[j * n + min(i + 1, n - 1)],
				self.heights[max(j - 1, 0) * n + i], self.heights[min(j + 1, n - 1) * n + i], spacing,
			)
			cols[k] = band_color(h / height if height > 0 else 0)
		}
	}
}

@(private = "file")
terrain_indices :: proc(self: ^Terrain, n: int) #no_bounds_check {
	grid_indices(ints_of(&self.indices, (n - 1) * (n - 1) * 6), n)
	self.index_size = n
}
