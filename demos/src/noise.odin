// Fractal Perlin noise and the heightmap surface rules the terrain and chunk demos share: one
// permutation per seed, octaves summed in a fixed order, normals from neighbour heights and a
// colour per height band. terrain_sim.gd and chunk_sim.gd run the same steps in GDScript.
package demos

import "../../godot"
import "core:math"

// Height bands, as a fraction of the height scale, and the colour of each. A vertex takes the
// first band whose top is above it.
@(rodata)
BAND_TOP := [6]f64{-0.15, 0, 0.05, 0.35, 0.6, math.INF_F64}
@(rodata)
BAND_COLOR := [6]godot.Color{
	{0.05, 0.15, 0.40, 1}, {0.10, 0.35, 0.60, 1}, {0.76, 0.70, 0.50, 1},
	{0.25, 0.50, 0.20, 1}, {0.45, 0.40, 0.35, 1}, {0.95, 0.95, 0.97, 1},
}

// Perlin's gradients, cut to eight directions.
DIAG :: 0.7071067811865476
@(rodata)
GRAD_X := [8]f64{1, -1, 0, 0, DIAG, -DIAG, DIAG, -DIAG}
@(rodata)
GRAD_Y := [8]f64{0, 0, 1, -1, DIAG, DIAG, -DIAG, -DIAG}

// Fills `p` with the permutation of 0 ..< 256 that `seed` (not 0) draws, twice over.
noise_permute :: proc "contextless" (p: ^[512]i32, seed: u32) {
	rng := seed
	for i in 0 ..< 256 { p[i] = i32(i) }
	for i := 255; i > 0; i -= 1 {
		j := int(next_random(&rng) % u32(i + 1))
		p[i], p[j] = p[j], p[i]
	}
	for i in 0 ..< 256 { p[256 + i] = p[i] }
}

// `octaves` layers of Perlin noise at (`x`, `z`), each at twice the frequency and half the weight of
// the last, scaled back to about -1 ..< 1.
noise_fractal :: #force_inline proc "contextless" (p: ^[512]i32, x, z: f64, octaves: int) -> f64 {
	total, amp, f, norm := 0.0, 1.0, 1.0, 0.0
	for _ in 0 ..< octaves {
		total += perlin(p, x * f, z * f) * amp
		norm += amp
		amp *= 0.5
		f *= 2
	}
	return total / norm
}

// Perlin noise at (`x`, `y`). The cell index is floored before it wraps, so negative coordinates
// work too.
perlin :: #force_inline proc "contextless" (p: ^[512]i32, x, y: f64) -> f64 #no_bounds_check {
	fx, fy := math.floor(x), math.floor(y)
	xi, yi := int(fx) & 255, int(fy) & 255
	xf, yf := x - fx, y - fy
	u := xf * xf * xf * (xf * (xf * 6 - 15) + 10)
	v := yf * yf * yf * (yf * (yf * 6 - 15) + 10)
	a := int(p[xi]) + yi
	b := int(p[xi + 1]) + yi
	n00 := gradient(p[a], xf, yf)
	n10 := gradient(p[b], xf - 1, yf)
	n01 := gradient(p[a + 1], xf, yf - 1)
	n11 := gradient(p[b + 1], xf - 1, yf - 1)
	x1 := n00 + u * (n10 - n00)
	x2 := n01 + u * (n11 - n01)
	return x1 + v * (x2 - x1)
}

@(private = "file")
gradient :: #force_inline proc "contextless" (h: i32, x, y: f64) -> f64 #no_bounds_check {
	return GRAD_X[h & 7] * x + GRAD_Y[h & 7] * y
}

// The unit normal of a vertex whose neighbours on the grid, `spacing` apart, stand at these
// heights; water, below 0, counts as flat at 0.
surface_normal :: #force_inline proc "contextless" (left, right, up, down, spacing: f64) -> godot.Vector3 {
	nx := max(left, 0) - max(right, 0)
	nz := max(up, 0) - max(down, 0)
	ny := 2 * spacing
	l := math.sqrt(nx * nx + ny * ny + nz * nz)
	return {f32(nx / l), f32(ny / l), f32(nz / l)}
}

// The colour of the band height fraction `t` falls in.
band_color :: #force_inline proc "contextless" (t: f64) -> godot.Color #no_bounds_check {
	band := 0
	for t >= BAND_TOP[band] { band += 1 }
	return BAND_COLOR[band]
}

// Two triangles per square of an `n` by `n` grid of vertices, into `idx`, (n - 1)² × 6 long.
grid_indices :: proc "contextless" (idx: []i32, n: int) #no_bounds_check {
	o := 0
	for j in 0 ..< n - 1 {
		for i in 0 ..< n - 1 {
			a := i32(j * n + i)
			c := a + i32(n)
			idx[o + 0], idx[o + 1], idx[o + 2] = a, a + 1, c
			idx[o + 3], idx[o + 4], idx[o + 5] = a + 1, c + 1, c
			o += 6
		}
	}
}
