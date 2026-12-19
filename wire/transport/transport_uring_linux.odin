package transport

import "base:intrinsics"
import "core:mem"
import "core:sys/linux"

// The Uring backend: the Udp backend's socket, driven through two io_uring instances, one for
// sends and one for receives, so a send never has to step over receive completions.
//
// Receive: one multishot RECVMSG, armed at open, takes its buffers from a provided buffer ring
// (IORING_REGISTER_PBUF_RING) over a pool of rx_slots buffers, rounded up to a power of two. Each
// completion names one buffer; recv_batch reaps them without a syscall when any are waiting, and
// otherwise makes one io_uring_enter to run the deferred work. recv_done hands the buffers back
// with one store to the buffer ring's tail. When the kernel ends the multishot (it ran out of
// buffers, ENOBUFS, as every one was held), the next recv_batch arms it again; both are counted.
//
// Send: send_batch builds the same msghdrs as the Udp backend (GSO runs included), queues one
// SENDMSG per entry, and enters until every one has completed.
//
// The rings are set up with SINGLE_ISSUER and DEFER_TASKRUN (Linux 6.1), which bind them to the
// thread that opened the transport: completions are only posted when that thread enters the ring.
// Every recv_batch and send_batch checks the thread: under -debug a call from another thread
// panics; in a release build it logs an error once and the call does nothing.
//
// open needs, besides those setup flags, the SINGLE_MMAP, NODROP and EXT_ARG features and the
// RECVMSG, SENDMSG and ASYNC_CANCEL opcodes (from the kernel's probe, never from its version). Any
// step that fails logs an error naming the step and errno, and the transport opens as .Udp on the
// same socket. An error once open (a completion the backend cannot account for) does the same:
// the multishot is cancelled and its completions drained before the buffer pool is handed to the
// Udp backend.

@(private) URING_HDR :: size_of(Recvmsg_Out) + URING_NAME + CTRL_RECV // bytes before the payload in a receive buffer
@(private) URING_NAME :: 32 // the name area: sockaddr_in6 is 28, and 32 keeps the control area 8-aligned

@(private = "file") SETUP_CQSIZE :: u32(1 << 3)
@(private = "file") SETUP_SUBMIT_ALL :: u32(1 << 7)
@(private = "file") SETUP_COOP_TASKRUN :: u32(1 << 8)
@(private = "file") SETUP_SINGLE_ISSUER :: u32(1 << 12)
@(private = "file") SETUP_DEFER_TASKRUN :: u32(1 << 13)
@(private = "file") FEAT_SINGLE_MMAP :: u32(1 << 0)
@(private = "file") FEAT_NODROP :: u32(1 << 1)
@(private = "file") FEAT_EXT_ARG :: u32(1 << 8)
@(private = "file") ENTER_GETEVENTS :: uintptr(1 << 0)
@(private = "file") OFF_SQES :: i64(0x10000000)
@(private = "file") OP_SENDMSG :: u8(9)
@(private = "file") OP_RECVMSG :: u8(10)
@(private = "file") OP_ASYNC_CANCEL :: u8(14)
@(private = "file") OP_SEND :: u8(26) // with a destination address since Linux 6.0, so any ring DEFER_TASKRUN allows
@(private = "file") SQE_FIXED_FILE :: u8(1 << 0)
@(private = "file") SQE_BUFFER_SELECT :: u8(1 << 5)
@(private = "file") RECV_MULTISHOT :: u16(1 << 1)
@(private = "file") CQE_F_BUFFER :: u32(1 << 0)
@(private = "file") CQE_F_MORE :: u32(1 << 1)
@(private = "file") REGISTER_FILES :: uintptr(2)
@(private = "file") REGISTER_PROBE :: uintptr(8)
@(private = "file") REGISTER_PBUF_RING :: uintptr(22)
@(private = "file") UNREGISTER_PBUF_RING :: uintptr(23)
@(private = "file") OP_SUPPORTED :: u16(1 << 0)
@(private = "file") MSG_TRUNC :: u32(0x20)
@(private = "file") MSG_CTRUNC :: u32(0x08)
@(private = "file") TAG_RECV :: u64(1 << 62) // user_data of the multishot receive
@(private = "file") TAG_CANCEL :: u64(1 << 63) // user_data of its cancel; sends use their entry index
@(private = "file") ENTER_RETRIES :: 64 // EINTR and EAGAIN from io_uring_enter before a send gives up

// The kernel ABI, from include/uapi/linux/io_uring.h.
@(private = "file")
Sqe :: struct {
	opcode:      u8,
	flags:       u8,
	ioprio:      u16,
	fd:          i32,
	off:         u64,
	addr:        u64,
	len:         u32,
	op_flags:    u32, // msg_flags
	user_data:   u64,
	buf_group:   u16,
	personality: u16,
	file_index:  i32,
	addr3:       u64,
	_:           u64,
}
#assert(size_of(Sqe) == 64)

@(private)
Cqe :: struct {
	user_data: u64,
	res:       i32,
	flags:     u32, // the buffer id in the top 16 bits
}
#assert(size_of(Cqe) == 16)

@(private = "file")
Sq_Off :: struct {
	head, tail, ring_mask, ring_entries, flags, dropped, array, _: u32,
	user_addr: u64,
}
#assert(size_of(Sq_Off) == 40)

@(private = "file")
Cq_Off :: struct {
	head, tail, ring_mask, ring_entries, overflow, cqes, flags, _: u32,
	user_addr: u64,
}
#assert(size_of(Cq_Off) == 40)

@(private = "file")
Params :: struct {
	sq_entries, cq_entries, flags, sq_thread_cpu, sq_thread_idle, features, wq_fd: u32,
	_:      [3]u32,
	sq_off: Sq_Off,
	cq_off: Cq_Off,
}
#assert(size_of(Params) == 120)

@(private = "file")
Buf :: struct {
	addr: u64,
	len:  u32,
	bid:  u16,
	_:    u16, // in entry 0, the ring's tail
}
#assert(size_of(Buf) == 16)

@(private = "file")
Buf_Reg :: struct {
	ring_addr:    u64,
	ring_entries: u32,
	bgid:         u16,
	flags:        u16,
	_:            [3]u64,
}
#assert(size_of(Buf_Reg) == 40)

@(private)
Recvmsg_Out :: struct {
	namelen, controllen, payloadlen, flags: u32,
}
#assert(size_of(Recvmsg_Out) == 16)

@(private = "file")
Probe :: struct {
	last_op: u8,
	ops_len: u8,
	_:       u16,
	_:       [3]u32,
	ops:     [64]struct {
		op:    u8,
		_:     u8,
		flags: u16,
		_:     u32,
	},
}
#assert(size_of(Probe) == 16 + 64 * 8)

// struct msghdr, with pointer and length fields as the kernel has them.
@(private = "file")
Msghdr :: struct {
	name:       rawptr,
	namelen:    u32,
	iov:        rawptr,
	iovlen:     u64,
	control:    rawptr,
	controllen: u64,
	flags:      i32,
}
#assert(size_of(Msghdr) == 56)

// One io_uring instance: its fd and the mapped submission and completion rings.
@(private)
Uring_Q :: struct {
	fd:         linux.Fd,
	ring:       rawptr,
	ring_len:   uint,
	sqes:       [^]Sqe,
	sqes_len:   uint,
	sq_tail:    ^u32,
	sq_mask:    u32,
	sq_entries: u32,
	cq_head:    ^u32,
	cq_tail:    ^u32,
	cq_mask:    u32,
	cq_entries: u32,
	cqes:       [^]Cqe,
	sq_local:   u32, // the next submission tail, published at enter
}

// The setup steps, named in the error a failed one logs.
@(private)
Uring_Step :: enum u8 {
	None,
	Setup, // io_uring_setup refused the flags (DEFER_TASKRUN needs Linux 6.1)
	Features, // a feature bit is missing
	Mmap,
	Probe, // REGISTER_PROBE failed, or an opcode is missing
	Files, // REGISTER_FILES of the socket on the send ring
	Pool, // the buffer pool or buffer ring could not be allocated
	Buf_Ring, // REGISTER_PBUF_RING
	Arm, // the first multishot receive could not be submitted
}

@(private)
Uring :: struct {
	tx, rx:     Uring_Q,
	bring:      [^]Buf, // the provided buffer ring, page-aligned
	bring_len:  uint,
	registered: bool,
	pool:       []u8, // nbufs buffers of stride bytes
	stride:     int,
	blen:       int, // bytes the kernel may fill in a buffer: URING_HDR + the Udp backend's rslot
	nbufs:      int,
	btail:      u16, // the buffer ring's tail as this backend last published it
	held:       []u16, // buffer ids recv_batch handed out, returned at recv_done
	nheld:      int,
	tres:       []i32, // per sendmmsg-style entry, its completion's res
	msg:        Msghdr, // the multishot's template; the kernel reads it at each arm
	armed:      bool, // a multishot receive is in flight
	inflight:   int, // sends submitted and not reaped
	owner:      uintptr, // thread_mark() of the opening thread
	thread_err: bool, // a wrong-thread call was logged
	open:       bool, // the rings are set up (cleared at teardown)
}

// The thread a ring belongs to, as the address of a thread-local: cheaper than gettid per call.
@(thread_local, private = "file")
tls_mark: u8

@(private = "file")
thread_mark :: #force_inline proc "contextless" () -> uintptr {
	return uintptr(&tls_mark)
}

// Tests set this to make a setup step fail as if the kernel had refused it.
@(thread_local, private)
uring_fail_at: Uring_Step

@(private)
uring_open :: proc(t: ^Transport, cfg: Config, nrx: int) -> bool {
	if !udp_socket_open(t, cfg) || !udp_tx_alloc(t) { return false }
	r := &t.uring
	r.owner = thread_mark()
	step, errno := uring_setup(t, nrx)
	if step == .None { return true }
	logf(t.log, .Error, "wire: io_uring setup step %v failed (%v); the transport uses the .Udp backend", step, errno)
	uring_teardown(t)
	t.backend = .Udp
	return udp_rx_alloc(t, nrx, nil, 0, 0)
}

@(private = "file")
uring_setup :: proc(t: ^Transport, nrx: int) -> (Uring_Step, linux.Errno) {
	r := &t.uring
	a := t.allocator
	ntx := u32(next_pow2(len(t.tx)))
	r.nbufs = next_pow2(nrx)
	r.tx.fd, r.rx.fd, r.open = -1, -1, true
	if st, e := q_open(&r.tx, ntx, 0); st != .None { return st, e }
	if st, e := probe(r.tx.fd); st != .None { return st, e }
	// The send ring reaches the socket as fixed file 0, which saves a file lookup per send.
	fds := [1]linux.Fd{t.udp.fd}
	if ret := linux.syscall(linux.SYS_io_uring_register, r.tx.fd, REGISTER_FILES, &fds, 1); ret < 0 || uring_fail_at == .Files {
		return .Files, linux.Errno(-ret) if ret < 0 else .EBADF
	}
	if st, e := q_open(&r.rx, 4, u32(2 * r.nbufs)); st != .None { return st, e }
	if uring_fail_at == .Pool { return .Pool, .ENOMEM }
	r.blen = URING_HDR + t.udp.rslot
	r.stride = (r.blen + 63) &~ 63
	views := r.nbufs * (GSO_MAX_SEGMENTS if t.udp.gro else 1)
	e: mem.Allocator_Error
	if r.pool, e = mem.make_aligned([]u8, r.nbufs * r.stride, 64, a); e != nil { return .Pool, .ENOMEM }
	if r.held, e = make([]u16, r.nbufs, a); e != nil { return .Pool, .ENOMEM }
	if r.tres, e = make([]i32, len(t.tx), a); e != nil { return .Pool, .ENOMEM }
	if t.rx, e = make([]Datagram, views, a); e != nil { return .Pool, .ENOMEM }
	r.bring_len = uint(r.nbufs * size_of(Buf))
	ptr, me := linux.mmap(0, r.bring_len, {.READ, .WRITE}, {.PRIVATE, .ANONYMOUS})
	if me != .NONE { r.bring_len = 0; return .Pool, me }
	r.bring = ([^]Buf)(ptr)
	reg := Buf_Reg{ring_addr = u64(uintptr(ptr)), ring_entries = u32(r.nbufs)}
	if uring_fail_at == .Buf_Ring { return .Buf_Ring, .EINVAL }
	if ret := linux.syscall(linux.SYS_io_uring_register, r.rx.fd, REGISTER_PBUF_RING, &reg, 1); ret < 0 {
		return .Buf_Ring, linux.Errno(-ret)
	}
	r.registered = true
	for bid in 0 ..< r.nbufs { buf_put(r, u16(bid), bid) }
	r.btail = u16(r.nbufs)
	intrinsics.atomic_store_explicit(buf_tail(r), r.btail, .Release)
	r.msg = {namelen = URING_NAME, controllen = CTRL_RECV}
	if uring_fail_at == .Arm { return .Arm, .EINVAL }
	arm(t)
	if ret := enter(&r.rx, 0); ret < 0 { return .Arm, linux.Errno(-ret) }
	return .None, .NONE
}

@(private = "file")
next_pow2 :: proc "contextless" (n: int) -> int {
	p := 1
	for p < n { p <<= 1 }
	return p
}

// Sets up one ring; cq 0 takes the kernel's default (twice the submission entries).
@(private = "file")
q_open :: proc(q: ^Uring_Q, entries, cq: u32) -> (Uring_Step, linux.Errno) {
	if uring_fail_at == .Setup { return .Setup, .EINVAL }
	p := Params{flags = SETUP_SUBMIT_ALL | SETUP_COOP_TASKRUN | SETUP_SINGLE_ISSUER | SETUP_DEFER_TASKRUN}
	if cq > 0 { p.flags |= SETUP_CQSIZE; p.cq_entries = cq }
	ret := linux.syscall(linux.SYS_io_uring_setup, uintptr(entries), &p)
	if ret < 0 { return .Setup, linux.Errno(-ret) }
	q.fd = linux.Fd(ret)
	want := FEAT_SINGLE_MMAP | FEAT_NODROP | FEAT_EXT_ARG
	if p.features & want != want || uring_fail_at == .Features { return .Features, .ENOSYS }
	q.ring_len = uint(max(p.sq_off.array + p.sq_entries * 4, p.cq_off.cqes + p.cq_entries * size_of(Cqe)))
	ring, e := linux.mmap(0, q.ring_len, {.READ, .WRITE}, {.SHARED}, q.fd, 0)
	if e != .NONE || uring_fail_at == .Mmap {
		if e == .NONE { linux.munmap(ring, q.ring_len); e = .ENOMEM }
		q.ring_len = 0
		return .Mmap, e
	}
	q.ring = ring
	q.sqes_len = uint(p.sq_entries * size_of(Sqe))
	sqes, e2 := linux.mmap(0, q.sqes_len, {.READ, .WRITE}, {.SHARED}, q.fd, OFF_SQES)
	if e2 != .NONE { q.sqes_len = 0; return .Mmap, e2 }
	q.sqes = ([^]Sqe)(sqes)
	at :: proc "contextless" (ring: rawptr, off: u32) -> rawptr { return rawptr(uintptr(ring) + uintptr(off)) }
	q.sq_tail = (^u32)(at(ring, p.sq_off.tail))
	q.sq_mask = (^u32)(at(ring, p.sq_off.ring_mask))^
	q.sq_entries = p.sq_entries
	q.sq_local = q.sq_tail^
	array := ([^]u32)(at(ring, p.sq_off.array))
	for i in 0 ..< p.sq_entries { array[i] = i }
	q.cq_head = (^u32)(at(ring, p.cq_off.head))
	q.cq_tail = (^u32)(at(ring, p.cq_off.tail))
	q.cq_mask = (^u32)(at(ring, p.cq_off.ring_mask))^
	q.cq_entries = p.cq_entries
	q.cqes = ([^]Cqe)(at(ring, p.cq_off.cqes))
	return .None, .NONE
}

@(private = "file")
q_close :: proc(q: ^Uring_Q) {
	if q.sqes_len > 0 { linux.munmap(q.sqes, q.sqes_len) }
	if q.ring_len > 0 { linux.munmap(q.ring, q.ring_len) }
	if q.fd >= 0 { linux.close(q.fd) }
	q^ = {fd = -1}
}

@(private = "file")
probe :: proc(fd: linux.Fd) -> (Uring_Step, linux.Errno) {
	p: Probe
	ret := linux.syscall(linux.SYS_io_uring_register, fd, REGISTER_PROBE, &p, len(p.ops))
	if ret < 0 { return .Probe, linux.Errno(-ret) }
	for op in ([?]u8{OP_SENDMSG, OP_RECVMSG, OP_ASYNC_CANCEL, OP_SEND}) {
		if op > p.last_op || int(op) >= int(p.ops_len) || p.ops[op].flags & OP_SUPPORTED == 0 { return .Probe, .EOPNOTSUPP }
	}
	if uring_fail_at == .Probe { return .Probe, .EOPNOTSUPP }
	return .None, .NONE
}

// Queues one submission; the caller has checked there is room.
@(private = "file")
q_push :: proc "contextless" (q: ^Uring_Q, sqe: Sqe) {
	q.sqes[q.sq_local & q.sq_mask] = sqe
	q.sq_local += 1
}

// Publishes the queued submissions and enters: submits them and runs the ring's deferred work,
// waiting for min_complete completions. Returns the syscall's result.
@(private = "file")
enter :: proc "contextless" (q: ^Uring_Q, min_complete: int) -> int {
	pending := q.sq_local - intrinsics.atomic_load_explicit(q.sq_tail, .Relaxed)
	intrinsics.atomic_store_explicit(q.sq_tail, q.sq_local, .Release)
	return int(linux.syscall(linux.SYS_io_uring_enter, q.fd, uintptr(pending), uintptr(min_complete), ENTER_GETEVENTS, uintptr(0), uintptr(0)))
}

@(private = "file")
buf_tail :: #force_inline proc "contextless" (r: ^Uring) -> ^u16 {
	return (^u16)(uintptr(r.bring) + 14)
}

// Writes buffer bid at ring position btail + i; the entry's last field is the tail in entry 0, so
// it is left alone.
@(private = "file")
buf_put :: #force_inline proc "contextless" (r: ^Uring, bid: u16, i: int) {
	e := &r.bring[(int(r.btail) + i) & (r.nbufs - 1)]
	e.addr = u64(uintptr(raw_data(r.pool[int(bid) * r.stride:])))
	e.len = u32(r.blen)
	e.bid = bid
}

@(private = "file")
arm :: proc(t: ^Transport) {
	r := &t.uring
	q_push(&r.rx, {opcode = OP_RECVMSG, flags = SQE_BUFFER_SELECT, ioprio = RECV_MULTISHOT, fd = i32(t.udp.fd),
		addr = u64(uintptr(&r.msg)), len = 1, user_data = TAG_RECV})
	r.armed = true
}

@(private = "file")
thread_ok :: proc(t: ^Transport) -> bool {
	r := &t.uring
	if thread_mark() == r.owner { return true }
	when ODIN_DEBUG {
		panic("wire: an io_uring transport was used from a thread other than the one that opened it")
	} else {
		if !r.thread_err {
			logf(t.log, .Error, "wire: an io_uring transport was used from a thread other than the one that opened it; the call does nothing")
			r.thread_err = true
		}
		return false
	}
}

@(private)
Rx_Parsed :: struct {
	off, len: int, // the payload, within the buffer
	seg:      int, // the UDP_GRO segment size, 0 if none
	addr:     Addr,
	trunc:    bool, // the datagram did not fit: counted, not returned
}

// Parses one multishot receive buffer: the io_uring_recvmsg_out header, the name and control
// areas (URING_NAME and CTRL_RECV bytes, as in the template), then the payload. res is the
// completion's byte count. Pure, so the fuzz test can feed it anything: no view on failure.
@(private)
uring_parse :: proc "contextless" (buf: []u8, res: i32) -> (p: Rx_Parsed, cause: Rx_Malformed, ok: bool) {
	if res < URING_HDR || int(res) > len(buf) { return {}, .Short, false }
	out := (^Recvmsg_Out)(raw_data(buf))^
	if out.namelen > URING_NAME { return {}, .Name, false }
	name := buf[size_of(Recvmsg_Out):][:URING_NAME]
	family := linux.Address_Family((^u16)(raw_data(name))^)
	#partial switch family {
	case .INET:  if out.namelen < size_of(linux.Sock_Addr_In) { return {}, .Name, false }
	case .INET6: if out.namelen < size_of(linux.Sock_Addr_In6) { return {}, .Name, false }
	case:        return {}, .Family, false
	}
	if out.controllen > CTRL_RECV || out.flags & MSG_CTRUNC != 0 { return {}, .Control, false }
	ctrl := buf[size_of(Recvmsg_Out) + URING_NAME:][:out.controllen]
	seg, cok := cmsg_gro(ctrl)
	if !cok { return {}, .Control, false }
	p.addr = addr_of_sockaddr((^linux.Sock_Addr_Any)(raw_data(name)))
	p.off, p.len, p.seg = URING_HDR, int(res) - URING_HDR, seg
	p.trunc = out.flags & MSG_TRUNC != 0 || int(out.payloadlen) > p.len
	return p, {}, true
}

@(private)
uring_recv :: proc(t: ^Transport) -> int {
	if !thread_ok(t) { return 0 }
	n := reap(t, 0)
	// The multishot ended in this batch (ENOBUFS, once the last recv_done gave buffers back) and
	// nothing came: arm it again now rather than return empty with datagrams waiting.
	if n == 0 && !t.uring.armed && t.backend == .Uring { n = reap(t, 0) }
	return n
}

// Arms the multishot if it is not, enters if there is nothing to reap, and reaps completions into
// t.rx from index n.
@(private = "file")
reap :: proc(t: ^Transport, n: int) -> int {
	r := &t.uring
	q := &r.rx
	n := n
	if !r.armed { arm(t); t.stats.rx_rearms += 1 }
	head := q.cq_head^
	tail := intrinsics.atomic_load_explicit(q.cq_tail, .Acquire)
	if head == tail || q.sq_local != q.sq_tail^ {
		ret := enter(q, 0)
		t.stats.rx_calls += 1
		if ret < 0 && linux.Errno(-ret) != .EINTR && linux.Errno(-ret) != .EAGAIN {
			uring_fail(t, "io_uring_enter (receive)", linux.Errno(-ret))
			return n
		}
		tail = intrinsics.atomic_load_explicit(q.cq_tail, .Acquire)
	}
	if tail - head > q.cq_entries {
		uring_fail(t, "the receive completion ring (more completions than entries)", .EIO)
		return n
	}
	for ; head != tail && r.nheld < r.nbufs; head += 1 {
		c := q.cqes[head & q.cq_mask]
		if c.user_data != TAG_RECV {
			intrinsics.atomic_store_explicit(q.cq_head, head + 1, .Release)
			uring_fail(t, "a receive completion with an unknown tag", .EIO)
			return n
		}
		if c.flags & CQE_F_MORE == 0 { r.armed = false }
		if c.res < 0 {
			if linux.Errno(-c.res) == .ENOBUFS { t.stats.rx_nobufs += 1; continue }
			intrinsics.atomic_store_explicit(q.cq_head, head + 1, .Release)
			uring_fail(t, "the multishot receive", linux.Errno(-c.res))
			return n
		}
		bid := int(c.flags >> 16)
		if c.flags & CQE_F_BUFFER == 0 || bid >= r.nbufs {
			t.stats.rx_malformed[.Buffer] += 1
			continue
		}
		r.held[r.nheld] = u16(bid)
		r.nheld += 1
		buf := r.pool[bid * r.stride:][:r.stride]
		p, cause, ok := uring_parse(buf, c.res)
		if !ok { t.stats.rx_malformed[cause] += 1; continue }
		if p.trunc { t.stats.rx_truncated += 1; continue }
		n = rx_split(t, buf[p.off:][:p.len], p.addr, p.seg, n)
	}
	intrinsics.atomic_store_explicit(q.cq_head, head, .Release)
	return n
}

@(private)
uring_recv_done :: proc(t: ^Transport) {
	r := &t.uring
	if r.nheld == 0 { return }
	for i in 0 ..< r.nheld {
		bid := r.held[i]
		when ODIN_DEBUG { mem.set(raw_data(r.pool[int(bid) * r.stride:]), 0xA5, r.blen) }
		buf_put(r, bid, i)
	}
	r.btail += u16(r.nheld)
	r.nheld = 0
	intrinsics.atomic_store_explicit(buf_tail(r), r.btail, .Release)
}

@(private)
uring_send :: proc(t: ^Transport, dgs: []Datagram) -> int {
	r := &t.uring
	if !thread_ok(t) { tx_count(t, nil, len(dgs)); return 0 }
	u := &t.udp
	q := &r.tx
	m := udp_build(t, dgs)
	for j in 0 ..< m {
		r.tres[j] = 0
		h := &u.smsg[j].hdr
		if u.scount[j] == 1 {
			// One datagram: a plain send with its address, which skips the msghdr copy.
			q_push(q, {opcode = OP_SEND, flags = SQE_FIXED_FILE, fd = 0, addr = u64(uintptr(h.iov[0].base)),
				len = u32(h.iov[0].len), off = u64(uintptr(h.name)), file_index = i32(h.namelen),
				op_flags = MSG_DONTWAIT, user_data = u64(j)})
		} else {
			q_push(q, {opcode = OP_SENDMSG, flags = SQE_FIXED_FILE, fd = 0, addr = u64(uintptr(h)), len = 1,
				op_flags = MSG_DONTWAIT, user_data = u64(j)})
		}
	}
	r.inflight += m
	fatal := linux.Errno.NONE
	tries := 0
	for iter := 0; r.inflight > 0 && tries < ENTER_RETRIES && iter < ENTER_RETRIES + m; iter += 1 {
		ret := enter(q, r.inflight)
		t.stats.tx_calls += 1
		if ret < 0 {
			e := linux.Errno(-ret)
			if e != .EINTR && e != .EAGAIN && e != .EBUSY { fatal = e; break }
			tries += 1
		}
		head := q.cq_head^
		tail := intrinsics.atomic_load_explicit(q.cq_tail, .Acquire)
		for ; head != tail; head += 1 {
			c := q.cqes[head & q.cq_mask]
			if c.user_data < u64(m) { r.tres[c.user_data] = c.res; r.inflight -= 1 } else { fatal = .EIO }
		}
		intrinsics.atomic_store_explicit(q.cq_head, head, .Release)
		if fatal != .NONE { break }
	}
	if r.inflight > 0 && fatal == .NONE { fatal = .EINTR }
	sent, bytes, start := 0, 0, 0
	retry := false
	for j in 0 ..< m {
		cnt := u.scount[j]
		want := 0
		for d in dgs[start:start + cnt] { want += d.len }
		res := int(r.tres[j])
		if res == want {
			sent += cnt
			bytes += want
		} else if res == -int(linux.Errno.EIO) && u.gso && cnt > 1 {
			retry = true
		}
		start += cnt
	}
	t.stats.tx_datagrams += sent
	t.stats.tx_bytes += bytes
	if fatal != .NONE {
		t.stats.tx_dropped += len(dgs) - sent
		uring_fail(t, "io_uring_enter (send)", fatal)
		return sent
	}
	if !retry {
		t.stats.tx_dropped += len(dgs) - sent
		return sent
	}
	// The kernel refused a GSO entry (EIO): GSO goes off, and those entries' datagrams move to the
	// front (in order; the slots are only permuted) and go again, one datagram per entry.
	gso_refused(t)
	w := 0
	start = 0
	for j in 0 ..< m {
		cnt := u.scount[j]
		if r.tres[j] == -i32(linux.Errno.EIO) && cnt > 1 {
			for i in start ..< start + cnt { dgs[w], dgs[i] = dgs[i], dgs[w]; w += 1 }
		}
		start += cnt
	}
	t.stats.tx_dropped += len(dgs) - sent - w
	return sent + uring_send(t, dgs[:w])
}

// An error the backend cannot recover from once open: cancels and drains the multishot, frees the
// rings, and goes on as .Udp on the same socket with the buffer pool.
@(private)
uring_fail :: proc(t: ^Transport, step: string, errno: linux.Errno) {
	logf(t.log, .Error, "wire: io_uring failed at %s (%v); the transport uses the .Udp backend", step, errno)
	r := &t.uring
	pool, stride, nbufs := r.pool, r.stride, r.nbufs
	r.pool = nil
	if !uring_teardown(t) { pool = nil } // the kernel may still write to it: leaked, never reused
	t.backend = .Udp
	if pool != nil {
		udp_rx_alloc(t, min(nbufs, 64), pool, URING_HDR, stride)
	} else {
		udp_rx_alloc(t, min(nbufs, 64), nil, 0, 0)
	}
}

// Cancels the multishot and reaps until its last completion, so the kernel is done with the
// buffers. Bounded: false if it did not end, and the pool must then not be freed.
@(private = "file")
drain :: proc(t: ^Transport) -> bool {
	r := &t.uring
	q := &r.rx
	if !r.armed { return true }
	q_push(q, {opcode = OP_ASYNC_CANCEL, addr = TAG_RECV, user_data = TAG_CANCEL})
	cancelled := false
	for _ in 0 ..< 4 * int(q.cq_entries) + 16 {
		if !r.armed && cancelled { return true }
		ret := enter(q, 1)
		if ret < 0 && linux.Errno(-ret) != .EINTR && linux.Errno(-ret) != .EAGAIN { break }
		head := q.cq_head^
		tail := intrinsics.atomic_load_explicit(q.cq_tail, .Acquire)
		for ; head != tail; head += 1 {
			c := q.cqes[head & q.cq_mask]
			if c.user_data == TAG_CANCEL { cancelled = true }
			if c.user_data == TAG_RECV && c.flags & CQE_F_MORE == 0 { r.armed = false }
		}
		intrinsics.atomic_store_explicit(q.cq_head, head, .Release)
	}
	if !r.armed && cancelled { return true }
	logf(t.log, .Error, "wire: io_uring: the multishot receive did not end when cancelled; its buffers are leaked")
	return false
}

// Frees the rings, the buffer ring and (when drained) the pool. Returns false if the multishot
// could not be drained, in which case the pool and buffer ring are leaked rather than freed under
// the kernel.
@(private)
uring_teardown :: proc(t: ^Transport) -> bool {
	r := &t.uring
	a := t.allocator
	ok := true
	if r.open {
		ok = drain(t)
		if r.registered && ok {
			reg := Buf_Reg{}
			linux.syscall(linux.SYS_io_uring_register, r.rx.fd, UNREGISTER_PBUF_RING, &reg, 1)
		}
		q_close(&r.rx)
		q_close(&r.tx)
	}
	if ok {
		if r.bring_len > 0 { linux.munmap(r.bring, r.bring_len) }
		mem.free_bytes(r.pool, a)
	}
	delete(r.held, a)
	delete(r.tres, a)
	r^ = {}
	return ok
}

@(private)
uring_close :: proc(t: ^Transport) {
	uring_teardown(t)
	udp_close(t)
}
