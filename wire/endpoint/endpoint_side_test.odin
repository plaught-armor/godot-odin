#+build linux
package endpoint

import "core:testing"
import "../crypto"
import "../transport"

// A game client and a second endpoint on the client's socket, each connected to its own server.
@(private)
Side_Net :: struct {
	game_server, game, meet_server, meet: Endpoint, // meet is .Shared, on game's socket
	r_game_server, r_game, r_meet_server, r_meet: Rec,
	now: i64,
	punches: int, // Punch packets game's Side got
	close_meet_on: Maybe(Event_Kind), // meet closes itself in this event's callback
}

@(private)
side_packet :: proc(user: rawptr, d: ^transport.Datagram) {
	n := (^Side_Net)(user)
	if d.addr != n.game.side.addr {
		n.punches += 1
		return
	}
	feed(&n.meet, d, n.now)
}

@(private)
side_open :: proc(n: ^Side_Net) -> bool {
	n.now = 1_000_000_000
	lo := transport.addr4(127, 0, 0, 1, 0)
	backend := transport.Backend.Udp if TEST_BACKEND == .Ring else TEST_BACKEND
	k1, ok1 := crypto.keypair_generate()
	k2, ok2 := crypto.keypair_generate()
	if !ok1 || !ok2 { return false }
	sock := transport.Config{backend = backend, bind = lo, log = test_log}
	open(&n.game_server, {role = .Server, keypair = k1, channels = CHANS[:], transport = sock, on_event = record, user = &n.r_game_server}, context.allocator) or_return
	open(&n.meet_server, {role = .Server, keypair = k2, channels = CHANS[:], transport = sock, on_event = record, user = &n.r_meet_server}, context.allocator) or_return
	open(&n.game, {role = .Client, server_public = k1.public, channels = CHANS[:], transport = sock, on_event = record, user = &n.r_game}, context.allocator) or_return
	on_meet :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
		m := (^Side_Net)(user)
		record(&m.r_meet, e, ev)
		if m.close_meet_on == ev.kind { close(e, m.now) }
	}
	shared := transport.Config{backend = .Shared, parent = &n.game.t, log = test_log}
	open(&n.meet, {role = .Client, server_public = k2.public, channels = CHANS[:], transport = shared, on_event = on_meet, user = n}, context.allocator) or_return
	n.game.side = {transport.local(&n.meet_server.t), side_packet, n}
	return true
}

@(private)
side_close :: proc(n: ^Side_Net) {
	if len(n.meet.conns) > 0 { close(&n.meet, n.now) }
	close(&n.game, n.now)
	close(&n.game_server, n.now)
	close(&n.meet_server, n.now)
	for r in ([?]^Rec{&n.r_game_server, &n.r_game, &n.r_meet_server, &n.r_meet}) { rec_free(r) }
	logs_reset()
}

@(private)
side_step :: proc(n: ^Side_Net, times: int) {
	for _ in 0 ..< times {
		n.now += 1_000_000
		poll(&n.game, n.now)
		if len(n.meet.conns) > 0 { poll(&n.meet, n.now) }
		poll(&n.game_server, n.now)
		poll(&n.meet_server, n.now)
	}
}

// Both connect from one socket, one after the other or at once, and each gets only its own messages.
// Both servers see the same client address, which is what a meet server is for.
@(test)
test_side_two_connections :: proc(t: ^testing.T) {
	n := new(Side_Net)
	defer free(n)
	if !testing.expect(t, side_open(n)) { return }
	defer side_close(n)
	testing.expect(t, connect(&n.meet, transport.local(&n.meet_server.t), nil, n.now))
	testing.expect(t, connect(&n.game, transport.local(&n.game_server.t), nil, n.now))
	side_step(n, 20)
	testing.expect_value(t, conn_count(&n.meet_server), 1)
	testing.expect_value(t, conn_count(&n.game_server), 1)
	to_meet, ok1 := server(&n.meet)
	to_game, ok2 := server(&n.game)
	if !testing.expect(t, ok1 && ok2) { return }
	testing.expect_value(t, n.meet_server.conns[0].addr, n.game_server.conns[0].addr)
	// Who is at an address: only a confirmed connection, by the address its packets come from.
	at, none := n.game_server.conns[0].addr, transport.addr4(127, 0, 0, 1, 9)
	h, found := conn_at(&n.game_server, at)
	testing.expect(t, found && h == handle_of(&n.game_server, 0))
	h, found = conn_at(&n.game, transport.local(&n.game_server.t))
	testing.expect(t, found && h == to_game)
	for e in ([?]^Endpoint{&n.game, &n.game_server}) { _, found = conn_at(e, none); testing.expect(t, !found) }
	buf: [3000]u8
	for i in 0 ..< 20 {
		testing.expect_value(t, send(&n.meet, to_meet, 0, pattern(buf[:], i, 3000), n.now), Send_Result.Ok)
		testing.expect_value(t, send(&n.game, to_game, 0, pattern(buf[:], 100 + i, 2000), n.now), Send_Result.Ok)
		testing.expect_value(t, send(&n.meet_server, handle_of(&n.meet_server, 0), 0, pattern(buf[:], 200 + i, 2500), n.now), Send_Result.Ok)
		side_step(n, 3)
	}
	side_step(n, 20)
	Want :: struct { r: ^Rec, base, size: int }
	for w in ([?]Want{{&n.r_meet_server, 0, 3000}, {&n.r_game_server, 100, 2000}, {&n.r_meet, 200, 2500}}) {
		if !testing.expect_value(t, rec_count(w.r, .Message), 20) { continue }
		for m, k in w.r.msgs { testing.expect(t, len(m.data) == w.size && is_pattern(m.data, w.base + k)) }
	}
	testing.expect_value(t, rec_count(&n.r_game, .Message), 0)
	testing.expect_value(t, n.game.stats.unknown_conn + n.game.stats.wrong_addr + n.game.stats.bad_type, 0)
}

// A second endpoint that closes in its own callback, fed inside the first one's poll, stops there, and
// the first goes on. Later datagrams for it do nothing.
@(test)
test_side_close_in_callback :: proc(t: ^testing.T) {
	n := new(Side_Net)
	defer free(n)
	if !testing.expect(t, side_open(n)) { return }
	defer side_close(n)
	n.close_meet_on = .Message
	testing.expect(t, connect(&n.meet, transport.local(&n.meet_server.t), nil, n.now))
	testing.expect(t, connect(&n.game, transport.local(&n.game_server.t), nil, n.now))
	side_step(n, 20)
	buf: [100]u8
	for i in 0 ..< 3 { send(&n.meet_server, handle_of(&n.meet_server, 0), 0, pattern(buf[:], i, 100), n.now) }
	side_step(n, 5)
	testing.expect_value(t, len(n.meet.conns), 0)
	testing.expect_value(t, rec_count(&n.r_meet, .Message), 1)
	testing.expect_value(t, rec_count(&n.r_meet_server, .Disconnected), 1)
	testing.expect_value(t, conn_count(&n.game_server), 1)
}

// A Punch reaches the Side from any address, and an endpoint without one counts it as a bad type.
@(test)
test_side_punch :: proc(t: ^testing.T) {
	n := new(Side_Net)
	defer free(n)
	if !testing.expect(t, side_open(n)) { return }
	defer side_close(n)
	punch := [16]u8{0 = WIRE_VERSION, 1 = u8(Packet_Type.Punch)}
	send_raw(&n.game_server, transport.local(&n.game.t), {}, punch[:], n.now)
	send_raw(&n.game, transport.local(&n.game_server.t), {}, punch[:], n.now)
	send_raw(&n.game_server, transport.local(&n.game.t), {}, punch[:11], n.now) // too short for any packet
	side_step(n, 3)
	testing.expect_value(t, n.punches, 1)
	testing.expect_value(t, n.game.stats.short, 1)
	testing.expect_value(t, n.game_server.stats.bad_type, 1)
}
