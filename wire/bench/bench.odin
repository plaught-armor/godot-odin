// Benchmarks for package wire: datagrams per second through the transport (UDP with and without
// GSO and GRO, and the Ring link), messages per second through a connected pair of endpoints
// (both backends, encrypted and plaintext), nanoseconds per entity to encode and apply
// snapshots, and nanoseconds and bytes per one-off message (messages.odin). Run: odin run wire/bench -o:speed
package wire_bench

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strconv"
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

// With any_addr the receiver binds to every address and reports the one each datagram came to.
bench_transport :: proc(name: string, backend: transport.Backend, gso, gro: bool, any_addr := false) {
	TOTAL :: 400_000
	a, b: transport.Transport
	link: transport.Ring_Link
	lo := transport.addr4(127, 0, 0, 1, 0)
	ca := transport.Config{backend = backend, bind = lo, gso = gso, tx_slots = BATCH}
	cb := transport.Config{backend = backend, bind = lo, gro = gro, rx_slots = BATCH}
	if any_addr { cb.bind, cb.report_local = {}, true }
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
	to := transport.Addr{} if backend == .Ring else transport.addr4(127, 0, 0, 1, transport.local(&b).port)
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

// With any_addr the server binds to every address, so each of its datagrams names the one to leave from.
bench_endpoint :: proc(name: string, backend: transport.Backend, security: endpoint.Security, gso_gro := false, cipher := crypto.Cipher.ChaCha, tag := crypto.TAG_BYTES, any_addr := false) {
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
	if any_addr { scfg.transport.bind = {} }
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
	peer, fresh: codec.Peer
	if !codec.peer_init(&server, &peer) { return -1 }
	defer codec.peer_destroy(&server, &peer)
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
			if !codec.peer_init(&server, &fresh) { return -1 }
			t0 := time.tick_now()
			pkt, _ := codec.server_encode(&server, &fresh)
			full_enc += time.tick_since(t0)
			codec.peer_destroy(&server, &fresh)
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
	// profiling them, "wbench io" only the cipher, transport and endpoint rows, "wbench uring" only the .Uring gate and "wbench flood" only the flood gate
	// (flood.odin), "wbench rekey" only the rekey rows (rekey.odin), "wbench hello" only the forged
	// hello rows (hello.odin), "wbench view" only the culling and budget rows (view.odin), "wbench layout" only the layout rows (layout.odin), "wbench predict" only the
	// prediction rows (predict.odin), "wbench watch" only the watch rows (watch.odin), "wbench record" only the record and replay
	// rows (record.odin). Every row runs even when a gate before it failed; the failures are printed
	// together at the end, and any fails the run.
	arg := os.args[1] if len(os.args) >= 2 else ""
	switch arg {
	case "io": bench_io()
	case "uring": bench_uring()
	case "flood": bench_flood()
	case "predict": bench_predict()
	case "rekey": bench_rekey()
	case "hello": bench_hello()
	case "record": bench_record()
	case "watch": bench_watch()
	case "view": bench_view()
	case "view-once": bench_view(true)
	case "view-full": bench_view(full = true)
	case "view-par":
		counts := make([dynamic]int)
		defer delete(counts)
		for a in os.args[2:] {
			n, nok := strconv.parse_int(a)
			if !nok || n < 1 {
				gate_fail("view-par: %q is not a worker count", a)
				return
			}
			append(&counts, n)
		}
		if len(counts) == 0 { append(&counts, 1, 2, 4, 8, 16) }
		bench_view_par(counts[:])
	case "layout":
		only := 0
		if len(os.args) >= 3 { only, _ = strconv.parse_int(os.args[2]) }
		bench_layout(only)
	case:
		if arg != "snapshot" && arg != "messages" { bench_io() }
		if arg == "" {
			bench_rekey()
			bench_hello()
			bench_uring()
			bench_flood()
			bench_view()
			bench_predict()
			bench_watch()
			bench_record()
		}
		if arg != "messages" { bench_codec() }
		if !bench_messages() { gate_fail("message bench: its FAIL lines are above") }
	}
	if len(gate_failures) > 0 {
		fmt.eprintfln("%d gate(s) failed:", len(gate_failures))
		for f in gate_failures { fmt.eprintfln("  %s", f) }
		os.exit(1)
	}
}

// Every gate that failed this run, printed together at its end.
gate_failures: [dynamic]string

// Records a failed gate and prints it where it happened; the run goes on.
gate_fail :: proc(format: string, args: ..any) {
	msg := fmt.aprintf(format, ..args)
	fmt.eprintfln("FAIL: %s", msg)
	append(&gate_failures, msg)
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
	bench_transport("uring", .Uring, false, false)
	bench_transport("uring gso gro", .Uring, true, true)
	bench_transport("udp any", .Udp, false, false, true)
	bench_transport("udp any gso gro", .Udp, true, true, true)
	bench_transport("uring any gso gro", .Uring, true, true, true)
	bench_endpoint("udp encrypted", .Udp, .Encrypted)
	bench_endpoint("udp plaintext", .Udp, .Plaintext)
	bench_endpoint("udp gso gro encrypted", .Udp, .Encrypted, true)
	bench_endpoint("udp gso gro plaintext", .Udp, .Plaintext, true)
	bench_endpoint("ring encrypted", .Ring, .Encrypted)
	bench_endpoint("ring plaintext", .Ring, .Plaintext)
	bench_endpoint("uring encrypted", .Uring, .Encrypted)
	bench_endpoint("uring gso gro encrypted", .Uring, .Encrypted, true)
	bench_endpoint("uring encrypted tag8", .Uring, .Encrypted, tag = crypto.SHORT_TAG_BYTES)
	bench_endpoint("udp any encrypted", .Udp, .Encrypted, any_addr = true)
	bench_endpoint("udp any gso gro enc", .Udp, .Encrypted, true, any_addr = true)
	bench_endpoint("uring any gso gro enc", .Uring, .Encrypted, true, any_addr = true)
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

// How much slower shuffle on may delta encode than shuffle off, in the same run.
SHUFFLE_SLACK :: 0.10

bench_codec :: proc() {
	// Stage 1's delta encode in ns per entity, measured on the reference CPU (docs/api/netsync.md):
	// printed for comparison only, since absolute ns do not carry across machines. The gate holds
	// shuffle on to within SHUFFLE_SLACK of shuffle off, both timed in this run.
	stage1 := [3]f64{5.38, 4.50, 4.31}
	on, ok_on := on_codec()
	off, ok_off := off_codec()
	if !ok_on || !ok_off {
		gate_fail("snapshot: the codec did not build")
		return
	}
	for n, i in ([3]int{256, 1024, 3000}) {
		base := bench_snapshot(n, &off, "off")
		enc := bench_snapshot(n, &on, "on")
		if enc < 0 || base < 0 {
			gate_fail("snapshot %d: a run failed (on %.2f, off %.2f)", n, enc, base)
			continue
		}
		pass := enc <= base * (1 + SHUFFLE_SLACK)
		fmt.printfln("snapshot %4d delta encode: shuffle on %.2f, off %.2f ns/entity (%+.1f%%, allowed +%.0f%%) %s; stage 1 %.2f on the reference CPU, reference only", n, enc, base, (enc / base - 1) * 100, SHUFFLE_SLACK * 100, "pass" if pass else "FAIL", stage1[i])
		if !pass { gate_fail("snapshot %d delta encode: shuffle on %.2f ns/entity, off %.2f, allowed +%.0f%%", n, enc, base, SHUFFLE_SLACK * 100) }
	}
}

// The .Uring gate: one server transport, .Udp or .Uring, facing n .Udp clients on loopback.
// Receive: each client sends one URING_RX_BYTES datagram a round, then the server drains them;
// only the drain is timed. Send: the server sends one DGRAM-byte datagram to each client a round,
// in send_batch calls of BATCH; only the sends are timed, and the clients drain after. Loopback
// delivers inside sendmsg, so every datagram of a round is queued before its drain starts.
// Only receive is gated (.Uring sends are the Udp backend's sendmmsg, so the tx columns are
// report-only). Each n also gets an A/A row, two .Udp servers, which shows the noise floor: with
// identical code the second server has measured up to about 1-2% off the first, mostly slower.
// Tails: each row also prints p99, p99.9 and max over the rounds' ns per datagram. The gate rows
// hold .Uring's rx p99 to no more than .Udp's plus an allowance: the larger of the A/A row's
// p99 gap over its pooled rounds at the same n, and URING_TAIL_FLOOR of .Udp's p99. Each run takes
// at least URING_MIN_ROUNDS rounds, so a p99 never rests on a handful of them. The tx tail is
// reported only, as the tx median is.
URING_RX_BYTES :: 100
URING_RUNS :: 5 // interleaved runs per row, of which the median is reported
URING_TARGET :: 100_000 // datagrams per direction per run
URING_MIN_ROUNDS :: 1000 // rounds per run at the least, for a p99 over enough of them
URING_IDLE :: 8 // empty polls in a row that end a drain
URING_TAIL_FLOOR :: 0.03 // the least rx p99 allowance, a share of .Udp's p99

Uring_Row :: struct {
	rx_ns, tx_ns: f64, // server nanoseconds per datagram received, per datagram sent
	drops:        int, // datagrams the clients sent that the server never got
	tx_short:     int, // datagrams the server's send_batch did not take
	nobufs:       int, // the server's rx_nobufs
	rearms:       int, // the server's rx_rearms
	rx_tail:      Tail, // over the rounds' ns per datagram received
	tx_tail:      Tail, // over the rounds' ns per datagram sent
}

// Tail percentiles over rounds. A batch receive hands datagrams over together, so the sample is a
// round's time over its datagrams, one per round: the tail is the slow rounds, not slow datagrams.
Tail :: struct {
	p99, p999, max: f64,
	samples:        int,
}

// The tail of samples; sorts them.
tail_of :: proc(samples: []f64) -> Tail {
	if len(samples) == 0 { return {} }
	slice.sort(samples)
	at :: proc(s: []f64, p: f64) -> f64 { return s[min(len(s) - 1, int(math.ceil(p * f64(len(s)))) - 1)] }
	return {p99 = at(samples, 0.99), p999 = at(samples, 0.999), max = samples[len(samples) - 1], samples = len(samples)}
}

// Opens n .Udp clients, each with small buffers so a thousand of them stay cheap.
uring_clients :: proc(n: int) -> ([]transport.Transport, bool) {
	cs := make([]transport.Transport, n)
	lo := transport.addr4(127, 0, 0, 1, 0)
	for &c, i in cs {
		cfg := transport.Config{backend = .Udp, bind = lo, tx_slots = 1, rx_slots = 4, sock_buf = 64 << 10}
		if !transport.open(&c, cfg, context.allocator) {
			uring_clients_close(cs[:i])
			return nil, false
		}
	}
	return cs, true
}

uring_clients_close :: proc(cs: []transport.Transport) {
	for &c in cs { transport.close(&c) }
	delete(cs)
}

// One run against a fresh pair of servers, a .Udp one at [0] and a `second` one at [1]. Rounds
// alternate between them, and which goes first flips each round, so drift in clock speed or cache
// state lands on both. Refuses when a server did not open as its backend (open logged why), so a
// fallback never passes for a .Uring number.
uring_run :: proc(cs: []transport.Transport, rx_slots: int, second: transport.Backend, samples: ^[2][2][dynamic]f64 = nil) -> (rows: [2]Uring_Row, ok: bool) {
	backends := [2]transport.Backend{.Udp, second}
	ss: [2]transport.Transport
	opened := 0
	defer for k in 0 ..< opened { transport.close(&ss[k]) }
	for k in 0 ..< 2 {
		cfg := transport.Config{backend = backends[k], bind = transport.addr4(127, 0, 0, 1, 0), rx_slots = rx_slots, tx_slots = BATCH}
		if !transport.open(&ss[k], cfg, context.allocator) { return }
		opened += 1
		if ss[k].backend != backends[k] { return }
	}
	n := len(cs)
	rounds := max(URING_TARGET / n, URING_MIN_ROUNDS)
	took: [2][2]time.Duration // [server][rx, tx]
	got, sent: [2]int
	for r in 0 ..< 2 * rounds {
		k := (r + r / 2) % 2 // 0 1 1 0 0 1 1 0: each server first in half the pairs
		s := &ss[k]
		to := transport.addr4(127, 0, 0, 1, transport.local(s).port)
		want := 0
		for &c in cs {
			tx := transport.tx_begin(&c, 1)
			tx[0].len, tx[0].addr = URING_RX_BYTES, to
			tx[0].buf[0] = u8(r)
			want += transport.send_batch(&c, 1, 0)
		}
		have := 0
		start := time.tick_now()
		for idle := 0; have < want && idle < URING_IDLE; {
			got_now := len(transport.recv_batch(s, 0))
			transport.recv_done(s)
			have += got_now
			idle = 0 if got_now > 0 else idle + 1
		}
		rx_took := time.tick_since(start)
		took[k][0] += rx_took
		if samples != nil && have > 0 { append(&samples[k][0], f64(time.duration_nanoseconds(rx_took)) / f64(have)) }
		got[k] += have
		rows[k].drops += want - have
		start = time.tick_now()
		for i := 0; i < n; i += BATCH {
			tx := transport.tx_begin(s, min(BATCH, n - i))
			for &d, j in tx {
				d.len, d.addr = DGRAM, transport.local(&cs[i + j])
				d.buf[0] = u8(r)
			}
			sent_now := transport.send_batch(s, len(tx), 0)
			sent[k] += sent_now
			rows[k].tx_short += len(tx) - sent_now
		}
		tx_took := time.tick_since(start)
		took[k][1] += tx_took
		if samples != nil { append(&samples[k][1], f64(time.duration_nanoseconds(tx_took)) / f64(n)) }
		for &c in cs {
			_ = transport.recv_batch(&c, 0)
			transport.recv_done(&c)
		}
	}
	for k in 0 ..< 2 {
		rows[k].rx_ns = f64(time.duration_nanoseconds(took[k][0])) / f64(max(got[k], 1))
		rows[k].tx_ns = f64(time.duration_nanoseconds(took[k][1])) / f64(max(sent[k], 1))
		rows[k].nobufs, rows[k].rearms = ss[k].stats.rx_nobufs, ss[k].stats.rx_rearms
	}
	return rows, true
}

// One warm-up run, then URING_RUNS runs. Times are medians; the counts are summed over the runs.
uring_median :: proc(cs: []transport.Transport, rx_slots: int, second: transport.Backend) -> (udp, ur: Uring_Row, ok: bool) {
	uring_run(cs, rx_slots, second) or_return
	times: [2][2][URING_RUNS]f64 // [backend][rx, tx][run]
	samples: [2][2][dynamic]f64 // [backend][rx, tx], every round of every run
	defer for b in 0 ..< 2 { for d in 0 ..< 2 { delete(samples[b][d]) } }
	sums: [2]Uring_Row
	for run in 0 ..< URING_RUNS {
		rows := uring_run(cs, rx_slots, second, &samples) or_return
		for b in 0 ..< 2 {
			times[b][0][run], times[b][1][run] = rows[b].rx_ns, rows[b].tx_ns
			sums[b].drops += rows[b].drops
			sums[b].tx_short += rows[b].tx_short
			sums[b].nobufs += rows[b].nobufs
			sums[b].rearms += rows[b].rearms
		}
	}
	for b in 0 ..< 2 {
		for d in 0 ..< 2 { slice.sort(times[b][d][:]) }
		sums[b].rx_ns, sums[b].tx_ns = times[b][0][URING_RUNS / 2], times[b][1][URING_RUNS / 2]
		sums[b].rx_tail, sums[b].tx_tail = tail_of(samples[b][0][:]), tail_of(samples[b][1][:])
	}
	return sums[0], sums[1], true
}

// How a row is judged: the A/A rows are the noise floor, the gate rows (.Uring at the default
// 64 slots) pass or fail, and the rx_slots sweep is reported only.
Uring_Judge :: enum { Floor, Gate, Report }

// Prints one row; true when the second server receives no slower than the .Udp one, drops no more,
// and its rx p99 is within allow of .Udp's. The tx columns are reported, not judged.
uring_row :: proc(label: string, n, rx_slots: int, udp, ur: Uring_Row, judge: Uring_Judge, allow: f64 = 0) -> bool {
	tail_ok := ur.rx_tail.p99 <= udp.rx_tail.p99 + allow
	pass := ur.rx_ns <= udp.rx_ns && ur.drops <= udp.drops && tail_ok
	verdict := [Uring_Judge]string{.Floor = "noise floor", .Gate = "pass" if pass else "FAIL", .Report = "report"}
	fmt.printfln(
		"%-9s n %4d rx_slots %4d  rx ns %6.1f %6.1f (%+5.1f%%)  tx ns %6.1f %6.1f (%+5.1f%%, report)  drops %d/%d  tx short %d/%d  nobufs %d  rearms %d  %s",
		label,
		n,
		rx_slots,
		udp.rx_ns,
		ur.rx_ns,
		(ur.rx_ns / udp.rx_ns - 1) * 100,
		udp.tx_ns,
		ur.tx_ns,
		(ur.tx_ns / udp.tx_ns - 1) * 100,
		udp.drops,
		ur.drops,
		udp.tx_short,
		ur.tx_short,
		ur.nobufs,
		ur.rearms,
		verdict[judge],
	)
	tails := [2][2]Tail{{udp.rx_tail, ur.rx_tail}, {udp.tx_tail, ur.tx_tail}}
	for d in 0 ..< 2 {
		a, b := tails[d][0], tails[d][1]
		how := verdict[judge]
		if judge == .Gate { how = fmt.tprintf("allowed +%.1f, %s", allow, "pass" if tail_ok else "FAIL") if d == 0 else "report" }
		fmt.printfln(
			"          %s tail over %d/%d rounds  p99 %7.1f %7.1f (%+5.1f%%, %s)  p99.9 %7.1f %7.1f  max %8.1f %8.1f",
			"rx" if d == 0 else "tx",
			a.samples,
			b.samples,
			a.p99,
			b.p99,
			(b.p99 / a.p99 - 1) * 100,
			how,
			a.p999,
			b.p999,
			a.max,
			b.max,
		)
	}
	return pass
}

// The gate rows (udp/uring at rx_slots 64, n 64, 256 and 1024) must all pass; the A/A rows
// (udp/udp) are the noise floor, and the rx_slots sweep at n 1024 is reported only. A gate row that
// fails runs once more under the same bound, and the gate takes the rerun: a regression fails both.
bench_uring :: proc() {
	for n in ([?]int{64, 256, 1024}) {
		cs, ok := uring_clients(n)
		if !ok {
			gate_fail("uring n %d: client open refused", n)
			continue
		}
		defer uring_clients_close(cs)
		a, b, ran := uring_median(cs, 64, .Udp)
		if !ran {
			gate_fail("uring n %d: server open refused", n)
			continue
		}
		uring_row("udp/udp", n, 64, a, b, .Floor)
		gap := abs(b.rx_tail.p99 - a.rx_tail.p99) // the A/A row's pooled rx p99 gap: the tail noise floor at this n
		sweep := [?]int{64, 256, 1024} if n == 1024 else [?]int{64, 0, 0}
		for rx_slots in sweep {
			if rx_slots == 0 { continue }
			udp, ur, swept := uring_median(cs, rx_slots, .Uring)
			if !swept {
				gate_fail("uring n %d rx_slots %d: server open refused or fell back", n, rx_slots)
				continue
			}
			allow := max(gap, URING_TAIL_FLOOR * udp.rx_tail.p99)
			judge := Uring_Judge.Gate if rx_slots == 64 else .Report
			if uring_row("udp/uring", n, rx_slots, udp, ur, judge, allow) || judge != .Gate { continue }
			// Confirm on fail: one noisy run can miss the bound with no regression, so the pair runs
			// once more under the same bound and the gate takes the rerun. Both attempts print.
			fmt.printfln("uring n %d: gate failed on the first attempt, rerunning the pair once", n)
			first_udp, first_ur := udp, ur
			udp, ur, swept = uring_median(cs, rx_slots, .Uring)
			if !swept {
				gate_fail("uring n %d rx_slots %d: server open refused or fell back on the rerun", n, rx_slots)
				continue
			}
			allow = max(gap, URING_TAIL_FLOOR * udp.rx_tail.p99)
			if uring_row("rerun", n, rx_slots, udp, ur, judge, allow) {
				fmt.printfln("uring n %d: passed on the rerun (first attempt: rx %.1f/%.1f ns, drops %d/%d, rx p99 %.1f/%.1f)", n, first_udp.rx_ns, first_ur.rx_ns, first_udp.drops, first_ur.drops, first_udp.rx_tail.p99, first_ur.rx_tail.p99)
				continue
			}
			gate_fail("uring n %d: failed twice; rerun rx %.1f/%.1f ns, drops %d/%d, rx p99 %.1f/%.1f (allowed +%.1f)", n, udp.rx_ns, ur.rx_ns, udp.drops, ur.drops, udp.rx_tail.p99, ur.rx_tail.p99, allow)
		}
	}
}
