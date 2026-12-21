package codec

import "core:math/rand"
import "core:testing"

// The dense in-flight form against the hash table, side by side: random adds and drops of random
// ids, masks of every width, zero masks among them (a C of an id with no changed fields still
// counts as in flight). After every op both forms agree on every id's mask, on whether it is in
// flight, and on how many ids are.
@(test)
flight_dense_vs_table :: proc(t: ^testing.T) {
	N :: 200
	OPS :: 20000
	g := rand.create(0x5EED_F1D)
	gen := rand.default_random_generator(&g)
	context.random_generator = gen
	for w in ([4]int{1, 2, 4, 8}) {
		fm: Flight_Masks
		if !testing.expect(t, fm_make(&fm, w, 512, context.allocator)) { return }
		defer delete(fm.block)
		block := make([]u8, N * (w + 1))
		defer delete(block)
		fd := Flight_Dense{block = block, mask = block[:N * w], count = block[N * w:], width = w}
		ref: [N]int
		live, zero_live := 0, 0
		full := ~u64(0) if w == 8 else (u64(1) << uint(8 * w)) - 1
		for op in 0 ..< OPS {
			id := u32(rand.uint32() % N)
			// Drops a little more often than adds once an id is in flight, so counts rise and fall.
			if ref[id] < FLY && (ref[id] == 0 || rand.uint32() % 100 < 48) {
				mask: u64
				switch rand.uint32() % 4 {
				case 0: mask = 0
				case 1: mask = u64(1) << uint(rand.uint32() % u32(8 * w))
				case: mask = rand.uint64() & full
				}
				testing.expect(t, fm_add(&fm, id, mask))
				fd_add(&fd, id, mask)
				ref[id] += 1
			} else if ref[id] > 0 {
				fm_drop(&fm, id)
				fd_drop(&fd, id)
				ref[id] -= 1
			}
			for x in 0 ..< u32(N) {
				in_flight := ref[x] > 0
				ok := fm_get(&fm, x) == fd_get(&fd, x) && fm_has(&fm, x) == in_flight && (fd.count[x] > 0) == in_flight
				if !testing.expectf(t, ok, "width %d, op %d, id %d: masks %x vs %x, count %d", w, op, x, fm_get(&fm, x), fd_get(&fd, x), ref[x]) { return }
				if in_flight && fd_get(&fd, x) == 0 { zero_live += 1 }
			}
			if !testing.expectf(t, fm.n == fd.n, "width %d, op %d: %d ids in the table, %d dense", w, op, fm.n, fd.n) { return }
			live = max(live, fd.n)
		}
		// The case the count exists for: ids in flight with an empty mask.
		testing.expectf(t, zero_live > 0, "width %d: no id was in flight with an empty mask", w)
		testing.expectf(t, live > N / 2, "width %d: at most %d ids in flight at once", w, live)
		testing.expect_value(t, fm.unrec, 0)
	}
}
