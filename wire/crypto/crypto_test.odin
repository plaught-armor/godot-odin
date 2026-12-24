package wire_crypto

import "core:crypto/aead"
import "core:crypto/chacha20"
import "core:crypto/noise"
import "core:crypto/siphash"
import "core:encoding/endian"
import "core:encoding/hex"
import "core:mem"
import "core:testing"
import "core:time"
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

// With a pre-shared key (NKpsk0) both sides get the same session only when both have the same one, and
// message 1 is no longer than without.
@(test)
test_crypto_psk :: proc(t: ^testing.T) {
	kp, _ := keypair_generate()
	psk, other: Key
	random_bytes(psk[:])
	random_bytes(other[:])
	Case :: struct {client, server: ^Key, ok: bool}
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		for c in ([?]Case{{&psk, &psk, true}, {&psk, &other, false}, {&psk, nil, false}, {nil, &psk, false}}) {
			hc, hs: Handshake
			defer { handshake_reset(&hc); handshake_reset(&hs) }
			m1buf, m2buf, pbuf: [256]u8
			m1, begun := handshake_client_begin(&hc, cipher, kp.public, PROLOGUE[:], transmute([]u8)string("hello"), m1buf[:], c.client)
			testing.expect(t, begun && len(m1) == HANDSHAKE_OVERHEAD + 5)
			got, ok := handshake_server_read(&hs, cipher, &kp, PROLOGUE[:], m1, pbuf[:], c.server)
			testing.expect_value(t, ok, c.ok)
			if !c.ok || !ok { continue }
			testing.expect_value(t, string(got), "hello")
			ss, cs: Session
			defer { session_destroy(&ss); session_destroy(&cs) }
			m2, wrote := handshake_server_finish(&hs, nil, m2buf[:], &ss)
			testing.expect(t, wrote)
			_, read := handshake_client_finish(&hc, m2, pbuf[:], &cs)
			testing.expect(t, read)
		}
	}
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
		testing.expect(t, cli.tx_key != cli.rk.key)
		testing.expect(t, cli.tx_key == srv.rk.key && cli.rk.key == srv.tx_key)
		for seal_dir in ([?]bool{true, false}) {
			cs := cli.cs
			testing.expect_value(t, noise.cipherstates_rekey(&cs, seal_dir), noise.Status.Ok)
			ctx := &cs.c1_i_to_r.ctx if seal_dir else &cs.c2_r_to_i.ctx
			key := cli.tx_key if seal_dir else cli.rk.key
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

// Rekey: the sender's session_rekey_tx and the receiver's begin, open_next and commit agree, and
// each step is Noise REKEY (rev 34 §4.2) as core:crypto/noise computes it: the receiver's noise
// state after commit seals as a copy rekeyed by cipherstates_rekey does, and a tag-8 data key is
// REKEY of the new noise key. A packet under one key never opens under the other.
@(test)
test_crypto_rekey :: proc(t: ^testing.T) {
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{SHORT_TAG_BYTES, TAG_BYTES}) {
			kp, _ := keypair_generate()
			cli, srv: Session
			if !pair(t, &kp, kp.public, &cli, &srv, cipher) { return }
			session_set_tag(&cli, cipher, tag)
			session_set_tag(&srv, cipher, tag)
			tl := session_tag_bytes(&cli)
			msg := "rekeyed payload"
			aad := [?]u8{0x81, 1, 2}
			seal :: proc(s: ^Session, seq: u64, aad: []u8, msg: string, ct: []u8, tg: []u8) {
				session_seal(s, seq, aad, transmute([]u8)msg, ct, tg)
			}
			for round in 0 ..< 3 {
				seq := u64(10 + round * 10)
				ct, out: [15]u8
				tg: [TAG_BYTES]u8
				// begin then drop changes nothing.
				session_rekey_rx_begin(&srv)
				session_rekey_rx_drop(&srv)
				testing.expect(t, !srv.next_ready)
				ref := srv.cs // the receiver's noise state before the switch
				old_rk := srv.rk.key
				// A packet under the old key, one seq below the switch.
				oct: [15]u8
				otg: [TAG_BYTES]u8
				seal(&cli, seq - 1, aad[:], msg, oct[:], otg[:tl])
				session_rekey_tx(&cli)
				testing.expect_value(t, cli.tx_epoch, u32(round + 1))
				seal(&cli, seq, aad[:], msg, ct[:], tg[:tl])
				testing.expect(t, !session_open(&srv, seq, aad[:], ct[:], tg[:tl], out[:]))
				session_rekey_rx_begin(&srv)
				testing.expect(t, session_open_next(&srv, seq, aad[:], ct[:], tg[:tl], out[:]))
				testing.expect(t, string(out[:]) == msg)
				// The old-key packet opens under the current key only.
				testing.expect(t, !session_open_next(&srv, seq - 1, aad[:], oct[:], otg[:tl], out[:]))
				testing.expect(t, session_open(&srv, seq - 1, aad[:], oct[:], otg[:tl], out[:]))
				session_rekey_rx_commit(&srv)
				testing.expect(t, !srv.next_ready)
				testing.expect_value(t, srv.rx_epoch, u32(round + 1))
				out = {}
				testing.expect(t, session_open(&srv, seq, aad[:], ct[:], tg[:tl], out[:]))
				testing.expect(t, string(out[:]) == msg)
				// The noise state is the one cipherstates_rekey gives.
				testing.expect_value(t, noise.cipherstates_rekey(&ref, false), noise.Status.Ok)
				rctx := &ref.c2_r_to_i.ctx if ref.initiator else &ref.c1_i_to_r.ctx
				a, b: [15]u8
				ta, tb: [TAG_BYTES]u8
				iv := test_nonce(7)
				aead.seal_ctx(rctx, a[:], ta[:], iv[:], nil, transmute([]u8)msg)
				aead.seal_ctx(session_open_ctx(&srv), b[:], tb[:], iv[:], nil, transmute([]u8)msg)
				testing.expect(t, a == b && ta == tb)
				if tag == SHORT_TAG_BYTES {
					testing.expect(t, cli.tx_key == srv.rk.key && srv.rk.key != old_rk)
					// The data key is REKEY of the new noise key.
					testing.expect_value(t, noise.cipherstates_rekey(&ref, false), noise.Status.Ok)
					c, d: [15]u8
					tc, td: [TAG_BYTES]u8
					aead.seal_ctx(rctx, c[:], tc[:], iv[:], nil, transmute([]u8)msg)
					aead.seal_oneshot(aead.algorithm(rctx), d[:], td[:], srv.rk.key[:], iv[:], nil, transmute([]u8)msg)
					testing.expect(t, c == d && tc == td)
				}
				aead.reset(&ref.c1_i_to_r.ctx)
				aead.reset(&ref.c2_r_to_i.ctx)
				// After the commit the old key is gone.
				testing.expect(t, !session_open(&srv, seq - 1, aad[:], oct[:], otg[:tl], out[:]))
			}
			session_destroy(&cli)
			session_destroy(&srv)
		}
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
	// AES-256-GCM, its tag cut to the first 8 bytes.
	iv := test_nonce(seq)
	full: [16]u8
	aead.seal_oneshot(.AES_GCM_256, ct, full[:], key[:], iv[:], aad, pt)
	copy(tag[:], full[:8])
}

@(test)
test_crypto_short_construction :: proc(t: ^testing.T) {
	key: Key
	for i in 0 ..< KEY_BYTES { key[i] = u8(i) }
	aad := [?]u8{0xc1, 0x22, 0x33}
	pt: [200]u8
	for i in 0 ..< len(pt) { pt[i] = u8(i * 7) } // wraps: fill pattern
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		s := Session{cipher = cipher, tag = SHORT_TAG_BYTES, tx_key = key, rk = {key = key}}
		if cipher == .AES { gcm8_init(&s) }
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
				if cipher == .AES {
					// The portable GHASH checks the same tag.
					hw := s.ghash_hw
					s.ghash_hw = false
					out = {}
					testing.expect(t, session_open(&s, seq, aad[:], ct[:n], tag[:], out[:n]))
					testing.expect(t, string(out[:n]) == string(pt[:n]))
					s.ghash_hw = hw
				}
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
		.AES    = "8df2195c11e169612cf8d5243628fc2cde3c", // AES-256-GCM, tag cut to 8 (Python cryptography)
	}
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		s := Session{cipher = cipher, tag = SHORT_TAG_BYTES, tx_key = key}
		if cipher == .AES { gcm8_init(&s) }
		out: [10 + 8]u8
		session_seal(&s, 1, aad[:], transmute([]u8)msg, out[:10], out[10:])
		got := string(hex.encode(out[:], context.temp_allocator))
		testing.expectf(t, got == want[cipher], "%v: %s", cipher, got)
	}
}

// random_bytes keys the cookies, the address hashes and the connection ids: it fills all of dst,
// and no two draws are alike.
@(test)
test_crypto_random_bytes :: proc(t: ^testing.T) {
	a, b: [64]u8
	random_bytes(a[:])
	random_bytes(b[:])
	testing.expect(t, a != b)
	for half in 0 ..< 2 {
		testing.expect(t, mem.check_zero(a[half * 32:][:32]) == false)
		testing.expect(t, mem.check_zero(b[half * 32:][:32]) == false)
	}
}

// Forged welcomes before the real one: each is refused, and the real one still completes.
@(test)
test_crypto_forged_welcome :: proc(t: ^testing.T) {
	kp, _ := keypair_generate()
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		hc, hs: Handshake
		m1buf, m2buf, pbuf: [256]u8
		cli, srv: Session
		m1, ok1 := handshake_client_begin(&hc, cipher, kp.public, PROLOGUE[:], nil, m1buf[:])
		_, ok2 := handshake_server_read(&hs, cipher, &kp, PROLOGUE[:], m1, pbuf[:])
		m2, ok3 := handshake_server_finish(&hs, {7, 8}, m2buf[:], &srv)
		if !testing.expect(t, ok1 && ok2 && ok3) { return }
		for at in ([?]int{0, 31, 32, len(m2) - 1}) { // in the server's key, then in the sealed payload
			forged := m2buf
			forged[at] ~= 0x10
			_, ok := handshake_client_finish(&hc, forged[:len(m2)], pbuf[:], &cli)
			testing.expectf(t, !ok && !cli.ready, "%v: a welcome with byte %d changed is taken", cipher, at)
		}
		p, ok4 := handshake_client_finish(&hc, m2, pbuf[:], &cli)
		testing.expectf(t, ok4 && len(p) == 2 && p[1] == 8, "%v: the real welcome is refused after the forged ones", cipher)
		pkt, out: [64]u8
		n := seal_one(&cli, 1, "hi", pkt[:]) if ok4 else 0
		testing.expect(t, ok4 && open_one(&srv, pkt[:n], out[:]))
		session_destroy(&cli)
		session_destroy(&srv)
		handshake_reset(&hc)
	}
}

// A jump of 2^40 packets clears the window at once: marking walks the words of the window at most,
// never the gap (2^34 words here, which would hold the server for many seconds).
@(test)
test_crypto_replay_far_jump :: proc(t: ^testing.T) {
	r: Replay
	replay_init(&r)
	for seq in u64(1) ..= 100 { replay_mark(&r, seq) }
	FAR :: u64(1) << 40
	start := time.tick_now()
	replay_mark(&r, FAR)
	testing.expectf(t, time.tick_since(start) < time.Second, "marking took %v", time.tick_since(start))
	testing.expect(t, !replay_check(&r, FAR) && !replay_check(&r, 100) && !replay_check(&r, FAR - REPLAY_BITS))
	for back in u64(1) ..< REPLAY_BITS { testing.expectf(t, replay_check(&r, FAR - back), "%d back is refused", back) }
	testing.expect(t, replay_check(&r, FAR + 1))
}

// A destroyed session and a dropped receive key hold no key bytes.
@(test)
test_crypto_wipes :: proc(t: ^testing.T) {
	kp, _ := keypair_generate()
	for cipher in ([?]Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{TAG_BYTES, SHORT_TAG_BYTES}) {
			cli, srv: Session
			if !pair(t, &kp, kp.public, &cli, &srv, cipher) { return }
			session_set_tag(&srv, cipher, tag)
			session_rekey_rx_begin(&srv)
			wiped :: proc(v: ^$T) -> bool { return mem.check_zero(mem.ptr_to_bytes(v)) }
			if tag == SHORT_TAG_BYTES { testing.expect(t, !wiped(&srv.rk.key)) }
			session_rekey_rx_drop(&srv)
			testing.expectf(t, wiped(&srv.next.key) && wiped(&srv.next.h) && wiped(&srv.next.ecb), "%v tag %d: the dropped next key is still there", cipher, tag)
			key := srv.rk
			rx_key_reset(&key)
			testing.expectf(t, wiped(&key.key) && wiped(&key.h) && wiped(&key.ctr) && wiped(&key.ecb), "%v tag %d: rx_key_reset leaves key bytes", cipher, tag)
			session_destroy(&srv)
			testing.expectf(t, wiped(&srv), "%v tag %d: session_destroy leaves bytes", cipher, tag)
			session_destroy(&cli)
		}
	}
}

@(test)
test_key_text :: proc(t: ^testing.T) {
	k: Key
	for &b, i in k { b = u8(i * 9 & 0xFF) }
	text := key_text(k)
	testing.expect_value(t, string(text[:8]), "0009121b")
	back, ok := key_parse(string(text[:]))
	testing.expect(t, ok && back == k)
	upper := text
	for &ch in upper { if ch >= 'a' { ch -= 'a' - 'A' } }
	back, ok = key_parse(string(upper[:]))
	testing.expect(t, ok && back == k)
	for bad in ([?]u8{'g', 'G', '/', ':', '@', '`', ' ', 0, 0xff}) {
		c := text
		c[63] = bad
		_, ok = key_parse(string(c[:]))
		testing.expect(t, !ok)
	}
	for n in ([?]int{0, 63}) { _, ok = key_parse(string(text[:n])); testing.expect(t, !ok) }
}
