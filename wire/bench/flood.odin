package wire_bench

// The flood gate: more datagrams than the server can take, from sender threads at full rate, into
// one server (.Udp or .Uring, rx_slots 64) that drains as fast as it can. FLOOD_CLIENTS clients
// split over FLOOD_SENDERS threads send for FLOOD_TIME, and one client sends FLOOD_BURST datagrams
// back to back. After the load stops the server drains what is queued (the recovery time, until
// its last datagram), then every client sends one datagram, which must all arrive (steady state
// again). Drops are datagrams sent and never received; on every row the socket's own count
// (kernel_queue) must match them exactly. Runs alternate backends; the medians of FLOOD_RUNS are
// reported. Needs FLOOD_SENDERS + 1 cores: run it without taskset. The rows and their gates:
//
// - continuous: the server never sleeps. .Uring drops no more than .Udp.
// - 60 Hz, drained until empty: each tick the server empties the queue, then sleeps to the next
//   tick. Its drops are reported, not gated, because they reward the slower drainer: with
//   arrivals at r_a and draining at r_d, a tick that starts with Q0 queued drains for
//   Q0 / (r_d - r_a) and takes Q0 * r_d / (r_d - r_a) datagrams, so a faster drain empties the
//   queue sooner, sleeps longer, and more of the tick's arrivals overflow the socket buffer while
//   it sleeps. The gate is the drain itself: .Uring's ns per datagram received, in recv_batch and
//   recv_done, no more than .Udp's.
// - 60 Hz, sized buffer: the same, asking sock_buf for one tick of arrivals plus 25%:
//   rate * tick * truesize * 1.25, the rate measured on the row before and the truesize (what
//   the kernel charges a queued datagram) measured on an idle socket. At full rate that is tens of
//   MB, past any net.core.rmem_max a server gets without CAP_NET_ADMIN (SO_RCVBUFFORCE): a
//   synthetic overload, not a tuning case. Reported only, with the cap the kernel granted.
// - 60 Hz, in phase: the senders send at the rate whose tick plus 25% fits the buffer the kernel
//   granted on the sized row, but each sends its whole tick at once, all in phase from one start:
//   every client bursting together. Two bursts can land between drains. Reported only.
// - 60 Hz, paced: the same rate, metered out in FLOOD_PACE_STEP steps, the steady arrivals of many
//   clients in free phase that the sizing models. Both backends drop nothing: this is the load a
//   server's buffer is tuned for.
// - one source burst, oversized: one client sends FLOOD_BURST datagrams back to back, about a tick
//   of arrivals against a queue barely larger. Like the 60 Hz row its drops reward the slower
//   drainer, so it gates on the drain and reports the drops.
// - one source burst, sized: the burst shrunk until the granted queue holds it with 25% to spare.
//   Both backends drop nothing.

import "core:fmt"
import "core:slice"
import "core:sync"
import "core:thread"
import "core:time"
import "../transport"

FLOOD_SENDERS :: 4
FLOOD_CLIENTS :: 1024
FLOOD_TIME :: time.Second
FLOOD_BURST :: 1 << 16
FLOOD_RUNS :: 3
FLOOD_BATCH :: 8 // datagrams per client per send_batch
FLOOD_BYTES :: 100
FLOOD_TICK :: time.Second / 60

// How a sender spreads its per_tick datagrams. Clumped sends a tick's share at once at each tick
// boundary, every sender in phase from the shared start; Even meters it out in FLOOD_PACE_STEP
// steps, which is the steady arrival rate the buffer sizing models (many clients, free phase).
Flood_Pace :: enum { None, Clumped, Even }
FLOOD_PACE_STEP :: time.Millisecond

Flood_Sender :: struct {
	cs:    []transport.Transport,
	to:    transport.Addr,
	quota: int, // stop after this many, 0 for none
	per_tick: int, // datagrams per FLOOD_TICK, when paced
	pace:  Flood_Pace,
	t0:    time.Tick, // the load's start, shared by every sender
	stop:  bool, // atomic
	done:  bool, // atomic
	sent:  int,
	th:    ^thread.Thread,
}

Flood_Row :: struct {
	sent, got, drops: int,
	kernel:           int, // the server's kernel_queue drops
	limit:            int, // the server's kernel_queue limit, bytes
	load_got:         int, // received during the load
	drain_ns:         i64, // in recv_batch and recv_done during the load
	nobufs, rearms:   int,
	load_ns:          i64, // the load's length
	recovery_ns:      i64, // from the load's end to the server's last datagram
	steady_ok:        bool,
}

flood_sender :: proc(s: ^Flood_Sender) {
	seq: u8
	next := s.t0
	in_tick := 0 // sent since the tick began, when clumped
	step_ns := i64(time.duration_nanoseconds(FLOOD_PACE_STEP))
	outer: for !sync.atomic_load(&s.stop) {
		for &c in s.cs {
			k := FLOOD_BATCH if s.quota == 0 else min(FLOOD_BATCH, s.quota - s.sent)
			if k <= 0 { break outer }
			switch s.pace {
			case .None:
			case .Clumped:
				if in_tick >= s.per_tick {
					next = time.tick_add(next, FLOOD_TICK)
					if wait := time.tick_diff(time.tick_now(), next); wait > 0 { time.sleep(wait) }
					in_tick = 0
					if sync.atomic_load(&s.stop) { break outer }
				}
				k = min(k, s.per_tick - in_tick)
			case .Even:
				// The bucket holds what the steps begun so far allow, from the shared start.
				for {
					steps := i64(time.duration_nanoseconds(time.tick_since(s.t0))) / step_ns + 1
					allowed := int(steps * step_ns * i64(s.per_tick) / i64(time.duration_nanoseconds(FLOOD_TICK)))
					if s.sent < allowed {
						k = min(k, allowed - s.sent)
						break
					}
					time.sleep(time.Duration(steps * step_ns - i64(time.duration_nanoseconds(time.tick_since(s.t0)))))
					if sync.atomic_load(&s.stop) { break outer }
				}
			}
			tx := transport.tx_begin(&c, k)
			for &d in tx {
				d.len, d.addr = FLOOD_BYTES, s.to
				d.buf[0] = seq
			}
			got := transport.send_batch(&c, len(tx), 0)
			s.sent += got
			in_tick += got
			seq += 1
		}
	}
	sync.atomic_store(&s.done, true)
}

// Drains until idle empty polls in a row; returns the datagrams and when the last one came.
flood_drain :: proc(s: ^transport.Transport, idle_polls: int) -> (got: int, last: time.Tick) {
	last = time.tick_now()
	for idle := 0; idle < idle_polls; {
		n := len(transport.recv_batch(s, 0))
		transport.recv_done(s)
		got += n
		if n > 0 { idle, last = 0, time.tick_now() } else { idle += 1 }
	}
	return
}

// One run of one backend. groups are the client sets, one per sender thread; quota 0 runs for
// FLOOD_TIME. pace and per_tick pace each sender.
flood_run :: proc(backend: transport.Backend, groups: [][]transport.Transport, quota: int, pace: Flood_Pace, per_tick: int, tick: time.Duration, sock_buf: int) -> (row: Flood_Row, ok: bool) {
	srv: transport.Transport
	cfg := transport.Config{backend = backend, bind = transport.addr4(127, 0, 0, 1, 0), rx_slots = 64, sock_buf = sock_buf, log = flood_log}
	if !transport.open(&srv, cfg, context.allocator) { return }
	defer transport.close(&srv)
	if srv.backend != backend { return }
	to := transport.addr4(127, 0, 0, 1, transport.local(&srv).port)
	senders := make([]Flood_Sender, len(groups))
	defer delete(senders)
	start := time.tick_now()
	for &s, i in senders {
		s = {cs = groups[i], to = to, quota = quota, per_tick = per_tick, pace = pace, t0 = start}
		s.th = thread.create_and_start_with_poly_data(&s, flood_sender)
	}
	next := start
	for {
		t0 := time.tick_now()
		n := len(transport.recv_batch(&srv, 0))
		transport.recv_done(&srv)
		row.drain_ns += time.duration_nanoseconds(time.tick_since(t0))
		row.got += n
		if tick > 0 && n == 0 {
			next = time.tick_add(next, tick)
			if wait := time.tick_diff(time.tick_now(), next); wait > 0 { time.sleep(wait) }
		}
		if quota == 0 {
			if time.tick_since(start) >= FLOOD_TIME { break }
		} else if sync.atomic_load(&senders[0].done) { break }
	}
	for &s in senders { sync.atomic_store(&s.stop, true) }
	for &s in senders {
		thread.join(s.th)
		thread.destroy(s.th)
		row.sent += s.sent
	}
	end := time.tick_now()
	row.load_ns = time.duration_nanoseconds(time.tick_diff(start, end))
	row.load_got = row.got
	rest, last := flood_drain(&srv, 2000)
	row.got += rest
	row.recovery_ns = time.duration_nanoseconds(time.tick_diff(end, last)) if rest > 0 else 0
	row.drops = row.sent - row.got
	// Steady state: one datagram from every client, every one received.
	want := 0
	for g in groups {
		for &c in g {
			tx := transport.tx_begin(&c, 1)
			tx[0].len, tx[0].addr = FLOOD_BYTES, to
			want += transport.send_batch(&c, 1, 0)
		}
	}
	got, _ := flood_drain(&srv, 2000)
	row.steady_ok = got == want
	q, qok := transport.kernel_queue(&srv)
	row.kernel, row.limit = q.drops if qok else -1, q.limit
	row.nobufs, row.rearms = srv.stats.rx_nobufs, srv.stats.rx_rearms
	return row, true
}

// Medians over the runs of each field, run by run.
flood_median :: proc(rows: []Flood_Row) -> Flood_Row {
	med :: proc(rows: []Flood_Row, f: proc(r: Flood_Row) -> i64) -> i64 {
		v: [FLOOD_RUNS]i64
		for r, i in rows { v[i] = f(r) }
		slice.sort(v[:len(rows)])
		return v[len(rows) / 2]
	}
	out: Flood_Row
	out.sent = int(med(rows, proc(r: Flood_Row) -> i64 { return i64(r.sent) }))
	out.got = int(med(rows, proc(r: Flood_Row) -> i64 { return i64(r.got) }))
	out.drops = int(med(rows, proc(r: Flood_Row) -> i64 { return i64(r.drops) }))
	out.nobufs = int(med(rows, proc(r: Flood_Row) -> i64 { return i64(r.nobufs) }))
	out.load_ns = med(rows, proc(r: Flood_Row) -> i64 { return r.load_ns })
	out.load_got = int(med(rows, proc(r: Flood_Row) -> i64 { return i64(r.load_got) }))
	out.drain_ns = med(rows, proc(r: Flood_Row) -> i64 { return r.drain_ns * 1000 / i64(max(r.load_got, 1)) }) // ps per datagram
	out.limit = int(med(rows, proc(r: Flood_Row) -> i64 { return i64(r.limit) }))
	out.recovery_ns = med(rows, proc(r: Flood_Row) -> i64 { return r.recovery_ns })
	out.steady_ok = true
	for r in rows { out.steady_ok &&= r.steady_ok }
	return out
}

// Opens n flood clients with FLOOD_BATCH send slots.
flood_clients :: proc(n: int) -> ([]transport.Transport, bool) {
	cs := make([]transport.Transport, n)
	lo := transport.addr4(127, 0, 0, 1, 0)
	for &c, i in cs {
		cfg := transport.Config{backend = .Udp, bind = lo, tx_slots = FLOOD_BATCH, rx_slots = 4, sock_buf = 64 << 10}
		if !transport.open(&c, cfg, context.allocator) {
			uring_clients_close(cs[:i])
			return nil, false
		}
	}
	return cs, true
}

bench_flood :: proc() {
	cs, ok := flood_clients(FLOOD_CLIENTS)
	if !ok {
		gate_fail("flood: client open refused")
		return
	}
	defer uring_clients_close(cs)
	per := FLOOD_CLIENTS / FLOOD_SENDERS
	many: [FLOOD_SENDERS][]transport.Transport
	for i in 0 ..< FLOOD_SENDERS { many[i] = cs[i * per:(i + 1) * per] }
	one := [1][]transport.Transport{cs[:1]}
	// Sized must come before the rows that use the buffer it was granted.
	Gate :: enum { Drops, Drain, Sized, Clumped, Paced, Burst_Sized }
	Load :: struct { name: string, groups: [][]transport.Transport, quota: int, tick: time.Duration, gate: Gate }
	loads := [?]Load{
		{"1024 clients, continuous", many[:], 0, 0, .Drops},
		{"1024 clients, 60 Hz", many[:], 0, FLOOD_TICK, .Drain},
		{"1024 clients, 60 Hz sized", many[:], 0, FLOOD_TICK, .Sized},
		{"1024 clients, 60 Hz in phase", many[:], 0, FLOOD_TICK, .Clumped},
		{"1024 clients, 60 Hz paced", many[:], 0, FLOOD_TICK, .Paced},
		{"one source burst, oversized", one[:], FLOOD_BURST, FLOOD_TICK, .Drain},
		{"one source burst, sized", one[:], 0, FLOOD_TICK, .Burst_Sized},
	}
	truesize, tok := flood_truesize(&cs[0])
	if !tok {
		gate_fail("flood: the truesize probe failed")
		return
	}
	rate: f64 // datagrams per second the senders reached on the last row
	granted := 0 // the receive buffer the kernel granted the sized row, bytes
	load: for l in loads {
		sock_buf, need, per_tick, quota := 0, 0, 0, l.quota
		pace := Flood_Pace.None
		switch l.gate {
		case .Drops, .Drain:
		case .Sized:
			need = int(rate * time.duration_seconds(l.tick) * f64(truesize) * 1.25)
			sock_buf = (need + 1) / 2 // the kernel doubles it for its own overhead
			fmt.printfln("flood %-26s arrivals %.0f/s, truesize %d B: one tick plus 25%% is %d B, sock_buf %d", l.name, rate, truesize, need, sock_buf)
		case .Burst_Sized:
			quota = int(f64(granted) / (f64(truesize) * 1.25))
			sock_buf = granted / 2
			if quota <= 0 {
				gate_fail("flood %s: no buffer granted to size the burst to", l.name)
				continue load
			}
			fmt.printfln("flood %-26s %d B granted, truesize %d B: a %d-datagram burst leaves the queue 25%% to spare", l.name, granted, truesize, quota)
		case .Clumped, .Paced:
			pace = .Clumped if l.gate == .Clumped else .Even
			paced := f64(granted) / (time.duration_seconds(l.tick) * f64(truesize) * 1.25)
			per_tick = int(paced * time.duration_seconds(l.tick)) / len(l.groups)
			sock_buf = granted / 2
			if per_tick <= 0 {
				gate_fail("flood %s: no buffer granted to pace to", l.name)
				continue load
			}
			fmt.printfln("flood %-26s %d B granted, truesize %d B: one tick plus 25%% fits %.0f arrivals/s, %d a tick from each of %d senders", l.name, granted, truesize, paced, per_tick, len(l.groups))
		}
		runs: [2][FLOOD_RUNS]Flood_Row
		backends := [2]transport.Backend{.Udp, .Uring}
		exact := true
		for r in 0 ..< FLOOD_RUNS {
			for j in 0 ..< 2 {
				b := (j + r) % 2
				row, ran := flood_run(backends[b], l.groups, quota, pace, per_tick, l.tick, sock_buf)
				if !ran {
					gate_fail("flood %s %v: server open refused or fell back", l.name, backends[b])
					continue load
				}
				if row.kernel != row.drops {
					fmt.printfln("flood %s %v: kernel counted %d drops, the clients lost %d", l.name, backends[b], row.kernel, row.drops)
					exact = false
				}
				runs[b][r] = row
			}
		}
		m := [2]Flood_Row{flood_median(runs[0][:]), flood_median(runs[1][:])}
		rate = f64(max(m[0].sent, m[1].sent)) / (f64(max(m[0].load_ns, m[1].load_ns)) / 1e9)
		row_pass := exact && m[0].steady_ok && m[1].steady_ok
		capped := false
		switch l.gate {
		case .Drops: row_pass &&= m[1].drops <= m[0].drops
		case .Drain: row_pass &&= m[1].drain_ns <= m[0].drain_ns
		case .Sized:
			granted = min(m[0].limit, m[1].limit)
			capped = granted < need
		case .Clumped:
		case .Paced, .Burst_Sized: row_pass &&= m[0].drops == 0 && m[1].drops == 0
		}
		for b in 0 ..< 2 {
			verdict := ""
			if b == 1 { verdict = "  report" if (l.gate == .Sized || l.gate == .Clumped) && row_pass else "  pass" if row_pass else "  FAIL" }
			fmt.printfln(
				"flood %-26s %-5v sent %8d in %4d ms, received %8d (%5.1f%%), drops %8d (kernel's count matches: %v), drain %6.1f ns/datagram, nobufs %6d, rcvbuf %8d B, recovery %7.2f ms, steady state %s%s",
				l.name,
				backends[b],
				m[b].sent,
				m[b].load_ns / 1_000_000,
				m[b].got,
				100 * f64(m[b].got) / f64(max(m[b].sent, 1)),
				m[b].drops,
				exact,
				f64(m[b].drain_ns) / 1000,
				m[b].nobufs,
				m[b].limit,
				f64(m[b].recovery_ns) / 1e6,
				"ok" if m[b].steady_ok else "LOST",
				verdict,
			)
		}
		if capped {
			fmt.printfln("flood %-26s the kernel granted %d B of the %d B asked: net.core.rmem_max caps it, and SO_RCVBUFFORCE needs CAP_NET_ADMIN", l.name, min(m[0].limit, m[1].limit), need)
		}
		if !row_pass {
			gate_fail("flood %s: drops %d/%d, drain %.1f/%.1f ns, kernel's count matches %v, steady state %v/%v", l.name, m[0].drops, m[1].drops, f64(m[0].drain_ns) / 1000, f64(m[1].drain_ns) / 1000, exact, m[0].steady_ok, m[1].steady_ok)
		}
	}
}

// What the kernel charges one queued FLOOD_BYTES datagram (its truesize): FLOOD_TRUESIZE_N sent to
// an idle .Udp socket, its queued bytes over the datagrams. The same socket queue backs .Uring.
FLOOD_TRUESIZE_N :: 256

flood_truesize :: proc(c: ^transport.Transport) -> (truesize: int, ok: bool) {
	srv: transport.Transport
	cfg := transport.Config{backend = .Udp, bind = transport.addr4(127, 0, 0, 1, 0), rx_slots = 64, log = flood_log}
	if !transport.open(&srv, cfg, context.allocator) { return }
	defer transport.close(&srv)
	to := transport.addr4(127, 0, 0, 1, transport.local(&srv).port)
	sent := 0
	for sent < FLOOD_TRUESIZE_N {
		tx := transport.tx_begin(c, min(FLOOD_BATCH, FLOOD_TRUESIZE_N - sent))
		for &d in tx { d.len, d.addr = FLOOD_BYTES, to }
		k := transport.send_batch(c, len(tx), 0)
		if k == 0 { return }
		sent += k
	}
	time.sleep(10 * time.Millisecond)
	q, qok := transport.kernel_queue(&srv)
	got, _ := flood_drain(&srv, 2000)
	if !qok || got != sent || q.drops != 0 { return }
	return q.queued / sent, true
}

// Logs the transport's errors and warnings: any is a failure of the run that logs it, so print it.
flood_log :: proc(level: transport.Log_Level, msg: string) {
	fmt.printfln("flood: transport %v: %s", level, msg)
}
