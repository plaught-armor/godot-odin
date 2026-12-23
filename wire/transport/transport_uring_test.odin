#+build linux
package transport

import "core:fmt"
import "core:math/rand"
import "core:strings"
import "core:sys/linux"
import "core:testing"
import "core:thread"

_ :: thread // used only without -debug

@(thread_local, private = "file") log_errors: int
@(thread_local, private = "file") log_last: [256]u8
@(thread_local, private = "file") log_last_len: int

@(private = "file")
count_log :: proc(level: Log_Level, msg: string) {
	if level != .Error { return }
	log_errors += 1
	log_last_len = copy(log_last[:], msg)
}

@(private = "file")
last_log :: proc() -> string {
	return string(log_last[:log_last_len])
}

// The kernel must have io_uring for these tests to mean anything: a fallback here is a failure.
@(private = "file")
expect_uring :: proc(t: ^testing.T, tr: ^Transport) -> bool {
	ok := tr.backend == .Uring
	testing.expectf(t, ok, "fell back to .Udp: %s", last_log())
	return ok
}

@(test) test_uring_recv :: proc(t: ^testing.T) { log_errors = 0; udp_case(t, false, false, .Udp, .Uring, count_log); testing.expect_value(t, log_errors, 0) }
@(test) test_uring_recv_gro :: proc(t: ^testing.T) { log_errors = 0; udp_case(t, true, true, .Udp, .Uring, count_log); testing.expect_value(t, log_errors, 0) }
@(test) test_uring_send :: proc(t: ^testing.T) { log_errors = 0; udp_case(t, false, false, .Uring, .Udp, count_log); testing.expect_value(t, log_errors, 0) }
@(test) test_uring_send_gso :: proc(t: ^testing.T) { log_errors = 0; udp_case(t, true, false, .Uring, .Uring, count_log); testing.expect_value(t, log_errors, 0) }

// Receives until want datagrams arrived, checking each against fill's pattern from seq.
@(private = "file")
drain_into :: proc(t: ^testing.T, b: ^Transport, want, size, seq: int) -> int {
	got := 0
	for spin := 0; got < want && spin < 100000; spin += 1 {
		for d in recv_batch(b, 0) {
			if !same(d, size, seq + got) { testing.expectf(t, false, "datagram %d differs", seq + got); return got }
			got += 1
		}
		recv_done(b)
	}
	return got
}

// 4 buffers against 200 datagrams: the kernel ends the multishot with ENOBUFS whenever all 4 are
// held, and recv_batch arms it again; nothing is lost, and the order holds.
@(test)
test_uring_nobufs :: proc(t: ^testing.T) {
	log_errors = 0
	a, b: Transport
	if !udp_pair(t, &a, &b, false, false, .Udp, .Uring, count_log, 4) { return }
	defer { close(&a); close(&b) }
	if !expect_uring(t, &b) { return }
	to := local(&b)
	for round in 0 ..< 4 {
		tx := tx_begin(&a, 50)
		for &d, i in tx { fill(&d, 300, round * 50 + i, to) }
		testing.expect_value(t, send_batch(&a, 50, 0), 50)
	}
	testing.expect_value(t, drain_into(t, &b, 200, 300, 0), 200)
	testing.expect(t, b.stats.rx_nobufs > 0)
	testing.expect(t, b.stats.rx_rearms > 0)
	testing.expect_value(t, log_errors, 0)
}

// Each setup step, made to fail: open logs one error naming it and the transport works as .Udp.
@(test)
test_uring_open_fallback :: proc(t: ^testing.T) {
	for step in Uring_Step.Setup ..= Uring_Step.Arm {
		log_errors = 0
		uring_fail_at = step
		a, b: Transport
		ok := udp_pair(t, &a, &b, false, false, .Udp, .Uring, count_log)
		uring_fail_at = .None
		if !ok { return }
		testing.expect_value(t, b.backend, Backend.Udp)
		testing.expect_value(t, log_errors, 1)
		msg := last_log()
		testing.expectf(t, strings.contains(msg, fmt.tprint(step)) && strings.contains(msg, ".Udp"), "log: %s", msg)
		to := local(&b)
		tx := tx_begin(&a, 20)
		for &d, i in tx { fill(&d, 200, i, to) }
		send_batch(&a, 20, 0)
		testing.expect_value(t, drain_into(t, &b, 20, 200, 0), 20)
		close(&a); close(&b)
	}
}

// A fatal error once open, with views still held: the multishot is cancelled and drained, the
// held views stay readable until recv_done, and the transport goes on as .Udp on the same port.
@(test)
test_uring_fatal_switch :: proc(t: ^testing.T) {
	log_errors = 0
	a, b: Transport
	if !udp_pair(t, &a, &b, false, false, .Udp, .Uring, count_log, 64) { return }
	defer { close(&a); close(&b) }
	if !expect_uring(t, &b) { return }
	to := local(&b)
	tx := tx_begin(&a, 10)
	for &d, i in tx { fill(&d, 100, i, to) }
	send_batch(&a, 10, 0)
	got := 0
	for spin := 0; got == 0 && spin < 100000; spin += 1 { got = len(recv_batch(&b, 0)) }
	testing.expect(t, got > 0)
	uring_fail(&b, "a test", .EIO)
	testing.expect_value(t, b.backend, Backend.Udp)
	testing.expect_value(t, log_errors, 1)
	for d, i in b.rx[:b.rx_n] { testing.expect(t, same(d, 100, i)) }
	recv_done(&b)
	testing.expect_value(t, drain_into(t, &b, 10 - got, 100, got), 10 - got)
	testing.expect_value(t, local(&b), to)
	tx = tx_begin(&a, 30)
	for &d, i in tx { fill(&d, 400, 100 + i, to) }
	send_batch(&a, 30, 0)
	testing.expect_value(t, drain_into(t, &b, 30, 400, 100), 30)
	testing.expect_value(t, log_errors, 1)
}

@(private = "file")
put_buf :: proc(buf: []u8, namelen, controllen, payloadlen, flags: u32, family: linux.Address_Family) {
	(^Recvmsg_Out)(raw_data(buf))^ = {namelen = namelen, controllen = controllen, payloadlen = payloadlen, flags = flags}
	sa := (^linux.Sock_Addr_Any)(&buf[size_of(Recvmsg_Out)])
	sa^ = {}
	sa.family = family
	if family == .INET { sa.ipv4.sin_port = 4242; sa.ipv4.sin_addr = {10, 0, 0, 7} }
}

@(test)
test_uring_parse :: proc(t: ^testing.T) {
	buf: [URING_HDR + 256]u8
	put_buf(buf[:], 16, 0, 100, 0, .INET)
	p, _, ok := uring_parse(buf[:], URING_HDR + 100)
	testing.expect(t, ok && !p.trunc)
	testing.expect_value(t, p.off, URING_HDR)
	testing.expect_value(t, p.len, 100)
	testing.expect_value(t, p.addr, addr4(10, 0, 0, 7, 4242))

	put_buf(buf[:], 16, 0, 300, 0x20, .INET) // MSG_TRUNC
	p, _, ok = uring_parse(buf[:], URING_HDR + 256)
	testing.expect(t, ok && p.trunc)

	Case :: struct { namelen, controllen, flags: u32, family: linux.Address_Family, res: i32, cause: Rx_Malformed }
	cases := [?]Case{
		{16, 0, 0, .INET, URING_HDR - 1, .Short},
		{16, 0, 0, .INET, URING_HDR + 257, .Short},
		{33, 0, 0, .INET, URING_HDR + 10, .Name},
		{8, 0, 0, .INET, URING_HDR + 10, .Name},
		{16, 0, 0, .INET6, URING_HDR + 10, .Name},
		{16, 0, 0, .UNIX, URING_HDR + 10, .Family},
		{16, 65, 0, .INET, URING_HDR + 10, .Control},
		{16, 0, 0x08, .INET, URING_HDR + 10, .Control}, // MSG_CTRUNC
		{16, 20, 0, .INET, URING_HDR + 10, .Control}, // a cmsg header claiming 0 bytes
	}
	for c in cases {
		put_buf(buf[:], c.namelen, c.controllen, 10, c.flags, c.family)
		_, cause, cok := uring_parse(buf[:], c.res)
		testing.expectf(t, !cok && cause == c.cause, "case %v: ok %v cause %v", c, cok, cause)
	}
}

// Random headers and bytes: the parser either fails or names a payload inside the buffer. Under
// -debug any out-of-bounds read is a bounds-check panic.
@(test)
test_uring_parse_fuzz :: proc(t: ^testing.T) {
	r := rand.create(0x5eed_1)
	gen := rand.default_random_generator(&r)
	buf: [URING_HDR + 128]u8
	accepted := 0
	for _ in 0 ..< 200_000 {
		n := int(rand.uint32(gen) % len(buf))
		for &b in buf[:n] { b = u8(rand.uint32(gen)) }
		// Half the time, a plausible header, so the deeper checks run too.
		if n >= URING_HDR && rand.uint32(gen) & 1 == 0 {
			fam := linux.Address_Family.INET if rand.uint32(gen) & 1 == 0 else linux.Address_Family.INET6
			put_buf(buf[:n], 16 if fam == .INET else 28, rand.uint32(gen) % 80, rand.uint32(gen) % 200, rand.uint32(gen) & 0x28, fam)
		}
		res := i32(rand.uint32(gen) % (len(buf) + 64)) - 32
		p, _, ok := uring_parse(buf[:n], res)
		if !ok { continue }
		accepted += 1
		testing.expect(t, p.off >= URING_HDR && p.len >= 0 && p.off + p.len <= n)
	}
	testing.expect(t, accepted > 0)
}

// In a release build a call from a thread other than the opener's does nothing and logs once;
// under -debug it panics, which the runner catches here.
@(test)
test_uring_wrong_thread :: proc(t: ^testing.T) {
	when ODIN_DEBUG {
		b: Transport
		b.backend = .Uring
		b.uring.owner = 1 // no thread's mark: marks are addresses
		testing.expect_assert_message(t, "wire: an io_uring transport was used from a thread other than the one that opened it")
		recv_batch(&b, 0)
	} else {
		a, b: Transport
		if !udp_pair(t, &a, &b, false, false, .Uring, .Uring, nil) { return }
		defer { close(&a); close(&b) }
		if !expect_uring(t, &b) { return }
		b.log = count_log
		Arg :: struct { b: ^Transport, n: int, errors: int }
		arg := Arg{b = &b}
		th := thread.create_and_start_with_poly_data(&arg, proc(arg: ^Arg) {
			log_errors = 0
			arg.n = len(recv_batch(arg.b, 0)) + len(recv_batch(arg.b, 0))
			tx := tx_begin(arg.b, 1)
			tx[0].len = 10
			arg.n += send_batch(arg.b, 1, 0)
			arg.errors = log_errors
		})
		thread.join(th)
		thread.destroy(th)
		testing.expect_value(t, arg.n, 0)
		testing.expect_value(t, arg.errors, 1)
		testing.expect_value(t, b.backend, Backend.Uring)
	}
}

// Every buffer taken by datagrams that are dropped, empty ones and then ones over MTU_MAX: each
// batch is empty with rx_raw set, recv_done gives the buffers back, and a real datagram arrives.
@(test)
test_uring_dropped_batches :: proc(t: ^testing.T) {
	log_errors = 0
	a, b: Transport
	lo := addr4(127, 0, 0, 1, 0)
	if !testing.expect(t, open(&a, {backend = .Udp, bind = lo}, context.allocator)) { return }
	defer close(&a)
	if !testing.expect(t, open(&b, {backend = .Uring, bind = lo, rx_slots = 4, log = count_log}, context.allocator)) { return }
	defer close(&b)
	if !expect_uring(t, &b) { return }
	nbufs := b.uring.nbufs
	long: [MTU_MAX + 1]u8
	for size in ([?]int{0, MTU_MAX + 1}) {
		for sent := 0; sent < nbufs; {
			tx := tx_begin(&a, min(nbufs - sent, 16))
			for &d in tx { d.buf, d.len, d.addr = long[:], size, local(&b) }
			testing.expect_value(t, send_batch(&a, len(tx), 0), len(tx))
			sent += len(tx)
		}
		raw := 0
		for spin := 0; raw < nbufs && spin < 100000; spin += 1 {
			testing.expect_value(t, len(recv_batch(&b, 0)), 0)
			// Loopback has them all waiting, so one batch takes them all, though each empty datagram
			// ends the multishot.
			testing.expect(t, b.rx_raw == 0 || b.rx_raw == nbufs)
			raw += b.rx_raw
			recv_done(&b)
		}
		testing.expect_value(t, raw, nbufs)
		testing.expect_value(t, b.uring.nheld, 0)
	}
	testing.expect_value(t, b.stats.rx_truncated, nbufs)
	tx := tx_begin(&a, 1)
	fill(&tx[0], 100, 7, local(&b))
	testing.expect_value(t, send_batch(&a, 1, 0), 1)
	testing.expect_value(t, drain_into(t, &b, 1, 100, 7), 1)
	testing.expect_value(t, log_errors, 0)
}
