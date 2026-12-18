// Handles that detect a stale reference, and sets of them, for entities kept as dense columns.
//
// A `Handle_Pool` hands out a `Handle` per live entity and keeps the live entities packed in rows
// `0 ..< count`. The caller keeps its own columns, one fixed slice of the pool's capacity each
// (`positions: []Vector3`, `velocities: []Vector3`, ...), so every per-tick loop runs over
// `0 ..< pool.count` with no holes and no checks. A removal moves the last row into the removed
// one; the caller applies that same move to every column with `column_move`:
//
//	h, row, ok := handle_pool_add(&pool)
//	if ok { positions[row] = spawn_at; lifetimes[row] = 2 }
//	...
//	if to, from, ok := handle_pool_remove(&pool, h); ok {
//		column_move(positions, to, from)
//		column_move(lifetimes, to, from)
//	}
//
// A handle names its slot and that slot's generation, which each removal bumps, so a handle kept
// past its entity's removal, in an event or another entity's column, resolves to nothing instead
// of to whatever entity reuses the slot. The zero Handle never resolves: generation 0 is never
// issued.
//
// A `Handle_Set` holds membership by presence (alive, poisoned, selected), in place of a bool
// column: a pass over the members reads only the members. A set does not see the pool's
// removals: remove a handle from every set before `handle_pool_remove`, or call
// `handle_set_prune` after; until then its `handle_set_items` may yield a stale handle, which
// `handle_pool_dense` rejects.
//
// Capacity is fixed at make: neither the pool nor a set grows, so the caller's columns are never
// reallocated under a loop. Only make and destroy allocate.
package godot

// An entity's reference: its pool slot and the slot's generation when it was added.
Handle :: struct {
	index: u32,
	gen:   u32,
}

// The free-slot list's end.
@(private)
HANDLE_NO_SLOT :: max(u32)

// Live entities by handle, packed in dense rows `0 ..< count`.
Handle_Pool :: struct {
	gens:       []u32, // per slot: its current generation, never 0
	slot_dense: []u32, // per slot: its dense row while live, the next free slot while free
	dense_slot: []u32, // per dense row: its slot
	free_head:  u32,   // the first free slot, HANDLE_NO_SLOT when the pool is full
	count:      int,   // live entities, the dense rows in use
}

// A pool for `cap` entities, all slots free. Destroy with `handle_pool_destroy`.
handle_pool_make :: proc(cap: int, allocator := context.allocator) -> (p: Handle_Pool) {
	assert(cap >= 0 && cap < int(HANDLE_NO_SLOT), "handle_pool_make: capacity out of range")
	p.gens = make([]u32, cap, allocator)
	p.slot_dense = make([]u32, cap, allocator)
	p.dense_slot = make([]u32, cap, allocator)
	for i in 0 ..< cap {
		p.gens[i] = 1
		p.slot_dense[i] = u32(i + 1)
	}
	if cap > 0 { p.slot_dense[cap - 1] = HANDLE_NO_SLOT }
	p.free_head = 0 if cap > 0 else HANDLE_NO_SLOT
	return
}

handle_pool_destroy :: proc(p: ^Handle_Pool, allocator := context.allocator) {
	delete(p.gens, allocator)
	delete(p.slot_dense, allocator)
	delete(p.dense_slot, allocator)
	p^ = {}
}

// The pool's capacity, the length every column needs.
handle_pool_cap :: #force_inline proc "contextless" (p: ^Handle_Pool) -> int {
	return len(p.gens)
}

// Adds an entity: its handle and `dense`, its row, which is `count - 1`; the caller writes that
// row of each column. A full pool answers ok = false and changes nothing.
handle_pool_add :: proc "contextless" (p: ^Handle_Pool) -> (h: Handle, dense: int, ok: bool) {
	slot := p.free_head
	if slot == HANDLE_NO_SLOT { return }
	p.free_head = p.slot_dense[slot]
	dense = p.count
	p.slot_dense[slot] = u32(dense)
	p.dense_slot[dense] = slot
	p.count += 1
	return Handle{slot, p.gens[slot]}, dense, true
}

// Removes `h`'s entity by moving the last row, `from`, into its row, `to`; the caller applies the
// same move to each column (`column_move`). `to == from` when the removed row was the last. A
// stale or zero handle answers ok = false and changes nothing. Every handle to the removed entity
// is stale from here on.
handle_pool_remove :: proc "contextless" (p: ^Handle_Pool, h: Handle) -> (to, from: int, ok: bool) {
	to = handle_pool_dense(p, h) or_return
	from = p.count - 1
	last_slot := p.dense_slot[from]
	p.dense_slot[to] = last_slot
	p.slot_dense[last_slot] = u32(to)
	// After the move, which writes the removed slot's own entry when it held the last row.
	p.slot_dense[h.index] = p.free_head
	p.free_head = h.index
	gen := p.gens[h.index] + 1
	p.gens[h.index] = gen if gen != 0 else 1
	p.count = from
	return to, from, true
}

// `h`'s dense row, or false when `h` is stale, zero, or names no slot of the pool.
handle_pool_dense :: proc "contextless" (p: ^Handle_Pool, h: Handle) -> (dense: int, ok: bool) {
	if int(h.index) >= len(p.gens) || p.gens[h.index] != h.gen { return }
	d := p.slot_dense[h.index]
	// A free slot's entry is a free-list link: it is live only when its row points back at it.
	if int(d) >= p.count || p.dense_slot[d] != h.index { return }
	return int(d), true
}

// Whether `h` names a live entity.
handle_pool_live :: #force_inline proc "contextless" (p: ^Handle_Pool, h: Handle) -> bool {
	_, ok := handle_pool_dense(p, h)
	return ok
}

// The live handle of dense row `dense`, which must be in `0 ..< count`: for keeping in an event, a
// save or another entity's column.
handle_pool_handle :: proc "contextless" (p: ^Handle_Pool, dense: int) -> Handle {
	assert_contextless(dense >= 0 && dense < p.count, "handle_pool_handle: row out of range")
	slot := p.dense_slot[dense]
	return Handle{slot, p.gens[slot]}
}

// Moves row `from` of a column into row `to`, as `handle_pool_remove` asks of each column.
column_move :: #force_inline proc "contextless" (col: []$T, to, from: int) {
	col[to] = col[from]
}

// Handles of one pool, each at most once, packed in `items[:count]`.
Handle_Set :: struct {
	at:    []u32,    // per pool slot: its handle's position in items, plus 1; 0 when absent
	items: []Handle,
	count: int,
}

// A set for handles of a pool of capacity `cap`. Destroy with `handle_set_destroy`.
handle_set_make :: proc(cap: int, allocator := context.allocator) -> (s: Handle_Set) {
	assert(cap >= 0 && cap < int(HANDLE_NO_SLOT), "handle_set_make: capacity out of range")
	s.at = make([]u32, cap, allocator)
	s.items = make([]Handle, cap, allocator)
	return
}

handle_set_destroy :: proc(s: ^Handle_Set, allocator := context.allocator) {
	delete(s.at, allocator)
	delete(s.items, allocator)
	s^ = {}
}

// Adds `h`; false when it is there already, is the zero handle, or names no slot of the set's
// capacity. A handle of the same slot already there is replaced in place when `h` is newer, so a
// stale member gives way to the slot's new entity; when `h` is the older one, it is stale itself
// and answers false, leaving the member in place. Newer is by generation, across its wrap.
handle_set_insert :: proc "contextless" (s: ^Handle_Set, h: Handle) -> bool {
	if h.gen == 0 || int(h.index) >= len(s.at) { return false }
	at := s.at[h.index]
	if at != 0 {
		if i32(h.gen - s.items[at - 1].gen) <= 0 { return false }
		s.items[at - 1] = h
		return true
	}
	s.items[s.count] = h
	s.count += 1
	s.at[h.index] = u32(s.count)
	return true
}

// Removes `h` by moving the last item into its place; false when `h` is not in the set.
handle_set_remove :: proc "contextless" (s: ^Handle_Set, h: Handle) -> bool {
	if !handle_set_has(s, h) { return false }
	i := s.at[h.index] - 1
	last := s.items[s.count - 1]
	s.items[i] = last
	s.at[last.index] = i + 1
	// After the move, which writes `h`'s own entry when it was the last item.
	s.at[h.index] = 0
	s.count -= 1
	return true
}

// Whether `h` itself, generation included, is in the set: a stale handle never is.
handle_set_has :: proc "contextless" (s: ^Handle_Set, h: Handle) -> bool {
	if int(h.index) >= len(s.at) { return false }
	at := s.at[h.index]
	return at != 0 && s.items[at - 1] == h
}

// The members, packed, for iteration. Removing from the set during the loop moves its last item.
handle_set_items :: #force_inline proc "contextless" (s: ^Handle_Set) -> []Handle {
	return s.items[:s.count]
}

// Removes every handle that `p` no longer has live, and answers how many.
handle_set_prune :: proc "contextless" (s: ^Handle_Set, p: ^Handle_Pool) -> (dropped: int) {
	i := 0
	// Each pass keeps an item and moves on, or drops one and shrinks the set: `count` passes.
	passes := s.count
	for _ in 0 ..< passes {
		if i >= s.count { break }
		h := s.items[i]
		if handle_pool_live(p, h) {
			i += 1
			continue
		}
		handle_set_remove(s, h)
		dropped += 1
	}
	return
}
