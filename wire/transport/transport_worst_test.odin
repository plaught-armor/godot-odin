#+build linux
package transport

// Worst cases for the UDP backends, each run on .Udp and .Uring alike: datagrams at the size
// limits, a receiver that stops reading under load, sends the kernel refuses, and a ring fault
// under load. Loads come from a sender thread at full rate, so the kernel's queue really fills.

import "core:fmt"
import "core:sync"
import "core:sys/linux"
import "core:testing"
import "core:thread"
import "core:time"

@(thread_local, private = "file") worst_errors: int

@(private = "file")
worst_log :: proc(level: Log_Level, msg: string) {
	if level != .Error { return }
	worst_errors += 1
	fmt.eprintln("logged:", msg)
}

@(private = "file")
RECEIVERS :: [2]Backend{.Udp, .Uring}

// A datagram carrying its 32-bit seq first, then a pattern of it.
@(private = "file")
put_seq :: proc(d: ^Datagram, n: int, seq: u32, to: Addr) {
	d.len, d.addr = n, to
	for i in 0 ..< min(n, 4) { d.buf[i] = u8(seq >> (8 * uint(i))) }
	for i in 4 ..< n { d.buf[i] = u8(seq * 7 + u32(i)) }
}

// The datagram's seq, and whether its pattern matches it.
@(private = "file")
get_seq :: proc(d: Datagram) -> (seq: u32, ok: bool) {
	if d.len < 4 { return 0, false }
	for i in 0 ..< 4 { seq |= u32(d.buf[i]) << (8 * uint(i)) }
	for i in 4 ..< d.len { if d.buf[i] != u8(seq * 7 + u32(i)) { return seq, false } }
	return seq, true
}

// A thread sending datagrams of size bytes to `to` in batches of 32 until stop, seqs from 0.
@(private = "file")
Blaster :: struct {
	tr:   Transport,
	to:   Addr,
	size: int,
	stop: bool, // atomic
	sent: int, // datagrams send_batch took; read after join
	th:   ^thread.Thread,
}

@(private = "file")
blast_start :: proc(t: ^testing.T, b: ^Blaster, to: Addr, size: int) -> bool {
	b^ = {to = to, size = size}
	if !open(&b.tr, {backend = .Udp, bind = addr4(127, 0, 0, 1, 0), tx_slots = 32}, context.allocator) {
		testing.expect(t, false, "blaster open")
		return false
	}
	b.th = thread.create_and_start_with_poly_data(b, proc(b: ^Blaster) {
		seq: u32
		for !sync.atomic_load(&b.stop) {
			tx := tx_begin(&b.tr, 32)
			for &d, i in tx { put_seq(&d, b.size, seq + u32(i), b.to) }
			k := send_batch(&b.tr, len(tx), 0)
			seq += u32(k)
			b.sent += k
		}
	})
	return true
}

// Stops the thread; true sends no more after this returns.
@(private = "file")
blast_stop :: proc(b: ^Blaster) {
	sync.atomic_store(&b.stop, true)
	thread.join(b.th)
	thread.destroy(b.th)
	close(&b.tr)
}

// Checks one received datagram against the stream: its pattern, and a seq past the last one
// (loopback keeps one sender's order; a gap is a kernel drop).
@(private = "file")
Stream :: struct {
	got:  int,
	next: u32,
	bad:  int,
}

@(private = "file")
take :: proc(s: ^Stream, d: Datagram) {
	seq, ok := get_seq(d)
	if !ok || seq < s.next { s.bad += 1 }
	s.next = seq + 1
	s.got += 1
}

// Receives for dur, or until idle empty polls in a row when dur is 0.
@(private = "file")
drain_for :: proc(r: ^Transport, s: ^Stream, dur: time.Duration) {
	start := time.tick_now()
	idle := 0
	for {
		dgs := recv_batch(r, 0)
		for d in dgs { take(s, d) }
		recv_done(r)
		idle = 0 if len(dgs) > 0 else idle + 1
		if (dur > 0 && time.tick_since(start) >= dur) || (dur == 0 && idle >= 2000) { break }
	}
}

// MTU datagrams, a 64 KiB GSO batch into GRO, and 4-byte and full-size datagrams mixed: every byte
// arrives as sent.
@(test)
test_worst_sizes :: proc(t: ^testing.T) {
	for rb in RECEIVERS {
		worst_errors = 0
		a, b: Transport
		if !udp_pair(t, &a, &b, true, true, .Udp, rb, worst_log) { return }
		defer { close(&a); close(&b) }
		testing.expect_value(t, b.backend, rb)
		to := local(&b)
		sizes: [3][]int
		full: [54]int // 54 x 1200 = 64800 bytes, one GSO send, one GRO buffer
		for &n in full { n = MTU_DEFAULT }
		mixed: [64]int
		pattern := [?]int{4, MTU_DEFAULT, 5, MTU_DEFAULT - 1, 600, 6}
		for &n, i in mixed { n = pattern[i % len(pattern)] }
		mtu: [40]int
		for &n in mtu { n = MTU_DEFAULT }
		sizes = {full[:], mixed[:], mtu[:]}
		seq: u32
		for batch, bi in sizes {
			first := seq
			tx := tx_begin(&a, len(batch))
			for &d, i in tx { put_seq(&d, batch[i], seq, to); seq += 1 }
			testing.expect_value(t, send_batch(&a, len(batch), 0), len(batch))
			got := 0
			for spin := 0; got < len(batch) && spin < 100000; spin += 1 {
				for d in recv_batch(&b, 0) {
					want := first + u32(got)
					n := batch[got] if got < len(batch) else -1
					s, ok := get_seq(d)
					testing.expectf(t, ok && s == want && d.len == n, "%v batch %d datagram %d: len %d want %d", rb, bi, got, d.len, n)
					got += 1
				}
				recv_done(&b)
			}
			testing.expectf(t, got == len(batch), "%v batch %d: got %d of %d", rb, bi, got, len(batch))
		}
		testing.expect(t, a.stats.gso_batches > 0)
		testing.expectf(t, b.stats.gro_batches > 0, "%v: no GRO batch", rb)
		testing.expect_value(t, b.stats.rx_truncated, 0)
		testing.expect_value(t, worst_errors, 0)
	}
}

// Under load from a full-rate sender, the receiver holds a batch and stops reading for 1 s. The
// held views keep their bytes, the queue overflows, and every datagram is either received or one
// the kernel counts as dropped.
@(test)
test_worst_slow_consumer :: proc(t: ^testing.T) {
	for rb in RECEIVERS {
		worst_errors = 0
		r: Transport
		cfg := Config{backend = rb, bind = addr4(127, 0, 0, 1, 0), rx_slots = 64, sock_buf = 256 << 10, log = worst_log}
		if !testing.expect(t, open(&r, cfg, context.allocator)) { return }
		defer close(&r)
		testing.expect_value(t, r.backend, rb)
		bl: Blaster
		if !blast_start(t, &bl, local(&r), 200) { return }
		s: Stream
		drain_for(&r, &s, 200 * time.Millisecond)
		held := recv_batch(&r, 0)
		for spin := 0; len(held) == 0 && spin < 100000; spin += 1 { held = recv_batch(&r, 0) }
		copies := make([][]u8, len(held))
		defer { for c in copies { delete(c) }; delete(copies) }
		for d, i in held { copies[i] = make([]u8, d.len); copy(copies[i], d.buf[:d.len]) }
		time.sleep(time.Second)
		stale := 0
		for d, i in held {
			if d.len != len(copies[i]) || string(d.buf[:d.len]) != string(copies[i]) { stale += 1 }
			take(&s, d)
		}
		recv_done(&r)
		drain_for(&r, &s, 300 * time.Millisecond)
		blast_stop(&bl)
		drain_for(&r, &s, 0)
		kq, kok := kernel_queue(&r)
		testing.expect(t, kok)
		drops := kq.drops
		fmt.printfln("slow consumer %v: sent %d, received %d, kernel drops %d, held %d, rearms %d, nobufs %d",
			rb, bl.sent, s.got, drops, len(held), r.stats.rx_rearms, r.stats.rx_nobufs)
		testing.expectf(t, stale == 0, "%v: %d held views changed while held", rb, stale)
		testing.expect_value(t, s.bad, 0)
		testing.expectf(t, drops > 0, "%v: the pause dropped nothing", rb)
		testing.expectf(t, s.got + drops == bl.sent, "%v: received %d + dropped %d != sent %d", rb, s.got, drops, bl.sent)
		testing.expect_value(t, r.backend, rb)
		testing.expect_value(t, worst_errors, 0)
	}
}

// sendmmsg refusing a batch (EAGAIN) or failing part way (ENOBUFS): the refused datagrams are
// counted as dropped, the send gives up after one failed call, and the next batch goes out whole.
@(test)
test_worst_tx_backpressure :: proc(t: ^testing.T) {
	for sb in RECEIVERS {
		worst_errors = 0
		a, b: Transport
		if !udp_pair(t, &a, &b, false, false, sb, .Udp, worst_log) { return }
		defer { close(&a); close(&b) }
		to := local(&b)
		Case :: struct { errno: linux.Errno, after, want: int }
		cases := [?]Case{{.EAGAIN, 0, 0}, {.ENOBUFS, 20, 20}}
		seq: u32
		for c in cases {
			dropped, calls := a.stats.tx_dropped, a.stats.tx_calls
			udp_send_fault = {c.errno, c.after}
			first := seq
			tx := tx_begin(&a, 50)
			for &d in tx { put_seq(&d, 300, seq, to); seq += 1 }
			testing.expect_value(t, send_batch(&a, 50, 0), c.want)
			testing.expect_value(t, a.stats.tx_dropped - dropped, 50 - c.want)
			testing.expect_value(t, a.stats.tx_calls - calls, 1 if c.after == 0 else 2)
			testing.expect_value(t, udp_send_fault.errno, linux.Errno.NONE)
			s := Stream{next = first}
			drain_for(&b, &s, 0)
			testing.expectf(t, s.got == c.want && s.bad == 0, "%v %v: received %d, %d bad", sb, c.errno, s.got, s.bad)
			first = seq
			tx = tx_begin(&a, 50)
			for &d in tx { put_seq(&d, 300, seq, to); seq += 1 }
			testing.expect_value(t, send_batch(&a, 50, 0), 50)
			s = Stream{next = first}
			drain_for(&b, &s, 0)
			testing.expectf(t, s.got == 50 && s.bad == 0, "%v after %v: received %d, %d bad", sb, c.errno, s.got, s.bad)
		}
		testing.expect_value(t, worst_errors, 0)
	}
}

// A fatal ring error under full-rate load, with a batch held: the transport goes on as .Udp on the
// same socket, the held views stay intact, and every datagram is received or counted dropped by
// the kernel, none lost in the switch.
@(test)
test_worst_fault_under_load :: proc(t: ^testing.T) {
	worst_errors = 0
	r: Transport
	cfg := Config{backend = .Uring, bind = addr4(127, 0, 0, 1, 0), rx_slots = 64, log = worst_log}
	if !testing.expect(t, open(&r, cfg, context.allocator)) { return }
	defer close(&r)
	if !testing.expect_value(t, r.backend, Backend.Uring) { return }
	bl: Blaster
	if !blast_start(t, &bl, local(&r), 200) { return }
	s: Stream
	drain_for(&r, &s, 200 * time.Millisecond)
	held := recv_batch(&r, 0)
	for spin := 0; len(held) == 0 && spin < 100000; spin += 1 { held = recv_batch(&r, 0) }
	n := len(held)
	uring_fail(&r, "a test under load", .EIO)
	testing.expect_value(t, r.backend, Backend.Udp)
	testing.expect_value(t, worst_errors, 1)
	for d in r.rx[:r.rx_n] { take(&s, d) }
	recv_done(&r)
	drain_for(&r, &s, 300 * time.Millisecond)
	blast_stop(&bl)
	drain_for(&r, &s, 0)
	kq, kok := kernel_queue(&r)
	testing.expect(t, kok)
	drops := kq.drops
	fmt.printfln("fault under load: sent %d, received %d, kernel drops %d, held %d at the fault", bl.sent, s.got, drops, n)
	testing.expect(t, n > 0)
	testing.expect_value(t, s.bad, 0)
	testing.expectf(t, s.got + drops == bl.sent, "received %d + dropped %d != sent %d", s.got, drops, bl.sent)
	testing.expect_value(t, worst_errors, 1)
}
