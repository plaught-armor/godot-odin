package godot

import "base:intrinsics"
import "core:sync"

/*
Spsc_Ring is a bounded single-producer single-consumer queue of plain structs.
It carries control messages from the main thread to a real-time thread (the
audio mix) without a lock and without allocation, so either side can use it
inside a real-time scope.

N must be a power of two. T must be plain data: no pointers the consumer would
chase into memory the producer may free, no strings, no maps. The ring copies
T by value in both directions.

Ordering. head and tail are u64 counters that only grow (no wrap in practice:
2^64 messages), each on its own 64-byte cache line so the two sides never
share a line. The ring starts with 64 bytes of padding, so head shares no line
with whatever sits before the ring either. It cannot use #align(64): a class
instance aligns to 16 at most (HEADER in class.odin), and rings live in them.

- push (producer): load tail Relaxed (only the producer writes it), load head
  Acquire (pairs with the consumer's Release store, so the slot the consumer
  copied out is no longer read before we overwrite it), refuse when full,
  write the slot, then store tail Release (publishes the slot write).
- pop (consumer): load head Relaxed (only the consumer writes it), load tail
  Acquire (pairs with the producer's Release store, so the slot write is
  visible), refuse when empty, copy the slot out, then store head Release
  (hands the slot back to the producer).

A refused push bumps `drops`; neither side ever blocks or logs. In debug
builds each side records the first thread that used it, and a use from any
other thread bumps `misuse` (never logs, so it is safe on the audio thread).
Read both counters from main with ring_drops and ring_misuse.
*/
Spsc_Ring :: struct($T: typeid, $N: int) where N > 0 && (N & (N - 1)) == 0 && intrinsics.type_is_struct(T) {
	_:         [64]u8,
	head:      u64,
	_:         [56]u8,
	tail:      u64,
	_:         [56]u8,
	drops:     u64,
	misuse:    u64,
	producer:  int,
	consumer:  int,
	_:         [32]u8,
	slots:     [N]T,
}

// Push copies `item` into the ring. Producer side only. Returns false (and
// counts a drop) when the ring is full.
ring_push :: proc "contextless" (r: ^Spsc_Ring($T, $N), item: T) -> bool {
	when ODIN_DEBUG { ring_check_side(r, &r.producer) }
	tail := intrinsics.atomic_load_explicit(&r.tail, .Relaxed)
	head := intrinsics.atomic_load_explicit(&r.head, .Acquire)
	if tail - head >= u64(N) {
		intrinsics.atomic_add_explicit(&r.drops, 1, .Relaxed)
		intrinsics.atomic_add_explicit(&ring_drops_total, 1, .Relaxed)
		return false
	}
	r.slots[tail & u64(N - 1)] = item
	intrinsics.atomic_store_explicit(&r.tail, tail + 1, .Release)
	return true
}

// Pop copies the oldest item out. Consumer side only. Returns false when
// the ring is empty.
ring_pop :: proc "contextless" (r: ^Spsc_Ring($T, $N)) -> (item: T, ok: bool) {
	when ODIN_DEBUG { ring_check_side(r, &r.consumer) }
	head := intrinsics.atomic_load_explicit(&r.head, .Relaxed)
	tail := intrinsics.atomic_load_explicit(&r.tail, .Acquire)
	if head == tail { return }
	item = r.slots[head & u64(N - 1)]
	intrinsics.atomic_store_explicit(&r.head, head + 1, .Release)
	return item, true
}

// Ring_len is how many items wait in the ring. Exact on either side for its own end; the other
// end may move meanwhile, so the producer reads a bound on what is free, the consumer one on
// what is waiting.
ring_len :: proc "contextless" (r: ^Spsc_Ring($T, $N)) -> int {
	head := intrinsics.atomic_load_explicit(&r.head, .Acquire)
	tail := intrinsics.atomic_load_explicit(&r.tail, .Acquire)
	return int(tail - head)
}

// Ring_drops is how many pushes were refused because the ring was full.
ring_drops :: proc "contextless" (r: ^Spsc_Ring($T, $N)) -> u64 {
	return intrinsics.atomic_load_explicit(&r.drops, .Relaxed)
}

// Ring_misuse is how many pushes or pops came from a thread other than the
// first one seen on that side. Always 0 in release builds (not checked).
ring_misuse :: proc "contextless" (r: ^Spsc_Ring($T, $N)) -> u64 {
	return intrinsics.atomic_load_explicit(&r.misuse, .Relaxed)
}

// Ring_reset_sides forgets the recorded producer and consumer threads, for a
// ring handed to new threads (a stream restarted on another mix thread).
// Only call it while neither side is running.
ring_reset_sides :: proc "contextless" (r: ^Spsc_Ring($T, $N)) {
	intrinsics.atomic_store_explicit(&r.producer, 0, .Relaxed)
	intrinsics.atomic_store_explicit(&r.consumer, 0, .Relaxed)
}

// The calling thread's id. Not generic, so the sync import is used even where no ring is made.
@(private)
ring_thread_id :: proc "contextless" () -> int { return sync.current_thread_id() }

@(private)
ring_check_side :: proc "contextless" (r: ^Spsc_Ring($T, $N), side: ^int) {
	id := ring_thread_id()
	seen := intrinsics.atomic_load_explicit(side, .Relaxed)
	if seen == id { return }
	if seen == 0 {
		_, swapped := intrinsics.atomic_compare_exchange_strong_explicit(side, 0, id, .Relaxed, .Relaxed)
		if swapped { return }
		if intrinsics.atomic_load_explicit(side, .Relaxed) == id { return }
	}
	intrinsics.atomic_add_explicit(&r.misuse, 1, .Relaxed)
	intrinsics.atomic_add_explicit(&ring_misuse_total, 1, .Relaxed)
}

// Every ring's drops and misuses together, for `audio_realtime_counts`.
@(private)
ring_drops_total: u64

@(private)
ring_misuse_total: u64
