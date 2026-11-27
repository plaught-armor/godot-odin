#+build linux
// The Odin file, line and proc of an address in this library, for the fatal-signal report
// (crash.odin). Hand-written.
//
// `crash_lines_load` reads the library's ELF symbol table and decodes its DWARF line table, at
// install, into sorted tables on the heap; `crash_lines_find` searches them from the signal
// handler, which may not allocate or read a file. The proc is the symbol that holds the address, so
// a proc inlined into another reports under the outer one, with the inlined code's own line.
package godot

import "core:slice"
import "core:sys/posix"

@(private = "file")
Line_Row :: struct {
	addr: u64,
	// Index into `crash_line_files`.
	file: u32,
	// 0 for the end of a sequence: the addresses from it to the next row have no line.
	line: u32,
}

@(private = "file")
Line_File :: struct {
	dir, name: string,
}

@(private = "file")
Func_Sym :: struct {
	addr, size: u64,
	// Offset of the NUL-terminated name in `crash_strtab`.
	name: u32,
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
		}
	}
	if symtab >= 0 {
		syms := crash_section(fd, shdrs, symtab)
		defer delete(syms)
		crash_strtab = crash_section(fd, shdrs, int(crash_u32(shdrs[symtab * 64:], 40)))
		found := make([dynamic]Func_Sym, 0, len(syms) / 24)
		for at := 0; at + 24 <= len(syms); at += 24 {
			s := syms[at:]
			addr, size := crash_u64(s, 8), crash_u64(s, 16)
			// STT_FUNC, with an address and a size.
			if s[4] & 0xF != 2 || addr == 0 || size == 0 { continue }
			append(&found, Func_Sym{addr, size, crash_u32(s, 0)})
		}
		crash_syms = found[:]
		slice.sort_by(crash_syms, proc(a, b: Func_Sym) -> bool { return a.addr < b.addr })
	}
	if line >= 0 {
		// A unit's directory 0 is its compilation unit's DW_AT_comp_dir, in .debug_info.
		comp_dirs: [dynamic]Comp_Dir
		defer delete(comp_dirs)
		if str >= 0 { crash_debug_str = crash_section(fd, shdrs, str) }
		if line_str >= 0 { crash_line_str = crash_section(fd, shdrs, line_str) }
		if info >= 0 && abbrev >= 0 {
			infos := crash_section(fd, shdrs, info)
			defer delete(infos)
			abbrevs := crash_section(fd, shdrs, abbrev)
			defer delete(abbrevs)
			if !crash_comp_dirs(infos, abbrevs, crash_debug_str, &comp_dirs) {
				error("the fatal-signal report gives only file names for some lines: %s's .debug_info is not DWARF 2 to 5 as this reads it", path)
			}
		}
		crash_line_bytes = crash_section(fd, shdrs, line)
		if !crash_line_decode(crash_line_bytes, comp_dirs[:]) {
			error("the fatal-signal report gives no lines: %s's .debug_line is not DWARF 2 to 5 as this reads it", path)
		}
	}
}

// Frees the tables.
crash_lines_free :: proc "contextless" () {
	context = ctx
	delete(crash_rows)
	delete(crash_line_files)
	delete(crash_syms)
	delete(crash_line_bytes)
	delete(crash_strtab)
	delete(crash_debug_str)
	delete(crash_line_str)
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
		if addr - s.addr < s.size { fn = crash_cstr(crash_strtab, int(s.name)) }
	}
	lo, hi = 0, len(crash_rows)
	for lo < hi {
		mid := (lo + hi) / 2
		if crash_rows[mid].addr <= addr { lo = mid + 1 } else { hi = mid }
	}
	if lo > 0 && crash_rows[lo - 1].line != 0 {
		r := crash_rows[lo - 1]
		f := crash_line_files[r.file]
		dir, file, line = f.dir, f.name, int(r.line)
	}
	return
}

// Decodes every unit's line program in `b` into `crash_rows` and `crash_line_files`. False, with
// the units before kept, at a version or a header it does not read.
@(private = "file")
crash_line_decode :: proc(b: []byte, comp_dirs: []Comp_Dir) -> bool {
	rows := make([dynamic]Line_Row)
	files := make([dynamic]Line_File)
	// File 0 stands for a file the table does not name.
	append(&files, Line_File{})
	defer {
		crash_rows, crash_line_files = rows[:], files[:]
		// End markers before the rows that start at the same address, which then win the search;
		// a stable sort keeps a sequence's rows at one address in order, so its last one wins.
		slice.stable_sort_by(crash_rows, proc(a, b: Line_Row) -> bool {
			return a.addr < b.addr || (a.addr == b.addr && a.line == 0 && b.line != 0)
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
					append(&rows, Line_Row{addr, 0, 0})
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

// Reads each compilation unit's first entry, DW_TAG_compile_unit, for its DW_AT_stmt_list and
// DW_AT_comp_dir. False, with the units before kept, at a version or a form it does not read.
@(private = "file")
crash_comp_dirs :: proc(b, abbrevs, strs: []byte, out: ^[dynamic]Comp_Dir) -> bool {
	at := 0
	for at < len(b) {
		r := Reader{b, at}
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
		// A DWARF 5 line table names its directory 0 itself.
		if version == 5 { continue }
		if version < 2 || version > 4 { return false }
		abbrev_at := int(crash_read_u64(&r) if off_size == 8 else u64(crash_read_u32(&r)))
		addr_size := int(crash_read_u8(&r))
		code := crash_read_uleb(&r)
		if code == 0 { continue }
		// The entry's abbreviation: code, tag, children flag, then (attribute, form) pairs to 0, 0.
		if abbrev_at >= len(abbrevs) { return false }
		a := Reader{abbrevs, abbrev_at}
		for a.at < len(abbrevs) {
			c := crash_read_uleb(&a)
			if c == 0 { return false }
			crash_read_uleb(&a) // tag
			crash_read_u8(&a) // children
			if c == code { break }
			for a.at < len(abbrevs) {
				name, form := crash_read_uleb(&a), crash_read_uleb(&a)
				if name == 0 && form == 0 { break }
				if form == 0x21 { crash_read_sleb(&a) } // DW_FORM_implicit_const
			}
		}
		stmt_list: u64
		have_stmt: bool
		dir: string
		for a.at < len(abbrevs) {
			name, form := crash_read_uleb(&a), crash_read_uleb(&a)
			if name == 0 && form == 0 { break }
			v, s, ok := crash_read_form(&r, form, off_size, addr_size, strs, nil)
			if !ok { return false }
			switch name {
			case 0x10: stmt_list, have_stmt = v, true // DW_AT_stmt_list
			case 0x1B: dir = s // DW_AT_comp_dir
			}
		}
		if have_stmt && dir != "" { append(out, Comp_Dir{stmt_list, dir}) }
	}
	return true
}

// Reads one attribute value of `form`: a number, or a string for DW_FORM_string, DW_FORM_strp and
// DW_FORM_line_strp. False for a form DWARF 2 to 4 does not have, other than the two of DWARF 5 a
// line table uses: line_strp and data16. The strx forms need .debug_str_offsets, which this skips.
@(private = "file")
crash_read_form :: proc(r: ^Reader, form: u64, off_size, addr_size: int, strs, line_strs: []byte) -> (v: u64, s: string, ok: bool) {
	fixed :: proc(r: ^Reader, n: int) -> u64 {
		switch n {
		case 1: return u64(crash_read_u8(r))
		case 2: return u64(crash_read_u16(r))
		case 4: return u64(crash_read_u32(r))
		case 8: return crash_read_u64(r)
		}
		r.at = min(r.at + n, len(r.b))
		return 0
	}
	switch form {
	case 0x01: v = fixed(r, addr_size) // addr
	case 0x0B, 0x0C, 0x11: v = fixed(r, 1) // data1, flag, ref1
	case 0x05, 0x12: v = fixed(r, 2) // data2, ref2
	case 0x06, 0x13: v = fixed(r, 4) // data4, ref4
	case 0x07, 0x14, 0x20: v = fixed(r, 8) // data8, ref8, ref_sig8
	case 0x0D: v = u64(crash_read_sleb(r)) // sdata
	case 0x0F, 0x15: v = crash_read_uleb(r) // udata, ref_udata
	case 0x10, 0x17: v = fixed(r, off_size) // ref_addr, sec_offset
	case 0x19: // flag_present
	case 0x08: s = crash_read_cstr(r) // string
	case 0x0E: // strp
		v = fixed(r, off_size)
		s = crash_cstr(strs, int(v))
	case 0x0A: fixed(r, int(crash_read_u8(r))) // block1
	case 0x03: fixed(r, int(crash_read_u16(r))) // block2
	case 0x04: fixed(r, int(crash_read_u32(r))) // block4
	case 0x09, 0x18: fixed(r, int(crash_read_uleb(r))) // block, exprloc
	case 0x1F: // line_strp, DWARF 5
		v = fixed(r, off_size)
		s = crash_cstr(line_strs, int(v))
	case 0x1E: fixed(r, 16) // data16, DWARF 5
	case 0x16: return crash_read_form(r, crash_read_uleb(r), off_size, addr_size, strs, line_strs) // indirect
	case: return 0, "", false
	}
	return v, s, true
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
			v, s, ok := crash_read_form(r, f[1], off_size, addr_size, crash_debug_str, crash_line_str)
			if !ok { return false }
			switch f[0] {
			case 1: e.path = s // DW_LNCT_path
			case 2: e.dir = int(v) // DW_LNCT_directory_index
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

