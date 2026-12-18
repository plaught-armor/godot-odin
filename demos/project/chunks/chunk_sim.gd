class_name ChunkSim
extends TerrainSim
## The chunk builder of ChunkStreamOdin (demos/src/chunks.odin) in GDScript, step for step, on
## TerrainSim's noise, normals and bands: from one seed both fill the same arrays. `build_chunk` reads
## only what `_init` set, so many worker threads may call it at once.

## Grid squares per chunk side; a chunk spans this many units.
const CELLS: int = 64
const VERTS: int = CELLS + 1
## The heights a chunk samples: its vertices and a one-vertex apron, for the edge normals.
const APRON: int = VERTS + 2
const OCTAVES: int = 6
## World units per cycle of the first octave.
const NOISE_SCALE: float = 160.0
const HEIGHT: float = 24.0


## Permutes the noise by `seed` (not 0).
func _init(seed: int) -> void:
	assert(seed != 0)
	_permute(seed & 0xFFFFFFFF)


## A new chunk at `coord`: heights sampled in world space, vertices relative to the chunk's corner
## with water flattened to 0, normals from the neighbours' heights, colours by band.
func build_chunk(coord: Vector2i) -> TerrainChunkGd:
	var heights: PackedFloat64Array = []
	heights.resize(APRON * APRON)
	var x0: int = coord.x * CELLS - 1
	var z0: int = coord.y * CELLS - 1
	for j: int in APRON:
		for i: int in APRON:
			var x: float = float(x0 + i) / NOISE_SCALE
			var z: float = float(z0 + j) / NOISE_SCALE
			heights[j * APRON + i] = _fractal(x, z, OCTAVES) * HEIGHT
	var c: TerrainChunkGd = TerrainChunkGd.new()
	var verts: PackedVector3Array = []
	var norms: PackedVector3Array = []
	var cols: PackedColorArray = []
	verts.resize(VERTS * VERTS)
	norms.resize(VERTS * VERTS)
	cols.resize(VERTS * VERTS)
	for j: int in VERTS:
		for i: int in VERTS:
			var k: int = j * VERTS + i
			var a: int = (j + 1) * APRON + i + 1
			var h: float = heights[a]
			verts[k] = Vector3(float(i), maxf(h, 0.0), float(j))
			norms[k] = _normal(
				heights[a - 1],
				heights[a + 1],
				heights[a - APRON],
				heights[a + APRON],
				1.0,
			)
			cols[k] = _band(h / HEIGHT)
	c.vertices = verts
	c.normals = norms
	c.colors = cols
	c.indices = _grid_indices(VERTS)
	c.coord = coord
	return c
