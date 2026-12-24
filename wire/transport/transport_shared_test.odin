#+build linux
package transport

import "core:testing"

// A .Shared transport sends from its parent's socket, while the parent holds a batch it has not sent
// yet: both arrive whole, from one address. More than the parent's own slots goes in several sends.
@(test)
test_shared_send :: proc(t: ^testing.T) {
	parent, child, peer: Transport
	lo := addr4(127, 0, 0, 1, 0)
	testing.expect(t, open(&parent, {backend = .Udp, bind = lo, tx_slots = 4}, context.allocator))
	defer close(&parent)
	testing.expect(t, open(&peer, {backend = .Udp, bind = lo}, context.allocator))
	defer close(&peer)
	testing.expect(t, open(&child, {backend = .Shared, parent = &parent, tx_slots = 10}, context.allocator))
	defer close(&child)
	held := tx_begin(&parent, 4)
	for &d, i in held { fill(&d, 100, i, local(&peer)) }
	mine := tx_begin(&child, 10)
	testing.expect_value(t, len(mine), 10)
	for &d, i in mine { fill(&d, 200, 10 + i, local(&peer)) }
	testing.expect_value(t, send_batch(&child, 10, 0), 10)
	testing.expect_value(t, send_batch(&parent, 4, 0), 4)
	got := 0
	for _ in 0 ..< 100 {
		rx := recv_batch(&peer, 0)
		if peer.rx_raw == 0 { break }
		for d in rx {
			want := 200 if got < 10 else 100
			seq := 10 + got if got < 10 else got - 10
			testing.expectf(t, same(d, want, seq), "datagram %d", got)
			testing.expect_value(t, d.addr, local(&parent))
			got += 1
		}
		recv_done(&peer)
	}
	testing.expect_value(t, got, 14)
	testing.expect_value(t, child.stats.tx_datagrams, 10)
	testing.expect_value(t, child.stats.tx_bytes, 2000)
	testing.expect_value(t, len(recv_batch(&child, 0)), 0)
	testing.expect_value(t, child.rx_raw, 0)
	recv_done(&child)
}

// The parent's conditioner takes a .Shared transport's datagrams too: on a Ring that loses all, none
// arrive.
@(test)
test_shared_conditioner :: proc(t: ^testing.T) {
	link: Ring_Link
	testing.expect(t, ring_link_init(&link, 16, MTU_DEFAULT, context.allocator))
	defer ring_link_destroy(&link, context.allocator)
	parent, child, peer: Transport
	for lost in ([?]bool{false, true}) {
		cond := Conditioner_Config{enabled = lost, loss_permille = 1000}
		testing.expect(t, open(&parent, {backend = .Ring, link = &link, side = 0, cond = cond}, context.allocator))
		testing.expect(t, open(&peer, {backend = .Ring, link = &link, side = 1}, context.allocator))
		testing.expect(t, open(&child, {backend = .Shared, parent = &parent}, context.allocator))
		for &d, i in tx_begin(&child, 3) { fill(&d, 50, i, {}) }
		send_batch(&child, 3, 0)
		rx := recv_batch(&peer, 0)
		testing.expect_value(t, len(rx), 0 if lost else 3)
		for d, i in rx { testing.expect(t, same(d, 50, i)) }
		recv_done(&peer)
		close(&child); close(&peer); close(&parent)
	}
}

@(test)
test_shared_open_refused :: proc(t: ^testing.T) {
	@(static) logged: int
	logged = 0
	count :: proc(level: Log_Level, msg: string) { if level == .Error { logged += 1 } }
	parent, child, other, none: Transport
	testing.expect(t, open(&parent, {backend = .Udp, bind = addr4(127, 0, 0, 1, 0)}, context.allocator))
	defer close(&parent)
	testing.expect(t, open(&other, {backend = .Shared, parent = &parent}, context.allocator))
	defer close(&other)
	bad := [?]Config{
		{parent = nil},
		{parent = &other},
		{parent = &none},
		{parent = &parent, mtu = MTU_MAX},
		{parent = &parent, cond = {enabled = true}},
	}
	for c, i in bad {
		c := c
		c.backend, c.log = .Shared, count
		testing.expectf(t, !open(&child, c, context.allocator), "config %d opened", i)
		testing.expect_value(t, logged, i + 1)
	}
}
