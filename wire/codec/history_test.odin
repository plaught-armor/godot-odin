package codec

import "core:mem"
import "core:testing"
import "../transport"

// Tests only: the server's whole block of kind k at ring tick tk into dst (row x max_n bytes),
// rebuilt from the history; false for a tick the ring no longer holds.
@(private)
server_block :: proc(s: ^Server, k: int, tk: u32, dst: []u8) -> bool {
	h := &s.hist[k]
	n := s.max_n[k]
	if tk == 0 || tk > s.tick || s.tick - tk >= SNAP_RING { return false }
	if h.capped && tk < s.tick && tk + 1 < h.oldest { return false }
	if tk == s.tick {
		copy(dst, h.cur)
		return true
	}
	ids := make([]u32, n)
	defer delete(ids)
	for i in 0 ..< n { ids[i] = u32(i) }
	history_gather(h, &s.codec.kinds[k], n, ids, tk, s.tick, dst)
	return true
}

// Tests only: a new zeroed block of kind k, row x max_n bytes.
@(private)
server_block_make :: proc(s: ^Server, k: int) -> []u8 {
	return make([]u8, s.codec.kinds[k].row * s.max_n[k])
}

// Every ring tick's block rebuilt from the history equals the block captured then, through both
// history_gather and history_base, over dense ticks (many ids move), sparse ticks (a few), an id
// changed at several ticks, despawns and spawns. A gather that took the newest record past the
// base, not the oldest, gets id 7's row wrong.
@(test)
history_rebuild :: proc(t: ^testing.T) {
	N :: 4096
	w: Filter_World
	if !world_make(t, &w, N, 8, false) { return }
	defer world_free(&w)
	for i in 0 ..< N - 64 {
		id, ok := server_spawn(&w.s, 0)
		if !testing.expect(t, ok) { return }
		ship_set(&w, id, f32(i) * 1.37 + 0.5)
	}
	refs: [SNAP_RING][]u8
	for &r in refs { r = server_block_make(&w.s, 0) }
	got := server_block_make(&w.s, 0)
	defer { for r in refs { delete(r) }; delete(got) }
	ids := make([]u32, N)
	defer delete(ids)
	for i in 0 ..< N { ids[i] = u32(i) }
	h := &w.s.hist[0]
	kd := &w.codec.kinds[0]
	dense, sparse := 0, 0
	for tick in 0 ..< 200 {
		// Every third tick moves a fifth of the ids (a dense record); the others a few.
		m := N / 5 if tick % 3 == 0 else 7
		for j in 0 ..< m {
			id := u32((tick * 131 + j * 17) % (N - 64))
			if id_has(w.s.ids[0].present, id) { ship_set(&w, id, f32(tick) * 0.75 + f32(id)) }
		}
		if tick % 2 == 1 { ship_set(&w, 7, f32(tick) * 3.5) }
		if tick % 11 == 5 { server_despawn(&w.s, 0, u32((tick * 37) % (N - 64))) }
		if tick % 11 == 9 {
			if id, ok := server_spawn(&w.s, 0); ok { ship_set(&w, id, f32(tick)) }
		}
		if !testing.expect(t, server_capture(&w.s)) { return }
		ct := w.s.tick
		rec := h.rec[ct % SNAP_RING]
		if rec.dense { dense += 1 } else { sparse += 1 }
		copy(refs[ct % SNAP_RING], h.cur)
		for back in ([]u32{1, 2, 3, 5, 9, 17, 40, SNAP_RING - 1}) {
			if back >= ct - 1 { continue }
			b := ct - back
			testing.expect(t, server_block(&w.s, 0, b, got))
			if !testing.expectf(t, mem.compare(got, refs[b % SNAP_RING]) == 0, "tick %d: gathered block of tick %d differs", ct, b) { return }
			mem.zero_slice(got)
			blk := history_base(h, kd, N, ids, b, ct, got)
			if !testing.expectf(t, mem.compare(blk, refs[b % SNAP_RING]) == 0, "tick %d: base block of tick %d differs", ct, b) { return }
		}
	}
	testing.expect(t, dense > 50 && sparse > 100)
}

// A codec from another tools/codecgen version is refused at every init, logged.
@(test)
codec_gen_version_refused :: proc(t: ^testing.T) {
	codec, ok := test_codec()
	if !testing.expect(t, ok) { return }
	codec.gen_version = CODEC_GEN_VERSION - 1
	@(static) logged: int
	logged = 0
	log :: proc(level: transport.Log_Level, msg: string) { if level == .Error { logged += 1 } }
	ships := make(#soa[]Test_Ship, 4)
	units := make(#soa[]Test_Unit, 4)
	defer { delete(ships); delete(units) }
	s: Server
	testing.expect(t, !server_init(&s, &codec, {4, 4}, {&ships, &units}, context.allocator, log, false))
	c: Client
	testing.expect(t, !client_init(&c, &codec, {4, 4}, {&ships, &units}, context.allocator, log))
	is: Input_Server
	testing.expect(t, !input_server_init(&is, &codec, context.allocator, log))
	ic: Input_Client
	testing.expect(t, !input_client_init(&ic, &codec, context.allocator, log))
	testing.expect_value(t, logged, 4)
}

// Per test: tests run on their own threads.
@(private = "file", thread_local)
errors: int

@(private = "file")
count_errors :: proc(level: transport.Log_Level, msg: string) { errors += int(level != .Info) }

// Tests only: a capped history's records, of every tick from h.oldest, lie in the arena and
// overlap no other.
@(private)
history_disjoint :: proc(h: ^History, kd: ^Kind, n: int, t: u32) -> bool {
	for a := h.oldest; a <= t; a += 1 {
		ra := h.rec[a % SNAP_RING]
		if ra.tick != a { return false }
		ea := ra.at + (n if ra.dense else ra.m) * kd.row
		if ra.at < 0 || ea > len(h.arena) { return false }
		for b := a + 1; b <= t; b += 1 {
			rb := h.rec[b % SNAP_RING]
			eb := rb.at + (n if rb.dense else rb.m) * kd.row
			if ra.at < eb && rb.at < ea { return false }
		}
	}
	return true
}

// A capped history over a peer that acks every ACK_EVERY ticks: at a churn whose records fit the
// cap, no base goes too old; at full churn (a dense record a tick, or two of 7) the arena holds a few, so bases
// past them take fulls, which Stats.too_old counts; uncapped, full churn takes none. Every
// applied packet leaves the client's block equal to the server's, the capped records never
// overlap, and each base the arena still holds rebuilds exactly while one it lost is refused.
@(test)
history_cap_fulls :: proc(t: ^testing.T) {
	N :: 1024
	ACK_EVERY :: 20
	KEEP :: 6 // dense records the cap holds
	// mixed: churn from MIXES, dense records and sparse ones (under N / HISTORY_DENSE ids) of a
	// period no lap of the arena divides, so a wrap leaves records past the head.
	MIXES :: [7]int{N, 5, 31, 20, N, 12, 3}
	Row :: struct { churn: int, mixed, cap, too_old: bool }
	// 25 ids: sparse records, which wrap the arena in 300 ticks with every base past ACK_EVERY kept.
	rows := []Row{{25, false, true, false}, {N, false, true, true}, {N, true, true, true}, {N, false, false, false}}
	for row in rows {
		w: Filter_World
		ok: bool
		w.codec, ok = test_codec()
		if !testing.expect(t, ok) { return }
		w.ships = make(#soa[]Test_Ship, N)
		w.units = make(#soa[]Test_Unit, 8)
		slots := 0
		max_n := [2]int{N, 8}
		for kd, k in w.codec.kinds { slots += (kd.row * max_n[k] + 63) &~ 63 }
		errors = 0
		cap := KEEP * slots if row.cap else 0
		if !testing.expect(t, server_init(&w.s, &w.codec, {N, 8}, {&w.ships, &w.units}, context.allocator, count_errors, true, cap)) { return }
		defer world_free(&w)
		p: Peer
		if !testing.expect(t, peer_init(&w.s, &p)) { return }
		defer peer_destroy(&w.s, &p)
		c: Client
		got_ships := make(#soa[]Test_Ship, N)
		got_units := make(#soa[]Test_Unit, 8)
		defer { delete(got_ships); delete(got_units) }
		if !testing.expect(t, client_init(&c, &w.codec, {N, 8}, {&got_ships, &got_units}, context.allocator, count_errors)) { return }
		defer client_destroy(&c)
		for i in 0 ..< N {
			id, sok := server_spawn(&w.s, 0)
			if !testing.expect(t, sok) { return }
			ship_set(&w, id, f32(i) * 1.37 + 0.5)
		}
		h := &w.s.hist[0]
		kd := &w.codec.kinds[0]
		refs: [SNAP_RING][]u8
		for &r in refs { r = server_block_make(&w.s, 0) }
		got := server_block_make(&w.s, 0)
		defer { for r in refs { delete(r) }; delete(got) }
		for tick in 0 ..< 300 {
			mixes := MIXES
			churn := mixes[tick % 7] if row.mixed else row.churn
			for j in 0 ..< churn { ship_set(&w, u32((tick * 131 + j * 17) % N), f32(tick) * 0.75 + f32(j)) }
			if !testing.expect(t, server_capture(&w.s)) { return }
			ct := w.s.tick
			copy(refs[ct % SNAP_RING], h.cur)
			if row.cap {
				if !testing.expectf(t, history_disjoint(h, kd, N, ct), "churn %d tick %d: capped records overlap", row.churn, ct) { return }
				for back in u32(1) ..< min(ct, SNAP_RING) {
					b := ct - back
					held := server_block(&w.s, 0, b, got)
					if !testing.expect_value(t, held, b + 1 >= h.oldest) { return }
					if held && !testing.expectf(t, mem.compare(got, refs[b % SNAP_RING]) == 0, "churn %d tick %d: base %d rebuilt wrong", row.churn, ct, b) { return }
				}
			}
			if pkt, _ := server_encode(&w.s, &p); pkt != nil {
				if !testing.expect_value(t, client_apply(&c, pkt), Refusal.None) { return }
				if !testing.expectf(t, mem.compare(c.hist[0].cur, h.cur) == 0, "churn %d tick %d: client block differs", row.churn, ct) { return }
			}
			if tick % ACK_EVERY == 0 { testing.expect(t, server_ack(&w.s, &p, client_ack(&c))) }
		}
		st := w.s.stats
		testing.expectf(t, (st.too_old > 0) == row.too_old, "churn %d cap %v: %d too old, %d fulls", row.churn, row.cap, st.too_old, st.fulls)
		testing.expect_value(t, st.fulls, 1 + st.too_old)
		testing.expect_value(t, errors, 0)
	}
}

// A cap under a kind's block is refused, logged.
@(test)
history_cap_refused :: proc(t: ^testing.T) {
	codec, ok := test_codec()
	if !testing.expect(t, ok) { return }
	ships := make(#soa[]Test_Ship, 1024)
	units := make(#soa[]Test_Unit, 8)
	defer { delete(ships); delete(units) }
	s: Server
	errors = 0
	testing.expect(t, !server_init(&s, &codec, {1024, 8}, {&ships, &units}, context.allocator, count_errors, true, 4096))
	testing.expect_value(t, errors, 1)
	errors = 0
	testing.expect(t, !server_init(&s, &codec, {1024, 8}, {&ships, &units}, context.allocator, count_errors, true, -1))
	testing.expect_value(t, errors, 1)
}
