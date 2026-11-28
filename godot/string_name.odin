package godot

import "base:intrinsics"
import gde "../gdextension"

// StringName copies made in place, as the copy constructor makes them in Godot 4.7-stable
// (core/string/string_name.cpp), once `check_name_layout` proved the layout at load. A StringName
// points at its interned StringName::_Data, nil for the empty name; the data starts with its 32-bit
// SafeRefCount, and a copy is one more reference on it.

// True when a StringName's data keeps its reference count at byte 0, and a STRING_NAME Variant
// keeps its StringName at byte 8. `check_name_layout` decides it at load; without it every copy
// calls the engine.
@(private)
name_layout_known: bool

// A copy of StringName `n`, which you destroy, made as StringName's copy constructor does: one more
// reference on its interned data. `n` is a live StringName holding its own reference, so the count
// is at least 1 and cannot reach 0 meanwhile, which is why the constructor's conditional increment
// is a plain one here. The engine copies it before `check_name_layout` proved the layout.
name_copy :: #force_inline proc "contextless" (n: ^StringName) -> StringName {
	if !name_layout_known { return string_name_new_from_string_name(n^) }
	return name_ref(n)
}

// `name_copy` without the check that the layout is proven, for `check_name_layout` to prove and for
// callers that checked `name_layout_known` themselves.
@(private)
name_ref :: #force_inline proc "contextless" (n: ^StringName) -> StringName {
	p := (^rawptr)(n)^
	if p != nil { intrinsics.atomic_add_explicit((^u32)(p), 1, .Acq_Rel) }
	return n^
}

// One reference of StringName `n` given up without the engine, true when that was done: the empty
// StringName holds none, and any other gives one up while more than its own remain. The last
// reference stays for the engine's destructor, which takes it out of the name table under the
// table's lock. Bounded at 64 tries against other threads changing the count; the engine then
// gives it up. For callers that checked `name_layout_known`; `n` is left as it was.
@(private)
name_release :: #force_inline proc "contextless" (n: ^StringName) -> bool {
	p := (^rawptr)(n)^
	if p == nil { return true }
	count := (^u32)(p)
	for _ in 0 ..< 64 {
		c := intrinsics.atomic_load_explicit(count, .Acquire)
		if c <= 1 { return false }
		if _, ok := intrinsics.atomic_compare_exchange_weak_explicit(count, c, c - 1, .Acq_Rel, .Acquire); ok { return true }
	}
	return false
}

// Sets `name_layout_known` from a StringName of known reference count: one engine copy and one
// `name_ref` must each add one reference at byte 0 of its data, and each destroy take one away.
// A STRING_NAME Variant made from it must hold the same data at `VARIANT_DATA_OFFSET`, one built by
// `counted_into` must read the same to the engine and give its reference back when the engine
// destroys it, and the empty StringName must have no data.
check_name_layout :: proc "contextless" () {
	name_layout_known = false
	n := name_of("check_name_layout")
	defer destroy[.STRING_NAME](&n)
	data := (^rawptr)(&n)^
	if data == nil { return }
	count := (^u32)(data)
	held := count^
	e := string_name_new_from_string_name(n)
	engine_copy := count^
	destroy[.STRING_NAME](&e)
	engine_gone := count^
	c := name_ref(&n)
	copied := count^
	same := (^rawptr)(&c)^ == data
	destroy[.STRING_NAME](&c)
	v: Variant
	from_type[.STRING_NAME](&v, &n)
	in_variant := internal[.STRING_NAME](&v) == rawptr(&v._opaque[VARIANT_DATA_WORD]) &&
		(^rawptr)(&v._opaque[VARIANT_DATA_WORD])^ == data && count^ == held + 1
	gde.variant_destroy(&v)
	// A Variant built by `counted_into` must read as the engine's, and its destroy free its reference.
	b := name_ref(&n)
	counted_into(&v, .STRING_NAME, &b)
	built := gde.variant_get_type(&v) == .STRING_NAME && (^rawptr)(internal[.STRING_NAME](&v))^ == data &&
		count^ == held + 1
	gde.variant_destroy(&v)
	empty: StringName
	empty_copy := name_ref(&empty)
	name_layout_known = held >= 1 && engine_copy == held + 1 && engine_gone == held && copied == held + 1 &&
		same && count^ == held && in_variant && built && (^rawptr)(&empty_copy)^ == nil
}

// The StringNames `name_from_text` made last, each with the String it was made from: a slot per
// hash of the text, the newest text of a hash taking its slot. Each holds a reference to both, so
// a cached name stays in the engine's table until its slot is taken or `name_cache_close` runs.
// One table for every thread, behind `name_cache_lock`, so no thread ends with references held.
@(private)
NAME_CACHE_SLOTS :: 256

// The longest text, in characters, `name_from_text` caches; longer names go to the engine.
@(private)
NAME_CACHE_LONGEST :: 64

@(private)
Name_Entry :: struct {
	text: String,
	name: StringName,
	hash: u32,
}

@(private)
name_cache: [NAME_CACHE_SLOTS]Name_Entry

// 1 while a thread reads or writes `name_cache`. A thread that finds it taken asks the engine and
// leaves the cache as it is, so no thread waits on it.
@(private)
name_cache_lock: u32

// Whether `name_cache` takes names: from `load_lifetimes` until `name_cache_close`. Read and
// written under `name_cache_lock`.
@(private)
name_cache_open: bool

// The engine's StringName constructor from a String, which `name_from_text` asks on a miss, set
// by `load_variants` before the layout checks.
@(private)
engine_name_from_text: gde.PtrConstructor

// Takes `name_cache_lock` when it is free, without waiting.
@(private)
name_cache_try_lock :: #force_inline proc "contextless" () -> bool {
	_, ok := intrinsics.atomic_compare_exchange_strong_explicit(&name_cache_lock, 0, 1, .Acquire, .Relaxed)
	return ok
}

// The StringName for the text of `from`: the engine's StringName(String) constructor, served from
// `name_cache` when the same text made a name before (`name_from_chars`). For callers that checked
// `name_layout_known` and `string_layout_known`.
@(private)
name_from_text :: #force_inline proc "contextless" (from: ^String) -> StringName {
	return name_from_chars(string_read(from), from)
}

// The StringName for the characters `chars`, read from a String: the engine's StringName(String)
// constructor, served from `name_cache` when the same text made a name before. `from` is a String
// holding just that text, or nil, when a String of it is made for the engine only when the engine
// is asked. A miss asks the engine and stores the name in the text's slot; the name the slot held
// is given up after the lock is let go, as giving up its last reference takes the engine's table
// lock. For callers that checked `name_layout_known` and `string_layout_known`.
@(private)
name_from_chars :: proc "contextless" (chars: []rune, from: ^String) -> (out: StringName) {
	if len(chars) == 0 { return }
	h := u32(2166136261)
	slot: ^Name_Entry
	if len(chars) <= NAME_CACHE_LONGEST {
		for c in chars { h = (h ~ u32(c)) * 16777619 }
		slot = &name_cache[h & (NAME_CACHE_SLOTS - 1)]
		if name_cache_try_lock() {
			hit := name_cache_open && slot.hash == h && name_slot_holds(slot, chars)
			if hit { out = name_ref(&slot.name) }
			intrinsics.atomic_store_explicit(&name_cache_lock, 0, .Release)
			if hit { return }
		}
	}
	made: String
	defer string_release(&made)
	text := from
	if text == nil {
		made = string_of_runes(chars)
		text = &made
	}
	args := [1]gde.ConstTypePtr{text}
	engine_name_from_text(&out, &args[0])
	if slot == nil || !name_cache_try_lock() { return }
	if !name_cache_open {
		intrinsics.atomic_store_explicit(&name_cache_lock, 0, .Release)
		return
	}
	old := slot^
	slot^ = {string_ref(text), name_ref(&out), h}
	intrinsics.atomic_store_explicit(&name_cache_lock, 0, .Release)
	name_slot_release(&old)
	return
}

// Whether `slot` holds the text `chars`.
@(private)
name_slot_holds :: #force_inline proc "contextless" (slot: ^Name_Entry, chars: []rune) -> bool {
	held := string_read(&slot.text)
	if len(held) != len(chars) { return false }
	if raw_data(held) == raw_data(chars) { return true }
	for c, i in chars {
		if held[i] != c { return false }
	}
	return true
}

// Gives up the references `slot` holds.
@(private)
name_slot_release :: proc "contextless" (slot: ^Name_Entry) {
	string_release(&slot.text)
	if !name_release(&slot.name) { engine_name_destroy(&slot.name) }
}

// Opens `name_cache` at load, once `report_unproven` proved the layouts.
@(private)
name_cache_start :: proc "contextless" () {
	name_cache_open = true
}

// Gives up every name `name_cache` holds and closes it, at the scene level's deinit, while the
// engine's name table still stands. Waits for a thread inside it, bounded: a lock held past 2^24
// tries means a thread died holding it, and the cache is left to the process's end with an
// engine error.
name_cache_close :: proc "contextless" () {
	for _ in 0 ..< 1 << 24 {
		if !name_cache_try_lock() {
			intrinsics.cpu_relax()
			continue
		}
		slots := name_cache
		name_cache = {}
		name_cache_open = false
		intrinsics.atomic_store_explicit(&name_cache_lock, 0, .Release)
		for &slot in slots { name_slot_release(&slot) }
		return
	}
	gde.print_error("godot_odin: the StringName cache stayed locked at unload", "name_cache_close", #file, #line, 1)
}
