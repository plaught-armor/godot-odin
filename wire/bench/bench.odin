// Benchmarks for package wire: datagrams per second through the transport (UDP with and without
// GSO and GRO, and the Ring link), messages per second through a connected pair of endpoints
// (both backends, encrypted and plaintext), nanoseconds per entity to encode and apply
// snapshots, and nanoseconds and bytes per one-off message (messages.odin). Run: odin run wire/bench -o:speed
package wire_bench

import "core:fmt"
import "core:os"
import "core:time"
import "../transport"
import "../crypto"
import "../endpoint"
import "../codec"

DGRAM :: 1200
BATCH :: 64

// Sends `total` DGRAM-byte datagrams from a to b in batches of BATCH, each batch drained before
// the next so no socket buffer overflows. Returns the datagrams b got and the time.
transport_run :: proc(a, b: ^transport.Transport, to: transport.Addr, total: int) -> (got: int, took: time.Duration) {
	start := time.tick_now()
	for sent := 0; sent < total; sent += BATCH {
		tx := transport.tx_begin(a, BATCH)
		for &d in tx {
			d.len, d.addr = DGRAM, to
			d.buf[0] = u8(sent)
		}
		k := transport.send_batch(a, len(tx), 0)
		want := got + k
		for spin := 0; got < want && spin < 100_000; spin += 1 {
			got += len(transport.recv_batch(b, 0))
			transport.recv_done(b)
		}
	}
	return got, time.tick_since(start)
}

bench_transport :: proc(name: string, backend: transport.Backend, gso, gro: bool) {
	TOTAL :: 400_000
	a, b: transport.Transport
	link: transport.Ring_Link
	lo := transport.addr4(127, 0, 0, 1, 0)
	ca := transport.Config{backend = backend, bind = lo, gso = gso, tx_slots = BATCH}
	cb := transport.Config{backend = backend, bind = lo, gro = gro, rx_slots = BATCH}
	if backend == .Ring {
		if !transport.ring_link_init(&link, 1024, transport.MTU_DEFAULT, context.allocator) { return }
		ca.link, cb.link, cb.side = &link, &link, 1
	}
	defer if backend == .Ring { transport.ring_link_destroy(&link, context.allocator) }
	if !transport.open(&a, ca, context.allocator) || !transport.open(&b, cb, context.allocator) {
		fmt.printfln("%s: open refused", name)
		return
	}
	defer {
		transport.close(&a)
		transport.close(&b)
	}
	to := transport.local(&b) if backend == .Udp else transport.Addr{}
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
	se, ce:    endpoint.Endpoint,
	link:      transport.Ring_Link,
	conn:      endpoint.Conn_Handle,
	live:      bool,
	connected: bool,
	got:       int,
}

pair_server_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	p := (^Pair)(user)
	if ev.kind == .Connected { p.conn, p.live = ev.conn, true }
}

pair_client_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	p := (^Pair)(user)
	#partial switch ev.kind {
	case .Connected: p.connected = true
	case .Message:   p.got += 1
	}
}

bench_endpoint :: proc(name: string, backend: transport.Backend, security: endpoint.Security, gso_gro := false, cipher := crypto.Cipher.ChaCha, tag := crypto.TAG_BYTES) {
	TOTAL :: 200_000
	MSG :: 1100
	p := new(Pair)
	defer free(p)
	channels := [1]endpoint.Channel_Kind{.Unreliable}
	kp, _ := crypto.keypair_generate()
	cfg := endpoint.Config {
		security   = security,
		cipher     = cipher,
		tag        = tag,
		build_hash = 1,
		channels   = channels[:],
		max_conns  = 1,
		user       = p,
	}
	cfg.transport.backend = backend
	cfg.transport.tx_slots, cfg.transport.rx_slots = BATCH, BATCH
	cfg.transport.gso, cfg.transport.gro = gso_gro, gso_gro
	if backend == .Ring {
		if !transport.ring_link_init(&p.link, 1024, transport.MTU_DEFAULT, context.allocator) { return }
		cfg.transport.link = &p.link
	} else {
		cfg.transport.bind = transport.addr4(127, 0, 0, 1, 0)
	}
	defer if backend == .Ring { transport.ring_link_destroy(&p.link, context.allocator) }
	scfg, ccfg := cfg, cfg
	scfg.role, scfg.keypair, scfg.on_event = .Server, kp, pair_server_events
	ccfg.role, ccfg.server_public, ccfg.on_event, ccfg.transport.side = .Client, kp.public, pair_client_events, 1
	if !endpoint.open(&p.se, scfg, context.allocator) { return }
	defer endpoint.close(&p.se, time.tick_now()._nsec)
	if !endpoint.open(&p.ce, ccfg, context.allocator) { return }
	defer endpoint.close(&p.ce, time.tick_now()._nsec)
	to := transport.Addr{} if backend == .Ring else transport.addr4(127, 0, 0, 1, transport.local(&p.se.t).port)
	endpoint.connect(&p.ce, to, nil, time.tick_now()._nsec)
	for _ in 0 ..< 1000 {
		now := time.tick_now()._nsec
		endpoint.poll(&p.ce, now)
		endpoint.flush(&p.ce, now)
		endpoint.poll(&p.se, now)
		endpoint.flush(&p.se, now)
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
			if endpoint.send(&p.se, p.conn, 0, msg[:], now) != .Ok { refused += 1 }
		}
		endpoint.flush(&p.se, now)
		want := sent + 32 - refused
		for spin := 0; p.got < want && spin < 100_000; spin += 1 { endpoint.poll(&p.ce, now) }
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

// bench_snapshot times the codec driver on n Bench_Units, 10% moving each tick, against the
// previous tick: the stage 1 bench's rows and motion. It returns the delta encode ns per entity.
bench_snapshot :: proc(n: int, cd: ^codec.Codec, shuffle: string) -> f64 {
	ROUNDS :: 2000
	units := make(#soa[]Bench_Unit, n)
	got := make(#soa[]Bench_Unit, n)
	defer delete(units)
	defer delete(got)
	server: codec.Server
	client: codec.Client
	max_n := []int{n}
	if !codec.server_init(&server, cd, max_n, {&units}, context.allocator) { return -1 }
	defer codec.server_destroy(&server)
	if !codec.client_init(&client, cd, max_n, {&got}, context.allocator) { return -1 }
	defer codec.client_destroy(&client)
	for i in 0 ..< n {
		id, _ := codec.server_spawn(&server, 0)
		units[id] = {pos = {f32(i), 0, f32(i / 32)}, hp = 1000, alive = true}
	}
	peer: codec.Peer
	full_enc, full_app, delta_enc, delta_app: time.Duration
	bytes_full, bytes_delta: int
	rng := u32(1)
	for round in 0 ..< ROUNDS {
		for i in 0 ..< n {
			rng = rng * 1664525 + 1013904223
			if (rng >> 8) % 10 != 0 { continue }
			units[i].pos.x += 1
			units[i].hp -= 1
		}
		codec.server_capture(&server)
		// The delta goes against the tick before, the client's newest.
		codec.server_ack(&server, &peer, codec.client_ack(&client))
		if round % 2 == 0 {
			// A full snapshot, as to a new client.
			fresh: codec.Peer
			t0 := time.tick_now()
			pkt, _ := codec.server_encode(&server, &fresh)
			full_enc += time.tick_since(t0)
			bytes_full += len(pkt)
			t0 = time.tick_now()
			if codec.client_apply(&client, pkt) != .None { fmt.eprintln("full refused"); return -1 }
			full_app += time.tick_since(t0)
		}
		t0 := time.tick_now()
		pkt, full := codec.server_encode(&server, &peer)
		if round > 0 { delta_enc += time.tick_since(t0) }
		if full && round > 0 { fmt.eprintln("delta came out full"); return -1 }
		if round % 2 == 0 { continue } // already applied this tick
		bytes_delta += len(pkt)
		t0 = time.tick_now()
		if codec.client_apply(&client, pkt) != .None { fmt.eprintln("delta refused"); return -1 }
		delta_app += time.tick_since(t0)
	}
	if server.capture[0].clamped + server.capture[0].nonfinite != 0 { fmt.eprintln("capture faults"); return -1 }
	per :: proc(d: time.Duration, rounds, n: int) -> f64 { return f64(time.duration_nanoseconds(d)) / f64(rounds * n) }
	fb := f64(bytes_full) / f64(ROUNDS / 2)
	db := f64(bytes_delta) / f64(ROUNDS / 2)
	enc := per(delta_enc, ROUNDS - 1, n)
	fmt.printfln(
		"snapshot  %4d entities, 10%% moving, shuffle %-3s: full %6.0f B (%.2f B/entity), encode %.2f ns/entity, apply %.2f ns/entity; delta %5.0f B (%.2f B/moving entity), encode %.2f ns/entity, apply %.2f ns/entity",
		n, shuffle,
		fb, fb / f64(n),
		per(full_enc, ROUNDS / 2, n),
		per(full_app, ROUNDS / 2, n),
		db, db / (f64(n) / 10),
		enc,
		per(delta_app, ROUNDS / 2, n),
	)
	return enc
}

// bench_seal times session_seal alone, one packet body of n bytes under each cipher, after a
// real handshake so the context is the one an endpoint uses.
bench_seal :: proc(cipher: crypto.Cipher, n: int, tag_bytes := crypto.TAG_BYTES) {
	ROUNDS :: 200_000
	kp, _ := crypto.keypair_generate()
	hc, hs: crypto.Handshake
	m1buf, m2buf, pbuf: [256]u8
	prologue := [?]u8{'b', 'e', 'n', 'c', 'h'}
	cli, srv: crypto.Session
	m1, _ := crypto.handshake_client_begin(&hc, cipher, kp.public, prologue[:], nil, m1buf[:])
	_, ok := crypto.handshake_server_read(&hs, cipher, &kp, prologue[:], m1, pbuf[:])
	m2, _ := crypto.handshake_server_finish(&hs, nil, m2buf[:], &srv)
	_, ok2 := crypto.handshake_client_finish(&hc, m2, pbuf[:], &cli)
	if !ok || !ok2 { fmt.eprintln("bench_seal: handshake failed"); return }
	defer crypto.session_destroy(&cli)
	defer crypto.session_destroy(&srv)
	crypto.session_set_tag(&cli, cipher, tag_bytes)
	buf: [1200]u8
	tag: [crypto.TAG_BYTES]u8
	aad: [20]u8
	start := time.tick_now()
	for i in 0 ..< ROUNDS {
		crypto.session_seal(&cli, u64(i + 1), aad[:], buf[:n], buf[:n], tag[:tag_bytes])
	}
	ns := f64(time.duration_nanoseconds(time.tick_since(start))) / ROUNDS
	fmt.printfln("seal %-8v tag %2d %5d B  %7.0f ns/packet", cipher, tag_bytes, n, ns)
}

main :: proc() {
	// "wbench snapshot" runs only the codec rows, "wbench messages" only the message rows, for
	// profiling them.
	arg := os.args[1] if len(os.args) >= 2 else ""
	if arg != "snapshot" && arg != "messages" { bench_io() }
	if arg != "messages" { bench_codec() }
	if !bench_messages() { os.exit(1) }
}

bench_io :: proc() {
	for n in ([?]int{64, 256, 1200}) {
		bench_seal(.ChaCha, n)
		bench_seal(.AES, n)
		bench_seal(.ChaCha, n, crypto.SHORT_TAG_BYTES)
		bench_seal(.AES, n, crypto.SHORT_TAG_BYTES)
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
	bench_endpoint("udp aes-gcm", .Udp, .Encrypted, cipher = .AES)
	bench_endpoint("udp gso gro aes-gcm", .Udp, .Encrypted, true, .AES)
	bench_endpoint("ring aes-gcm", .Ring, .Encrypted, cipher = .AES)
	// The default 8-byte tags (the rows above keep 16, for comparison with earlier runs).
	bench_endpoint("udp encrypted tag8", .Udp, .Encrypted, tag = crypto.SHORT_TAG_BYTES)
	bench_endpoint("udp gso gro enc tag8", .Udp, .Encrypted, true, tag = crypto.SHORT_TAG_BYTES)
	bench_endpoint("ring encrypted tag8", .Ring, .Encrypted, tag = crypto.SHORT_TAG_BYTES)
	bench_endpoint("udp aes tag8", .Udp, .Encrypted, cipher = .AES, tag = crypto.SHORT_TAG_BYTES)
	bench_endpoint("ring aes tag8", .Ring, .Encrypted, cipher = .AES, tag = crypto.SHORT_TAG_BYTES)
}

bench_codec :: proc() {
	// Stage 1's delta encode, ns per entity: the codec must not be slower.
	stage1 := [3]f64{5.38, 4.50, 4.31}
	on, ok_on := on_codec()
	off, ok_off := off_codec()
	if !ok_on || !ok_off { os.exit(1) }
	slow := false
	for n, i in ([3]int{256, 1024, 3000}) {
		bench_snapshot(n, &off, "off")
		enc := bench_snapshot(n, &on, "on")
		if enc < 0 || enc > stage1[i] {
			fmt.eprintfln("FAIL: snapshot %d delta encode %.2f ns/entity, stage 1 %.2f", n, enc, stage1[i])
			slow = true
		}
	}
	if slow { os.exit(1) }
}
