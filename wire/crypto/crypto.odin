package wire_crypto

// Crypto: a Noise NK handshake, then an authenticated cipher per packet with the packet's 64-bit
// sequence number as the nonce. Two cipher suites (endpoint.Config.cipher):
//
//   .ChaCha   Noise_NK_25519_ChaChaPoly_BLAKE2s; per packet ChaCha20-Poly1305 (tag 16) or
//             ChaCha20 with Poly1305 then SipHash (tag 8)
//   .AES      Noise_NK_25519_AESGCM_BLAKE2s; per packet AES-256-GCM (tag 16) or AES-256-GCM
//             with its tag truncated to 8 bytes (tag 8)
//   .Auto     a client offers AES-256-GCM when its CPU has AES-NI and PCLMULQDQ, else ChaCha;
//             a server takes the client's offer, but AES-256-GCM only when its own CPU has both.
//
// Auto chooses by hardware because core's software AES is constant-time but slow: a server that
// took a pinned AES-GCM offer without the instructions would run it on every packet, a cheap way
// for any client to drain its CPU. Such a server refuses the offer and names ChaCha in the refuse;
// an Auto client then retries once with ChaCha. A pinned client fails instead. A pinned AES
// still works on a CPU without AES-NI, only slowly.
//
// The cipher is bound twice: its byte is in the prologue, and the protocol name (which noise
// hashes in at init) differs per suite, so an on-path rewrite of the offer fails the handshake.
// The refuse packet is not authenticated, so a forged one can move an Auto client from AES-GCM
// to ChaCha. That costs speed only, never security: both are 256-bit-key AEADs. The client
// retries at most once and ignores a refuse that names no cipher it could take, so a forged
// refuse cannot make it loop.
//
// NK means the client knows the server's static public key before it connects, and the server
// has no client key. The client proves nothing about itself; the server proves it holds the
// private key that matches the public key the client was built with. So:
//
//   - The server private key never ships in a client build. Clients carry only the 32-byte
//     public key. Generate the pair once with keypair_generate, keep the private half on the
//     server (a file or a secret store), and bake the public half into the game.
//   - A leaked private key lets anyone pose as the server; rotate by shipping a new public key.
//
// Packets carry their sequence number in the clear, inside the authenticated header, because
// UDP reorders and drops: the receiver cannot count nonces the way Noise's own transport does.
// The replay window is REPLAY_BITS wide. A packet is checked against the window before it is
// decrypted, and marked seen only after its tag verifies, so a forged packet with a high
// sequence number cannot move the window and lock out real traffic.
//
// Rekey (Noise rev 34 §4.2, REKEY): each direction's key can move on, one epoch at a time. The
// sender calls session_rekey_tx; the receiver derives the next key with session_rekey_rx_begin,
// opens with either key (session_open, session_open_next) while packets under both may be in
// flight, and then session_rekey_rx_commit drops the old one. The endpoint moves a key when its
// receiver has counted half the cipher's failed-tag limit under it (see the tag 8 bounds below).
// The seq does not restart: at SEQ_LIMIT packets in one direction the connection closes with a
// logged error; at 1 million packets a second that takes 36000 years.
//
// Tag length (session_set_tag, from endpoint.Config.tag):
//
//   16  the suite's AEAD as is: ChaCha20-Poly1305 or AES-256-GCM, using the context noise keyed
//       at split (Cipher_State.ctx) through aead.seal_ctx / aead.open_ctx.
//   8   both ciphers seal under data keys of their own:
//         data key   per direction, REKEY of that direction's noise key (Noise rev 34, §4.2 and
//                    §11.3): the first 32 bytes of ENCRYPT(k, 2^64 - 1, empty ad, 32 zero bytes).
//                    The noise key then seals nothing else.
//       .ChaCha, a composition of core:crypto pieces:
//         stream     ChaCha20 with iv 0^4 || le64(seq) (RFC 8439 §2.6): block 0 is the one-time
//                    keys, the payload starts at block 1 (RFC 8439 §2.8).
//         one-time   Poly1305 key: keystream bytes 0..31. SipHash key: bytes 32..47.
//         MAC        Poly1305 over aad, zero pad to 16, ciphertext, zero pad to 16, le64(len aad),
//                    le64(len ciphertext) (the RFC 8439 §2.8 layout), then SipHash-2-4 of that
//                    16-byte result: the 8-byte tag.
//       Poly1305 cut to 8 bytes has no useful proven bound (Bernstein's per-target bound times
//       2^64 targets is about 2^-33 at 1200 bytes). Through SipHash, a forgery needs a full
//       Poly1305 collision or a SipHash guess: at most 2^-64 + 2^-96 per try.
//       .AES, AES-256-GCM under the data key with iv nonce(seq), its tag truncated to the first
//       8 bytes: the 64-bit tag of NIST SP 800-38D §5.2.1.2. The first 8 bytes of the standard
//       GCM tag, so any GCM implementation checks it. A short GCM tag weakens with use (SP
//       800-38D Appendix C; Ferguson, "Authentication weaknesses in GCM", 2005): a forgery
//       succeeds per try with odds about (n + 1) / 2^64 for messages of n blocks, n at most
//       about 2^7 at a 1200-byte datagram, and each success leaks bits of the hash key H that
//       make the next forgery easier. So one key takes at most AES_GCM_8_FAIL_LIMIT failed tags
//       (2^26), which keeps the forgery odds under that key near 2^26 * 2^7 / 2^64 = 2^-31.
//       ChaCha's tag 8 has no such loss and takes 2^32 (CHACHA_8_FAIL_LIMIT): under 2^-32 a key.
//       The endpoint asks for a rekey at half the limit and closes only when a key reaches it.
//       A rekey gives a new data key, so a new H: what a failed forgery leaked about the old H
//       says nothing about the next, and the per-key bounds add up. A flood of 430k forgeries a
//       second for 24 hours is about 2^35 tries in all: odds of one forgery at most about
//       2^35 * 2^7 / 2^64 = 2^-22 for AES-GCM-8, 2^35 / 2^64 = 2^-29 for ChaCha-8.
//       Both check the tag in constant time before anything is decrypted.
//
// The per-packet path allocates nothing.

import "core:crypto"
import "core:crypto/aead"
import "core:crypto/aes"
import aes_hw "core:crypto/_aes/hw"
import "core:crypto/_aes/ct64"
import "core:crypto/chacha20"
import "core:crypto/poly1305"
import "core:crypto/siphash"
import "core:crypto/ecdh"
import "core:crypto/noise"
import "core:encoding/endian"
import "core:mem"

// Cipher picks the AEAD suite. On the wire (hello and welcome byte 3, the prologue) .Auto never
// appears: 0 there means no cipher (Plaintext).
Cipher :: enum u8 {
	Auto,
	ChaCha,
	AES,
}

@(private)
noise_protocol :: proc "contextless" (c: Cipher, psk := false) -> string {
	#partial switch c {
	case .AES: return "Noise_NKpsk0_25519_AESGCM_BLAKE2s" if psk else "Noise_NK_25519_AESGCM_BLAKE2s"
	}
	return "Noise_NKpsk0_25519_ChaChaPoly_BLAKE2s" if psk else "Noise_NK_25519_ChaChaPoly_BLAKE2s"
}

cipher_name :: proc "contextless" (c: Cipher) -> string {
	switch c {
	case .Auto:    return "none"
	case .ChaCha:  return "ChaCha20-Poly1305"
	case .AES: return "AES-256-GCM"
	}
	return "unknown"
}

// Tests force the hardware answer per thread (each test runs on its own thread).
@(private, thread_local)
aes_hw_override: enum u8 {None, Yes, No}

aes_hw :: proc "contextless" () -> bool {
	switch aes_hw_override {
	case .Yes: return true
	case .No:  return false
	case .None:
	}
	return aes.is_hardware_accelerated()
}

// cipher_resolve turns a configured cipher into the one a client offers, and the set a server
// takes. hw is whether this CPU has AES-NI and PCLMULQDQ.
cipher_resolve :: proc "contextless" (c: Cipher, hw: bool) -> (offer: Cipher, takes: bit_set[Cipher]) {
	switch c {
	case .Auto:
		if hw { return .AES, {.ChaCha, .AES} }
		return .ChaCha, {.ChaCha}
	case .ChaCha, .AES:
		return c, {c}
	}
	return .ChaCha, {.ChaCha}
}
KEY_BYTES :: 32
TAG_BYTES :: 16 // the AEADs' tag; also the most a tag may be
SHORT_TAG_BYTES :: 8
// The most bytes one tag-8 packet seals. GCM counts in the low 32 bits of its counter block from
// J0 + 1, so a packet must stay below 2^32 - 2 blocks.
MAX_SEAL_BYTES :: 65535
#assert(1 + (MAX_SEAL_BYTES + 15) / 16 < 1 << 32 - 1)
// Failed tags one tag-8 key takes before its connection closes (see the top comment for the bound).
CHACHA_8_FAIL_LIMIT :: u64(1) << 32
AES_GCM_8_FAIL_LIMIT :: u64(1) << 26
SEQ_LIMIT :: u64(1) << 60
REPLAY_BITS :: 1024
// Handshake message sizes: an ephemeral key, then the payload sealed under the handshake key.
HANDSHAKE_OVERHEAD :: KEY_BYTES + TAG_BYTES

Key :: [KEY_BYTES]u8

Keypair :: struct {
	private: Key,
	public:  Key,
}

// keypair_generate makes a server static keypair from the system entropy source.
keypair_generate :: proc() -> (kp: Keypair, ok: bool) {
	priv: ecdh.Private_Key
	defer ecdh.private_key_clear(&priv)
	if !ecdh.private_key_generate(&priv, .X25519) { return }
	ecdh.private_key_bytes(&priv, kp.private[:])
	ecdh.private_key_public_bytes(&priv, kp.public[:])
	return kp, true
}

// public_key_of returns the public half of a stored private key, to check a key file.
public_key_of :: proc(private: Key) -> (public: Key, ok: bool) {
	priv: ecdh.Private_Key
	defer ecdh.private_key_clear(&priv)
	p := private
	if !ecdh.private_key_set_bytes(&priv, .X25519, p[:]) { return }
	ecdh.private_key_public_bytes(&priv, public[:])
	return public, true
}

// key_text writes a key as 64 hex digits, for a key file, a config file or a build setting.
key_text :: proc "contextless" (k: Key) -> (text: [2 * KEY_BYTES]u8) {
	digits := "0123456789abcdef"
	for b, i in k { text[2 * i], text[2 * i + 1] = digits[b >> 4], digits[b & 15] }
	return
}

// key_parse reads what key_text wrote, with capital letters too, and nothing around it.
@(require_results)
key_parse :: proc "contextless" (text: string) -> (k: Key, ok: bool) {
	if len(text) != 2 * KEY_BYTES { return }
	for i in 0 ..< len(text) {
		v: u8
		switch ch := text[i]; ch {
		case '0' ..= '9': v = ch - '0'
		case 'a' ..= 'f': v = ch - 'a' + 10
		case 'A' ..= 'F': v = ch - 'A' + 10
		case:             return {}, false
		}
		k[i / 2] = k[i / 2] << 4 | v
	}
	return k, true
}

// Replay is the receive window: top is the highest sequence number accepted, and bit
// (seq % REPLAY_BITS) of bits is set when seq in (top - REPLAY_BITS, top] was accepted.
// Sequence numbers start at 1; 0 is marked seen from the start, so it is never accepted.
Replay :: struct {
	top:  u64,
	bits: [REPLAY_BITS / 64]u64,
}

replay_init :: proc "contextless" (r: ^Replay) {
	r^ = {}
	r.bits[0] = 1
}

// replay_check says whether seq could be new. It changes nothing: call replay_mark once the
// packet's tag verifies.
replay_check :: proc "contextless" (r: ^Replay, seq: u64) -> bool {
	if seq > r.top { return true }
	if r.top - seq >= REPLAY_BITS { return false }
	return r.bits[(seq / 64) % len(r.bits)] & (u64(1) << (seq % 64)) == 0
}

replay_mark :: proc "contextless" (r: ^Replay, seq: u64) {
	if seq > r.top {
		gap := seq - r.top
		if gap >= REPLAY_BITS {
			r.bits = {}
		} else {
			// Clear the slots that seqs top+1 .. seq reuse: whole words where the gap covers one.
			for s := r.top + 1; s <= seq; {
				w := (s / 64) % len(r.bits)
				if s % 64 == 0 && seq - s >= 63 {
					r.bits[w] = 0
					s += 64
				} else {
					r.bits[w] &~= u64(1) << (s % 64)
					s += 1
				}
			}
		}
		r.top = seq
	}
	r.bits[(seq / 64) % len(r.bits)] |= u64(1) << (seq % 64)
}

// Session is one connection's keyed transport state after the handshake.
Session :: struct {
	cs:     noise.Cipher_States,
	tx_seq: u64, // last sequence number sealed
	rx:     Replay,
	ready:  bool,
	cipher: Cipher, // .ChaCha or .AES, set by session_set_tag
	tag:    int, // SHORT_TAG_BYTES for the composition; anything else (0 before session_set_tag) the AEAD
	tx_key: Key, // tag 8: the data key to seal
	rk:     Rx_Key, // the key to open
	// AES tag 8: GCM to seal, keyed from tx_key, and whether GHASH runs on PCLMULQDQ.
	gcm_tx:   aes.Context_GCM,
	ghash_hw: bool,
	// Rekey: how many times each direction's key has moved on (see the top comment).
	tx_epoch: u32,
	rx_epoch: u32,
	// While the endpoint switches the open direction: the next key, REKEY of rk's. Cold.
	next:       Rx_Key,
	next_ctx:   aead.Context, // tag 16: the AEAD under the next noise key
	next_ready: bool,
}

// Rx_Key is one key to open with. Tag 16 opens with an AEAD context (the noise one, or
// Session.next_ctx); the rest is tag 8's: the data key, and for AES, all keyed once from it, ECB
// for the hash key H and E(K, J0), CTR to decrypt.
Rx_Key :: struct {
	key: Key,
	ecb: aes.Context_ECB,
	ctr: aes.Context_CTR,
	h:   [16]u8,
}

session_seal_ctx :: #force_inline proc "contextless" (s: ^Session) -> ^aead.Context {
	return &s.cs.c1_i_to_r.ctx if s.cs.initiator else &s.cs.c2_r_to_i.ctx
}

session_open_ctx :: #force_inline proc "contextless" (s: ^Session) -> ^aead.Context {
	return &s.cs.c2_r_to_i.ctx if s.cs.initiator else &s.cs.c1_i_to_r.ctx
}

@(private = "file")
nonce :: #force_inline proc "contextless" (seq: u64) -> (iv: [12]u8) {
	// 4 zero bytes, then the counter little-endian, for both ciphers. Noise's own transport puts
	// an AES-GCM counter big-endian, but wire never uses Noise transport: the sequence number is
	// explicit, and either layout gives a unique nonce per key.
	endian.unchecked_put_u64le(iv[4:], seq)
	return
}

// session_next_seq takes the next sequence number to seal under, or false when the session has
// reached SEQ_LIMIT and must close.
session_next_seq :: proc "contextless" (s: ^Session) -> (seq: u64, ok: bool) {
	if s.tx_seq + 1 >= SEQ_LIMIT { return 0, false }
	s.tx_seq += 1
	return s.tx_seq, true
}

// session_set_tag picks the tag length for a keyed session, cipher being the suite the
// handshake used. Tag 8 derives the two data keys, each from its own direction's noise key.
session_set_tag :: proc(s: ^Session, cipher: Cipher, tag: int) {
	ensure((tag == TAG_BYTES || tag == SHORT_TAG_BYTES) && (cipher == .ChaCha || cipher == .AES), "wire: session_set_tag: bad tag or cipher")
	s.cipher, s.tag = cipher, tag
	if tag != SHORT_TAG_BYTES { return }
	derive_key(session_seal_ctx(s), &s.tx_key)
	derive_key(session_open_ctx(s), &s.rk.key)
	if cipher == .AES { gcm8_init(s) }
}

// gcm8_init keys the AES tag-8 contexts from the data keys.
@(private)
gcm8_init :: proc(s: ^Session) {
	aes.init_gcm(&s.gcm_tx, s.tx_key[:])
	rx_key_init(&s.rk)
	// The same pick core's GCM makes: hardware GHASH with hardware AES.
	s.ghash_hw = aes_hw.HAS_GHASH && aes.is_hardware_accelerated()
}

// rx_key_init keys the AES tag-8 open contexts from k.key: CTR, ECB, and H = E(K, 0^128).
@(private)
rx_key_init :: proc(k: ^Rx_Key) {
	iv: [aes.CTR_IV_SIZE]u8
	aes.init_ctr(&k.ctr, k.key[:], iv[:])
	aes.init_ecb(&k.ecb, k.key[:])
	zero: [16]u8
	aes.encrypt_ecb(&k.ecb, k.h[:], zero[:])
}

@(private)
rx_key_reset :: proc(k: ^Rx_Key) {
	mem.zero_explicit(&k.key, size_of(Key))
	aes.reset_ctr(&k.ctr)
	aes.reset_ecb(&k.ecb)
	mem.zero_explicit(&k.h, size_of(k.h))
}

// session_rekey_tx moves the seal direction to its next key: Noise REKEY of the noise key
// (cipherstates_rekey), then for tag 8 the data key again from it. Every packet sealed after this
// uses the new key. The peer follows with session_rekey_rx_begin and session_rekey_rx_commit.
session_rekey_tx :: proc(s: ^Session) {
	ensure(noise.cipherstates_rekey(&s.cs, true) == .Ok, "wire: session_rekey_tx: no key")
	s.tx_epoch += 1
	if s.tag != SHORT_TAG_BYTES { return }
	derive_key(session_seal_ctx(s), &s.tx_key)
	if s.cipher == .AES {
		aes.reset_gcm(&s.gcm_tx)
		aes.init_gcm(&s.gcm_tx, s.tx_key[:])
	}
}

// session_rekey_rx_begin derives the open direction's next key into s.next, the key the peer's
// session_rekey_tx moves to, and leaves the current one as it is: session_open_next opens with
// it. The noise state does not change until session_rekey_rx_commit.
session_rekey_rx_begin :: proc(s: ^Session) {
	if s.next_ready { return }
	// The next noise key, REKEY(k), as an AEAD context: the tag-16 key, and tag 8's source.
	nk: Key
	derive_key(session_open_ctx(s), &nk)
	aead.init(&s.next_ctx, aead.algorithm(session_open_ctx(s)), nk[:])
	mem.zero_explicit(&nk, size_of(nk))
	if s.tag == SHORT_TAG_BYTES {
		derive_key(&s.next_ctx, &s.next.key)
		aead.reset(&s.next_ctx)
		if s.cipher == .AES { rx_key_init(&s.next) }
	}
	s.next_ready = true
}

// session_rekey_rx_commit makes the next key the only one: the noise state takes the same REKEY
// session_rekey_rx_begin computed, and the next key's state is wiped.
session_rekey_rx_commit :: proc(s: ^Session) {
	ensure(s.next_ready, "wire: session_rekey_rx_commit: no next key")
	ensure(noise.cipherstates_rekey(&s.cs, false) == .Ok, "wire: session_rekey_rx_commit: no key")
	s.rx_epoch += 1
	if s.tag == SHORT_TAG_BYTES {
		s.rk.key = s.next.key
		if s.cipher == .AES { rx_key_init(&s.rk) }
	}
	session_rekey_rx_drop(s)
}

// session_rekey_rx_drop wipes the next key and keeps the current one.
session_rekey_rx_drop :: proc(s: ^Session) {
	if !s.next_ready { return }
	if s.tag != SHORT_TAG_BYTES { aead.reset(&s.next_ctx) }
	rx_key_reset(&s.next)
	s.next_ready = false
}

// session_fail_limit is how many failed tags the session takes before the endpoint closes it.
session_fail_limit :: #force_inline proc "contextless" (s: ^Session) -> u64 {
	return AES_GCM_8_FAIL_LIMIT if s.tag == SHORT_TAG_BYTES && s.cipher == .AES else CHACHA_8_FAIL_LIMIT
}

// session_tag_bytes is the length of every tag the session seals and opens.
session_tag_bytes :: #force_inline proc "contextless" (s: ^Session) -> int {
	return SHORT_TAG_BYTES if s.tag == SHORT_TAG_BYTES else TAG_BYTES
}

// REKEY(k) of Noise rev 34, §4.2 (the default definition) and §11.3: the first 32 bytes of
// ENCRYPT(k, maxnonce, zerolen, zeros), maxnonce = 2^64 - 1. Its iv is 0^4 || 0xff^8 in both
// suites' nonce layouts (ChaChaPoly little-endian, AESGCM big-endian), so this is exactly what
// core:crypto/noise cipherstate_rekey computes. No data packet uses that nonce: seq < SEQ_LIMIT.
@(private)
derive_key :: proc(ctx: ^aead.Context, k: ^Key) {
	zeros: [KEY_BYTES]u8
	tag: [TAG_BYTES]u8
	iv := nonce(max(u64))
	aead.seal_ctx(ctx, k[:], tag[:], iv[:], nil, zeros[:])
	mem.zero_explicit(&tag, size_of(tag))
}

// The ChaCha20 stream of one tag-8 packet, and its one-time keys.
@(private)
Stream :: struct {
	ch:   chacha20.Context,
	keys: [64]u8, // 0..31 the Poly1305 key, 32..47 the SipHash key
}

@(private)
stream_init :: proc(st: ^Stream, key: ^Key, seq: u64) {
	// iv 0^4 || le64(seq): block 0 (all 64 bytes, so the stream sits at block 1) gives the keys,
	// as RFC 8439 §2.6; the payload starts at block 1, as §2.8.
	iv := nonce(seq)
	chacha20.init(&st.ch, key[:], iv[:])
	chacha20.keystream_bytes(&st.ch, st.keys[:])
}

@(private)
stream_reset :: proc(st: ^Stream) {
	chacha20.reset(&st.ch)
	mem.zero_explicit(&st.keys, size_of(st.keys))
}

// short_mac writes the 8-byte tag of (aad, ct) under the stream's one-time keys, and returns the
// 16-byte Poly1305 result it came from (for the known-answer tests).
@(private)
short_mac :: proc(st: ^Stream, aad, ct: []u8, tag: []u8) -> (poly: [16]u8) {
	pc: poly1305.Context
	poly1305.init(&pc, st.keys[:32])
	pad: [16]u8
	poly1305.update(&pc, aad)
	if len(aad) % 16 != 0 { poly1305.update(&pc, pad[:16 - len(aad) % 16]) }
	poly1305.update(&pc, ct)
	if len(ct) % 16 != 0 { poly1305.update(&pc, pad[:16 - len(ct) % 16]) }
	lens: [16]u8
	endian.unchecked_put_u64le(lens[0:], u64(len(aad)))
	endian.unchecked_put_u64le(lens[8:], u64(len(ct)))
	poly1305.update(&pc, lens[:])
	poly1305.final(&pc, poly[:])
	siphash.sum_bytes_to_buffer_2_4(poly[:], st.keys[32:48], tag)
	return
}

// session_seal encrypts pt into dst (len(pt) bytes) and writes the tag (s.tag bytes) into tag,
// authenticating aad (the clear header). dst may alias pt.
session_seal :: proc(s: ^Session, seq: u64, aad, pt, dst, tag: []u8) {
	if s.tag != SHORT_TAG_BYTES {
		iv := nonce(seq)
		aead.seal_ctx(session_seal_ctx(s), dst, tag, iv[:], aad, pt)
		return
	}
	ensure(len(pt) <= MAX_SEAL_BYTES && len(tag) == SHORT_TAG_BYTES, "wire: session_seal: bad lengths")
	if s.cipher == .AES {
		iv := nonce(seq)
		full: [TAG_BYTES]u8
		aes.seal_gcm(&s.gcm_tx, dst[:len(pt)], full[:], iv[:], aad, pt)
		copy(tag, full[:SHORT_TAG_BYTES])
		mem.zero_explicit(&full, size_of(full))
		return
	}
	st: Stream
	stream_init(&st, &s.tx_key, seq)
	chacha20.xor_bytes(&st.ch, dst[:len(pt)], pt)
	poly := short_mac(&st, aad, dst[:len(pt)], tag)
	mem.zero_explicit(&poly, size_of(poly))
	stream_reset(&st)
}

// session_open verifies tag and only then decrypts ct into dst. A false result leaves the
// session as it was; dst is left as it was for tag 8 and zeroed for tag 16 (the AEAD's open), so a
// caller that tries a second key on the same bytes keeps a copy of ct first. It does not touch the replay window: the caller runs replay_check
// before and replay_mark after a true result.
session_open :: proc(s: ^Session, seq: u64, aad, ct, tag, dst: []u8) -> bool {
	return open_with(s, session_open_ctx(s), &s.rk, seq, aad, ct, tag, dst)
}

// session_open_next is session_open under the next key (session_rekey_rx_begin first).
session_open_next :: proc(s: ^Session, seq: u64, aad, ct, tag, dst: []u8) -> bool {
	ensure(s.next_ready, "wire: session_open_next: no next key")
	return open_with(s, &s.next_ctx, &s.next, seq, aad, ct, tag, dst)
}

@(private)
open_with :: #force_inline proc(s: ^Session, ctx: ^aead.Context, k: ^Rx_Key, seq: u64, aad, ct, tag, dst: []u8) -> bool {
	if s.tag != SHORT_TAG_BYTES {
		iv := nonce(seq)
		return aead.open_ctx(ctx, dst, iv[:], aad, ct, tag)
	}
	if len(ct) > MAX_SEAL_BYTES || len(tag) != SHORT_TAG_BYTES { return false }
	if s.cipher == .AES { return gcm8_open(s, k, seq, aad, ct, tag, dst) }
	st: Stream
	defer stream_reset(&st)
	stream_init(&st, &k.key, seq)
	want: [SHORT_TAG_BYTES]u8
	poly := short_mac(&st, aad, ct, want[:])
	mem.zero_explicit(&poly, size_of(poly))
	if crypto.compare_constant_time(want[:], tag) != 1 { return false }
	chacha20.xor_bytes(&st.ch, dst[:len(ct)], ct)
	return true
}

@(private)
ghash :: #force_inline proc "contextless" (s: ^Session, h: ^[16]u8, acc: ^[16]u8, data: []u8) {
	when aes_hw.HAS_GHASH {
		if s.ghash_hw { aes_hw.ghash(acc[:], h[:], data); return }
	}
	ct64.ghash(acc[:], h[:], data)
}

// gcm8_open checks a truncated AES-GCM tag before it decrypts. core's open_gcm takes only a
// full tag, so the tag is computed here as SP 800-38D §7.2 does: S = GHASH_H(aad, zero pad,
// ct, zero pad, be64(bits aad), be64(bits ct)), tag = MSB_64(E(K, J0) xor S), J0 = iv || 0^31
// || 1 (core's GHASH pads each call's data to 16 bytes). Only then is ct decrypted: CTR from
// J0 + 1, as GCTR does. GCTR increments only the low 32 bits, CTR all 128; they agree because
// the low word starts at 2 and a packet stays below 2^32 - 2 blocks (MAX_SEAL_BYTES).
//
// core has no call that moves a keyed Context_CTR to a new iv without running the key schedule
// again, so this sets its counter fields directly. The known-answer tests (Python's
// cryptography, and core's own AES-GCM) fail if core ever changes what those fields mean.
@(private)
gcm8_open :: proc(s: ^Session, k: ^Rx_Key, seq: u64, aad, ct, tag, dst: []u8) -> bool {
	iv := nonce(seq)
	acc, j0, ek: [16]u8
	ghash(s, &k.h, &acc, aad)
	ghash(s, &k.h, &acc, ct)
	lens: [16]u8
	endian.unchecked_put_u64be(lens[0:], u64(len(aad)) * 8)
	endian.unchecked_put_u64be(lens[8:], u64(len(ct)) * 8)
	ghash(s, &k.h, &acc, lens[:])
	copy(j0[:], iv[:])
	j0[15] = 1
	aes.encrypt_ecb(&k.ecb, ek[:], j0[:])
	for i in 0 ..< SHORT_TAG_BYTES { acc[i] ~= ek[i] }
	ok := crypto.compare_constant_time(acc[:SHORT_TAG_BYTES], tag) == 1
	if ok {
		k.ctr._ctr_hi = endian.unchecked_get_u64be(j0[0:])
		k.ctr._ctr_lo = endian.unchecked_get_u64be(j0[8:]) + 1
		k.ctr._off = aes.BLOCK_SIZE
		aes.xor_bytes_ctr(&k.ctr, dst[:len(ct)], ct)
	}
	mem.zero_explicit(&acc, size_of(acc))
	mem.zero_explicit(&ek, size_of(ek))
	return ok
}

session_destroy :: proc(s: ^Session) {
	noise.cipherstates_reset(&s.cs)
	mem.zero_explicit(&s.tx_key, size_of(Key))
	aes.reset_gcm(&s.gcm_tx)
	rx_key_reset(&s.rk)
	session_rekey_rx_drop(s)
	s^ = {}
}

// Handshake drives one NK handshake: two messages, client first. Both messages carry a payload
// sealed under the handshake keys; the prologue (the wire version, mode, cipher, build hash and
// the game's own bytes) is mixed in, so peers with a different prologue fail the handshake. The
// cipher picks the Noise protocol name.
Handshake :: struct {
	hs:     noise.Handshake_State,
	active: bool,
}

// handshake_client_begin writes message 1 into dst, which must hold HANDSHAKE_OVERHEAD +
// len(payload) bytes. With psk, a secret both sides already share, the handshake is NKpsk0: message 1
// opens only for a server that has it too, and only a client that has it can write one.
handshake_client_begin :: proc(h: ^Handshake, cipher: Cipher, server_public: Key, prologue, payload, dst: []u8, psk: ^Key = nil) -> (msg: []u8, ok: bool) {
	rs: ecdh.Public_Key
	pk := server_public
	if !ecdh.public_key_set_bytes(&rs, .X25519, pk[:]) { return }
	if noise.handshake_init(&h.hs, true, prologue, nil, &rs, noise_protocol(cipher, psk != nil), psk[:] if psk != nil else nil) != .Ok { return }
	h.active = true
	m, st := noise.handshake_write_message(&h.hs, payload, dst)
	if st != .Ok && st != .Handshake_Pending { handshake_reset(h); return }
	return m, true
}

// handshake_server_read reads message 1 and returns its payload, written into dst. psk: as in
// handshake_client_begin; both sides have one, or neither.
handshake_server_read :: proc(h: ^Handshake, cipher: Cipher, kp: ^Keypair, prologue, msg, dst: []u8, psk: ^Key = nil) -> (payload: []u8, ok: bool) {
	s: ecdh.Private_Key
	defer ecdh.private_key_clear(&s)
	if !ecdh.private_key_set_bytes(&s, .X25519, kp.private[:]) { return }
	if noise.handshake_init(&h.hs, false, prologue, &s, nil, noise_protocol(cipher, psk != nil), psk[:] if psk != nil else nil) != .Ok { return }
	h.active = true
	if len(msg) < HANDSHAKE_OVERHEAD || len(dst) < len(msg) - HANDSHAKE_OVERHEAD { handshake_reset(h); return }
	p, st := noise.handshake_read_message(&h.hs, msg, dst[:len(msg) - HANDSHAKE_OVERHEAD])
	if st != .Ok && st != .Handshake_Pending { handshake_reset(h); return }
	return p, true
}

// handshake_server_finish writes message 2 into dst and keys the session.
handshake_server_finish :: proc(h: ^Handshake, payload, dst: []u8, sess: ^Session) -> (msg: []u8, ok: bool) {
	m, st := noise.handshake_write_message(&h.hs, payload, dst)
	if st != .Handshake_Complete { handshake_reset(h); return }
	ok = split(h, sess)
	return m, ok
}

// handshake_client_finish reads message 2, returns its payload (written into dst) and keys the
// session. A message that fails leaves the handshake as it was, so a forged welcome cannot spoil
// the real one that follows. Reading mixes into the state before the tag is checked, so the state
// is copied first and put back on failure.
handshake_client_finish :: proc(h: ^Handshake, msg, dst: []u8, sess: ^Session) -> (payload: []u8, ok: bool) {
	if len(msg) < HANDSHAKE_OVERHEAD || len(dst) < len(msg) - HANDSHAKE_OVERHEAD { return }
	saved := h.hs
	defer mem.zero_explicit(&saved, size_of(saved))
	p, st := noise.handshake_read_message(&h.hs, msg, dst[:len(msg) - HANDSHAKE_OVERHEAD])
	if st != .Handshake_Complete { h.hs = saved; return }
	if !split(h, sess) { return }
	return p, true
}

@(private = "file")
split :: proc(h: ^Handshake, sess: ^Session) -> bool {
	sess^ = {}
	ok := noise.handshake_split(&h.hs, &sess.cs) == .Ok
	handshake_reset(h)
	if !ok { return false }
	replay_init(&sess.rx)
	sess.ready = true
	return true
}

handshake_reset :: proc(h: ^Handshake) {
	if h.active { noise.handshake_reset(&h.hs) }
	h.active = false
}

// random_bytes fills dst from the system entropy source (core:crypto rand_bytes).
random_bytes :: proc(dst: []u8) {
	crypto.rand_bytes(dst)
}
