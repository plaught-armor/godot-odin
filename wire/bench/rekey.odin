package wire_bench

import "core:fmt"
import "core:time"

import "../crypto"

// The cost of a rekey and of junk during a switch window ("wbench rekey"). A rekey is one
// session_rekey_tx on the sender and one session_rekey_rx_begin and commit on the receiver; it
// happens at most once per half integrity limit of failed tags, so its cost only needs to stay
// far below a millisecond. A junk packet costs one failed tag check outside a window and, below
// the switch seq inside one, a copy of its ciphertext and a failed check under each key.
bench_rekey :: proc() {
	for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
		for tag_bytes in ([?]int{crypto.SHORT_TAG_BYTES, crypto.TAG_BYTES}) {
			bench_rekey_one(cipher, tag_bytes)
		}
	}
}

bench_rekey_one :: proc(cipher: crypto.Cipher, tag_bytes: int) {
	ROUNDS :: 20_000
	JUNK :: 200_000
	N :: 256
	kp, _ := crypto.keypair_generate()
	hc, hs: crypto.Handshake
	m1buf, m2buf, pbuf: [256]u8
	prologue := [?]u8{'b', 'e', 'n', 'c', 'h'}
	cli, srv: crypto.Session
	m1, _ := crypto.handshake_client_begin(&hc, cipher, kp.public, prologue[:], nil, m1buf[:])
	_, ok := crypto.handshake_server_read(&hs, cipher, &kp, prologue[:], m1, pbuf[:])
	m2, _ := crypto.handshake_server_finish(&hs, nil, m2buf[:], &srv)
	_, ok2 := crypto.handshake_client_finish(&hc, m2, pbuf[:], &cli)
	if !ok || !ok2 { gate_fail("bench_rekey: handshake failed"); return }
	defer crypto.session_destroy(&cli)
	defer crypto.session_destroy(&srv)
	crypto.session_set_tag(&cli, cipher, tag_bytes)
	crypto.session_set_tag(&srv, cipher, tag_bytes)

	start := time.tick_now()
	for _ in 0 ..< ROUNDS { crypto.session_rekey_tx(&cli) }
	tx_ns := f64(time.duration_nanoseconds(time.tick_since(start))) / ROUNDS
	start = time.tick_now()
	for _ in 0 ..< ROUNDS {
		crypto.session_rekey_rx_begin(&srv)
		crypto.session_rekey_rx_commit(&srv)
	}
	rx_ns := f64(time.duration_nanoseconds(time.tick_since(start))) / ROUNDS

	// Both sides moved the same number of times: a sealed packet must still open.
	buf, scratch: [N]u8
	tag: [crypto.TAG_BYTES]u8
	aad: [20]u8
	crypto.session_seal(&cli, 1, aad[:], buf[:], buf[:], tag[:tag_bytes])
	if !crypto.session_open(&srv, 1, aad[:], buf[:], tag[:tag_bytes], buf[:]) {
		gate_fail("bench_rekey %v tag %d: a packet after %d rekeys did not open", cipher, tag_bytes, ROUNDS)
		return
	}

	// Junk: a wrong tag, outside a window (one check) and inside one (copy, two checks).
	crypto.session_rekey_rx_begin(&srv)
	tag[0] ~= 1
	fails := 0
	start = time.tick_now()
	for i in 0 ..< JUNK {
		if !crypto.session_open(&srv, u64(i + 2), aad[:], buf[:], tag[:tag_bytes], buf[:]) { fails += 1 }
	}
	one_ns := f64(time.duration_nanoseconds(time.tick_since(start))) / JUNK
	start = time.tick_now()
	for i in 0 ..< JUNK {
		copy(scratch[:], buf[:])
		a := crypto.session_open(&srv, u64(i + 2), aad[:], buf[:], tag[:tag_bytes], buf[:])
		copy(buf[:], scratch[:])
		b := crypto.session_open_next(&srv, u64(i + 2), aad[:], buf[:], tag[:tag_bytes], buf[:])
		if !a && !b { fails += 1 }
	}
	two_ns := f64(time.duration_nanoseconds(time.tick_since(start))) / JUNK
	crypto.session_rekey_rx_drop(&srv)
	if fails != 2 * JUNK { gate_fail("bench_rekey %v tag %d: %d junk packets opened", cipher, tag_bytes, 2 * JUNK - fails) }
	fmt.printfln("rekey %-6v tag %2d  tx %6.0f ns  rx begin+commit %6.0f ns  junk %d B: %5.0f ns closed, %5.0f ns in window (%.2fx)",
		cipher, tag_bytes, tx_ns, rx_ns, N, one_ns, two_ns, two_ns / one_ns)
}
