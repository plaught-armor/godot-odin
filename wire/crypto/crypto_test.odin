package wire_crypto

import "core:crypto/aead"
import "core:mem"
import "core:testing"
import "../transport"

@(private = "file")
PROLOGUE := [?]u8{'w', 'i', 'r', 'e', 1}

@(private = "file")
pair :: proc(t: ^testing.T, kp: ^Keypair, client_knows: Key, cli, srv: ^Session, cipher := Cipher.ChaCha) -> bool {
	hc, hs: Handshake
	m1buf, m2buf, pbuf: [256]u8
	hello := [?]u8{1, 2, 3}
	m1, ok1 := handshake_client_begin(&hc, cipher, client_knows, PROLOGUE[:], hello[:], m1buf[:])
	testing.expect(t, ok1)
	testing.expect_value(t, len(m1), HANDSHAKE_OVERHEAD + 3)
	p1, ok2 := handshake_server_read(&hs, cipher, kp, PROLOGUE[:], m1, pbuf[:])
	if !ok2 { handshake_reset(&hc); return false }
	testing.expect(t, len(p1) == 3 && p1[2] == 3)
	welcome := [?]u8{9, 9}
	m2, ok3 := handshake_server_finish(&hs, welcome[:], m2buf[:], srv)
	testing.expect(t, ok3)
	p2, ok4 := handshake_client_finish(&hc, m2, pbuf[:], cli)
	testing.expect(t, ok4)
	testing.expect(t, len(p2) == 2 && p2[0] == 9)
	return ok3 && ok4
}

@(private = "file")
seal_one :: proc(s: ^Session, seq: u64, msg: string, out: []u8) -> int {
	h := out[:8]
	for i in 0 ..< 8 { h[i] = u8(seq >> (8 * uint(i))) }
	n := len(msg)
	session_seal(s, seq, h, transmute([]u8)msg, out[8:8 + n], out[8 + n:8 + n + TAG_BYTES])
	return 8 + n + TAG_BYTES
}

@(private = "file")
open_one :: proc(s: ^Session, pkt: []u8, dst: []u8) -> bool {
	seq: u64
	for i in 0 ..< 8 { seq |= u64(pkt[i]) << (8 * uint(i)) }
	if !replay_check(&s.rx, seq) { return false }
	n := len(pkt) - 8 - TAG_BYTES
	if !session_open(s, seq, pkt[:8], pkt[8:8 + n], pkt[8 + n:], dst[:n]) { return false }
	replay_mark(&s.rx, seq)
	return true
}

@(test)
test_crypto_handshake_and_packets :: proc(t: ^testing.T) {
	for cipher in ([?]Cipher{.ChaCha, .AES_GCM}) { handshake_and_packets(t, cipher) }
}

@(private = "file")
handshake_and_packets :: proc(t: ^testing.T, cipher: Cipher) {
	kp, ok := keypair_generate()
	testing.expect(t, ok)
	pub, ok2 := public_key_of(kp.private)
	testing.expect(t, ok2 && pub == kp.public)
	cli, srv: Session
	if !pair(t, &kp, kp.public, &cli, &srv, cipher) { return }
	defer { session_destroy(&cli); session_destroy(&srv) }
	testing.expect_value(t, aead.algorithm(session_seal_ctx(&cli)), aead.Algorithm.AES_GCM_256 if cipher == .AES_GCM else .CHACHA20POLY1305)
	pkt, out: [128]u8
	// both ways
	for i in 0 ..< 100 {
		seq, _ := session_next_seq(&cli)
		n := seal_one(&cli, seq, "hello server", pkt[:])
		testing.expect(t, open_one(&srv, pkt[:n], out[:]))
		testing.expect(t, string(out[:12]) == "hello server")
		seq2, _ := session_next_seq(&srv)
		n = seal_one(&srv, seq2, "hi", pkt[:])
		testing.expect(t, open_one(&cli, pkt[:n], out[:]))
		_ = i
	}
	// a client cannot open its own direction
	seq, _ := session_next_seq(&cli)
	n := seal_one(&cli, seq, "mine", pkt[:])
	testing.expect(t, !open_one(&cli, pkt[:n], out[:]))
	// tamper: payload, tag and header each fail
	for at in ([?]int{0, 9, n - 1}) {
		seq, _ = session_next_seq(&cli)
		n = seal_one(&cli, seq, "mine", pkt[:])
		pkt[at] ~= 0x40
		testing.expect(t, !open_one(&srv, pkt[:n], out[:]))
		pkt[at] ~= 0x40
		testing.expect(t, open_one(&srv, pkt[:n], out[:]))
		testing.expect(t, !open_one(&srv, pkt[:n], out[:])) // replay
	}
}

@(test)
test_crypto_wrong_key :: proc(t: ^testing.T) {
	kp, _ := keypair_generate()
	other, _ := keypair_generate()
	hc, hs: Handshake
	m1buf, pbuf: [256]u8
	m1, _ := handshake_client_begin(&hc, .ChaCha, other.public, PROLOGUE[:], nil, m1buf[:])
	_, ok := handshake_server_read(&hs, .ChaCha, &kp, PROLOGUE[:], m1, pbuf[:])
	testing.expect(t, !ok)
	handshake_reset(&hc)
	// a different prologue fails too
	bad := [?]u8{'w', 'i', 'r', 'e', 2}
	m1, _ = handshake_client_begin(&hc, .ChaCha, kp.public, bad[:], nil, m1buf[:])
	_, ok = handshake_server_read(&hs, .ChaCha, &kp, PROLOGUE[:], m1, pbuf[:])
	testing.expect(t, !ok)
	handshake_reset(&hc)
	// truncated message 1
	m1, _ = handshake_client_begin(&hc, .ChaCha, kp.public, PROLOGUE[:], nil, m1buf[:])
	_, ok = handshake_server_read(&hs, .ChaCha, &kp, PROLOGUE[:], m1[:len(m1) - 1], pbuf[:])
	testing.expect(t, !ok)
	handshake_reset(&hc)
	// a server reading with the other suite fails, both ways: the protocol name is hashed in
	m1, _ = handshake_client_begin(&hc, .AES_GCM, kp.public, PROLOGUE[:], nil, m1buf[:])
	_, ok = handshake_server_read(&hs, .ChaCha, &kp, PROLOGUE[:], m1, pbuf[:])
	testing.expect(t, !ok)
	handshake_reset(&hc)
	m1, _ = handshake_client_begin(&hc, .ChaCha, kp.public, PROLOGUE[:], nil, m1buf[:])
	_, ok = handshake_server_read(&hs, .AES_GCM, &kp, PROLOGUE[:], m1, pbuf[:])
	testing.expect(t, !ok)
	handshake_reset(&hc)
}

// Sealing and opening allocate nothing, with either cipher.
@(test)
test_crypto_no_alloc :: proc(t: ^testing.T) {
	for cipher in ([?]Cipher{.ChaCha, .AES_GCM}) {
		kp, _ := keypair_generate()
		cli, srv: Session
		if !pair(t, &kp, kp.public, &cli, &srv, cipher) { return }
		track: mem.Tracking_Allocator
		mem.tracking_allocator_init(&track, context.allocator)
		{
			context.allocator = mem.tracking_allocator(&track)
			context.temp_allocator = mem.tracking_allocator(&track)
			pkt, out: [transport.MTU_DEFAULT]u8
			msg := string(out[:1100])
			for _ in 0 ..< 1000 {
				seq, _ := session_next_seq(&cli)
				n := seal_one(&cli, seq, msg, pkt[:])
				testing.expect(t, open_one(&srv, pkt[:n], out[:]))
			}
		}
		testing.expect_value(t, track.total_allocation_count, 0)
		mem.tracking_allocator_destroy(&track)
		session_destroy(&cli)
		session_destroy(&srv)
	}
}

@(test)
test_crypto_cipher_resolve :: proc(t: ^testing.T) {
	o, k := cipher_resolve(.Auto, true)
	testing.expect(t, o == .AES_GCM && k == {.ChaCha, .AES_GCM})
	o, k = cipher_resolve(.Auto, false)
	testing.expect(t, o == .ChaCha && k == {.ChaCha})
	o, k = cipher_resolve(.AES_GCM, false)
	testing.expect(t, o == .AES_GCM && k == {.AES_GCM})
	o, k = cipher_resolve(.ChaCha, true)
	testing.expect(t, o == .ChaCha && k == {.ChaCha})
	testing.expect(t, noise_protocol(.AES_GCM) == "Noise_NK_25519_AESGCM_BLAKE2s")
	testing.expect(t, noise_protocol(.ChaCha) == "Noise_NK_25519_ChaChaPoly_BLAKE2s")
}

@(test)
test_crypto_replay_window :: proc(t: ^testing.T) {
	kp, _ := keypair_generate()
	cli, srv: Session
	if !pair(t, &kp, kp.public, &cli, &srv) { return }
	defer { session_destroy(&cli); session_destroy(&srv) }
	pkt, out: [128]u8
	// (a) a forged packet with a huge seq fails its tag and must not move the window
	forged := [?]u8{0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x0f, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17}
	testing.expect(t, !open_one(&srv, forged[:], out[:]))
	testing.expect_value(t, srv.rx.top, 0)
	seq, _ := session_next_seq(&cli)
	n := seal_one(&cli, seq, "real", pkt[:])
	testing.expect(t, open_one(&srv, pkt[:n], out[:]))
	// out of order inside the window: seal 2..2000, deliver 2000 first, then 2..1999
	held: [2000][32]u8
	lens: [2000]int
	for i in 2 ..= 2000 {
		s, _ := session_next_seq(&cli)
		lens[i - 1] = seal_one(&cli, s, "x", held[i - 1][:])
	}
	testing.expect(t, open_one(&srv, held[1999][:lens[1999]], out[:]))
	accepted := 0
	for i in 2 ..< 2000 {
		if open_one(&srv, held[i - 1][:lens[i - 1]], out[:]) { accepted += 1 }
	}
	// 2000 - 1024 < s accepted: s in 977 .. 1999
	testing.expect_value(t, accepted, 1999 - 977 + 1)
	// every one again: all replays
	for i in 2 ..= 2000 {
		if open_one(&srv, held[i - 1][:lens[i - 1]], out[:]) { testing.fail_now(t, "replay accepted") }
	}
	// seq 0 is never accepted
	r: Replay
	replay_init(&r)
	testing.expect(t, !replay_check(&r, 0))
	testing.expect(t, replay_check(&r, 1))
}

@(test)
test_crypto_replay_words :: proc(t: ^testing.T) {
	// Window moves of every size against a plain set model.
	r: Replay
	replay_init(&r)
	seen := make(map[u64]bool, 4096, context.allocator)
	defer delete(seen)
	x: u64 = 12345
	top: u64 = 0
	for _ in 0 ..< 20000 {
		x = x * 6364136223846793005 + 1442695040888963407
		step := (x >> 33) % 3000
		seq := top + step - 1500 if top + step > 1500 else 1 + step
		want := seq > top || (top - seq < REPLAY_BITS && !seen[seq])
		if seq == 0 { want = false }
		got := replay_check(&r, seq)
		if got != want { testing.fail_now(t, "replay window disagrees with the model") }
		if got {
			replay_mark(&r, seq)
			seen[seq] = true
			if seq > top { top = seq }
		}
	}
}

@(test)
test_crypto_seq_limit :: proc(t: ^testing.T) {
	s: Session
	s.tx_seq = SEQ_LIMIT - 2
	_, ok := session_next_seq(&s)
	testing.expect(t, ok)
	_, ok = session_next_seq(&s)
	testing.expect(t, !ok)
}
