package godot

// Bulk save and load of SoA columns, in one file of this package's own format.
//
// A table of `Save_Column`s names each column, where it lives and a `Pod` proof of its element
// type. `save_write` copies every column into one buffer and writes it to `<path>.tmp`, puts that on
// the disk, then renames it over `path`. `save_load` reads the file with one
// get_buffer, checks all of it, loads every column into new memory and only then swaps the
// targets: on any refusal it logs one engine error and changes nothing.
//
// The format is little-endian and this package's builds are x86_64 Linux only:
//
//   header, 32 bytes:  "ODSV", u32 format version (1), u32 directory entries, u32 flags (0),
//                      u64 file size, u32 crc32 of every byte after the header, u32 directory bytes
//   directory entry:   u16 name length, name, u16 layout length, layout, u32 column version,
//                      u32 element size, u64 count, u64 data offset, u64 data bytes
//   data blocks:       each at a 16-aligned offset, after the directory, none overlapping

import "base:intrinsics"
import "base:runtime"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"

#assert(ODIN_ENDIAN == .Little, "saveload: the format is little-endian")

SAVE_FORMAT_VERSION :: u32(1)
SAVE_DEFAULT_MAX_BYTES :: 256 * 1024 * 1024
SAVE_NAME_MAX :: 255
// The most blocks one file may hold. A pool is 4 blocks and a text column 2, so this leaves room
// for large tables; save_write refuses past it and save_load refuses a directory that claims more,
// before it reads one entry.
SAVE_MAX_COLUMNS :: 4096

@(private) SAVE_MAGIC :: "ODSV"
@(private) SAVE_HEADER_BYTES :: 32
@(private) SAVE_BLOCK_ALIGN :: 16
@(private) SAVE_ENTRY_FIXED :: 2 + 2 + 4 + 4 + 8 + 8 + 8
@(private) SAVE_LAYOUT_MAX :: 65535
@(private) SAVE_CHECKS_MAX :: 1 << 16

// Proof that `T` is plain data with the layout `layout` names: no pointers, slices, strings or
// other memory it does not hold, and no padding the compiler adds. tools/odin_podgen.py writes one
// for each struct marked `// pod`, with #asserts that fail the build when the struct changes and
// the generated file does not. `count` is the length of a fixed array of the element `layout`
// names, 0 when `T` is not one: see `pod_array`.
Pod :: struct($T: typeid) {
	layout: string,
	count:  int,
}

pod_u8 :: Pod(u8){layout = "u8"}
pod_i8 :: Pod(i8){layout = "i8"}
pod_u16 :: Pod(u16){layout = "u16"}
pod_i16 :: Pod(i16){layout = "i16"}
pod_u32 :: Pod(u32){layout = "u32"}
pod_i32 :: Pod(i32){layout = "i32"}
pod_u64 :: Pod(u64){layout = "u64"}
pod_i64 :: Pod(i64){layout = "i64"}
pod_f32 :: Pod(f32){layout = "f32"}
pod_f64 :: Pod(f64){layout = "f64"}
pod_bool :: Pod(bool){layout = "bool"}
pod_b8 :: Pod(b8){layout = "b8"}
pod_b32 :: Pod(b32){layout = "b32"}
pod_vector2 :: Pod(Vector2){layout = "Vector2"}
pod_vector3 :: Pod(Vector3){layout = "Vector3"}
pod_vector4 :: Pod(Vector4){layout = "Vector4"}
pod_vector2i :: Pod(Vector2i){layout = "Vector2i"}
pod_vector3i :: Pod(Vector3i){layout = "Vector3i"}
pod_vector4i :: Pod(Vector4i){layout = "Vector4i"}
pod_color :: Pod(Color){layout = "Color"}
pod_quaternion :: Pod(Quaternion){layout = "Quaternion"}
pod_basis :: Pod(Basis){layout = "Basis"}
pod_transform2d :: Pod(Transform2D){layout = "Transform2D"}
pod_transform3d :: Pod(Transform3D){layout = "Transform3D"}
pod_handle :: Pod(Handle){layout = "Handle"}

// The proof for `[N]T` from the proof for `T`. The file names its layout `[N]` and `T`'s layout.
pod_array :: proc "contextless" (p: Pod($T), $N: int) -> Pod([N]T) where N > 0 {
	assert_contextless(p.count == 0, "pod_array: an array of arrays: mark a struct // pod instead")
	return {layout = p.layout, count = N}
}

// Text as one column: string i is `bytes[offsets[i]:offsets[i + 1]]`, `len(offsets) - 1` strings.
// A zero Text_Column holds no strings. Load checks the offsets and that every string is UTF-8.
Text_Column :: struct {
	offsets: []u32,
	bytes:   []u8,
}

// A column's migration from an older layout: `old` holds `count` elements of the file's version
// `from_version`, laid out as `old_layout` names; fill `out`, `count` zeroed elements of the
// table's type. Return false to refuse the load.
Save_Migrate :: #type proc(from_version: u32, old: []u8, old_layout: string, out: []u8) -> bool

Save_Kind :: enum u8 {
	Slice, // ^[]T: one block of len elements
	Value, // ^T: one block of one element
	Text,  // ^Text_Column: blocks name.off and name.bytes
	Pool,  // ^Handle_Pool: blocks name.gens, name.slot_dense, name.dense_slot and name.head
}

// One entry of a save table. Make it with save_column, save_value, save_text or save_pool.
Save_Column :: struct {
	name:      string,
	kind:      Save_Kind,
	target:    rawptr,
	elem_size: int,
	elem_align: int,
	layout:    string,
	count:     int, // from pod_array: the layout is `[count]layout`
	version:   u32,
	migrate:   Save_Migrate,
	optional:  bool,
}

// What save_load did beside loading each column as saved. The slices and strings live in the
// temp allocator: they last until the current engine call returns.
Load_Report :: struct {
	skipped:   []string, // directory entries the table does not name
	defaulted: []string, // optional columns the file lacks, zero-filled
	migrated:  []string, // columns loaded through their migrate proc
}

// A slice column. Its memory must come from the allocator save_load is given, which frees it on
// a load. `version` above 1 needs `migrate`.
save_column :: proc(name: string, target: ^[]$T, pod: Pod(T), version: u32 = 1, migrate: Save_Migrate = nil, optional := false) -> Save_Column {
	return {name = name, kind = .Slice, target = target, elem_size = size_of(T), elem_align = align_of(T), layout = pod.layout, count = pod.count, version = version, migrate = migrate, optional = optional}
}

// One value, saved as a one-element column. Load copies into `target^`; it allocates nothing.
save_value :: proc(name: string, target: ^$T, pod: Pod(T), version: u32 = 1, migrate: Save_Migrate = nil, optional := false) -> Save_Column {
	return {name = name, kind = .Value, target = target, elem_size = size_of(T), elem_align = align_of(T), layout = pod.layout, count = pod.count, version = version, migrate = migrate, optional = optional}
}

// A text column. Missing and optional, it loads as as many empty strings as the table's rows.
save_text :: proc(name: string, target: ^Text_Column, optional := false) -> Save_Column {
	return {name = name, kind = .Text, target = target, elem_size = 1, elem_align = 4, version = 1, optional = optional}
}

// A Handle_Pool: its slots, generations and free list. Load checks that it is one a pool could
// reach (see save_pool_sound). A pool cannot be optional.
save_pool :: proc(name: string, target: ^Handle_Pool) -> Save_Column {
	return {name = name, kind = .Pool, target = target, elem_size = 4, elem_align = 8, version = 1}
}

// The block layouts of the compound columns.
@(private) SAVE_POOL_HEAD_LAYOUT :: "Pool_Head{free_head:u32@0;_:[4]u8@4;count:u64@8}/16"
@(private)
Save_Pool_Head :: struct {
	free_head: u32,
	_:         [4]u8,
	count:     u64,
}
#assert(size_of(Save_Pool_Head) == 16)

// One block of the file: a whole column, or one part of a text column or a pool.
@(private)
Save_Block :: struct {
	name:      string,
	layout:    string, // the element layout; `count_prefix` > 0 makes it `[count_prefix]layout`
	count_prefix: int,
	version:   u32,
	elem_size: int,
	count:     int,
	single:    bool,   // a one-element block: a value or a pool's head
	data:      []u8,   // save: the bytes to write
	column:    int,    // the table entry it belongs to
}

// The blocks of the table, names in temp. False on a table this package refuses.
@(private)
save_blocks :: proc(cols: []Save_Column, loc: runtime.Source_Code_Location) -> (blocks: [dynamic]Save_Block, ok: bool) {
	blocks = make([dynamic]Save_Block, 0, len(cols) * 4, context.temp_allocator)
	for &c, ci in cols {
		if !save_column_sound(cols, ci, loc) { return }
		part :: proc(c: ^Save_Column, suffix: string) -> string {
			return strings.concatenate({c.name, suffix}, context.temp_allocator) if suffix != "" else c.name
		}
		u32_block :: proc(c: ^Save_Column, ci: int, suffix: string, xs: []u32) -> Save_Block {
			return {name = part(c, suffix), layout = "u32", version = 1, elem_size = 4, count = len(xs), data = mem.slice_to_bytes(xs), column = ci}
		}
		switch c.kind {
		case .Slice:
			raw := (^runtime.Raw_Slice)(c.target)^
			append(&blocks, Save_Block{name = c.name, layout = c.layout, count_prefix = c.count, version = c.version, elem_size = c.elem_size, count = raw.len, data = ([^]u8)(raw.data)[:raw.len * c.elem_size], column = ci})
		case .Value:
			append(&blocks, Save_Block{name = c.name, layout = c.layout, count_prefix = c.count, version = c.version, elem_size = c.elem_size, count = 1, single = true, data = ([^]u8)(c.target)[:c.elem_size], column = ci})
		case .Text:
			t := (^Text_Column)(c.target)
			@(static, rodata) none := [1]u32{0}
			offsets := t.offsets if len(t.offsets) > 0 else none[:]
			append(&blocks, u32_block(&c, ci, ".off", offsets))
			append(&blocks, Save_Block{name = part(&c, ".bytes"), layout = "u8", version = 1, elem_size = 1, count = len(t.bytes), data = t.bytes, column = ci})
		case .Pool:
			p := (^Handle_Pool)(c.target)
			append(&blocks, u32_block(&c, ci, ".gens", p.gens))
			append(&blocks, u32_block(&c, ci, ".slot_dense", p.slot_dense))
			append(&blocks, u32_block(&c, ci, ".dense_slot", p.dense_slot))
			head := new(Save_Pool_Head, context.temp_allocator)
			head^ = {free_head = p.free_head, count = u64(p.count)}
			append(&blocks, Save_Block{name = part(&c, ".head"), layout = SAVE_POOL_HEAD_LAYOUT, version = 1, elem_size = size_of(Save_Pool_Head), count = 1, single = true, data = mem.ptr_to_bytes(head), column = ci})
		}
	}
	for b, i in blocks {
		if len(b.name) == 0 || len(b.name) > SAVE_NAME_MAX {
			error("odin: save: column name %q is %d bytes; it takes 1 to %d", b.name, len(b.name), SAVE_NAME_MAX, loc = loc)
			return
		}
		for o in blocks[:i] {
			if o.name == b.name {
				error("odin: save: two columns are named %q", b.name, loc = loc)
				return
			}
		}
	}
	ok = true
	return
}

// The table entry's own rules: version, migrate and a layout that matches its element size.
@(private)
save_column_sound :: proc(cols: []Save_Column, ci: int, loc: runtime.Source_Code_Location) -> bool {
	c := &cols[ci]
	if c.target == nil {
		error("odin: save: column %q has a nil target", c.name, loc = loc)
		return false
	}
	if c.version == 0 || (c.version != 1 && c.migrate == nil) {
		error("odin: save: column %q has version %d; a version other than 1 needs a migrate proc", c.name, c.version, loc = loc)
		return false
	}
	if c.kind == .Pool && c.optional {
		error("odin: save: pool %q cannot be optional", c.name, loc = loc)
		return false
	}
	if c.kind != .Slice && c.kind != .Value { return true }
	checks := make([dynamic]Pod_Check, context.temp_allocator)
	size, parsed := pod_checks(c.layout, &checks)
	n := max(c.count, 1)
	if !parsed || size * n != c.elem_size {
		error("odin: save: column %q: its layout %q does not describe %d-byte elements, or holds over %d checked fields: rerun tools/odin_podgen.py", c.name, c.layout, c.elem_size, SAVE_CHECKS_MAX, loc = loc)
		return false
	}
	return true
}

// The layout as the file names it: `[count]layout` for a pod_array, else the layout.
@(private)
block_layout :: proc(b: Save_Block) -> string {
	if b.count_prefix == 0 { return b.layout }
	buf: [24]u8
	return strings.concatenate({"[", string_of_count(buf[:], b.count_prefix), "]", b.layout}, context.temp_allocator)
}

@(private)
string_of_count :: proc "contextless" (buf: []u8, n: int) -> string {
	i := len(buf)
	v := n
	for {
		i -= 1
		buf[i] = u8('0' + v % 10)
		v /= 10
		if v == 0 { break }
	}
	return string(buf[i:])
}

@(private)
align_up :: #force_inline proc "contextless" (n, a: int) -> int { return (n + a - 1) &~ (a - 1) }

@(private)
put_u16 :: #force_inline proc "contextless" (buf: []u8, at: int, v: u16) { intrinsics.unaligned_store((^u16)(&buf[at]), v) }
@(private)
put_u32 :: #force_inline proc "contextless" (buf: []u8, at: int, v: u32) { intrinsics.unaligned_store((^u32)(&buf[at]), v) }
@(private)
put_u64 :: #force_inline proc "contextless" (buf: []u8, at: int, v: u64) { intrinsics.unaligned_store((^u64)(&buf[at]), v) }
@(private)
get_u16 :: #force_inline proc "contextless" (buf: []u8, at: int) -> u16 { return intrinsics.unaligned_load((^u16)(&buf[at])) }
@(private)
get_u32 :: #force_inline proc "contextless" (buf: []u8, at: int) -> u32 { return intrinsics.unaligned_load((^u32)(&buf[at])) }
@(private)
get_u64 :: #force_inline proc "contextless" (buf: []u8, at: int) -> u64 { return intrinsics.unaligned_load((^u64)(&buf[at])) }

// Writes every column of `cols` to `path` (`"user://..."`): to `<path>.tmp`, synced to the disk,
// then renamed over `path`, so a failed write leaves the file that was there. False, with an engine
// error, on a table it refuses or a write that fails, as on a full disk. True means the save is in
// place; if only the sync of its directory failed, that is logged as an error too.
save_write :: proc(path: string, cols: []Save_Column, loc := #caller_location) -> bool {
	blocks, ok := save_blocks(cols, loc)
	if !ok { return false }
	if len(blocks) > SAVE_MAX_COLUMNS {
		error("odin: save_write: the table has %d blocks; a file holds at most %d", len(blocks), SAVE_MAX_COLUMNS, loc = loc)
		return false
	}
	layouts := make([]string, len(blocks), context.temp_allocator)
	dir_bytes := 0
	for b, i in blocks {
		layouts[i] = block_layout(b)
		if len(layouts[i]) > SAVE_LAYOUT_MAX {
			error("odin: save_write: column %q has a layout over %d bytes", b.name, SAVE_LAYOUT_MAX, loc = loc)
			return false
		}
		dir_bytes += SAVE_ENTRY_FIXED + len(b.name) + len(layouts[i])
	}
	offsets := make([]int, len(blocks), context.temp_allocator)
	size := SAVE_HEADER_BYTES + dir_bytes
	for b, i in blocks {
		size = align_up(size, SAVE_BLOCK_ALIGN)
		offsets[i] = size
		size += len(b.data)
	}
	// Every byte is written below, the gaps before the blocks included.
	buf, no_memory := mem.alloc_bytes_non_zeroed(size)
	if no_memory != nil {
		error("odin: save_write: no memory for the %d bytes of %s", size, path, loc = loc)
		return false
	}
	defer delete(buf)
	copy(buf[0:4], SAVE_MAGIC)
	put_u32(buf, 4, SAVE_FORMAT_VERSION)
	put_u32(buf, 8, u32(len(blocks)))
	put_u32(buf, 12, 0)
	put_u64(buf, 16, u64(size))
	put_u32(buf, 28, u32(dir_bytes))
	at := SAVE_HEADER_BYTES
	for b, i in blocks {
		put_u16(buf, at, u16(len(b.name))); at += 2
		at += copy(buf[at:], b.name)
		put_u16(buf, at, u16(len(layouts[i]))); at += 2
		at += copy(buf[at:], layouts[i])
		put_u32(buf, at, b.version); at += 4
		put_u32(buf, at, u32(b.elem_size)); at += 4
		put_u64(buf, at, u64(b.count)); at += 8
		put_u64(buf, at, u64(offsets[i])); at += 8
		put_u64(buf, at, u64(len(b.data))); at += 8
	}
	for b, i in blocks {
		mem.zero_slice(buf[at:offsets[i]])
		at = offsets[i] + copy(buf[offsets[i]:], b.data)
	}
	put_u32(buf, 24, crc32_of(buf[SAVE_HEADER_BYTES:]))
	return save_store(path, buf, loc)
}

// Stores `data` in `<path>.tmp`, then renames it over `path`. Written with core:os, not the engine's
// FileAccess, whose flush drops the C library's result: on a full disk it lost the last bytes of a
// file and reported success.
@(private)
save_store :: proc(path: string, data: []u8, loc: runtime.Source_Code_Location) -> bool {
	target := save_global_path(path)
	tmp := strings.concatenate({target, ".tmp"}, context.temp_allocator)
	step, err := save_file_write(tmp, data)
	if err == nil {
		step = "rename"
		err = os.rename(tmp, target)
	}
	if err != nil {
		error("odin: save_write: cannot %s %s.tmp: %s", step, path, os.error_string(err), loc = loc)
		// Not one that `open` refused: it is not ours.
		if step != "open" { os.remove(tmp) }
		return false
	}
	// Until the directory is on the disk too, a power cut can bring the old file back.
	when ODIN_OS == .Linux {
		if err = save_directory_sync(target); err != nil {
			error("odin: save_write: %s is saved, but its directory cannot be synced: %s", path, os.error_string(err), loc = loc)
		}
	}
	return true
}

// `path` as the operating system knows it, `user://` and `res://` resolved, in temp memory.
@(private)
save_global_path :: proc(path: string) -> string {
	given := string_of(path)
	defer destroy[.STRING](&given)
	global := project_settings_globalize_path(project_settings_singleton(), given)
	defer destroy[.STRING](&global)
	return utf8_string(global, context.temp_allocator)
}

// Makes the file `name` hold `data`, on the disk and not only in the system's cache when it
// returns. On an error, `step` is what failed.
@(private)
save_file_write :: proc(name: string, data: []u8) -> (step: string, err: os.Error) {
	f: ^os.File
	if f, err = os.open(name, {.Write, .Create, .Trunc}, os.Permissions_Default_File); err != nil { return "open", err }
	step = "write"
	if _, err = os.write(f, data); err == nil {
		step = "sync"
		err = os.sync(f)
	}
	closed := os.close(f)
	if err == nil && closed != nil { return "close", closed }
	return
}

when ODIN_OS == .Linux {
	// Puts the directory of the file `name` on the disk, so a rename in it survives a power cut.
	@(private)
	save_directory_sync :: proc(name: string) -> os.Error {
		slash := strings.last_index_byte(name, '/')
		dir := name[:max(slash, 1)] if slash >= 0 else "."
		f, err := os.open(dir)
		if err != nil { return err }
		err = os.sync(f)
		closed := os.close(f)
		return err if err != nil else closed
	}
}

// One directory entry as read, its strings inside the file's bytes.
@(private)
Save_Entry :: struct {
	name, layout: string,
	version:      u32,
	elem_size:    int,
	count:        int,
	offset:       int,
	bytes:        int,
	used:         bool,
}

// Loads every column of `cols` from `path`, all or nothing. It refuses, with one engine error and
// every target as it was, a file over `max_bytes`, one this format does not describe exactly, a
// column the table needs that the file lacks, a layout that changed without a migration, and
// data a column cannot hold (bools other than 0 or 1, enum values the type lacks, padding that is
// not zero, text that is not UTF-8, a pool no sequence of adds and removes could reach). New
// memory comes from `allocator`, which also frees the targets' old memory.
save_load :: proc(path: string, cols: []Save_Column, max_bytes := SAVE_DEFAULT_MAX_BYTES, allocator := context.allocator, loc := #caller_location) -> (report: Load_Report, ok: bool) {
	gpath := string_of(path)
	defer destroy[.STRING](&gpath)
	f := file_access_open(gpath, .READ)
	if f == nil {
		error("odin: save_load cannot open %s: %v", path, file_access_get_open_error(), loc = loc)
		return
	}
	n := file_access_get_length(f)
	if n > i64(max_bytes) {
		file_access_close(f)
		release(f)
		error("odin: save_load: %s is %d bytes, over max_bytes %d", path, n, max_bytes, loc = loc)
		return
	}
	pba := file_access_get_buffer(f, n)
	defer destroy[.PACKED_BYTE_ARRAY](&pba)
	file_access_close(f)
	release(f)
	buf := packed_read_byte(&pba)
	if i64(len(buf)) != n {
		error("odin: save_load read %d of %d bytes of %s", len(buf), n, path, loc = loc)
		return
	}
	entries, read := save_read_directory(buf, path, loc)
	if !read { return }
	return save_load_entries(buf, entries, cols, path, allocator, loc)
}

// The header and directory, checked: false with an engine error on anything out of place.
@(private)
save_read_directory :: proc(buf: []u8, path: string, loc: runtime.Source_Code_Location) -> (entries: []Save_Entry, ok: bool) {
	size := len(buf)
	if size < SAVE_HEADER_BYTES || string(buf[0:4]) != SAVE_MAGIC {
		error("odin: save_load: %s is not a save file", path, loc = loc)
		return
	}
	if v := get_u32(buf, 4); v != SAVE_FORMAT_VERSION {
		error("odin: save_load: %s has format version %d; this build reads %d", path, v, SAVE_FORMAT_VERSION, loc = loc)
		return
	}
	if flags := get_u32(buf, 12); flags != 0 {
		error("odin: save_load: %s has flags %x; this build knows none", path, flags, loc = loc)
		return
	}
	if fs := get_u64(buf, 16); fs != u64(size) {
		error("odin: save_load: %s says it is %d bytes but is %d", path, fs, size, loc = loc)
		return
	}
	if crc := crc32_of(buf[SAVE_HEADER_BYTES:]); crc != get_u32(buf, 24) {
		error("odin: save_load: %s fails its checksum", path, loc = loc)
		return
	}
	count := int(get_u32(buf, 8))
	if count > SAVE_MAX_COLUMNS {
		error("odin: save_load: %s has %d blocks; a file holds at most %d", path, count, SAVE_MAX_COLUMNS, loc = loc)
		return
	}
	dir_end := SAVE_HEADER_BYTES + int(get_u32(buf, 28))
	if dir_end > size || count > (dir_end - SAVE_HEADER_BYTES) / SAVE_ENTRY_FIXED {
		error("odin: save_load: %s has a directory that does not fit", path, loc = loc)
		return
	}
	entries = make([]Save_Entry, count, context.temp_allocator)
	at := SAVE_HEADER_BYTES
	for &e in entries {
		if !save_read_entry(buf[:dir_end], &at, &e) {
			error("odin: save_load: %s has a directory entry that does not fit", path, loc = loc)
			return
		}
	}
	if at != dir_end {
		error("odin: save_load: %s has %d stray directory bytes", path, dir_end - at, loc = loc)
		return
	}
	return entries, save_blocks_sound(entries, dir_end, size, path, loc)
}

@(private)
save_read_entry :: proc(dir: []u8, at: ^int, e: ^Save_Entry) -> bool {
	if at^ + 2 > len(dir) { return false }
	name_len := int(get_u16(dir, at^))
	if at^ + 2 + name_len + 2 > len(dir) { return false }
	e.name = string(dir[at^ + 2:][:name_len])
	at^ += 2 + name_len
	layout_len := int(get_u16(dir, at^))
	if at^ + 2 + layout_len + SAVE_ENTRY_FIXED - 4 > len(dir) { return false }
	e.layout = string(dir[at^ + 2:][:layout_len])
	at^ += 2 + layout_len
	e.version = get_u32(dir, at^)
	elem := get_u32(dir, at^ + 4)
	count := get_u64(dir, at^ + 8)
	offset := get_u64(dir, at^ + 16)
	bytes := get_u64(dir, at^ + 24)
	at^ += SAVE_ENTRY_FIXED - 4
	// Every size below is checked against the file's, which max_bytes bounds, before it is an int.
	limit := u64(len(dir)) << 32
	if elem == 0 || count > limit / u64(elem) || u64(elem) * count != bytes || offset > limit || bytes > limit { return false }
	e.elem_size, e.count, e.offset, e.bytes = int(elem), int(count), int(offset), int(bytes)
	return true
}

// Blocks inside the file, after the directory, aligned, not overlapping; names unique and set.
@(private)
save_blocks_sound :: proc(entries: []Save_Entry, dir_end, size: int, path: string, loc: runtime.Source_Code_Location) -> bool {
	order := make([]Save_Entry, len(entries), context.temp_allocator)
	copy(order, entries)
	slice.sort_by(order, proc(a, b: Save_Entry) -> bool { return a.offset < b.offset })
	end := dir_end
	for e in order {
		if e.offset % SAVE_BLOCK_ALIGN != 0 || e.offset < end || e.bytes > size - e.offset {
			error("odin: save_load: %s has column %q out of place", path, e.name, loc = loc)
			return false
		}
		end = e.offset + e.bytes
	}
	seen := make(map[string]struct{}, len(entries), context.temp_allocator)
	for e in entries {
		if len(e.name) == 0 {
			error("odin: save_load: %s has a column with no name", path, loc = loc)
			return false
		}
		if e.name in seen {
			error("odin: save_load: %s names column %q twice", path, e.name, loc = loc)
			return false
		}
		seen[e.name] = {}
	}
	return true
}

// A block's new memory and what became of it.
@(private)
Save_Staged :: struct {
	data:      []u8,
	count:     int,
	found:     bool,
	defaulted: bool,
	migrated:  bool,
}

@(private)
save_find :: proc(entries: []Save_Entry, name: string) -> int {
	for &e, i in entries {
		if e.name == name {
			e.used = true
			return i
		}
	}
	return -1
}

@(private)
save_load_entries :: proc(buf: []u8, entries: []Save_Entry, cols: []Save_Column, path: string, allocator: mem.Allocator, loc: runtime.Source_Code_Location) -> (report: Load_Report, ok: bool) {
	blocks, sound := save_blocks(cols, loc)
	if !sound { return }
	staged := make([]Save_Staged, len(blocks), context.temp_allocator)
	defer if !ok {
		for s in staged { if s.data != nil { mem.free_bytes(s.data, allocator) } }
	}
	found := make([]int, len(blocks), context.temp_allocator)
	for b, i in blocks {
		found[i] = save_find(entries, b.name)
		if found[i] < 0 && !cols[b.column].optional {
			error("odin: save_load: %s lacks column %q", path, b.name, loc = loc)
			return
		}
	}
	for b, i in blocks {
		if found[i] < 0 { continue }
		if !save_stage(buf, entries[found[i]], b, cols[b.column], &staged[i], path, allocator, loc) { return }
	}
	if !save_stage_defaults(blocks[:], cols, staged, path, allocator, loc) { return }
	if !save_compound_sound(blocks[:], cols, staged, path, loc) { return }
	report = save_report(entries, blocks[:], cols, staged)
	save_swap(blocks[:], cols, staged, allocator)
	ok = true
	return
}

// Copies or migrates the entry's data into new memory and checks every element.
@(private)
save_stage :: proc(buf: []u8, e: Save_Entry, b: Save_Block, c: Save_Column, s: ^Save_Staged, path: string, allocator: mem.Allocator, loc: runtime.Source_Code_Location) -> bool {
	same := e.layout == block_layout(b) && e.elem_size == b.elem_size
	if e.version > b.version {
		error("odin: save_load: %s has column %q at version %d, newer than this build's %d", path, b.name, e.version, b.version, loc = loc)
		return false
	}
	if e.version < b.version && c.migrate == nil {
		error("odin: save_load: %s has column %q at version %d, older than this build's %d, and it has no migrate proc", path, b.name, e.version, b.version, loc = loc)
		return false
	}
	if e.version == b.version && !same {
		error("odin: save_load: %s has column %q as %q (%d bytes); the table has %q (%d bytes) at the same version: bump its version and give a migrate proc", path, b.name, e.layout, e.elem_size, block_layout(b), b.elem_size, loc = loc)
		return false
	}
	if b.single && e.count != 1 {
		error("odin: save_load: %s has %d elements in one-value column %q", path, e.count, b.name, loc = loc)
		return false
	}
	old := buf[e.offset:][:e.bytes]
	data, alloc_err := mem.alloc_bytes(e.count * b.elem_size, max(c.elem_align, 1), allocator)
	if alloc_err != nil {
		error("odin: save_load cannot allocate %d bytes for column %q", e.count * b.elem_size, b.name, loc = loc)
		return false
	}
	s^ = {data = data, count = e.count, found = true, migrated = e.version < b.version}
	if s.migrated {
		if !c.migrate(e.version, old, e.layout, data) {
			error("odin: save_load: the migrate proc of column %q refused %s's version %d", b.name, path, e.version, loc = loc)
			return false
		}
	} else {
		copy(data, old)
	}
	return save_elements_sound(b, data, path, loc)
}

// Every element's bools, enums and padding.
@(private)
save_elements_sound :: proc(b: Save_Block, data: []u8, path: string, loc: runtime.Source_Code_Location) -> bool {
	checks := make([dynamic]Pod_Check, context.temp_allocator)
	esize, parsed := pod_checks(b.layout, &checks)
	assert(parsed, "save_load: a table layout parses at save_blocks")
	if len(checks) == 0 { return true }
	row := b.elem_size
	n := max(b.count_prefix, 1)
	for r := 0; r + row <= len(data); r += row {
		for k in 0 ..< n {
			base := r + k * esize
			for ch in checks {
				if !pod_check_ok(ch, data[base + ch.offset:][:ch.size]) {
					error("odin: save_load: %s has column %q element %d holding %s", path, b.name, r / row, pod_check_what(ch), loc = loc)
					return false
				}
			}
		}
	}
	return true
}

// Missing optional columns, zero-filled: as many rows as the table's pool has slots when it has a
// pool, else as many as the slice columns it loaded, which must agree.
@(private)
save_stage_defaults :: proc(blocks: []Save_Block, cols: []Save_Column, staged: []Save_Staged, path: string, allocator: mem.Allocator, loc: runtime.Source_Code_Location) -> bool {
	rows, agree, pool := 0, true, false
	seen := false
	for b, i in blocks {
		c := cols[b.column]
		if c.kind == .Pool && strings.has_suffix(b.name, ".gens") {
			rows, pool = staged[i].count, true
		} else if c.kind == .Slice && staged[i].found && !pool {
			if seen && rows != staged[i].count { agree = false }
			rows, seen = staged[i].count, true
		}
	}
	for b, i in blocks {
		if staged[i].found { continue }
		c := cols[b.column]
		if !pool && !agree && c.kind != .Value {
			error("odin: save_load: %s lacks optional column %q, and its loaded columns differ in length", path, b.name, loc = loc)
			return false
		}
		count := rows
		switch {
		case b.single:                           count = 1
		case strings.has_suffix(b.name, ".off"): count = rows + 1
		case c.kind == .Text:                    count = 0 // the text bytes
		}
		data, err := mem.alloc_bytes(count * b.elem_size, max(c.elem_align, 1), allocator)
		if err != nil {
			error("odin: save_load cannot allocate %d bytes for column %q", count * b.elem_size, b.name, loc = loc)
			return false
		}
		staged[i] = {data = data, count = count, defaulted = true}
	}
	return true
}

// The checks across a compound column's blocks: text offsets and UTF-8, a pool's links.
@(private)
save_compound_sound :: proc(blocks: []Save_Block, cols: []Save_Column, staged: []Save_Staged, path: string, loc: runtime.Source_Code_Location) -> bool {
	for b, i in blocks {
		c := cols[b.column]
		if i > 0 && blocks[i - 1].column == b.column { continue } // a later part of the column
		switch c.kind {
		case .Slice, .Value:
		case .Text:
			offsets := mem.slice_data_cast([]u32, staged[i].data)
			if !text_sound(offsets, staged[i + 1].data) {
				error("odin: save_load: %s has text column %q with offsets out of order or text that is not UTF-8", path, c.name, loc = loc)
				return false
			}
		case .Pool:
			p := save_pool_staged(staged[i:][:4])
			if why := save_pool_sound(&p); why != "" {
				error("odin: save_load: %s has pool %q that no adds and removes could reach: %s", path, c.name, why, loc = loc)
				return false
			}
		}
	}
	return true
}

@(private)
text_sound :: proc(offsets: []u32, bytes: []u8) -> bool {
	if len(offsets) == 0 || offsets[0] != 0 || int(offsets[len(offsets) - 1]) != len(bytes) { return false }
	for i in 1 ..< len(offsets) {
		if offsets[i] < offsets[i - 1] || int(offsets[i]) > len(bytes) { return false }
		if !utf8.valid_string(string(bytes[offsets[i - 1]:offsets[i]])) { return false }
	}
	return true
}

// A pool over the staged blocks gens, slot_dense, dense_slot, head, owning none of them.
@(private)
save_pool_staged :: proc(s: []Save_Staged) -> Handle_Pool {
	head := (^Save_Pool_Head)(raw_data(s[3].data))
	return {
		gens       = mem.slice_data_cast([]u32, s[0].data),
		slot_dense = mem.slice_data_cast([]u32, s[1].data),
		dense_slot = mem.slice_data_cast([]u32, s[2].data),
		free_head  = head.free_head,
		count      = int(min(head.count, u64(max(int)))),
	}
}

// Why `p` is not a pool that handle_pool_make and a sequence of adds and removes could reach, or
// "" when it is. Live rows map to slots and back; the free list runs through the other slots only,
// each once, and ends; every generation is nonzero. Rows at or past count hold anything.
save_pool_sound :: proc(p: ^Handle_Pool) -> string {
	cap := len(p.gens)
	if cap >= int(HANDLE_NO_SLOT) { return "too many slots" }
	if len(p.slot_dense) != cap || len(p.dense_slot) != cap { return "its arrays differ in length" }
	if p.count < 0 || p.count > cap { return "more live entries than slots" }
	for g in p.gens { if g == 0 { return "a generation of 0" } }
	for d in 0 ..< p.count {
		s := p.dense_slot[d]
		if int(s) >= cap || p.slot_dense[s] != u32(d) { return "a live row and its slot disagree" }
	}
	visited := make([]bool, cap, context.temp_allocator)
	free := 0
	s := p.free_head
	for s != HANDLE_NO_SLOT {
		if int(s) >= cap { return "a free-list link out of range" }
		if visited[s] { return "a free list with a cycle" }
		visited[s] = true
		next := p.slot_dense[s]
		if int(next) < p.count && p.dense_slot[next] == s { return "a live slot on the free list" }
		free += 1
		s = next
	}
	if free != cap - p.count { return "a free list that misses free slots" }
	return ""
}

// The report, its names cloned into temp.
@(private)
save_report :: proc(entries: []Save_Entry, blocks: []Save_Block, cols: []Save_Column, staged: []Save_Staged) -> (r: Load_Report) {
	skipped := make([dynamic]string, 0, len(entries), context.temp_allocator)
	defaulted := make([dynamic]string, 0, len(blocks), context.temp_allocator)
	migrated := make([dynamic]string, 0, len(blocks), context.temp_allocator)
	for e in entries {
		if !e.used { append(&skipped, strings.clone(e.name, context.temp_allocator)) }
	}
	for b, i in blocks {
		first := i == 0 || blocks[i - 1].column != b.column
		if !first { continue }
		if staged[i].defaulted { append(&defaulted, cols[b.column].name) }
		if staged[i].migrated { append(&migrated, cols[b.column].name) }
	}
	return {skipped = skipped[:], defaulted = defaulted[:], migrated = migrated[:]}
}

// Every target takes its new memory; the old is freed.
@(private)
save_swap :: proc(blocks: []Save_Block, cols: []Save_Column, staged: []Save_Staged, allocator: mem.Allocator) {
	swap :: proc(target: rawptr, s: ^Save_Staged, allocator: mem.Allocator) {
		raw := (^runtime.Raw_Slice)(target)
		if raw.data != nil { mem.free(raw.data, allocator) }
		raw^ = {data = raw_data(s.data), len = s.count}
		s.data = nil
	}
	for b, i in blocks {
		if i > 0 && blocks[i - 1].column == b.column { continue }
		c := cols[b.column]
		switch c.kind {
		case .Slice:
			swap(c.target, &staged[i], allocator)
		case .Value:
			copy(([^]u8)(c.target)[:c.elem_size], staged[i].data)
			mem.free_bytes(staged[i].data, allocator)
			staged[i].data = nil
		case .Text:
			t := (^Text_Column)(c.target)
			swap(&t.offsets, &staged[i], allocator)
			swap(&t.bytes, &staged[i + 1], allocator)
		case .Pool:
			p := (^Handle_Pool)(c.target)
			head := (^Save_Pool_Head)(raw_data(staged[i + 3].data))^
			swap(&p.gens, &staged[i], allocator)
			swap(&p.slot_dense, &staged[i + 1], allocator)
			swap(&p.dense_slot, &staged[i + 2], allocator)
			p.free_head, p.count = head.free_head, int(head.count)
			mem.free_bytes(staged[i + 3].data, allocator)
			staged[i + 3].data = nil
		}
	}
}

// A byte range of every element that load checks: a bool is 0 or 1, padding is zero, an enum
// holds one of its values.
Pod_Check :: struct {
	offset, size: int,
	kind:         enum u8 { Bool, Zero, Enum },
	signed:       bool,
	values:       []i64,
}

@(private)
Pod_Scalar :: struct { name: string, size: int, signed, is_bool, is_int: bool }

@(private, rodata)
POD_SCALARS := [?]Pod_Scalar{
	{"u8", 1, false, false, true}, {"i8", 1, true, false, true}, {"u16", 2, false, false, true},
	{"i16", 2, true, false, true}, {"u32", 4, false, false, true}, {"i32", 4, true, false, true},
	{"u64", 8, false, false, true}, {"i64", 8, true, false, true}, {"int", 8, true, false, true},
	{"uint", 8, false, false, true}, {"f32", 4, false, false, false}, {"f64", 8, false, false, false},
	{"bool", 1, false, true, false}, {"b8", 1, false, true, false}, {"b16", 2, false, true, false},
	{"b32", 4, false, true, false}, {"b64", 8, false, true, false},
	{"Vector2", 8, false, false, false}, {"Vector3", 12, false, false, false},
	{"Vector4", 16, false, false, false}, {"Vector2i", 8, false, false, false},
	{"Vector3i", 12, false, false, false}, {"Vector4i", 16, false, false, false},
	{"Color", 16, false, false, false}, {"Quaternion", 16, false, false, false},
	{"Basis", 36, false, false, false}, {"Transform2D", 24, false, false, false},
	{"Transform3D", 48, false, false, false}, {"Handle", 8, false, false, false},
	{"Rect2", 16, false, false, false}, {"Rect2i", 16, false, false, false},
	{"Plane", 16, false, false, false}, {"AABB", 24, false, false, false},
	{"Projection", 64, false, false, false},
}

@(private)
Pod_Parser :: struct {
	s:      string,
	at:     int,
	checks: ^[dynamic]Pod_Check,
	ok:     bool,
}

// The element size `layout` names, its checks appended to `checks` at offsets from the element's
// start. The grammar, which tools/odin_podgen.py writes:
//   type   = scalar | "[" N "]" type | Name "{" field (";" field)* "}/" size | Name "=" int "(" v ("," v)* ")"
//   field  = name ":" type "@" offset
// Fields come in order with no gap; a field named _ is padding, which must be zero. An enum
// check's values are in context.temp_allocator.
pod_checks :: proc(layout: string, checks: ^[dynamic]Pod_Check) -> (size: int, ok: bool) {
	p := Pod_Parser{s = layout, checks = checks, ok = true}
	size = pod_parse_type(&p, 0)
	return size, p.ok && p.at == len(layout) && size > 0
}

@(private)
pod_peek :: #force_inline proc(p: ^Pod_Parser, c: u8) -> bool { return p.at < len(p.s) && p.s[p.at] == c }

@(private)
pod_expect :: proc(p: ^Pod_Parser, c: u8) {
	if pod_peek(p, c) { p.at += 1 } else { p.ok = false }
}

@(private)
pod_parse_ident :: proc(p: ^Pod_Parser) -> string {
	start := p.at
	for p.at < len(p.s) {
		c := p.s[p.at]
		if !(c == '_' || c >= '0' && c <= '9' || c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z') { break }
		p.at += 1
	}
	if p.at == start { p.ok = false }
	return p.s[start:p.at]
}

@(private)
pod_parse_int :: proc(p: ^Pod_Parser) -> i64 {
	neg := pod_peek(p, '-')
	if neg { p.at += 1 }
	v: i64
	digits := 0
	for p.at < len(p.s) && p.s[p.at] >= '0' && p.s[p.at] <= '9' && digits < 18 {
		v = v * 10 + i64(p.s[p.at] - '0')
		p.at += 1
		digits += 1
	}
	if digits == 0 || p.at < len(p.s) && p.s[p.at] >= '0' && p.s[p.at] <= '9' { p.ok = false }
	return -v if neg else v
}

// Moves the checks from index `from` on by `by` bytes.
@(private)
pod_shift :: proc(p: ^Pod_Parser, from, by: int) {
	for &ch in p.checks[from:] { ch.offset += by }
}

@(private)
pod_parse_type :: proc(p: ^Pod_Parser, depth: int) -> int {
	if depth > 16 || !p.ok { p.ok = false; return 0 }
	if pod_peek(p, '[') {
		p.at += 1
		n := int(pod_parse_int(p))
		pod_expect(p, ']')
		first := len(p.checks)
		esize := pod_parse_type(p, depth + 1)
		last := len(p.checks)
		if !p.ok || n <= 0 || (last - first) * n > SAVE_CHECKS_MAX { p.ok = false; return 0 }
		for k in 1 ..< n {
			for j in first ..< last {
				ch := p.checks[j]
				ch.offset += k * esize
				append(p.checks, ch)
			}
		}
		return n * esize
	}
	name := pod_parse_ident(p)
	if pod_peek(p, '{') { return pod_parse_struct(p, depth) }
	if pod_peek(p, '=') { return pod_parse_enum(p) }
	for sc in POD_SCALARS {
		if sc.name != name { continue }
		if sc.is_bool { append(p.checks, Pod_Check{size = sc.size, kind = .Bool}) }
		return sc.size
	}
	p.ok = false
	return 0
}

@(private)
pod_parse_struct :: proc(p: ^Pod_Parser, depth: int) -> int {
	pod_expect(p, '{')
	end := 0
	for p.ok {
		field := pod_parse_ident(p)
		pod_expect(p, ':')
		first := len(p.checks)
		fsize := pod_parse_type(p, depth + 1)
		pod_expect(p, '@')
		off := int(pod_parse_int(p))
		if !p.ok || off != end { p.ok = false; return 0 }
		if field == "_" {
			resize(p.checks, first)
			append(p.checks, Pod_Check{offset = off, size = fsize, kind = .Zero})
		} else {
			pod_shift(p, first, off)
		}
		end = off + fsize
		if !pod_peek(p, ';') { break }
		p.at += 1
	}
	pod_expect(p, '}')
	pod_expect(p, '/')
	size := int(pod_parse_int(p))
	if size != end { p.ok = false }
	return size
}

@(private)
pod_parse_enum :: proc(p: ^Pod_Parser) -> int {
	pod_expect(p, '=')
	base := pod_parse_ident(p)
	sc: Pod_Scalar
	for s in POD_SCALARS { if s.name == base { sc = s } }
	if !sc.is_int { p.ok = false; return 0 }
	pod_expect(p, '(')
	values := make([dynamic]i64, 0, 8, context.temp_allocator)
	for p.ok && len(values) < SAVE_CHECKS_MAX {
		append(&values, pod_parse_int(p))
		if !pod_peek(p, ',') { break }
		p.at += 1
	}
	pod_expect(p, ')')
	append(p.checks, Pod_Check{size = sc.size, kind = .Enum, signed = sc.signed, values = values[:]})
	return sc.size
}

@(private)
pod_check_ok :: proc(ch: Pod_Check, b: []u8) -> bool {
	switch ch.kind {
	case .Zero:
		for x in b { if x != 0 { return false } }
		return true
	case .Bool:
		for x in b[1:] { if x != 0 { return false } }
		return b[0] <= 1
	case .Enum:
		v: i64
		switch ch.size {
		case 1: v = i64(i8(b[0])) if ch.signed else i64(b[0])
		case 2: v = i64(i16(get_u16(b, 0))) if ch.signed else i64(get_u16(b, 0))
		case 4: v = i64(i32(get_u32(b, 0))) if ch.signed else i64(get_u32(b, 0))
		case:   v = i64(get_u64(b, 0))
		}
		for x in ch.values { if x == v { return true } }
		return false
	}
	return false
}

@(private)
pod_check_what :: proc(ch: Pod_Check) -> string {
	switch ch.kind {
	case .Bool: return "a bool that is neither 0 nor 1"
	case .Zero: return "padding that is not zero"
	case .Enum: return "a value its enum lacks"
	}
	return ""
}
