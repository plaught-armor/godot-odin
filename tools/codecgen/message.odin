package codecgen

// One-off messages (--message <Struct>): a shop purchase, a chat line, an RPC. Each message type
// gets an id; the generator writes, per struct reached from a message, a put proc and a get proc
// that call wire/codec/message.odin's helpers with every constant baked in, and a `Msg` union of
// the message types with the procs that dispatch on it. See wire/codec/message.odin for the wire
// layout and the decode rules.

import "core:fmt"
import "core:odin/ast"
import "core:strconv"
import "core:strings"

MSG_MAX_DEPTH :: 8 // struct nesting under a message, the message itself included
MSG_MAX_LEN :: 1 << 24 // the largest max= of a string or slice
MSG_MAX_BYTES :: 65536 // codec.MSG_MAX_BYTES; the generated file asserts they agree
BITS_CAP :: i64(1) << 62

Node_Kind :: enum {
	Scalar, // a snapshot-style value: ranged f32 or vector, quaternion, ranged int, enum, raw bits
	String, // UTF-8, max= bytes
	Bytes,  // []u8, max= bytes
	Slice,  // []T, max= entries
	Array,  // [N]T, the tag applied to each element
	Struct, // a named struct, generated as its own procs
	Union,  // an Odin union of message types
}

Node :: struct {
	kind:          Node_Kind,
	text:          string, // the type as written
	desc:          string, // for the schema hash
	sc:            Field, // Scalar
	off, idx_off:  u32, // Scalar: the wire offset (Quat: of the components; idx_off of the index)
	leaf:          int, // Scalar, String, Bytes, Slice, Union: the index of its log-once bit and name
	max, len_bits: int, // String, Bytes, Slice
	n:             int, // Array
	elem:          ^Node, // Slice, Array
	strukt:        ^Msg_Struct, // Struct
	variants:      [dynamic]^Node, // Union, declared order
	vtext:         [dynamic]string,
	tags:          [dynamic]u32, // Union: each variant's tag on the wire
	nil_ok:        bool,
	nil_tag:       u32,
	tag_bits:      int,
	no_nil:        bool, // Union: #no_nil, so the type switch has no nil case
	min_bits:      i64,
	max_bits:      i64,
	height:        int, // struct levels at and under this node
}

Msg_Field :: struct {
	name: string,
	tag:  string, // the whole tag, as reflect gives it
	node: ^Node,
	text: string,
}

Msg_Struct :: struct {
	name:     string,
	fields:   [dynamic]Msg_Field, // declared order
	order:    []int, // wire order
	min_bits: i64,
	max_bits: i64,
	height:   int,
	desc:     string,
}

Msgs :: struct {
	d:        ^Decls,
	rng:      ^Rng,
	shuffle:  bool,
	structs:  map[string]^Msg_Struct,
	list:     [dynamic]^Msg_Struct, // every struct, nested ones first
	stack:    [dynamic]string,
	top:      []^Msg_Struct, // the --message types, in the order given
	ids:      []u32, // each one's id on the wire
	id_bits:  int,
	leaves:   [dynamic]string,
	arena_nodes: [dynamic]^Node, // String, Bytes and Slice nodes, for the batch arena bound
	tmp:      int,
}

sat_add :: proc(a, b: i64) -> i64 { return min(a + b, BITS_CAP) }
sat_mul :: proc(a, b: i64) -> i64 {
	if a == 0 || b == 0 { return 0 }
	if a > BITS_CAP / b { return BITS_CAP }
	return min(a * b, BITS_CAP)
}

// The type an expression names, through local aliases and `distinct`, and the source it is in.
resolve_src :: proc(d: ^Decls, e: ^ast.Expr, src: string) -> (^ast.Expr, string, string) {
	e, src := e, src
	name := ""
	for _ in 0 ..< 16 {
		#partial switch v in e.derived {
		case ^ast.Ident:
			t, ok := decl_of(d, v.name)
			if !ok { return e, src, name }
			e, src, name = t, d.src[v.name], v.name
		case ^ast.Distinct_Type:
			e = v.type
		case ^ast.Paren_Expr:
			e = v.expr
		case:
			return e, src, name
		}
	}
	return e, src, name
}

tag_empty :: proc(t: Tag) -> bool {
	return !(t.has_min || t.has_max || t.has_q || t.wrap || t.nil_ok || t.norm != 0 || t.quat != 0)
}

msgs_build :: proc(d: ^Decls, names: []string, rng: ^Rng, shuffle: bool) -> Msgs {
	m := Msgs{d = d, rng = rng, shuffle = shuffle}
	top := make([dynamic]^Msg_Struct)
	for name, i in names {
		for o in names[:i] { if o == name { die("--message %s given twice", name) } }
		s := msg_struct(&m, name)
		if s.height > MSG_MAX_DEPTH { die("message %s nests %d structs deep: at most %d", name, s.height, MSG_MAX_DEPTH) }
		if s.max_bits > MSG_MAX_BYTES * 8 - 2 { die("message %s can take %d bits: past one %d-byte message", name, s.max_bits, MSG_MAX_BYTES) }
		append(&top, s)
	}
	m.top = top[:]
	m.id_bits = bit_len(u64(len(names) - 1))
	perm := rng_perm(rng, len(names), shuffle)
	xor: u32 = 0
	if shuffle && m.id_bits > 0 { xor = u32(rng_next(rng) & (u64(1) << uint(m.id_bits) - 1)) }
	m.ids = make([]u32, len(names))
	for i in 0 ..< len(names) { m.ids[i] = u32(perm[i]) ~ xor }
	return m
}

msg_struct :: proc(m: ^Msgs, name: string) -> ^Msg_Struct {
	if s, ok := m.structs[name]; ok { return s }
	for o in m.stack { if o == name { die("message struct %s contains itself: recursive types are not supported", name) } }
	te, ok := decl_of(m.d, name)
	if !ok { die("no struct %s in the package", name) }
	r, src, _ := resolve_src(m.d, te, m.d.src[name])
	st, is_st := r.derived.(^ast.Struct_Type)
	if !is_st { die("%s is not a struct", name) }
	if st.is_raw_union { die("%s is a #raw_union: its fields share their bytes, and the last one read would win", name) }
	append(&m.stack, name)
	s := new(Msg_Struct)
	s.name = name
	for af in st.fields.list {
		for nm in af.names {
			id := nm.derived.(^ast.Ident)
			pos := fmt.aprintf("%s:%d: %s.%s", m.d.path[name], af.pos.line, name, id.name)
			tag, whole := parse_tag(af.tag.text, pos)
			nd := msg_node(m, af.type, src, tag, pos, fmt.aprintf("%s.%s", name, id.name))
			if nd.kind == .Scalar { nd.sc.tag = whole }
			append(&s.fields, Msg_Field{name = id.name, tag = whole, node = nd, text = node_text(src, af.type)})
		}
	}
	pop(&m.stack)
	if len(s.fields) == 0 { die("message struct %s has no fields", name) }
	s.order = rng_perm(m.rng, len(s.fields), m.shuffle)
	b: strings.Builder
	fmt.sbprintf(&b, "struct %s{{", name)
	for f, i in s.fields {
		s.min_bits = sat_add(s.min_bits, f.node.min_bits)
		s.max_bits = sat_add(s.max_bits, f.node.max_bits)
		s.height = max(s.height, f.node.height)
		fmt.sbprintf(&b, "%s:%s@%d;", f.name, f.node.desc, s.order[i])
	}
	fmt.sbprint(&b, "}")
	s.desc = strings.to_string(b)
	s.height += 1
	m.structs[name] = s
	append(&m.list, s)
	return s
}

new_leaf :: proc(m: ^Msgs, name: string) -> int {
	append(&m.leaves, name)
	return len(m.leaves) - 1
}

// A max= length tag: the only item a string or slice takes.
len_tag :: proc(tag: Tag, pos, what: string) -> (max_n, len_bits: int) {
	if !tag.has_max { die("%s: a %s needs max=N (its most %s)", pos, what, "bytes" if what != "slice" else "entries") }
	if tag.has_min || tag.has_q || tag.wrap || tag.nil_ok || tag.norm != 0 || tag.quat != 0 { die("%s: a %s takes max=N only", pos, what) }
	if tag.max != f64(int(tag.max)) || tag.max < 1 || tag.max > MSG_MAX_LEN { die("%s: max=%v: a whole number from 1 to 2^24", pos, tag.max) }
	return int(tag.max), bit_len(u64(tag.max))
}

msg_node :: proc(m: ^Msgs, e: ^ast.Expr, src: string, tag: Tag, pos, name: string) -> ^Node {
	nd := new(Node)
	nd.text = node_text(src, e)
	r, rsrc, rname := resolve_src(m.d, e, src)
	#partial switch v in r.derived {
	case ^ast.Struct_Type:
		if rname == "" { die("%s: an anonymous struct: give it a name", pos) }
		if !tag_empty(tag) { die("%s: a struct takes no wire tag (its fields carry them)", pos) }
		s := msg_struct(m, rname)
		nd.kind, nd.strukt = .Struct, s
		nd.min_bits, nd.max_bits, nd.height = s.min_bits, s.max_bits, s.height
		nd.desc = fmt.aprintf("S(%s)", rname)
		return nd
	case ^ast.Ident:
		switch v.name {
		case "string":
			nd.kind = .String
			nd.max, nd.len_bits = len_tag(tag, pos, "string")
			nd.leaf = new_leaf(m, name)
			nd.min_bits, nd.max_bits = i64(nd.len_bits), i64(nd.len_bits) + 8 * i64(nd.max)
			nd.desc = fmt.aprintf("str%d", nd.max)
			append(&m.arena_nodes, nd)
			return nd
		case "cstring", "any", "rawptr", "typeid", "u128", "i128":
			die("%s: type %s is not supported in a message", pos, nd.text)
		}
	case ^ast.Array_Type:
		if v.len == nil {
			er, _, _ := resolve_src(m.d, v.elem, rsrc)
			if id, ok := er.derived.(^ast.Ident); ok && (id.name == "u8" || id.name == "byte") {
				nd.kind = .Bytes
				nd.max, nd.len_bits = len_tag(tag, pos, "[]u8")
				nd.leaf = new_leaf(m, name)
				nd.min_bits, nd.max_bits = i64(nd.len_bits), i64(nd.len_bits) + 8 * i64(nd.max)
				nd.desc = fmt.aprintf("bytes%d", nd.max)
				append(&m.arena_nodes, nd)
				return nd
			}
			nd.kind = .Slice
			nd.max, nd.len_bits = len_tag(tag, pos, "slice")
			nd.leaf = new_leaf(m, name)
			nd.elem = msg_node(m, v.elem, rsrc, Tag{}, pos, fmt.aprintf("%s[]", name))
			if nd.elem.min_bits < 1 { die("%s: a slice element that can take 0 bits", pos) }
			nd.min_bits = i64(nd.len_bits)
			nd.max_bits = sat_add(i64(nd.len_bits), sat_mul(i64(nd.max), nd.elem.max_bits))
			nd.height = nd.elem.height
			nd.desc = fmt.aprintf("slice%d(%s)", nd.max, nd.elem.desc)
			append(&m.arena_nodes, nd)
			return nd
		}
		if lanes, _ := f32_lanes(m.d, e); lanes > 0 { break }
		lit, ok := v.len.derived.(^ast.Basic_Lit)
		if !ok { die("%s: an array length must be a number literal", pos) }
		count, good := strconv.parse_int(lit.tok.text)
		if !good || count < 1 || count > MSG_MAX_LEN { die("%s: array length %s", pos, lit.tok.text) }
		nd.kind, nd.n = .Array, count
		nd.elem = msg_node(m, v.elem, rsrc, tag, pos, fmt.aprintf("%s[]", name))
		if nd.elem.kind == .Scalar { nd.elem.sc.tag = "" }
		nd.min_bits, nd.max_bits = sat_mul(i64(count), nd.elem.min_bits), sat_mul(i64(count), nd.elem.max_bits)
		nd.height = nd.elem.height
		nd.desc = fmt.aprintf("arr%d(%s)", count, nd.elem.desc)
		return nd
	case ^ast.Union_Type:
		if tag.has_min || tag.has_max || tag.has_q || tag.wrap || tag.norm != 0 || tag.quat != 0 { die("%s: a union takes only the nil tag", pos) }
		if tag.nil_ok && v.kind == .no_nil { die("%s: nil tag on a #no_nil union", pos) }
		if v.poly_params != nil { die("%s: a parametric union", pos) }
		nd.kind = .Union
		nd.nil_ok = tag.nil_ok || v.kind == .maybe
		nd.no_nil = v.kind == .no_nil
		nd.leaf = new_leaf(m, name)
		b: strings.Builder
		fmt.sbprint(&b, "union(")
		for ve in v.variants {
			vt := node_text(rsrc, ve)
			if strings.contains_rune(vt, '.') { die("%s: union variant %s is from another package: wrap it in a struct of this package", pos, vt) }
			vn := msg_node(m, ve, rsrc, Tag{}, pos, fmt.aprintf("%s.(%s)", name, vt))
			append(&nd.variants, vn)
			append(&nd.vtext, vt)
			fmt.sbprintf(&b, "%s;", vn.desc)
		}
		count := len(nd.variants) + (1 if nd.nil_ok else 0)
		if len(nd.variants) == 0 { die("%s: a union with no variants", pos) }
		nd.tag_bits = bit_len(u64(count - 1))
		perm := rng_perm(m.rng, count, m.shuffle)
		for i in 0 ..< len(nd.variants) { append(&nd.tags, u32(perm[i])) }
		if nd.nil_ok { nd.nil_tag = u32(perm[count - 1]) }
		lo, hi := BITS_CAP, i64(0)
		if nd.nil_ok { lo = 0 }
		for vn in nd.variants {
			lo, hi = min(lo, vn.min_bits), max(hi, vn.max_bits)
			nd.height = max(nd.height, vn.height)
		}
		nd.min_bits, nd.max_bits = i64(nd.tag_bits) + lo, sat_add(i64(nd.tag_bits), hi)
		fmt.sbprintf(&b, "nil=%v;tags=%v)", nd.nil_ok, nd.tags[:])
		nd.desc = strings.to_string(b)
		return nd
	case ^ast.Dynamic_Array_Type:
		die("%s: [dynamic]T in a message: use []T with max=N", pos)
	case ^ast.Map_Type, ^ast.Pointer_Type, ^ast.Multi_Pointer_Type, ^ast.Proc_Type, ^ast.Matrix_Type, ^ast.Bit_Field_Type:
		die("%s: type %s is not supported in a message", pos, nd.text)
	}
	nd.kind = .Scalar
	nd.sc = scalar_of(m.d, e, tag, "", nd.text, pos)
	nd.leaf = new_leaf(m, name)
	f := &nd.sc
	bits := f.bits * f.n
	if f.form == .Quat { bits = 2 + 3 * f.bits }
	nd.min_bits, nd.max_bits = i64(bits), i64(bits)
	if m.shuffle {
		nd.off = u32(rng_next(m.rng) % f.steps)
		if f.form == .Quat { nd.idx_off = u32(rng_next(m.rng) & 3) }
	}
	nd.desc = fmt.aprintf("sc(%v %d %d %d %v %v %v %v %d %x off%d %d)", f.form, f.n, f.bits, f.steps, f.min, f.q, f.wrap, f.norm, f.imin, f.valid, nd.off, nd.idx_off)
	return nd
}

msgs_hash :: proc(h: ^u64, m: ^Msgs) {
	fnv(h, fmt.tprintf("messages %d %d;", len(m.top), m.id_bits))
	for s in m.list { fnv(h, s.desc); fnv(h, ";") }
	for s, i in m.top { fnv(h, fmt.tprintf("msg %s %d;", s.name, m.ids[i])) }
}

// ---- Output ----

// The constant expression for the most arena bytes one value of nd takes.
arena_expr :: proc(UP: string, nd: ^Node) -> string {
	switch nd.kind {
	case .Scalar: return ""
	case .String, .Bytes: return fmt.tprintf("%d", nd.max)
	case .Slice:
		inner := arena_expr(UP, nd.elem)
		per := fmt.tprintf("size_of(%s)", nd.elem.text) if inner == "" else fmt.tprintf("(size_of(%s) + %s)", nd.elem.text, inner)
		return fmt.tprintf("%d * %s + align_of(%s) - 1", nd.max, per, nd.elem.text)
	case .Array:
		inner := arena_expr(UP, nd.elem)
		return "" if inner == "" else fmt.tprintf("%d * (%s)", nd.n, inner)
	case .Struct:
		return "" if arena_expr_struct(UP, nd.strukt) == "" else fmt.tprintf("%sMSG_ARENA_%s", UP, nd.strukt.name)
	case .Union:
		parts: [dynamic]string
		for vn in nd.variants { if a := arena_expr(UP, vn); a != "" { append(&parts, a) } }
		return max_of(parts[:])
	}
	return ""
}

arena_expr_struct :: proc(UP: string, s: ^Msg_Struct) -> string {
	parts: [dynamic]string
	for f in s.fields { if a := arena_expr(UP, f.node); a != "" { append(&parts, fmt.tprintf("(%s)", a)) } }
	return strings.join(parts[:], " + ")
}

max_of :: proc(parts: []string) -> string {
	if len(parts) == 0 { return "" }
	if len(parts) == 1 { return parts[0] }
	return fmt.tprintf("max(%s)", strings.join(parts, ", "))
}

flag :: proc(v: bool) -> string { return "true" if v else "false" }

emit_put :: proc(b: ^strings.Builder, m: ^Msgs, W, B, prefix, x: string, nd: ^Node, ind: string) {
	m.tmp += 1
	t := m.tmp
	f := &nd.sc
	switch nd.kind {
	case .Scalar:
		switch f.form {
		case .F32:
			fmt.sbprintfln(b, "%sif !%smput_f32(w, o, ([^]f32)(&%s), %d, %s, %s, %s, %d, %d, %d, %s, %s, %d) {{ return false }}", ind, W, x, f.n, flt(f.min), flt(f.q), flt(1 / f.q), f.steps, f.bits, nd.off, flag(f.wrap), flt(f.norm), nd.leaf)
		case .Int:
			// A u64 past the end of an i64 has to reach the clamp as it is.
			size, signed, _ := int_size(f.src_type)
			v := "u64" if size == 8 && !signed else "i64"
			fmt.sbprintfln(b, "%s%smput_int(w, o, %s(%s), %d, %d, %d, %d, %d)", ind, W, v, x, f.imin, f.steps, f.bits, nd.off, nd.leaf)
		case .Bits:
			_, _, is_int := int_size(f.src_type)
			v := fmt.tprintf("%s(%s)", f.bits_type, x) if is_int else fmt.tprintf("transmute(%s)%s", f.bits_type, x)
			if raw_f32(f) { fmt.sbprintfln(b, "%sif !%sis_finite(f32(%s)) {{ return %smsg_refuse_nan(o, %d) }}", ind, W, x, W, nd.leaf) }
			fmt.sbprintfln(b, "%s%smput_bits(w, u32(%s), 0x%x, %d, %d, %d)", ind, W, v, f.valid, f.bits, nd.off, nd.leaf)
		case .Quat:
			fmt.sbprintfln(b, "%sif !%smput_quat(w, o, ([^]f32)(&%s), %d, %d, %d, %d) {{ return false }}", ind, W, x, f.bits, nd.off, nd.idx_off, nd.leaf)
		}
	case .String:
		fmt.sbprintfln(b, "%sif !%smput_str(w, o, %s, %d, %d, %d) {{ return false }}", ind, W, x, nd.max, nd.len_bits, nd.leaf)
	case .Bytes:
		fmt.sbprintfln(b, "%sif !%smput_bytes(w, o, (^[]u8)(&%s)^, %d, %d, %d) {{ return false }}", ind, W, x, nd.max, nd.len_bits, nd.leaf)
	case .Slice:
		fmt.sbprintfln(b, "%sif !%smput_len(w, o, len(%s), %d, %d, %d) {{ return false }}", ind, W, x, nd.max, nd.len_bits, nd.leaf)
		fmt.sbprintfln(b, "%sfor &e%d in %s {{", ind, t, x)
		emit_put(b, m, W, B, prefix, fmt.tprintf("e%d", t), nd.elem, fmt.tprintf("%s\t", ind))
		fmt.sbprintfln(b, "%s}}", ind)
	case .Array:
		fmt.sbprintfln(b, "%sfor &e%d in %s {{", ind, t, x)
		emit_put(b, m, W, B, prefix, fmt.tprintf("e%d", t), nd.elem, fmt.tprintf("%s\t", ind))
		fmt.sbprintfln(b, "%s}}", ind)
	case .Struct:
		fmt.sbprintfln(b, "%sif !%smput_%s(w, o, &%s) {{ return false }}", ind, prefix, nd.strukt.name, x)
	case .Union:
		fmt.sbprintfln(b, "%sswitch &v%d in %s {{", ind, t, x)
		for vn, i in nd.variants {
			fmt.sbprintfln(b, "%scase %s:", ind, nd.vtext[i])
			fmt.sbprintfln(b, "%s\t%smput_tag(w, %d, %d)", ind, W, nd.tags[i], nd.tag_bits)
			emit_put(b, m, W, B, prefix, fmt.tprintf("v%d", t), vn, fmt.tprintf("%s\t", ind))
		}
		if !nd.no_nil {
			fmt.sbprintfln(b, "%scase:", ind)
			if nd.nil_ok {
				fmt.sbprintfln(b, "%s\t%smput_tag(w, %d, %d)", ind, W, nd.nil_tag, nd.tag_bits)
			} else {
				fmt.sbprintfln(b, "%s\treturn %smsg_refuse_nil(o, %d)", ind, W, nd.leaf)
			}
		}
		fmt.sbprintfln(b, "%s}}", ind)
	}
}

emit_get :: proc(b: ^strings.Builder, m: ^Msgs, W, B, prefix, x: string, nd: ^Node, ind: string) {
	m.tmp += 1
	t := m.tmp
	f := &nd.sc
	switch nd.kind {
	case .Scalar:
		switch f.form {
		case .F32:
			fmt.sbprintfln(b, "%sif !%smget_f32(r, ([^]f32)(&%s), %d, %s, %s, %d, %d, %d, %s) {{ return .Range }}", ind, W, x, f.n, flt(f.min), flt(f.q), f.steps, f.bits, nd.off, flt(f.norm))
		case .Int:
			fmt.sbprintfln(b, "%sv%d, ok%d := %smget_int(r, %d, %d, %d, %d)", ind, t, t, W, f.imin, f.steps, f.bits, nd.off)
			fmt.sbprintfln(b, "%sif !ok%d {{ return .Range }}", ind, t)
			fmt.sbprintfln(b, "%s%s = auto_cast v%d", ind, x, t)
		case .Bits:
			fmt.sbprintfln(b, "%s(^%s)(&%s)^ = %s(%smget_bits(r, %d, %d))", ind, f.bits_type, x, f.bits_type, W, f.bits, nd.off)
			if raw_f32(f) { fmt.sbprintfln(b, "%sif !%sis_finite(f32(%s)) {{ return .Range }}", ind, W, x) }
		case .Quat:
			fmt.sbprintfln(b, "%sif !%smget_quat(r, ([^]f32)(&%s), %d, %d, %d) {{ return .Quat }}", ind, W, x, f.bits, nd.off, nd.idx_off)
		}
	case .String:
		fmt.sbprintfln(b, "%sif f%d := %smget_str(r, a, &%s, %d, %d); f%d != .None {{ return f%d }}", ind, t, W, x, nd.max, nd.len_bits, t, t)
	case .Bytes:
		fmt.sbprintfln(b, "%sif f%d := %smget_bytes(r, a, (^[]u8)(&%s), %d, %d); f%d != .None {{ return f%d }}", ind, t, W, x, nd.max, nd.len_bits, t, t)
	case .Slice:
		fmt.sbprintfln(b, "%sif f%d := %smget_slice(r, a, &%s, %d, %d, %d); f%d != .None {{ return f%d }}", ind, t, W, x, nd.max, nd.len_bits, nd.elem.min_bits, t, t)
		fmt.sbprintfln(b, "%sfor &e%d in %s {{", ind, t, x)
		emit_get(b, m, W, B, prefix, fmt.tprintf("e%d", t), nd.elem, fmt.tprintf("%s\t", ind))
		fmt.sbprintfln(b, "%s}}", ind)
	case .Array:
		fmt.sbprintfln(b, "%sfor &e%d in %s {{", ind, t, x)
		emit_get(b, m, W, B, prefix, fmt.tprintf("e%d", t), nd.elem, fmt.tprintf("%s\t", ind))
		fmt.sbprintfln(b, "%s}}", ind)
	case .Struct:
		fmt.sbprintfln(b, "%sif f%d := %smget_%s(r, &%s, a); f%d != .None {{ return f%d }}", ind, t, prefix, nd.strukt.name, x, t, t)
	case .Union:
		fmt.sbprintfln(b, "%sswitch %smget_tag(r, %d) {{", ind, W, nd.tag_bits)
		for vn, i in nd.variants {
			fmt.sbprintfln(b, "%scase %d:", ind, nd.tags[i])
			fmt.sbprintfln(b, "%s\tv%d: %s", ind, t, nd.vtext[i])
			emit_get(b, m, W, B, prefix, fmt.tprintf("v%d", t), vn, fmt.tprintf("%s\t", ind))
			fmt.sbprintfln(b, "%s\t%s = v%d", ind, x, t)
		}
		if nd.nil_ok {
			fmt.sbprintfln(b, "%scase %d:", ind, nd.nil_tag)
			fmt.sbprintfln(b, "%s\t%s = nil", ind, x)
		}
		fmt.sbprintfln(b, "%scase:", ind)
		fmt.sbprintfln(b, "%s\treturn .Tag", ind)
		fmt.sbprintfln(b, "%s}}", ind)
	}
}

// The wire-ordered fields of a struct.
wire_fields :: proc(s: ^Msg_Struct) -> []Msg_Field {
	out := make([]Msg_Field, len(s.fields), context.temp_allocator)
	for i in 0 ..< len(s.fields) {
		fi := -1
		for o, j in s.order { if o == i { fi = j } }
		out[i] = s.fields[fi]
	}
	return out
}

// A struct of ranged f32s (with no norm bound), ints and raw bits, two lanes or more, gets fast
// paths in front of its field-by-field put and get. fs is its fields in wire order, total its bits.
fixed_width :: proc(s: ^Msg_Struct) -> (fs: []Msg_Field, total: int, ok: bool) {
	fs = wire_fields(s)
	lanes := 0
	for f in fs {
		nd := f.node
		if nd.kind != .Scalar { return }
		sc := &nd.sc
		switch sc.form {
		case .F32:
			if sc.norm > 0 { return }
		case .Int, .Bits:
		case .Quat:
			return
		}
		if sc.bits > 32 { return }
		total += sc.n * sc.bits
		lanes += sc.n
	}
	return fs, total, lanes >= 2
}

// The put fast path: each lane to its wire form, the checks ORed into one branch, the lanes packed
// into words of 64 bits at most, one put_wide each. On a failed check it falls through to the
// field-by-field put, which clamps or refuses and logs, from the same writer.
emit_put_fast :: proc(b: ^strings.Builder, m: ^Msgs, W, B: string, s: ^Msg_Struct) {
	fs, _, ok := fixed_width(s)
	if !ok { return }
	fmt.sbprintln(b, "\t{")
	bads := make([dynamic]string, context.temp_allocator)
	words := make([dynamic]string, context.temp_allocator)
	widths := make([dynamic]int, context.temp_allocator)
	word := make([dynamic]string, context.temp_allocator)
	at, k := 0, 0
	for f in fs {
		sc := &f.node.sc
		x := fmt.tprintf("m.%s", f.name)
		for c in 0 ..< sc.n {
			if at + sc.bits > 64 {
				append(&words, strings.join(word[:], " | ", context.temp_allocator))
				append(&widths, at)
				clear(&word)
				at = 0
			}
			lane := x if sc.n == 1 else fmt.tprintf("%s[%d]", x, c)
			switch sc.form {
			case .F32:
				fmt.sbprintfln(b, "\t\tk%d, b%d := %smq_f32(f32(%s), %s, %s, %d, %d, %s)", k, k, W, lane, flt(sc.min), flt(1 / sc.q), sc.steps, f.node.off, flag(sc.wrap))
				append(&bads, fmt.tprintf("b%d", k))
			case .Int:
				fmt.sbprintfln(b, "\t\tk%d, b%d := %smq_int(i64(%s), %d, %d, %d)", k, k, W, x, sc.imin, sc.steps, f.node.off)
				append(&bads, fmt.tprintf("b%d", k))
			case .Bits:
				_, _, is_int := int_size(sc.src_type)
				v := fmt.tprintf("%s(%s)", sc.bits_type, x) if is_int else fmt.tprintf("transmute(%s)%s", sc.bits_type, x)
				fmt.sbprintfln(b, "\t\tk%d := %smq_bits(u32(%s), 0x%x, %d)", k, W, v, sc.valid, f.node.off)
				if raw_f32(sc) {
					fmt.sbprintfln(b, "\t\tb%d := !%sis_finite(f32(%s))", k, W, x)
					append(&bads, fmt.tprintf("b%d", k))
				}
			case .Quat:
			}
			append(&word, fmt.tprintf("k%d", k) if at == 0 else fmt.tprintf("k%d << %d", k, at))
			at += sc.bits
			k += 1
		}
	}
	append(&words, strings.join(word[:], " | ", context.temp_allocator))
	append(&widths, at)
	if len(bads) > 0 {
		fmt.sbprintfln(b, "\t\tif !(%s) {{", strings.join(bads[:], " | ", context.temp_allocator))
	} else {
		fmt.sbprintln(b, "\t\t{")
	}
	for wd, i in words { fmt.sbprintfln(b, "\t\t\t%sput_wide(w, %s, %d)", B, wd, widths[i]) }
	fmt.sbprintln(b, "\t\t\treturn true\n\t\t}\n\t}")
}

// The get fast path: one end check, 57-bit windows with constant shifts, the range checks ORed
// into one branch. On a failed check it falls through to the field-by-field get, which reads from
// the same position and refuses exactly the same inputs.
emit_get_fast :: proc(b: ^strings.Builder, m: ^Msgs, W: string, s: ^Msg_Struct) {
	fs, total, ok := fixed_width(s)
	if !ok { return }
	WIN :: 57
	fmt.sbprintfln(b, "\tif p := r.pos; (p + %d) >> 3 + 8 <= len(r.buf) {{", total)
	base, at, win, k := 0, 0, -1, 0
	bads := make([dynamic]string, context.temp_allocator)
	for f in fs {
		sc := &f.node.sc
		steps := sc.steps if sc.form != .Bits else u64(1) << uint(sc.bits)
		for _ in 0 ..< sc.n {
			if win < 0 || at + sc.bits > WIN {
				win += 1
				base += at
				at = 0
				if base == 0 {
					fmt.sbprintfln(b, "\t\tw%d := %smwin(r.buf, p)", win, W)
				} else {
					fmt.sbprintfln(b, "\t\tw%d := %smwin(r.buf, p + %d)", win, W, base)
				}
			}
			// A power-of-two range covers every pattern of its bits: nothing to check.
			bad := "_"
			if steps & (steps - 1) != 0 {
				bad = fmt.tprintf("b%d", k)
				append(&bads, bad)
			}
			fmt.sbprintfln(b, "\t\tk%d, %s := %smfield(w%d, %d, %d, %d, %d)", k, bad, W, win, at, sc.bits, f.node.off, steps)
			if raw_f32(sc) {
				fmt.sbprintfln(b, "\t\tb%d := !%sis_finite(transmute(f32)k%d)", k, W, k)
				append(&bads, fmt.tprintf("b%d", k))
			}
			at += sc.bits
			k += 1
		}
	}
	if len(bads) > 0 {
		fmt.sbprintfln(b, "\t\tif !(%s) {{", strings.join(bads[:], " | ", context.temp_allocator))
	} else {
		fmt.sbprintln(b, "\t\t{")
	}
	k = 0
	for f in fs {
		sc := &f.node.sc
		x := fmt.tprintf("m.%s", f.name)
		switch sc.form {
		case .F32:
			if sc.n == 1 {
				fmt.sbprintfln(b, "\t\t\t%s = auto_cast %sdequant_f32(k%d, %s, %s)", x, W, k, flt(sc.min), flt(sc.q))
			} else {
				for c in 0 ..< sc.n {
					fmt.sbprintfln(b, "\t\t\t%s[%d] = auto_cast %sdequant_f32(k%d, %s, %s)", x, c, W, k + c, flt(sc.min), flt(sc.q))
				}
			}
		case .Int:
			fmt.sbprintfln(b, "\t\t\t%s = auto_cast (i64(k%d) + %d)", x, k, sc.imin)
		case .Bits:
			fmt.sbprintfln(b, "\t\t\t(^%s)(&%s)^ = %s(k%d)", sc.bits_type, x, sc.bits_type, k)
		case .Quat:
		}
		k += sc.n
	}
	fmt.sbprintfln(b, "\t\t\tr.pos = p + %d", total)
	fmt.sbprintln(b, "\t\t\treturn .None\n\t\t}\n\t}")
}

// The #asserts that a message struct is still the one the file was generated from.
emit_msg_asserts :: proc(b: ^strings.Builder, m: ^Msgs) {
	for s in m.list {
		fmt.sbprintfln(b, "#assert(intrinsics.type_struct_field_count(%s) == %d, \"%s changed: rerun tools/codecgen\")", s.name, len(s.fields), s.name)
		for f, i in s.fields {
			fmt.sbprintfln(b, "#assert(intrinsics.type_field_index_of(%s, %q) == %d, \"%s changed: rerun tools/codecgen\")", s.name, f.name, i, s.name)
			if !strings.contains_rune(f.text, '.') {
				fmt.sbprintfln(b, "#assert(type_of(%s{{}}.%s) == %s, \"%s changed: rerun tools/codecgen\")", s.name, f.name, f.text, s.name)
			} else if f.node.kind == .Scalar && (f.node.sc.form == .F32 || f.node.sc.form == .Quat) {
				fmt.sbprintfln(b, "#assert(size_of(intrinsics.type_field_type(%s, %q)) == size_of([%d]f32), \"%s changed: rerun tools/codecgen\")", s.name, f.name, f.node.sc.n, s.name)
			}
		}
	}
}

// The tag checks inside the codec constructor.
emit_msg_tag_checks :: proc(b: ^strings.Builder, m: ^Msgs) {
	for s in m.list {
		for f in s.fields {
			fmt.sbprintfln(b, "\tif string(reflect.struct_field_by_name(%s, %q).tag) != `%s` {{", s.name, f.name, f.tag)
			fmt.sbprintfln(b, "\t\tif log != nil {{ log(.Error, \"wire: %s.%s's tag changed since tools/codecgen ran: rerun it\") }}", s.name, f.name)
			fmt.sbprintln(b, "\t\treturn {}, false")
			fmt.sbprintln(b, "\t}")
		}
	}
}

msg_type_name :: proc(prefix: string) -> string {
	if prefix == "" { return "Msg" }
	return fmt.tprintf("%s%sMsg", strings.to_upper(prefix[:1]), prefix[1:])
}

emit_msgs :: proc(b: ^strings.Builder, m: ^Msgs, W, B, prefix: string) {
	UP := strings.to_upper(prefix)
	T := msg_type_name(prefix)
	fmt.sbprintln(b, "// ---- Messages ----\n")
	fmt.sbprintfln(b, "// Every --message type. Decode fills a []%s in arrival order; strings and slices in it point", T)
	fmt.sbprintln(b, "// into the caller's codec.Msg_Arena and live until it is reset.")
	// One message type: a plain union, as Odin's #no_nil needs two variants; nil is refused.
	fmt.sbprintf(b, "%s :: union %s{{", T, "#no_nil " if len(m.top) > 1 else "")
	for s, i in m.top { fmt.sbprintf(b, "%s%s", ", " if i > 0 else "", s.name) }
	fmt.sbprintln(b, "}\n")
	fmt.sbprintfln(b, "%sMSG_ID_BITS :: %d", UP, m.id_bits)
	fmt.sbprintfln(b, "#assert(%sMSG_MAX_BYTES == %d, \"codec.MSG_MAX_BYTES changed: rebuild tools/codecgen\")", W, MSG_MAX_BYTES)
	sizes: [dynamic]string
	for s in m.list {
		if a := arena_expr_struct(UP, s); a != "" { fmt.sbprintfln(b, "%sMSG_ARENA_%s :: %s", UP, s.name, a) }
	}
	tops: [dynamic]string
	for s in m.top {
		if arena_expr_struct(UP, s) != "" { append(&tops, fmt.tprintf("%sMSG_ARENA_%s", UP, s.name)) }
		append(&sizes, fmt.tprintf("size_of(%s)", s.name))
	}
	fmt.sbprintln(b, "// The most arena bytes one message takes.")
	fmt.sbprintfln(b, "%sMSG_MAX_ARENA :: %s", UP, max_of(tops[:]) if len(tops) > 0 else "0")
	// A batch of at most MSG_BATCH_BYTES: each element of a string, []u8 or slice takes at least its
	// min bits, so a node's entries in the batch are at most its bits over that; each slice's
	// alignment costs at most align - 1 per length on the wire.
	terms: [dynamic]string
	for nd in m.arena_nodes {
		switch nd.kind {
		case .String, .Bytes:
			append(&terms, fmt.tprintf("%sMSG_BATCH_BYTES", W))
		case .Slice:
			append(&terms, fmt.tprintf("(%sMSG_BATCH_BYTES * 8 / %d) * size_of(%s)", W, nd.elem.min_bits, nd.elem.text))
			append(&terms, fmt.tprintf("(%sMSG_BATCH_BYTES * 8 / %d) * (align_of(%s) - 1)", W, nd.len_bits, nd.elem.text))
		case .Scalar, .Array, .Struct, .Union:
		}
	}
	fmt.sbprintln(b, "// The arena one decoded batch can need: a batch of MSG_BATCH_BYTES, or one message alone.")
	fmt.sbprintfln(b, "%sMSG_ARENA :: max(%sMSG_MAX_ARENA, %s)\n", UP, UP, strings.join(terms[:], " + ") if len(terms) > 0 else "0")

	for s in m.list {
		fmt.sbprintfln(b, "@(private = \"file\")\n%smput_%s :: #force_inline proc(w: ^%sWriter, o: ^%sMsg_Out, m: ^%s) -> bool {{", prefix, s.name, B, W, s.name)
		emit_put_fast(b, m, W, B, s)
		for i in 0 ..< len(s.fields) {
			fi := -1
			for o, j in s.order { if o == i { fi = j } }
			f := s.fields[fi]
			emit_put(b, m, W, B, prefix, fmt.tprintf("m.%s", f.name), f.node, "\t")
		}
		fmt.sbprintln(b, "\treturn true\n}\n")
		fmt.sbprintfln(b, "@(private = \"file\")\n%smget_%s :: #force_inline proc(r: ^%sReader, m: ^%s, a: ^%sMsg_Arena) -> %sFault {{", prefix, s.name, B, s.name, W, W)
		emit_get_fast(b, m, W, s)
		for i in 0 ..< len(s.fields) {
			fi := -1
			for o, j in s.order { if o == i { fi = j } }
			f := s.fields[fi]
			emit_get(b, m, W, B, prefix, fmt.tprintf("m.%s", f.name), f.node, "\t")
		}
		fmt.sbprintln(b, "\treturn .None\n}\n")
	}

	// The writer and reader are copied to locals for the whole message: through o or r, every store
	// into the packet or the message might alias them, and they would go to memory on each field.
	fmt.sbprintfln(b, "@(private = \"file\")\n%smsg_put_any :: proc(o: ^%sMsg_Out, msg: rawptr) -> bool {{", prefix, W)
	fmt.sbprintfln(b, "\tw: %sWriter\n\tstaged, ok: bool", B)
	fmt.sbprintfln(b, "\tswitch &v in (^%s)(msg)^ {{", T)
	for s, i in m.top {
		fmt.sbprintfln(b, "\tcase %s:", s.name)
		// The bound: the flag bit, the id and the most bits the fields take.
		fmt.sbprintfln(b, "\t\tw, staged = %smsg_begin(o, %d)", W, 1 + m.id_bits + int(s.max_bits))
		fmt.sbprintfln(b, "\t\t%smput_tag(&w, %d, %d)", W, m.ids[i], m.id_bits)
		fmt.sbprintfln(b, "\t\tok = %smput_%s(&w, o, &v)", prefix, s.name)
	}
	if len(m.top) == 1 { fmt.sbprintfln(b, "\tcase:\n\t\tok = %smsg_refuse_nil(o, -1)", W) }
	fmt.sbprintfln(b, "\t}}\n\treturn %smsg_end(o, w, staged, ok)\n}}\n", W)
	fmt.sbprintfln(b, "@(private = \"file\")\n%smsg_get_any :: proc(rp: ^%sReader, out: rawptr, a: ^%sMsg_Arena) -> %sFault {{", prefix, B, W, W)
	fmt.sbprintfln(b, "\tr := rp^\n\tf := %sFault.Id\n\to := (^%s)(out)", W, T)
	fmt.sbprintfln(b, "\tswitch %smget_tag(&r, %d) {{", W, m.id_bits)
	for s, i in m.top {
		fmt.sbprintfln(b, "\tcase %d:", m.ids[i])
		fmt.sbprintfln(b, "\t\to^ = %s{{}}", s.name)
		fmt.sbprintfln(b, "\t\tf = %smget_%s(&r, &o^.(%s), a)", prefix, s.name, s.name)
	}
	fmt.sbprintln(b, "\t}\n\trp^ = r\n\treturn f\n}\n")

	fmt.sbprintfln(b, "@(private = \"file\")\n%smsg_leaves := [?]string{{", prefix)
	for l in m.leaves { fmt.sbprintfln(b, "\t%q,", l) }
	fmt.sbprintln(b, "}\n")

	fmt.sbprintf(b, "@(private = \"file\")\n%smsg_names := [%d]string{{", prefix, 1 << uint(m.id_bits))
	for t, i in m.top { fmt.sbprintf(b, "%s%d = %q", ", " if i > 0 else "", m.ids[i], t.name) }
	fmt.sbprintln(b, "}\n")

	fmt.sbprintln(b, "// Queues m on o's open batch (codec.msg_put). False, and an error logged, when it was refused.")
	fmt.sbprintfln(b, "%smsg_put :: proc(o: ^%sMsg_Out, m: %s) -> bool {{", prefix, W, T)
	fmt.sbprintln(b, "\tm := m")
	fmt.sbprintfln(b, "\treturn %smsg_put(o, &m)", W)
	fmt.sbprintln(b, "}\n")
	fmt.sbprintln(b, "// Decodes one batch into out (codec.msg_decode).")
	fmt.sbprintfln(b, "%smsg_decode :: proc(c: ^%sCodec, data: []u8, out: []%s, a: ^%sMsg_Arena, st: ^%sMsg_Stats) -> (n: int, f: %sFault) {{", prefix, W, T, W, W, W)
	fmt.sbprintfln(b, "\treturn %smsg_decode(c, data, raw_data(out), len(out), a, st)", W)
	fmt.sbprintln(b, "}\n")
	// The one-variant-dominates note.
	note_sizes(m)
}

// About the in-memory bytes of one value, for the note below: each slot of a []Msg is the size of
// the largest message.
est_size :: proc(nd: ^Node) -> i64 {
	switch nd.kind {
	case .Scalar: return i64(nd.sc.n * (4 if nd.sc.form == .F32 || nd.sc.form == .Quat else max(nd.sc.size, 1)))
	case .String, .Bytes, .Slice: return 16
	case .Array: return sat_mul(i64(nd.n), est_size(nd.elem))
	case .Struct: return est_struct(nd.strukt)
	case .Union:
		hi := i64(0)
		for vn in nd.variants { hi = max(hi, est_size(vn)) }
		return hi + 8
	}
	return 0
}

est_struct :: proc(s: ^Msg_Struct) -> i64 {
	t := i64(0)
	for f in s.fields { t = sat_add(t, est_size(f.node)) }
	return t
}

// Prints a note when one message type is over 4x the size of the next largest: every slot of the
// decode's []Msg is as large as the largest, so a big rare message is better sent as a []u8 field
// or split.
note_sizes :: proc(m: ^Msgs) {
	if len(m.top) < 2 { return }
	big, second, at := i64(0), i64(0), 0
	for s, i in m.top {
		z := est_struct(s)
		if z > big { big, second, at = z, big, i } else if z > second { second = z }
	}
	// Below a cache line a slot costs nothing worth noting.
	if big > 4 * second && big >= 64 {
		fmt.eprintfln("codecgen: note: message %s is about %d bytes, over 4x the next largest (%d): every []Msg slot takes its size", m.top[at].name, big, second)
	}
}

msg_table_entry :: proc(b: ^strings.Builder, m: ^Msgs, W, prefix: string) {
	UP := strings.to_upper(prefix)
	fmt.sbprintfln(b, "\tc.msgs = %sMsg_Table{{count = %d, id_bits = %d, put = %smsg_put_any, get = %smsg_get_any, leaf_names = %smsg_leaves[:], names = %smsg_names[:], stride = size_of(%s), arena = %sMSG_ARENA}}", W, len(m.top), m.id_bits, prefix, prefix, prefix, prefix, msg_type_name(prefix), UP)
}
