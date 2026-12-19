package wire_crypto

import "core:crypto/aead"
import "core:crypto/aes"
import "core:crypto/chacha20"
import "core:crypto/noise"
import "core:crypto/poly1305"
import "core:crypto/siphash"
import "core:encoding/endian"
import "core:encoding/hex"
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
	tl := session_tag_bytes(s)
	session_seal(s, seq, h, transmute([]u8)msg, out[8:8 + n], out[8 + n:8 + n + tl])
	return 8 + n + tl
}

@(private = "file")
open_one :: proc(s: ^Session, pkt: []u8, dst: []u8) -> bool {
	seq: u64
	for i in 0 ..< 8 { seq |= u64(pkt[i]) << (8 * uint(i)) }
	if !replay_check(&s.rx, seq) { return false }
	n := len(pkt) - 8 - session_tag_bytes(s)
	if !session_open(s, seq, pkt[:8], pkt[8:8 + n], pkt[8 + n:], dst[:n]) { return false }
	replay_mark(&s.rx, seq)
	return true
}

@(test)
test_crypto_handshake_and_packets :: proc(t: ^testing.T) {
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{TAG_BYTES, SHORT_TAG_BYTES}) { handshake_and_packets(t, cipher, tag) }
	}
}

@(private = "file")
handshake_and_packets :: proc(t: ^testing.T, cipher: Cipher, tag: int) {
	kp, ok := keypair_generate()
	testing.expect(t, ok)
	pub, ok2 := public_key_of(kp.private)
	testing.expect(t, ok2 && pub == kp.public)
	cli, srv: Session
	if !pair(t, &kp, kp.public, &cli, &srv, cipher) { return }
	defer { session_destroy(&cli); session_destroy(&srv) }
	session_set_tag(&cli, cipher, tag)
	session_set_tag(&srv, cipher, tag)
	testing.expect_value(t, aead.algorithm(session_seal_ctx(&cli)), aead.Algorithm.AES_GCM_256 if cipher == .AES else .CHACHA20POLY1305)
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
		out[0] = 0xa5
		testing.expect(t, !open_one(&srv, pkt[:n], out[:]))
		if tag == SHORT_TAG_BYTES { testing.expect_value(t, out[0], 0xa5) } // nothing decrypted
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
	m1, _ = handshake_client_begin(&hc, .AES, kp.public, PROLOGUE[:], nil, m1buf[:])
	_, ok = handshake_server_read(&hs, .ChaCha, &kp, PROLOGUE[:], m1, pbuf[:])
	testing.expect(t, !ok)
	handshake_reset(&hc)
	m1, _ = handshake_client_begin(&hc, .ChaCha, kp.public, PROLOGUE[:], nil, m1buf[:])
	_, ok = handshake_server_read(&hs, .AES, &kp, PROLOGUE[:], m1, pbuf[:])
	testing.expect(t, !ok)
	handshake_reset(&hc)
}

// Sealing and opening allocate nothing, with either cipher.
@(test)
test_crypto_no_alloc :: proc(t: ^testing.T) {
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{TAG_BYTES, SHORT_TAG_BYTES}) {
			kp, _ := keypair_generate()
			cli, srv: Session
			if !pair(t, &kp, kp.public, &cli, &srv, cipher) { return }
			session_set_tag(&cli, cipher, tag)
			session_set_tag(&srv, cipher, tag)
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
}

@(test)
test_crypto_cipher_resolve :: proc(t: ^testing.T) {
	o, k := cipher_resolve(.Auto, true)
	testing.expect(t, o == .AES && k == {.ChaCha, .AES})
	o, k = cipher_resolve(.Auto, false)
	testing.expect(t, o == .ChaCha && k == {.ChaCha})
	o, k = cipher_resolve(.AES, false)
	testing.expect(t, o == .AES && k == {.AES})
	o, k = cipher_resolve(.ChaCha, true)
	testing.expect(t, o == .ChaCha && k == {.ChaCha})
	testing.expect(t, noise_protocol(.AES) == "Noise_NK_25519_AESGCM_BLAKE2s")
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

// Tag 8 data keys are Noise REKEY of each direction's key (§4.2, §11.3): sealing with noise's own
// rekeyed cipher state must match an AEAD keyed with our derived key. The two directions differ,
// and each side's tx key is the other's rx key.
@(test)
test_crypto_short_keys :: proc(t: ^testing.T) {
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		kp, _ := keypair_generate()
		cli, srv: Session
		if !pair(t, &kp, kp.public, &cli, &srv, cipher) { return }
		session_set_tag(&cli, cipher, SHORT_TAG_BYTES)
		session_set_tag(&srv, cipher, SHORT_TAG_BYTES)
		testing.expect(t, cli.tx_key != cli.rx_key)
		testing.expect(t, cli.tx_key == srv.rx_key && cli.rx_key == srv.tx_key)
		for seal_dir in ([?]bool{true, false}) {
			cs := cli.cs
			testing.expect_value(t, noise.cipherstates_rekey(&cs, seal_dir), noise.Status.Ok)
			ctx := &cs.c1_i_to_r.ctx if seal_dir else &cs.c2_r_to_i.ctx
			key := cli.tx_key if seal_dir else cli.rx_key
			msg := "rekey check"
			iv := test_nonce(5)
			a, b: [11]u8
			ta, tb: [TAG_BYTES]u8
			aead.seal_ctx(ctx, a[:], ta[:], iv[:], nil, transmute([]u8)msg)
			aead.seal_oneshot(aead.algorithm(ctx), b[:], tb[:], key[:], iv[:], nil, transmute([]u8)msg)
			testing.expect(t, a == b && ta == tb)
			aead.reset(&cs.c1_i_to_r.ctx)
			aead.reset(&cs.c2_r_to_i.ctx)
		}
		session_destroy(&cli)
		session_destroy(&srv)
	}
}

// The suites' 96-bit nonce: 0^4 || le64(seq).
@(private = "file")
test_nonce :: proc(seq: u64) -> (iv: [12]u8) {
	endian.unchecked_put_u64le(iv[4:], seq)
	return
}

// Tag 8 rebuilt from the definition in crypto.odin, independently of its code.
@(private = "file")
short_reference :: proc(cipher: Cipher, key: ^Key, seq: u64, aad, pt, ct: []u8, tag: ^[8]u8) {
	keys: [48]u8
	if cipher == .ChaCha {
		// The RFC 8439 AEAD gives the ciphertext and the Poly1305 tag directly; the SipHash key
		// is bytes 32..47 of ChaCha20 block 0.
		iv := test_nonce(seq)
		poly: [16]u8
		aead.seal_oneshot(.CHACHA20POLY1305, ct, poly[:], key[:], iv[:], aad, pt)
		c: chacha20.Context
		chacha20.init(&c, key[:], iv[:])
		chacha20.keystream_bytes(&c, keys[:])
		chacha20.reset(&c)
		siphash.sum_bytes_to_buffer_2_4(poly[:], keys[32:48], tag[:])
		return
	}
	iv: [16]u8
	endian.unchecked_put_u64be(iv[:], seq)
	stream: [48 + 256]u8
	c: aes.Context_CTR
	aes.init_ctr(&c, key[:], iv[:])
	aes.keystream_bytes_ctr(&c, stream[:48 + len(pt)])
	aes.reset_ctr(&c)
	for i in 0 ..< len(pt) { ct[i] = pt[i] ~ stream[48 + i] }
	buf: [512]u8
	n := 0
	copy(buf[n:], aad); n += (len(aad) + 15) / 16 * 16
	copy(buf[n:], ct[:len(pt)]); n += (len(pt) + 15) / 16 * 16
	endian.unchecked_put_u64le(buf[n:], u64(len(aad))); n += 8
	endian.unchecked_put_u64le(buf[n:], u64(len(pt))); n += 8
	poly: [16]u8
	poly1305.sum(poly[:], buf[:n], stream[:32])
	siphash.sum_bytes_to_buffer_2_4(poly[:], stream[32:48], tag[:])
}

@(test)
test_crypto_short_construction :: proc(t: ^testing.T) {
	key: Key
	for i in 0 ..< KEY_BYTES { key[i] = u8(i) }
	aad := [?]u8{0xc1, 0x22, 0x33}
	pt: [200]u8
	for i in 0 ..< len(pt) { pt[i] = u8(i * 7) }
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		s := Session{cipher = cipher, tag = SHORT_TAG_BYTES, tx_key = key, rx_key = key}
		for n in ([?]int{0, 1, 15, 16, 17, 64, 200}) {
			for seq in ([?]u64{1, 2, 1 << 40 + 3}) {
				ct, want_ct, out: [200]u8
				tag, want: [8]u8
				session_seal(&s, seq, aad[:], pt[:n], ct[:n], tag[:])
				short_reference(cipher, &key, seq, aad[:], pt[:n], want_ct[:n], &want)
				testing.expectf(t, ct == want_ct && tag == want, "%v n=%d seq=%d", cipher, n, seq)
				testing.expect(t, session_open(&s, seq, aad[:], ct[:n], tag[:], out[:n]))
				testing.expect(t, string(out[:n]) == string(pt[:n]))
				testing.expect(t, !session_open(&s, seq + 1, aad[:], ct[:n], tag[:], out[:n]))
			}
		}
	}
}

// Fixed vectors: key 00..1f, seq 1, aad c1 22 33, plaintext "hello wire".
@(test)
test_crypto_short_vectors :: proc(t: ^testing.T) {
	key: Key
	for i in 0 ..< KEY_BYTES { key[i] = u8(i) }
	aad := [?]u8{0xc1, 0x22, 0x33}
	msg := "hello wire"
	want := [Cipher]string{
		.Auto   = "",
		.ChaCha = "f7329f33da0ad8715bd30b5e3e1525a45e1c",
		.AES    = "8386c29790c3cda5d12a83bfc9c60fa4d6ea",
	}
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		s := Session{cipher = cipher, tag = SHORT_TAG_BYTES, tx_key = key}
		out: [10 + 8]u8
		session_seal(&s, 1, aad[:], transmute([]u8)msg, out[:10], out[10:])
		got := string(hex.encode(out[:], context.temp_allocator))
		testing.expectf(t, got == want[cipher], "%v: %s", cipher, got)
	}
}
