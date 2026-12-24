package meet

import "core:crypto/siphash"
import "core:encoding/endian"
import "core:mem"
import "../crypto"
import "../transport"

// The meet server's relay: carries the packets of two players who cannot reach each other.
//
// It has a row of ports, and a pair uses one: port i for the i-th relayed player of a room, so the
// host sees each at an address of its own, as if they had connected directly. Several rooms share a
// port. What tells whose packet it is, is the port and the address it came from.
//
// An address takes a side of a pair only after it has proved two things: that it knows the pair's
// key (a punch Ping), and that it gets what is sent to it (the Pong to the relay's own Ping, whose
// nonce depends on the address). So nobody can point the relay at someone else, and it never sends
// more to an unproven address than came from it. The relay keeps nothing for a Ping. A player whose
// router gives it a new address proves that one the same way, and it replaces the old.
//
// With both sides bound it sends everything on as it is, punch packets too: the Pong a player gets
// through the relay has come from the other player.

RELAY_IDLE_NS :: 30_000_000_000 // a pair the relay carries nothing for is forgotten
PAIR_NS :: 20_000_000_000 // and a new one after this; longer than a client tries (GIVE_UP_NS)
@(private)
RELAY_BATCH :: 64
@(private)
RELAY_BATCHES :: 16 // of one port in one server_poll

@(private)
End :: struct {
	addr:      transport.Addr,
	local:     transport.Local, // where it sends to
	bound:     bool,
	budget:    i64, // bytes it may still send
	budget_ns: i64, // when that was true
}

@(private)
Flow_Key :: struct {
	addr: transport.Addr,
	port: i32,
}

@(private)
Flow :: struct {
	pair: i32,
	role: Role,
}

@(private)
Port :: struct {
	t:      transport.Transport,
	number: u16,
}

Relay :: struct {
	ports: []Port,
	flows: map[Flow_Key]Flow, // the bound ends
	wait:  transport.Wait_Set, // the server's own socket, then the ports
	key:   [siphash.KEY_SIZE]u8, // for the nonces
}

@(private)
@(require_results)
relay_open :: proc(s: ^Server) -> bool {
	r := &s.relay
	n := max(s.cfg.relay_ports, 0)
	crypto.random_bytes(r.key[:])
	ok := transport.wait_open(&r.wait, 1 + n, s.allocator)
	err: mem.Allocator_Error
	if r.ports, err = make([]Port, n, s.allocator); err != nil { ok = false }
	// Room for every end at once, so a bind never allocates.
	r.flows.allocator = s.allocator
	if n > 0 { if reserve(&r.flows, 2 * s.cfg.max_pairs) != nil { ok = false } }
	if !ok {
		transport.logf(s.cfg.transport.log, .Error, "wire: meet.server_open: out of memory for a relay of %d ports", n)
		return false
	}
	transport.wait_put(&r.wait, 0, &s.e.t)
	for &p, i in r.ports {
		c := s.cfg.transport
		c.mtu, c.tx_slots, c.rx_slots = transport.MTU_MAX, RELAY_BATCH, RELAY_BATCH
		c.gso, c.gro, c.report_local = false, false, true
		c.bind.port = u16(s.cfg.relay_port + i) if s.cfg.relay_port > 0 else 0
		if !transport.open(&p.t, c, s.allocator) {
			transport.close(&p.t)
			transport.logf(c.log, .Error, "wire: meet: cannot open relay port %d of %d", i + 1, n)
			return false
		}
		p.number = transport.local(&p.t).port
		transport.wait_put(&r.wait, 1 + i, &p.t)
	}
	return true
}

@(private)
relay_close :: proc(s: ^Server) {
	r := &s.relay
	for &p in r.ports { if p.number != 0 { transport.close(&p.t) } }
	delete(r.ports, s.allocator)
	delete(r.flows)
	transport.wait_close(&r.wait, s.allocator)
	r^ = {}
}

// Sends on what has arrived. One batch out for each batch in, on the same port.
@(private)
relay_poll :: proc(s: ^Server) {
	if len(s.relay.ports) == 0 { return }
	transport.wait(&s.relay.wait, 0)
	for &p, i in s.relay.ports {
		if !transport.wait_ready(&s.relay.wait, 1 + i) { continue }
		for _ in 0 ..< RELAY_BATCHES {
			rx := transport.recv_batch(&p.t, s.now)
			if p.t.rx_raw == 0 { break }
			tx := transport.tx_begin(&p.t, len(rx))
			assert(len(tx) == len(rx))
			n := 0
			for &d in rx { if relay_one(s, i32(i), &d, &tx[n]) { n += 1 } }
			if n > 0 { s.stats.relay_unsent += n - transport.send_batch(&p.t, n, s.now) }
			transport.recv_done(&p.t)
		}
	}
}

// One datagram that came to a relay port. Whether `out` is now one to send.
@(private)
@(require_results)
relay_one :: proc(s: ^Server, port: i32, d, out: ^transport.Datagram) -> bool {
	data := d.buf[:d.len]
	f, known := s.relay.flows[{d.addr, port}]
	if q, is_punch := punch_read(data); is_punch {
		i := int(q.pair & 0xFFFF)
		if i >= len(s.pairs) || s.pairs[i].id != q.pair || s.pairs[i].port != port || q.role == ROLE_RELAY || !punch_ok(data, &s.pairs[i].key) {
			s.stats.relay_bad += 1
			return false
		}
		if q.stage == .Pong && q.nonce == relay_nonce(s, q.pair, q.role, d.addr) {
			end_bind(s, i, Role(q.role), port, d)
			return false
		}
		if !known || int(f.pair) != i || f.role != Role(q.role) {
			if q.stage != .Ping { return false }
			b := punch_put({.Ping, ROLE_RELAY, q.pair, relay_nonce(s, q.pair, q.role, d.addr)}, &s.pairs[i].key)
			out.len, out.addr, out.local = copy(out.buf, b[:]), d.addr, d.local
			return true
		}
	}
	if !known { s.stats.relay_unknown += 1; return false }
	p := &s.pairs[f.pair]
	to := &p.ends[.Join if f.role == .Host else .Host]
	if !to.bound { s.stats.relay_unknown += 1; return false }
	if !budget_take(&p.ends[f.role], d.len, s.cfg.relay_rate, s.now) { s.stats.relay_limited += 1; return false }
	p.until_ns = s.now + RELAY_IDLE_NS
	s.stats.relay_packets += 1
	s.stats.relay_bytes += d.len
	out.len, out.addr, out.local = copy(out.buf, data), to.addr, to.local
	assert(out.len == d.len) // both hold MTU_MAX
	return true
}

// What an address must give back to be bound. It depends on all of it, so the relay need not remember.
@(private)
relay_nonce :: proc(s: ^Server, pair: u64, role: u8, a: transport.Addr) -> u64 {
	b: [28]u8
	endian.unchecked_put_u64le(b[0:], pair)
	a := a
	copy(b[8:], a.ip[:])
	endian.unchecked_put_u16le(b[24:], a.port)
	b[26], b[27] = u8(a.v6), role
	return siphash.sum_bytes_2_4(b[:], s.relay.key[:])
}

// The address d came from is now this side of pair i.
@(private)
end_bind :: proc(s: ^Server, i: int, role: Role, port: i32, d: ^transport.Datagram) {
	p := &s.pairs[i]
	end := &p.ends[role]
	end.local = d.local
	if end.bound && end.addr == d.addr { return }
	key := Flow_Key{d.addr, port}
	// A player who left one room for another from the same socket: the old pair loses it.
	if old, had := s.relay.flows[key]; had {
		q := &s.pairs[old.pair]
		end_unbind(s, &q.ends[old.role], q)
	}
	end_unbind(s, end, p)
	end^ = {d.addr, d.local, true, i64(s.cfg.relay_rate), s.now}
	s.relay.flows[key] = {i32(i), role}
	assert(len(s.relay.flows) <= 2 * len(s.pairs))
	p.until_ns = max(p.until_ns, s.now + RELAY_IDLE_NS)
	s.stats.relay_bound += 1
}

@(private)
end_unbind :: proc(s: ^Server, end: ^End, p: ^Pair) {
	if !end.bound { return }
	delete_key(&s.relay.flows, Flow_Key{end.addr, p.port})
	end^ = {}
}

// Takes n bytes from what an end may send: `rate` a second, and at most a second's worth at once.
@(private)
@(require_results)
budget_take :: proc(end: ^End, n, rate: int, now: i64) -> bool {
	assert(n >= 0 && rate >= 0)
	since := clamp(now - end.budget_ns, 0, 1_000_000_000)
	gained := since * i64(rate) / 1_000_000_000 // rate is at most max(i32)
	// Time that gained no whole byte still counts for the next packet.
	if gained > 0 { end.budget, end.budget_ns = min(end.budget + gained, i64(rate)), now }
	if end.budget < i64(n) { return false }
	end.budget -= i64(n)
	return true
}
