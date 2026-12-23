package codec

import "core:mem"
import "core:testing"
import "../transport"

// Fails allocation number `at` (from 1), and counts what is live; grow: the one that failed was a
// growth in place, not a new block.
@(private = "file")
Oom :: struct { track: mem.Tracking_Allocator, n, at: int, grow: bool }

@(private = "file")
oom_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	o := (^Oom)(data)
	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed:
		if size > 0 {
			o.n += 1
			if o.n == o.at {
				o.grow = old != nil
				return nil, .Out_Of_Memory
			}
		}
	}
	return mem.tracking_allocator_proc(&o.track, mode, size, alignment, old, old_size, loc)
}

@(private = "file")
oom_init :: proc(o: ^Oom, at: int) -> mem.Allocator {
	o^ = {at = at}
	mem.tracking_allocator_init(&o.track, context.allocator)
	o.track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	return {oom_proc, o}
}

// Everything given back, and nothing freed twice.
@(private = "file")
oom_done :: proc(t: ^testing.T, o: ^Oom, what: string) {
	testing.expectf(t, len(o.track.allocation_map) == 0, "%s without allocation %d: %d leaks", what, o.at, len(o.track.allocation_map))
	testing.expectf(t, len(o.track.bad_free_array) == 0, "%s without allocation %d: %d bad frees", what, o.at, len(o.track.bad_free_array))
	mem.tracking_allocator_destroy(&o.track)
}

@(private = "file")
quiet :: proc(level: transport.Log_Level, msg: string) {}

// Every allocation of a server, a peer and a worker fails in turn: the init says so, and the
// destroys free the rest.
@(test)
test_init_out_of_memory :: proc(t: ^testing.T) {
	c, _ := test_codec()
	ships := make(#soa[]Test_Ship, 70)
	units := make(#soa[]Test_Unit, 130)
	defer { delete(ships); delete(units) }
	at := 1
	for ; at < 200; at += 1 {
		o: Oom
		a := oom_init(&o, at)
		s := new(Server)
		wk := new(Worker)
		p := new(Peer)
		defer { free(s); free(wk); free(p) }
		ok := server_init(s, &c, {70, 130}, {&ships, &units}, a, quiet)
		if ok {
			ok = peer_init(s, p)
			if ok {
				ok = worker_init(s, wk)
				worker_destroy(wk)
				peer_destroy(s, p)
			}
			server_destroy(s)
		}
		hit := o.n >= at
		testing.expectf(t, ok != hit, "allocation %d: hit %v, ok %v", at, hit, ok)
		oom_done(t, &o, "init")
		if !hit { break }
	}
	testing.expect(t, at > 30 && at < 200)
}

// How many of peers track each id, against the server's hold counts.
@(private = "file")
holds_match :: proc(s: ^Server, peers: []^Peer) -> bool {
	for want, k in s.view.holds {
		n := make([]u16, len(want), context.temp_allocator)
		for p in peers {
			pk := &p.kinds[k]
			if !pk.dense { for id in pk.ids[:pk.n] { n[id] += 1 }; continue }
			for id in 0 ..< len(want) { n[id] += u16((pk.h[id >> 6] | pk.p[id >> 6]) >> uint(id & 63) & 1) }
		}
		for h, id in want { if n[id] != h { return false } }
	}
	return true
}

// One allocation of a range's steps fails, whichever it is: a packet buffer or the log of hold
// changes. The step says so, and the hold counts stay those of what the clients track, then and
// after every id despawned.
@(test)
test_step_out_of_memory :: proc(t: ^testing.T) {
	c, _ := test_codec()
	ships := make(#soa[]Test_Ship, 300)
	units := make(#soa[]Test_Unit, 1000)
	gs := make(#soa[]Test_Ship, 300)
	gu := make(#soa[]Test_Unit, 1000)
	defer { delete(ships); delete(units); delete(gs); delete(gu) }
	for &sh in ships { sh.rot = 1 }
	logs := 0
	at := 1
	for ; at < 60; at += 1 {
		o: Oom
		a := oom_init(&o, 0)
		s := new(Server); cl := new(Client); wk := new(Worker)
		ps := make([]Peer, 8)
		defer { free(s); free(cl); free(wk); delete(ps) }
		testing.expect(t, server_init(s, &c, {300, 1000}, {&ships, &units}, a, quiet))
		testing.expect(t, client_init(cl, &c, {300, 1000}, {&gs, &gu}, a, quiet))
		testing.expect(t, worker_init(s, wk))
		refs: [8]^Peer
		for &p, i in ps { testing.expect(t, peer_init(s, &p)); refs[i] = &p }
		for _ in 0 ..< 280 { server_spawn(s, 0) }
		for _ in 0 ..< 900 { server_spawn(s, 1) }
		acks: [8]Ack
		failed := false
		o.n, o.at = 0, at
		for tick in 0 ..< 40 {
			if tick == 20 {
				for id in 0 ..< u32(280) { server_despawn(s, 0, id) }
				for id in 0 ..< u32(900) { server_despawn(s, 1, id) }
			}
			server_capture(s)
			was := o.n
			ok := server_step_range(s, refs[:], acks[:], wk)
			hit := was < at && o.n >= at
			testing.expectf(t, ok != hit, "allocation %d, tick %d: hit %v, ok %v", at, tick, hit, ok)
			if hit {
				failed = true
				logs += int(o.grow) // only the log grows; a packet buffer is made anew
			}
			worker_replay(s, wk)
			if !testing.expectf(t, holds_match(s, refs[:]), "allocation %d, tick %d: the hold counts are off", at, tick) { break }
			if ok {
				if ps[0].pkt != nil { client_apply(cl, ps[0].pkt) }
				for &k in acks { k = client_ack(cl) }
			}
		}
		testing.expect_value(t, held_despawned(s, 0) + held_despawned(s, 1), 0)
		for &p in ps { peer_destroy(s, &p) }
		worker_destroy(wk)
		client_destroy(cl)
		server_destroy(s)
		oom_done(t, &o, "step")
		if !failed { break }
	}
	testing.expect(t, at > 8 && at < 60 && logs > 0)
}
