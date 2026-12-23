package wire_bench

import "core:fmt"
import "core:time"
import "../crypto"
import "../endpoint"
import "../token"
import "../transport"

// What a forged hello costs a server ("wbench hello"), with the hello limits out of the way: one
// whose connect token is forged, on a server that takes only clients with one, and one whose
// handshake message is forged, on a server that takes anyone. The first must cost less: a server
// opens the token before it does any elliptic curve work.
bench_hello :: proc() {
	kp, kok := crypto.keypair_generate()
	key := token.key_generate()
	ticket, tok := token.issue(&key, kp.public, 1, time.time_to_unix(time.now()) + 60)
	if !kok || !tok { gate_fail("bench_hello: no key or ticket"); return }
	ticket.sealed[100] ~= 1
	with := bench_hello_run(kp, &key, &ticket)
	without := bench_hello_run(kp, nil, nil)
	fmt.printfln("hello   forged token %6.0f ns   forged handshake %6.0f ns (%.0fx)", with, without, without / with)
	if with >= without { gate_fail("bench_hello: a forged token costs %.0f ns, a forged handshake %.0f ns", with, without) }
}

// The server's ns for each of many copies of one forged hello: with a ticket, a hello that carries it.
bench_hello_run :: proc(kp: crypto.Keypair, key: ^token.Key, ticket: ^token.Ticket) -> f64 {
	BATCH :: 64
	ROUNDS :: 500
	link: transport.Ring_Link
	if !transport.ring_link_init(&link, 2 * BATCH, transport.MTU_DEFAULT, context.allocator) { gate_fail("bench_hello: out of memory"); return 0 }
	defer transport.ring_link_destroy(&link, context.allocator)
	channels := [?]endpoint.Channel_Kind{.Reliable}
	quiet :: proc(level: transport.Log_Level, msg: string) {} // the server logs the first forged one
	MANY :: 1 << 30
	sc := endpoint.Config{role = .Server, keypair = kp, channels = channels[:], hello_rate = MANY, hello_burst = MANY, global_rate = MANY, global_burst = MANY}
	if key != nil { sc.tokens, sc.token_key = true, key^ }
	sc.transport = {backend = .Ring, link = &link, side = 0, log = quiet}
	cc := endpoint.Config{role = .Client, server_public = kp.public, channels = channels[:]}
	cc.transport = {backend = .Ring, link = &link, side = 1, log = quiet}
	s, c: endpoint.Endpoint
	if !endpoint.open(&s, sc, context.allocator) { gate_fail("bench_hello: the server does not open"); return 0 }
	defer endpoint.close(&s, 0)
	if !endpoint.open(&c, cc, context.allocator) { gate_fail("bench_hello: the client does not open"); return 0 }
	defer endpoint.close(&c, 0)
	now := i64(1_000_000_000)
	if !endpoint.connect(&c, {}, nil, now, ticket) { gate_fail("bench_hello: no hello"); return 0 }
	if ticket == nil { c.hello[endpoint.HELLO_HEADER + 40] ~= 1 } // in the handshake message's tag
	spent: time.Duration
	for _ in 0 ..< ROUNDS {
		now += 1_000_000
		tx := transport.tx_begin(&c.t, BATCH)
		for &d in tx {
			d.len = copy(d.buf, c.hello)
			d.addr = {}
		}
		sent := transport.send_batch(&c.t, len(tx), now)
		start := time.tick_now()
		endpoint.poll(&s, now)
		spent += time.tick_since(start)
		if sent != BATCH { gate_fail("bench_hello: %d of %d hellos left", sent, BATCH); return 0 }
		for len(transport.recv_batch(&c.t, now)) > 0 { transport.recv_done(&c.t) }
	}
	refused := s.stats.token_bad if ticket != nil else s.stats.handshake_failed
	if refused != BATCH * ROUNDS { gate_fail("bench_hello: %d of %d forged hellos were read as such", refused, BATCH * ROUNDS) }
	return f64(time.duration_nanoseconds(spent)) / (BATCH * ROUNDS)
}
