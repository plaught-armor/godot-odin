package godot

import "base:intrinsics"

// NodePath reads answered from the engine's storage, with no method call, once
// `check_node_path_layout` proved it at load: the generated `is_empty`, `is_absolute`,
// `get_name_count`, `get_subname_count`, `hash`, `get_name`, `get_subname`,
// `get_concatenated_names` and `get_concatenated_subnames` try these first
// (tools/odin_bindgen.py IN_PLACE). Each answers as NodePath does in Godot 4.7-stable
// (core/string/node_path.h, node_path.cpp). A NodePath points at its NodePath::Data, nil for the
// empty path. The names it returns are copied by `name_ref` (string_name.odin); the engine is
// called instead where it would print an error (the empty path, an index out of range) or fill a
// cache (a hash or concatenated name not yet computed), so those still behave as there.

// True when a NodePath's data is NodePath::Data as the reads below take it.
// `check_node_path_layout` decides it at load; without it every read calls the engine.
@(private)
node_path_layout_known: bool

// Where NodePath::Data keeps the element pointer of its `path` Vector<StringName>: after its 32-bit
// reference count, padded to 8 bytes, and the Vector's empty write proxy, padded to 8 bytes too.
// The elements follow the copy-on-write header that packed.odin reads.
@(private)
NODE_PATH_NAMES_OFFSET :: 16

// Where NodePath::Data keeps the element pointer of its `subpath` Vector<StringName>, past the
// `path` Vector and the `subpath` write proxy.
@(private)
NODE_PATH_SUBNAMES_OFFSET :: 32

// Where NodePath::Data keeps `concatenated_path`, a StringName cache that is empty until
// `get_concatenated_names` or `hash` fills it.
@(private)
NODE_PATH_CONCAT_NAMES_OFFSET :: 40

// Where NodePath::Data keeps `concatenated_subpath`, filled as `concatenated_path` is.
@(private)
NODE_PATH_CONCAT_SUBNAMES_OFFSET :: 48

// Where NodePath::Data keeps `absolute`, then `hash_cache_valid` after it and `hash_cache` at the
// next 4-byte boundary.
@(private)
NODE_PATH_ABSOLUTE_OFFSET :: 56
@(private)
NODE_PATH_HASH_VALID_OFFSET :: 57
@(private)
NODE_PATH_HASH_OFFSET :: 60

// The size of NodePath::Data, which ends with `hash_cache`.
@(private)
NODE_PATH_DATA_SIZE :: 64

#assert(size_of(NodePath) == size_of(rawptr))
#assert(size_of(StringName) == size_of(rawptr))

// The StringNames of the Vector<StringName> at `offset` in `p`'s data, empty for the empty path.
// Only when `node_path_layout_known`.
@(private)
node_path_stored_list :: #force_inline proc "contextless" (p: ^NodePath, offset: uintptr) -> []StringName {
	data := (^rawptr)(p)^
	if data == nil { return nil }
	d := (^rawptr)(uintptr(data) + offset)^
	if d == nil { return nil }
	return ([^]StringName)(d)[:(^i64)(uintptr(d) - PACKED_SIZE_OFFSET)^]
}

// The node name count of `p`, read from its storage. Only when `node_path_layout_known`.
@(private)
node_path_stored_name_count :: #force_inline proc "contextless" (p: ^NodePath) -> i64 {
	return i64(len(node_path_stored_list(p, NODE_PATH_NAMES_OFFSET)))
}

// The subname (property) count of `p`, read from its storage. Only when `node_path_layout_known`.
@(private)
node_path_stored_subname_count :: #force_inline proc "contextless" (p: ^NodePath) -> i64 {
	return i64(len(node_path_stored_list(p, NODE_PATH_SUBNAMES_OFFSET)))
}

// Whether `p` starts at the root, false for the empty path. Only when `node_path_layout_known`.
@(private)
node_path_stored_absolute :: #force_inline proc "contextless" (p: ^NodePath) -> bool {
	data := (^rawptr)(p)^
	return data != nil && (^u8)(uintptr(data) + NODE_PATH_ABSOLUTE_OFFSET)^ != 0
}

// The hash of `p` as NodePath::hash gives it: 0 for the empty path, else the cached hash. False
// when the cache is not filled yet, which the engine call fills. Only when `node_path_layout_known`.
@(private)
node_path_stored_hash :: #force_inline proc "contextless" (p: ^NodePath) -> (u32, bool) {
	data := (^rawptr)(p)^
	if data == nil { return 0, true }
	if (^u8)(uintptr(data) + NODE_PATH_HASH_VALID_OFFSET)^ == 0 { return 0, false }
	return (^u32)(uintptr(data) + NODE_PATH_HASH_OFFSET)^, true
}

// The stored name `idx` of the Vector<StringName> at `offset` in `p`'s data, nil when `idx` is out
// of range or `p` is empty, where the engine prints an error. Only when `node_path_layout_known`.
@(private)
node_path_stored_name :: #force_inline proc "contextless" (p: ^NodePath, offset: uintptr, idx: i64) -> ^StringName {
	names := node_path_stored_list(p, offset)
	if idx < 0 || idx >= i64(len(names)) { return nil }
	return &names[idx]
}

// The concatenated-name cache at `offset` in `p`'s data, nil while it is empty or `p` is empty,
// where the engine fills it or prints an error. Only when `node_path_layout_known`.
@(private)
node_path_stored_concat :: #force_inline proc "contextless" (p: ^NodePath, offset: uintptr) -> ^StringName {
	data := (^rawptr)(p)^
	if data == nil { return nil }
	n := (^StringName)(uintptr(data) + offset)
	if (^rawptr)(n)^ == nil { return nil }
	return n
}

// The NodePath that NodePath(names, subnames, absolute) builds, its subnames `lead` and then
// `subnames`: the empty path when it has no names, no subnames and is not absolute, and otherwise
// new data of reference count 1 that references each name, with its caches empty. The engine frees
// it as its own. Only when `node_path_layout_known`. The caller destroys the result.
@(private)
node_path_built :: proc "contextless" (names, lead, subnames: []StringName, absolute: bool) -> (out: NodePath) {
	if len(names) == 0 && len(lead) == 0 && len(subnames) == 0 && !absolute { return }
	data := static_alloc(NODE_PATH_DATA_SIZE)
	intrinsics.mem_zero(data, NODE_PATH_DATA_SIZE)
	(^u32)(data)^ = 1
	node_path_put_list(data, NODE_PATH_NAMES_OFFSET, names, nil)
	node_path_put_list(data, NODE_PATH_SUBNAMES_OFFSET, lead, subnames)
	(^bool)(uintptr(data) + NODE_PATH_ABSOLUTE_OFFSET)^ = absolute
	(^rawptr)(&out)^ = data
	return
}

// Fills the Vector<StringName> whose element pointer lies at `offset` in the zeroed NodePath data
// `data` with `head` and then `tail`, each referenced; nothing for no names.
@(private)
node_path_put_list :: #force_inline proc "contextless" (data: rawptr, offset: uintptr, head, tail: []StringName) {
	w := node_path_list_storage(data, offset, len(head) + len(tail))
	for &name, k in head { w[k] = name_ref(&name) }
	for &name, k in tail { w[len(head) + k] = name_ref(&name) }
}

// Storage for `n` StringNames for the Vector<StringName> whose element pointer lies at `offset` in
// the zeroed NodePath data `data`, with the header the engine's `resize` from empty would set and
// its elements for the caller to fill; nil, and no storage, for none.
@(private)
node_path_list_storage :: #force_inline proc "contextless" (data: rawptr, offset: uintptr, n: int) -> [^]StringName {
	if n == 0 { return nil }
	capacity := max(2, n)
	base := ([^]i64)(static_alloc(uint(PACKED_DATA_OFFSET + capacity * size_of(StringName))))
	base[0], base[1], base[2] = 1, i64(capacity), i64(n)
	w := ([^]StringName)(uintptr(base) + PACKED_DATA_OFFSET)
	(^rawptr)(uintptr(data) + offset)^ = w
	return w
}

// The NodePath that NodePath(String) of Godot 4.7-stable parses from the text of `from`: the empty
// path for no text; otherwise absolute when it starts with "/", its names the pieces between "/"
// up to the first ":", and its subnames the pieces between ":" after it, empty name pieces skipped
// and one empty subname piece at the end allowed. The empty path again when that leaves no names,
// no subnames and a relative path, and otherwise new data of reference count 1 holding a name for
// each piece, with its caches empty, as `node_path_built` makes it. False, with nothing made, where
// the engine prints an error, an empty subname piece before the end, and where a NUL character
// splits a piece as the engine's terminator check does: the engine parses those. Only when
// `node_path_layout_known` and `string_layout_known`. The caller destroys the result.
@(private)
node_path_parsed :: proc "contextless" (from: ^String) -> (out: NodePath, ok: bool) {
	chars := string_read(from)
	colon := len(chars)
	for c, i in chars {
		if c == 0 { return }
		if c == ':' && colon == len(chars) { colon = i }
	}
	if len(chars) == 0 { return {}, true }
	subs := chars[min(colon + 1, len(chars)):]
	for c, i in subs {
		if c == ':' && (i == 0 || subs[i - 1] == ':') { return }
	}
	absolute := chars[0] == '/'
	names := chars[1 if absolute else 0:colon]
	name_count, sub_count := node_path_pieces(names, '/', nil), node_path_pieces(subs, ':', nil)
	if name_count == 0 && sub_count == 0 && !absolute { return {}, true }
	data := static_alloc(NODE_PATH_DATA_SIZE)
	intrinsics.mem_zero(data, NODE_PATH_DATA_SIZE)
	(^u32)(data)^ = 1
	node_path_pieces(names, '/', node_path_list_storage(data, NODE_PATH_NAMES_OFFSET, name_count))
	node_path_pieces(subs, ':', node_path_list_storage(data, NODE_PATH_SUBNAMES_OFFSET, sub_count))
	(^bool)(uintptr(data) + NODE_PATH_ABSOLUTE_OFFSET)^ = absolute
	(^rawptr)(&out)^ = data
	return out, true
}

// The count of the pieces of `chars` between `sep` characters that are not empty, each written to
// `w` as a new StringName when `w` is not nil.
@(private)
node_path_pieces :: proc "contextless" (chars: []rune, sep: rune, w: [^]StringName) -> int {
	n, start := 0, 0
	for i in 0 ..= len(chars) {
		if i < len(chars) && chars[i] != sep { continue }
		if i > start {
			if w != nil { w[n] = name_from_chars(chars[start:i], nil) }
			n += 1
		}
		start = i + 1
	}
	return n
}

// NodePath's copy constructor in house: one more reference on the NodePath::Data of `p`, none for
// the empty path. `p` is a live NodePath holding its own reference, so the count is at least 1 and
// cannot reach 0 meanwhile, which is why the constructor's conditional increment is a plain one
// here. Only when `node_path_layout_known` (tools/odin_bindgen.py LIFETIME_IN_PLACE).
@(private)
node_path_ref :: #force_inline proc "contextless" (p: ^NodePath) -> NodePath {
	data := (^rawptr)(p)^
	if data != nil { intrinsics.atomic_add_explicit((^u32)(data), 1, .Acq_Rel) }
	return p^
}

// NodePath's destructor in house: `p` gives up its reference, and when that was the last its data
// is freed as memdelete(Data) frees it: both Vectors give up their storage, which is freed with a
// reference given up on each name when no other Vector shares it, both caches give up theirs, then
// the block is freed. The empty path holds none. Only when `node_path_layout_known`
// (tools/odin_bindgen.py LIFETIME_IN_PLACE); `p` is left as it was, for the caller to drop.
@(private)
node_path_release :: proc "contextless" (p: ^NodePath) {
	data := (^rawptr)(p)^
	if data == nil { return }
	if intrinsics.atomic_sub_explicit((^u32)(data), 1, .Acq_Rel) != 1 { return }
	node_path_free_list(data, NODE_PATH_NAMES_OFFSET)
	node_path_free_list(data, NODE_PATH_SUBNAMES_OFFSET)
	destroy[.STRING_NAME]((^StringName)(uintptr(data) + NODE_PATH_CONCAT_NAMES_OFFSET))
	destroy[.STRING_NAME]((^StringName)(uintptr(data) + NODE_PATH_CONCAT_SUBNAMES_OFFSET))
	static_free(data)
}

// The Vector<StringName> whose element pointer lies at `offset` in NodePath data `data` gives up its
// storage as CowData::_unref does: freed when that was the last reference, each name in it given up
// first. Nothing for no names.
@(private)
node_path_free_list :: #force_inline proc "contextless" (data: rawptr, offset: uintptr) {
	w := (^rawptr)(uintptr(data) + offset)^
	if w == nil { return }
	h := ([^]i64)(uintptr(w) - PACKED_DATA_OFFSET)
	if intrinsics.atomic_sub_explicit(&h[0], 1, .Acq_Rel) != 1 { return }
	#no_bounds_check for &n in ([^]StringName)(w)[:h[2]] { destroy[.STRING_NAME](&n) }
	static_free(h)
}

// The engine's NodePath `slice`: the names and subnames of `self` taken as one list, from `begin`
// up to `end`, each read as the engine's 32-bit int, counted from the end when negative and held
// to the list; absolute when `self` is and the slice starts at 0. False when the layout is not
// proven and when `begin` lies after `end`, where the engine prints an error. The caller destroys
// the result.
@(private)
node_path_sliced :: proc "contextless" (self: ^NodePath, begin, end: i64) -> (out: NodePath, ok: bool) {
	if !node_path_layout_known { return }
	names := node_path_stored_list(self, NODE_PATH_NAMES_OFFSET)
	subnames := node_path_stored_list(self, NODE_PATH_SUBNAMES_OFFSET)
	n := i64(len(names))
	total := n + i64(len(subnames))
	first, last := clamp(i64(i32(begin)), -total, total), clamp(i64(i32(end)), -total, total)
	if first < 0 { first += total }
	if last < 0 { last += total }
	if first > last { return }
	absolute := node_path_stored_absolute(self) && first == 0
	return node_path_built(names[min(first, n):min(last, n)], nil, subnames[max(first - n, 0):max(last - n, 0)], absolute), true
}

// The engine's NodePath `get_as_property_path`: `self` when it has no names, and otherwise a
// relative path with no names whose subnames are its names joined with '/' and then its
// subnames. False when the layout is not proven. The caller destroys the result.
@(private)
node_path_as_property_path :: proc "contextless" (self: ^NodePath) -> (out: NodePath, ok: bool) {
	if !node_path_layout_known || !dict_layout_known { return }
	names := node_path_stored_list(self, NODE_PATH_NAMES_OFFSET)
	subnames := node_path_stored_list(self, NODE_PATH_SUBNAMES_OFFSET)
	if len(names) == 0 {
		// The engine's copy: one more reference to the same data.
		if data := (^rawptr)(self)^; data != nil { intrinsics.atomic_add_explicit((^u32)(data), 1, .Acq_Rel) }
		return self^, true
	}
	// One name is its own joined text, and the name for that text is that name.
	if len(names) == 1 { return node_path_built(nil, names[:1], subnames, false), true }
	size := len(names) - 1
	for &name in names { size += len(string_read(name_text(&name))) }
	joined: String
	w := string_storage(&joined, size + 1)
	at := 0
	for &name, k in names {
		if k > 0 {
			w[at] = '/'
			at += 1
		}
		chars := string_read(name_text(&name))
		copy(w[at:at + len(chars)], chars)
		at += len(chars)
	}
	w[size] = 0
	lead := [1]StringName{string_name_new_from_string(joined)}
	destroy[.STRING](&joined)
	out = node_path_built(nil, lead[:], subnames, false)
	destroy[.STRING_NAME](&lead[0])
	return out, true
}

// The text NodePath's `operator String` gives `p`: "/" when it is absolute, its names joined by
// "/", then ":" and its subnames joined by ":" when that join is not empty, as Godot 4.7-stable
// writes it from `get_concatenated_names` and `get_concatenated_subnames`. Empty for the empty
// path. Written once into storage of the final size, where the engine appends each piece and
// fills both concatenation caches; the caches stay as they are. Only when
// `node_path_layout_known`, `string_layout_known` and `dict_layout_known`. The caller destroys the
// result.
node_path_text :: proc "contextless" (p: ^NodePath) -> (out: String) {
	names := node_path_stored_list(p, NODE_PATH_NAMES_OFFSET)
	subnames := node_path_stored_list(p, NODE_PATH_SUBNAMES_OFFSET)
	lead := int(node_path_stored_absolute(p))
	sub := names_joined_length(subnames)
	n := lead + names_joined_length(names) + (1 + sub if sub > 0 else 0)
	if n == 0 { return }
	w := string_storage(&out, n + 1)
	if lead == 1 { w[0] = '/' }
	at := names_joined(w, lead, names, '/')
	if sub > 0 {
		w[at] = ':'
		at = names_joined(w, at + 1, subnames, ':')
	}
	w[at] = 0
	return
}

// The length of `names` joined by one character. Only when `dict_layout_known`.
@(private)
names_joined_length :: #force_inline proc "contextless" (names: []StringName) -> int {
	n := max(0, len(names) - 1)
	for &name in names { n += len(string_read(name_text(&name))) }
	return n
}

// Writes `names` joined by `sep` into `w` from `at`, and returns where the join ends. Only when
// `dict_layout_known`.
@(private)
names_joined :: #force_inline proc "contextless" (w: [^]rune, at: int, names: []StringName, sep: rune) -> int {
	at := at
	for &name, k in names {
		if k > 0 {
			w[at] = sep
			at += 1
		}
		t := string_read(name_text(&name))
		copy(w[at:at + len(t)], t)
		at += len(t)
	}
	return at
}

// Sets `node_path_layout_known` from NodePaths of known contents: an absolute one with three names
// and two subnames, a relative one with one name and none, and "/" with neither; each read is
// compared with the engine's answer, the names and caches by their interned data.
check_node_path_layout :: proc "contextless" () {
	node_path_layout_known = false
	if !packed_layout_known || !name_layout_known { return }
	// The stored name is the engine's, and its reference count is one more while the engine's copy
	// lives, and again while one `name_ref` made lives: the count it adds to.
	same_name :: proc "contextless" (stored: ^StringName, engine: StringName) -> bool {
		e := engine
		if stored == nil || (^rawptr)(stored)^ == nil || (^rawptr)(stored)^ != (^rawptr)(&e)^ {
			destroy[.STRING_NAME](&e)
			return false
		}
		count := (^u32)((^rawptr)(stored)^)
		with_copy := count^
		destroy[.STRING_NAME](&e)
		held := count^
		c := name_ref(stored)
		copied := count^
		destroy[.STRING_NAME](&c)
		return with_copy == held + 1 && copied == held + 1 && count^ == held
	}
	holds :: proc "contextless" (p: ^NodePath, names, subnames: i64, absolute: bool) -> bool {
		if (^rawptr)(p)^ == nil { return false }
		if node_path_stored_name_count(p) != names || node_path_get_name_count(p) != names { return false }
		if node_path_stored_subname_count(p) != subnames || node_path_get_subname_count(p) != subnames { return false }
		if node_path_stored_absolute(p) != absolute || node_path_is_absolute(p) != absolute { return false }
		for k in 0 ..< names {
			if !same_name(node_path_stored_name(p, NODE_PATH_NAMES_OFFSET, k), node_path_get_name(p, k)) { return false }
		}
		for k in 0 ..< subnames {
			if !same_name(node_path_stored_name(p, NODE_PATH_SUBNAMES_OFFSET, k), node_path_get_subname(p, k)) { return false }
		}
		if _, cached := node_path_stored_hash(p); cached { return false }
		engine_hash := u32(node_path_hash(p))
		h, ok := node_path_stored_hash(p)
		if !ok || h != engine_hash { return false }
		if names > 0 && !same_name(node_path_stored_concat(p, NODE_PATH_CONCAT_NAMES_OFFSET), node_path_get_concatenated_names(p)) { return false }
		if subnames > 0 && !same_name(node_path_stored_concat(p, NODE_PATH_CONCAT_SUBNAMES_OFFSET), node_path_get_concatenated_subnames(p)) { return false }
		return true
	}
	a := path_of("/root/check_node_path/layout:position:x")
	defer destroy[.NODE_PATH](&a)
	b := path_of("check_node_path")
	defer destroy[.NODE_PATH](&b)
	r := path_of("/")
	defer destroy[.NODE_PATH](&r)
	e := node_path_new()
	defer destroy[.NODE_PATH](&e)
	if !holds(&a, 3, 2, true) || !holds(&b, 1, 0, false) || !holds(&r, 0, 0, true) ||
		(^rawptr)(&e)^ != nil || !node_path_is_empty(&e) { return }
	// A path built here must read to the engine as the one it parsed, and the engine frees it. The
	// flag stays down until the end, so each read and String here is the engine's.
	built := node_path_built(node_path_stored_list(&a, NODE_PATH_NAMES_OFFSET), nil, node_path_stored_list(&a, NODE_PATH_SUBNAMES_OFFSET), true)
	defer destroy[.NODE_PATH](&built)
	text_a, text_built := string_new_from_node_path(a), string_new_from_node_path(built)
	defer destroy[.STRING](&text_a)
	defer destroy[.STRING](&text_built)
	if !holds(&built, 3, 2, true) || !string_equal(&text_a, &text_built) { return }
	// Each path's text as `node_path_text` writes it is the engine's, where it can run.
	if string_layout_known && dict_layout_known {
		for p in ([4]^NodePath{&a, &b, &r, &e}) {
			engine, mine := string_new_from_node_path(p^), node_path_text(p)
			same := string_equal(&engine, &mine)
			destroy[.STRING](&engine)
			destroy[.STRING](&mine)
			if !same { return }
		}
	}
	// Each text parses here to the path the engine parses from it, name for name, with fresh data.
	if string_layout_known {
		texts := [?]string{"/root/check_node_path/layout:position:x", "check_node_path", "/", "a//b/", "a:", ":x", "/:x:", ":", "a:b/c"}
		for t in texts {
			engine := path_of(t)
			text := string_of(t)
			mine, parsed := node_path_parsed(&text)
			same := parsed && node_path_same_parse(&engine, &mine)
			destroy[.NODE_PATH](&mine)
			destroy[.STRING](&text)
			destroy[.NODE_PATH](&engine)
			if !same { return }
		}
	}
	// A copy by `node_path_ref` adds one reference at byte 0 of the data, as the engine's copy does,
	// and `node_path_release` takes it away again, as the engine's destructor does.
	count := (^u32)((^rawptr)(&a)^)
	held := count^
	c := node_path_new_from_node_path(a)
	with_engine := count^
	destroy[.NODE_PATH](&c)
	m := node_path_ref(&a)
	with_mine := count^
	node_path_release(&m)
	if with_engine != held + 1 || with_mine != held + 1 || count^ != held { return }
	// The last reference `node_path_release` gives up frees the data: a path the engine parsed and
	// one built here each give up a reference on every name they held and on both caches.
	if !node_path_frees(path_of("/root/check_node_path/frees:a:b")) ||
		!node_path_frees(node_path_built(node_path_stored_list(&a, NODE_PATH_NAMES_OFFSET), nil, node_path_stored_list(&a, NODE_PATH_SUBNAMES_OFFSET), true)) {
		return
	}
	node_path_layout_known = true
}

// For `check_node_path_layout`: whether `mine`, which `node_path_parsed` made, holds the names, the
// subnames and the `absolute` flag of `engine`, which the engine parsed from the same text, each
// name the same interned data, and is empty when that is, else new data of reference count 1 with
// empty caches.
@(private)
node_path_same_parse :: proc "contextless" (engine, mine: ^NodePath) -> bool {
	e, m := (^rawptr)(engine)^, (^rawptr)(mine)^
	if e == nil || m == nil { return e == m }
	if (^u32)(m)^ != 1 || (^u8)(uintptr(m) + NODE_PATH_HASH_VALID_OFFSET)^ != 0 { return false }
	if (^rawptr)(uintptr(m) + NODE_PATH_CONCAT_NAMES_OFFSET)^ != nil || (^rawptr)(uintptr(m) + NODE_PATH_CONCAT_SUBNAMES_OFFSET)^ != nil { return false }
	if node_path_stored_absolute(engine) != node_path_stored_absolute(mine) { return false }
	for offset in ([2]uintptr{NODE_PATH_NAMES_OFFSET, NODE_PATH_SUBNAMES_OFFSET}) {
		want, got := node_path_stored_list(engine, offset), node_path_stored_list(mine, offset)
		if len(want) != len(got) { return false }
		for &n, k in want {
			if (^rawptr)(&n)^ != (^rawptr)(&got[k])^ { return false }
		}
	}
	return true
}

// For `check_node_path_layout`: whether `node_path_release` on the last reference of `p`, which has
// names and subnames, gives up one reference on its first name, its first subname and both caches,
// which `node_path_hash` fills first. The engine reads `p` and destroys it when that cannot run.
@(private)
node_path_frees :: proc "contextless" (p: NodePath) -> bool {
	p := p
	data := (^rawptr)(&p)^
	if data == nil || (^u32)(data)^ != 1 { destroy[.NODE_PATH](&p); return false }
	_ = node_path_hash(&p)
	held := [4]StringName{
		node_path_get_name(&p, 0), node_path_get_subname(&p, 0),
		node_path_get_concatenated_names(&p), node_path_get_concatenated_subnames(&p),
	}
	defer for &n in held { destroy[.STRING_NAME](&n) }
	before: [4]u32
	for &n, k in held {
		if (^rawptr)(&n)^ == nil { destroy[.NODE_PATH](&p); return false }
		before[k] = (^u32)((^rawptr)(&n)^)^
	}
	node_path_release(&p)
	for &n, k in held {
		if (^u32)((^rawptr)(&n)^)^ != before[k] - 1 { return false }
	}
	return true
}
