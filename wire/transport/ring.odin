package transport

import "base:intrinsics"
import "core:mem"

// Spsc is a bounded single-producer single-consumer queue of u32 slot indices, without a lock and
// without allocation after spsc_init. It is the design of Spsc_Ring in godot/ring.odin, copied
// here because package wire never imports godot (and godot never imports wire): head and tail are
// u64 counters that only grow, each on its own 64-byte cache line; push loads tail Relaxed and
// head Acquire, writes the slot, stores tail Release; pop loads head Relaxed and tail Acquire,
// reads the slot, stores head Release.
// invariant: len(slots) == 0 || u64(len(slots)) == mask + 1
@(private)
Spsc :: struct {
	_:     [64]u8,
	head:  u64, // written by the consumer only
	_:     [56]u8,
	tail:  u64, // written by the producer only
	_:     [56]u8,
	mask:  u64,
	slots: []u32,
}

// Makes room for `capacity` entries, a power of two. Returns false otherwise or on allocation
// failure.
// ensures: result ==> len(r.slots) == capacity
@(private)
spsc_init :: proc(r: ^Spsc, capacity: int, allocator: mem.Allocator) -> bool {
	if capacity <= 0 || capacity & (capacity - 1) != 0 { return false }
	slots, err := make([]u32, capacity, allocator)
	if err != nil { return false }
	r.head, r.tail, r.mask, r.slots = 0, 0, u64(capacity - 1), slots
	return true
}

@(private)
spsc_destroy :: proc(r: ^Spsc, allocator: mem.Allocator) {
	delete(r.slots, allocator)
	r.slots = nil
}

// Producer side. Refuses when full.
// requires: len(r.slots) > 0
// wraps: tail - head is how many wait, also after the counters wrap
@(private)
spsc_push :: proc "contextless" (r: ^Spsc, v: u32) -> bool {
	tail := intrinsics.atomic_load_explicit(&r.tail, .Relaxed)
	head := intrinsics.atomic_load_explicit(&r.head, .Acquire)
	if tail - head > r.mask { return false }
	r.slots[tail & r.mask] = v
	intrinsics.atomic_store_explicit(&r.tail, tail + 1, .Release)
	return true
}

// Consumer side. Refuses when empty.
// requires: len(r.slots) > 0
// wraps: the counters only grow
@(private)
spsc_pop :: proc "contextless" (r: ^Spsc) -> (v: u32, ok: bool) {
	head := intrinsics.atomic_load_explicit(&r.head, .Relaxed)
	tail := intrinsics.atomic_load_explicit(&r.tail, .Acquire)
	if head == tail { return 0, false }
	v = r.slots[head & r.mask]
	intrinsics.atomic_store_explicit(&r.head, head + 1, .Release)
	return v, true
}
