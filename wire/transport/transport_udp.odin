#+build linux
package transport

import "core:mem"
import "core:net"
import "core:sys/linux"

// The Udp backend. Batches go through sendmmsg and recvmmsg, called as raw syscalls
// (linux.SYS_sendmmsg 307, linux.SYS_recvmmsg 299) since core:sys/linux has no wrappers.
//
// GSO (UDP_SEGMENT): consecutive datagrams to one address, all of one size except a shorter last
// one, at most GSO_MAX_SEGMENTS of them and GSO_MAX_BYTES in all, go as one sendmmsg entry whose
// control message names the segment size; the kernel cuts it into datagrams.
// GRO (UDP_GRO): the kernel may hand several datagrams from one sender as one buffer with the
// segment size in a control message; recv_batch splits it back. With GRO on, each of the rx_slots
// receive buffers is GRO_SLOT_BYTES (64 KiB), so the receive pool costs rx_slots * 64 KiB (4 MiB
// at the default 64), against rx_slots * mtu without it.
//
// Config.report_local (IP_PKTINFO, IPV6_RECVPKTINFO): a control message on each receive names the
// address the datagram came to, and the same one on a send sets the address it leaves from.
//
// GSO and GRO are probed at open with setsockopt. A kernel without one logs a warning once and the
// transport goes on without it. A GSO send the kernel refuses (EIO, as on a device without
// checksum offload) turns GSO off with a warning, and the batch is sent again without it.

@(private)
Udp :: struct {
	sock:   net.UDP_Socket,
	fd:     linux.Fd,
	opened: bool,
	gso:    bool,
	gro:    bool,
	local:  Addr,
	rcvbuf: int, // what the kernel granted (it reports double the request, for its own overhead)
	sndbuf: int,
	smsg:   []linux.MMsg_Hdr,
	sname:  []linux.Sock_Addr_Any,
	siov:   []linux.IO_Vec,
	sctrl:  []u8,
	scount: []int, // datagrams in each sendmmsg entry
	rmsg:   []linux.MMsg_Hdr,
	rname:  []linux.Sock_Addr_Any,
	riov:   []linux.IO_Vec,
	rctrl:  []u8,
	rmem:   []u8,
	rslot:  int, // bytes one receive may fill
	rstride: int, // bytes between receive buffers in rmem
	rpool:  []u8, // the allocation rmem lies in (rmem itself, or the Uring backend's buffer pool)
}

@(private) CTRL_SEGMENT :: 24 // CMSG_SPACE of a segment size: UDP_SEGMENT's u16 or UDP_GRO's int
@(private) CTRL_PKTINFO :: 40 // CMSG_SPACE of a Pktinfo6, and more than a Pktinfo4 needs
@(private) CTRL_SEND :: CTRL_SEGMENT + CTRL_PKTINFO
@(private) CTRL_RECV :: CTRL_SEGMENT + CTRL_PKTINFO // the kernel cuts what does not fit
@(private) SOL_UDP :: 17
@(private) UDP_SEGMENT :: 103
@(private) UDP_GRO :: 104
@(private) SOL_IPV4 :: 0
@(private) IP_PKTINFO :: 8 // the option and the control message
@(private) SOL_IPV6 :: 41
@(private) IPV6_V6ONLY :: 26
@(private) IPV6_RECVPKTINFO :: 49 // the option
@(private) IPV6_PKTINFO :: 50 // the control message
@(private) MSG_DONTWAIT :: 0x40

@(private)
Cmsg :: struct {
	len:   u64,
	level: i32,
	type:  i32,
}

@(private)
Pktinfo4 :: struct { // struct in_pktinfo
	iface:    i32,
	spec_dst: [4]u8, // received: the local address, a real one even for a broadcast; sent: the source
	addr:     [4]u8, // received: the header's destination
}

@(private)
Pktinfo6 :: struct { // struct in6_pktinfo
	addr:  [16]u8,
	iface: i32,
}
#assert(size_of(Cmsg) == 16)
#assert((size_of(Cmsg) + size_of(i32) + 7) &~ 7 == CTRL_SEGMENT)
#assert((size_of(Cmsg) + size_of(Pktinfo6) + 7) &~ 7 == CTRL_PKTINFO)
#assert((size_of(Cmsg) + size_of(Pktinfo4) + 7) &~ 7 <= CTRL_PKTINFO)

// The local address the socket is bound to, its port filled in when bind asked for port 0.
local :: proc(t: ^Transport) -> Addr {
	return t.udp.local
}

// The address to send to so that answers come back from it: a itself, or for an IPv4 address on an
// IPv6 socket its mapped form (::ffff:a.b.c.d), which is how the kernel names the sender. ok is
// false, with an error logged, when this socket cannot reach a at all.
dial_addr :: proc(t: ^Transport, a: Addr) -> (to: Addr, ok: bool) {
	why: string
	if to, why = reach(t, a); why != "" { logf(t.log, .Error, "wire: cannot dial %s", why) }
	return to, why == ""
}

// dial_addr without the error: `why` is empty, or says what cannot be dialed.
@(require_results)
reach :: proc(t: ^Transport, a: Addr) -> (to: Addr, why: string) {
	if t.backend == .Shared { return reach(t.parent, a) }
	u := &t.udp
	if !u.opened { return a, "" } // the Ring has no addresses
	if a.v6 && link_local(a.ip) { return {}, "an IPv6 link-local address (fe80::/10): Addr does not say on which interface" }
	if a.v6 == u.local.v6 { return a, "" }
	if a.v6 { return {}, "an IPv6 address from a socket bound to an IPv4 one; bind an IPv6 address, or :: for both" }
	only, n: i32 = 1, size_of(i32)
	linux.syscall(linux.SYS_getsockopt, u.fd, uintptr(SOL_IPV6), uintptr(IPV6_V6ONLY), &only, &n)
	if only != 0 || u.local.ip != {} { return {}, "an IPv4 address from this IPv6 socket; bind :: with net.ipv6.bindv6only off, or an IPv4 address" }
	return {ip = {10 = 0xff, 11 = 0xff, 12 = a.ip[0], 13 = a.ip[1], 14 = a.ip[2], 15 = a.ip[3]}, port = a.port, v6 = true}, ""
}

// The address of this socket on the machine's own network, as other machines there reach it: the one
// the route to `to` leaves from, with the socket's port. Asks the kernel and sends nothing. `to` is as
// dial_addr gives it. False when there is no route.
@(require_results)
route_from :: proc(t: ^Transport, to: Addr) -> (a: Addr, ok: bool) {
	if t.backend == .Shared { return route_from(t.parent, to) }
	if !t.udp.opened { return }
	if t.udp.local.ip != {} { return unmapped(t.udp.local), true }
	fd, err := linux.socket(.INET6 if to.v6 else .INET, .DGRAM, {.CLOEXEC}, .UDP)
	if err != .NONE { return }
	defer linux.close(fd)
	sa: linux.Sock_Addr_Any
	sockaddr_of(&sa, to)
	if to.v6 { err = linux.connect(fd, &sa.ipv6) } else { err = linux.connect(fd, &sa.ipv4) }
	if err != .NONE || linux.getsockname(fd, &sa) != .NONE { return }
	a = unmapped(addr_of_sockaddr(&sa))
	a.port = t.udp.local.port
	return a, true
}

// Waits for datagrams on several transports at once. .Udp only: a .Uring socket's go to its ring.
Wait_Set :: struct {
	fds: []linux.Poll_Fd,
}

@(require_results)
wait_open :: proc(w: ^Wait_Set, n: int, allocator: mem.Allocator) -> bool {
	fds, err := make([]linux.Poll_Fd, n, allocator)
	if err != nil { return false }
	for &f in fds { f.fd = -1 } // which poll passes over
	w.fds = fds
	return true
}

wait_close :: proc(w: ^Wait_Set, allocator: mem.Allocator) {
	delete(w.fds, allocator)
	w.fds = nil
}

// Puts t in place i. It stays there until another takes the place or the set closes.
wait_put :: proc(w: ^Wait_Set, i: int, t: ^Transport) {
	assert(t.backend == .Udp && t.udp.opened)
	w.fds[i] = {fd = t.udp.fd, events = {.IN}}
}

// Waits until one of them has something, at most timeout_ms: 0 only looks. wait_ready then tells which.
wait :: proc(w: ^Wait_Set, timeout_ms: int) {
	assert(timeout_ms >= 0 && timeout_ms <= int(max(i32)))
	// Any error, an interrupting signal too: as if all have something, which costs a look at each.
	if _, err := linux.poll(w.fds, i32(timeout_ms)); err != .NONE { for &f in w.fds { f.revents = {.IN} } }
}

wait_ready :: proc(w: ^Wait_Set, i: int) -> bool { return w.fds[i].revents != {} }

// The socket's receive queue as the kernel counts it (SO_MEMINFO), on .Udp and .Uring; all zero on
// the Ring. ok is false when the kernel refuses. One system call: read it for stats, not every tick.
kernel_queue :: proc(t: ^Transport) -> (q: Kernel_Queue, ok: bool) {
	if !t.udp.opened { return {}, true }
	SO_MEMINFO :: 55
	SK_MEMINFO_VARS :: 9
	SK_MEMINFO_RMEM_ALLOC :: 0
	SK_MEMINFO_RCVBUF :: 1
	SK_MEMINFO_DROPS :: 8
	v: [SK_MEMINFO_VARS]u32
	n := i32(size_of(v))
	ret := linux.syscall(linux.SYS_getsockopt, t.udp.fd, uintptr(linux.SOL_SOCKET), uintptr(SO_MEMINFO), &v, &n)
	if ret != 0 || n != size_of(v) { return {}, false }
	return {drops = int(v[SK_MEMINFO_DROPS]), queued = int(v[SK_MEMINFO_RMEM_ALLOC]), limit = int(v[SK_MEMINFO_RCVBUF])}, true
}

// core:sys/linux getsockopt_sock takes ^$T with T a pointer and passes size_of(T), so it cannot
// read an int option; this reads one with the raw syscall. -1 when the kernel refuses.
@(private = "file")
sock_int :: proc(fd: linux.Fd, opt: linux.Socket_Option) -> int {
	v, n: i32 = 0, size_of(i32)
	ret := linux.syscall(linux.SYS_getsockopt, fd, uintptr(linux.SOL_SOCKET), uintptr(opt), &v, &n)
	return int(v) if ret == 0 else -1
}

@(private)
udp_open :: proc(t: ^Transport, cfg: Config, nrx: int) -> bool {
	return udp_socket_open(t, cfg) && udp_tx_alloc(t) && udp_rx_alloc(t, nrx, nil, 0, 0)
}

// The socket, bound and non-blocking, with its buffer sizes and the GSO and GRO probes. Shared by
// the Udp and Uring backends.
@(private)
udp_socket_open :: proc(t: ^Transport, cfg: Config) -> bool {
	u := &t.udp
	address: net.Address = net.IP4_Address{cfg.bind.ip[0], cfg.bind.ip[1], cfg.bind.ip[2], cfg.bind.ip[3]}
	if cfg.bind.v6 { address = transmute(net.IP6_Address)cfg.bind.ip }
	sock, err := net.make_bound_udp_socket(address, int(cfg.bind.port))
	if err != nil {
		logf(t.log, .Error, "wire: transport.open: cannot bind UDP port %d: %v", cfg.bind.port, err)
		return false
	}
	u.sock, u.fd, u.opened = sock, linux.Fd(sock), true
	if net.set_blocking(sock, false) != nil {
		logf(t.log, .Error, "wire: transport.open: cannot make the socket non-blocking")
		return false
	}
	if ep, e := net.bound_endpoint(sock); e == nil { u.local = addr_of_endpoint(ep) }
	want := i32(cfg.sock_buf if cfg.sock_buf > 0 else SOCK_BUF_DEFAULT)
	if e := linux.setsockopt(u.fd, linux.SOL_SOCKET, linux.Socket_Option.RCVBUF, &want); e != .NONE {
		logf(t.log, .Warning, "wire: cannot set the socket's receive buffer to %d bytes: %v", want, e)
	}
	if e := linux.setsockopt(u.fd, linux.SOL_SOCKET, linux.Socket_Option.SNDBUF, &want); e != .NONE {
		logf(t.log, .Warning, "wire: cannot set the socket's send buffer to %d bytes: %v", want, e)
	}
	u.rcvbuf = sock_int(u.fd, .RCVBUF)
	u.sndbuf = sock_int(u.fd, .SNDBUF)
	// Past net.core.rmem_max (wmem_max) the kernel grants less, without an error. The FORCE
	// options go past it with CAP_NET_ADMIN; without it they fail and the capped size stays.
	if u.rcvbuf < 2 * int(want) {
		linux.setsockopt(u.fd, linux.SOL_SOCKET, linux.Socket_Option.RCVBUFFORCE, &want)
		u.rcvbuf = sock_int(u.fd, .RCVBUF)
	}
	if u.sndbuf < 2 * int(want) {
		linux.setsockopt(u.fd, linux.SOL_SOCKET, linux.Socket_Option.SNDBUFFORCE, &want)
		u.sndbuf = sock_int(u.fd, .SNDBUF)
	}
	if cfg.sock_buf > 0 && u.rcvbuf < 2 * int(want) {
		logf(t.log, .Warning, "wire: asked for a %d-byte socket receive buffer, the kernel granted %d (net.core.rmem_max caps it; raising it past needs CAP_NET_ADMIN)", want, u.rcvbuf / 2)
	}
	if cfg.gso {
		zero: i32 = 0
		if linux.setsockopt(u.fd, linux.SOL_UDP, linux.Socket_UDP_Option.SEGMENT, &zero) == .NONE {
			u.gso = true
		} else {
			logf(t.log, .Warning, "wire: the kernel has no UDP_SEGMENT (GSO); sending one datagram per sendmmsg entry")
		}
	}
	if cfg.gro {
		one: i32 = 1
		if linux.setsockopt(u.fd, linux.SOL_UDP, linux.Socket_UDP_Option.GRO, &one) == .NONE {
			u.gro = true
		} else {
			logf(t.log, .Warning, "wire: the kernel has no UDP_GRO; receiving one datagram per buffer")
		}
	}
	if cfg.report_local && cfg.bind.ip == {} {
		level, opt := SOL_IPV4, IP_PKTINFO
		if cfg.bind.v6 { level, opt = SOL_IPV6, IPV6_RECVPKTINFO } // IPv4 datagrams too, as ::ffff:a.b.c.d
		one: i32 = 1
		if ret := linux.syscall(linux.SYS_setsockopt, u.fd, uintptr(level), uintptr(opt), &one, uintptr(size_of(one))); ret != 0 {
			logf(t.log, .Warning, "wire: cannot learn which local address a datagram came to: %v; on a machine with several addresses, answers may leave from another", linux.Errno(-ret))
		}
	}
	// Not t.mtu: that limits what this side sends, and the peer may have a larger one.
	u.rslot = GRO_SLOT_BYTES if u.gro else MTU_MAX
	return true
}

// The sendmmsg arrays, one entry per tx slot. The Uring backend builds the same msghdrs.
@(private)
udp_tx_alloc :: proc(t: ^Transport) -> bool {
	u := &t.udp
	ntx := len(t.tx)
	e: mem.Allocator_Error
	a := t.allocator
	if u.smsg, e = make([]linux.MMsg_Hdr, ntx, a); e != nil { return oom(t) }
	if u.sname, e = make([]linux.Sock_Addr_Any, ntx, a); e != nil { return oom(t) }
	if u.siov, e = make([]linux.IO_Vec, ntx, a); e != nil { return oom(t) }
	if u.sctrl, e = make([]u8, ntx * CTRL_SEND, a); e != nil { return oom(t) }
	if u.scount, e = make([]int, ntx, a); e != nil { return oom(t) }
	return true
}

// The recvmmsg arrays for nrx buffers. pool nil allocates rmem (nrx * rslot bytes); otherwise the
// buffers are in pool from byte off, stride bytes apart, each taking rslot bytes (the Uring
// backend's buffer pool, once the kernel can no longer write to it), and this backend frees pool at
// close. Allocates t.rx if it is too small.
@(private)
udp_rx_alloc :: proc(t: ^Transport, nrx: int, pool: []u8, off, stride: int) -> bool {
	u := &t.udp
	e: mem.Allocator_Error
	a := t.allocator
	if u.rmsg, e = make([]linux.MMsg_Hdr, nrx, a); e != nil { return oom(t) }
	if u.rname, e = make([]linux.Sock_Addr_Any, nrx, a); e != nil { return oom(t) }
	if u.riov, e = make([]linux.IO_Vec, nrx, a); e != nil { return oom(t) }
	if u.rctrl, e = make([]u8, nrx * CTRL_RECV, a); e != nil { return oom(t) }
	if pool == nil {
		if u.rmem, e = make([]u8, nrx * u.rslot, a); e != nil { return oom(t) }
		u.rstride, u.rpool = u.rslot, u.rmem
	} else {
		assert(stride >= u.rslot && len(pool) >= off + (nrx - 1) * stride + u.rslot)
		u.rmem, u.rstride, u.rpool = pool[off:], stride, pool
	}
	views := nrx * (GSO_MAX_SEGMENTS if u.gro else 1)
	if len(t.rx) < views {
		delete(t.rx, a)
		if t.rx, e = make([]Datagram, views, a); e != nil { return oom(t) }
	}
	for j in 0 ..< nrx { u.riov[j] = {base = raw_data(u.rmem[j * u.rstride:]), len = uint(u.rslot)} }
	return true
}

@(private)
udp_close :: proc(t: ^Transport) {
	u := &t.udp
	if u.opened { net.close(u.sock) }
	a := t.allocator
	delete(u.smsg, a); delete(u.sname, a); delete(u.siov, a); delete(u.sctrl, a); delete(u.scount, a)
	delete(u.rmsg, a); delete(u.rname, a); delete(u.riov, a); delete(u.rctrl, a)
	delete(u.rpool, a)
	u^ = {}
}

// Sends dgs in order; returns how many left. An entry the kernel refuses for itself (an address it
// cannot send to: port 0, a broadcast address, no route, a firewall rule) is dropped alone, and the
// rest still goes; a GSO run is first tried again one datagram at a time. A full socket buffer drops
// the rest.
@(private)
udp_send :: proc(t: ^Transport, dgs: []Datagram) -> int {
	u := &t.udp
	m := udp_build(t, dgs)
	sent, done, pos := 0, 0, 0 // entry done starts at dgs[pos]
	for done < m {
		vlen := m - done
		r: int
		if udp_send_fault.errno != .NONE && udp_send_fault.after == 0 {
			r = -int(udp_send_fault.errno)
			udp_send_fault = {}
		} else {
			if udp_send_fault.errno != .NONE {
				vlen = min(vlen, udp_send_fault.after)
				udp_send_fault.after = 0
			}
			r = linux.syscall(linux.SYS_sendmmsg, uintptr(u.fd), &u.smsg[done], uintptr(vlen), uintptr(MSG_DONTWAIT))
		}
		t.stats.tx_calls += 1
		if r < 0 {
			if linux.Errno(-r) == .EIO && u.gso && u.scount[done] > 1 {
				gso_refused(t)
				return sent + udp_send(t, dgs[pos:])
			}
			#partial switch linux.Errno(-r) {
			case .EAGAIN, .ENOBUFS: // no room: the rest is lost
				tx_count(t, nil, len(dgs) - pos)
				return sent
			}
			n := u.scount[done]
			if n > 1 {
				k, full := udp_send_singly(t, done, dgs[pos:pos + n])
				sent += k
				if full {
					tx_count(t, nil, len(dgs) - pos - n)
					return sent
				}
			} else {
				tx_count(t, nil, 1)
			}
			pos += n
			done += 1
			continue
		}
		n := 0
		for k in done ..< done + r { n += u.scount[k] }
		tx_count(t, dgs[pos:pos + n], n)
		sent += n
		pos += n
		done += r
	}
	return sent
}

// Sends the datagrams of entry j, a GSO run the kernel refused, one at a time: it refuses a run whose
// datagrams are over the path's MTU, where it would send each alone in IP fragments. If the first is
// refused too, the address is at fault and the run is dropped. Returns how many left; full is true
// when the socket buffer took no more. Counts them all.
@(private)
udp_send_singly :: proc(t: ^Transport, j: int, run: []Datagram) -> (sent: int, full: bool) {
	u := &t.udp
	h := u.smsg[j].hdr
	iov := h.iov
	assert(len(iov) == len(run) && len(h.control) >= CTRL_SEGMENT)
	h.control = h.control[CTRL_SEGMENT:] // the address to leave from, if any, stays
	for i in 0 ..< len(run) {
		h.iov = iov[i:i + 1]
		r := linux.syscall(linux.SYS_sendmsg, uintptr(u.fd), &h, uintptr(MSG_DONTWAIT))
		t.stats.tx_calls += 1
		if r >= 0 {
			tx_count(t, run[i:i + 1], 1)
			sent += 1
			continue
		}
		#partial switch linux.Errno(-r) {
		case .EAGAIN, .ENOBUFS:
			tx_count(t, nil, len(run) - i)
			return sent, true
		}
		if i == 0 {
			tx_count(t, nil, len(run))
			return 0, false
		}
		tx_count(t, nil, 1)
	}
	return sent, false
}

// Tests only: makes a send fail as a full socket buffer would, which loopback cannot do (it frees
// the sender's buffer space as it delivers). The next sendmmsg carries at most `after` entries, and
// the call after it fails with errno, without a system call; with after 0 the next call fails.
// Disarms once it fires. Per thread, so tests running alongside never see it.
@(private, thread_local)
udp_send_fault: struct {
	errno: linux.Errno,
	after: int,
}

// A GSO send the kernel refused (EIO): GSO goes off for good.
@(private)
gso_refused :: proc(t: ^Transport) {
	logf(t.log, .Warning, "wire: the kernel refused a GSO send (EIO); sending without UDP_SEGMENT")
	t.udp.gso = false
}

// Fills one msghdr per datagram, or per GSO run between one pair of addresses, in u.smsg; u.scount[j] is the
// datagrams entry j carries. Returns the entries.
@(private)
udp_build :: proc(t: ^Transport, dgs: []Datagram) -> int {
	u := &t.udp
	m, i := 0, 0
	for i < len(dgs) {
		start := i
		seg := dgs[i].len
		total := seg
		i += 1
		if u.gso {
			for i < len(dgs) && i - start < GSO_MAX_SEGMENTS && dgs[i].addr == dgs[start].addr && dgs[i].local == dgs[start].local &&
			    dgs[i].len <= seg && dgs[i].len > 0 && total + dgs[i].len <= GSO_MAX_BYTES {
				short := dgs[i].len < seg
				total += dgs[i].len
				i += 1
				if short { break } // only the last segment may be shorter
			}
		}
		for j in start ..< i { u.siov[j] = {base = raw_data(dgs[j].buf), len = uint(dgs[j].len)} }
		namelen := sockaddr_of(&u.sname[m], dgs[start].addr)
		h := &u.smsg[m]
		h^ = {}
		h.hdr.name, h.hdr.namelen = &u.sname[m], namelen
		h.hdr.iov = u.siov[start:i]
		run, from := i - start > 1, &dgs[start].local
		if run || from^ != {} {
			ctrl := u.sctrl[m * CTRL_SEND:][:CTRL_SEND]
			used := 0
			if run {
				(^Cmsg)(raw_data(ctrl))^ = {len = size_of(Cmsg) + 2, level = SOL_UDP, type = UDP_SEGMENT}
				(^u16)(&ctrl[size_of(Cmsg)])^ = u16(seg)
				used = CTRL_SEGMENT
				t.stats.gso_batches += 1
			}
			if from^ != {} { used += pktinfo_put(ctrl[used:], from^) }
			h.hdr.control = ctrl[:used]
		}
		u.scount[m] = i - start
		m += 1
	}
	return m
}

@(private)
udp_recv :: proc(t: ^Transport) -> int {
	u := &t.udp
	nrx := len(u.rmsg)
	for j in 0 ..< nrx {
		h := &u.rmsg[j]
		h^ = {}
		h.hdr.name, h.hdr.namelen = &u.rname[j], size_of(linux.Sock_Addr_Any)
		h.hdr.iov = u.riov[j:j + 1]
		h.hdr.control = u.rctrl[j * CTRL_RECV:][:CTRL_RECV]
	}
	r := linux.syscall(linux.SYS_recvmmsg, uintptr(u.fd), &u.rmsg[0], uintptr(nrx), uintptr(MSG_DONTWAIT), uintptr(0))
	t.stats.rx_calls += 1
	if r <= 0 { return 0 }
	t.rx_raw = r
	n := 0
	for j in 0 ..< r {
		h := &u.rmsg[j]
		if .TRUNC in h.hdr.flags { rx_truncated(t); continue }
		size := int(h.len)
		buf := u.rmem[j * u.rstride:][:size]
		addr := addr_of_sockaddr(&u.rname[j])
		seg: int
		to: Local
		if len(h.hdr.control) > 0 { seg, to, _ = cmsg_read(h.hdr.control) } // the kernel set its length
		n = rx_split(t, buf, addr, to, seg, n)
	}
	return n
}

// Writes the control message that makes a datagram leave from l; returns the bytes it takes.
@(private)
pktinfo_put :: proc "contextless" (ctrl: []u8, l: Local) -> int {
	c := (^Cmsg)(raw_data(ctrl))
	if l.v6 {
		c^ = {len = size_of(Cmsg) + size_of(Pktinfo6), level = SOL_IPV6, type = IPV6_PKTINFO}
		(^Pktinfo6)(&ctrl[size_of(Cmsg)])^ = {addr = l.ip, iface = l.iface}
		return (size_of(Cmsg) + size_of(Pktinfo6) + 7) &~ 7
	}
	c^ = {len = size_of(Cmsg) + size_of(Pktinfo4), level = SOL_IPV4, type = IP_PKTINFO}
	(^Pktinfo4)(&ctrl[size_of(Cmsg)])^ = {spec_dst = {l.ip[0], l.ip[1], l.ip[2], l.ip[3]}}
	return (size_of(Cmsg) + size_of(Pktinfo4) + 7) &~ 7
}

// The UDP_GRO segment size in a received control buffer, 0 if there is none, and the address the
// datagram came to, zero if it is not there. ok is false when a control message runs past the buffer
// or is shorter than its header.
@(private)
cmsg_read :: proc "contextless" (ctrl: []u8) -> (seg: int, to: Local, ok: bool) {
	for off := 0; off + size_of(Cmsg) <= len(ctrl); {
		c := (^Cmsg)(&ctrl[off])
		if c.len < size_of(Cmsg) || u64(len(ctrl) - off) < c.len { return 0, {}, false }
		data := int(c.len) - size_of(Cmsg)
		if c.level == SOL_UDP && c.type == UDP_GRO && data >= size_of(i32) {
			seg = int((^i32)(&ctrl[off + size_of(Cmsg)])^)
		} else if c.level == SOL_IPV4 && c.type == IP_PKTINFO && data >= size_of(Pktinfo4) {
			a := (^Pktinfo4)(&ctrl[off + size_of(Cmsg)]).spec_dst
			to = {ip = {0 = a[0], 1 = a[1], 2 = a[2], 3 = a[3]}}
		} else if c.level == SOL_IPV6 && c.type == IPV6_PKTINFO && data >= size_of(Pktinfo6) {
			i := (^Pktinfo6)(&ctrl[off + size_of(Cmsg)])^
			// Nothing can leave from a multicast address (ff00::/8). The interface is kept only where
			// the address means nothing without it, so that the answer may take any other route.
			if i.addr[0] != 0xff {
				to = {ip = i.addr, v6 = true, iface = i.iface if link_local(i.addr) else 0}
			}
		}
		off += (int(c.len) + 7) &~ 7
	}
	return seg, to, true
}

// An IPv6 address in fe80::/10.
@(private)
link_local :: proc "contextless" (ip: [16]u8) -> bool { return ip[0] == 0xfe && ip[1] & 0xc0 == 0x80 }

// Appends the datagrams of one received buffer to t.rx from index n, cut at seg bytes (a GRO
// buffer) or whole; returns the new count. A buffer from port 0, where no answer can go, is dropped.
// requires: 0 <= n && n <= len(t.rx) && len(buf) <= 1 << 30
// wraps: the counters in t.stats
// ensures: 0 <= result && result <= len(t.rx)
@(private)
rx_split :: proc(t: ^Transport, buf: []u8, addr: Addr, to: Local, seg: int, n: int) -> int {
	n := n
	size := len(buf)
	seg := seg
	if addr.port == 0 { t.stats.rx_port0 += 1; return n }
	if seg <= 0 || seg > size { seg = size }
	if seg < size { t.stats.gro_batches += 1 }
	// invariant: 0 <= off && (seg > 0 || size == 0) && seg <= size && 0 <= n && n <= len(t.rx)
	for off := 0; off < size && n < len(t.rx); off += seg {
		l := min(seg, size - off)
		d := &t.rx[n]
		d.buf, d.len, d.slot = buf[off:][:l], l, -1
		d.addr, d.local = addr, to
		t.stats.rx_datagrams += 1
		t.stats.rx_bytes += l
		n += 1
	}
	return n
}

@(private)
sockaddr_of :: proc "contextless" (sa: ^linux.Sock_Addr_Any, a: Addr) -> i32 {
	sa^ = {}
	if a.v6 {
		sa.ipv6 = {sin6_family = .INET6, sin6_port = u16be(a.port), sin6_addr = a.ip}
		return size_of(linux.Sock_Addr_In6)
	}
	sa.ipv4 = {sin_family = .INET, sin_port = u16be(a.port), sin_addr = {a.ip[0], a.ip[1], a.ip[2], a.ip[3]}}
	return size_of(linux.Sock_Addr_In)
}

@(private)
addr_of_sockaddr :: proc "contextless" (sa: ^linux.Sock_Addr_Any) -> Addr {
	if sa.family == .INET6 {
		return {ip = sa.ipv6.sin6_addr, port = u16(sa.ipv6.sin6_port), v6 = true}
	}
	return {ip = {0 = sa.ipv4.sin_addr[0], 1 = sa.ipv4.sin_addr[1], 2 = sa.ipv4.sin_addr[2], 3 = sa.ipv4.sin_addr[3]}, port = u16(sa.ipv4.sin_port)}
}

@(private)
addr_of_endpoint :: proc(ep: net.Endpoint) -> Addr {
	switch a in ep.address {
	case net.IP4_Address: return {ip = {0 = a[0], 1 = a[1], 2 = a[2], 3 = a[3]}, port = u16(ep.port)}
	case net.IP6_Address: return {ip = transmute([16]u8)a, port = u16(ep.port), v6 = true}
	}
	return {}
}
