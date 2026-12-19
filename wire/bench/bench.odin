// Benchmarks for package wire: datagrams per second through the transport (UDP with and without
// GSO and GRO, and the Ring link), messages per second through a connected pair of endpoints
// (both backends, encrypted and plaintext), and nanoseconds per entity to encode and apply
// snapshots. Run: odin run wire/bench -o:speed
package wire_bench

import "core:fmt"
import "core:time"
import wire ".."

DGRAM :: 1200
BATCH :: 64

// Sends `total` DGRAM-byte datagrams from a to b in batches of BATCH, each batch drained before
// the next so no socket buffer overflows. Returns the datagrams b got and the time.
transport_run :: proc(a, b: ^wire.Transport, to: wire.Addr, total: int) -> (got: int, took: time.Duration) {
	start := time.tick_now()
	for sent := 0; sent < total; sent += BATCH {
		tx := wire.tx_begin(a, BATCH)
		for &d in tx {
			d.len, d.addr = DGRAM, to
			d.buf[0] = u8(sent)
		}
		k := wire.send_batch(a, len(tx), 0)
		want := got + k
		for spin := 0; got < want && spin < 100_000; spin += 1 {
			got += len(wire.recv_batch(b, 0))
			wire.recv_done(b)
		}
	}
	return got, time.tick_since(start)
}

bench_transport :: proc(name: string, backend: wire.Backend, gso, gro: bool) {
	TOTAL :: 400_000
	a, b: wire.Transport
	link: wire.Ring_Link
	lo := wire.addr4(127, 0, 0, 1, 0)
	ca := wire.Transport_Config{backend = backend, bind = lo, gso = gso, tx_slots = BATCH}
	cb := wire.Transport_Config{backend = backend, bind = lo, gro = gro, rx_slots = BATCH}
	if backend == .Ring {
		if !wire.ring_link_init(&link, 1024, wire.MTU_DEFAULT, context.allocator) { return }
		ca.link, cb.link, cb.side = &link, &link, 1
	}
	defer if backend == .Ring { wire.ring_link_destroy(&link, context.allocator) }
	if !wire.transport_open(&a, ca, context.allocator) || !wire.transport_open(&b, cb, context.allocator) {
		fmt.printfln("%s: open refused", name)
		return
	}
	defer {
		wire.transport_close(&a)
		wire.transport_close(&b)
	}
	to := wire.transport_local(&b) if backend == .Udp else wire.Addr{}
	transport_run(&a, &b, to, 20_000) // warm-up
	got, took := transport_run(&a, &b, to, TOTAL)
	s := time.duration_seconds(took)
	fmt.printfln(
		"transport %-24s %7.0f k datagrams/s, %5.2f Gbit/s (%d of %d; gso batches %d, gro batches %d)",
		name,
		f64(got) / s / 1000,
		f64(got) * DGRAM * 8 / s / 1e9,
		got,
		TOTAL,
		a.stats.gso_batches,
		b.stats.gro_batches,
	)
}

Pair :: struct {
	se, ce:    wire.Endpoint,
	link:      wire.Ring_Link,
	conn:      wire.Conn_Handle,
	live:      bool,
	connected: bool,
	got:       int,
}

pair_server_events :: proc(user: rawptr, e: ^wire.Endpoint, ev: wire.Event) {
	p := (^Pair)(user)
	if ev.kind == .Connected { p.conn, p.live = ev.conn, true }
}

pair_client_events :: proc(user: rawptr, e: ^wire.Endpoint, ev: wire.Event) {
	p := (^Pair)(user)
	#partial switch ev.kind {
	case .Connected: p.connected = true
	case .Message:   p.got += 1
	}
}

bench_endpoint :: proc(name: string, backend: wire.Backend, security: wire.Security, gso_gro := false, cipher := wire.Cipher.ChaCha) {
	TOTAL :: 200_000
	MSG :: 1100
	p := new(Pair)
	defer free(p)
	channels := [1]wire.Channel_Kind{.Unreliable}
	kp, _ := wire.keypair_generate()
	cfg := wire.Endpoint_Config {
		security   = security,
		cipher     = cipher,
		build_hash = 1,
		channels   = channels[:],
		max_conns  = 1,
		user       = p,
	}
	cfg.transport.backend = backend
	cfg.transport.tx_slots, cfg.transport.rx_slots = BATCH, BATCH
	cfg.transport.gso, cfg.transport.gro = gso_gro, gso_gro
	if backend == .Ring {
		if !wire.ring_link_init(&p.link, 1024, wire.MTU_DEFAULT, context.allocator) { return }
		cfg.transport.link = &p.link
	} else {
		cfg.transport.bind = wire.addr4(127, 0, 0, 1, 0)
	}
	defer if backend == .Ring { wire.ring_link_destroy(&p.link, context.allocator) }
	scfg, ccfg := cfg, cfg
	scfg.role, scfg.keypair, scfg.on_event = .Server, kp, pair_server_events
	ccfg.role, ccfg.server_public, ccfg.on_event, ccfg.transport.side = .Client, kp.public, pair_client_events, 1
	if !wire.endpoint_open(&p.se, scfg, context.allocator) { return }
	defer wire.endpoint_close(&p.se, time.tick_now()._nsec)
	if !wire.endpoint_open(&p.ce, ccfg, context.allocator) { return }
	defer wire.endpoint_close(&p.ce, time.tick_now()._nsec)
	to := wire.Addr{} if backend == .Ring else wire.addr4(127, 0, 0, 1, wire.transport_local(&p.se.t).port)
	wire.endpoint_connect(&p.ce, to, nil, time.tick_now()._nsec)
	for _ in 0 ..< 1000 {
		now := time.tick_now()._nsec
		wire.endpoint_poll(&p.ce, now)
		wire.endpoint_flush(&p.ce, now)
		wire.endpoint_poll(&p.se, now)
		wire.endpoint_flush(&p.se, now)
		if p.live && p.connected { break }
		time.sleep(time.Millisecond)
	}
	if !p.live || !p.connected {
		fmt.printfln("endpoint %s: no connection", name)
		return
	}
	msg: [MSG]u8
	start := time.tick_now()
	refused := 0
	for sent := 0; sent < TOTAL; sent += 32 {
		now := time.tick_now()._nsec
		for _ in 0 ..< 32 {
			if wire.endpoint_send(&p.se, p.conn, 0, msg[:], now) != .Ok { refused += 1 }
		}
		wire.endpoint_flush(&p.se, now)
		want := sent + 32 - refused
		for spin := 0; p.got < want && spin < 100_000; spin += 1 { wire.endpoint_poll(&p.ce, now) }
	}
	s := time.duration_seconds(time.tick_since(start))
	fmt.printfln(
		"endpoint  %-24s %7.0f k messages/s of %d bytes, %5.2f Gbit/s (%d of %d, %d refused)",
		name,
		f64(p.got) / s / 1000,
		MSG,
		f64(p.got) * MSG * 8 / s / 1e9,
		p.got,
		TOTAL,
		refused,
	)
}

Unit :: struct {
	hp:    f32,
	kind:  u8,
	alive: bool,
	_:     [2]u8,
}

bench_snapshot :: proc(n: int) {
	ROUNDS :: 2000
	spos, cpos: [dynamic][3]f32
	sunit, cunit: [dynamic]Unit
	defer {
		delete(spos)
		delete(cpos)
		delete(sunit)
		delete(cunit)
	}
	resize(&spos, n)
	resize(&sunit, n)
	for i in 0 ..< n {
		spos[i] = {f32(i), 0, f32(i / 32)}
		sunit[i] = {hp = 100, alive = true}
	}
	scols := [2]wire.Column{wire.column("pos", "f32 f32 f32", &spos), wire.column("unit", "f32 u8 bool _2", &sunit)}
	ccols := [2]wire.Column{wire.column("pos", "f32 f32 f32", &cpos), wire.column("unit", "f32 u8 bool _2", &cunit)}
	ss, cs: wire.Schema
	if !wire.schema_init(&ss, scols[:], context.allocator) || !wire.schema_init(&cs, ccols[:], context.allocator) { return }
	defer {
		wire.schema_destroy(&ss)
		wire.schema_destroy(&cs)
	}
	server: wire.Snap_Server
	client: wire.Snap_Client
	if !wire.snap_server_init(&server, &ss, n, context.allocator) || !wire.snap_client_init(&client, &cs, n, context.allocator) { return }
	defer {
		wire.snap_server_destroy(&server)
		wire.snap_client_destroy(&client)
	}
	peer: wire.Snap_Peer
	full_enc, full_app, delta_enc, delta_app: time.Duration
	bytes_full, bytes_delta: int
	rng := u32(1)
	for round in 0 ..< ROUNDS {
		// About 10% of entities move.
		for i in 0 ..< n {
			rng = rng * 1664525 + 1013904223
			if (rng >> 8) % 10 != 0 { continue }
			spos[i].x += 1
			sunit[i].hp -= 1
		}
		wire.snap_server_capture(&server)
		// The delta goes against the tick before, the client's newest.
		peer.baseline = client.newest
		if round % 2 == 0 {
			// A full snapshot, as to a new client.
			fresh: wire.Snap_Peer
			t0 := time.tick_now()
			pkt, _ := wire.snap_server_encode(&server, &fresh)
			full_enc += time.tick_since(t0)
			bytes_full += len(pkt)
			t0 = time.tick_now()
			if wire.snap_client_apply(&client, pkt) != .None { fmt.println("full refused"); return }
			full_app += time.tick_since(t0)
		}
		t0 := time.tick_now()
		pkt, full := wire.snap_server_encode(&server, &peer)
		if round > 0 { delta_enc += time.tick_since(t0) }
		if full && round > 0 { fmt.println("delta came out full"); return }
		if round % 2 == 0 { continue } // already applied this tick
		bytes_delta += len(pkt)
		t0 = time.tick_now()
		if wire.snap_client_apply(&client, pkt) != .None { fmt.println("delta refused"); return }
		delta_app += time.tick_since(t0)
	}
	per :: proc(d: time.Duration, rounds, n: int) -> f64 { return f64(time.duration_nanoseconds(d)) / f64(rounds * n) }
	fmt.printfln(
		"snapshot  %4d entities of 20 bytes, 10%% moving: full %6d bytes, encode %.2f ns/entity, apply %.2f ns/entity; delta %5d bytes, encode %.2f ns/entity, apply %.2f ns/entity",
		n,
		bytes_full / (ROUNDS / 2),
		per(full_enc, ROUNDS / 2, n),
		per(full_app, ROUNDS / 2, n),
		bytes_delta / (ROUNDS / 2),
		per(delta_enc, ROUNDS - 1, n),
		per(delta_app, ROUNDS / 2, n),
	)
}

// bench_seal times session_seal alone, one packet body of n bytes under each cipher, after a
// real handshake so the context is the one an endpoint uses.
bench_seal :: proc(cipher: wire.Cipher, n: int) {
	ROUNDS :: 200_000
	kp, _ := wire.keypair_generate()
	hc, hs: wire.Handshake
	m1buf, m2buf, pbuf: [256]u8
	prologue := [?]u8{'b', 'e', 'n', 'c', 'h'}
	cli, srv: wire.Session
	m1, _ := wire.handshake_client_begin(&hc, cipher, kp.public, prologue[:], nil, m1buf[:])
	_, ok := wire.handshake_server_read(&hs, cipher, &kp, prologue[:], m1, pbuf[:])
	m2, _ := wire.handshake_server_finish(&hs, nil, m2buf[:], &srv)
	_, ok2 := wire.handshake_client_finish(&hc, m2, pbuf[:], &cli)
	if !ok || !ok2 { fmt.eprintln("bench_seal: handshake failed"); return }
	defer wire.session_destroy(&cli)
	defer wire.session_destroy(&srv)
	buf: [1200]u8
	tag: [wire.TAG_BYTES]u8
	aad: [20]u8
	start := time.tick_now()
	for i in 0 ..< ROUNDS {
		wire.session_seal(&cli, u64(i + 1), aad[:], buf[:n], buf[:n], tag[:])
	}
	ns := f64(time.duration_nanoseconds(time.tick_since(start))) / ROUNDS
	fmt.printfln("seal %-8v %5d B  %7.0f ns/packet", cipher, n, ns)
}

main :: proc() {
	for n in ([?]int{64, 256, 1200}) {
		bench_seal(.ChaCha, n)
		bench_seal(.AES_GCM, n)
	}
	bench_transport("udp", .Udp, false, false)
	bench_transport("udp gso", .Udp, true, false)
	bench_transport("udp gro", .Udp, false, true)
	bench_transport("udp gso gro", .Udp, true, true)
	bench_transport("ring", .Ring, false, false)
	bench_endpoint("udp encrypted", .Udp, .Encrypted)
	bench_endpoint("udp plaintext", .Udp, .Plaintext)
	bench_endpoint("udp gso gro encrypted", .Udp, .Encrypted, true)
	bench_endpoint("udp gso gro plaintext", .Udp, .Plaintext, true)
	bench_endpoint("ring encrypted", .Ring, .Encrypted)
	bench_endpoint("ring plaintext", .Ring, .Plaintext)
	bench_endpoint("udp aes-gcm", .Udp, .Encrypted, cipher = .AES_GCM)
	bench_endpoint("udp gso gro aes-gcm", .Udp, .Encrypted, true, .AES_GCM)
	bench_endpoint("ring aes-gcm", .Ring, .Encrypted, cipher = .AES_GCM)
	for n in ([?]int{256, 1024, 3000}) { bench_snapshot(n) }
}
