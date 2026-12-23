package codec

import "core:math/rand"
import "core:slice"
import "core:testing"

// dense_fold against its form before the ids of a word went in one mask (step 8): the same
// p/h/x/u/n and the same hold changes in the same order, over runs of one or two ascending
// segments (the second may share a word with the first), applied and lost, for every op.

@(private = "file")
dense_fold_ref :: proc(s: ^Server, wk: ^Worker, pk: ^Peer_Kind, k: int, op: Op, run: []u32, later: []u64, applied: bool) {
	#no_bounds_check for id in run {
		wi, b := id >> 6, u64(1) << (id & 63)
		switch op {
		case .S:
			assert(pk.p[wi] & b != 0, "wire: codec: an S in flight for an untracked id")
			pk.p[wi] &~= b
			if applied {
				pk.h[wi] |= b
				pk.x[wi] &~= b
			} else if pk.h[wi] & b == 0 {
				pk.x[wi] &~= b
				pk.u[wi] &~= b
				hold_dec(s, wk, k, id)
				pk.n -= 1
			}
		case .D:
			assert(pk.p[wi] & b != 0, "wire: codec: a D in flight for an untracked id")
			pk.p[wi] &~= b
			if applied {
				pk.h[wi] &~= b
				pk.e[wi] &~= b
				pk.x[wi] &~= b
				pk.u[wi] &~= b
				hold_dec(s, wk, k, id)
				pk.n -= 1
			}
		case .DS, .C:
			if (pk.h[wi] | pk.p[wi]) & b == 0 { continue }
			pk.u[wi] &~= b &~ later[wi]
			if applied { pk.x[wi] &~= b }
		}
	}
}

@(private = "file")
Fold_Case :: struct {
	pk:    Peer_Kind,
	wk:    Worker,
}

@(private = "file")
fold_case_make :: proc(words: int) -> (c: Fold_Case) {
	c.pk.dense = true
	c.pk.h = make([]u64, words, context.temp_allocator)
	c.pk.x = make([]u64, words, context.temp_allocator)
	c.pk.p = make([]u64, words, context.temp_allocator)
	c.pk.u = make([]u64, words, context.temp_allocator)
	c.pk.e = make([]u64, words, context.temp_allocator)
	c.wk.log = make([dynamic]u32, context.temp_allocator)
	return
}

@(private = "file")
fold_case_copy :: proc(dst, src: ^Fold_Case) {
	copy(dst.pk.h, src.pk.h)
	copy(dst.pk.x, src.pk.x)
	copy(dst.pk.p, src.pk.p)
	copy(dst.pk.u, src.pk.u)
	copy(dst.pk.e, src.pk.e)
	dst.pk.n = src.pk.n
	clear(&dst.wk.log)
}

// A density in 1/64ths: 0 picks none, 64 all, else each id with that chance.
@(private = "file")
pick :: proc(r: ^rand.Generator, dens: int) -> bool {
	return dens >= 64 || (dens > 0 && int(rand.uint32(r^) & 63) < dens)
}

@(test)
dense_fold_grouped :: proc(t: ^testing.T) {
	r := rand.create(11)
	g := rand.default_random_generator(&r)
	DENS := [?]int{0, 1, 6, 32, 63, 64}
	cases := 0
	for words in ([?]int{1, 2, 5, 64}) {
		max_n := words * 64
		a, b := fold_case_make(words), fold_case_make(words)
		later := make([]u64, words, context.temp_allocator)
		run := make([dynamic]u32, context.temp_allocator)
		for iter in 0 ..< 400 {
			// The cursor splits the run; iter % 4 == 0 puts it mid-word so both segments meet.
			cur := int(rand.uint32(g)) % max_n
			if iter % 4 == 0 { cur = (cur &~ 63) + 1 + int(rand.uint32(g)) % 62 }
			d1, d2 := DENS[iter % len(DENS)], DENS[(iter / len(DENS)) % len(DENS)]
			clear(&run)
			for id in cur ..< max_n { if pick(&g, d1) { append(&run, u32(id)) } }
			for id in 0 ..< cur { if pick(&g, d2) { append(&run, u32(id)) } }
			for op in Op {
				for applied in ([?]bool{true, false}) {
					// Fresh flags per op: an earlier op would leave every run id tracked and its U clear.
					for wi in 0 ..< words {
						a.pk.h[wi], a.pk.x[wi], a.pk.p[wi], a.pk.u[wi] = rand.uint64(g), rand.uint64(g), rand.uint64(g), rand.uint64(g)
						a.pk.e[wi], later[wi] = rand.uint64(g), rand.uint64(g)
					}
					// S and D are only in flight for a tracked id.
					if op == .S || op == .D { for id in run { a.pk.p[id >> 6] |= u64(1) << (id & 63) } }
					a.pk.n = 100000
					clear(&a.wk.log)
					fold_case_copy(&b, &a)
					dense_fold(nil, &a.wk, &a.pk, 3, op, run[:], later, applied)
					dense_fold_ref(nil, &b.wk, &b.pk, 3, op, run[:], later, applied)
					ok := slice.equal(a.pk.h, b.pk.h) && slice.equal(a.pk.x, b.pk.x) && slice.equal(a.pk.p, b.pk.p) && slice.equal(a.pk.u, b.pk.u) && slice.equal(a.pk.e, b.pk.e) && a.pk.n == b.pk.n && slice.equal(a.wk.log[:], b.wk.log[:])
					if !testing.expectf(t, ok, "words %d iter %d op %v applied %v cur %d run %v h %x/%x x %x/%x p %x/%x u %x/%x e %x/%x n %d/%d log %v/%v", words, iter, op, applied, cur, run[:], a.pk.h, b.pk.h, a.pk.x, b.pk.x, a.pk.p, b.pk.p, a.pk.u, b.pk.u, a.pk.e, b.pk.e, a.pk.n, b.pk.n, a.wk.log[:], b.wk.log[:]) { return }
					cases += 1
				}
			}
		}
	}
	testing.expect(t, cases == 4 * 400 * len(Op) * 2)
}
