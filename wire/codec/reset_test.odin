package codec

import "core:math"
import "core:math/rand"
import "core:testing"
import "../transport"

// A client that keeps its state over a reconnect: client_reset, input_client_reset, clock_reset
// (predict_reset is in predict_test.odin).

@(private = "file")
RN :: 40

@(private = "file")
World :: struct {
	cd:             Codec,
	ships, got_s:   #soa[]Test_Ship,
	units, got_u:   #soa[]Test_Unit,
	new_s:          #soa[]Test_Ship,
	new_u:          #soa[]Test_Unit,
	s:              Server,
	p:              Peer,
	c:              Client,
	new_c:          Client, // a client made for this server run, given the same packets
	acks:           [4]Ack, // the acks on their way: a base is some ticks behind the newest
	gen:            rand.Generator,
	rs:             rand.Default_Random_State,
}

@(private = "file")
world_init :: proc(t: ^testing.T, w: ^World) {
	w.cd, _ = test_codec()
	w.ships, w.got_s = make(#soa[]Test_Ship, 8), make(#soa[]Test_Ship, 8)
	w.units, w.got_u = make(#soa[]Test_Unit, RN), make(#soa[]Test_Unit, RN)
	w.new_s, w.new_u = make(#soa[]Test_Ship, 8), make(#soa[]Test_Unit, RN)
	w.rs = rand.create(5)
	w.gen = rand.default_random_generator(&w.rs)
	testing.expect(t, client_init(&w.c, &w.cd, {8, RN}, {&w.got_s, &w.got_u}, context.allocator, nil))
}

@(private = "file")
world_destroy :: proc(w: ^World) {
	client_destroy(&w.c)
	delete(w.ships); delete(w.got_s); delete(w.units); delete(w.got_u); delete(w.new_s); delete(w.new_u)
}

// A new server run whose ticks start at 1, with units ids 0 to n - 1.
@(private = "file")
server_start :: proc(t: ^testing.T, w: ^World, n: int) {
	w.acks = {}
	testing.expect(t, server_init(&w.s, &w.cd, {8, RN}, {&w.ships, &w.units}, context.allocator, nil))
	testing.expect(t, peer_init(&w.s, &w.p))
	testing.expect(t, client_init(&w.new_c, &w.cd, {8, RN}, {&w.new_s, &w.new_u}, context.allocator, nil))
	for _ in 0 ..< n {
		id, ok := server_spawn(&w.s, 1)
		testing.expect(t, ok)
		w.units[id] = {hp = rand.float32(w.gen) * 900, alive = true}
	}
}

@(private = "file")
server_stop :: proc(w: ^World) {
	peer_destroy(&w.s, &w.p)
	server_destroy(&w.s)
	client_destroy(&w.new_c)
}

// One server tick, sparse changes; both clients take the packet, unless it is a delta and lost.
// True when it applied; it must do the same to both.
@(private = "file")
world_tick :: proc(t: ^testing.T, w: ^World, lost := false) -> bool {
	for _ in 0 ..< 3 {
		id := rand.uint32(w.gen) % RN
		if id_has(server_live(w), id) { w.units[id].hp = rand.float32(w.gen) * 900 }
	}
	testing.expect(t, server_capture(&w.s))
	pkt, full := server_encode(&w.s, &w.p)
	ok := false
	if pkt != nil && (full || !lost) {
		how := client_apply(&w.c, pkt)
		testing.expect_value(t, how, client_apply(&w.new_c, pkt))
		ok = how == .None
	}
	server_ack(&w.s, &w.p, w.acks[0])
	copy(w.acks[:], w.acks[1:])
	w.acks[len(w.acks) - 1] = client_ack(&w.c)
	return ok
}

@(private = "file")
server_live :: proc(w: ^World) -> []u64 {
	have := server_present(&w.s, 1)
	@(static, rodata) all := [1]u64{0}
	return have if have != nil else all[:]
}

@(private = "file")
count :: proc(m: []u64) -> (n: int) {
	for w in m { for b := w; b != 0; b &= b - 1 { n += 1 } }
	return
}

// Is the client's state that of the client made for this server run, by presence, every present
// unit and the ack?
@(private = "file")
world_same :: proc(w: ^World) -> bool {
	a, b := client_present(&w.new_c, 1), client_present(&w.c, 1)
	for wi in 0 ..< len(a) { if a[wi] != b[wi] { return false } }
	for id in u32(0) ..< RN { if id_has(a, id) && w.got_u[id] != w.new_u[id] { return false } }
	return client_ack(&w.c) == client_ack(&w.new_c)
}

// Is it also the server's? Without loss, after every tick.
@(private = "file")
world_exact :: proc(w: ^World) -> bool {
	a, b := server_present(&w.s, 1), client_present(&w.c, 1)
	for wi in 0 ..< len(a) { if a[wi] != b[wi] { return false } }
	for id in u32(0) ..< RN { if id_has(a, id) && math.abs(w.units[id].hp - w.got_u[id].hp) > 0.11 { return false } }
	return true
}

// A client that played n1 ticks on one server run meets the next, whose ticks count from 1 again:
// it applies its first full, and from there every packet does to it what it does to a client
// made for the new run, over loss and bases some ticks back, while the new ticks count over the
// old ones. The
// ids of both runs overlap: those of the old one are all despawned, those of the new all spawned.
@(test)
reset_new_server :: proc(t: ^testing.T) {
	for n1 in ([?]int{1, 10, 40, 60, 61, 62, 63, 64, 65, 66, 600, 3600}) {
		w: World
		world_init(t, &w)
		defer world_destroy(&w)
		server_start(t, &w, 20)
		for _ in 0 ..< n1 { world_tick(t, &w) }
		testing.expect(t, world_exact(&w))
		server_stop(&w)

		w.c.slack = 3 // as the old server's last header set it
		client_reset(&w.c)
		testing.expect_value(t, client_ack(&w.c), Ack{})
		testing.expect_value(t, w.c.slack, SLACK_NONE)
		testing.expect_value(t, count(client_present(&w.c, 1)), 20)
		server_start(t, &w, 30)
		defer server_stop(&w)
		first, bad := 0, 0
		for k in 1 ..= 300 {
			if !world_tick(t, &w, lost = k % 3 == 0) {
				if first == 0 { testing.expect_value(t, count(client_present(&w.c, 1)), 20) }
				continue
			}
			if first == 0 {
				first = k
				ev := w.c.events[1]
				testing.expect_value(t, len(ev.despawned), 20)
				testing.expect_value(t, len(ev.spawned), 30)
				for id, i in ev.despawned { testing.expect_value(t, id, u32(i)) }
				for id, i in ev.spawned { testing.expect_value(t, id, u32(i)) }
			}
			bad += int(!world_same(&w))
		}
		for _ in 0 ..< 100 { world_tick(t, &w) }
		testing.expect(t, world_exact(&w))
		testing.expectf(t, first == 1 && bad == 0, "%d ticks before: first applied %d, %d applied but wrong", n1, first, bad)
		testing.expect_value(t, w.c.stats.stale, 0)
		testing.expect_value(t, w.c.stats.malformed, 0)
	}
}

// The same server, still running: its ticks count on, the new connection's first full replaces
// the state, and the deltas go on from it.
@(test)
reset_same_server :: proc(t: ^testing.T) {
	w: World
	world_init(t, &w)
	defer world_destroy(&w)
	server_start(t, &w, 20)
	defer server_stop(&w)
	for _ in 0 ..< 100 { world_tick(t, &w) }
	peer_destroy(&w.s, &w.p)
	for _ in 0 ..< 5 { server_capture(&w.s) }
	testing.expect(t, peer_init(&w.s, &w.p))
	w.acks = {}
	client_reset(&w.c)
	client_reset(&w.new_c)
	testing.expect(t, world_tick(t, &w))
	testing.expect_value(t, len(w.c.events[1].despawned), 20)
	testing.expect_value(t, len(w.c.events[1].spawned), 20)
	applied := 0 // none while the full's ack is on its way
	for k in 0 ..< 200 {
		if !world_tick(t, &w) { continue }
		applied += 1
		testing.expectf(t, world_exact(&w), "tick %d after: not the server's state", k)
	}
	testing.expectf(t, applied >= 200 - len(w.acks), "%d of 200 applied", applied)
}

// In the gap: a delta of the old server and a full that ends early are refused and change nothing,
// and a second reset before any full keeps the state of the first, which the full then despawns.
@(test)
reset_twice :: proc(t: ^testing.T) {
	w: World
	world_init(t, &w)
	defer world_destroy(&w)
	server_start(t, &w, 20)
	for _ in 0 ..< 10 { world_tick(t, &w) }
	server_capture(&w.s)
	pkt, full := server_encode(&w.s, &w.p)
	testing.expect(t, pkt != nil && !full)
	client_reset(&w.c)
	testing.expect_value(t, client_apply(&w.c, pkt), Refusal.No_Baseline)
	server_stop(&w)
	was: [RN]f32
	for &h, i in was { h = w.got_u[i].hp }

	server_start(t, &w, 30)
	server_capture(&w.s)
	pkt, full = server_encode(&w.s, &w.p)
	testing.expect(t, full)
	testing.expect_value(t, client_apply(&w.c, pkt[:len(pkt) - 4]), Refusal.Malformed)
	server_stop(&w)
	client_reset(&w.c)
	testing.expect_value(t, client_ack(&w.c), Ack{})
	testing.expect_value(t, count(client_present(&w.c, 1)), 20)
	for h, i in was { testing.expect_value(t, w.got_u[i].hp, h) }

	server_start(t, &w, 5)
	defer server_stop(&w)
	testing.expect(t, world_tick(t, &w))
	testing.expect(t, world_same(&w) && world_exact(&w))
	testing.expect_value(t, len(w.c.events[1].despawned), 20)
	testing.expect_value(t, len(w.c.events[1].spawned), 5)
	// A full on the same connection is a diff again: the reset is over.
	peer_destroy(&w.s, &w.p)
	w.acks = {}
	testing.expect(t, peer_init(&w.s, &w.p))
	testing.expect(t, world_tick(t, &w))
	testing.expect_value(t, len(w.c.events[1].despawned) + len(w.c.events[1].spawned), 0)
}

// A delta on a tick the client lost, which the old server had too: the old server's snapshot of
// that tick is no base for it. A server that counts only the client's acks never sends one.
@(test)
reset_lost_base :: proc(t: ^testing.T) {
	w: World
	world_init(t, &w)
	defer world_destroy(&w)
	server_start(t, &w, 20)
	for _ in 0 ..< 12 { world_tick(t, &w) }
	testing.expect_value(t, w.c.newest, 12)
	server_stop(&w)
	client_reset(&w.c)

	server_start(t, &w, 20)
	defer server_stop(&w)
	for _ in 0 ..< 9 { world_tick(t, &w) }
	testing.expect_value(t, w.c.newest, 9)
	testing.expect(t, !world_tick(t, &w, lost = true))
	server_ack(&w.s, &w.p, {newest = 10})
	testing.expect(t, server_capture(&w.s))
	pkt, full := server_encode(&w.s, &w.p)
	testing.expect(t, pkt != nil && !full)
	testing.expect_value(t, client_apply(&w.new_c, pkt), Refusal.No_Baseline)
	testing.expect_value(t, client_apply(&w.c, pkt), Refusal.No_Baseline)
}

// Before anything applied a reset changes nothing: the first full only spawns.
@(test)
reset_unused :: proc(t: ^testing.T) {
	w: World
	world_init(t, &w)
	defer world_destroy(&w)
	client_reset(&w.c)
	testing.expect(t, client_present(&w.c, 1) == nil)
	server_start(t, &w, 20)
	defer server_stop(&w)
	testing.expect(t, world_tick(t, &w))
	testing.expect_value(t, len(w.c.events[1].despawned), 0)
	testing.expect_value(t, len(w.c.events[1].spawned), 20)
}

@(private = "file", thread_local)
rerrors: int

@(private = "file")
rcount :: proc(level: transport.Log_Level, msg: string) { rerrors += int(level != .Info) }

// The clock and the inputs over a restart: with both reset the new server gets the input of as
// many ticks as from a client that has just started, and no capture is refused.
@(test)
reset_clock_input :: proc(t: ^testing.T) {
	c, _ := test_codec()
	run :: proc(t: ^testing.T, c: ^Codec, old: u32) -> (fresh: int) {
		move: Test_Move
		aim: Test_Aim
		ic: Input_Client
		testing.expect(t, input_client_init(&ic, c, context.allocator, rcount))
		defer input_client_destroy(&ic)
		cl: Clock
		testing.expect(t, clock_init(&cl, 60))
		seen: Client
		now_ns: i64
		for ticks, side in ([2]u32{old, 1200}) {
			sv: Input_Server
			testing.expect(t, input_server_init(&sv, c, context.allocator))
			defer input_server_destroy(&sv)
			client_reset(&seen)
			input_client_reset(&ic)
			clock_reset(&cl)
			testing.expect_value(t, client_clock(&cl, &seen, now_ns), 0)
			for now in 1 ..= ticks {
				now_ns += cl.period
				seen.newest, seen.slack = now, input_slack(&sv, now)
				n := client_clock(&cl, &seen, now_ns)
				for k in 0 ..< n { testing.expect(t, input_client_capture(&ic, cl.tick - u32(n - 1 - k), {&move, &aim})) }
				if n > 0 { input_server_take(&sv, input_client_encode(&ic, {}), now) }
				fresh += int(inputs_for(&sv, now + 1, {&move, &aim}) && side == 1)
			}
		}
		return
	}
	rerrors = 0
	want := run(t, &c, 0)
	testing.expectf(t, want > 1190, "a new client: %d of 1200", want)
	for old in ([?]u32{60, 600, 3600, 36000}) {
		testing.expect_value(t, run(t, &c, old), want)
	}
	testing.expect_value(t, rerrors, 0)
}

// After the reset an Input_Client sends what a new one does: nothing captured yet, then tick 1
// with no copies of ticks before it.
@(test)
reset_input_bytes :: proc(t: ^testing.T) {
	c, _ := test_codec()
	ics: [2]Input_Client
	for &ic in ics { testing.expect(t, input_client_init(&ic, &c, context.allocator, nil)) }
	defer for &ic in ics { input_client_destroy(&ic) }
	move: Test_Move
	aim: Test_Aim
	for tick in u32(1) ..= 9 {
		move.stick.x = f32(tick) * 0.1
		testing.expect(t, input_client_capture(&ics[0], tick, {&move, &aim}))
	}
	input_client_reset(&ics[0])
	for tick in u32(0) ..= 5 {
		move.stick.x = 0.5 - f32(tick) * 0.1
		if tick > 0 { for &ic in ics { testing.expect(t, input_client_capture(&ic, tick, {&move, &aim})) } }
		a, b := input_client_encode(&ics[0], {}), input_client_encode(&ics[1], {})
		testing.expectf(t, string(a) == string(b), "tick %d: %v, a new client %v", tick, a, b)
	}
}
