#+private
package godot

import "base:runtime"
import gde "../gdextension"

// `str_to_var` in house: VariantParser::parse of core/variant/variant_parser.cpp over a
// StreamString, which Godot 4.7-stable and 4.8 read alike. The stream gives each character as it is,
// a NUL included, and then 0 with its end-of-file flag set; one character is pushed back in `saved`,
// where 0 means none, so a NUL that ends a token is dropped, as the engine's stream drops it. Only
// the first value is read: the text after it is never looked at.
//
// Tokens follow get_token: whitespace is anything up to ' ', ';' starts a comment to the end of the
// line, '#' and the hex digits after it are a Color through Color::html, '"' a String and '&"' or
// '@"' a StringName with the escapes \b \t \n \f \r \uXXXX \UXXXXXX and any other character after
// '\' as itself, UTF-16 surrogate escapes paired. A number is an int unless it has a '.' or an
// exponent: an int reads as String::to_int, which wraps a value that passes INT64_MAX only on the
// last digit, and a float as String::to_float (`runes_parse_float`). Values follow parse_value: the
// words true, false, null, nil, inf, -inf, inf_neg and nan; the constructors of the math types, Color,
// NodePath, RID, Signal, Callable and the packed arrays under their current and old names, their
// numbers converted to the element type as a Variant converts; base64 or numbers for a
// PackedByteArray; Arrays and Dictionaries, a later key the same as an earlier one setting its value.
//
// Left to the engine, which reads the whole text again: any text the engine fails to parse, whose
// partial value it decides; a string character the engine's append prints an error for (0, a lone
// surrogate, past U+10FFFF); an int with a digit past INT64_MAX / 10, and a float whose exponent the
// engine clips with a warning; a '#' color Color::html refuses; base64 the engine's ascii() changes
// or mbedtls refuses; a float outside the range of an int32, a byte or a RID, whose cast the engine
// leaves undefined; a NodePath `node_path_parsed` leaves to the engine; Object, Resource,
// SubResource, ExtResource and typed Array and Dictionary constructors; Arrays and Dictionaries
// nested past VAR_PARSE_MOST_DEPTH; and any text when a String, StringName, Array, Dictionary,
// packed array or NodePath layout is unproven.

// How deep Arrays and Dictionaries nest before the engine reads the text. The engine has no bound;
// this one keeps the recursion off the end of the stack.
VAR_PARSE_MOST_DEPTH :: 256

// How many numbers a constructor holds on the stack before it moves to the heap.
VAR_PARSE_STACK_NUMS :: 16

Var_Token :: enum u8 {
	EOF, CURLY_OPEN, CURLY_CLOSE, BRACKET_OPEN, BRACKET_CLOSE, PAREN_OPEN, PAREN_CLOSE,
	COLON, COMMA, PERIOD, EQUAL, IDENTIFIER, STRING, STRING_NAME, NUMBER, COLOR,
}

// A number token: `x` when `float`, else `n`.
Var_Num :: struct {
	x:     f64,
	n:     i64,
	float: bool,
}

// The stream and the token last read. `str` is the String of a STRING or STRING_NAME token, owned
// here until a consumer takes it; `word` is an IDENTIFIER's characters, a slice of `chars`.
Var_Parse :: struct {
	chars: []rune,
	at:    int,
	saved: rune,
	eof:   bool,
	kind:  Var_Token,
	num:   Var_Num,
	color: Color,
	word:  []rune,
	str:   String,
}

// The numbers of a constructor, on the stack until they outgrow it.
Var_Nums :: struct {
	at, cap: int,
	heap:    [^]Var_Num,
	stack:   [VAR_PARSE_STACK_NUMS]Var_Num,
}

// `str_to_var(string)`, which the caller destroys.
variant_utility_str_to_var :: proc "contextless" (string_: String) -> Variant {
	s := string_
	known := string_layout_known && name_layout_known && array_layout_known && dict_layout_known
	if !known || !packed_layout_known || !node_path_layout_known { return engine_str_to_var(&s) }
	p := Var_Parse{chars = string_read(&s)}
	out: Variant
	ok := var_token(&p) && (p.kind == .EOF || var_value(&p, &out, 0))
	string_release(&p.str)
	if ok { return out }
	return engine_str_to_var(&s)
}

// str_to_var through the engine.
@(cold)
engine_str_to_var :: proc "contextless" (s: ^String) -> (out: Variant) {
	@(static) fn_word: gde.PtrUtilityFunction
	fn := utility_function_once(&fn_word, "str_to_var", 1891498491)
	args := [1]gde.ConstTypePtr{s}
	fn(&out, &args[0], 1)
	return
}

// Stream::get_char.
var_char :: #force_inline proc "contextless" (p: ^Var_Parse) -> rune {
	if p.at >= len(p.chars) {
		p.eof = true
		return 0
	}
	c := p.chars[p.at]
	p.at += 1
	return c
}

// Where the token ends that the character last read stopped: before it, unless the stream ended.
var_end :: #force_inline proc "contextless" (p: ^Var_Parse) -> int { return p.at if p.eof else p.at - 1 }

var_hex :: #force_inline proc "contextless" (c: rune) -> i32 {
	switch c {
	case '0' ..= '9': return i32(c - '0')
	case 'a' ..= 'f': return i32(c - 'a') + 10
	case 'A' ..= 'F': return i32(c - 'A') + 10
	}
	return -1
}

var_alpha :: #force_inline proc "contextless" (c: rune) -> bool {
	return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c == '_'
}

// Whether String's append takes `c` without printing an error.
var_char_fits :: #force_inline proc "contextless" (c: u32) -> bool {
	return c != 0 && c & 0xfffff800 != 0xd800 && c <= 0x10ffff
}

// get_token: the next token in `p`, false where the engine fails. Gives up the String of the token
// before it that no consumer took.
var_token :: proc "contextless" (p: ^Var_Parse) -> bool {
	string_release(&p.str)
	p.str = {}
	for _ in 0 ..= len(p.chars) + 1 {
		c: rune
		if p.saved != 0 {
			c, p.saved = p.saved, 0
		} else {
			c = var_char(p)
			if p.eof { p.kind = .EOF; return true }
		}
		switch c {
		case 0:   p.kind = .EOF
		case '{': p.kind = .CURLY_OPEN
		case '}': p.kind = .CURLY_CLOSE
		case '[': p.kind = .BRACKET_OPEN
		case ']': p.kind = .BRACKET_CLOSE
		case '(': p.kind = .PAREN_OPEN
		case ')': p.kind = .PAREN_CLOSE
		case ':': p.kind = .COLON
		case ',': p.kind = .COMMA
		case '.': p.kind = .PERIOD
		case '=': p.kind = .EQUAL
		case ';':
			for _ in 0 ..= len(p.chars) {
				ch := var_char(p)
				if p.eof { p.kind = .EOF; return true }
				if ch == '\n' { break }
			}
			continue
		case '#': return var_color(p)
		case '&', '@':
			if var_char(p) != '"' { return false }
			return var_string(p, .STRING_NAME)
		case '"': return var_string(p, .STRING)
		case:
			if u32(c) <= 32 { continue }
			return var_word(p, c)
		}
		return true
	}
	return false
}

// A '#' color: the hex digits after it, through Color::html.
var_color :: proc "contextless" (p: ^Var_Parse) -> bool {
	start := p.at - 1
	for _ in 0 ..= len(p.chars) {
		ch := var_char(p)
		if p.eof { p.kind = .EOF; return true }
		if var_hex(ch) < 0 {
			p.saved = ch
			break
		}
	}
	text := p.chars[start:p.at - 1]
	if !html_valid(text) { return false }
	p.color, p.kind = html_parse(text), .COLOR
	return true
}

// A string after its '"'. Text with no escape and every character one append takes is copied in one
// go; any other is read a character at a time.
var_string :: proc "contextless" (p: ^Var_Parse, kind: Var_Token) -> bool {
	end := p.at
	for ; end < len(p.chars); end += 1 {
		c := p.chars[end]
		if c == '"' || c == '\\' || !var_char_fits(u32(c)) { break }
	}
	if end == len(p.chars) || p.chars[end] != '"' && p.chars[end] != '\\' { return false }
	if p.chars[end] == '\\' {
		if !var_string_escaped(p) { return false }
	} else {
		if end > p.at { string_fill(&p.str, p.chars[p.at:end]) }
		p.at = end + 1
	}
	p.kind = kind
	return true
}

var_string_escaped :: proc "contextless" (p: ^Var_Parse) -> bool {
	t: Text = ---
	t.at, t.cap, t.heap = 0, TEXT_STACK, nil
	prev: u32
	ok := false
	for _ in 0 ..= len(p.chars) {
		ch := var_char(p)
		if ch == 0 { break }
		if ch == '"' {
			ok = prev == 0
			break
		}
		c := u32(ch)
		if ch == '\\' {
			good: bool
			c, good = var_escape(p)
			if !good { break }
			if c & 0xfffffc00 == 0xd800 {
				if prev != 0 { break }
				prev = c
				continue
			}
			if c & 0xfffffc00 == 0xdc00 {
				if prev == 0 { break }
				c = (prev << 10) + c - ((0xd800 << 10) + 0xdc00 - 0x10000)
				prev = 0
			}
		}
		if prev != 0 || !var_char_fits(c) { break }
		text_room(&t, 1)[0] = rune(c)
		t.at += 1
	}
	if !ok {
		if t.heap != nil { runtime.heap_free(t.heap) }
		return false
	}
	p.str = text_string(&t)
	return true
}

// The character an escape after its '\' stands for.
var_escape :: proc "contextless" (p: ^Var_Parse) -> (u32, bool) {
	next := var_char(p)
	switch next {
	case 0:   return 0, false
	case 'b': return 8, true
	case 't': return 9, true
	case 'n': return 10, true
	case 'f': return 12, true
	case 'r': return 13, true
	case 'u', 'U':
		res: u32
		for _ in 0 ..< (6 if next == 'U' else 4) {
			d := var_hex(var_char(p))
			if d < 0 { return 0, false }
			res = res << 4 | u32(d)
		}
		return res, true
	}
	return u32(next), true
}

// A number or an identifier, each with the '-' before it, from its first character `c`.
var_word :: proc "contextless" (p: ^Var_Parse, c: rune) -> bool {
	c := c
	start := p.at - 1
	if c == '-' { c = var_char(p) }
	if c >= '0' && c <= '9' { return var_number(p, start, c) }
	if !var_alpha(c) { return false }
	for _ in 0 ..= len(p.chars) {
		c = var_char(p)
		if !var_alpha(c) && !(c >= '0' && c <= '9') { break }
	}
	p.saved = c
	p.word, p.kind = p.chars[start:var_end(p)], .IDENTIFIER
	return true
}

Var_Reading :: enum u8 { INT, DEC, EXP, DONE }

var_number :: proc "contextless" (p: ^Var_Parse, start: int, c: rune) -> bool {
	c := c
	reading := Var_Reading.INT
	exp_sign, exp_beg, float := false, false, false
	for _ in 0 ..= len(p.chars) {
		digit := c >= '0' && c <= '9'
		switch reading {
		case .INT:
			if c == '.' { reading, float = .DEC, true }
			else if c == 'e' || c == 'E' { reading, float = .EXP, true }
			else if !digit { reading = .DONE }
		case .DEC:
			if c == 'e' || c == 'E' { reading = .EXP }
			else if !digit { reading = .DONE }
		case .EXP:
			if digit { exp_beg = true }
			else if (c == '-' || c == '+') && !exp_sign && !exp_beg { exp_sign = true }
			else { reading = .DONE }
		case .DONE:
		}
		if reading == .DONE { break }
		c = var_char(p)
	}
	p.saved = c
	text := p.chars[start:var_end(p)]
	p.kind = .NUMBER
	if float {
		clipped: bool
		p.num.x, clipped = runes_parse_float(text)
		p.num.float = true
		return !clipped
	}
	return var_int(p, text)
}

// String::to_int of an int's characters, an optional '-' and digits. A digit past INT64_MAX / 10
// is where the engine prints its error; a value that passes INT64_MAX on the last digit wraps.
var_int :: proc "contextless" (p: ^Var_Parse, text: []rune) -> bool {
	neg := text[0] == '-'
	n: u64
	for c in text[1 if neg else 0:] {
		if n > u64(max(i64) / 10) { return false }
		n = n * 10 + u64(c - '0')
	}
	p.num = {n = i64(0 - n if neg else n)}
	return true
}

// What an identifier names, to parse_value.
Var_Word :: enum u8 {
	TRUE, FALSE, NULL, INF, INF_NEG, NAN,
	VECTOR2, VECTOR2I, RECT2, RECT2I, VECTOR3, VECTOR3I, VECTOR4, VECTOR4I,
	TRANSFORM2D, PLANE, QUATERNION, AABB, BASIS, TRANSFORM3D, PROJECTION, COLOR,
	NODE_PATH, RID, SIGNAL, CALLABLE, ENGINE,
	BYTES, INT32S, INT64S, FLOAT32S, FLOAT64S, STRINGS, VECTOR2S, VECTOR3S, VECTOR4S, COLORS,
}

Var_Name :: struct {
	name: string,
	word: Var_Word,
}

@(rodata)
VAR_NAMES := [?]Var_Name{
	{"true", .TRUE}, {"false", .FALSE}, {"null", .NULL}, {"nil", .NULL},
	{"inf", .INF}, {"-inf", .INF_NEG}, {"inf_neg", .INF_NEG}, {"nan", .NAN},
	{"Vector2", .VECTOR2}, {"Vector2i", .VECTOR2I}, {"Rect2", .RECT2}, {"Rect2i", .RECT2I},
	{"Vector3", .VECTOR3}, {"Vector3i", .VECTOR3I}, {"Vector4", .VECTOR4}, {"Vector4i", .VECTOR4I},
	{"Transform2D", .TRANSFORM2D}, {"Matrix32", .TRANSFORM2D}, {"Plane", .PLANE},
	{"Quaternion", .QUATERNION}, {"Quat", .QUATERNION}, {"AABB", .AABB}, {"Rect3", .AABB},
	{"Basis", .BASIS}, {"Matrix3", .BASIS}, {"Transform3D", .TRANSFORM3D}, {"Transform", .TRANSFORM3D},
	{"Projection", .PROJECTION}, {"Color", .COLOR}, {"NodePath", .NODE_PATH}, {"RID", .RID},
	{"Signal", .SIGNAL}, {"Callable", .CALLABLE}, {"Object", .ENGINE}, {"Resource", .ENGINE},
	{"SubResource", .ENGINE}, {"ExtResource", .ENGINE}, {"Dictionary", .ENGINE}, {"Array", .ENGINE},
	{"PackedByteArray", .BYTES}, {"PoolByteArray", .BYTES}, {"ByteArray", .BYTES},
	{"PackedInt32Array", .INT32S}, {"PackedIntArray", .INT32S}, {"PoolIntArray", .INT32S},
	{"IntArray", .INT32S}, {"PackedInt64Array", .INT64S}, {"PackedFloat32Array", .FLOAT32S},
	{"PackedRealArray", .FLOAT32S}, {"PoolRealArray", .FLOAT32S}, {"FloatArray", .FLOAT32S},
	{"PackedFloat64Array", .FLOAT64S}, {"PackedStringArray", .STRINGS}, {"PoolStringArray", .STRINGS},
	{"StringArray", .STRINGS}, {"PackedVector2Array", .VECTOR2S}, {"PoolVector2Array", .VECTOR2S},
	{"Vector2Array", .VECTOR2S}, {"PackedVector3Array", .VECTOR3S}, {"PoolVector3Array", .VECTOR3S},
	{"Vector3Array", .VECTOR3S}, {"PackedVector4Array", .VECTOR4S}, {"PoolVector4Array", .VECTOR4S},
	{"Vector4Array", .VECTOR4S}, {"PackedColorArray", .COLORS}, {"PoolColorArray", .COLORS},
	{"ColorArray", .COLORS},
}

// A math type or Color: its Variant type, how many numbers its constructor takes, and whether they
// are int32. Each such type holds its numbers in the order the constructor takes them.
Var_Math :: struct {
	type:  gde.VariantType,
	count: int,
	int_:  bool,
}

@(rodata)
VAR_MATH := #partial [Var_Word]Var_Math{
	.VECTOR2 = {.VECTOR2, 2, false}, .VECTOR2I = {.VECTOR2I, 2, true},
	.RECT2 = {.RECT2, 4, false}, .RECT2I = {.RECT2I, 4, true},
	.VECTOR3 = {.VECTOR3, 3, false}, .VECTOR3I = {.VECTOR3I, 3, true},
	.VECTOR4 = {.VECTOR4, 4, false}, .VECTOR4I = {.VECTOR4I, 4, true},
	.TRANSFORM2D = {.TRANSFORM2D, 6, false}, .PLANE = {.PLANE, 4, false},
	.QUATERNION = {.QUATERNION, 4, false}, .AABB = {.AABB, 6, false}, .BASIS = {.BASIS, 9, false},
	.TRANSFORM3D = {.TRANSFORM3D, 12, false}, .PROJECTION = {.PROJECTION, 16, false},
	.COLOR = {.COLOR, 4, false},
}

// The doubles Math::INF and Math::NaN.
VAR_INF_BITS :: u64(0x7FF0000000000000)
VAR_NAN_BITS :: u64(0x7FF8000000000000)

// stor_fix: the double the word inf, -inf, inf_neg or nan names.
var_word_real :: #force_inline proc "contextless" (word: Var_Word) -> f64 {
	if word == .NAN { return transmute(f64)VAR_NAN_BITS }
	return transmute(f64)(VAR_INF_BITS | (1 << 63 if word == .INF_NEG else 0))
}

// parse_value of the token in `p` into `out`, which it writes only when it returns true.
var_value :: proc "contextless" (p: ^Var_Parse, out: ^Variant, depth: int) -> bool {
	#partial switch p.kind {
	case .CURLY_OPEN:   return depth < VAR_PARSE_MOST_DEPTH && var_dictionary(p, out, depth + 1)
	case .BRACKET_OPEN: return depth < VAR_PARSE_MOST_DEPTH && var_array(p, out, depth + 1)
	case .IDENTIFIER:   return var_identifier(p, out)
	case .NUMBER:
		if p.num.float { scalar_into(out, .FLOAT, p.num.x) } else { scalar_into(out, .INT, p.num.n) }
		return true
	case .STRING:
		s := p.str
		p.str = {}
		counted_into(out, .STRING, &s)
		return true
	case .STRING_NAME:
		n := name_from_text(&p.str)
		counted_into(out, .STRING_NAME, &n)
		return true
	case .COLOR:
		variant_into(out, p.color)
		return true
	}
	return false
}

var_lookup :: proc "contextless" (chars: []rune) -> (Var_Word, bool) {
	for &w in VAR_NAMES {
		if len(w.name) == len(chars) && ascii_matches(chars, w.name) { return w.word, true }
	}
	return {}, false
}

var_identifier :: proc "contextless" (p: ^Var_Parse, out: ^Variant) -> bool {
	word, found := var_lookup(p.word)
	if !found { return false }
	switch word {
	case .TRUE, .FALSE: variant_into(out, word == .TRUE)
	case .NULL:         out^ = {}
	case .INF, .INF_NEG, .NAN: scalar_into(out, .FLOAT, var_word_real(word))
	case .VECTOR2, .VECTOR2I, .RECT2, .RECT2I, .VECTOR3, .VECTOR3I, .VECTOR4, .VECTOR4I,
	     .TRANSFORM2D, .PLANE, .QUATERNION, .AABB, .BASIS, .TRANSFORM3D, .PROJECTION, .COLOR:
		return var_math(p, out, VAR_MATH[word])
	case .NODE_PATH:    return var_node_path(p, out)
	case .RID:          return var_rid(p, out)
	case .SIGNAL:
		if !var_empty_call(p) { return false }
		variant_into(out, Signal{})
	case .CALLABLE:
		if !var_empty_call(p) { return false }
		variant_into(out, Callable{})
	case .ENGINE:       return false
	case .BYTES:        return var_bytes(p, out)
	case .STRINGS:      return var_strings(p, out)
	case .INT32S, .INT64S, .FLOAT32S, .FLOAT64S, .VECTOR2S, .VECTOR3S, .VECTOR4S, .COLORS:
		return var_packed_list(p, out, word)
	}
	return true
}

// "()", as Signal and Callable take it.
var_empty_call :: proc "contextless" (p: ^Var_Parse) -> bool {
	return var_token(p) && p.kind == .PAREN_OPEN && var_token(p) && p.kind == .PAREN_CLOSE
}

var_nums_push :: proc "contextless" (s: ^Var_Nums, x: Var_Num) {
	if s.at == s.cap {
		grown := 2 * s.cap
		q: rawptr
		if s.heap == nil {
			q = runtime.heap_alloc(grown * size_of(Var_Num), false)
			if q != nil { runtime.mem_copy_non_overlapping(q, &s.stack, s.at * size_of(Var_Num)) }
		} else {
			q = runtime.heap_resize(s.heap, grown * size_of(Var_Num))
		}
		if q == nil { fail("godot_odin: out of memory parsing a Variant's text", "str_to_var") }
		s.heap, s.cap = ([^]Var_Num)(q), grown
	}
	(s.heap if s.heap != nil else ([^]Var_Num)(&s.stack))[s.at] = x
	s.at += 1
}

var_nums_slice :: #force_inline proc "contextless" (s: ^Var_Nums) -> []Var_Num {
	return (s.heap if s.heap != nil else ([^]Var_Num)(&s.stack))[:s.at]
}

var_nums_free :: #force_inline proc "contextless" (s: ^Var_Nums) {
	if s.heap != nil { runtime.heap_free(s.heap) }
}

// The numbers of a constructor after its '(', the first token already read: none for ')', else
// numbers or the words inf, -inf, inf_neg and nan, split by ',' and closed by ')'.
var_numbers :: proc "contextless" (p: ^Var_Parse, s: ^Var_Nums) -> bool {
	if p.kind == .PAREN_CLOSE { return true }
	for _ in 0 ..= len(p.chars) {
		x := p.num
		if p.kind == .IDENTIFIER {
			word, found := var_lookup(p.word)
			if !found || word != .INF && word != .INF_NEG && word != .NAN { return false }
			x = {x = var_word_real(word), float = true}
		} else if p.kind != .NUMBER {
			return false
		}
		var_nums_push(s, x)
		if !var_token(p) { return false }
		if p.kind == .PAREN_CLOSE { return true }
		if p.kind != .COMMA || !var_token(p) { return false }
	}
	return false
}

// _parse_construct: '(' and the numbers.
var_construct :: proc "contextless" (p: ^Var_Parse, s: ^Var_Nums) -> bool {
	return var_token(p) && p.kind == .PAREN_OPEN && var_token(p) && var_numbers(p, s)
}

// A number as a Variant converts it to `S`, false where the engine's cast is undefined.
var_scalar :: #force_inline proc "contextless" ($S: typeid, x: Var_Num) -> (S, bool) {
	when S == f32 {
		return f32(x.x) if x.float else f32(x.n), true
	} else when S == f64 {
		return x.x if x.float else f64(x.n), true
	} else when S == i64 {
		return truncated_i64(x.x) if x.float else x.n, true
	} else when S == i32 {
		if !x.float { return i32(x.n), true }
		if x.x > -2147483649.0 && x.x < 2147483648.0 { return i32(x.x), true }
		return 0, false
	} else when S == u8 {
		if !x.float { return u8(x.n), true }
		if x.x >= 0 && x.x < 256 { return u8(x.x), true }
		return 0, false
	}
}

var_scalars :: proc "contextless" ($S: typeid, dst: [^]S, xs: []Var_Num) -> bool {
	for x, k in xs {
		v, ok := var_scalar(S, x)
		if !ok { return false }
		dst[k] = v
	}
	return true
}

var_math :: proc "contextless" (p: ^Var_Parse, out: ^Variant, m: Var_Math) -> bool {
	s: Var_Nums = ---
	s.at, s.cap, s.heap = 0, VAR_PARSE_STACK_NUMS, nil
	defer var_nums_free(&s)
	if !var_construct(p, &s) { return false }
	xs := var_nums_slice(&s)
	if len(xs) != m.count { return false }
	buf: [16]u32
	ok := var_scalars(i32, ([^]i32)(&buf), xs) if m.int_ else var_scalars(f32, ([^]f32)(&buf), xs)
	if ok { from_type[m.type](out, &buf) }
	return ok
}

// A packed array of `xs` taken `group` at a time, the remainder dropped, each number as `S`.
var_packed :: proc "contextless" (out: ^Variant, a: ^$T, xs: []Var_Num, $S: typeid, group: int,
                                  resize: proc "contextless" (^T, i64) -> i64,
                                  write: proc "contextless" (^T) -> $W) -> bool {
	count := len(xs) / group
	ok := resize(a, i64(count)) == 0
	ok = ok && (count == 0 || var_scalars(S, ([^]S)(raw_data(write(a))), xs[:count * group]))
	if ok { variant_into(out, a^) }
	destroy[variant_type(T)](a)
	return ok
}

var_packed_list :: proc "contextless" (p: ^Var_Parse, out: ^Variant, word: Var_Word) -> bool {
	s: Var_Nums = ---
	s.at, s.cap, s.heap = 0, VAR_PARSE_STACK_NUMS, nil
	defer var_nums_free(&s)
	if !var_construct(p, &s) { return false }
	xs := var_nums_slice(&s)
	#partial switch word {
	case .INT32S:
		a := packed_int32_array_new_default()
		return var_packed(out, &a, xs, i32, 1, packed_int32_array_resize, packed_write_int32)
	case .INT64S:
		a := packed_int64_array_new_default()
		return var_packed(out, &a, xs, i64, 1, packed_int64_array_resize, packed_write_int64)
	case .FLOAT32S:
		a := packed_float32_array_new_default()
		return var_packed(out, &a, xs, f32, 1, packed_float32_array_resize, packed_write_float32)
	case .FLOAT64S:
		a := packed_float64_array_new_default()
		return var_packed(out, &a, xs, f64, 1, packed_float64_array_resize, packed_write_float64)
	case .VECTOR2S:
		a := packed_vector2_array_new_default()
		return var_packed(out, &a, xs, f32, 2, packed_vector2_array_resize, packed_write_vector2)
	case .VECTOR3S:
		a := packed_vector3_array_new_default()
		return var_packed(out, &a, xs, f32, 3, packed_vector3_array_resize, packed_write_vector3)
	case .VECTOR4S:
		a := packed_vector4_array_new_default()
		return var_packed(out, &a, xs, f32, 4, packed_vector4_array_resize, packed_write_vector4)
	case .COLORS:
		a := packed_color_array_new_default()
		return var_packed(out, &a, xs, f32, 4, packed_color_array_resize, packed_write_color)
	}
	return false
}

// _parse_byte_array: base64 or numbers.
var_bytes :: proc "contextless" (p: ^Var_Parse, out: ^Variant) -> bool {
	if !var_token(p) || p.kind != .PAREN_OPEN || !var_token(p) { return false }
	a := packed_byte_array_new_default()
	if p.kind == .STRING { return var_base64(p, out, &a) }
	s: Var_Nums = ---
	s.at, s.cap, s.heap = 0, VAR_PARSE_STACK_NUMS, nil
	defer var_nums_free(&s)
	if !var_numbers(p, &s) {
		destroy[.PACKED_BYTE_ARRAY](&a)
		return false
	}
	return var_packed(out, &a, var_nums_slice(&s), u8, 1, packed_byte_array_resize, packed_write_byte)
}

var_b64 :: #force_inline proc "contextless" (c: rune) -> i32 {
	switch c {
	case 'A' ..= 'Z': return i32(c - 'A')
	case 'a' ..= 'z': return i32(c - 'a') + 26
	case '0' ..= '9': return i32(c - '0') + 52
	case '+':         return 62
	case '/':         return 63
	}
	return -1
}

// The size mbedtls_base64_decode gives `chars`, false where it refuses them. Spaces may only end
// the text or come before a line break, and up to two '=' only end the digits.
// This proc and the next are ported from Mbed TLS and changed: see THIRD_PARTY.md.
var_base64_size :: proc "contextless" (chars: []rune) -> (int, bool) {
	n, equals := 0, 0
	for i := 0; i < len(chars); i += 1 {
		spaces := false
		for ; i < len(chars) && chars[i] == ' '; i += 1 { spaces = true }
		if i == len(chars) { break }
		if chars[i] == '\r' && i + 1 < len(chars) && chars[i + 1] == '\n' { continue }
		if chars[i] == '\n' { continue }
		if spaces { return 0, false }
		if chars[i] == '=' {
			equals += 1
			if equals > 2 { return 0, false }
		} else if equals != 0 || var_b64(chars[i]) < 0 {
			return 0, false
		}
		n += 1
	}
	if (n - equals) % 4 == 1 || n % 4 != 0 { return 0, false }
	return n / 4 * 3 - equals, true
}

// mbedtls_base64_decode's second pass, of `chars` that `var_base64_size` took.
var_base64_fill :: proc "contextless" (chars: []rune, dst: []u8) {
	x: u32
	digits, k := 0, 0
	for c in chars {
		if c == '\r' || c == '\n' || c == ' ' { continue }
		if c == '=' { break }
		x = x << 6 | u32(var_b64(c))
		digits += 1
		if digits == 4 {
			dst[k], dst[k + 1], dst[k + 2] = u8(x >> 16), u8(x >> 8), u8(x)
			k, digits = k + 3, 0
		}
	}
	if digits == 3 {
		x <<= 6
		dst[k], dst[k + 1] = u8(x >> 16), u8(x >> 8)
	} else if digits == 2 {
		x <<= 12
		dst[k] = u8(x >> 16)
	}
}

// A base64 PackedByteArray, the String token current, into the empty `a`, which it gives up.
var_base64 :: proc "contextless" (p: ^Var_Parse, out: ^Variant, a: ^PackedByteArray) -> bool {
	chars := string_read(&p.str)
	ok := true
	for c in chars { if u32(c) > 127 { ok = false } }
	n: int
	if ok { n, ok = var_base64_size(chars) }
	ok = ok && packed_byte_array_resize(a, i64(n)) == 0
	if ok && n > 0 { var_base64_fill(chars, packed_write_byte(a)) }
	ok = ok && var_token(p) && p.kind == .PAREN_CLOSE
	if ok { variant_into(out, a^) }
	destroy[.PACKED_BYTE_ARRAY](a)
	return ok
}

// PackedStringArray: strings split by ',', closed by ')', a ',' before the ')' allowed.
var_strings :: proc "contextless" (p: ^Var_Parse, out: ^Variant) -> bool {
	if !var_token(p) || p.kind != .PAREN_OPEN { return false }
	a := packed_string_array_new_default()
	ok := false
	for k in 0 ..= len(p.chars) {
		if k > 0 {
			if !var_token(p) { break }
			if p.kind == .PAREN_CLOSE { ok = true; break }
			if p.kind != .COMMA { break }
		}
		if !var_token(p) { break }
		if p.kind == .PAREN_CLOSE { ok = true; break }
		if p.kind != .STRING { break }
		packed_string_array_push_back(&a, p.str)
	}
	if ok { variant_into(out, a) }
	destroy[.PACKED_STRING_ARRAY](&a)
	return ok
}

var_node_path :: proc "contextless" (p: ^Var_Parse, out: ^Variant) -> bool {
	if !var_token(p) || p.kind != .PAREN_OPEN || !var_token(p) || p.kind != .STRING { return false }
	np, ok := node_path_parsed(&p.str)
	if !ok { return false }
	ok = var_token(p) && p.kind == .PAREN_CLOSE
	if ok { variant_into(out, np) }
	destroy[.NODE_PATH](&np)
	return ok
}

// RID: empty, or RID::from_uint64 of a number.
var_rid :: proc "contextless" (p: ^Var_Parse, out: ^Variant) -> bool {
	if !var_token(p) || p.kind != .PAREN_OPEN || !var_token(p) { return false }
	id: u64
	if p.kind != .PAREN_CLOSE {
		if p.kind != .NUMBER { return false }
		if !p.num.float {
			id = u64(p.num.n)
		} else if p.num.x >= 0 && p.num.x < 9223372036854775808.0 {
			id = u64(p.num.x)
		} else {
			return false
		}
		if !var_token(p) || p.kind != .PAREN_CLOSE { return false }
	}
	variant_into(out, RID{{id}})
	return true
}

// _parse_array after its '['.
var_array :: proc "contextless" (p: ^Var_Parse, out: ^Variant, depth: int) -> bool {
	a := array_new_default()
	ok, need_comma := false, false
	for _ in 0 ..= len(p.chars) {
		if p.eof || !var_token(p) { break }
		if p.kind == .BRACKET_CLOSE { ok = true; break }
		if need_comma {
			if p.kind != .COMMA { break }
			need_comma = false
			continue
		}
		v: Variant
		if !var_value(p, &v, depth) { break }
		array_push_back(&a, v)
		stored_release(&v)
		need_comma = true
	}
	if ok {
		counted_into(out, .ARRAY, &a)
		return true
	}
	destroy[.ARRAY](&a)
	return false
}

// _parse_dictionary after its '{'.
var_dictionary :: proc "contextless" (p: ^Var_Parse, out: ^Variant, depth: int) -> bool {
	d := dictionary_new_default()
	ok, need_comma := false, false
	for _ in 0 ..= len(p.chars) {
		if p.eof || !var_token(p) { break }
		if p.kind == .CURLY_CLOSE { ok = true; break }
		if need_comma {
			if p.kind != .COMMA { break }
			need_comma = false
			continue
		}
		if !var_entry(p, &d, depth) { break }
		need_comma = true
	}
	if ok {
		counted_into(out, .DICTIONARY, &d)
		return true
	}
	destroy[.DICTIONARY](&d)
	return false
}

// One key, its ':' and its value, the key's token current.
var_entry :: proc "contextless" (p: ^Var_Parse, d: ^Dictionary, depth: int) -> bool {
	key, v: Variant
	ok := var_value(p, &key, depth) && var_token(p) && p.kind == .COLON
	ok = ok && !p.eof && var_token(p) && var_value(p, &v, depth)
	ok = ok && dictionary_set(d, key, v)
	stored_release(&key)
	stored_release(&v)
	return ok
}
