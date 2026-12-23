# Save and load

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

`godot/saveload.odin` saves columns of plain data, the slices a data-oriented game already keeps,
to one file, and loads them back, each column one block copy. A table of `Save_Column`s names
each column and where it lives. Loading checks the whole file before it touches any target: a
file it refuses leaves every column as it was, and logs one engine error that says why.

The format is little-endian, as x86_64 Linux lays out memory. A file is read back on the
architecture that wrote it.

## Pod structs

A column's element is a scalar, a godot builtin of floats or ints, a fixed array, an enum with an
integer base, or a struct marked `// pod`. Mark each struct with a `// pod` line just above it,
and name every byte, padding included, with a field named `_`:

```odin
// pod
Stats :: struct {
	hp:   f32,
	kind: Kind, // enum u8
	_:    [3]u8,
}
```

Then generate the layouts and checks:

```sh
python3 tools/odin_podgen.py --package game --import ../godot src src
```

This writes `src/gen_pod.odin`. Rerun it when a marked struct or an enum it uses changes. For each
struct it holds:

- `stats_pod :: godot.Pod(Stats){layout = "..."}`, the proof value `save_column` takes, whose
  layout string names every field, its type, offset and size;
- an `#assert` on the field count, so a field added after the last run fails the build;
- an `#assert` on the struct's size against the sum of its fields, so padding Odin adds that no
  `_` field names fails the build;
- an `#assert` on each named field's offset and size.

For each enum a marked struct uses, it asserts the enum's size, value count and each value, and
the layout lists each value's name and number. The tool refuses strings, pointers, slices, maps and
other types that point at memory they do not hold, naming the field: save text as a `Text_Column`.

The builtins have their proof values in the package: `pod_u8` to `pod_f64`, `pod_bool`, `pod_b8`,
`pod_b32`, `pod_vector2` to `pod_vector4i`, `pod_color`, `pod_quaternion`, `pod_basis`,
`pod_transform2d`, `pod_transform3d` and `pod_handle`. `pod_array(pod_u16, 4)` is the proof for
`[4]u16`.

## Tables

```odin
World :: struct {
	pool:  godot.Handle_Pool,
	pos:   []godot.Vector3,
	stats: []Stats,
	names: godot.Text_Column,
	rules: Rules,
}

world_table :: proc(w: ^World) -> [5]godot.Save_Column {
	return {
		godot.save_column("pos", &w.pos, godot.pod_vector3),
		godot.save_column("stats", &w.stats, stats_pod, version = 2, migrate = stats_migrate),
		godot.save_text("names", &w.names),
		godot.save_pool("pool", &w.pool),
		godot.save_value("rules", &w.rules, rules_pod, optional = true),
	}
}

cols := world_table(&world)
if !godot.save_write("user://slot1.save", cols[:]) { return }
report, ok := godot.save_load("user://slot1.save", cols[:])
```

| Constructor | Target | Saved as |
|---|---|---|
| `save_column(name, &slice, pod)` | `^[]T` | one block of `len` elements |
| `save_value(name, &value, pod)` | `^T` | one block of one element |
| `save_text(name, &text)` | `^Text_Column` | `name.off`, `len + 1` u32 offsets from 0, and `name.bytes`, UTF-8 |
| `save_pool(name, &pool)` | `^Handle_Pool` | `name.gens`, `name.slot_dense`, `name.dense_slot` and `name.head` |

Column names are unique within a table and at most 255 bytes. A pool's handles stay valid across
a save and load, so handle columns keep pointing at the same entities.

`save_write` writes the file to `<path>.tmp`, syncs it to the disk and renames it over `path`. When
any of these steps fails, as on a full disk, it logs one engine error that names the step, removes
`<path>.tmp` and returns false, and the old file is still whole. A power cut leaves the old file or
the new one, never a part of one. On Linux the directory is synced after the rename too, so a save
that returned true is still there after a power cut; if only that last sync fails, the new save is
in place, an error is logged and the result is true. The syncs wait for the disk, which can take
many milliseconds: save where a hitch does not show.

`save_load(path, cols, max_bytes, allocator)` refuses a file over `max_bytes` (256 MiB by default)
before it reads it. It then checks, in order: the header, the checksum over everything after it,
the directory (at most `SAVE_MAX_COLUMNS`, 4096, blocks, a cap `save_write` keeps too; a pool is 4 blocks and a text column 2) and each block's bounds and alignment, then each table column against its entry,
then every element: bools are 0 or 1, enums hold one of their values, padding is zero, text
offsets rise from 0 to the byte count and the text is UTF-8, and a pool is one adds and removes
could reach. Only when every check passes does it put the new columns in place, taking their
memory from `allocator` and freeing the old targets with it.

## Versions

Each column has a version, 1 by default, and the file keeps each entry's version and layout.

| File against table | Load |
|---|---|
| same version, same layout | copies the block |
| same version, other layout or size | refuses: bump the version and give a migrate proc |
| older version | calls the column's migrate proc, or refuses when it has none |
| newer version | refuses |

A version other than 1 needs a migrate proc; `save_write` refuses a table that breaks this.

```odin
// The layout text of version 1, from the gen_pod.odin of that build: a file names the struct as it
// was called when it was saved.
STATS_V1_LAYOUT :: "Stats{hp:f32@0}/4"

Stats_V1 :: struct {
	hp: f32,
}

stats_migrate :: proc(from_version: u32, old: []u8, old_layout: string, out: []u8) -> bool {
	if from_version != 1 || old_layout != STATS_V1_LAYOUT { return false }
	for s, i in mem.slice_data_cast([]Stats_V1, old) { mem.slice_data_cast([]Stats, out)[i] = {hp = s.hp, kind = .Walker} }
	return true
}
```

`out` holds as many elements as `old`, zeroed. The elements the proc writes still go through the
element checks.

Renaming, adding or removing an enum value, or giving one another number, changes the layout too, so
that a save never loads with the names swapped. When only names changed and each number still means
the same, the migrate proc copies: `copy(out, old)`.

Saves made before layouts named enum values hold the numbers alone, `Kind=u8(0,1,2)` where the
layout now is `Kind=u8(Idle=0,Walker=1,Boss=2)`. A column whose element has an enum needs one
migration to read them: bump its version, and copy when `old_layout` is the old text. The error a
load without it logs prints that text.

A column the file lacks refuses the file, unless the column is `optional`: then it loads zeroed,
with as many rows as the table's pool has slots, or as the other loaded slices have rows. A value
loads as one zero element and a text column as that many empty strings. The zeros are not checked: an
enum with no name for 0 then holds a value it does not name. Pools cannot be optional. An entry the
table does not name is skipped.

## Scenes saved before the defaults changed

A transform, `Basis`, `Quaternion`, `Projection` or `Color` property without a value in the
`fields` template used to start as all zeros, and now starts as in GDScript: identity, or opaque
black. A scene or resource file leaves out a property that holds its default, so one saved before
with all zeros loads as the new default. Where the zeros were meant, set the property in the
editor or in `init` and save again. Files `save_write` makes hold every value and load as before.

## Load reports

`Load_Report` lists the entries `save_load` `skipped`, the columns it `defaulted`, and the ones it
`migrated`. Its slices live in temp memory: they are valid until the engine call that made them
returns.

## Speed

`demos/build.sh` runs `saveload/saveload_check.gd`: 100 000 entities in a churned pool of 131 072
slots, position, velocity and an 8-byte `// pod` stats struct, plus 64 names, saved and loaded
through `save_write` and `save_load`, and the same data through `store_var` and `get_var` as an
Array of Dictionaries, one per entity, and as a Dictionary of Packed arrays. Every copy loads back
bit for bit. On Godot 4.9, best of 3:

| Layout | File | Save | Load |
|---|---|---|---|
| Odin columns | 4.77 MB | 1.1 to 1.5 ms | 1.5 ms |
| Array of Dictionaries | 13.55 MB | 38 to 41 ms | 68 to 69 ms |
| Dictionary of Packed arrays | 4.47 MB | 1.8 ms | 1.6 to 2.0 ms |

The Odin save checks every byte it loads and holds its columns as Odin slices, with no Variant
between them and the file. The Dictionary of Packed arrays is about as fast, but the game must
keep its data in Packed arrays, one per field, to use it. Its file is smaller here because the
stats struct pads its enum to 4 bytes.
