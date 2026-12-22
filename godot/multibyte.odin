#+build linux
// The multibyte conversions in house: `String.to_multibyte_char_buffer` and
// `PackedByteArray.get_string_from_multibyte_char`, made with the C library's iconv as the engine's
// OS_Unix::string_to_multibyte and OS_Unix::multibyte_to_string make them (drivers/unix/os_unix.cpp),
// so the bytes are the same for every encoding the system has. Linux only, as the engine there
// uses glibc's iconv too.
package godot

import "core:sys/posix"

// The bytes an iconv conversion has written: in `stack` until they outgrow it, then in `heap`,
// which `iconv_free` frees.
@(private)
Iconv_Out :: struct {
	stack: [512]u8,
	heap:  [^]u8,
	cap:   int,
	n:     int,
}

// The bytes written to `out` so far.
@(private)
iconv_bytes :: #force_inline proc "contextless" (out: ^Iconv_Out) -> []u8 {
	return out.heap[:out.n] if out.heap != nil else out.stack[:out.n]
}

// Frees the storage `iconv_run` made for `out`, if any.
@(private)
iconv_free :: #force_inline proc "contextless" (out: ^Iconv_Out) {
	if out.heap != nil { static_free(out.heap) }
	out.heap = nil
}

// The name iconv_open takes for `encoding`, as OS_Unix picks it: `encoding` as UTF-8 written to
// `buf` with a terminator, or the locale's character set (`nl_langinfo(CODESET)`) when it is empty.
// False for a name too long for `buf` or with a character past 0x1FFFFF, for the engine to open.
@(private)
iconv_name :: proc "contextless" (encoding: String, buf: []u8) -> (name: cstring, ok: bool) {
	enc := string_chars(encoding)
	if len(enc) == 0 { return posix.nl_langinfo(.CODESET), true }
	at := 0
	for c in enc {
		u := u32(c)
		// Room for the longest character and the terminator after it.
		if u > 0x1fffff || at + 5 > len(buf) { return nil, false }
		at += utf8_put(raw_data(buf[at:]), u)
	}
	buf[at] = 0
	return cstring(raw_data(buf)), true
}

// What iconv_open returns when it cannot open a descriptor.
@(private)
ICONV_NONE :: posix.iconv_t(~uintptr(0))

// One open iconv descriptor and the names it converts between, each with its terminator.
@(private)
Iconv_Slot :: struct {
	to:   [48]u8,
	from: [48]u8,
	cd:   posix.iconv_t,
}

// The descriptors a thread has open, so a conversion skips iconv_open, which takes most of its
// time. A descriptor serves one thread at a time, so each thread keeps its own; they stay open
// until the thread ends or a fifth pair of names takes the slot, taken in turn.
@(private)
Iconv_Cache :: struct {
	slots: [4]Iconv_Slot,
	// The slot the next pair of names not in `slots` takes.
	next:  int,
}

// Closes the descriptors of `c`, nil included, and frees it, when its thread ends.
@(private)
iconv_close_all :: proc "contextless" (c: ^Iconv_Cache) {
	if c == nil { return }
	for slot in c.slots { if slot.cd != nil { posix.iconv_close(slot.cd) } }
	static_free(c)
}

// Whether `name` with its terminator is the name stored in `stored`.
@(private)
iconv_same :: proc "contextless" (stored: []u8, name: []u8) -> bool {
	return len(name) <= len(stored) && string(stored[:len(name)]) == string(name)
}

// An iconv descriptor to `to` from `from` in its initial state, with whether it is one of this
// thread's open ones, which the caller then leaves open, or `ICONV_NONE` for names iconv does not
// know. Names too long for a slot get a descriptor of their own, which the caller closes.
@(private)
iconv_descriptor :: proc "contextless" (to, from: cstring) -> (cd: posix.iconv_t, cached: bool) {
	t := ([^]u8)(to)[:len(to) + 1]
	f := ([^]u8)(from)[:len(from) + 1]
	// The thread's cache hangs off its record, not off a thread-local of its own, and goes with it
	// (`iconv_close_all`).
	thread := this_thread()
	c := thread.iconv
	if c == nil {
		c = (^Iconv_Cache)(static_alloc(size_of(Iconv_Cache)))
		// No room for a cache: a descriptor of its own, which the caller closes.
		if c == nil { return posix.iconv_open(to, from), false }
		c^ = {}
		thread.iconv = c
	}
	for &slot in c.slots {
		if slot.cd != nil && iconv_same(slot.to[:], t) && iconv_same(slot.from[:], f) {
			// Back to the initial state, as a descriptor iconv_open just made.
			posix.iconv(slot.cd, nil, nil, nil, nil)
			return slot.cd, true
		}
	}
	cd = posix.iconv_open(to, from)
	if cd == ICONV_NONE || len(t) > len(Iconv_Slot{}.to) || len(f) > len(Iconv_Slot{}.from) { return cd, false }
	slot := &c.slots[c.next]
	c.next = (c.next + 1) % len(c.slots)
	if slot.cd != nil { posix.iconv_close(slot.cd) }
	copy(slot.to[:], t)
	copy(slot.from[:], f)
	slot.cd = cd
	return cd, true
}

// Converts all of `input` to `to` from `from` into `out`, as OS_Unix does: an iconv descriptor in
// its initial state, its output grown whenever iconv runs out of room, and no closing call that
// would flush a shift state. False, with `out` freed, where the engine prints
// an error: an encoding iconv does not know, and input it cannot convert.
@(private)
iconv_run :: proc "contextless" (to, from: cstring, input: []u8, out: ^Iconv_Out) -> bool {
	cd, cached := iconv_descriptor(to, from)
	if cd == ICONV_NONE { return false }
	defer if !cached { posix.iconv_close(cd) }
	out.n, out.cap = 0, len(out.stack)
	in_ptr, in_left := raw_data(input), uint(len(input))
	// Each round past the first doubles the room, so 48 rounds pass any size a buffer can have.
	for _ in 0 ..< 48 {
		w := out.heap if out.heap != nil else raw_data(out.stack[:])
		out_ptr, out_left := w[out.n:], uint(out.cap - out.n)
		r := posix.iconv(cd, &in_ptr, &in_left, &out_ptr, &out_left)
		out.n = out.cap - int(out_left)
		if r != ~uint(0) { return true }
		if posix.errno() != .E2BIG || !iconv_grow(out) {
			iconv_free(out)
			return false
		}
	}
	iconv_free(out)
	return false
}

// Doubles the room in `out`, moving its bytes to storage made for them. False when the allocator
// fails.
@(private)
iconv_grow :: proc "contextless" (out: ^Iconv_Out) -> bool {
	n := out.cap * 2
	if out.heap != nil {
		p := ([^]u8)(static_realloc(out.heap, uint(n)))
		if p == nil { return false }
		out.heap = p
	} else {
		p := ([^]u8)(static_alloc(uint(n)))
		if p == nil { return false }
		copy(p[:out.n], out.stack[:out.n])
		out.heap = p
	}
	out.cap = n
	return true
}

// `self` in encoding `encoding`, or the locale's when it is empty: the engine's
// `to_multibyte_char_buffer`. iconv converts the String's UTF-8 with its terminator, as the engine's
// `utf8()` gives it, so the buffer ends in the encoding's 0 for any String but the empty one, which
// gives no bytes. False where the engine prints an error, and the caller then asks the engine: a
// character past 0x1FFFFF, an encoding iconv does not know, and a character it cannot convert.
@(private)
multibyte_buffered :: proc "contextless" (self: ^String, encoding: String) -> (out: PackedByteArray, ok: bool) {
	if !(string_layout_known && packed_layout_known) { return }
	name_buf: [128]u8
	name := iconv_name(encoding, name_buf[:]) or_return
	chars := string_read(self)
	n := 0
	for c in chars {
		u := u32(c)
		if u > 0x1fffff { return }
		n += 1 + int(u > 0x7f) + int(u > 0x7ff) + int(u > 0xffff)
	}
	stack: [512]u8
	input := stack[:]
	if n + 1 > len(stack) {
		p := ([^]u8)(static_alloc(uint(n + 1)))
		if p == nil { return }
		input = p[:n + 1]
	}
	defer if raw_data(input) != raw_data(stack[:]) { static_free(raw_data(input)) }
	at := 0
	for c in chars { at += utf8_put(raw_data(input[at:]), u32(c)) }
	input[at] = 0
	// The engine's `utf8()` of the empty String is empty, with no terminator.
	converted: Iconv_Out
	iconv_run(name, "UTF-8", input[:n + 1] if n > 0 else nil, &converted) or_return
	defer iconv_free(&converted)
	bytes := iconv_bytes(&converted)
	if len(bytes) > 0 { copy(packed_byte_storage(&out, len(bytes))[:len(bytes)], bytes) }
	return out, true
}

// `self` read as text in encoding `encoding`, or the locale's when it is empty: the engine's
// `get_string_from_multibyte_char`, the bytes iconv makes of it read up to the first 0 as UTF-8 as
// `utf8_text` reads them. False where the engine prints an error or the text is unusual, and the caller then asks the
// engine: an encoding iconv does not know, bytes it cannot convert, and text `utf8_text` leaves to
// the engine.
@(private)
bytes_multibyte_text :: proc "contextless" (self: ^PackedByteArray, encoding: String) -> (out: String, ok: bool) {
	if !(string_layout_known && packed_layout_known) { return }
	bytes := packed_read_byte(self)
	if len(bytes) == 0 { return {}, true }
	name_buf: [128]u8
	name := iconv_name(encoding, name_buf[:]) or_return
	converted: Iconv_Out
	iconv_run("UTF-8", name, bytes, &converted) or_return
	defer iconv_free(&converted)
	// String::utf8 stops at the first 0, which most encodings end the engine's buffers with.
	text := iconv_bytes(&converted)
	for b, i in text {
		if b == 0 {
			text = text[:i]
			break
		}
	}
	return utf8_text(text)
}
