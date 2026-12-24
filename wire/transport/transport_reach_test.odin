#+build linux
package transport

import "core:testing"

@(private = "file", thread_local)
errors: int
@(private = "file")
log :: proc(level: Log_Level, msg: string) { errors += int(level == .Error) }

@(test)
test_unmapped :: proc(t: ^testing.T) {
	mapped := Addr{ip = {10 = 0xff, 11 = 0xff, 12 = 10, 13 = 1, 14 = 2, 15 = 3}, port = 77, v6 = true}
	testing.expect_value(t, unmapped(mapped), addr4(10, 1, 2, 3, 77))
	for i in 0 ..< 12 { // another prefix is another address
		a := mapped
		a.ip[i] ~= 1
		testing.expect_value(t, unmapped(a), a)
	}
	plain := addr4(0, 0, 0, 0, 1)
	plain.ip[10], plain.ip[11] = 0xff, 0xff // not IPv6, whatever is in the rest
	testing.expect_value(t, unmapped(plain), plain)
}

// Which family a socket reaches, quietly with reach and with an error from dial_addr; and the address the
// route leaves from, with the socket's own port.
@(test)
test_reach_and_route :: proc(t: ^testing.T) {
	v4, v6 := addr4(127, 0, 0, 1, 5), Addr{ip = {15 = 1}, port = 5, v6 = true}
	mapped := Addr{ip = {10 = 0xff, 11 = 0xff, 12 = 127, 15 = 1}, port = 5, v6 = true}
	link := Addr{ip = {0 = 0xfe, 1 = 0x80, 15 = 1}, port = 5, v6 = true}
	Case :: struct { bind, to, as: Addr, ok: bool }
	for c in ([?]Case{
		{addr4(127, 0, 0, 1, 0), v4, v4, true}, {addr4(0, 0, 0, 0, 0), v4, v4, true}, {addr4(0, 0, 0, 0, 0), v6, {}, false},
		{{v6 = true}, v4, mapped, true}, {{v6 = true}, v6, v6, true}, {{v6 = true}, link, {}, false}, {{ip = v6.ip, v6 = true}, v4, {}, false},
	}) {
		tr, side: Transport
		errors = 0
		if !testing.expect(t, open(&tr, {backend = .Udp, bind = c.bind, log = log}, context.allocator)) { continue }
		defer close(&tr)
		testing.expect(t, open(&side, {backend = .Shared, parent = &tr, log = log}, context.allocator))
		defer close(&side)
		for x in ([?]^Transport{&tr, &side}) {
			errors = 0
			to, why := reach(x, c.to)
			testing.expect(t, to == c.as && (why == "") == c.ok && errors == 0)
			dialed, ok := dial_addr(x, c.to)
			testing.expect(t, dialed == c.as && ok == c.ok && errors == int(!c.ok))
			if !c.ok { continue }
			from, routed := route_from(x, to)
			want := c.to
			want.port = local(&tr).port
			testing.expect(t, routed && from == want)
		}
	}
}

// A set tells which of its transports has something, and an empty place is passed over.
@(test)
test_wait_set :: proc(t: ^testing.T) {
	a, b: Transport
	cfg := Config{backend = .Udp, bind = addr4(127, 0, 0, 1, 0)}
	if !testing.expect(t, open(&a, cfg, context.allocator)) { return }
	defer close(&a)
	if !testing.expect(t, open(&b, cfg, context.allocator)) { return }
	defer close(&b)
	w: Wait_Set
	if !testing.expect(t, wait_open(&w, 3, context.allocator)) { return }
	defer wait_close(&w, context.allocator)
	wait_put(&w, 0, &a)
	wait_put(&w, 2, &b)
	wait(&w, 1)
	testing.expect(t, !wait_ready(&w, 0) && !wait_ready(&w, 1) && !wait_ready(&w, 2))
	tx := tx_begin(&a, 1)
	tx[0].len, tx[0].addr = 10, local(&b)
	testing.expect_value(t, send_batch(&a, 1, 0), 1)
	wait(&w, 5000)
	testing.expect(t, !wait_ready(&w, 0) && !wait_ready(&w, 1) && wait_ready(&w, 2))
	testing.expect_value(t, len(recv_batch(&b, 0)), 1)
	recv_done(&b)
	wait(&w, 0)
	testing.expect(t, !wait_ready(&w, 2))
}
