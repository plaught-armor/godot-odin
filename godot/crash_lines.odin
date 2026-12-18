#+build linux
// The Odin file, line and proc of an address in this library, for the fatal-signal report
// (crash.odin). Hand-written.
//
// `crash_lines_load` reads the library's ELF symbol table and decodes its DWARF line table, at
// install, into sorted tables on the heap; `crash_lines_find` searches them from the signal
// handler, which may not allocate or read a file. The proc is the symbol that holds the address.
// When the address is in code inlined into it, `crash_lines_inlined` names each inlined proc from
// its DW_TAG_inlined_subroutine entry in .debug_info, with the call it stands in for, as
// `addr2line -i` does.
package godot

import "core:slice"
import "core:sys/posix"

@(private = "file")
Line_Row :: struct {
	addr: u64,
	// Index into `crash_line_files`.
	file: u32,
	// 0 for code of no line, such as what the compiler made up; `LINE_END` for the end of a
	// sequence: the addresses from it to the next row are in no unit.
	line: u32,
}

@(private = "file")
LINE_END :: ~u32(0)

@(private = "file")
Line_File :: struct {
	dir, name: string,
}

@(private = "file")
Func_Sym :: struct {
	addr, size: u64,
	// Offsets of the NUL-terminated name in `crash_strtab`, and of the name of the STT_FILE
	// symbol it is under, 0 for none.
	name, file: u32,
}

// The tables, sorted by address. `crash_line_bytes` and `crash_strtab` hold the strings the files
// and symbols point into.
@(private = "file")
crash_rows: []Line_Row
@(private = "file")
crash_line_files: []Line_File
@(private = "file")
crash_syms: []Func_Sym
@(private = "file")
crash_line_bytes, crash_strtab, crash_debug_str, crash_line_str: []byte
// The inlined procs' ranges, in no order; and .debug_info, which DW_FORM_string names point into.
@(private = "file")
crash_inlines: []Inline
@(private = "file")
crash_info: []byte

// Loads the tables of the ELF file at `path`. A library built without `-debug` has no line table,
// which is no error: its frames get no file and line. Logs an engine error and loads what it can
// when the file is not an ELF it reads or its line table is malformed.
crash_lines_load :: proc(path: cstring) {
	crash_lines_free()
	fd := posix.open(path, {.CLOEXEC})
	if fd < 0 {
		error("the fatal-signal report gives no lines: %s does not open", path)
		return
	}
	defer posix.close(fd)
	ehdr: [64]byte
	if !crash_pread(fd, ehdr[:], 0) || string(ehdr[:4]) != "\x7fELF" || ehdr[4] != 2 || ehdr[5] != 1 {
		error("the fatal-signal report gives no lines: %s is not a little-endian 64-bit ELF file", path)
		return
	}
	shoff := crash_u64(ehdr[:], 0x28)
	shentsize := int(crash_u16(ehdr[:], 0x3A))
	shnum := int(crash_u16(ehdr[:], 0x3C))
	shstrndx := int(crash_u16(ehdr[:], 0x3E))
	if shentsize != 64 || shstrndx >= shnum {
		error("the fatal-signal report gives no lines: %s has section headers it does not read", path)
		return
	}
	shdrs := make([]byte, shnum * 64)
	defer delete(shdrs)
	if !crash_pread(fd, shdrs, i64(shoff)) {
		error("the fatal-signal report gives no lines: %s's section headers do not read", path)
		return
	}
	shstr := crash_section(fd, shdrs, shstrndx)
	defer delete(shstr)
	symtab, line, info, abbrev, str, line_str: int = -1, -1, -1, -1, -1, -1
	ranges, rnglists, addr, str_offsets: int = -1, -1, -1, -1
	for i in 0 ..< shnum {
		h := shdrs[i * 64:]
		name := crash_cstr(shstr, int(crash_u32(h, 0)))
		switch {
		case crash_u32(h, 4) == 2: symtab = i // SHT_SYMTAB
		case name == ".debug_line": line = i
		case name == ".debug_info": info = i
		case name == ".debug_abbrev": abbrev = i
		case name == ".debug_str": str = i
		case name == ".debug_line_str": line_str = i
		case name == ".debug_ranges": ranges = i
		case name == ".debug_rnglists": rnglists = i
		case name == ".debug_addr": addr = i
		case name == ".debug_str_offsets": str_offsets = i
		}
	}
	if symtab >= 0 {
		syms := crash_section(fd, shdrs, symtab)
		defer delete(syms)
		crash_strtab = crash_section(fd, shdrs, int(crash_u32(shdrs[symtab * 64:], 40)))
		found := make([dynamic]Func_Sym, 0, len(syms) / 24)
		// A symbol's file is the last STT_FILE before it, as addr2line takes it: a global one past
		// an STT_FILE that follows other symbols has none, since the globals come after every
		// object's locals.
		file: u32
		seen, file_after := false, false
		for at := 24; at + 24 <= len(syms); at += 24 {
			s := syms[at:]
			if s[4] & 0xF == 4 { // STT_FILE
				file = crash_u32(s, 0)
				file_after = seen
				continue
			}
			seen = true
			addr, size := crash_u64(s, 8), crash_u64(s, 16)
			// STT_FUNC, with an address and a size.
			if s[4] & 0xF != 2 || addr == 0 || size == 0 { continue }
			global := s[4] >> 4 != 0
			append(&found, Func_Sym{addr, size, crash_u32(s, 0), 0 if global && file_after else file})
		}
		crash_syms = found[:]
		slice.sort_by(crash_syms, proc(a, b: Func_Sym) -> bool { return a.addr < b.addr })
	}
	if line < 0 { return }
	if str >= 0 { crash_debug_str = crash_section(fd, shdrs, str) }
	if line_str >= 0 { crash_line_str = crash_section(fd, shdrs, line_str) }
	// A unit's directory 0 is its compilation unit's DW_AT_comp_dir, in .debug_info, which also
	// holds the inlined procs.
	comp_dirs: [dynamic]Comp_Dir
	defer delete(comp_dirs)
	names: [dynamic]Die_Name
	defer delete(names)
	raw: [dynamic]Raw_Inline
	defer delete(raw)
	if info >= 0 && abbrev >= 0 {
		crash_info = crash_section(fd, shdrs, info)
		d := Dwarf{info = crash_info, abbrev = crash_section(fd, shdrs, abbrev)}
		if ranges >= 0 { d.ranges = crash_section(fd, shdrs, ranges) }
		if rnglists >= 0 { d.rnglists = crash_section(fd, shdrs, rnglists) }
		if addr >= 0 { d.addr = crash_section(fd, shdrs, addr) }
		if str_offsets >= 0 { d.str_offsets = crash_section(fd, shdrs, str_offsets) }
		defer {
			delete(d.abbrev)
			delete(d.ranges)
			delete(d.rnglists)
			delete(d.addr)
			delete(d.str_offsets)
		}
		if !crash_info_walk(d, &comp_dirs, &names, &raw) {
			error("the fatal-signal report gives only file names for some lines and misses some inlined procs: %s's .debug_info is not DWARF 2 to 5 as this reads it", path)
		}
	}
	units: [dynamic]Line_Unit
	defer delete(units)
	crash_line_bytes = crash_section(fd, shdrs, line)
	if !crash_line_decode(crash_line_bytes, comp_dirs[:], &units) {
		error("the fatal-signal report gives no lines: %s's .debug_line is not DWARF 2 to 5 as this reads it", path)
	}
	// Each inlined proc's name, through the entries it takes it from, and its call file as an
	// index into `crash_line_files`. The names are in .debug_info order, so by offset.
	name_of :: proc(names: []Die_Name, at: u64) -> string {
		at := at
		for _ in 0 ..< 8 {
			i, found := slice.binary_search_by(names, at, proc(e: Die_Name, at: u64) -> slice.Ordering {
				return slice.cmp(e.at, at)
			})
			if !found { return "" }
			if names[i].name != "" { return names[i].name }
			at = names[i].origin
		}
		return ""
	}
	inlines := make([dynamic]Inline, 0, len(raw))
	for x in raw {
		e := Inline{lo = x.lo, hi = x.hi, name = name_of(names[:], x.at), line = x.call_line, depth = x.depth}
		for u in units {
			if u.stmt_list != x.stmt_list { continue }
			if x.call_file >= u.first && x.call_file - u.first < u.files { e.file = u.base + x.call_file - u.first }
			break
		}
		append(&inlines, e)
	}
	crash_inlines = inlines[:]
}

// Frees the tables.
crash_lines_free :: proc "contextless" () {
	context = here()
	delete(crash_rows)
	delete(crash_line_files)
	delete(crash_syms)
	delete(crash_line_bytes)
	delete(crash_strtab)
	delete(crash_debug_str)
	delete(crash_line_str)
	delete(crash_inlines)
	delete(crash_info)
	crash_inlines, crash_info = nil, nil
	crash_rows, crash_line_files, crash_syms = nil, nil, nil
	crash_line_bytes, crash_strtab, crash_debug_str, crash_line_str = nil, nil, nil, nil
}

// Whether the line table loaded any rows.
crash_lines_have :: proc "contextless" () -> bool {
	return len(crash_rows) > 0
}

// The proc, directory, file and line of `addr`, an offset in the library. "" and 0 for what the
// tables do not hold.
crash_lines_find :: proc "contextless" (addr: u64) -> (fn, dir, file: string, line: int) {
	// The last symbol at or below `addr`, if `addr` is inside it.
	lo, hi := 0, len(crash_syms)
	for lo < hi {
		mid := (lo + hi) / 2
		if crash_syms[mid].addr <= addr { lo = mid + 1 } else { hi = mid }
	}
	if lo > 0 {
		s := crash_syms[lo - 1]
		if addr - s.addr < s.size {
			fn = crash_cstr(crash_strtab, int(s.name))
			// With no line, the symbol's file, of no line.
			if s.file != 0 { file = crash_cstr(crash_strtab, int(s.file)) }
		}
	}

	lo, hi = 0, len(crash_rows)
	for lo < hi {
		mid := (lo + hi) / 2
		if crash_rows[mid].addr <= addr { lo = mid + 1 } else { hi = mid }
	}
	if lo > 0 && crash_rows[lo - 1].line != LINE_END {
		r := crash_rows[lo - 1]
		f := crash_line_files[r.file]
		dir, file, line = f.dir, f.name, int(r.line)
	}
	return
}

// Fills `out` with the inlined procs that hold `addr`, innermost first, and returns how many: each
// one's name, and the file and line of the call it was inlined at. The proc the outermost is
// inlined into is the one `crash_lines_find` names.
crash_lines_inlined :: proc "contextless" (addr: u64, out: ^[16]Crash_Inline) -> int {
	depths: [16]u32
	n := 0
	for e in crash_inlines {
		if addr < e.lo || addr >= e.hi { continue }
		// Insert by depth, deepest first; past 16, the outermost drop.
		i := n
		for i > 0 && depths[i - 1] < e.depth { i -= 1 }
		if i >= len(out) { continue }
		top := min(n, len(out) - 1)
		for j := top; j > i; j -= 1 {
			out[j], depths[j] = out[j - 1], depths[j - 1]
		}
		f := crash_line_files[e.file] if int(e.file) < len(crash_line_files) else Line_File{}
		out[i], depths[i] = Crash_Inline{e.name, f.dir, f.name, int(e.line)}, e.depth
		n = min(n + 1, len(out))
	}
	return n
}

// Decodes every unit's line program in `b` into `crash_rows` and `crash_line_files`. False, with
// the units before kept, at a version or a header it does not read.
@(private = "file")
crash_line_decode :: proc(b: []byte, comp_dirs: []Comp_Dir, units: ^[dynamic]Line_Unit) -> bool {
	rows := make([dynamic]Line_Row)
	files := make([dynamic]Line_File)
	// File 0 stands for a file the table does not name.
	append(&files, Line_File{})
	defer {
		crash_rows, crash_line_files = rows[:], files[:]
		// End markers before the rows that start at the same address, which then win the search;
		// a stable sort keeps a sequence's rows at one address in order, so its last one wins.
		slice.stable_sort_by(crash_rows, proc(a, b: Line_Row) -> bool {
			return a.addr < b.addr || (a.addr == b.addr && a.line == LINE_END && b.line != LINE_END)
		})
	}
	at := 0
	for at < len(b) {
		r := Reader{b, at}
		unit := u64(at)
		unit_len := u64(crash_read_u32(&r))
		off_size := 4
		if unit_len == 0xFFFF_FFFF {
			unit_len = crash_read_u64(&r)
			off_size = 8
		}
		if unit_len > u64(len(b) - r.at) { return false }
		end := r.at + int(unit_len)
		at = end
		version := crash_read_u16(&r)
		if version < 2 || version > 5 { return false }
		addr_size := 8
		if version >= 5 {
			addr_size = int(crash_read_u8(&r))
			crash_read_u8(&r) // segment_selector_size
		}
		header_len := int(crash_read_u64(&r) if off_size == 8 else u64(crash_read_u32(&r)))
		program := r.at + header_len
		min_inst := u64(crash_read_u8(&r))
		if version >= 4 { crash_read_u8(&r) } // maximum_operations_per_instruction
		crash_read_u8(&r) // default_is_stmt
		line_base := int(i8(crash_read_u8(&r)))
		line_range := int(crash_read_u8(&r))
		opcode_base := int(crash_read_u8(&r))
		if line_range == 0 || opcode_base == 0 || program > end { return false }
		lengths := b[r.at:min(r.at + opcode_base - 1, len(b))]
		r.at += opcode_base - 1
		dirs := make([dynamic]string)
		defer delete(dirs)
		// The unit's files go at `base` on in `files`, the one numbered `first` at `base`.
		base := u32(len(files))
		first: u32
		if version >= 5 {
			// Directory 0 and file 0 are the unit's own, and each table says how its entries read.
			entries := make([dynamic]Line_Entry)
			defer delete(entries)
			if !crash_line_entries(&r, off_size, addr_size, &entries) { return false }
			for e in entries { append(&dirs, e.path) }
			clear(&entries)
			if !crash_line_entries(&r, off_size, addr_size, &entries) { return false }
			for e in entries {
				append(&files, Line_File{dirs[e.dir] if e.dir < len(dirs) else "", e.path})
			}
		} else {
			// Directory 0 is the compilation unit's DW_AT_comp_dir, and the files number from 1.
			comp_dir := ""
			for c in comp_dirs {
				if c.stmt_list == unit {
					comp_dir = c.dir
					break
				}
			}
			append(&dirs, comp_dir)
			for r.at < program {
				d := crash_read_cstr(&r)
				if d == "" { break }
				append(&dirs, d)
			}
			first = 1
			for r.at < program {
				name := crash_read_cstr(&r)
				if name == "" { break }
				d := int(crash_read_uleb(&r))
				crash_read_uleb(&r) // mtime
				crash_read_uleb(&r) // length
				append(&files, Line_File{dirs[d] if d < len(dirs) else "", name})
			}
		}
		nfiles := u32(len(files)) - base
		append(units, Line_Unit{unit, base, first, nfiles})
		r.at = program
		addr: u64
		file, line: u32 = 1, 1
		emit :: proc(rows: ^[dynamic]Line_Row, addr: u64, base, first, nfiles, file, line: u32) {
			at: u32 // file 0, unnamed, for a number the unit has no file for
			if file >= first && file - first < nfiles { at = base + file - first }
			append(rows, Line_Row{addr, at, line})
		}
		for r.at < end {
			op := int(crash_read_u8(&r))
			switch {
			case op >= opcode_base:
				adj := op - opcode_base
				addr += u64(adj / line_range) * min_inst
				line = u32(int(line) + line_base + adj % line_range)
				emit(&rows, addr, base, first, nfiles, file, line)
			case op == 0:
				n := int(crash_read_uleb(&r))
				next := r.at + n
				if n == 0 || next > end { return false }
				switch crash_read_u8(&r) {
				case 1: // DW_LNE_end_sequence
					append(&rows, Line_Row{addr, 0, LINE_END})
					addr, file, line = 0, 1, 1
				case 2: // DW_LNE_set_address
					addr = crash_read_u64(&r) if n == 9 else u64(crash_read_u32(&r))
				}
				r.at = next
			case op == 1: emit(&rows, addr, base, first, nfiles, file, line) // DW_LNS_copy
			case op == 2: addr += crash_read_uleb(&r) * min_inst // DW_LNS_advance_pc
			case op == 3: line = u32(i64(line) + crash_read_sleb(&r)) // DW_LNS_advance_line
			case op == 4: file = u32(crash_read_uleb(&r)) // DW_LNS_set_file
			case op == 8: addr += u64((255 - opcode_base) / line_range) * min_inst // DW_LNS_const_add_pc
			case op == 9: addr += u64(crash_read_u16(&r)) // DW_LNS_fixed_advance_pc
			case:
				// The rest set state the table does not keep; their operands are ULEB128s.
				if op - 1 >= len(lengths) { return false }
				for _ in 0 ..< int(lengths[op - 1]) { crash_read_uleb(&r) }
			}
		}
	}
	return true
}

@(private = "file")
Comp_Dir :: struct {
	// The offset of the unit's line program in .debug_line.
	stmt_list: u64,
	dir:       string,
}

// Where a unit's files sit in `crash_line_files`: the one numbered `first` at `base`.
@(private = "file")
Line_Unit :: struct {
	stmt_list:          u64,
	base, first, files: u32,
}

// A proc's name, or the entry it takes its name from, by the offset of its entry in .debug_info.
@(private = "file")
Die_Name :: struct {
	at, origin: u64,
	name:       string,
}

// An inlined proc's address range, before its call file is a `crash_line_files` index and its
// origin a name.
@(private = "file")
Raw_Inline :: struct {
	lo, hi, at, stmt_list: u64,
	call_file, call_line:  u32,
	depth:                 u32,
}

@(private = "file")
Inline :: struct {
	lo, hi:       u64,
	name:         string,
	// Where it was called from: an index into `crash_line_files`, and the line.
	file, line:   u32,
	// Deeper is inlined into shallower.
	depth:        u32,
}

// One inlined proc that holds an address, for the report: its name, and the call it stands in for.
Crash_Inline :: struct {
	name, dir, file: string,
	line:            int,
}

@(private = "file")
Dwarf :: struct {
	info, abbrev, str_offsets, addr, ranges, rnglists: []byte,
}

@(private = "file")
Form_Kind :: enum u8 {
	Num,
	Str,
	Addr,
	// An index into the unit's .debug_str_offsets, .debug_addr or .debug_rnglists offsets.
	Strx,
	Addrx,
	Rnglistx,
	// An offset into .debug_info, already made absolute.
	Ref,
	Block,
}

@(private = "file")
Form :: struct {
	v:    u64,
	s:    string,
	kind: Form_Kind,
}

@(private = "file")
Unit :: struct {
	at:                                      u64,
	version, off_size, addr_size:            int,
	// DW_AT_low_pc, DW_AT_str_offsets_base, DW_AT_addr_base and DW_AT_rnglists_base of the unit.
	base, str_offsets, addr_base, rnglists:  u64,
}

@(private = "file")
Abbrev :: struct {
	tag:      u64,
	// Where the (attribute, form) pairs start in .debug_abbrev; 0 for a code the table lacks.
	spec:     int,
	children: bool,
}

// Walks every entry of every compilation unit in .debug_info: each unit's DW_AT_comp_dir, each
// proc's name or origin, and each inlined proc's ranges and call site. False, with what came before
// kept, at a version or a form it does not read.
@(private = "file")
crash_info_walk :: proc(d: Dwarf, comp_dirs: ^[dynamic]Comp_Dir, names: ^[dynamic]Die_Name, inlines: ^[dynamic]Raw_Inline) -> bool {
	Attr :: struct {
		name: u64,
		f:    Form,
	}
	abbrevs := make([dynamic]Abbrev)
	defer delete(abbrevs)
	ranges := make([dynamic][2]u64)
	defer delete(ranges)
	at := 0
	for at < len(d.info) {
		r := Reader{d.info, at}
		u := Unit{at = u64(at)}
		unit_len := u64(crash_read_u32(&r))
		u.off_size = 4
		if unit_len == 0xFFFF_FFFF {
			unit_len = crash_read_u64(&r)
			u.off_size = 8
		}
		if unit_len > u64(len(d.info) - r.at) { return false }
		end := r.at + int(unit_len)
		at = end
		r.b = d.info[:end]
		u.version = int(crash_read_u16(&r))
		if u.version < 2 || u.version > 5 { return false }
		abbrev_at: int
		if u.version >= 5 {
			// DW_UT_compile and DW_UT_partial; the type, skeleton and split units hold no code here.
			kind := crash_read_u8(&r)
			u.addr_size = int(crash_read_u8(&r))
			abbrev_at = int(crash_read_off(&r, u.off_size))
			if kind != 1 && kind != 3 { continue }
		} else {
			abbrev_at = int(crash_read_off(&r, u.off_size))
			u.addr_size = int(crash_read_u8(&r))
		}
		if u.addr_size != 4 && u.addr_size != 8 { return false }
		// The unit's abbreviations, by code: code, tag, children flag, then (attribute, form)
		// pairs to 0, 0.
		clear(&abbrevs)
		if abbrev_at >= len(d.abbrev) { return false }
		a := Reader{d.abbrev, abbrev_at}
		for a.at < len(d.abbrev) {
			code := crash_read_uleb(&a)
			if code == 0 { break }
			if code > 1 << 16 { return false }
			tag := crash_read_uleb(&a)
			children := crash_read_u8(&a) != 0
			if int(code) >= len(abbrevs) { resize(&abbrevs, int(code) + 1) }
			abbrevs[code] = Abbrev{tag, a.at, children}
			for a.at < len(d.abbrev) {
				name, form := crash_read_uleb(&a), crash_read_uleb(&a)
				if name == 0 && form == 0 { break }
				if form == 0x21 { crash_read_sleb(&a) } // DW_FORM_implicit_const
			}
		}
		stmt_list: u64
		depth: u32
		for r.at < end {
			die := u64(r.at)
			code := crash_read_uleb(&r)
			if code == 0 {
				if depth == 0 { break }
				depth -= 1
				continue
			}
			if int(code) >= len(abbrevs) || abbrevs[code].spec == 0 { return false }
			ab := abbrevs[code]
			// The attributes this keeps; a unit's bases may follow the strings and addresses that
			// need them, so they resolve once all are read.
			attrs: [16]Attr
			n := 0
			s := Reader{d.abbrev, ab.spec}
			for s.at < len(d.abbrev) {
				name, form := crash_read_uleb(&s), crash_read_uleb(&s)
				if name == 0 && form == 0 { break }
				implicit: i64
				if form == 0x21 { implicit = crash_read_sleb(&s) }
				f, ok := crash_read_form(&r, form, implicit, u)
				if !ok { return false }
				switch name {
				case 0x03, 0x10, 0x11, 0x12, 0x1B, 0x31, 0x47, 0x55, 0x58, 0x59, 0x6E, 0x72, 0x73, 0x74, 0x2007:
					if n < len(attrs) {
						attrs[n] = {name, f}
						n += 1
					}
				}
			}
			if ab.children { depth += 1 }
			switch ab.tag {
			case 0x11, 0x3C: // DW_TAG_compile_unit, DW_TAG_partial_unit
				if u.version >= 5 {
					// The bases DWARF 5 gives the index forms, when there are none, point past the
					// first section's header.
					u.str_offsets, u.addr_base, u.rnglists = 8, 8, 12
					if u.off_size == 8 { u.str_offsets, u.addr_base, u.rnglists = 16, 16, 20 }
				}
				for x in attrs[:n] {
					switch x.name {
					case 0x72: u.str_offsets = x.f.v
					case 0x73: u.addr_base = x.f.v
					case 0x74: u.rnglists = x.f.v
					}
				}
				dir: string
				for x in attrs[:n] {
					switch x.name {
					case 0x10: stmt_list = x.f.v // DW_AT_stmt_list
					case 0x1B: dir = crash_form_str(d, u, x.f) // DW_AT_comp_dir
					case 0x11: u.base, _ = crash_form_addr(d, u, x.f) // DW_AT_low_pc
					}
				}
				if dir != "" { append(comp_dirs, Comp_Dir{stmt_list, dir}) }
			case 0x2E, 0x1D: // DW_TAG_subprogram, DW_TAG_inlined_subroutine
				e := Die_Name{at = die}
				linkage: string
				lo, hi: Form
				have_lo, have_hi: bool
				span: Form
				have_span: bool
				call_file, call_line: u32
				for x in attrs[:n] {
					switch x.name {
					case 0x03: e.name = crash_form_str(d, u, x.f) // DW_AT_name
					case 0x6E, 0x2007: linkage = crash_form_str(d, u, x.f) // DW_AT_linkage_name
					case 0x31, 0x47: if x.f.kind == .Ref { e.origin = x.f.v } // abstract_origin, specification
					case 0x11: lo, have_lo = x.f, true
					case 0x12: hi, have_hi = x.f, true
					case 0x55: span, have_span = x.f, true
					case 0x58: call_file = u32(x.f.v)
					case 0x59: call_line = u32(x.f.v)
					}
				}
				// The linkage name is the one the symbol table has, as for the procs that hold them.
				if linkage != "" { e.name = linkage }
				if e.name != "" || e.origin != 0 { append(names, e) }
				if ab.tag != 0x1D { continue }
				clear(&ranges)
				if have_lo {
					l, ok := crash_form_addr(d, u, lo)
					if ok && have_hi {
						h, abs := crash_form_addr(d, u, hi)
						if !abs { h = l + hi.v }
						append(&ranges, [2]u64{l, h})
					}
				} else if have_span {
					crash_ranges(d, u, span, &ranges)
				}
				for x in ranges {
					if x[0] < x[1] { append(inlines, Raw_Inline{x[0], x[1], die, stmt_list, call_file, call_line, depth - 1 if ab.children else depth}) }
				}
			}
		}
	}
	return true
}

// A string attribute, "" for one that is not.
@(private = "file")
crash_form_str :: proc(d: Dwarf, u: Unit, f: Form) -> string {
	#partial switch f.kind {
	case .Str: return f.s
	case .Strx:
		at := u.str_offsets + f.v * u64(u.off_size)
		if at + u64(u.off_size) > u64(len(d.str_offsets)) { return "" }
		r := Reader{d.str_offsets, int(at)}
		return crash_cstr(crash_debug_str, int(crash_read_off(&r, u.off_size)))
	}
	return ""
}

// An address attribute, false for one that is not, such as DW_AT_high_pc as a length.
@(private = "file")
crash_form_addr :: proc(d: Dwarf, u: Unit, f: Form) -> (u64, bool) {
	#partial switch f.kind {
	case .Addr: return f.v, true
	case .Addrx:
		at := u.addr_base + f.v * u64(u.addr_size)
		if at + u64(u.addr_size) > u64(len(d.addr)) { return 0, false }
		r := Reader{d.addr, int(at)}
		return crash_read_off(&r, u.addr_size), true
	}
	return 0, false
}

// Appends the address ranges a DW_AT_ranges names: a .debug_ranges list before DWARF 5, a
// .debug_rnglists one from it.
@(private = "file")
crash_ranges :: proc(d: Dwarf, u: Unit, f: Form, out: ^[dynamic][2]u64) {
	base := u.base
	if u.version < 5 {
		r := Reader{d.ranges, int(min(f.v, u64(len(d.ranges))))}
		top := ~u64(0) >> uint(64 - 8 * u.addr_size)
		for r.at < len(r.b) {
			lo, hi := crash_read_off(&r, u.addr_size), crash_read_off(&r, u.addr_size)
			switch {
			case lo == 0 && hi == 0: return
			case lo == top: base = hi
			case: append(out, [2]u64{base + lo, base + hi})
			}
		}
		return
	}
	at := f.v
	if f.kind == .Rnglistx {
		r := Reader{d.rnglists, int(min(u.rnglists + f.v * u64(u.off_size), u64(len(d.rnglists))))}
		at = u.rnglists + crash_read_off(&r, u.off_size)
	}
	r := Reader{d.rnglists, int(min(at, u64(len(d.rnglists))))}
	addrx :: proc(d: Dwarf, u: Unit, i: u64) -> u64 {
		a, _ := crash_form_addr(d, u, Form{v = i, kind = .Addrx})
		return a
	}
	for r.at < len(r.b) {
		switch crash_read_u8(&r) {
		case 0: return // DW_RLE_end_of_list
		case 1: base = addrx(d, u, crash_read_uleb(&r)) // DW_RLE_base_addressx
		case 2: // DW_RLE_startx_endx
			lo := addrx(d, u, crash_read_uleb(&r))
			append(out, [2]u64{lo, addrx(d, u, crash_read_uleb(&r))})
		case 3: // DW_RLE_startx_length
			lo := addrx(d, u, crash_read_uleb(&r))
			append(out, [2]u64{lo, lo + crash_read_uleb(&r)})
		case 4: // DW_RLE_offset_pair
			lo := crash_read_uleb(&r)
			append(out, [2]u64{base + lo, base + crash_read_uleb(&r)})
		case 5: base = crash_read_off(&r, u.addr_size) // DW_RLE_base_address
		case 6: // DW_RLE_start_end
			lo := crash_read_off(&r, u.addr_size)
			append(out, [2]u64{lo, crash_read_off(&r, u.addr_size)})
		case 7: // DW_RLE_start_length
			lo := crash_read_off(&r, u.addr_size)
			append(out, [2]u64{lo, lo + crash_read_uleb(&r)})
		case: return
		}
	}
}

// Reads one attribute value of `form`, of DWARF 2 to 5. False for a form it does not know, whose
// size it cannot skip.
@(private = "file")
crash_read_form :: proc(r: ^Reader, form: u64, implicit: i64, u: Unit) -> (f: Form, ok: bool) {
	skip :: proc(r: ^Reader, n: u64) { r.at = int(min(u64(r.at) + n, u64(len(r.b)))) }
	ok = true
	switch form {
	case 0x01: f = {v = crash_read_off(r, u.addr_size), kind = .Addr} // addr
	case 0x0B, 0x0C: f.v = u64(crash_read_u8(r)) // data1, flag
	case 0x05: f.v = u64(crash_read_u16(r)) // data2
	case 0x06: f.v = u64(crash_read_u32(r)) // data4
	case 0x07, 0x20: f.v = crash_read_u64(r) // data8, ref_sig8
	case 0x0D: f.v = u64(crash_read_sleb(r)) // sdata
	case 0x0F: f.v = crash_read_uleb(r) // udata
	case 0x17: f.v = crash_read_off(r, u.off_size) // sec_offset
	case 0x19: f.v = 1 // flag_present
	case 0x21: f.v = u64(implicit) // implicit_const
	case 0x11: f = {v = u.at + u64(crash_read_u8(r)), kind = .Ref} // ref1
	case 0x12: f = {v = u.at + u64(crash_read_u16(r)), kind = .Ref} // ref2
	case 0x13: f = {v = u.at + u64(crash_read_u32(r)), kind = .Ref} // ref4
	case 0x14: f = {v = u.at + crash_read_u64(r), kind = .Ref} // ref8
	case 0x15: f = {v = u.at + crash_read_uleb(r), kind = .Ref} // ref_udata
	// ref_addr: the address size in DWARF 2, the offset size after.
	case 0x10: f = {v = crash_read_off(r, u.addr_size if u.version == 2 else u.off_size), kind = .Ref}
	case 0x08: f = {s = crash_read_cstr(r), kind = .Str} // string
	case 0x0E: f = {s = crash_cstr(crash_debug_str, int(crash_read_off(r, u.off_size))), kind = .Str} // strp
	case 0x1F: f = {s = crash_cstr(crash_line_str, int(crash_read_off(r, u.off_size))), kind = .Str} // line_strp
	case 0x1A: f = {v = crash_read_uleb(r), kind = .Strx} // strx
	case 0x25, 0x26, 0x27, 0x28: f = {v = crash_read_off(r, 1 << uint(form - 0x25)), kind = .Strx} // strx1 to strx4
	case 0x1B: f = {v = crash_read_uleb(r), kind = .Addrx} // addrx
	case 0x29, 0x2A, 0x2B, 0x2C: f = {v = crash_read_off(r, 1 << uint(form - 0x29)), kind = .Addrx} // addrx1 to addrx4
	case 0x23: f = {v = crash_read_uleb(r), kind = .Rnglistx} // rnglistx
	case 0x22: f.v = crash_read_uleb(r) // loclistx
	case 0x1C: f.v = u64(crash_read_u32(r)) // ref_sup4
	case 0x24: f.v = crash_read_u64(r) // ref_sup8
	case 0x1D: f.v = crash_read_off(r, u.off_size) // strp_sup
	case 0x1E: skip(r, 16) // data16
	case 0x0A: f.kind = .Block; skip(r, u64(crash_read_u8(r))) // block1
	case 0x03: f.kind = .Block; skip(r, u64(crash_read_u16(r))) // block2
	case 0x04: f.kind = .Block; skip(r, u64(crash_read_u32(r))) // block4
	case 0x09, 0x18: f.kind = .Block; skip(r, crash_read_uleb(r)) // block, exprloc
	case 0x16: return crash_read_form(r, crash_read_uleb(r), implicit, u) // indirect
	case: ok = false
	}
	return
}

@(private = "file")
Line_Entry :: struct {
	path: string,
	// A file's directory number.
	dir:  int,
}

// Reads a DWARF 5 directory or file table: its entry format, (content type, form) pairs, then the
// entries. False at a form it does not read.
@(private = "file")
crash_line_entries :: proc(r: ^Reader, off_size, addr_size: int, out: ^[dynamic]Line_Entry) -> bool {
	format: [16][2]u64
	nformat := int(crash_read_u8(r))
	if nformat > len(format) { return false }
	for i in 0 ..< nformat { format[i] = {crash_read_uleb(r), crash_read_uleb(r)} }
	count := crash_read_uleb(r)
	for _ in 0 ..< count {
		if r.at >= len(r.b) { return false }
		e: Line_Entry
		for f in format[:nformat] {
			v, ok := crash_read_form(r, f[1], 0, Unit{version = 5, off_size = off_size, addr_size = addr_size})
			if !ok { return false }
			switch f[0] {
			case 1: e.path = v.s // DW_LNCT_path
			case 2: e.dir = int(v.v) // DW_LNCT_directory_index
			}
		}
		append(out, e)
	}
	return true
}

@(private = "file")
Reader :: struct {
	b:  []byte,
	at: int,
}

// The readers return 0 past the end of the bytes, and keep `at` there.
@(private = "file")
crash_read_u8 :: proc(r: ^Reader) -> u8 {
	if r.at >= len(r.b) { return 0 }
	r.at += 1
	return r.b[r.at - 1]
}
@(private = "file")
crash_read_u16 :: proc(r: ^Reader) -> u16 {
	if r.at + 2 > len(r.b) { r.at = len(r.b); return 0 }
	r.at += 2
	return crash_u16(r.b, r.at - 2)
}
@(private = "file")
crash_read_u32 :: proc(r: ^Reader) -> u32 {
	if r.at + 4 > len(r.b) { r.at = len(r.b); return 0 }
	r.at += 4
	return crash_u32(r.b, r.at - 4)
}
@(private = "file")
crash_read_u64 :: proc(r: ^Reader) -> u64 {
	if r.at + 8 > len(r.b) { r.at = len(r.b); return 0 }
	r.at += 8
	return crash_u64(r.b, r.at - 8)
}
// Reads an `n`-byte little-endian number: an offset or an address.
@(private = "file")
crash_read_off :: proc(r: ^Reader, n: int) -> u64 {
	switch n {
	case 1: return u64(crash_read_u8(r))
	case 2: return u64(crash_read_u16(r))
	case 4: return u64(crash_read_u32(r))
	case 8: return crash_read_u64(r)
	}
	r.at = min(r.at + n, len(r.b))
	return 0
}
@(private = "file")
crash_read_uleb :: proc(r: ^Reader) -> u64 {
	v: u64
	for shift: uint = 0; r.at < len(r.b); shift += 7 {
		c := r.b[r.at]
		r.at += 1
		if shift < 64 { v |= u64(c & 0x7F) << shift }
		if c & 0x80 == 0 { break }
	}
	return v
}
@(private = "file")
crash_read_sleb :: proc(r: ^Reader) -> i64 {
	v: i64
	shift: uint
	c: u8 = 0x80
	for r.at < len(r.b) && c & 0x80 != 0 {
		c = r.b[r.at]
		r.at += 1
		if shift < 64 { v |= i64(c & 0x7F) << shift }
		shift += 7
	}
	if shift < 64 && c & 0x40 != 0 { v |= -(i64(1) << shift) }
	return v
}
@(private = "file")
crash_read_cstr :: proc(r: ^Reader) -> string {
	s := crash_cstr(r.b, r.at)
	r.at = min(r.at + len(s) + 1, len(r.b))
	return s
}

// The NUL-terminated string at `at` of `b`, "" when `at` is past the end.
@(private = "file")
crash_cstr :: proc "contextless" (b: []byte, at: int) -> string {
	if at < 0 || at >= len(b) { return "" }
	n := 0
	for at + n < len(b) && b[at + n] != 0 { n += 1 }
	return string(b[at:at + n])
}

@(private = "file")
crash_u16 :: proc "contextless" (b: []byte, at: int) -> u16 {
	return u16(b[at]) | u16(b[at + 1]) << 8
}
@(private = "file")
crash_u32 :: proc "contextless" (b: []byte, at: int) -> u32 {
	return u32(crash_u16(b, at)) | u32(crash_u16(b, at + 2)) << 16
}
@(private = "file")
crash_u64 :: proc "contextless" (b: []byte, at: int) -> u64 {
	return u64(crash_u32(b, at)) | u64(crash_u32(b, at + 4)) << 32
}

// Section `i`'s bytes, on the heap, or nil when they do not read. A section with no file bytes,
// SHT_NOBITS, is nil.
@(private = "file")
crash_section :: proc(fd: posix.FD, shdrs: []byte, i: int) -> []byte {
	h := shdrs[i * 64:]
	if crash_u32(h, 4) == 8 { return nil }
	out := make([]byte, int(crash_u64(h, 32)))
	if !crash_pread(fd, out, i64(crash_u64(h, 24))) {
		delete(out)
		return nil
	}
	return out
}

// Fills `buf` from byte `at` of `fd`.
@(private = "file")
crash_pread :: proc(fd: posix.FD, buf: []byte, at: i64) -> bool {
	done := 0
	for done < len(buf) {
		left := buf[done:]
		n := posix.pread(fd, raw_data(left), len(left), posix.off_t(at + i64(done)))
		if n <= 0 { return false }
		done += int(n)
	}
	return true
}

