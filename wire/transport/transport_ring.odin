package transport

import "core:mem"

// The Ring backend: two directions, each a pool of mtu-byte slots, a data ring the sender pushes
// slot indices to, and a free ring the receiver hands them back on. Side s sends on direction s
// and receives on direction 1 - s. Each ring has one producer and one consumer, so the two sides
// may run on two threads.
Ring_Link :: struct {
	mtu:  int,
	dirs: [2]Ring_Dir,
}

@(private)
Ring_Dir :: struct {
	pool: []u8,
	lens: []u32,
	data: Spsc, // producer: the sender; consumer: the receiver
	free: Spsc, // producer: the receiver; consumer: the sender
}

@(private)
Ring_End :: struct {
	link:   ^Ring_Link,
	side:   int,
	held:   []Datagram, // pool slots taken for sending, not sent yet
	held_n: int,
	taken:  []u32, // slots the last recv_batch returned
}

// A link of `slots` (a power of two) slots of `mtu` bytes in each direction. Open one transport
// on each side, with side 0 and side 1.
ring_link_init :: proc(l: ^Ring_Link, slots, mtu: int, allocator: mem.Allocator) -> bool {
	l.mtu = mtu
	for &d in l.dirs {
		err: mem.Allocator_Error
		if d.pool, err = make([]u8, slots * mtu, allocator); err != nil { return false }
		if d.lens, err = make([]u32, slots, allocator); err != nil { return false }
		if !spsc_init(&d.data, slots, allocator) || !spsc_init(&d.free, slots, allocator) { return false }
		for i in 0 ..< slots { spsc_push(&d.free, u32(i)) }
	}
	return true
}

ring_link_destroy :: proc(l: ^Ring_Link, allocator: mem.Allocator) {
	for &d in l.dirs {
		delete(d.pool, allocator)
		delete(d.lens, allocator)
		spsc_destroy(&d.data, allocator)
		spsc_destroy(&d.free, allocator)
	}
}

@(private)
ring_open :: proc(t: ^Transport, cfg: Config, nrx: int) -> bool {
	l := cfg.link
	if l == nil || cfg.side < 0 || cfg.side > 1 || l.mtu != t.mtu {
		logf(t.log, .Error, "wire: transport.open: a Ring needs a link of the transport's mtu %d and side 0 or 1", t.mtu)
		return false
	}
	t.ring.link, t.ring.side = l, cfg.side
	err: mem.Allocator_Error
	if t.ring.held, err = make([]Datagram, len(t.tx), t.allocator); err != nil { return oom(t) }
	if t.ring.taken, err = make([]u32, nrx, t.allocator); err != nil { return oom(t) }
	if t.rx, err = make([]Datagram, nrx, t.allocator); err != nil { return oom(t) }
	return true
}

@(private)
ring_close :: proc(t: ^Transport) {
	r := &t.ring
	if r.link != nil {
		// Slots taken and not sent stay out of the free ring, whose producer is the other side;
		// ring_link_destroy frees them with the pool. Received slots go back, as usual.
		ring_recv_done(t)
	}
	delete(r.held, t.allocator)
	delete(r.taken, t.allocator)
	r^ = {}
}

// requires: l.mtu > 0 && (int(i) + 1) * l.mtu <= len(d.pool)
// ensures: len(result) == l.mtu
@(private)
ring_slot :: proc "contextless" (l: ^Ring_Link, d: ^Ring_Dir, i: u32) -> []u8 {
	return d.pool[int(i) * l.mtu:][:l.mtu]
}

// never: blocking, memory, foreign
@(private)
ring_tx_begin :: proc(t: ^Transport, n: int) -> []Datagram {
	r := &t.ring
	d := &r.link.dirs[r.side]
	want := min(n, len(r.held))
	for r.held_n < want {
		i := spsc_pop(&d.free) or_break
		h := &r.held[r.held_n]
		h.buf, h.slot = ring_slot(r.link, d, i), i32(i) // by field: the ring never reads addr or local
		r.held_n += 1
	}
	return r.held[:min(want, r.held_n)]
}

// Pushes each datagram: a pool slot by index, any other buffer copied into a free slot.
// never: blocking, memory, foreign
@(private)
ring_send :: proc(t: ^Transport, dgs: []Datagram) -> int {
	r := &t.ring
	d := &r.link.dirs[r.side]
	sent, from_held := 0, 0
	for &g in dgs {
		i := u32(g.slot)
		if g.slot < 0 {
			ok: bool
			if i, ok = spsc_pop(&d.free); !ok { t.stats.tx_dropped += 1; continue }
			copy(ring_slot(r.link, d, i), g.buf[:g.len])
		} else {
			from_held += 1
		}
		d.lens[i] = u32(g.len)
		// A direction's data ring holds as many entries as it has slots, so this push never
		// refuses.
		pushed := spsc_push(&d.data, i)
		assert(pushed, "wire: ring data push refused")
		sent += 1
		t.stats.tx_bytes += g.len
	}
	if from_held > 0 {
		copy(r.held[:], r.held[from_held:r.held_n])
		r.held_n -= from_held
	}
	t.stats.tx_datagrams += sent
	t.stats.tx_calls += 1
	return sent
}

// never: blocking, memory, foreign
@(private)
ring_recv :: proc(t: ^Transport) -> int {
	r := &t.ring
	d := &r.link.dirs[1 - r.side]
	n := 0
	for n < len(t.rx) {
		i := spsc_pop(&d.data) or_break
		r.taken[n] = i
		g := &t.rx[n]
		g.buf, g.len, g.slot = ring_slot(r.link, d, i), int(d.lens[i]), i32(i) // addr and local stay zero
		t.stats.rx_bytes += g.len
		n += 1
	}
	t.stats.rx_datagrams += n
	t.stats.rx_calls += 1
	return n
}

// never: blocking, memory, foreign
@(private)
ring_recv_done :: proc(t: ^Transport) {
	r := &t.ring
	d := &r.link.dirs[1 - r.side]
	for i in r.taken[:t.rx_n] { spsc_push(&d.free, i) }
	t.rx_n = 0
}
