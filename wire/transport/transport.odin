package transport

import "core:fmt"
import "core:mem"

// The datagram layer under every endpoint: a backend chosen by an enum, behind tx_begin /
// send_batch / recv_batch / recv_done / close, each a switch on the backend.
//
//   .Udp   a non-blocking UDP socket from core:net, sent and received in batches with sendmmsg
//          and recvmmsg, with UDP_SEGMENT (GSO) and UDP_GRO when the kernel has them.
//   .Ring  an in-process pair of SPSC rings over a shared slot pool, for a host who also plays
//          and for tests: no socket, and no copy, as the sender writes into the slot the receiver
//          reads.
//
//   .Uring the .Udp socket, received through one io_uring multishot RECVMSG over a provided
//          buffer ring (transport_uring_linux.odin); sends are the .Udp backend's sendmmsg. Linux
//          6.1 or later; any setup step it cannot take logs an error and the transport opens as
//          .Udp on the same socket.
//
// The conditioner (conditioner.odin), when configured, sits on send for either backend: it drops,
// delays, jitters and duplicates datagrams from a seeded generator. It copies, so the Ring backend
// is no longer copy-free with it on.
//
// No clock is read here: every call that can move time takes now_ns. One transport is used from
// one thread; for .Uring it must be the thread that opened it (the ring is bound to it).

Backend :: enum u8 {
	Udp,
	Ring,
	Uring,
	Shared, // sends through another transport (Config.parent) and receives nothing: a second endpoint on one socket
}

MTU_DEFAULT :: 1200
MTU_MAX :: 1472 // the largest UDP payload in a 1500-byte IPv4 frame
GSO_MAX_SEGMENTS :: 64 // UDP_MAX_SEGMENTS in the kernel
GSO_MAX_BYTES :: 65000 // under the 64 KiB IP datagram, with headers
SOCK_BUF_DEFAULT :: 4 << 20 // a 30 Hz server tick to 64 clients fits several times over
GRO_SLOT_BYTES :: 65536

// An IPv4 or IPv6 address and port. For the Ring backend the address is the zero value.
Addr :: struct {
	ip:   [16]u8, // IPv4 in the first 4 bytes
	port: u16,
	v6:   bool,
}

addr4 :: proc "contextless" (a, b, c, d: u8, port: u16) -> Addr {
	return {ip = {0 = a, 1 = b, 2 = c, 3 = d}, port = port}
}

// An IPv4 address that a socket for both families names ::ffff:a.b.c.d (dial_addr), as plain IPv4;
// any other as it is.
unmapped :: proc "contextless" (a: Addr) -> Addr {
	head := [12]u8{10 = 0xff, 11 = 0xff}
	for b, i in head { if !a.v6 || a.ip[i] != b { return a } }
	return addr4(a.ip[12], a.ip[13], a.ip[14], a.ip[15], a.port)
}

// One of this machine's own addresses: the one a datagram came to, or the one to send it from. The
// zero value leaves the choice to the kernel, which takes the address of the route it sends on.
Local :: struct {
	ip:    [16]u8, // IPv4 in the first 4 bytes
	iface: i32, // the interface's index for an IPv6 link-local address, which needs it; 0 for others
	v6:    bool,
}

// One datagram: `buf` is the whole slot, `len` the bytes in use.
Datagram :: struct {
	buf:   []u8,
	len:   int,
	addr:  Addr,
	slot:  i32, // the Ring pool slot this buffer is, or -1
	local: Local, // received: where it came to, with Config.report_local; sent: where it leaves from
}

Log_Level :: enum u8 {
	Warning,
	Error,
	Info, // once per process at most: a choice made at open, such as the cipher Auto took
}

// Where wire's few messages go: a fallback taken at open, a bound reached. Malformed packets are
// counted in stats, never logged; the first truncated datagram is. nil drops the messages.
Log_Proc :: #type proc(level: Log_Level, msg: string)

Config :: struct {
	backend:  Backend,
	mtu:      int, // largest datagram to send, 0 for MTU_DEFAULT; up to MTU_MAX is received whatever it is (.Ring: both sides need the same)
	tx_slots: int, // datagrams one send_batch can take, 0 for 64
	rx_slots: int, // datagrams (or GRO buffers) one recv_batch can take, 0 for 64
	// .Udp
	bind:     Addr,
	gso:      bool, // use UDP_SEGMENT when the kernel has it
	gro:      bool, // use UDP_GRO when the kernel has it: each rx slot is then GRO_SLOT_BYTES
	// With a wildcard bind (0.0.0.0 or ::), put the address each datagram came to in its local, so
	// that the answer can leave from there. Without it, on a machine with several addresses, the
	// kernel may answer from another one, which the peer does not know. A server wants this; a client
	// does not, as it must follow the machine to a new network.
	report_local: bool,
	sock_buf: int, // SO_RCVBUF and SO_SNDBUF to ask for, 0 for SOCK_BUF_DEFAULT; the kernel caps it at net.core.rmem_max / wmem_max
	// .Ring
	link:     ^Ring_Link,
	side:     int, // 0 or 1
	// .Shared: open for as long as this one is, on the same thread, and not .Shared itself. It does the
	// receiving, so its owner hands over what is for this one (endpoint.feed). Its conditioner applies.
	parent:   ^Transport,
	// either
	cond:     Conditioner_Config,
	log:      Log_Proc,
}

Stats :: struct {
	tx_datagrams: int,
	tx_bytes:     int,
	tx_dropped:   int, // refused by the kernel or a full ring
	tx_calls:     int, // sendmmsg calls, or ring batches
	gso_batches:  int, // sendmmsg entries that carried more than one segment
	rx_datagrams: int,
	rx_bytes:     int,
	rx_truncated: int, // longer than the receive buffer, so dropped; the first is logged
	rx_port0:     int, // received buffers dropped: source port 0, which the kernel sends nothing to
	rx_calls:     int,
	gro_batches:  int, // received buffers the kernel had coalesced
	cond_dropped: int, // lost by the conditioner, or its queue full
	cond_duped:   int,
	rx_rearms:    int, // .Uring: multishot receives armed again after the kernel ended one
	rx_nobufs:    int, // .Uring: multishot receives the kernel ended with every buffer held (ENOBUFS)
	rx_malformed: [Rx_Malformed]int, // .Uring: receive completions dropped, by cause
}

// Why a receive completion was dropped as malformed.
Rx_Malformed :: enum u8 {
	Short, // res outside the buffer, or too small for the recvmsg header
	Buffer, // no buffer id, or one out of range
	Name, // the address longer than its area, or too short for its family
	Family, // neither AF_INET nor AF_INET6
	Control, // control data longer than its area, cut short, or a message past its end
}


Transport :: struct {
	backend:   Backend,
	mtu:       int,
	log:       Log_Proc,
	allocator: mem.Allocator,
	tx:        []Datagram, // this transport's own tx buffers (Udp, or Ring with the conditioner)
	tx_mem:    []u8,
	rx:        []Datagram, // views returned by recv_batch
	rx_n:      int,
	rx_raw:    int, // what the last recv_batch took off the socket or ring, dropped datagrams too
	udp:       Udp,
	ring:      Ring_End,
	uring:     Uring,
	parent:    ^Transport, // .Shared
	cond:      Conditioner,
	stats:     Stats,
}

open :: proc(t: ^Transport, cfg: Config, allocator: mem.Allocator) -> bool {
	t^ = {}
	t.backend, t.log, t.allocator = cfg.backend, cfg.log, allocator
	t.mtu = cfg.mtu if cfg.mtu > 0 else MTU_DEFAULT
	if t.mtu < 64 || t.mtu > MTU_MAX {
		logf(t.log, .Error, "wire: transport.open: mtu %d, not 64 to %d", t.mtu, MTU_MAX)
		return false
	}
	ntx := cfg.tx_slots if cfg.tx_slots > 0 else 64
	nrx := cfg.rx_slots if cfg.rx_slots > 0 else 64
	err: mem.Allocator_Error
	if t.tx, err = make([]Datagram, ntx, allocator); err != nil { return oom(t) }
	if t.tx_mem, err = make([]u8, ntx * t.mtu, allocator); err != nil { return oom(t) }
	for &d, i in t.tx { d = {buf = t.tx_mem[i * t.mtu:][:t.mtu], slot = -1} }
	if cfg.cond.enabled && !cond_init(&t.cond, cfg.cond, t.mtu, len(t.tx), allocator) { return oom(t) }
	ok := false
	switch t.backend {
	case .Udp:  ok = udp_open(t, cfg, nrx)
	case .Ring: ok = ring_open(t, cfg, nrx)
	case .Uring: ok = uring_open(t, cfg, nrx)
	case .Shared: ok = shared_open(t, cfg)
	}
	if !ok { close(t) }
	return ok
}

// An allocation failed in open: logs it. Returns false, for open to return.
@(private)
oom :: proc(t: ^Transport) -> bool {
	logf(t.log, .Error, "wire: transport.open: out of memory")
	return false
}

close :: proc(t: ^Transport) {
	switch t.backend {
	case .Udp:  udp_close(t)
	case .Ring: ring_close(t)
	case .Uring: uring_close(t)
	case .Shared: t.parent = nil
	}
	cond_destroy(&t.cond, t.allocator)
	delete(t.tx, t.allocator)
	delete(t.tx_mem, t.allocator)
	delete(t.rx, t.allocator)
	t.tx, t.tx_mem, t.rx = nil, nil, nil
}

// Up to `n` writable datagrams, each with a buffer of mtu bytes: fill buf, len and addr, then send
// a prefix of them with send_batch. The slots are the transport's until send_batch.
tx_begin :: proc(t: ^Transport, n: int) -> []Datagram {
	if t.backend == .Ring && !t.cond.enabled { return ring_tx_begin(t, n) }
	return t.tx[:min(n, len(t.tx))]
}

// Sends the first `k` datagrams of the last tx_begin. Returns how many left (or, with the
// conditioner, were queued); the rest are dropped and counted.
// never: memory
send_batch :: proc(t: ^Transport, k: int, now_ns: i64) -> int {
	if t.backend == .Shared { return shared_send(t, t.tx[:k], now_ns) }
	return send_datagrams(t, t.ring.held[:k] if t.backend == .Ring && !t.cond.enabled else t.tx[:k], now_ns)
}

@(private)
send_datagrams :: #force_inline proc(t: ^Transport, dgs: []Datagram, now_ns: i64) -> int {
	if t.cond.enabled {
		queued := cond_push(&t.cond, dgs, now_ns, &t.stats)
		cond_flush(t, now_ns)
		return queued
	}
	return backend_send(t, dgs)
}

@(private)
shared_open :: proc(t: ^Transport, cfg: Config) -> bool {
	why := ""
	switch p := cfg.parent; true {
	case p == nil: why = "it has no parent"
	case p.backend == .Shared: why = "its parent is .Shared too"
	case len(p.tx) == 0: why = "its parent is not open"
	case t.mtu > p.mtu: why = "its mtu is larger than its parent's"
	case cfg.cond.enabled: why = "its parent's conditioner applies, not one of its own"
	}
	if why != "" {
		logf(t.log, .Error, "wire: transport.open: a .Shared transport did not open: %s", why)
		return false
	}
	t.parent = cfg.parent
	return true
}

// From this transport's own buffers: the parent's may hold a batch its owner has not sent yet.
@(private)
shared_send :: proc(t: ^Transport, dgs: []Datagram, now_ns: i64) -> int {
	sent := 0
	for at := 0; at < len(dgs); at += len(t.parent.tx) {
		sent += send_datagrams(t.parent, dgs[at:min(at + len(t.parent.tx), len(dgs))], now_ns)
	}
	for d in dgs { t.stats.tx_bytes += d.len }
	t.stats.tx_datagrams += sent
	t.stats.tx_dropped += len(dgs) - sent
	t.stats.tx_calls += 1
	return sent
}

// The datagrams that arrived, valid until recv_done. Runs a conditioner's due deliveries first.
// A batch can be empty with more waiting: empty, truncated and malformed datagrams are dropped
// here. Only rx_raw == 0 means nothing is left. Call recv_done after an empty batch too: .Uring
// holds a buffer for each dropped datagram until then.
// never: memory
recv_batch :: proc(t: ^Transport, now_ns: i64) -> []Datagram {
	if t.cond.enabled { cond_flush(t, now_ns) }
	t.rx_raw = 0
	switch t.backend {
	case .Udp:  t.rx_n = udp_recv(t)
	case .Ring: t.rx_n = ring_recv(t); t.rx_raw = t.rx_n
	case .Uring: t.rx_n = uring_recv(t)
	case .Shared: t.rx_n = 0
	}
	return t.rx[:t.rx_n]
}

// Hands the buffers of the last recv_batch back.
recv_done :: proc(t: ^Transport) {
	#partial switch t.backend {
	case .Ring:  ring_recv_done(t)
	case .Uring: uring_recv_done(t)
	}
	t.rx_n = 0
}

@(private)
backend_send :: proc(t: ^Transport, dgs: []Datagram) -> int {
	switch t.backend {
	case .Udp:  return udp_send(t, dgs)
	case .Ring: return ring_send(t, dgs)
	case .Uring:
		if !thread_ok(t) {
			tx_count(t, nil, len(dgs))
			return 0
		}
		return udp_send(t, dgs)
	case .Shared: // send_batch takes shared_send, and a parent is never .Shared
	}
	return 0
}

logf :: proc(log: Log_Proc, level: Log_Level, format: string, args: ..any) {
	if log == nil { return }
	buf: [512]u8
	log(level, fmt.bprintf(buf[:], format, ..args))
}

// What kernel_queue reads. queued and limit are in the kernel's own accounting: each datagram
// costs its buffer's truesize (several hundred bytes over its payload), and limit is twice the
// SO_RCVBUF asked for. A datagram that arrives with queued past limit is dropped and counted.
Kernel_Queue :: struct {
	drops:  int, // datagrams dropped since the socket opened, its queue full
	queued: int, // bytes queued
	limit:  int, // the queue's limit in bytes
}

// Counts a datagram longer than its receive buffer, and logs the first.
@(private)
rx_truncated :: proc(t: ^Transport) {
	if t.stats.rx_truncated == 0 {
		logf(t.log, .Warning, "wire: dropped a datagram of more than %d bytes: the sender's mtu is too large; later ones only count in stats.rx_truncated", t.udp.rslot)
	}
	t.stats.rx_truncated += 1
}

// Counts sent (the datagrams that left) out of n tried.
@(private)
tx_count :: proc(t: ^Transport, sent: []Datagram, n: int) {
	bytes := 0
	for d in sent { bytes += d.len }
	t.stats.tx_datagrams += len(sent)
	t.stats.tx_bytes += bytes
	t.stats.tx_dropped += n - len(sent)
}
