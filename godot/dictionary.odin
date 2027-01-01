package godot

import "base:intrinsics"
import gde "../gdextension"

// Dictionary reads answered from the engine's storage, with no call, once `check_dict_layout`
// proved it at load: the generated `size`, `is_empty`, `has`, `has_all` and `get` try these first
// (tools/odin_bindgen.py IN_PLACE) and make the engine call only when they return false. `is_typed`,
// `is_typed_key`, `is_typed_value`, `get_typed_key_builtin`, `get_typed_value_builtin` and
// `is_read_only` read the same data. Each answers
// as Dictionary does in Godot 4.7-stable (core/variant/dictionary.cpp): a key is found by the
// engine's own HashMap probe, under the hash Variant::recursive_hash gives it, and compares with
// StringLikeVariantComparator as Array's search does (array.odin). The in-place lookup handles a key
// that is nil, a bool, an int, a float, a String, a StringName or a RID; a key of any other type, or
// one a typed Dictionary would convert or reject, goes to the engine.

// True when a Dictionary is the engine's DictionaryPrivate as `dict_map` reads it, and its
// StringNames keep their hash at `name_hash_offset`. `check_dict_layout` decides it at load; without
// it every read calls the engine.
@(private)
dict_layout_known: bool

// True on Godot 4.8 and later, whose Dictionary::assign moves the HashMap it converted into the
// Dictionary, keeping that map's capacity; 4.7 copies it into the Dictionary's own map, which
// starts at DICT_MIN_CAPACITY_INDEX. `check_dict_layout` sets it at load (`dict_converted`). Other
// 4.8 changes read it too: the recursion errors of variant_text.odin and the bool `<=` and `>=` of
// `scalar_compare`.
@(private)
dict_48: bool

// True when `dict_layout_known` and a typed Dictionary's key and value scripts lie where
// `same_container_type` reads them. `check_dict_layout` decides it at load; without it
// `is_same_typed`, `is_same_typed_key` and `is_same_typed_value` call the engine.
@(private)
dict_same_typed_known: bool

// Where DictionaryPrivate keeps its HashMap: after its 32-bit reference count, padded to 8 bytes,
// and its read-only pointer.
@(private)
DICT_MAP_OFFSET :: 16

// Where DictionaryPrivate keeps the key type of a typed Dictionary, the first field of its first
// ContainerTypeValidate, after the HashMap. NIL when the keys are untyped.
@(private)
DICT_KEY_TYPE_OFFSET :: DICT_MAP_OFFSET + size_of(Dict_Map)

// Where DictionaryPrivate keeps the value type of a typed Dictionary, the first field of its second
// ContainerTypeValidate: past the first one, `container_size` bytes. NIL when the values are
// untyped. `check_dict_layout` sets it at load.
@(private)
dict_value_type_offset: uintptr

// The engine's HashMap<Variant, Variant> (core/templates/hash_map.h): a Robin Hood table of
// `hash_table_size_primes[capacity_idx]` slots, each an element pointer and its key's hash, 0 for
// an empty slot, with the elements also linked in insertion order.
@(private)
Dict_Map :: struct {
	elements:     [^]^Dict_Element,
	hashes:       [^]u32,
	head, tail:   ^Dict_Element,
	capacity_idx: u32,
	size:         u32,
}

// The engine's HashMapElement<Variant, Variant>.
@(private)
Dict_Element :: struct {
	next, prev: ^Dict_Element,
	key, value: Variant,
}

// Where each ContainerTypeValidate keeps `where`, the name it gives in its errors, when
// `container_where`: after its type (padded to 8 bytes), class name and script.
@(private)
CONTAINER_WHERE_OFFSET :: 24

// Where DictionaryPrivate keeps its typed fallback Variant pointer, its last field, after the value
// type's ContainerTypeValidate. DictionaryPrivate ends after it, `dict_private_size` bytes in: 128
// with `where`, 112 without. `check_dict_layout` sets both at load.
@(private)
dict_fallback_offset: uintptr
@(private)
dict_private_size: uintptr

// True when `dict_layout_known`, `name_layout_known`, and a DictionaryPrivate is dict_private_size
// bytes that `dict_made` can allocate and fill as memnew(DictionaryPrivate) does.
// `check_dict_layout` decides it at load; without it `duplicate`, `duplicate_deep` and `merged`
// call the engine.
@(private)
dict_private_known: bool

#assert(size_of(Dict_Map) == 40)
#assert(offset_of(Dict_Element, key) == 16)
#assert(size_of(Dictionary) == size_of(rawptr))

// The engine's hash_table_size_primes, the slot counts a HashMap grows through.
@(private)
DICT_PRIMES := [29]u32{
	5, 13, 23, 47, 97, 193, 389, 769, 1543, 3079, 6151, 12289, 24593, 49157, 98317, 196613, 393241,
	786433, 1572869, 3145739, 6291469, 12582917, 25165843, 50331653, 100663319, 201326611, 402653189,
	805306457, 1610612741,
}

// `2^64 / DICT_PRIMES[i]` rounded up, hash_table_size_primes_inv of core/templates/hashfuncs.h, for
// `dict_mod`.
@(private)
DICT_PRIMES_INV := [29]u64{
	3689348814741910324, 1418980313362273202, 802032351030850071, 392483916461905354,
	190172619316593316, 95578984837873325, 47420935922132524, 23987963684927896, 11955116055547344,
	5991147799191151, 2998982941588287, 1501077717772769, 750081082979285, 375261795343686,
	187625172388393, 93822606204624, 46909513691883, 23456218233098, 11728086747027, 5864041509391,
	2932024948977, 1466014921160, 733007198436, 366503839517, 183251896093, 91625960335, 45812983922,
	22906489714, 11453246088,
}

// `n % DICT_PRIMES[i]` with no division, as the engine's fastmod computes it: exact for any 32-bit
// `n` (Lemire, Kaser and Kurz, "Faster Remainder by Direct Computation").
// wraps: the low 64 bits of the first product are the remainder, as a fraction
@(private)
dict_mod :: #force_inline proc "contextless" (n: u32, i: u32) -> u32 {
	return u32((u128(DICT_PRIMES_INV[i] * u64(n)) * u128(DICT_PRIMES[i])) >> 64)
}

// Where a StringName's data keeps the hash of its name: after the reference count, the static count
// and the name, and in a build with DEBUG_ENABLED a reference counter too. `check_dict_layout` finds
// it at load. A StringName's data keeps its name String at byte 8.
@(private)
name_hash_offset: uintptr

@(private)
NAME_TEXT_OFFSET :: 8

// The HashMap of `d`. Only when `dict_layout_known`.
@(private)
dict_map :: #force_inline proc "contextless" (d: ^Dictionary) -> ^Dict_Map {
	return (^Dict_Map)(uintptr((^rawptr)(d)^) + DICT_MAP_OFFSET)
}

// Where DictionaryPrivate keeps its read-only pointer, nil until `make_read_only`: after its
// reference count, before the HashMap.
@(private)
DICT_READ_ONLY_OFFSET :: 8

// Whether `d` was made read-only. Only when `dict_layout_known`.
@(private)
dict_read_only :: #force_inline proc "contextless" (d: ^Dictionary) -> bool {
	return (^rawptr)(uintptr((^rawptr)(d)^) + DICT_READ_ONLY_OFFSET)^ != nil
}

// The key type `d` is typed with, NIL when untyped. Only when `dict_layout_known`.
@(private)
dict_key_type :: #force_inline proc "contextless" (d: ^Dictionary) -> gde.VariantType {
	return gde.VariantType((^i32)(uintptr((^rawptr)(d)^) + DICT_KEY_TYPE_OFFSET)^)
}

// The value type `d` is typed with, NIL when untyped. Only when `dict_layout_known`.
@(private)
dict_value_type :: #force_inline proc "contextless" (d: ^Dictionary) -> gde.VariantType {
	return gde.VariantType((^i32)(uintptr((^rawptr)(d)^) + dict_value_type_offset)^)
}

// Whether `d` and `other` have equal ContainerTypes `at` bytes into their storage, the key type or
// the value type. `other` is read from its value, as `array_stored_same_typed` reads its Array.
// Only when `dict_same_typed_known`.
@(private)
dict_same_typed :: #force_inline proc "contextless" (d: ^Dictionary, other: Dictionary, at: uintptr) -> bool {
	return same_container_type(uintptr((^rawptr)(d)^) + at, uintptr(transmute(rawptr)other) + at)
}

// How Dictionary::assign takes the keys, or the values for `at` dict_value_type_offset, of `other`
// into `d`: SHARE for ContainerTypes the same, else `object_take` when either is typed OBJECT, else
// ENGINE, which leaves builtin types to `dict_converts`. Only when `dict_same_typed_known`.
@(private)
dict_object_take :: #force_inline proc "contextless" (d: ^Dictionary, other: Dictionary, at: uintptr) -> (take: Object_Take, tag: rawptr) {
	x, y := uintptr((^rawptr)(d)^) + at, uintptr(transmute(rawptr)other) + at
	if same_container_type(x, y) { return .SHARE, nil }
	if (^i32)(x)^ != i32(gde.VariantType.OBJECT) && (^i32)(y)^ != i32(gde.VariantType.OBJECT) { return }
	return object_take(x, y)
}

// The entry count of `d`, read from its storage. Only when `dict_layout_known`; the generated `size`
// and `is_empty` use it then.
dict_stored_size :: #force_inline proc "contextless" (d: ^Dictionary) -> i64 {
	return i64(dict_map(d).size)
}

// The capacity of the HashMap of `d`, in slots, read from its storage: the prime of its capacity
// index, which it keeps before its slot arrays are made. -1 before `dict_layout_known` and for an
// index past the primes.
dictionary_stored_capacity :: proc "contextless" (d: ^Dictionary) -> i64 {
	if !dict_layout_known { return -1 }
	ci := dict_map(d).capacity_idx
	return -1 if ci >= len(DICT_PRIMES) else i64(DICT_PRIMES[ci])
}

// hash_one_uint64 of core/templates/hashfuncs.h.
// wraps: modulo 2^64, as the engine does
@(private)
hash_one_u64 :: #force_inline proc "contextless" (x: u64) -> u32 {
	v := ~x + (x << 18)
	v ~= v >> 31
	v *= 21
	v ~= v >> 11
	v += v << 6
	v ~= v >> 22
	return u32(v)
}

// hash_murmur3_one_32 of core/templates/hashfuncs.h.
@(private)
murmur3_one_32 :: #force_inline proc "contextless" (x, seed: u32) -> u32 {
	return murmur3_one_32_by(x, seed, 0xcc9e2d51)
}

// hash_murmur3_one_32's first multiplier, 0xcc9e2d51, stored at load before the layout checks.
// A loop that hashes many values reads it once and passes it to `murmur3_one_32_by`.
@(private)
murmur_c1: u32

// murmur3_one_32 with its first multiplier `c1` given. With the constant, LLVM folds the shift of the
// rotate after it into a second multiply; read from `murmur_c1`, the rotate stays one `rol`, which
// takes a tenth off hashing 64 ints. A lone hash keeps the constant, since the load costs more than
// the multiply it saves.
// wraps: modulo 2^32, as the engine does
@(private)
murmur3_one_32_by :: #force_inline proc "contextless" (x, seed, c1: u32) -> u32 {
	k := x * c1
	k = (k << 15) | (k >> 17)
	k *= 0x1b873593
	h := seed ~ k
	h = (h << 13) | (h >> 19)
	return h * 5 + 0xe6546b64
}

// hash_murmur3_one_double of core/templates/hashfuncs.cpp, from HASH_MURMUR3_SEED: -0 hashes as 0
// and every NaN as the quiet NaN.
@(private)
murmur3_one_double :: #force_inline proc "contextless" (x: f64) -> u32 {
	bits := transmute(u64)x
	if x == 0 { bits = 0 } else if x != x { bits = 0x7ff8000000000000 }
	return murmur3_one_32(u32(bits >> 32), murmur3_one_32(u32(bits), 0x7F07C65))
}

// String::hash of core/string/ustring.cpp: djb2 over the characters up to the first 0.
// wraps: modulo 2^32, as the engine does
@(private)
string_djb2 :: #force_inline proc "contextless" (s: ^String) -> u32 {
	h := u32(5381)
	p := ([^]u32)((^rawptr)(s)^)
	if p == nil { return h }
	n := string_stored_length(s)
	i := i64(0)
	// Two characters a step, (h * 33 + a) * 33 + b multiplied out, so each step waits on one
	// multiply of `h` where two single steps wait on two.
	for ; i + 1 < n; i += 2 {
		a, b := p[i], p[i + 1]
		if a == 0 || b == 0 { break }
		h = h * (33 * 33) + (a * 33 + b)
	}
	for ; i < n; i += 1 {
		if p[i] == 0 { break }
		h = h * 33 + p[i]
	}
	return h
}

// The hash the engine's HashMap files key `k` under: Variant::recursive_hash, with 0, which marks
// an empty slot, made 1. An Object hashes by the Object* its Variant holds, as hash_one_uint64,
// even once freed. False for a key type whose hash the engine computes.
@(private)
dict_key_hash :: #force_inline proc "contextless" (k: ^Variant) -> (u32, bool) {
	at := rawptr(&k._opaque[1])
	h: u32
	#partial switch variant_tag(k) {
	case .NIL:         h = 0
	case .BOOL:        h = u32((^u8)(at)^ != 0)
	case .INT, .RID:   h = hash_one_u64((^u64)(at)^)
	case .FLOAT:       h = murmur3_one_double((^f64)(at)^)
	case .STRING:      h = string_djb2((^String)(at))
	case .STRING_NAME:
		h = name_stored_hash((^StringName)(at))
	case .OBJECT:      h = hash_one_u64(u64(k._opaque[VARIANT_DATA_WORD + 1]))
	case:
		return 0, false
	}
	return max(h, 1), true
}

// The hash StringName `n` keeps in its data: the engine's StringName::hash. The empty StringName,
// which has no data, hashes as the empty String does. Only when `dict_layout_known`.
@(private)
name_stored_hash :: #force_inline proc "contextless" (n: ^StringName) -> u32 {
	p := (^rawptr)(n)^
	return 5381 if p == nil else (^u32)(uintptr(p) + name_hash_offset)^
}

// The text of StringName `n`, borrowed, empty when `n` is.
@(private)
name_text :: #force_inline proc "contextless" (n: ^StringName) -> ^String {
	@(static) empty: String
	p := (^rawptr)(n)^
	return &empty if p == nil else (^String)(uintptr(p) + NAME_TEXT_OFFSET)
}

// Whether stored key `x` equals key `k` under StringLikeVariantComparator: hash_compare when both
// have the same type, a String and a StringName by text, and never otherwise. Two Objects compare
// as hash_compare's OP_EQUAL compares them (`object_same`).
@(private)
dict_key_same :: #force_inline proc "contextless" (x, k: ^Variant) -> bool {
	xt, kt := variant_tag(x), variant_tag(k)
	xa, ka := rawptr(&x._opaque[1]), rawptr(&k._opaque[1])
	if xt != kt {
		if xt == .STRING && kt == .STRING_NAME { return elem_eq((^String)(xa), name_text((^StringName)(ka))) }
		if xt == .STRING_NAME && kt == .STRING { return elem_eq(name_text((^StringName)(xa)), (^String)(ka)) }
		return false
	}
	if kt == .OBJECT { return object_same(x, k) }
	#partial switch array_elem(kt) {
	case .NIL:    return true
	case .BOOL:   return array_value_same(u8, x, k)
	case .WORD:   return array_value_same(i64, x, k)
	case .DOUBLE: return array_value_same(f64, x, k)
	case .STRING: return array_value_same(String, x, k)
	case .NAME:   return array_value_same(rawptr, x, k)
	}
	return false
}

// Whether Objects `x` and `k` are equal as OperatorEvaluatorEqualObject finds them: the same live
// Object, or neither one live (ObjectDB::get_instance of each ObjectID, null for a null or freed
// Object). An ObjectID is never reused, so equal IDs are equal; a RefCounted's, with bit 63 set,
// is live while a Variant holds it, so only two other IDs need the lookup.
@(private)
object_same :: proc "contextless" (x, k: ^Variant) -> bool {
	a, b := x._opaque[VARIANT_DATA_WORD], k._opaque[VARIANT_DATA_WORD]
	if a == b { return true }
	return object_dead(a) && object_dead(b)
}

// Whether no live Object has ObjectID `id`: 0, or not a RefCounted's and gone from ObjectDB.
@(private)
object_dead :: #force_inline proc "contextless" (id: u64) -> bool {
	if id == 0 { return true }
	return id & (1 << 63) == 0 && gde.object_get_instance_from_id(gde.ObjectInstanceID(id)) == nil
}

// Whether ContainerTypeValidate::validate passes `v` as given into the key (`at`
// DICT_KEY_TYPE_OFFSET) or value (dict_value_type_offset) type of `d`, typed OBJECT, as
// `container_object_fits` passes it. Only when `dict_same_typed_known`.
@(private)
dict_object_fits :: #force_inline proc "contextless" (d: ^Dictionary, v: ^Variant, at: uintptr) -> bool {
	return container_object_fits(uintptr((^rawptr)(d)^) + at, v)
}

// The element of `d` whose key equals `k`, nil when none does, found by the engine's probe: from
// slot `hash % capacity` on, until an empty slot or one whose element sits nearer its own first
// slot than the probe has come. Also the slot it was found in, or with no element the slot the probe
// stopped at, where `dict_file` files the key unless a rehash comes first (DICT_NO_SLOT when the
// probe did not run or went round every slot), and the key's hash `h`, which adding and erasing
// reuse. False when the engine answers: before `check_dict_layout` proved the layout,
// for a key of a type the probe does not hash, for one a typed Dictionary would convert, and for
// one an OBJECT key type leaves to it (`dict_object_fits`).
@(private)
dict_find :: #force_inline proc "contextless" (d: ^Dictionary, k: ^Variant) -> (e: ^Dict_Element, at, h: u32, ok: bool) {
	if !dict_layout_known { return nil, 0, 0, false }
	typed := dict_key_type(d)
	if typed == .OBJECT {
		if !dict_same_typed_known || !dict_object_fits(d, k, DICT_KEY_TYPE_OFFSET) { return nil, 0, 0, false }
	} else if typed != .NIL && typed != variant_tag(k) {
		return nil, 0, 0, false
	}
	h, ok = dict_key_hash(k)
	if !ok { return nil, 0, 0, false }
	m := dict_map(d)
	if m.elements == nil || m.size == 0 { return nil, DICT_NO_SLOT, h, true }
	if m.capacity_idx >= len(DICT_PRIMES) { return nil, 0, 0, false }
	ci := m.capacity_idx
	capacity := DICT_PRIMES[ci]
	at = dict_mod(h, ci)
	for distance in 0 ..< capacity {
		held := m.hashes[at]
		if held == 0 { return nil, at, h, true }
		if held == h {
			// An element with the key's own hash has the key's first slot, so its distance is the
			// probe's and the stop test cannot pass: the keys are compared with no fastmod.
			if dict_key_same(&m.elements[at].key, k) { return m.elements[at], at, h, true }
		} else {
			probe := at + capacity - dict_mod(held, ci)
			if probe >= capacity { probe -= capacity }
			if distance > probe { return nil, at, h, true }
		}
		at += 1
		if at == capacity { at = 0 }
	}
	return nil, DICT_NO_SLOT, h, true
}

// `dict_find`'s slot when it has none for `dict_file` to start at.
@(private)
DICT_NO_SLOT :: max(u32)

// `dict_find`'s element alone.
@(private)
dict_lookup :: #force_inline proc "contextless" (d: ^Dictionary, k: ^Variant) -> (^Dict_Element, bool) {
	e, _, _, ok := dict_find(d, k)
	return e, ok
}

// Dictionary.has in place: whether a key equals `key`. False when the engine answers.
dict_stored_has :: #force_inline proc "contextless" (d: ^Dictionary, key: Variant) -> (bool, bool) {
	key := variant_reload(key)
	e, ok := dict_lookup(d, (^Variant)(&key))
	return e != nil, ok
}

// Dictionary.has_all in place: whether every element of `keys` is a key of `d`, false at the first
// that is not. False when the engine answers, as it does when one of the keys before the first
// missing one is of a type the probe does not hash.
dict_stored_has_all :: proc "contextless" (d: ^Dictionary, keys: Array) -> (bool, bool) {
	if !array_layout_known { return false, false }
	keys := keys
	for &k in array_stored(&keys) {
		e, ok := dict_lookup(d, &k)
		if !ok { return false, false }
		if e == nil { return false, true }
	}
	return true, true
}

// Dictionary.get in place: a copy of the value `key` maps to, or of `default` when no key equals
// it. False when the engine answers.
dict_stored_get :: #force_inline proc "contextless" (d: ^Dictionary, key, default: Variant) -> (Variant, bool) {
	key := variant_reload(key)
	e, ok := dict_lookup(d, (^Variant)(&key))
	if !ok { return {}, false }
	if e != nil { return stored_copy(&e.value), true }
	default := variant_reload(default)
	return stored_copy((^Variant)(&default)), true
}

// Whether `d`, whose values are typed `typed` (NIL when untyped), keeps `v` as given, as
// ContainerTypeValidate passes it: any value when untyped, a value of that type, and for an Object
// type what `dict_object_fits` passes. False for a value the engine converts, checks or refuses.
@(private)
dict_value_fits :: #force_inline proc "contextless" (d: ^Dictionary, v: ^Variant, typed: gde.VariantType) -> bool {
	if typed == .NIL { return true }
	if typed == .OBJECT { return dict_same_typed_known && dict_object_fits(d, v, dict_value_type_offset) }
	return variant_tag(v) == typed
}

// Dictionary.set in place: the value `key` maps to becomes a copy of `value`, made by
// `stored_copy`, the old value released by `stored_release` after the copy is taken; a key not in
// `d` yet is added (`dict_add`). True when stored, as the engine's set then returns. False with
// nothing written when the engine must do more: a read-only Dictionary, where it prints its error;
// a key the lookup leaves to the engine; a value `dict_value_fits` leaves to it; and an add
// `dict_add` leaves to it. The generated `set` tries this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_set :: proc "contextless" (d: ^Dictionary, key, value: Variant) -> bool {
	if !dict_layout_known || dict_read_only(d) { return false }
	key := variant_reload(key)
	value := variant_reload(value)
	typed := dict_value_type(d)
	if !dict_value_fits(d, (^Variant)(&value), typed) { return false }
	e, at, h, ok := dict_find(d, (^Variant)(&key))
	if !ok { return false }
	if e == nil { return dict_add(d, h, (^Variant)(&key), (^Variant)(&value), at) != nil }
	if stored_put(&e.value, (^Variant)(&value), typed) { return true }
	v := stored_copy((^Variant)(&value))
	stored_replace(&e.value, &v)
	return true
}

// Dictionary.get_or_add in place: a copy of the value `key` maps to; for a key not in `d` yet, it
// is first added (`dict_add`) with a copy of `default`. False when the engine answers: for a key
// the lookup leaves to it, and, for a key not in `d`, on a read-only Dictionary, whose scratch
// value the engine writes instead, for a `default` `dict_value_fits` leaves to it, and for an add
// `dict_add` leaves to it.
dict_stored_get_or_add :: proc "contextless" (d: ^Dictionary, key, default: Variant) -> (Variant, bool) {
	key := variant_reload(key)
	e, at, h, ok := dict_find(d, (^Variant)(&key))
	if !ok { return {}, false }
	if e == nil {
		default := variant_reload(default)
		if dict_read_only(d) || !dict_value_fits(d, (^Variant)(&default), dict_value_type(d)) { return {}, false }
		e = dict_add(d, h, (^Variant)(&key), (^Variant)(&default), at)
		if e == nil { return {}, false }
	}
	return stored_copy(&e.value), true
}

// HashMap's MIN_CAPACITY_INDEX, the smallest capacity index a rehash grows to.
@(private)
DICT_MIN_CAPACITY_INDEX :: 2

// New slot arrays for capacity index `ci`, as HashMap allocates them: the hashes zeroed, all slots
// empty, and the element pointers unset. False with nothing allocated when the allocator fails.
@(private)
dict_tables :: proc "contextless" (ci: u32) -> (elements: [^]^Dict_Element, hashes: [^]u32, ok: bool) {
	n := uint(DICT_PRIMES[ci])
	hashes = ([^]u32)(static_alloc(n * size_of(u32)))
	if hashes == nil { return nil, nil, false }
	elements = ([^]^Dict_Element)(static_alloc(n * size_of(rawptr)))
	if elements == nil {
		static_free(hashes)
		return nil, nil, false
	}
	intrinsics.mem_zero(hashes, int(n) * size_of(u32))
	return elements, hashes, true
}

// Files element `e`, whose key hashes as `h`, into a free slot of `m`, as HashMap::_insert_element
// files one: from slot `h % capacity` on, it takes the first empty slot, and on the way it swaps
// with each element that sits nearer its own first slot than `e` has come, which then goes on in
// its place. `m` has a free slot. `from`, unless DICT_NO_SLOT, is the slot `dict_find` stopped at
// for `h` in `m` as it is: every slot before it on the way neither is empty nor swaps, so the walk
// starts there.
@(private)
dict_file :: proc "contextless" (m: ^Dict_Map, h: u32, e: ^Dict_Element, from := DICT_NO_SLOT) {
	ci := m.capacity_idx
	capacity := DICT_PRIMES[ci]
	h, e := h, e
	home := dict_mod(h, ci)
	at, distance := home, u32(0)
	if from != DICT_NO_SLOT {
		at = from
		distance = from + capacity - home
		if distance >= capacity { distance -= capacity }
	}
	for _ in 0 ..< capacity {
		held := m.hashes[at]
		if held == 0 {
			m.hashes[at], m.elements[at] = h, e
			m.size += 1
			return
		}
		probe := at + capacity - dict_mod(held, ci)
		if probe >= capacity { probe -= capacity }
		if probe < distance {
			m.hashes[at], h = h, held
			m.elements[at], e = e, m.elements[at]
			distance = probe
		}
		at += 1
		if at == capacity { at = 0 }
		distance += 1
	}
}

// Moves the elements of `m` to new slot arrays of capacity index `at_least`, raised to
// DICT_MIN_CAPACITY_INDEX, as HashMap::_resize_and_rehash does: each old slot in order is filed
// again (`dict_file`), then the old arrays are freed. False with nothing changed when the allocator
// fails.
@(private)
dict_rehash :: proc "contextless" (m: ^Dict_Map, at_least: u32) -> bool {
	ci := max(at_least, DICT_MIN_CAPACITY_INDEX)
	elements, hashes, ok := dict_tables(ci)
	if !ok { return false }
	old_elements, old_hashes := m.elements, m.hashes
	old_capacity := DICT_PRIMES[m.capacity_idx]
	m.elements, m.hashes, m.capacity_idx, m.size = elements, hashes, ci, 0
	for i in 0 ..< old_capacity {
		if old_hashes[i] != 0 { dict_file(m, old_hashes[i], old_elements[i]) }
	}
	static_free(old_elements)
	static_free(old_hashes)
	return true
}

// Adds key `k`, hashing as `h`, which `dict_find` answered for and found no equal of in `d`, with a copy of
// `v`, as HashMap::_insert adds one: the slot arrays made on the first add (`dict_tables`), grown
// to the next capacity once the new size would pass 3/4 of it (`dict_rehash`), the new element,
// holding copies of both made by `stored_copy`, linked last in insertion order and filed by its
// key's hash (`dict_file`), from slot `from` when `dict_find` gave one and no rehash came between.
// The new element; nil with no key added when the engine must add it: at the largest capacity,
// where it prints its error, and when the allocator fails.
@(private)
dict_add :: proc "contextless" (d: ^Dictionary, h: u32, k, v: ^Variant, from := DICT_NO_SLOT) -> ^Dict_Element {
	from := from
	m := dict_map(d)
	if m.capacity_idx >= len(DICT_PRIMES) { return nil }
	if m.elements == nil {
		elements, hashes, ok := dict_tables(m.capacity_idx)
		if !ok { return nil }
		m.elements, m.hashes = elements, hashes
	}
	// The engine compares in float: `_size + 1 > MAX_OCCUPANCY * capacity`.
	if f32(m.size + 1) > 0.75 * f32(DICT_PRIMES[m.capacity_idx]) {
		if m.capacity_idx + 1 == len(DICT_PRIMES) || !dict_rehash(m, m.capacity_idx + 1) { return nil }
		from = DICT_NO_SLOT
	}
	e := (^Dict_Element)(static_alloc(size_of(Dict_Element)))
	if e == nil { return nil }
	e.key = stored_copy(k)
	e.value = stored_copy(v)
	e.next, e.prev = nil, m.tail
	if m.tail == nil { m.head = e } else { m.tail.next = e }
	m.tail = e
	dict_file(m, h, e, from)
	return e
}

// Releases the value, then the key, of element `e`, as its destructor does, and frees it.
@(private)
dict_element_free :: #force_inline proc "contextless" (e: ^Dict_Element) {
	stored_release(&e.value)
	stored_release(&e.key)
	static_free(e)
}

// Takes element `e` of `m`, in slot `at`, out, as HashMap::erase does: from its slot on,
// each next element not in its own first slot moves back one, the last slot moved from is left
// empty, and `e` is unlinked from insertion order and freed (`dict_element_free`).
@(private)
dict_remove :: proc "contextless" (m: ^Dict_Map, e: ^Dict_Element, at: u32) {
	ci := m.capacity_idx
	capacity := DICT_PRIMES[ci]
	at := at
	next := at + 1
	if next == capacity { next = 0 }
	for _ in 0 ..< capacity {
		held := m.hashes[next]
		if held == 0 || dict_mod(held, ci) == next { break }
		m.hashes[at], m.hashes[next] = held, m.hashes[at]
		m.elements[at], m.elements[next] = m.elements[next], m.elements[at]
		at = next
		next += 1
		if next == capacity { next = 0 }
	}
	m.hashes[at] = 0
	if m.head == e { m.head = e.next }
	if m.tail == e { m.tail = e.prev }
	if e.prev != nil { e.prev.next = e.next }
	if e.next != nil { e.next.prev = e.prev }
	dict_element_free(e)
	m.size -= 1
}

// Dictionary.erase in place: whether a key equals `key`, that entry taken out (`dict_remove`).
// False when the engine answers: a read-only Dictionary, where it prints its error, and a key the
// lookup leaves to it. The generated `erase` tries this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_erase :: proc "contextless" (d: ^Dictionary, key: Variant) -> (bool, bool) {
	if !dict_layout_known || dict_read_only(d) { return false, false }
	key := variant_reload(key)
	e, at, _, ok := dict_find(d, (^Variant)(&key))
	if !ok { return false, false }
	if e == nil { return false, true }
	dict_remove(dict_map(d), e, at)
	return true, true
}

// Dictionary.clear in place, as HashMap::clear empties one: each element, last to first, freed
// (`dict_element_free`), every slot made empty, the slot arrays kept. False with nothing changed
// when the engine answers: a read-only Dictionary, where it prints its error. The generated
// `clear` tries this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_clear :: proc "contextless" (d: ^Dictionary) -> bool {
	if !dict_layout_known || dict_read_only(d) { return false }
	m := dict_map(d)
	if m.elements == nil || m.size == 0 { return true }
	if m.capacity_idx >= len(DICT_PRIMES) { return false }
	e := m.tail
	for _ in 0 ..< m.size {
		prev := e.prev
		dict_element_free(e)
		e = prev
	}
	intrinsics.mem_zero(m.hashes, int(DICT_PRIMES[m.capacity_idx]) * size_of(u32))
	m.head, m.tail, m.size = nil, nil, 0
	return true
}

// A new empty Dictionary typed as `d`, allocated as memnew(DictionaryPrivate) allocates one
// (`static_alloc`): a reference count of 1, no read-only proxy, an empty HashMap of capacity index
// DICT_MIN_CAPACITY_INDEX with no slot arrays, no typed fallback, and the key and value
// ContainerTypeValidates of `d` copied, each class name with one more reference, as
// Dictionary::recursive_duplicate types its copy. Not ok, with nothing made, when the engine must
// make it: before `dict_private_known`, for keys or values typed with a script, whose references
// the engine counts, and when the allocator fails.
@(private)
dict_made :: proc "contextless" (d: ^Dictionary) -> (out: Dictionary, ok: bool) {
	if !dict_private_known { return }
	from := uintptr((^rawptr)(d)^)
	if (^rawptr)(from + DICT_KEY_TYPE_OFFSET + 16)^ != nil || (^rawptr)(from + dict_value_type_offset + 16)^ != nil { return }
	p := static_alloc(uint(dict_private_size))
	if p == nil { return }
	intrinsics.mem_zero(p, DICT_KEY_TYPE_OFFSET)
	(^u32)(p)^ = 1
	(^Dict_Map)(uintptr(p) + DICT_MAP_OFFSET).capacity_idx = DICT_MIN_CAPACITY_INDEX
	to := uintptr(p)
	intrinsics.mem_copy_non_overlapping(rawptr(to + DICT_KEY_TYPE_OFFSET), rawptr(from + DICT_KEY_TYPE_OFFSET), dict_fallback_offset - DICT_KEY_TYPE_OFFSET)
	name_ref((^StringName)(to + DICT_KEY_TYPE_OFFSET + 8))
	name_ref((^StringName)(to + dict_value_type_offset + 8))
	(^rawptr)(to + dict_fallback_offset)^ = nil
	(^rawptr)(&out)^ = p
	return out, true
}

// The `where` of an untyped Dictionary's key and value ContainerTypeValidates, the engine's static
// "container" string, read by `check_dict_layout` from a Dictionary the engine made, for
// `dict_untyped`.
@(private)
dict_untyped_where: [2]rawptr

// A new empty untyped Dictionary, its DictionaryPrivate allocated as Dictionary() allocates one
// (core/variant/dictionary.cpp of Godot 4.7-stable): a reference count of 1, no read-only proxy, an
// empty HashMap of capacity index DICT_MIN_CAPACITY_INDEX with no slot arrays, key and value
// ContainerTypeValidates of type NIL with no class name or script, their `where` the engine's
// "container", and no typed fallback. Not ok, with nothing made, before `dict_private_known` and
// when the allocator fails.
@(private)
dict_untyped :: #force_inline proc "contextless" () -> (out: Dictionary, ok: bool) {
	return dict_blank(.NIL, .NIL, dict_untyped_where)
}

// The `where` of a typed Dictionary's key and value ContainerTypeValidates, the engine's static
// "TypedDictionary.Key" and "TypedDictionary.Value" strings, read by `check_dict_layout` from a
// Dictionary the engine typed, for `dict_typed`.
@(private)
dict_typed_where: [2]rawptr

// A new empty Dictionary with keys of type `key` and values of type `value`, no class names or
// scripts, its DictionaryPrivate allocated as Dictionary() allocates one and the `where` of its key
// and value ContainerTypeValidates set to `named`, as `dict_untyped` and `dict_typed` describe. Not
// ok, with nothing made, before `dict_private_known` and when the allocator fails.
@(private)
dict_blank :: proc "contextless" (key, value: gde.VariantType, named: [2]rawptr) -> (out: Dictionary, ok: bool) {
	if !dict_private_known { return }
	p := static_alloc(uint(dict_private_size))
	if p == nil { return }
	intrinsics.mem_zero(p, dict_private_size)
	at := uintptr(p)
	(^u32)(p)^ = 1
	(^Dict_Map)(at + DICT_MAP_OFFSET).capacity_idx = DICT_MIN_CAPACITY_INDEX
	(^i32)(at + DICT_KEY_TYPE_OFFSET)^ = i32(key)
	(^i32)(at + dict_value_type_offset)^ = i32(value)
	if container_where {
		(^rawptr)(at + DICT_KEY_TYPE_OFFSET + CONTAINER_WHERE_OFFSET)^ = named[0]
		(^rawptr)(at + dict_value_type_offset + CONTAINER_WHERE_OFFSET)^ = named[1]
	}
	(^rawptr)(&out)^ = p
	return out, true
}

// Whether a ContainerTypeValidate typed `t` with no class name or script takes the keys or values
// of one typed `from` as Dictionary::assign takes them whole: `t` untyped, or both the same builtin
// type.
@(private)
dict_takes_as_is :: #force_inline proc "contextless" (t, from: gde.VariantType) -> bool {
	return t == .NIL || (t == from && t != .OBJECT)
}

// The typed Dictionary constructor in place (Dictionary::Dictionary(const Dictionary &, uint32_t,
// const StringName &, const Variant &, uint32_t, const StringName &, const Variant &) in
// core/variant/dictionary.cpp of Godot 4.7-stable) for key and value types with no script: a new
// Dictionary as `dict_untyped` makes one, typed as Dictionary::set_typed types it, a class name
// with one more reference for an OBJECT type, its `where`s the engine's "TypedDictionary.Key" and
// "TypedDictionary.Value" even for NIL, then Dictionary::assign of `base` as `dict_stored_assign`
// makes it. Not ok, with nothing made, when the engine must construct: for an out-of-range type, a
// class name on a type other than OBJECT or a script, which it checks, an assign
// `dict_stored_assign` leaves to it, before `dict_private_known` and when the allocator fails. The
// generated typed constructor tries this first (tools/odin_bindgen.py LIFETIME_IN_PLACE).
@(private)
dict_typed :: proc "contextless" (base: ^Dictionary, key_type: i64, key_class: ^StringName, key_script: ^Variant, value_type: i64, value_class: ^StringName, value_script: ^Variant) -> (out: Dictionary, ok: bool) {
	top := i64(gde.VariantType.OBJECT)
	if !dict_private_known || !dict_same_typed_known || key_type < 0 || key_type > top || value_type < 0 || value_type > top { return }
	if variant_tag(key_script) != .NIL || variant_tag(value_script) != .NIL { return }
	kt, vt := gde.VariantType(key_type), gde.VariantType(value_type)
	if ((^rawptr)(key_class)^ != nil && kt != .OBJECT) || ((^rawptr)(value_class)^ != nil && vt != .OBJECT) { return }
	out = dict_blank(kt, vt, dict_typed_where) or_return
	p := uintptr((^rawptr)(&out)^)
	(^StringName)(p + DICT_KEY_TYPE_OFFSET + 8)^ = name_ref(key_class)
	(^StringName)(p + dict_value_type_offset + 8)^ = name_ref(value_class)
	if !dict_stored_assign(&out, base^) {
		destroy[.DICTIONARY](&out)
		return {}, false
	}
	return out, true
}

// Whether Dictionary::assign takes or converts in house every key, or with `VALUES` every value, of
// `m`, whose keys or values are typed `from`, for a Dictionary typed `t`: when it takes them whole
// (`dict_takes_as_is`); when `t` or `from` is OBJECT, as `take` from `object_take` allows, each
// passing `object_fits` against `tag` for CHECK; otherwise when each is a `t` or one
// `array_converts` lists, all of them one when `from` is typed. False when the engine must convert,
// check or reject one.
@(private)
dict_converts :: proc "contextless" (m: ^Dict_Map, t, from: gde.VariantType, take: Object_Take, tag: rawptr, $VALUES: bool) -> bool {
	if dict_takes_as_is(t, from) { return true }
	if t == .OBJECT || from == .OBJECT {
		if take != .CHECK { return take == .SHARE }
		e := m.head
		seen: rawptr
		for _ in 0 ..< m.size {
			if !object_fits(&e.value when VALUES else &e.key, tag, &seen) { return false }
			e = e.next
		}
		return true
	}
	if from != .NIL && !array_converts(from, t) { return false }
	e := m.head
	for _ in 0 ..< m.size {
		u := variant_tag(&e.value when VALUES else &e.key)
		if u != t && !array_converts(u, t) { return false }
		e = e.next
	}
	return true
}

// Stored `x` as a Dictionary typed `t` holds it: `x` itself when `t` is NIL or OBJECT, which takes
// NIL and Objects as they are, or `x` is a `t`, else the `t` `array_convert` writes to `tmp`, which
// holds no reference and needs no release.
@(private)
dict_as :: #force_inline proc "contextless" (x, tmp: ^Variant, t: gde.VariantType) -> ^Variant {
	if t == .NIL || t == .OBJECT || variant_tag(x) == t { return x }
	array_convert(tmp, t, x)
	return tmp
}

// The capacity index HashMap(size) reserves: the smallest whose prime is at least `size`, even one
// below DICT_MIN_CAPACITY_INDEX. Not ok past the largest.
@(private)
dict_sized :: proc "contextless" (size: u32) -> (ci: u32, ok: bool) {
	for ci + 1 < len(DICT_PRIMES) && DICT_PRIMES[ci] < size { ci += 1 }
	return ci, DICT_PRIMES[ci] >= size
}

// Each key and value of `src` in order, converted to `d`'s types (`dict_as`) and inserted into
// `d`, empty, a key equal to one already in overwriting that one's value where it stands, as
// HashMap::insert does. When no key converts (`d`'s key type untyped, OBJECT, or `from`, the key
// type of `src`'s Dictionary), each key is unlike every other one of `src`, so each is added with
// no probe. False when the engine must insert one: for a key type `dict_key_hash` leaves to it,
// at the largest capacity, and when the allocator fails; `d` then holds
// part of `src`.
@(private)
dict_insert_converted :: proc "contextless" (d: ^Dictionary, src: ^Dict_Map, from: gde.VariantType) -> bool {
	kt, vt := dict_key_type(d), dict_value_type(d)
	unique := kt == .OBJECT || dict_takes_as_is(kt, from)
	e := src.head
	for _ in 0 ..< src.size {
		kb, vb: Variant
		k, v := dict_as(&e.key, &kb, kt), dict_as(&e.value, &vb, vt)
		if unique {
			h, ok := dict_key_hash(k)
			if !ok || dict_add(d, h, k, v) == nil { return false }
			e = e.next
			continue
		}
		held, at, h, ok := dict_find(d, k)
		if !ok { return false }
		if held != nil {
			c := stored_copy(v)
			stored_replace(&held.value, &c)
		} else if dict_add(d, h, k, v, at) == nil {
			return false
		}
		e = e.next
	}
	return true
}

// The Dictionary copy constructor in place, as Dictionary::_ref copies one (core/variant/dictionary.cpp
// of Godot 4.7-stable): `d`'s DictionaryPrivate with one more reference. The engine's conditional
// increment fails only on a count already at 0, which a live Dictionary never has, so this is a
// plain atomic add. Not ok, with nothing changed, for a Dictionary with no DictionaryPrivate, which
// the engine's copy reads through.
@(private)
dict_ref :: #force_inline proc "contextless" (d: ^Dictionary) -> (out: Dictionary, ok: bool) {
	p := (^rawptr)(d)^
	if p == nil { return }
	intrinsics.atomic_add_explicit((^u32)(p), 1, .Acq_Rel)
	(^rawptr)(&out)^ = p
	return out, true
}

// The Dictionary destructor in place, as Dictionary::_unref gives up a reference (core/variant/
// dictionary.cpp of Godot 4.7-stable): `d` left empty, and on the last reference its
// DictionaryPrivate freed as ~DictionaryPrivate frees it, members last to first: the value type's
// class name, then the key type's, then the HashMap's elements last to first (`dict_element_free`,
// as HashMap::_clear_data frees them) and its slot arrays, then the DictionaryPrivate itself. False,
// with nothing changed, for a Dictionary the engine must free: one with a read-only proxy or a typed
// fallback, which it deletes, or a key or value type with a script, whose reference it releases,
// and in a debug build the last reference to one with slot arrays.
@(private)
dict_stored_destroy :: proc "contextless" (d: ^Dictionary) -> bool {
	p := (^rawptr)(d)^
	if p == nil { return true }
	at := uintptr(p)
	if (^rawptr)(at + DICT_READ_ONLY_OFFSET)^ != nil || (^rawptr)(at + dict_fallback_offset)^ != nil { return false }
	if (^rawptr)(at + DICT_KEY_TYPE_OFFSET + 16)^ != nil || (^rawptr)(at + dict_value_type_offset + 16)^ != nil { return false }
	// In a debug build each block freed here goes through the engine's mem_free2 to Memory::free_static,
	// which the engine's own destructor calls directly; with elements to free, one per element, that
	// leaves the engine faster, so it frees the last reference itself. A holder of the only reference
	// is the only one who can copy it, so a count of 1 stays 1 until this returns.
	if !libc_static && (^Dict_Map)(at + DICT_MAP_OFFSET).elements != nil && intrinsics.atomic_load_explicit((^u32)(p), .Acquire) == 1 { return false }
	(^rawptr)(d)^ = nil
	if intrinsics.atomic_sub_explicit((^u32)(p), 1, .Acq_Rel) != 1 { return true }
	dict_private_free(p)
	return true
}

// ~DictionaryPrivate and its free, for `dict_stored_destroy` once the last reference is gone: the
// value type's class name, then the key type's, then the HashMap's elements last to first and its
// slot arrays, then the DictionaryPrivate `p` itself. `check_dict_free` runs it at load on every
// build, as a debug build's `dict_stored_destroy` leaves a populated last reference to the engine.
@(private)
dict_private_free :: proc "contextless" (p: rawptr) {
	at := uintptr(p)
	destroy[.STRING_NAME]((^StringName)(at + dict_value_type_offset + 8))
	destroy[.STRING_NAME]((^StringName)(at + DICT_KEY_TYPE_OFFSET + 8))
	m := (^Dict_Map)(at + DICT_MAP_OFFSET)
	e := m.tail
	for _ in 0 ..< m.size {
		prev := e.prev
		dict_element_free(e)
		e = prev
	}
	if m.elements != nil {
		static_free(m.elements)
		static_free(m.hashes)
	}
	static_free(p)
}

// The engine's Dictionary default and copy constructors and destructor, which `dict_lifetimes`
// keeps for when `dict_untyped` cannot allocate and for the Dictionaries `dict_ref` and
// `dict_stored_destroy` leave to it.
@(private)
engine_dict_empty: gde.PtrConstructor
@(private)
engine_dict_copy: gde.PtrConstructor
@(private)
engine_dict_destroy: gde.PtrDestructor

// Points the `make_empty`, `copy_from` and `destroy` entries of Dictionary at `dict_untyped`,
// `dict_ref` and `dict_stored_destroy`, for `load_lifetimes`, each falling back to the engine's
// entry where those leave the Dictionary to it.
@(private)
dict_lifetimes :: proc "contextless" () {
	engine_dict_empty, engine_dict_copy, engine_dict_destroy = make_empty[.DICTIONARY], copy_from[.DICTIONARY], destroy[.DICTIONARY]
	make_empty[.DICTIONARY] = proc "c" (base: gde.UninitializedTypePtr, args: [^]gde.ConstTypePtr) {
		if d, ok := dict_untyped(); ok {
			(^Dictionary)(base)^ = d
		} else {
			engine_dict_empty(base, args)
		}
	}
	copy_from[.DICTIONARY] = proc "c" (base: gde.UninitializedTypePtr, args: [^]gde.ConstTypePtr) {
		if container_unset(args[0]) {
			make_empty[.DICTIONARY](base, nil)
		} else if d, ok := dict_ref((^Dictionary)(args[0])); ok {
			(^Dictionary)(base)^ = d
		} else {
			engine_dict_copy(base, args)
		}
	}
	destroy[.DICTIONARY] = proc "c" (p: gde.TypePtr) {
		if dict_stored_destroy((^Dictionary)(p)) { return }
		engine_dict_destroy(p)
		// The engine's destructor may leave its pointer behind (4.8 drops that store); nil it
		// as `dict_stored_destroy` does, so a destroyed Dictionary reads as empty on every engine.
		(^Dictionary)(p)^ = {}
	}
}

// Dictionary.duplicate in place, Dictionary::recursive_duplicate at recursion count 0: a new
// Dictionary typed as `d`, made by `dict_made`, its capacity reserved for the size of `d` as
// HashMap::reserve reserves it, then each entry of `d` in insertion order added (`dict_add`) with
// copies of its key and value. With `deep`, the engine's deep copy of each key and value is that
// same copy for every kind but those it copies itself, as `array_stored_slice` copies elements.
// Not ok, with nothing made, when the engine must make it: for a Dictionary `dict_made` leaves to
// it, a key `dict_key_hash` leaves to it, `deep` for a key or value of a kind the engine copies
// itself, and an add `dict_add` leaves to it. The generated `duplicate`, `duplicate_deep` and
// `merged` try this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_duplicate :: proc "contextless" (d: ^Dictionary, deep: bool) -> (out: Dictionary, ok: bool) {
	out = dict_made(d) or_return
	m := dict_map(d)
	if m.size == 0 { return out, true }
	n := dict_map(&out)
	for DICT_PRIMES[n.capacity_idx] < m.size { n.capacity_idx += 1 }
	e := m.head
	for _ in 0 ..< m.size {
		h, hashed := dict_key_hash(&e.key)
		fits := hashed && (!deep || (array_elem(variant_tag(&e.key)) != .ENGINE && array_elem(variant_tag(&e.value)) != .ENGINE))
		if !fits || dict_add(&out, h, &e.key, &e.value) == nil {
			destroy[.DICTIONARY](&out)
			return {}, false
		}
		e = e.next
	}
	return out, true
}

// Dictionary.merge in place: each entry of `other` in insertion order, when `overwrite` or its key
// is not in `d` yet, stored as `dict_stored_set` stores it. False when the engine must merge: a
// read-only Dictionary, where it prints its error, and at the first entry whose key or value
// `dict_stored_set` leaves to it. The engine then merges from the start, which leaves the entries
// already merged as they are: merging an entry twice stores what merging it once does. The
// generated `merge` tries this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_merge :: proc "contextless" (d: ^Dictionary, other: Dictionary, overwrite: bool) -> bool {
	if !dict_layout_known || dict_read_only(d) { return false }
	o := transmute(rawptr)other
	// Merging a Dictionary into itself finds every key and stores each value over itself.
	if o == (^rawptr)(d)^ { return true }
	typed := dict_value_type(d)
	m := dict_map((^Dictionary)(&o))
	src := m.head
	for _ in 0 ..< m.size {
		if !dict_value_fits(d, &src.value, typed) { return false }
		e, at, h, ok := dict_find(d, &src.key)
		if !ok { return false }
		if e == nil {
			if dict_add(d, h, &src.key, &src.value, at) == nil { return false }
		} else if overwrite && !stored_put(&e.value, &src.value, typed) {
			v := stored_copy(&src.value)
			stored_replace(&e.value, &v)
		}
		src = src.next
	}
	return true
}

// Dictionary.merged in place: `dict_stored_duplicate` of `d`, then `other` merged into it by the
// generated `merge`. Not ok when `dict_stored_duplicate` leaves the copy to the engine.
dict_stored_merged :: proc "contextless" (d: ^Dictionary, other: Dictionary, overwrite: bool) -> (out: Dictionary, ok: bool) {
	out = dict_stored_duplicate(d, false) or_return
	dictionary_merge(&out, other, overwrite)
	return out, true
}

// Dictionary.assign in place, for the case Dictionary::assign copies the HashMap whole: keys and
// values each typed as those of `other` or untyped. Then HashMap's copy assignment: `d` emptied as
// `dict_stored_clear` empties it, its capacity raised to that of `other` as HashMap::reserve raises
// it, and each entry of `other` added in insertion order (`dict_add`). Assigning a Dictionary to
// itself changes nothing. Keys or values typed otherwise are converted (`dict_assign_converted`).
// False when the engine must assign: keys or values it converts in other ways or checks against a
// class, a read-only Dictionary, and a key or an add `dict_add` leaves to it. The engine then
// empties `d` and copies again, so an assign stopped partway leaves nothing behind. The generated
// `assign` tries this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_assign :: proc "contextless" (d: ^Dictionary, other: Dictionary) -> bool {
	if !dict_same_typed_known || dict_read_only(d) { return false }
	k_take, k_tag := dict_object_take(d, other, DICT_KEY_TYPE_OFFSET)
	v_take, v_tag := dict_object_take(d, other, dict_value_type_offset)
	key_whole := dict_key_type(d) == .NIL || k_take == .SHARE
	value_whole := dict_value_type(d) == .NIL || v_take == .SHARE
	if !key_whole || !value_whole { return dict_assign_converted(d, other, k_take, k_tag, v_take, v_tag) }
	o := transmute(rawptr)other
	if o == (^rawptr)(d)^ { return true }
	src := dict_map((^Dictionary)(&o))
	m := dict_map(d)
	if src.capacity_idx >= len(DICT_PRIMES) || m.capacity_idx >= len(DICT_PRIMES) { return false }
	if !dict_stored_clear(d) || !dict_raise(m, src.capacity_idx) { return false }
	e := src.head
	for _ in 0 ..< src.size {
		h, ok := dict_key_hash(&e.key)
		if !ok || dict_add(d, h, &e.key, &e.value) == nil { return false }
		e = e.next
	}
	return true
}

// Dictionary::assign where it converts the keys or values of `other` to the types of `d`, once
// `dict_converts` allowed both, without the HashMap the engine builds first: `d` emptied
// (`dict_stored_clear`), then on 4.8, which moves that map in, its slot arrays freed and its
// capacity set to the map's, the smallest whose prime holds the size of `other` (`dict_sized`),
// and on 4.7, which copies the map in, its capacity raised to that one or DICT_MIN_CAPACITY_INDEX
// (`dict_raise`), and then each converted key and value inserted (`dict_insert_converted`), which
// leaves the same entries in the same order. False with `d` unchanged when the engine must convert
// or reject a key or value, and false partway through, which the engine then redoes from its own
// emptying of `d`, as `dict_stored_assign` describes.
@(private)
dict_assign_converted :: proc "contextless" (d: ^Dictionary, other: Dictionary, k_take: Object_Take, k_tag: rawptr, v_take: Object_Take, v_tag: rawptr) -> bool {
	if !dict_layout_known { return false }
	o := transmute(rawptr)other
	od := (^Dictionary)(&o)
	src, m := dict_map(od), dict_map(d)
	if src.capacity_idx >= len(DICT_PRIMES) || m.capacity_idx >= len(DICT_PRIMES) { return false }
	if !dict_converts(src, dict_key_type(d), dict_key_type(od), k_take, k_tag, false) || !dict_converts(src, dict_value_type(d), dict_value_type(od), v_take, v_tag, true) { return false }
	ci := dict_sized(src.size) or_return
	if !dict_stored_clear(d) { return false }
	if !dict_48 {
		if !dict_raise(m, max(ci, DICT_MIN_CAPACITY_INDEX)) { return false }
	} else {
		if m.elements != nil {
			static_free(m.elements)
			static_free(m.hashes)
		}
		m.elements, m.hashes, m.capacity_idx = nil, nil, ci
	}
	return dict_insert_converted(d, src, dict_key_type(od))
}

// `m`, empty, at capacity index `ci` when that is larger than its own, as HashMap::reserve raises
// it: set alone when it has no slot arrays yet, else rehashed (`dict_rehash`). False when
// `dict_rehash` fails.
@(private)
dict_raise :: proc "contextless" (m: ^Dict_Map, ci: u32) -> bool {
	if ci <= m.capacity_idx { return true }
	if m.elements == nil {
		m.capacity_idx = ci
		return true
	}
	return dict_rehash(m, ci)
}

// Variant::OP_LESS of two keys of `dict_stored_sort`, both of the kind whose value is an `E`.
@(private)
dict_key_less :: #force_inline proc "contextless" ($E: typeid, a, b: ^Dict_Element) -> bool {
	return sort_less((^E)(&a.key._opaque[1])^, (^E)(&b.key._opaque[1])^)
}

// The middle element of the list from `head`, as SortList::_get_mid finds it.
@(private)
dict_sort_mid :: #force_inline proc "contextless" (head: ^Dict_Element) -> ^Dict_Element {
	end, mid := head, head
	for end.next != nil && end.next.next != nil {
		end = end.next.next
		mid = mid.next
	}
	return mid
}

// SortList::_merge: the sorted lists `h1`..`t1` and `h2`..`t2` merged into `head`..`tail`, an
// element of the second taken first only when its key is below.
@(private)
dict_sort_merge :: proc "contextless" ($E: typeid, h1, t1, h2, t2: ^Dict_Element, head, tail: ^^Dict_Element) {
	h1, h2 := h1, h2
	if dict_key_less(E, h2, h1) {
		head^, h2 = h2, h2.next
	} else {
		head^, h1 = h1, h1.next
	}
	cur := head^
	for h1 != nil && h2 != nil {
		next: ^Dict_Element
		if dict_key_less(E, h2, h1) {
			next, h2 = h2, h2.next
		} else {
			next, h1 = h1, h1.next
		}
		cur.next, next.prev = next, cur
		cur = next
	}
	if h1 != nil {
		cur.next, h1.prev = h1, cur
		tail^ = t1
	} else {
		cur.next, h2.prev = h2, cur
		tail^ = t2
	}
}

// SortList::_merge_sort of the list `head`..`tail`. It recurses once per halving, so no deeper
// than 33 calls for the fewer than 1 << 32 elements a HashMap holds.
@(private)
dict_merge_sort :: proc "contextless" ($E: typeid, head, tail: ^^Dict_Element) {
	if head^ == tail^ { return }
	t1 := dict_sort_mid(head^)
	h2 := t1.next
	t1.next, h2.prev = nil, nil
	t2 := tail^
	dict_merge_sort(E, head, &t1)
	dict_merge_sort(E, &h2, &t2)
	dict_sort_merge(E, head^, t1, h2, t2, head, tail)
}

// SortList::sort over the elements of `m` by `dict_key_less`: nothing changed when they are in
// order already, else the run past the sorted front merge sorted and merged with it. The elements
// keep their slots; only the insertion order changes.
@(private)
dict_sort_list :: proc "contextless" ($E: typeid, m: ^Dict_Map) {
	until := m.head
	for until != m.tail {
		if dict_key_less(E, until.next, until) { break }
		until = until.next
	}
	if until == m.tail { return }
	h2 := until.next
	until.next, h2.prev = nil, nil
	tail := m.tail
	dict_merge_sort(E, &h2, &tail)
	dict_sort_merge(E, m.head, until, h2, tail, &m.head, &m.tail)
}

// Dictionary.sort in place: the entries ordered by their keys with the engine's own merge sort of
// its element list, its steps taken as SortList takes them, so any keys give the engine's order.
// For keys all ints, all floats, or all Strings with no character 0, whose Variant::OP_LESS
// `sort_less` computes. False with the order as it was when the engine sorts: other keys, and a
// read-only Dictionary, where it prints its error. The generated `sort` tries this first
// (tools/odin_bindgen.py IN_PLACE).
dict_stored_sort :: proc "contextless" (d: ^Dictionary) -> bool {
	if !dict_layout_known || dict_read_only(d) { return false }
	m := dict_map(d)
	if m.size < 2 { return true }
	tag := variant_tag(&m.head.key)
	if tag != .INT && tag != .FLOAT && !(tag == .STRING && string_layout_known) { return false }
	e := m.head
	for _ in 0 ..< m.size {
		if variant_tag(&e.key) != tag { return false }
		if tag == .STRING {
			for c in string_read((^String)(&e.key._opaque[1])) { if c == 0 { return false } }
		}
		e = e.next
	}
	#partial switch tag {
	case .INT:    dict_sort_list(i64, m)
	case .FLOAT:  dict_sort_list(f64, m)
	case .STRING: dict_sort_list(String, m)
	}
	return true
}

// Whether the values `x` and `v` compare equal under Variant::hash_compare with no semantic
// comparison: never for two types, else by value. A float compares by `==`, so a NaN equals
// nothing, while the vector kinds use is_same, under which NaN equals NaN. Not ok for a kind it
// leaves to the engine.
@(private)
dict_value_same :: #force_inline proc "contextless" (x, v: ^Variant) -> (same, ok: bool) {
	t := variant_tag(x)
	if t != variant_tag(v) { return false, true }
	switch array_elem(t) {
	case .ENGINE: return false, false
	case .NIL:    return true, true
	case .BOOL:   return array_value_same(u8, x, v), true
	case .WORD:   return array_value_same(i64, x, v), true
	case .DOUBLE: return (^f64)(&x._opaque[1])^ == (^f64)(&v._opaque[1])^, true
	case .REAL_2: return array_value_same([2]f32, x, v), true
	case .REAL_3: return array_value_same([3]f32, x, v), true
	case .REAL_4: return array_value_same([4]f32, x, v), true
	case .INT_2:  return array_value_same([2]i32, x, v), true
	case .INT_3:  return array_value_same([3]i32, x, v), true
	case .INT_4:  return array_value_same([4]i32, x, v), true
	case .STRING: return array_value_same(String, x, v), true
	case .NAME:   return array_value_same(rawptr, x, v), true
	}
	return false, false
}

// Dictionary.recursive_equal in place, as Dictionary::recursive_equal compares: true for the same
// storage, false for another size, else each entry's key found in `other` and its value equal
// there (`dict_value_same`). The two insertion orders are walked side by side: when the element
// after the last one found in `other` holds an equal key (`dict_key_same`), it is the one the probe
// would find, keys being unique, so the key is neither hashed nor probed; otherwise the probe
// (`dict_find`) finds it. False when the engine answers: a
// recursion count past MAX_RECURSION, where it prints its error, a key the probe leaves to it, and
// a value of a kind it compares itself, such as a nested container. The generated `recursive_equal`
// tries this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_equal :: proc "contextless" (d: ^Dictionary, other: Dictionary, recursion_count: i64) -> (bool, bool) {
	if !dict_layout_known { return false, false }
	o := other
	if transmute(rawptr)o == (^rawptr)(d)^ { return true, true }
	m := dict_map(d)
	if m.size != dict_map(&o).size { return false, true }
	if recursion_count > HASH_DEPTH { return false, false }
	e := m.head
	next := dict_map(&o).head
	for _ in 0 ..< m.size {
		x := next
		if x == nil || !dict_key_same(&x.key, &e.key) {
			found: bool
			x, _, _, found = dict_find(&o, &e.key)
			if !found { return false, false }
			if x == nil { return false, true }
		}
		same, ok := dict_value_same(&e.value, &x.value)
		if !ok { return false, false }
		if !same { return false, true }
		e = e.next
		next = x.next
	}
	return true, true
}

// The first element of `m`, in insertion order, whose value equals `v` under Variant::hash_compare,
// as Dictionary.find_key compares, both values comparing as `E`s; nil when none does.
@(private)
dict_value_scan :: proc "contextless" ($E: typeid, m: ^Dict_Map, v: ^Variant) -> ^Dict_Element {
	tag := variant_tag(v)
	e := m.head
	for _ in 0 ..< m.size {
		hit := variant_tag(&e.value) == tag
		when E != Array_Nil { hit = hit && array_value_same(E, &e.value, v) }
		if hit { return e }
		e = e.next
	}
	return nil
}

// Dictionary.find_key in place: a copy of the first key, in insertion order, whose value equals
// `value`, or a nil Variant when none does. False when the engine answers: before
// `check_dict_layout` proved the layout, for a value of a type the scan does not compare, and for
// one a typed Dictionary would convert.
dict_stored_find_key :: proc "contextless" (d: ^Dictionary, value: Variant) -> (Variant, bool) {
	if !dict_layout_known { return {}, false }
	value := variant_reload(value)
	v := (^Variant)(&value)
	typed := dict_value_type(d)
	if typed != .NIL && typed != variant_tag(v) { return {}, false }
	m := dict_map(d)
	e: ^Dict_Element
	switch array_elem(variant_tag(v)) {
	case .ENGINE: return {}, false
	case .NIL:    e = dict_value_scan(Array_Nil, m, v)
	case .BOOL:   e = dict_value_scan(u8, m, v)
	case .WORD:   e = dict_value_scan(i64, m, v)
	case .DOUBLE: e = dict_value_scan(f64, m, v)
	case .REAL_2: e = dict_value_scan([2]f32, m, v)
	case .REAL_3: e = dict_value_scan([3]f32, m, v)
	case .REAL_4: e = dict_value_scan([4]f32, m, v)
	case .INT_2:  e = dict_value_scan([2]i32, m, v)
	case .INT_3:  e = dict_value_scan([3]i32, m, v)
	case .INT_4:  e = dict_value_scan([4]i32, m, v)
	case .STRING: e = dict_value_scan(String, m, v)
	case .NAME:   e = dict_value_scan(rawptr, m, v)
	}
	if e == nil { return {}, true }
	return stored_copy(&e.key), true
}

// Dictionary.keys, or Dictionary.values for VALUES, in place: a new untyped Array of copies of the
// keys or values of `d` in insertion order, written into its storage. False when the engine
// answers: before `check_dict_layout` proved the layout, and when they are typed, as the engine
// types the Array then.
dict_stored_list :: proc "contextless" (d: ^Dictionary, $VALUES: bool) -> (Array, bool) {
	if !dict_layout_known { return {}, false }
	when VALUES {
		if dict_value_type(d) != .NIL { return {}, false }
	} else {
		if dict_key_type(d) != .NIL { return {}, false }
	}
	m := dict_map(d)
	out := array_new()
	if m.size == 0 { return out, true }
	// A new Array is its storage's only owner, so its NIL elements can be overwritten in place.
	array_resize(&out, i64(m.size))
	xs := array_stored(&out)
	if len(xs) != int(m.size) {
		destroy[.ARRAY](&out)
		return {}, false
	}
	e := m.head
	for &x in xs {
		x = stored_copy(&e.value) when VALUES else stored_copy(&e.key)
		e = e.next
	}
	return out, true
}

// Sets `dict_layout_known` from Dictionaries of known contents: one holding keys of every type the
// probe hashes, grown through several capacities, one emptied by erasing, and a typed one. Every key
// must be found where the engine's own lookup finds it, in the insertion order its key list gives.
check_dict_layout :: proc "contextless" () {
	dict_layout_known = false
	dict_same_typed_known = false
	dict_private_known = false
	v: gde.GodotVersion2
	gde.get_godot_version2(&v)
	dict_48 = v.major > 4 || (v.major == 4 && v.minor >= 8)
	dict_value_type_offset = DICT_KEY_TYPE_OFFSET + container_size
	dict_fallback_offset = dict_value_type_offset + container_size
	dict_private_size = dict_fallback_offset + 8
	if !array_layout_known || !string_layout_known { return }
	name := name_of("check_dict_layout")
	defer destroy[.STRING_NAME](&name)
	name_text_ok := false
	data := (^rawptr)(&name)^
	engine_hash := u32(string_name_hash(&name))
	for off in ([2]uintptr{16, 20}) {
		if (^u32)(uintptr(data) + off)^ == engine_hash { name_hash_offset = off }
	}
	text := string_of("check_dict_layout")
	defer destroy[.STRING](&text)
	name_text_ok = name_hash_offset != 0 && elem_eq(name_text(&name), &text)

	d := dictionary_new()
	defer destroy[.DICTIONARY](&d)
	for k in 0 ..< 40 { dict_set(&d, i64(k), i64(k) * 3) }
	for k in 0 ..< 6 {
		s := string_of_int(i64(k) + 100)
		dict_set(&d, s, i64(k))
		n := name_of(k == 0 ? "" : "check_dict_key")
		dict_set(&d, n, i64(k))
		destroy[.STRING](&s)
		destroy[.STRING_NAME](&n)
	}
	for f in ([4]f64{0.5, -1, 1e300, 0}) { dict_set(&d, f, f) }
	dict_set(&d, true, 1)
	dict_set(&d, false, 0)
	dict_set(&d, Variant{}, 2)

	e := dictionary_new()
	defer destroy[.DICTIONARY](&e)
	dict_set(&e, 1, 1)
	ek := variant(i64(1))
	dictionary_erase(&e, ek)

	no_class: StringName
	no_script: Variant
	t := dictionary_new()
	defer destroy[.DICTIONARY](&t)
	gde.dictionary_set_typed(&t, .INT, &no_class, &no_script, .FLOAT, &no_class, &no_script)
	// Typed to two classes, then to the same two with a script each, to prove where each class
	// name and each script lies.
	node, resource := name_of("Node"), name_of("Resource")
	defer destroy[.STRING_NAME](&node)
	defer destroy[.STRING_NAME](&resource)
	to := dictionary_new()
	defer destroy[.DICTIONARY](&to)
	gde.dictionary_set_typed(&to, .OBJECT, &node, &no_script, .OBJECT, &resource, &no_script)
	key_script, key_owner := layout_script()
	defer gde.variant_destroy(&key_owner)
	value_script, value_owner := layout_script()
	defer gde.variant_destroy(&value_owner)
	ts := dictionary_new()
	defer destroy[.DICTIONARY](&ts)
	gde.dictionary_set_typed(&ts, .OBJECT, &node, &key_owner, .OBJECT, &resource, &value_owner)

	ro := dictionary_new()
	defer destroy[.DICTIONARY](&ro)
	dictionary_make_read_only(&ro)

	dict_layout_known = name_text_ok && dict_holds(&d) &&
		dict_read_only(&ro) && !dict_read_only(&d) && !dict_read_only(&t) &&
		dict_map(&e).size == 0 && dictionary_size(&e) == 0 &&
		dict_key_type(&t) == .INT && dict_key_type(&d) == .NIL &&
		dict_value_type(&t) == .FLOAT && dict_value_type(&d) == .NIL &&
		dict_key_type(&to) == .OBJECT && dict_value_type(&to) == .OBJECT &&
		(^rawptr)(&node)^ != nil && (^rawptr)(&resource)^ != nil && (^rawptr)(&node)^ != (^rawptr)(&resource)^ &&
		container_type_names(&to, DICT_KEY_TYPE_OFFSET, &node, nil) && container_type_names(&to, dict_value_type_offset, &resource, nil) &&
		container_type_names(&t, DICT_KEY_TYPE_OFFSET, &no_class, nil) && container_type_names(&t, dict_value_type_offset, &no_class, nil)
	if !dict_layout_known { return }
	scripts_known := key_script != nil && value_script != nil && key_script != value_script &&
		container_type_names(&ts, DICT_KEY_TYPE_OFFSET, &node, key_script) && container_type_names(&ts, dict_value_type_offset, &resource, value_script)
	// The lookups themselves, which need the layout known.
	keys := dictionary_keys(&d)
	defer destroy[.ARRAY](&keys)
	el := dict_map(&d).head
	for &k in array_stored(&keys) {
		found, ok := dict_lookup(&d, &k)
		if !ok || found != el { dict_layout_known = false; break }
		el = el.next
	}
	dict_same_typed_known = dict_layout_known && scripts_known
	debug := os_is_debug_build(os_singleton())
	f := dictionary_new()
	defer destroy[.DICTIONARY](&f)
	dict_private_known = dict_layout_known && name_layout_known &&
		dict_private_shaped(&f, "container", "container", debug) &&
		dict_private_shaped(&t, "TypedDictionary.Key", "TypedDictionary.Value", debug) &&
		dict_private_shaped(&to, "TypedDictionary.Key", "TypedDictionary.Value", debug)
	if dict_private_known && container_where {
		at := uintptr((^rawptr)(&f)^)
		dict_untyped_where = {(^rawptr)(at + DICT_KEY_TYPE_OFFSET + CONTAINER_WHERE_OFFSET)^, (^rawptr)(at + dict_value_type_offset + CONTAINER_WHERE_OFFSET)^}
		at = uintptr((^rawptr)(&t)^)
		dict_typed_where = {(^rawptr)(at + DICT_KEY_TYPE_OFFSET + CONTAINER_WHERE_OFFSET)^, (^rawptr)(at + dict_value_type_offset + CONTAINER_WHERE_OFFSET)^}
	}
	if dict_private_known { dict_private_known = check_dict_free() }
}

// Whether `dict_private_free` frees all a populated Dictionary holds: one the engine filled with int,
// String and StringName keys and values, freed in house, must give back every reference it took to
// them, and in a debug build free its every block, each of the size the layout says: the
// DictionaryPrivate, the two slot arrays and the elements. A release engine keeps no block's size, so
// there only the references are checked.
//
// It counts its own frees, as the engine's static memory usage is the whole process's: with other
// threads allocating, as an editor's do while it scans the project, that figure moves during the
// check, and a load stopped with no leak.
@(private)
check_dict_free :: proc "contextless" () -> bool {
	ENTRIES :: 4
	NUMBERS :: 20
	n := name_of("check_dict_free")
	defer destroy[.STRING_NAME](&n)
	texts: [ENTRIES]String
	d := dictionary_new()
	for k in 0 ..< NUMBERS { dict_set(&d, i64(k), i64(k) * 3) }
	for &s, k in texts {
		s = string_of_int(i64(k) + 100)
		dict_set(&d, s, n)
	}
	defer for &s in texts { destroy[.STRING](&s) }
	p := (^rawptr)(&d)^
	if p == nil || (^u32)(p)^ != 1 || dictionary_size(&d) != NUMBERS + ENTRIES { return false }
	name_refs := (^u32)((^rawptr)(&n)^)
	if name_refs^ != ENTRIES + 1 { return false }
	capacity := u64(DICT_PRIMES[dict_map(&d).capacity_idx])
	want := Dict_Freed{
		blocks = 3 + NUMBERS + ENTRIES,
		bytes  = u64(dict_private_size) + capacity * (size_of(^Dict_Element) + size_of(u32)) + (NUMBERS + ENTRIES) * size_of(Dict_Element),
	}
	if libc_static {
		dict_private_free(p)
	} else {
		dict_freed, dict_engine_free = {}, gde.mem_free2
		gde.mem_free2 = dict_free_counted
		dict_private_free(p)
		gde.mem_free2 = dict_engine_free
		if dict_freed != want { return false }
	}
	for &s in texts {
		if (^u64)(uintptr((^rawptr)(&s)^) - STRING_DATA_OFFSET)^ != 1 { return false }
	}
	return name_refs^ == 1
}

// The blocks `dict_free_counted` freed and the sum of their sizes.
@(private)
Dict_Freed :: struct {
	blocks, bytes: u64,
}
@(private)
dict_freed: Dict_Freed
// The engine's mem_free2, while `dict_free_counted` stands in for it.
@(private)
dict_engine_free: type_of(gde.mem_free2)

// mem_free2 for `check_dict_free`, which runs at load, before another thread can call into this
// library: counts block `p`, whose size a debug build keeps 16 bytes before it, and frees it.
@(private)
dict_free_counted :: proc "c" (p: rawptr, pad_align: gde.Bool) {
	dict_freed.blocks += 1
	dict_freed.bytes += (^u64)(uintptr(p) - 16)^
	dict_engine_free(p, pad_align)
}

// Whether the DictionaryPrivate of `d`, held by `d` alone, not read-only and never accessed out of
// its type, is laid out as `dict_made` fills one: a reference count of 1, no read-only proxy, no
// typed fallback, and before Godot 4.9, the key and value ContainerTypeValidates' `where` naming
// `key` and `value`. A
// fresh one also has an empty HashMap of capacity index DICT_MIN_CAPACITY_INDEX with no slot
// arrays. A `debug` build pads each allocation with its size, so there the size must be
// dict_private_size too.
@(private)
dict_private_shaped :: proc "contextless" (d: ^Dictionary, key, value: string, debug: bool) -> bool {
	p := uintptr((^rawptr)(d)^)
	// The size first, so a debug engine laid out otherwise is never read past the allocation.
	if debug && (^u64)(p - 16)^ != u64(dict_private_size) { return false }
	if (^u32)(p)^ != 1 || dict_read_only(d) || (^rawptr)(p + dict_fallback_offset)^ != nil { return false }
	if container_where {
		kw := (^cstring)(p + DICT_KEY_TYPE_OFFSET + CONTAINER_WHERE_OFFSET)^
		vw := (^cstring)(p + dict_value_type_offset + CONTAINER_WHERE_OFFSET)^
		if kw == nil || vw == nil || string(kw) != key || string(vw) != value { return false }
	}
	m := dict_map(d)
	return m.size != 0 || (m.elements == nil && m.hashes == nil && m.head == nil && m.tail == nil && m.capacity_idx == DICT_MIN_CAPACITY_INDEX)
}

// Whether `d`'s HashMap holds what the engine says it does: its size, and its elements linked in the
// order of its key list, each key and value the engine's.
@(private)
dict_holds :: proc "contextless" (d: ^Dictionary) -> bool {
	m := dict_map(d)
	n := dictionary_size(d)
	if i64(m.size) != n || m.elements == nil || m.capacity_idx >= len(DICT_PRIMES) { return false }
	keys := dictionary_keys(d)
	defer destroy[.ARRAY](&keys)
	values := dictionary_values(d)
	defer destroy[.ARRAY](&values)
	ks, vs := array_stored(&keys), array_stored(&values)
	if i64(len(ks)) != n || i64(len(vs)) != n { return false }
	el := m.head
	for i in 0 ..< n {
		if el == nil { return false }
		if gde.variant_hash_compare(&el.key, &ks[i]) == 0 || gde.variant_hash_compare(&el.value, &vs[i]) == 0 { return false }
		if i == n - 1 && el != m.tail { return false }
		el = el.next
	}
	return el == nil
}

// Dictionary.hash in place: Dictionary::recursive_hash of core/variant/dictionary.cpp, murmur3 over
// each key's and then each value's Variant::recursive_hash in insertion order, from the hash of the
// type DICTIONARY, then fmix32, as `variant_stored_hash` hashes each. False for a key or value it
// leaves to the engine, and for nesting deeper than the engine's MAX_RECURSION of 100, where it
// prints its error. The generated `hash` tries this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_hash :: proc "contextless" (d: ^Dictionary) -> (i64, bool) {
	if !dict_layout_known { return 0, false }
	h, ok := dict_hash_at(d, 0)
	return i64(h), ok
}

// Dictionary::recursive_hash of `d` at recursion count `depth`, for `dict_stored_hash` and
// `variant_stored_hash`. Recursion is held to HASH_DEPTH + 1 calls.
@(private, enable_target_feature = HASH_TUNING)
dict_hash_at :: proc "contextless" (d: ^Dictionary, depth: int) -> (u32, bool) {
	if depth > HASH_DEPTH { return 0, false }
	h := murmur3_one_32(u32(gde.VariantType.DICTIONARY), 0x7F07C65)
	c1 := murmur_c1
	m := dict_map(d)
	el := m.head
	for _ in 0 ..< m.size {
		k, k_ok := variant_int_hash(&el.key)
		if !k_ok { k, k_ok = variant_stored_hash(&el.key, depth + 1) }
		v, v_ok := variant_int_hash(&el.value)
		if !v_ok { v, v_ok = variant_stored_hash(&el.value, depth + 1) }
		if !k_ok || !v_ok { return 0, false }
		h = murmur3_one_32_by(v, murmur3_one_32_by(k, h, c1), c1)
		el = el.next
	}
	return fmix32(h), true
}

// Dictionary.get_typed_key_class_name and get_typed_value_class_name in place: a copy of the class
// name the keys or values of `d` are typed with, empty when none, from the ContainerTypeValidate
// `at` bytes into its storage. False without `name_layout_known`, when the engine answers. The
// generated getters try this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_typed_class_name :: #force_inline proc "contextless" (d: ^Dictionary, at: uintptr) -> (StringName, bool) {
	if !dict_layout_known || !name_layout_known { return {}, false }
	return container_class_name(uintptr((^rawptr)(d)^) + at), true
}

// Dictionary.get_typed_key_script and get_typed_value_script in place for keys or values typed with
// no script, from the ContainerTypeValidate `at` bytes into the storage of `d`: the Object Variant
// with no object that the engine makes of its null Ref<Script>. False when they have a script,
// whose reference the engine takes, and while `dict_same_typed_known` has not proven where it is
// kept. The generated getters try this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_typed_script :: #force_inline proc "contextless" (d: ^Dictionary, at: uintptr) -> (Variant, bool) {
	if !dict_same_typed_known { return {}, false }
	return container_no_script(uintptr((^rawptr)(d)^) + at)
}

// Dictionary.make_read_only in place, as `array_stored_make_read_only` marks an Array. False when
// the engine must mark it: without `dict_layout_known` and when the allocation fails. The generated
// `make_read_only` tries this first (tools/odin_bindgen.py IN_PLACE).
dict_stored_make_read_only :: proc "contextless" (d: ^Dictionary) -> bool {
	if !dict_layout_known { return false }
	return read_only_mark((^rawptr)(uintptr((^rawptr)(d)^) + DICT_READ_ONLY_OFFSET))
}
