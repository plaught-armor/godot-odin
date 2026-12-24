// codecgen writes the stage 2 snapshot and input codec for a game's synced structs.
//
//   odin run tools/codecgen -- <package dir> --out <file> --package <name>
//       --state <Struct> [--state <Struct> ...] [--input <Struct> ...] [--message <Struct> ...]
//       [--prefix <p>] [--seed <u64>] [--no-shuffle] [--wire <root>]
//
// It parses the Odin package in <package dir> with core:odin/parser, reads each named struct's
// fields and their `wire:"..."` tags, and writes one file of flat procs that call wire's codec
// helpers (wire/codec/codec.odin) with every constant baked in, plus a Codec table, BUILD_HASH and
// #asserts that fail the build when a struct changes and the codec was not regenerated.
//
// Tags, per field:
//   f32 or [N]f32:      min=A,max=B,q=S        quantized to round((x - A) / S), Delta coded; S is
//                                              rounded down to fit B - A a whole number of times
//                       ...,wrap               an angle: taken mod the range, Wrap coded
//                       ...,norm<=L            a vector whose norm is checked against L
//                                              (zero must be a step of its grid)
//   quaternion:         quat=N                 smallest-three, 2 + 3N bits, N 3 to 23 (quaternion128,
//                                              Quaternion or [4]f32 in x, y, z, w order)
//   integer:            min=A,max=B            v - A in bits(B - A), Delta coded
//                                              (both must fit the type and 2^53 - 1)
//   untagged integer, f32, bool, enum, bit_set: sent as their bits (enums as their index,
//                       bit_sets as card(E) bits), Raw coded
// Godot's Vector2, Vector3, Vector4 and Quaternion take the same tags as [N]f32.
//
// Messages (--message, tools/codecgen/message.odin): one-off structs sent once and reliably,
// never diffed. Their fields take the tags above, and also
//   string, []u8, []T:  max=N                  its most bytes (string, []u8) or entries ([]T)
//   union:              nil                    the union may be empty; without it a nil is refused
//   fixed arrays, nested structs and unions of structs, to MSG_MAX_DEPTH
// A message must be a struct, so a bare value is a struct of one field:
//   Chat :: struct { text: string `wire:"max=200"` }
// A struct in a message whose fields are all scalars of 32 bits or fewer a lane (ranged f32s
// without norm<=, integers, enums, bools, bit_sets), two lanes or more, gets fixed-width fast paths
// in front of its field-by-field put and get. The put checks every lane in one branch and packs
// the lanes into words of up to 64 bits, one put_wide each; the get makes one end check and reads
// 57-bit windows with constant shifts. A value the fast path does not take (one to clamp or
// refuse, a batch's end) falls through to the field-by-field proc from the same position.
//
// The shuffle. The seed (default: a hash of `git rev-parse HEAD` and whether the work tree is
// dirty, so every release has its own) drives a splitmix64 stream that permutes the kinds, fields
// and lanes on the wire and picks every lane's offset and xor mask and the id map. The same seed
// and structs always give the same file. BUILD_HASH hashes the schema and the seed together, so
// a peer built from another seed is refused at hello. --no-shuffle keeps declared order and zero
// masks, for the bench's baseline.
package codecgen

import "core:fmt"
import "core:math"
import "core:odin/ast"
import "core:odin/parser"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"

Code :: enum {
	Delta,
	Wrap,
	Raw,
}

Form :: enum {
	F32,  // ranged floats, N components
	Int,  // ranged integer or enum index
	Bits, // sent as its bits
	Quat, // smallest-three
}

Lane :: struct {
	field:      int, // index into the kind's fields
	comp:       int, // lane within the field
	bits:       int,
	steps:      u64,
	code:       Code,
	off, xor:   u32,
}

Field :: struct {
	name:      string,
	type_text: string,
	tag:       string, // the whole tag, as reflect gives it
	form:      Form,
	n:         int, // lanes
	storage:   string, // u8, u16, u32
	size:      int,
	at:        int, // row offset of its lanes
	bits:      int, // per component lane (Quat: per sent component)
	steps:     u64,
	min, q:    f64,
	wrap:      bool,
	norm:      f64, // 0 for none
	imin:      i64,
	src_type:  string, // the element type as the game holds it: f32, u16, Team, bool, ...
	bits_type: string, // Bits: the unsigned type of the same size
	valid:     u64, // Bits: the bits that may be set
	bit:       int, // its bit in the changed mask on the wire
	strukt:    int, // which struct of the kind (inputs combine several)
	pos:       string, // file:line, for errors
}

Kind :: struct {
	name:      string, // Ship, or "input"
	structs:   []string,
	fields:    [dynamic]Field,
	lanes:     [dynamic]Lane, // wire order
	row:       int,
	full_bits: int,
	coded:     int, // the lanes of code Delta or Wrap
	map_mul:   u32,
	map_xor:   u32,
	counts:    [dynamic]int, // field count per struct, for the #asserts
}

Decls :: struct {
	types: map[string]^ast.Expr,
	src:   map[string]string, // file of each decl's source
	path:  map[string]string,
	twice: map[string]string, // a name declared again: the other file it is in
}

Rng :: struct {
	s: u64,
}

rng_next :: proc(r: ^Rng) -> u64 {
	r.s += 0x9e3779b97f4a7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

rng_perm :: proc(r: ^Rng, n: int, shuffle: bool) -> []int {
	p := make([]int, n)
	for i in 0 ..< n { p[i] = i }
	if !shuffle { return p }
	for i := n - 1; i > 0; i -= 1 {
		j := int(rng_next(r) % u64(i + 1))
		p[i], p[j] = p[j], p[i]
	}
	return p
}

fnv :: proc(h: ^u64, s: string) {
	for b in transmute([]u8)s {
		h^ ~= u64(b)
		h^ *= 0x100000001b3
	}
}

die :: proc(format: string, args: ..any) -> ! {
	fmt.eprintf("codecgen: ")
	fmt.eprintfln(format, ..args)
	os.exit(1)
}

bit_len :: proc(v: u64) -> int {
	n := 0
	for x := v; x != 0; x >>= 1 { n += 1 }
	return n
}

storage_of :: proc(bits: int) -> (string, int) {
	if bits <= 8 { return "u8", 1 }
	if bits <= 16 { return "u16", 2 }
	return "u32", 4
}

main :: proc() {
	args := os.args[1:]
	dir, out, pkg, prefix, root := "", "", "", "", "wire:"
	seed: u64
	seed_given, shuffle := false, true
	states, inputs, messages: [dynamic]string
	for i := 0; i < len(args); i += 1 {
		a := args[i]
		value :: proc(args: []string, i: ^int) -> string {
			i^ += 1
			if i^ >= len(args) { die("%s needs a value", args[i^ - 1]) }
			return args[i^]
		}
		switch a {
		case "--out":        out = value(args, &i)
		case "--package":    pkg = value(args, &i)
		case "--prefix":     prefix = value(args, &i)
		case "--wire":       root = value(args, &i)
		case "--state":      append(&states, value(args, &i))
		case "--input":      append(&inputs, value(args, &i))
		case "--message":    append(&messages, value(args, &i))
		case "--no-shuffle": shuffle = false
		case "--seed":
			v, ok := strconv.parse_u64(value(args, &i))
			if !ok { die("--seed takes an unsigned integer (0x for hex)") }
			seed, seed_given = v, true
		case:
			if strings.has_prefix(a, "--") || dir != "" { die("unknown argument %q", a) }
			dir = a
		}
	}
	if dir == "" || out == "" || pkg == "" || len(states) + len(messages) == 0 {
		die("usage: codecgen <package dir> --out <file> --package <name> --state <Struct> [--state ...] [--input <Struct> ...] [--message <Struct> ...] [--prefix p] [--seed n] [--no-shuffle] [--wire root]")
	}
	if !seed_given { seed = git_seed(dir) }
	if !shuffle { seed = 0 }

	decls := read_decls(dir)
	rng := Rng{seed}
	kinds: [dynamic]Kind
	for name in states {
		append(&kinds, build_kind(&decls, name, slice.clone([]string{name})))
	}
	input: Kind
	have_input := len(inputs) > 0
	if have_input { input = build_kind(&decls, "input", inputs[:]) }

	// The shuffle, in a fixed order so a seed always gives the same file.
	wire_order := rng_perm(&rng, len(kinds), shuffle)
	for &k in kinds { shuffle_kind(&k, &rng, shuffle) }
	if have_input { shuffle_kind(&input, &rng, shuffle) }
	// Messages draw after everything above, so adding them leaves the snapshot layout as it was.
	msgs: Msgs
	have_msgs := len(messages) > 0
	if have_msgs { msgs = msgs_build(&decls, messages[:], &rng, shuffle) }

	schema: u64 = 0xcbf29ce484222325
	fnv(&schema, "wire codec 1;")
	for &k in kinds { hash_kind(&schema, &k) }
	if have_input { fnv(&schema, "input;"); hash_kind(&schema, &input) }
	for o in wire_order { fnv(&schema, fmt.tprintf("order %d;", o)) }
	if have_msgs { msgs_hash(&schema, &msgs) }
	build := schema
	fnv(&build, fmt.tprintf("seed %x;", seed))

	text := emit(pkg, prefix, root, seed, shuffle, kinds[:], wire_order, have_input, &input, build, &msgs if have_msgs else nil)
	if err := os.write_entire_file(out, text); err != nil { die("writing %s: %v", out, err) }
}

// A hash of HEAD and whether the tree is dirty; 0 with a note when git is not there.
git_seed :: proc(dir: string) -> u64 {
	head, ok := run_git(dir, {"git", "rev-parse", "HEAD"})
	if !ok {
		fmt.eprintln("codecgen: no git HEAD: using seed 0 (pass --seed for a release build)")
		return 0
	}
	status, _ := run_git(dir, {"git", "status", "--porcelain", "--untracked-files=no"})
	h: u64 = 0xcbf29ce484222325
	fnv(&h, strings.trim_space(head))
	fnv(&h, "dirty" if len(strings.trim_space(status)) > 0 else "clean")
	return h
}

run_git :: proc(dir: string, cmd: []string) -> (string, bool) {
	state, stdout, _, err := os.process_exec({working_dir = dir, command = cmd}, context.allocator)
	if err != nil || !state.success { return "", false }
	return string(stdout), true
}

read_decls :: proc(dir: string) -> Decls {
	p := parser.default_parser()
	pkg, ok := parser.parse_package_from_path(dir, &p)
	if !ok { die("%s does not parse", dir) }
	d: Decls
	for path, file in pkg.files {
		for stmt in file.decls {
			vd, is_vd := stmt.derived.(^ast.Value_Decl)
			if !is_vd || vd.is_mutable || len(vd.names) != 1 || len(vd.values) != 1 { continue }
			id, is_id := vd.names[0].derived.(^ast.Ident)
			if !is_id { continue }
			if id.name in d.types { d.twice[id.name] = d.path[id.name] }
			d.types[id.name] = vd.values[0]
			d.src[id.name] = file.src
			d.path[id.name] = path
		}
	}
	return d
}

// The declaration of a name. Dies on a name declared more than once (one for each platform, or
// private to two files): the codec would be built from either, and differ from build to build.
decl_of :: proc(d: ^Decls, name: string) -> (e: ^ast.Expr, ok: bool) {
	if other, dup := d.twice[name]; dup {
		a, b := other, d.path[name]
		if b < a { a, b = b, a }
		die("%s is declared more than once, in %s and in %s: a synced type needs one declaration", name, a, b)
	}
	e, ok = d.types[name]
	return
}

node_text :: proc(src: string, e: ^ast.Expr) -> string {
	return src[e.pos.offset:e.end.offset]
}

// The type an expression names, through local aliases and `distinct`.
resolve :: proc(d: ^Decls, e: ^ast.Expr) -> ^ast.Expr {
	e := e
	for _ in 0 ..< 16 {
		#partial switch v in e.derived {
		case ^ast.Ident:
			t, ok := decl_of(d, v.name)
			if !ok { return e }
			e = t
		case ^ast.Distinct_Type:
			e = v.type
		case ^ast.Paren_Expr:
			e = v.expr
		case:
			return e
		}
	}
	return e
}

Tag :: struct {
	has_min, has_max, has_q, wrap: bool,
	nil_ok:                        bool, // messages: a plain union may be nil
	min, max, q, norm:             f64,
	quat:                          int,
}

// What is between the quotes of a tag's wire:"...". Dies on a tag that says wire and has no such
// key, by a typo: the field would be sent raw, and its range never checked.
wire_body :: proc(whole, pos: string) -> (body: string, found: bool) {
	keys: strings.Builder // the tag without its quoted values
	start := -1 // of the quoted value we are in
	is_wire := false
	for i := 0; i < len(whole); i += 1 {
		c := whole[i]
		switch {
		case start >= 0 && c == '\\':
			i += 1
		case start >= 0 && c == '"':
			if is_wire { body, found = whole[start:i], true }
			start = -1
		case c == '"':
			key := strings.to_string(keys)
			is_wire = !found && (key == "wire:" || strings.has_suffix(key, " wire:"))
			start = i + 1
		case start < 0:
			strings.write_byte(&keys, c)
		}
	}
	if start >= 0 { die("%s: unterminated wire tag", pos) }
	said := strings.count(strings.to_lower(strings.to_string(keys)), "wire")
	if said != (1 if found else 0) { die("%s: the tag `%s` says wire, but is not one wire:\"...\"", pos, whole) }
	return
}

// The part of a tag's item that names it: min of min=0, norm of norm<=1.
item_key :: proc(item: string) -> string {
	it := strings.trim_space(item)
	i := strings.index_any(it, "<=")
	return it if i < 0 else it[:i]
}

parse_tag :: proc(raw: string, pos: string) -> (t: Tag, whole: string) {
	if raw == "" { return }
	err: strconv.Error
	whole, _, err = strconv.unquote_string(raw)
	if err != nil { die("%s: the tag %s is not a string: %v", pos, raw, err) }
	body, found := wire_body(whole, pos)
	if !found { return }
	items := strings.split(body, ",")
	for item, i in items {
		it := strings.trim_space(item)
		for o in items[:i] { if item_key(o) == item_key(it) { die("%s: %s is in the wire tag twice", pos, item_key(it)) } }
		num :: proc(s, pos, key: string) -> f64 {
			v, ok := strconv.parse_f64(s)
			if !ok || v - v != 0 { die("%s: %s=%q is not a number", pos, key, s) }
			return v
		}
		switch {
		case it == "wrap":
			t.wrap = true
		case it == "nil":
			t.nil_ok = true
		case strings.has_prefix(it, "norm<="):
			t.norm = num(it[6:], pos, "norm<")
			if t.norm <= 0 { die("%s: norm<= takes a positive bound", pos) }
		case strings.has_prefix(it, "min="):
			t.min, t.has_min = num(it[4:], pos, "min"), true
		case strings.has_prefix(it, "max="):
			t.max, t.has_max = num(it[4:], pos, "max"), true
		case strings.has_prefix(it, "q="):
			t.q, t.has_q = num(it[2:], pos, "q"), true
		case strings.has_prefix(it, "quat="):
			v := num(it[5:], pos, "quat")
			if v != math.floor(v) { die("%s: quat=%v: a whole number of bits per component", pos, v) }
			t.quat = int(v)
			// At 2 bits an honest rotation can round to a length past 1, which decode refuses; at 24
			// a part of 1/sqrt 2 rounds up to 2^24, past its bits, and comes back with its sign turned.
			if t.quat < 3 || t.quat > 23 { die("%s: quat=%d: 3 to 23 bits per component", pos, t.quat) }
		case it == "enum":
		// accepted for readability; enums are found by type
		case:
			die("%s: unknown wire tag item %q", pos, it)
		}
	}
	return
}

int_size :: proc(name: string) -> (size: int, signed, ok: bool) {
	switch name {
	case "u8", "byte": return 1, false, true
	case "i8":         return 1, true, true
	case "u16":        return 2, false, true
	case "i16":        return 2, true, true
	case "u32":        return 4, false, true
	case "i32", "rune": return 4, true, true
	case "u64", "uint", "uintptr": return 8, false, true
	case "i64", "int": return 8, true, true
	}
	return 0, false, false
}

// An untagged f32, sent as its bits: the one form that can carry a NaN or an infinity.
raw_f32 :: proc(f: ^Field) -> bool {
	return f.form == .Bits && f.src_type == "f32"
}

unsigned_of :: proc(size: int) -> string {
	switch size {
	case 1: return "u8"
	case 2: return "u16"
	case 4: return "u32"
	}
	return "u64"
}

// The enum's value count and size; dies on explicit values (only 0, 1, 2, ... are supported).
enum_info :: proc(d: ^Decls, et: ^ast.Enum_Type, pos: string) -> (count, size: int) {
	for f in et.fields {
		if _, is_id := f.derived.(^ast.Ident); !is_id { die("%s: enum with explicit values: only implicit 0, 1, 2, ... are supported", pos) }
	}
	size = 8
	if et.base_type != nil {
		if id, ok := resolve(d, et.base_type).derived.(^ast.Ident); ok {
			s, _, is_int := int_size(id.name)
			if !is_int { die("%s: enum backing %s", pos, id.name) }
			size = s
		}
	}
	return len(et.fields), size
}

// A float vector length when e is f32, [N]f32 or a Godot vector; 0 otherwise.
f32_lanes :: proc(d: ^Decls, e: ^ast.Expr) -> (n: int, is_quat_type: bool) {
	r := resolve(d, e)
	#partial switch v in r.derived {
	case ^ast.Ident:
		switch v.name {
		case "f32": return 1, false
		case "quaternion128": return 4, true
		case "Vector2": return 2, false
		case "Vector3": return 3, false
		case "Vector4": return 4, false
		case "Quaternion": return 4, true
		}
	case ^ast.Selector_Expr:
		switch v.field.name {
		case "Vector2": return 2, false
		case "Vector3": return 3, false
		case "Vector4": return 4, false
		case "Quaternion": return 4, true
		}
	case ^ast.Array_Type:
		if v.len == nil { return 0, false }
		lit, ok := v.len.derived.(^ast.Basic_Lit)
		if !ok { return 0, false }
		el, is_id := resolve(d, v.elem).derived.(^ast.Ident)
		if !is_id || el.name != "f32" { return 0, false }
		count, good := strconv.parse_int(lit.tok.text)
		if !good || count < 1 || count > 4 { return 0, false }
		return count, false
	}
	return 0, false
}

build_kind :: proc(d: ^Decls, name: string, structs: []string) -> Kind {
	k := Kind{name = name, structs = structs}
	for sname, si in structs {
		te, ok := decl_of(d, sname)
		if !ok { die("no struct %s in the package", sname) }
		st, is_st := te.derived.(^ast.Struct_Type)
		if !is_st { die("%s is not a struct", sname) }
		if st.is_raw_union { die("%s is a #raw_union: its fields share their bytes, and the last one read would win", sname) }
		src := d.src[sname]
		count := 0
		for af in st.fields.list {
			for nm in af.names {
				id := nm.derived.(^ast.Ident)
				line := af.pos.line
				pos := fmt.aprintf("%s:%d: %s.%s", d.path[sname], line, sname, id.name)
				f := field_of(d, af, src, pos)
				f.name = id.name
				f.strukt = si
				append(&k.fields, f)
				count += 1
			}
		}
		append(&k.counts, count)
	}
	if len(k.fields) == 0 { die("%s has no fields", name) }
	if len(k.fields) > 64 { die("%s has %d fields: at most 64 per kind (the changed mask is a u64)", name, len(k.fields)) }
	// Storage by size, u32 first, so every lane is aligned.
	at := 0
	for size in ([3]int{4, 2, 1}) {
		for &f in k.fields {
			if f.size != size { continue }
			f.at = at
			at += f.size * f.n
		}
	}
	k.row = at
	return k
}

field_of :: proc(d: ^Decls, af: ^ast.Field, src, pos: string) -> Field {
	tag, whole := parse_tag(af.tag.text, pos)
	return scalar_of(d, af.type, tag, whole, node_text(src, af.type), pos)
}

// One scalar value of type e (a snapshot field, or a scalar in a message) with its tag.
scalar_of :: proc(d: ^Decls, e: ^ast.Expr, tag: Tag, whole, type_text, pos: string) -> Field {
	f := Field{type_text = type_text, tag = whole, pos = pos}
	if tag.nil_ok { die("%s: nil is for a union in a message", pos) }
	ranged := tag.has_min || tag.has_max || tag.has_q
	if tag.quat > 0 && (ranged || tag.wrap || tag.norm > 0) { die("%s: quat=N takes no other item", pos) }
	if tag.wrap && !ranged { die("%s: wrap needs min, max and q", pos) }
	n, quat_type := f32_lanes(d, e)
	r := resolve(d, e)
	if tag.norm > 0 && (n < 2 || !ranged) { die("%s: norm<= is for vectors with min, max and q", pos) }
	switch {
	case tag.quat > 0:
		if n != 4 { die("%s: quat= needs quaternion128, Quaternion or [4]f32", pos) }
		f.form, f.n, f.bits, f.steps = .Quat, 4, tag.quat, u64(1) << uint(tag.quat)
		f.src_type = "[4]f32"
	case n > 0 && ranged:
		if quat_type { die("%s: a quaternion takes quat=N, not a range", pos) }
		if !tag.has_min || !tag.has_max || !tag.has_q { die("%s: a ranged float needs min, max and q", pos) }
		if tag.max <= tag.min || tag.q <= 0 { die("%s: needs min < max and q > 0", pos) }
		// q has to divide the range, so a wrap tag wraps at its range and the last step of any other
		// is max. One that does not is made a little smaller: the range over the next whole count.
		range, q := tag.max - tag.min, tag.q
		cuts := math.round(range / q)
		fits := abs(range / q - cuts) <= 1e-9 * cuts
		if !fits { cuts = math.ceil(range / q) }
		steps := cuts if tag.wrap else cuts + 1
		if steps < 2 || steps > f64(u64(1) << 31) { die("%s: %v steps: 2 to 2^31", pos, steps) }
		past :: proc(tag: Tag, cuts, q: f64) -> bool { return !tag.wrap && f32(tag.min + cuts * q) > f32(tag.max) }
		if !fits || past(tag, cuts, q) {
			q = range / cuts
			for past(tag, cuts, q) { q = transmute(f64)(transmute(u64)q - 1) } // by a rounding
		}
		f.form, f.n, f.steps = .F32, n, u64(steps)
		f.bits = bit_len(f.steps - 1)
		f.min, f.q, f.wrap = tag.min, q, tag.wrap
		f.src_type = "f32"
		if tag.norm > 0 {
			// The encoder shortens a long vector by rounding each component toward zero, so zero must
			// be a step of the grid: from one between two steps, a zero component would round away.
			zero := -tag.min / q
			whole := math.round(zero)
			if abs(zero - whole) > 1e-12 * max(1, abs(zero)) {
				die("%s: norm<= needs zero on the grid, and min=%v is %v steps of %v from it: make min and max whole numbers of q, like min=%v,max=%v", pos, tag.min, zero, q, math.floor(tag.min / tag.q) * tag.q, math.ceil(tag.max / tag.q) * tag.q)
			}
			if whole < 0 || whole > steps - 1 { die("%s: norm<= needs zero in the range, and min=%v max=%v leaves it out: widen the range", pos, tag.min, tag.max) }
			f.norm = tag.norm
		}
	case n == 1 && !quat_type:
		f.form, f.n, f.bits, f.steps = .Bits, 1, 32, u64(1) << 32
		f.src_type, f.bits_type, f.valid = "f32", "u32", 0xffff_ffff
	case n > 0:
		die("%s: a float vector needs min, max and q (or quat=N); raw float vectors are not supported", pos)
	case:
		f.n = 1
		#partial switch v in r.derived {
		case ^ast.Ident:
			if v.name == "bool" || v.name == "b8" {
				f.form, f.bits, f.steps, f.src_type, f.bits_type, f.valid = .Bits, 1, 2, v.name, "u8", 1
				break
			}
			size, signed, is_int := int_size(v.name)
			if !is_int { die("%s: type %s is not supported", pos, f.type_text) }
			f.src_type = v.name
			if ranged {
				if !tag.has_min || !tag.has_max || tag.has_q || tag.wrap { die("%s: a ranged integer takes min and max only", pos) }
				if tag.min != math.floor(tag.min) || tag.max != math.floor(tag.max) || tag.max <= tag.min { die("%s: integer min < max", pos) }
				// A bound the type cannot hold would decode as another value, and one past 2^53 - 1 may
				// already have been rounded when it was parsed.
				lo := -math.ldexp(f64(1), size * 8 - 1) if signed else 0
				hi := math.ldexp(f64(1), size * 8 - (1 if signed else 0)) - 1
				for bound, i in ([2]f64{tag.min, tag.max}) {
					key := "min" if i == 0 else "max"
					if bound < lo || bound > hi { die("%s: %s=%.0f does not fit %s %s, %.0f to %.0f", pos, key, bound, "an" if v.name[0] == 'i' else "a", v.name, lo, hi) }
					if abs(bound) > 1 << 53 - 1 { die("%s: %s=%.0f is past 2^53 - 1, where a tag's numbers stop being exact", pos, key, bound) }
				}
				steps := u64(i64(tag.max) - i64(tag.min)) + 1
				if steps > u64(1) << 32 { die("%s: range past 32 bits", pos) }
				f.form, f.steps, f.imin = .Int, steps, i64(tag.min)
				f.bits = bit_len(steps - 1)
			} else {
				if size > 4 { die("%s: an untagged %s is past 32 bits: give it min and max", pos, v.name) }
				f.form, f.bits, f.steps, f.bits_type = .Bits, size * 8, u64(1) << uint(size * 8), unsigned_of(size)
				f.valid = f.steps - 1
			}
		case ^ast.Enum_Type:
			if ranged { die("%s: an enum takes no range: every value it names is sent", pos) }
			count, size := enum_info(d, v, pos)
			if count < 2 { die("%s: an enum of %d values", pos, count) }
			f.form, f.steps, f.imin, f.bits = .Int, u64(count), 0, bit_len(u64(count - 1))
			f.src_type = f.type_text
			_ = size
		case ^ast.Bit_Set_Type:
			et, is_enum := resolve(d, v.elem).derived.(^ast.Enum_Type)
			if !is_enum { die("%s: only bit_set[Enum] is supported", pos) }
			count, _ := enum_info(d, et, pos)
			size := 1 if count <= 8 else 2 if count <= 16 else 4 if count <= 32 else 8
			if v.underlying != nil {
				uid, ok := resolve(d, v.underlying).derived.(^ast.Ident)
				if !ok { die("%s: bit_set backing", pos) }
				size, _, _ = int_size(uid.name)
			}
			if size > 4 || count > 32 { die("%s: bit_set past 32 bits", pos) }
			f.form, f.bits, f.steps, f.bits_type = .Bits, count, u64(1) << uint(count), unsigned_of(size)
			f.valid = f.steps - 1
			f.src_type = f.type_text
		case:
			die("%s: type %s is not supported", pos, f.type_text)
		}
		if ranged && f.form != .Int { die("%s: min/max/q on a type that takes none", pos) }
	}
	f.storage, f.size = storage_of(f.bits)
	return f
}

shuffle_kind :: proc(k: ^Kind, rng: ^Rng, shuffle: bool) {
	bits := rng_perm(rng, len(k.fields), shuffle)
	for &f, i in k.fields { f.bit = bits[i] }
	all: [dynamic]Lane
	for f, fi in k.fields {
		for c in 0 ..< f.n {
			l := Lane{field = fi, comp = c, bits = f.bits, steps = f.steps}
			switch f.form {
			case .F32:  l.code = .Wrap if f.wrap else .Delta
			case .Int:  l.code = .Delta if f.bits <= 31 else .Raw
			case .Bits: l.code = .Raw
			case .Quat:
				l.code = .Raw if c == 0 else .Delta
				if c == 0 { l.bits, l.steps = 2, 4 }
			}
			// codec.raw_put's flip form reads a 2-step Raw lane's mask bit as its own.
			if l.code == .Raw && l.steps == 2 && f.n != 1 { die("%s: a 2-step raw lane shares its field", f.name) }
			append(&all, l)
			k.full_bits += l.bits
			if l.code != .Raw { k.coded += 1 }
		}
	}
	order := rng_perm(rng, len(all), shuffle)
	for o in order {
		l := all[o]
		if shuffle {
			l.off = u32(rng_next(rng) % l.steps)
			l.xor = u32(rng_next(rng) & (u64(1) << uint(l.bits) - 1)) if l.code != .Raw else 0
		}
		append(&k.lanes, l)
	}
	if shuffle {
		k.map_mul = u32(rng_next(rng)) | 1
		k.map_xor = u32(rng_next(rng))
	} else {
		k.map_mul = 1
	}
}

hash_kind :: proc(h: ^u64, k: ^Kind) {
	fnv(h, fmt.tprintf("kind %s %d;", k.name, len(k.fields)))
	for f in k.fields {
		fnv(h, fmt.tprintf("field %s %s %v %d %d %d %v %v %v %v %d %d %x;", f.name, f.type_text, f.form, f.n, f.bits, f.steps, f.min, f.q, f.wrap, f.norm, f.imin, f.bit, f.valid))
	}
	for l in k.lanes {
		fnv(h, fmt.tprintf("lane %d %d %d %d %v %d %d;", l.field, l.comp, l.bits, l.steps, l.code, l.off, l.xor))
	}
	fnv(h, fmt.tprintf("map %d %d;", k.map_mul, k.map_xor))
}

// ---- Output ----

flt :: proc(v: f64) -> string {
	s := fmt.tprintf("%v", v)
	if !strings.contains_any(s, ".en") { s = fmt.tprintf("%s.0", s) }
	if back, ok := strconv.parse_f64(s); !ok || back != v { die("%s does not read back as the number it was printed from", s) }
	return s
}

emit :: proc(pkg, prefix, root: string, seed: u64, shuffle: bool, kinds: []Kind, wire_order: []int, have_input: bool, input: ^Kind, build: u64, msgs: ^Msgs) -> string {
	b: strings.Builder
	// The wire packages the file's names come from, by name and directory under root (--wire,
	// default the wire collection): bits (the bit writer and reader), the codec, and transport (the
	// log type). A package's own names are written bare.
	Owner :: struct { name, dir: string }
	owners := [?]Owner{{"bits", "bits"}, {"codec", "codec"}, {"transport", "transport"}}
	qual :: proc(pkg: string, o: Owner) -> string { return "" if o.name == pkg else fmt.tprintf("%s.", o.name) }
	B, W, L := qual(pkg, owners[0]), qual(pkg, owners[1]), qual(pkg, owners[2])
	fmt.sbprintln(&b, "// Code generated by tools/codecgen. DO NOT EDIT; rerun it when a synced struct changes.")
	fmt.sbprintfln(&b, "// seed 0x%016x, shuffle %s", seed, "on" if shuffle else "off")
	fmt.sbprintfln(&b, "package %s\n", pkg)
	fmt.sbprintln(&b, "import \"base:intrinsics\"")
	fmt.sbprintln(&b, "import \"core:reflect\"")
	for o, i in owners {
		seen := false
		for p in owners[:i] { seen |= p.dir == o.dir }
		if o.name == pkg || seen { continue }
		fmt.sbprintfln(&b, "import \"%s%s\"", root, o.dir)
	}
	fmt.sbprintln(&b)
	fmt.sbprintln(&b, "// The schema and the seed together: endpoint.Config.build_hash, so a peer built from other")
	fmt.sbprintln(&b, "// structs, tags or seed is refused at hello.")
	fmt.sbprintfln(&b, "%sBUILD_HASH :: u64(0x%016x)\n", strings.to_upper(prefix), build)

	all := make([dynamic]^Kind)
	for &k in kinds { append(&all, &k) }
	if have_input { append(&all, input) }
	for k in all {
		for s, si in k.structs {
			fmt.sbprintfln(&b, "#assert(intrinsics.type_struct_field_count(%s) == %d, \"%s changed: rerun tools/codecgen\")", s, k.counts[si], s)
		}
		idx := make([]int, len(k.structs))
		for f in k.fields {
			s := k.structs[f.strukt]
			fmt.sbprintfln(&b, "#assert(intrinsics.type_field_index_of(%s, %q) == %d, \"%s changed: rerun tools/codecgen\")", s, f.name, idx[f.strukt], s)
			if strings.contains_rune(f.type_text, '.') {
				fmt.sbprintfln(&b, "#assert(size_of(intrinsics.type_field_type(%s, %q)) == size_of(%s), \"%s changed: rerun tools/codecgen\")", s, f.name, f.src_type if f.form == .Quat else fmt.tprintf("[%d]f32", f.n), s)
			} else {
				fmt.sbprintfln(&b, "#assert(type_of(%s{{}}.%s) == %s, \"%s changed: rerun tools/codecgen\")", s, f.name, f.type_text, s)
			}
			idx[f.strukt] += 1
		}
	}
	if msgs != nil { emit_msg_asserts(&b, msgs) }
	fmt.sbprintln(&b)
	for k in all { emit_kind(&b, W, B, L, prefix, k) }
	if msgs != nil { emit_msgs(&b, msgs, W, B, prefix) }

	// The table and the checked constructor.
	if len(kinds) > 0 {
		fmt.sbprintfln(&b, "@(private = \"file\")\n%skinds := [?]%sKind{{", prefix, W)
		for &k in kinds { emit_entry(&b, W, prefix, &k) }
		fmt.sbprintln(&b, "}\n")
		fmt.sbprintf(&b, "@(private = \"file\")\n%swire_order := [?]int{{", prefix)
		for o, i in wire_order { fmt.sbprintf(&b, "%s%d", ", " if i > 0 else "", o) }
		fmt.sbprintln(&b, "}\n")
	}
	fmt.sbprintln(&b, "// The codec, once it has checked that the structs' wire tags are still the ones it was generated")
	fmt.sbprintln(&b, "// from (a changed tag with no rerun would quantize with stale constants). False, and an error")
	fmt.sbprintln(&b, "// logged, when they are not.")
	fmt.sbprintfln(&b, "%scodec :: proc(log: %sLog_Proc = nil) -> (c: %sCodec, ok: bool) {{", prefix, L, W)
	for k in all {
		for f in k.fields {
			fmt.sbprintfln(&b, "\tif string(reflect.struct_field_by_name(%s, %q).tag) != `%s` {{", k.structs[f.strukt], f.name, f.tag)
			fmt.sbprintfln(&b, "\t\tif log != nil {{ log(.Error, \"wire: %s.%s's tag changed since tools/codecgen ran: rerun it\") }}", k.structs[f.strukt], f.name)
			fmt.sbprintln(&b, "\t\treturn {}, false")
			fmt.sbprintln(&b, "\t}")
		}
	}
	if msgs != nil { emit_msg_tag_checks(&b, msgs) }
	if len(kinds) > 0 {
		fmt.sbprintfln(&b, "\tc = %sCodec{{kinds = %skinds[:], wire_order = %swire_order[:], build_hash = %sBUILD_HASH, gen_version = %d}}", W, prefix, prefix, strings.to_upper(prefix), CODEC_GEN_VERSION)
	} else {
		fmt.sbprintfln(&b, "\tc = %sCodec{{kinds = nil, build_hash = %sBUILD_HASH, gen_version = %d}}", W, strings.to_upper(prefix), CODEC_GEN_VERSION)
	}
	if have_input {
		fmt.sbprint(&b, "\tc.input = ")
		emit_entry(&b, W, prefix, input, "")
	}
	if msgs != nil { msg_table_entry(&b, msgs, W, prefix) }
	fmt.sbprintln(&b, "\treturn c, true")
	fmt.sbprintln(&b, "}")
	return strings.to_string(b)
}

emit_entry :: proc(b: ^strings.Builder, W, prefix: string, k: ^Kind, indent := "\t") {
	p := fmt.tprintf("%s%s_", prefix, strings.to_lower(k.name))
	lanes: [3]int // u32, u16, u8
	for f in k.fields { lanes[2 if f.size == 1 else 1 if f.size == 2 else 0] += f.n }
	if lanes[0] * 4 + lanes[1] * 2 + lanes[2] != k.row { die("%s: row of %d bytes is not its lanes' %v", k.name, k.row, lanes) }
	fmt.sbprintfln(b, "%s{{name = %q, fields = %d, row = %d, lanes = {{%d, %d, %d}}, coded = %d, full_bits = %d, field_names = %snames[:], wire = %swire[:], id_map = {{mul = 0x%08x, xor = 0x%08x}},", indent, k.name, len(k.fields), k.row, lanes[0], lanes[1], lanes[2], k.coded, k.full_bits, p, p, k.map_mul, k.map_xor)
	smooth := ""
	if k.name != "input" { smooth = fmt.tprintf(", smooth_w = %d, smooth = %ssmooth, raw = %sraw", smooth_w(k), p, p) }
	fmt.sbprintfln(b, "%s\tcapture = %scapture, diff = %sdiff, put = %sput, get = %sget, apply = %sapply%s}}%s", indent, p, p, p, p, p, smooth, "," if indent != "" else "")
}

// The smoothing offsets of a state kind's slot: each float field's components, 4 per quaternion.
smooth_w :: proc(k: ^Kind) -> int {
	w := 0
	for f in k.fields { w += f.n if f.form == .F32 else 4 if f.form == .Quat else 0 }
	return w
}

// The expression for a field's source pointer: inside a state kind's ^#soa[]Kind, or an input
// struct.
src_ptr :: proc(k: ^Kind, f: ^Field) -> string {
	elem := "f32" if f.form == .F32 else "[4]f32" if f.form == .Quat else f.src_type
	if k.name == "input" { return fmt.tprintf("([^]%s)(&s%d.%s)", elem, f.strukt, f.name) }
	return fmt.tprintf("([^]%s)(raw_data(s0.%s))", elem, f.name)
}

emit_src :: proc(b: ^strings.Builder, k: ^Kind, arg: string) {
	for s, i in k.structs {
		if k.name == "input" {
			fmt.sbprintfln(b, "\ts%d := (^%s)(%s[%d])", i, s, arg, i)
		} else {
			fmt.sbprintfln(b, "\ts%d := (^#soa[]%s)(%s[%d])^", i, s, arg, i)
		}
	}
}

// wire/codec's CODEC_GEN_VERSION: the contract of the procs this writes. Bump both together.
CODEC_GEN_VERSION :: 6

region :: proc(W: string, f: ^Field, blk: string) -> string {
	return fmt.tprintf("%slane_region(%s, %s, %d, %d, max_n)", W, f.storage, blk, f.at, f.n)
}

// The lanes in wire order, as a reader with no baseline needs them (codec.Lane_Wire).
emit_wire :: proc(b: ^strings.Builder, W, p: string, k: ^Kind) {
	fmt.sbprintf(b, "@(private = \"file\")\n%swire := [?]%sLane_Wire{{", p, W)
	for l, i in k.lanes {
		form := "Coded" if l.code != .Raw else "Flip" if l.steps == 2 else "Bits" if l.steps == u64(1) << uint(l.bits) else "Whole"
		fmt.sbprintf(b, "%s{{%d, %d, %d, .%s}}", ", " if i > 0 else "", l.field, k.fields[l.field].bit, l.bits, form)
	}
	fmt.sbprintln(b, "}\n")
}

emit_kind :: proc(b: ^strings.Builder, W, B, L, prefix: string, k: ^Kind) {
	p := fmt.tprintf("%s%s_", prefix, strings.to_lower(k.name))
	fmt.sbprintf(b, "@(private = \"file\")\n%snames := [?]string{{", p)
	for f, i in k.fields { fmt.sbprintf(b, "%s\"%s.%s\"", ", " if i > 0 else "", k.structs[f.strukt], f.name) }
	fmt.sbprintln(b, "}\n")
	emit_wire(b, W, p, k)

	// capture
	fmt.sbprintfln(b, "@(private = \"file\")\n%scapture :: proc(src: []rawptr, cur: []u8, masks: []u64, max_n: int, ids: []u32, sel: []u64, write_back: bool, cs: ^%sCapture_Stats, log: %sLog_Proc) {{", p, W, L)
	emit_src(b, k, "src")
	for &f in k.fields {
		bit := u64(1) << uint(f.bit)
		name := fmt.tprintf("\"%s.%s\"", k.structs[f.strukt], f.name)
		sp := src_ptr(k, &f)
		switch f.form {
		case .F32:
			fmt.sbprintfln(b, "\t%scap_f32(%s, %s, masks, ids, sel, max_n, cs, log, %s, %d, 0x%x, %s, %s, %s, %d, %v, %s)", W, sp, region(W, &f, "cur"), name, f.n, bit, flt(f.min), flt(f.q), flt(1 / f.q), f.steps, f.wrap, flt(f.norm))
		case .Int:
			fmt.sbprintfln(b, "\t%scap_int(%s, %s, masks, ids, cs, log, %s, 0x%x, %d, %d)", W, sp, region(W, &f, "cur"), name, bit, f.imin, f.steps)
		case .Bits:
			fmt.sbprintfln(b, "\t%scap_bits(%s, %s, masks, ids, cs, log, %s, 0x%x, %s, 0x%x)", W, sp, region(W, &f, "cur"), name, bit, f.bits_type, f.valid)
		case .Quat:
			fmt.sbprintfln(b, "\t%scap_quat(%s, %s, masks, ids, max_n, cs, log, %s, 0x%x, %d)", W, sp, region(W, &f, "cur"), name, bit, f.bits)
		}
	}
	fmt.sbprintfln(b, "\tif write_back {{ l := %sLanes{{s_ids = ids}}; %sapply(src, cur, max_n, &l) }}", W, p)
	fmt.sbprintln(b, "}\n")

	// raw: a state kind's fields as the game holds them, for the server's change filter
	if k.name != "input" {
		fmt.sbprintfln(b, "@(private = \"file\")\n%sraw :: proc \"contextless\" (op: %sRaw_Op, src: []rawptr, raw: []u8, max_n: int, ids: []u32, changed: []u64) -> int {{", p, W)
		emit_src(b, k, "src")
		fmt.sbprintln(b, "\tat := 0")
		for &f in k.fields {
			width := fmt.tprintf("size_of(%s)", f.src_type) if f.form != .F32 else fmt.tprintf("%d", 4 * f.n)
			fmt.sbprintfln(b, "\tat = %sraw_field(op, raw_data(s0.%s), raw, at, max_n, %s, ids, changed)", W, f.name, width)
		}
		fmt.sbprintln(b, "\treturn at")
		fmt.sbprintln(b, "}\n")
	}

	// smooth: a state kind's float and quaternion fields, offsets in field order
	if k.name != "input" {
		w := smooth_w(k)
		fmt.sbprintfln(b, "@(private = \"file\")\n%ssmooth :: proc \"contextless\" (op: %sSmooth_Op, src, dst: []rawptr, ids, slots: []u32, offs, save: []f32, snap, decay: f32) {{", p, W)
		emit_src(b, k, "src")
		if w > 0 {
			for s, i in k.structs { fmt.sbprintfln(b, "\td%d := (^#soa[]%s)(dst[%d])^ if op == .Draw else s%d", i, s, i, i) }
		}
		at := 0
		for &f in k.fields {
			dp := fmt.tprintf("d%d.%s", f.strukt, f.name)
			#partial switch f.form {
			case .F32:
				range := f64(f.steps) * f.q if f.wrap else 0
				fmt.sbprintfln(b, "\t%ssmooth_f32(op, %s, ([^]f32)(raw_data(%s)), ids, slots, offs, save, %d, %d, %d, %s, snap, decay)", W, src_ptr(k, &f), dp, w, at, f.n, flt(range))
				at += f.n
			case .Quat:
				fmt.sbprintfln(b, "\t%ssmooth_quat(op, %s, ([^][4]f32)(raw_data(%s)), ids, slots, offs, save, %d, %d, decay)", W, src_ptr(k, &f), dp, w, at)
				at += 4
			}
		}
		if w == 0 { fmt.sbprintln(b, "\t_, _, _, _, _, _, _, _, _ = op, s0, dst, ids, slots, offs, save, snap, decay") }
		fmt.sbprintln(b, "}\n")
	}

	// diff
	fmt.sbprintfln(b, "@(private = \"file\")\n%sdiff :: proc \"contextless\" (cur, base: []u8, max_n: int, ids: []u32, masks: []u64) {{", p)
	// The lane pointers serve both forms; a nil base is never read.
	for &f, j in k.fields {
		fmt.sbprintfln(b, "\tc%d := raw_data(%s)", j, region(W, &f, "cur"))
	}
	for &f, j in k.fields {
		fmt.sbprintfln(b, "\tb%d := raw_data(%s) if base != nil else nil", j, region(W, &f, "base"))
	}
	// ids nil: every slot, in chunks of 64. Each chunk's masks are built in the narrowest type
	// that holds F bits, so the pass runs wide, then widened into masks.
	fmt.sbprintln(b, "\tif ids == nil {")
	nf := len(k.fields)
	mt := "u8" if nf <= 8 else "u16" if nf <= 16 else "u32" if nf <= 32 else "u64"
	fmt.sbprintfln(b, "\t\tm: [64]%s", mt)
	fmt.sbprintln(b, "\t\tfor at := 0; at < max_n; at += 64 {")
	fmt.sbprintln(b, "\t\t\tnb := min(64, max_n - at)")
	for pass in 0 ..< 2 {
		fmt.sbprintln(b, "\t\t\tif base == nil {" if pass == 0 else "\t\t\t} else {")
		fmt.sbprintln(b, "\t\t\t\t#no_bounds_check for j in 0 ..< nb {")
		fmt.sbprintln(b, "\t\t\t\t\ti := at + j")
		fmt.sbprint(b, "\t\t\t\t\tm[j] = ")
		diff_expr(b, k, pass == 1, mt)
		fmt.sbprintln(b, "")
		fmt.sbprintln(b, "\t\t\t\t}")
	}
	fmt.sbprintln(b, "\t\t\t}")
	fmt.sbprintln(b, "\t\t\t#no_bounds_check for j in 0 ..< nb { masks[at + j] = u64(m[j]) }")
	fmt.sbprintln(b, "\t\t}")
	fmt.sbprintln(b, "\t\treturn")
	fmt.sbprintln(b, "\t}")
	// ids ascending and dense (codec.diff_sweeps): each chunk of 64 slots that holds one is
	// built as above, then its ids' masks ORed in from it.
	fmt.sbprintfln(b, "\tif %sdiff_sweeps(ids) {{", W)
	fmt.sbprintfln(b, "\t\tm: [64]%s", mt)
	fmt.sbprintln(b, "\t\tfor q := 0; q < len(ids); {")
	fmt.sbprintln(b, "\t\t\tat := int(ids[q]) &~ 63")
	fmt.sbprintln(b, "\t\t\tnb := min(64, max_n - at)")
	for pass in 0 ..< 2 {
		fmt.sbprintln(b, "\t\t\tif base == nil {" if pass == 0 else "\t\t\t} else {")
		fmt.sbprintln(b, "\t\t\t\t#no_bounds_check for j in 0 ..< nb {")
		fmt.sbprintln(b, "\t\t\t\t\ti := at + j")
		fmt.sbprint(b, "\t\t\t\t\tm[j] = ")
		diff_expr(b, k, pass == 1, mt)
		fmt.sbprintln(b, "")
		fmt.sbprintln(b, "\t\t\t\t}")
	}
	fmt.sbprintln(b, "\t\t\t}")
	fmt.sbprintln(b, "\t\t\t#no_bounds_check for ; q < len(ids) && int(ids[q]) < at + 64; q += 1 { masks[ids[q]] |= u64(m[int(ids[q]) - at]) }")
	fmt.sbprintln(b, "\t\t}")
	fmt.sbprintln(b, "\t\treturn")
	fmt.sbprintln(b, "\t}")
	// ids given otherwise: one pass over them, every field per id, ORed into masks.
	for pass in 0 ..< 2 {
		fmt.sbprintln(b, "\tif base == nil {" if pass == 0 else "\t} else {")
		fmt.sbprintln(b, "\t\t#no_bounds_check for id in ids {")
		fmt.sbprintln(b, "\t\t\ti := int(id)")
		fmt.sbprint(b, "\t\t\tmasks[i] |= ")
		diff_expr(b, k, pass == 1, "u64")
		fmt.sbprintln(b, "")
		fmt.sbprintln(b, "\t\t}")
	}
	fmt.sbprintln(b, "\t}")
	fmt.sbprintln(b, "}\n")

	// put and get, lane by lane in wire order
	lane_args :: proc(f: ^Field, l: Lane) -> string {
		return fmt.tprintf("%d, %d, %d, 0x%x, .%v", l.bits, l.steps, l.off, l.xor, l.code)
	}
	lane_of :: proc(W: string, f: ^Field, blk: string, c: int, n := "max_n") -> string {
		return fmt.tprintf("%slane_region(%s, %s, %d, %d, %s)[%d * %s:][:%s]", W, f.storage, blk, f.at, f.n, n, c, n, n)
	}
	fmt.sbprintfln(b, "@(private = \"file\")\n%sput :: proc \"contextless\" (w: ^%sWriter, cur, base: []u8, max_n: int, l: ^%sLanes) {{", p, B, W)
	fmt.sbprintln(b, "\tbase := base if base != nil else cur // c_ids is empty with no base")
	coded := false // a Delta or Wrap lane: only those read prev
	for l in k.lanes { coded |= l.code != .Raw }
	if coded {
		fmt.sbprintln(b, "\tprev, prev_n := l.prev, l.prev_n")
		fmt.sbprintln(b, "\tif l.ratio == 0 { prev, prev_n = cur, max_n }")
	}
	fmt.sbprintfln(b, "\tli := %slanes_split(l, max_n, %d)", W, len(k.fields))
	for l in k.lanes {
		f := &k.fields[l.field]
		ext := "" if l.code == .Raw else fmt.tprintf(", %s, l.rows, l.ratio", lane_of(W, f, "prev", l.comp, "prev_n"))
		fmt.sbprintfln(b, "\t%slane_put(w, %s, %s, li.s[%d], li.c[%d], %s%s)", W, lane_of(W, f, "cur", l.comp), lane_of(W, f, "base", l.comp), f.bit, f.bit, lane_args(f, l), ext)
	}
	fmt.sbprintln(b, "}\n")

	fmt.sbprintfln(b, "@(private = \"file\")\n%sget :: proc \"contextless\" (r: ^%sReader, blk: []u8, max_n: int, l: ^%sLanes) -> %sFault {{", p, B, W, W)
	if coded {
		fmt.sbprintln(b, "\tprev, prev_n := l.prev, l.prev_n")
		fmt.sbprintln(b, "\tif l.ratio == 0 { prev, prev_n = blk, max_n }")
	}
	fmt.sbprintfln(b, "\tli := %slanes_split(l, max_n, %d)", W, len(k.fields))
	fmt.sbprintln(b, "\tok := true")
	for l in k.lanes {
		f := &k.fields[l.field]
		ext := "" if l.code == .Raw else fmt.tprintf(", %s, l.rows, l.ratio", lane_of(W, f, "prev", l.comp, "prev_n"))
		fmt.sbprintfln(b, "\tok &= %slane_get(r, %s, li.s[%d], li.c[%d], %s%s)", W, lane_of(W, f, "blk", l.comp), f.bit, f.bit, lane_args(f, l), ext)
	}
	fmt.sbprintln(b, "\tif r.bad { return .Truncated }")
	fmt.sbprintln(b, "\tif !ok { return .Range }")
	for &f in k.fields {
		if f.form == .Quat {
			fmt.sbprintfln(b, "\tif !%scheck_quat(%s, li.s[%d], li.c[%d], max_n, %d) {{ return .Quat }}", W, region(W, &f, "blk"), f.bit, f.bit, f.bits)
		}
		// An input comes from a client, so its raw floats are checked. A state block comes from the
		// server, whose capture never stores one that is not finite.
		if k.name == "input" && raw_f32(&f) {
			fmt.sbprintfln(b, "\tif !%scheck_finite(%s, li.s[%d], li.c[%d]) {{ return .Range }}", W, region(W, &f, "blk"), f.bit, f.bit)
		}
		if f.norm > 0 {
			fmt.sbprintfln(b, "\tif !%scheck_norm(%s, li.s[%d], li.c[%d], max_n, %d, %s, %s, %s) {{ return .Norm }}", W, region(W, &f, "blk"), f.bit, f.bit, f.n, flt(f.min), flt(f.q), flt(f.norm))
		}
	}
	fmt.sbprintln(b, "\treturn .None")
	fmt.sbprintln(b, "}\n")

	// apply
	fmt.sbprintfln(b, "@(private = \"file\")\n%sapply :: proc \"contextless\" (dst: []rawptr, blk: []u8, max_n: int, l: ^%sLanes) {{", p, W)
	emit_src(b, k, "dst")
	// masks nil: every field of every id. Else each field walks its own lists (lanes_split).
	fmt.sbprintln(b, "\tif l.masks == nil {")
	for list in ([2]string{"l.s_ids", "l.c_ids"}) {
		for &f in k.fields { emit_apply(b, W, k, &f, list, "\t\t") }
	}
	fmt.sbprintln(b, "\t\treturn\n\t}")
	fmt.sbprintfln(b, "\tli := %slanes_split(l, max_n, %d)", W, len(k.fields))
	for half in ([2]string{"s", "c"}) {
		for &f in k.fields { emit_apply(b, W, k, &f, fmt.tprintf("li.%s[%d]", half, f.bit), "\t") }
	}
	fmt.sbprintln(b, "}\n")
}

// emit_apply writes field f's apply call over the id list named by ids.
emit_apply :: proc(b: ^strings.Builder, W: string, k: ^Kind, f: ^Field, ids, indent: string) {
	sp := src_ptr(k, f)
	switch f.form {
	case .F32:  fmt.sbprintfln(b, "%s%sapply_f32(%s, %s, %s, max_n, %d, %s, %s)", indent, W, sp, region(W, f, "blk"), ids, f.n, flt(f.min), flt(f.q))
	case .Int:  fmt.sbprintfln(b, "%s%sapply_int(%s, %s, %s, %d)", indent, W, sp, region(W, f, "blk"), ids, f.imin)
	case .Bits: fmt.sbprintfln(b, "%s%sapply_bits(%s, %s, %s, %s)", indent, W, sp, region(W, f, "blk"), ids, f.bits_type)
	case .Quat: fmt.sbprintfln(b, "%s%sapply_quat(%s, %s, %s, max_n, %d)", indent, W, sp, region(W, f, "blk"), ids, f.bits)
	}
}

// diff_expr writes the mask of slot i in type mt: bit f.bit set where field f is nonzero (no base)
// or differs from base, over all its lanes.
diff_expr :: proc(b: ^strings.Builder, k: ^Kind, with_base: bool, mt: string) {
	for &f, j in k.fields {
		if j > 0 { fmt.sbprint(b, " | ") }
		fmt.sbprintf(b, "%s(", mt)
		for l in 0 ..< f.n {
			if l > 0 { fmt.sbprint(b, " | ") }
			at := fmt.tprintf("%d * max_n + i", l) if l > 0 else "i"
			if with_base { fmt.sbprintf(b, "(c%d[%s] ~ b%d[%s])", j, at, j, at) } else { fmt.sbprintf(b, "c%d[%s]", j, at) }
		}
		fmt.sbprintf(b, " != 0) << %d", f.bit)
	}
}
