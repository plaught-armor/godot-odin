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
