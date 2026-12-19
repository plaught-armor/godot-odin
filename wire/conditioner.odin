package wire

import "core:mem"

// A network conditioner on a transport's send path: each datagram is lost with probability
// loss_permille / 1000, else delivered after latency_ns plus a uniform 0 to jitter_ns (so jitter
// reorders), and duplicated with probability dup_permille / 1000. A seeded splitmix64 drives it,
// and time is only what the caller passes, so a run repeats exactly. It holds copies of up to
// `capacity` datagrams in flight; a datagram that finds it full is dropped and counted.
Conditioner_Config :: struct {
	enabled:       bool,
	loss_permille: int,
	dup_permille:  int,
	latency_ns:    i64,
	jitter_ns:     i64,
	seed:          u64,
	capacity:      int, // 0 for 1024
}

@(private)
Conditioner :: struct {
	enabled: bool,
	cfg:     Conditioner_Config,
	rng:     u64,
	mtu:     int,
	mem:     []u8,
	lens:    []int,
	addrs:   []Addr,
	due:     []i64,
	free:    []i32, // a stack of unused entries
	nfree:   int,
}

@(private)
cond_init :: proc(c: ^Conditioner, cfg: Conditioner_Config, mtu: int, allocator: mem.Allocator) -> bool {
	n := cfg.capacity if cfg.capacity > 0 else 1024
	c.cfg, c.rng, c.mtu, c.enabled = cfg, cfg.seed, mtu, true
	e: mem.Allocator_Error
	if c.mem, e = make([]u8, n * mtu, allocator); e != nil { return false }
	if c.lens, e = make([]int, n, allocator); e != nil { return false }
	if c.addrs, e = make([]Addr, n, allocator); e != nil { return false }
	if c.due, e = make([]i64, n, allocator); e != nil { return false }
	if c.free, e = make([]i32, n, allocator); e != nil { return false }
	for i in 0 ..< n { c.free[i] = i32(n - 1 - i); c.lens[i] = -1 }
	c.nfree = n
	return true
}

@(private)
cond_destroy :: proc(c: ^Conditioner, allocator: mem.Allocator) {
	delete(c.mem, allocator); delete(c.lens, allocator); delete(c.addrs, allocator)
	delete(c.due, allocator); delete(c.free, allocator)
	c^ = {}
}

// Changes the loss and duplication rates of a transport opened with the conditioner, as when a test
// stops the loss partway. A transport opened without it is left as is.
conditioner_set_rates :: proc "contextless" (t: ^Transport, loss_permille, dup_permille: int) {
	if !t.cond.enabled { return }
	t.cond.cfg.loss_permille, t.cond.cfg.dup_permille = loss_permille, dup_permille
}

// splitmix64
cond_next :: proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9e3779b97f4a7c15
	z := s^
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

@(private)
cond_push :: proc(c: ^Conditioner, dgs: []Datagram, now_ns: i64, stats: ^Transport_Stats) -> int {
	queued := 0
	for d in dgs {
		if int(cond_next(&c.rng) % 1000) < c.cfg.loss_permille { stats.cond_dropped += 1; continue }
		copies := 1
		if int(cond_next(&c.rng) % 1000) < c.cfg.dup_permille { copies = 2; stats.cond_duped += 1 }
		for _ in 0 ..< copies {
			if c.nfree == 0 { stats.cond_dropped += 1; break }
			c.nfree -= 1
			i := c.free[c.nfree]
			copy(c.mem[int(i) * c.mtu:][:c.mtu], d.buf[:d.len])
			c.lens[i], c.addrs[i] = d.len, d.addr
			j: i64 = 0
			if c.cfg.jitter_ns > 0 { j = i64(cond_next(&c.rng) % u64(c.cfg.jitter_ns + 1)) }
			c.due[i] = now_ns + c.cfg.latency_ns + j
		}
		queued += 1
	}
	return queued
}

// Sends every queued datagram due by now_ns, earliest first, through the backend.
@(private)
cond_flush :: proc(t: ^Transport, now_ns: i64) {
	c := &t.cond
	held := len(c.due) - c.nfree
	for held > 0 {
		k := 0
		for k < len(t.tx) {
			best := -1
			for i in 0 ..< len(c.due) {
				if c.lens[i] < 0 || c.due[i] > now_ns { continue }
				if best < 0 || c.due[i] < c.due[best] { best = i }
			}
			if best < 0 { break }
			d := &t.tx[k]
			copy(d.buf, c.mem[best * c.mtu:][:c.lens[best]])
			d.len, d.addr = c.lens[best], c.addrs[best]
			c.lens[best] = -1
			c.free[c.nfree] = i32(best)
			c.nfree += 1
			k += 1
		}
		if k == 0 { break }
		backend_send(t, k)
		held -= k
	}
}
