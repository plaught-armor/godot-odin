#+build linux
package transport

import "core:slice"
import "core:testing"

@(private)
fill :: proc(d: ^Datagram, n, seq: int, to: Addr) {
	d.len, d.addr = n, to
	for i in 0 ..< n { d.buf[i] = u8(seq * 31 + i) } // wraps: fill pattern
}

@(private)
same :: proc(d: Datagram, n, seq: int) -> bool {
	if d.len != n { return false }
	for i in 0 ..< n { if d.buf[i] != u8(seq * 31 + i) { return false } } // wraps: fill pattern
	return true
}

// Order is checked datagram by datagram: the Ring is FIFO, which the endpoint's 1-byte Plaintext
// short form relies on (endpoint.Header_Form).
@(test)
test_ring_round_trip :: proc(t: ^testing.T) {
	link: Ring_Link
	testing.expect(t, ring_link_init(&link, 16, MTU_DEFAULT, context.allocator))
	defer ring_link_destroy(&link, context.allocator)
	a, b: Transport
	testing.expect(t, open(&a, {backend = .Ring, link = &link, side = 0, tx_slots = 8}, context.allocator))
	testing.expect(t, open(&b, {backend = .Ring, link = &link, side = 1, rx_slots = 8}, context.allocator))
	defer { close(&a); close(&b) }
	seq, got := 0, 0
	for round in 0 ..< 1000 {
		tx := tx_begin(&a, 5)
		testing.expect_value(t, len(tx), 5)
		for &d, i in tx { fill(&d, 100 + (round + i) % 900, seq + i, {}) }
		testing.expect_value(t, send_batch(&a, 5, 0), 5)
		rx := recv_batch(&b, 0)
		testing.expect_value(t, len(rx), 5)
		for d, i in rx {
			if !same(d, 100 + (round + i) % 900, seq + i) { testing.fail_now(t, "ring payload differs") }
			got += 1
		}
		recv_done(&b)
		seq += 5
	}
	testing.expect_value(t, got, 5000)
	testing.expect_value(t, a.stats.tx_dropped, 0)
}

@(test)
test_ring_full :: proc(t: ^testing.T) {
	link: Ring_Link
	testing.expect(t, ring_link_init(&link, 8, 256, context.allocator))
	defer ring_link_destroy(&link, context.allocator)
	a, b: Transport
	testing.expect(t, open(&a, {backend = .Ring, mtu = 256, link = &link, side = 0, tx_slots = 16}, context.allocator))
	testing.expect(t, open(&b, {backend = .Ring, mtu = 256, link = &link, side = 1}, context.allocator))
	defer { close(&a); close(&b) }
	// Eight slots in the direction: a ninth send finds no slot until the receiver hands some back.
	tx := tx_begin(&a, 16)
	testing.expect_value(t, len(tx), 8)
	for &d, i in tx { fill(&d, 10, i, {}) }
	testing.expect_value(t, send_batch(&a, 8, 0), 8)
	testing.expect_value(t, len(tx_begin(&a, 16)), 0)
	testing.expect_value(t, len(recv_batch(&b, 0)), 8)
	recv_done(&b)
	testing.expect_value(t, len(tx_begin(&a, 16)), 8)
}

@(private)
udp_pair :: proc(t: ^testing.T, a, b: ^Transport, gso, gro: bool, ba, bb: Backend, log: Log_Proc = nil, rx_slots := 128) -> bool {
	lo := addr4(127, 0, 0, 1, 0)
	ok1 := open(a, {backend = ba, bind = lo, gso = gso, tx_slots = 128, log = log}, context.allocator)
	ok2 := open(b, {backend = bb, bind = lo, gro = gro, rx_slots = rx_slots, log = log}, context.allocator)
	testing.expect(t, ok1 && ok2)
	return ok1 && ok2
}

// a sends 300 datagrams in 3 batches to b, which checks each in order. a is the sender (ba), b the
// receiver (bb).
@(private)
udp_case :: proc(t: ^testing.T, gso, gro: bool, ba: Backend = .Udp, bb: Backend = .Udp, log: Log_Proc = nil) {
	a, b: Transport
	if !udp_pair(t, &a, &b, gso, gro, ba, bb, log) { return }
	defer { close(&a); close(&b) }
	to := local(&b)
	testing.expect(t, to.port != 0)
	// 3 batches of 100: runs of equal sizes with shorter ends, so GSO groups split as the rule says.
	sizes := [?]int{1200, 1200, 1200, 700, 1200, 1200, 300, 1200, 64, 64}
	seq := 0
	for _ in 0 ..< 3 {
		tx := tx_begin(&a, 100)
		for &d, i in tx { fill(&d, sizes[i % len(sizes)], seq + i, to) }
		testing.expect_value(t, send_batch(&a, 100, 0), 100)
		seq += 100
	}
	got := 0
	for spin := 0; got < 300 && spin < 100000; spin += 1 {
		for d in recv_batch(&b, 0) {
			if !same(d, sizes[got % len(sizes)], got) {
				testing.expectf(t, false, "udp datagram %d: len %d want %d, first %d want %d", got, d.len, sizes[got % len(sizes)], d.buf[0], u8(got * 31))
				return
			}
			got += 1
		}
		recv_done(&b)
	}
	testing.expect_value(t, got, 300)
	testing.expect_value(t, b.stats.rx_truncated, 0)
	if gso { testing.expect(t, a.udp.gso && a.stats.gso_batches > 0) }
	if gro { testing.expect(t, b.udp.gro) }
}

@(test) test_udp_plain :: proc(t: ^testing.T) { udp_case(t, false, false) }
@(test) test_udp_gso_gro :: proc(t: ^testing.T) { udp_case(t, true, true) }

// A batch the caller is still building survives a receive that runs the conditioner's due
// deliveries: those go out from the conditioner's own copies, not the tx buffers, so neither is
// lost and none is sent twice.
@(test)
test_conditioner_keeps_tx :: proc(t: ^testing.T) {
	link: Ring_Link
	ring_link_init(&link, 64, 256, context.allocator)
	defer ring_link_destroy(&link, context.allocator)
	a, b: Transport
	cond := Conditioner_Config{enabled = true, latency_ns = 1_000_000, seed = 1}
	testing.expect(t, open(&a, {backend = .Ring, mtu = 256, link = &link, side = 0, cond = cond}, context.allocator))
	testing.expect(t, open(&b, {backend = .Ring, mtu = 256, link = &link, side = 1}, context.allocator))
	defer { close(&a); close(&b) }
	tx := tx_begin(&a, 4)
	for &d, i in tx { fill(&d, 40, i, {}) }
	testing.expect_value(t, send_batch(&a, 4, 0), 4)
	tx = tx_begin(&a, 4)
	for &d, i in tx { fill(&d, 40, 10 + i, {}) }
	recv_batch(&a, 1_000_000) // the first four fall due and go out
	recv_done(&a)
	testing.expect_value(t, send_batch(&a, 4, 1_000_000), 4)
	rx := recv_batch(&b, 2_000_000)
	recv_batch(&a, 2_000_000)
	recv_done(&a)
	rx = recv_batch(&b, 2_000_000) if len(rx) == 0 else rx
	got: [dynamic]int
	defer delete(got)
	for d in rx {
		for s in ([?]int{0, 1, 2, 3, 10, 11, 12, 13}) { if same(d, 40, s) { append(&got, s) } }
	}
	recv_done(&b)
	rx = recv_batch(&b, 2_000_000)
	for d in rx {
		for s in ([?]int{0, 1, 2, 3, 10, 11, 12, 13}) { if same(d, 40, s) { append(&got, s) } }
	}
	recv_done(&b)
	slice.sort(got[:]) // one due time: any order
	testing.expectf(t, slice.equal(got[:], []int{0, 1, 2, 3, 10, 11, 12, 13}), "got %v", got[:])
}

@(test)
test_conditioner :: proc(t: ^testing.T) {
	run :: proc(t: ^testing.T, seed: u64) -> (delivered: int, early: bool) {
		link: Ring_Link
		ring_link_init(&link, 1024, 256, context.allocator)
		defer ring_link_destroy(&link, context.allocator)
		a, b: Transport
		cond := Conditioner_Config{enabled = true, loss_permille = 200, dup_permille = 50, latency_ns = 5_000_000, jitter_ns = 2_000_000, seed = seed}
		open(&a, {backend = .Ring, mtu = 256, link = &link, side = 0, cond = cond}, context.allocator)
		open(&b, {backend = .Ring, mtu = 256, link = &link, side = 1, rx_slots = 1024}, context.allocator)
		defer { close(&a); close(&b) }
		now: i64 = 0
		for step in 0 ..< 200 {
			tx := tx_begin(&a, 50)
			for &d, i in tx { fill(&d, 32, step * 50 + i, {}) }
			send_batch(&a, 50, now)
			now += 1_000_000
			recv_batch(&a, now) // runs the due deliveries
			if step < 4 && len(recv_batch(&b, now)) > 0 { early = true }
			delivered += len(recv_batch(&b, now))
			recv_done(&b)
		}
		for _ in 0 ..< 10 {
			now += 1_000_000
			recv_batch(&a, now)
			delivered += len(recv_batch(&b, now))
			recv_done(&b)
		}
		return
	}
	d1, early := run(t, 7)
	d2, _ := run(t, 7)
	testing.expect_value(t, d1, d2) // one seed, one run
	testing.expect(t, !early) // nothing arrives before the latency
	// 10000 sent, 20% lost, 5% of the rest doubled: about 8400.
	testing.expect(t, d1 > 8100 && d1 < 8700)
}

// Refused addresses inside a batch cost only their own datagrams. Loopback delivers in order, so the
// others arrive in order; port 0 is refused with EINVAL.
@(test)
test_udp_send_refused :: proc(t: ^testing.T) {
	for sb in ([2]Backend{.Udp, .Uring}) {
		a, b: Transport
		if !udp_pair(t, &a, &b, false, false, sb, .Udp) { return }
		defer { close(&a); close(&b) }
		to := local(&b)
		bad := [?]int{0, 20, 21, 49}
		bytes := 0
		tx := tx_begin(&a, 50)
		for &d, i in tx {
			fill(&d, 100 + i, i, to)
			if slice.contains(bad[:], i) { d.addr.port = 0 } else { bytes += d.len }
		}
		testing.expect_value(t, send_batch(&a, 50, 0), 46)
		testing.expect_value(t, a.stats.tx_datagrams, 46)
		testing.expect_value(t, a.stats.tx_dropped, 4)
		testing.expect_value(t, a.stats.tx_bytes, bytes)
		testing.expect_value(t, refused_drain(t, &b, 100, 1, bad[:]), 46)
	}
}

// The same for GSO runs: a run to a refused address is dropped whole, and a run the kernel answers with EIO
// after it goes out datagram by datagram.
@(test)
test_udp_send_refused_gso :: proc(t: ^testing.T) {
	for eio in ([2]bool{false, true}) {
		a, b: Transport
		if !udp_pair(t, &a, &b, true, false, .Udp, .Udp) { return }
		defer { close(&a); close(&b) }
		to := local(&b)
		bad: [10]int
		for &x, i in bad { x = i }
		if !eio { for &x in bad { x += 10 } } // the middle run of three; with eio the first
		tx := tx_begin(&a, 30)
		for &d, i in tx {
			fill(&d, 200, i, to)
			if slice.contains(bad[:], i) { d.addr.port = 0 }
		}
		if eio { udp_send_fault = {.EIO, 1} }
		testing.expect_value(t, send_batch(&a, 30, 0), 20)
		testing.expect_value(t, a.udp.gso, !eio)
		testing.expect_value(t, a.stats.tx_datagrams, 20)
		testing.expect_value(t, a.stats.tx_dropped, 10)
		testing.expect_value(t, a.stats.tx_bytes, 20 * 200)
		testing.expect_value(t, refused_drain(t, &b, 200, 0, bad[:]), 20)
	}
}

// A GSO run the kernel refuses for another reason, as it does when the datagrams are over the path's
// MTU, goes out one datagram at a time, each from the address it names, and GSO stays on for the
// runs after it.
@(test)
test_udp_gso_run_refused :: proc(t: ^testing.T) {
	a, b: Transport
	ok := open(&a, {backend = .Udp, gso = true}, context.allocator)
	ok = open(&b, {backend = .Udp, bind = addr4(127, 0, 0, 1, 0)}, context.allocator) && ok
	defer { close(&a); close(&b) }
	if !testing.expect(t, ok) || !a.udp.gso { return }
	tx := tx_begin(&a, 30)
	for &d, i in tx {
		fill(&d, 200, i, local(&b))
		if i / 10 == 2 { d.addr.ip[3] = 77 } // the third run goes to nobody
		if i / 10 == 1 { d.addr, d.local = local(&b), {ip = {0 = 127, 3 = 2}} }
	}
	udp_send_fault = {.EINVAL, 1} // the second run
	testing.expect_value(t, send_batch(&a, 30, 0), 30)
	testing.expect_value(t, a.udp.gso, true)
	testing.expect_value(t, a.stats.tx_datagrams, 30)
	testing.expect_value(t, a.stats.tx_dropped, 0)
	testing.expect_value(t, a.stats.tx_bytes, 30 * 200)
	got := 0
	for spin := 0; got < 20 && spin < 100_000; spin += 1 {
		for d in recv_batch(&b, 0) {
			testing.expect(t, same(d, 200, got))
			testing.expect_value(t, d.addr, addr4(127, 0, 0, 1 if got < 10 else 2, local(&a).port))
			got += 1
		}
		recv_done(&b)
	}
	testing.expect_value(t, got, 20)
}

// A side receives up to MTU_MAX bytes whatever its own mtu is; a longer datagram is dropped, and the
// first one logged.
@(test)
test_receive_over_mtu :: proc(t: ^testing.T) {
	@(static) warnings: int
	warn :: proc(level: Log_Level, msg: string) { warnings += int(level == .Warning) }
	for to in ([?]Backend{.Udp, .Uring}) {
		warnings = 0
		a, b: Transport
		lo := addr4(127, 0, 0, 1, 0)
		ok := open(&a, {backend = .Udp, mtu = MTU_MAX, bind = lo}, context.allocator)
		ok = open(&b, {backend = to, bind = lo, log = warn}, context.allocator) && ok
		defer { close(&a); close(&b) }
		if !testing.expect(t, ok) { return }
		long: [MTU_MAX + 1]u8
		tx := tx_begin(&a, 4)
		for i in 0 ..< 2 { tx[i].buf, tx[i].len, tx[i].addr = long[:], len(long), local(&b) }
		fill(&tx[2], MTU_MAX, 2, local(&b))
		fill(&tx[3], MTU_DEFAULT + 1, 3, local(&b))
		testing.expect_value(t, send_batch(&a, 4, 0), 4)
		got := 0
		for spin := 0; got + b.stats.rx_truncated < 4 && spin < 100_000; spin += 1 {
			for d in recv_batch(&b, 0) {
				testing.expect(t, same(d, MTU_MAX if got == 0 else MTU_DEFAULT + 1, 2 + got))
				got += 1
			}
			recv_done(&b)
		}
		testing.expect_value(t, got, 2)
		testing.expect_value(t, b.stats.rx_truncated, 2)
		testing.expect_value(t, warnings, 1)
	}
}

// Receives what a refused-address test sent: datagram i is base + step * i bytes, those in bad never
// arrive, the rest come in order.
@(private = "file")
refused_drain :: proc(t: ^testing.T, b: ^Transport, base, step: int, bad: []int) -> int {
	got, i := 0, 0
	for idle := 0; idle < 2000; {
		rx := recv_batch(b, 0)
		for d in rx {
			for slice.contains(bad, i) { i += 1 }
			testing.expectf(t, same(d, base + step * i, i), "datagram %d differs", i)
			i += 1
			got += 1
		}
		recv_done(b)
		idle = 0 if len(rx) > 0 else idle + 1
	}
	return got
}

// A buffer from port 0 is dropped and counted, whole or cut by GRO; one from any other port is not.
@(test)
test_rx_port0 :: proc(t: ^testing.T) {
	a, b: Transport
	if !udp_pair(t, &a, &b, false, false, .Udp, .Udp) { return }
	defer { close(&a); close(&b) }
	buf: [300]u8
	testing.expect_value(t, rx_split(&b, buf[:], addr4(127, 0, 0, 1, 0), {}, 0, 0), 0)
	testing.expect_value(t, rx_split(&b, buf[:], addr4(127, 0, 0, 1, 0), {}, 100, 0), 0)
	testing.expect_value(t, b.stats.rx_port0, 2)
	testing.expect_value(t, b.stats.rx_datagrams, 0)
	testing.expect_value(t, rx_split(&b, buf[:], addr4(127, 0, 0, 1, 1), {}, 100, 0), 3)
	testing.expect_value(t, b.stats.rx_port0, 2)
}

// Each datagram leaves from the local address it names, also within a batch that GSO could join by
// destination alone, and through the conditioner; the receiver learns where each came to.
@(test)
test_local_address :: proc(t: ^testing.T) {
	for cond in ([?]bool{false, true}) {
		a, b: Transport
		ok := open(&a, {backend = .Udp, gso = true, cond = {enabled = cond}}, context.allocator)
		ok = open(&b, {backend = .Udp, gro = true, report_local = true}, context.allocator) && ok
		defer { close(&a); close(&b) }
		if !testing.expect(t, ok) { return }
		to := addr4(127, 0, 0, 9, local(&b).port)
		tx := tx_begin(&a, 6)
		for &d, i in tx {
			fill(&d, 100, i, to)
			d.local = {ip = {0 = 127, 3 = u8(2 + i / 2)}}
		}
		testing.expect_value(t, send_batch(&a, 6, 0), 6)
		if !cond { testing.expect_value(t, a.stats.gso_batches, 3 if a.udp.gso else 0) }
		got := 0
		for spin := 0; got < 6 && spin < 100_000; spin += 1 {
			for d in recv_batch(&b, 0) {
				i := int(d.buf[0]) / 31
				testing.expect(t, i < 6 && same(d, 100, i))
				testing.expect_value(t, d.addr, addr4(127, 0, 0, u8(2 + i / 2), local(&a).port))
				testing.expect_value(t, d.local, Local{ip = {0 = 127, 3 = 9}})
				got += 1
			}
			recv_done(&b)
		}
		testing.expect_value(t, got, 6)
	}
}
