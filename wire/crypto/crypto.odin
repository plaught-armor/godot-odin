package wire_crypto

// Crypto: a Noise NK handshake, then an authenticated cipher per packet with the packet's 64-bit
// sequence number as the nonce. Two cipher suites (endpoint.Config.cipher):
//
//   .ChaCha   Noise_NK_25519_ChaChaPoly_BLAKE2s; per packet ChaCha20-Poly1305 (tag 16) or
//             ChaCha20 with Poly1305 then SipHash (tag 8)
//   .AES      Noise_NK_25519_AESGCM_BLAKE2s; per packet AES-256-GCM (tag 16) or AES-256-CTR with
//             Poly1305 then SipHash (tag 8)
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
// There is no rekey in stage 1. At SEQ_LIMIT packets in one direction the connection closes with
// a logged error; at 1 million packets a second that takes 36000 years.
//
// Tag length (session_set_tag, from endpoint.Config.tag):
//
//   16  the suite's AEAD as is: ChaCha20-Poly1305 or AES-256-GCM, using the context noise keyed
//       at split (Cipher_State.ctx) through aead.seal_ctx / aead.open_ctx.
//   8   a composition of core:crypto pieces, the same for both ciphers:
//         data key   per direction, REKEY of that direction's noise key (Noise rev 34, §4.2 and
//                    §11.3): the first 32 bytes of ENCRYPT(k, 2^64 - 1, empty ad, 32 zero bytes).
//                    The noise key then seals nothing else.
//         stream     ChaCha20 with iv 0^4 || le64(seq) (RFC 8439 §2.6): block 0 is the one-time
//                    keys, the payload starts at block 1 (RFC 8439 §2.8). AES-256-CTR with iv
//                    be64(seq) || be64(0): blocks 0 and 1 are the Poly1305 key, block 2 the
//                    SipHash key, the payload starts at block 3.
//         one-time   Poly1305 key: keystream bytes 0..31. SipHash key: bytes 32..47.
//         MAC        Poly1305 over aad, zero pad to 16, ciphertext, zero pad to 16, le64(len aad),
//                    le64(len ciphertext) (the RFC 8439 §2.8 layout), then SipHash-2-4 of that
//                    16-byte result: the 8-byte tag.
//       Poly1305 cut to 8 bytes has no useful proven bound (Bernstein's per-target bound times
//       2^64 targets is about 2^-33 at 1200 bytes). Through SipHash, a forgery needs a full
//       Poly1305 collision or a SipHash guess: at most 2^-64 + 2^-96 per try. The tag is checked
//       in constant time before anything is decrypted.
//
// The per-packet path allocates nothing.

import "core:crypto"
import "core:crypto/aead"
import "core:crypto/aes"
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
noise_protocol :: proc "contextless" (c: Cipher) -> string {
	#partial switch c {
	case .AES: return "Noise_NK_25519_AESGCM_BLAKE2s"
	}
	return "Noise_NK_25519_ChaChaPoly_BLAKE2s"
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
// The most bytes one tag-8 packet seals. AES-CTR counts in the low 64 bits of its iv from 0, so
// a packet must stay far below 2^64 blocks; the 3 key blocks come first.
MAX_SEAL_BYTES :: 65535
#assert(3 + (MAX_SEAL_BYTES + 15) / 16 < 1 << 32)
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
	tx_key: Key, // tag 8: the data keys
	rx_key: Key,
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
	derive_key(session_open_ctx(s), &s.rx_key)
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

// The cipher stream of one tag-8 packet, and its one-time keys.
@(private)
Stream :: struct {
	ch:   chacha20.Context,
	ac:   aes.Context_CTR,
	keys: [64]u8, // 0..31 the Poly1305 key, 32..47 the SipHash key
	aes:  bool,
}

@(private)
stream_init :: proc(st: ^Stream, cipher: Cipher, key: ^Key, seq: u64) {
	st.aes = cipher == .AES
	if st.aes {
		// AES-256-CTR, iv be64(seq) || be64(0): blocks 0 and 1 the Poly1305 key, block 2 the
		// SipHash key; the payload starts at block 3.
		iv: [aes.CTR_IV_SIZE]u8
		endian.unchecked_put_u64be(iv[:], seq)
		aes.init_ctr(&st.ac, key[:], iv[:])
		aes.keystream_bytes_ctr(&st.ac, st.keys[:48])
	} else {
		// ChaCha20, iv 0^4 || le64(seq): block 0 (all 64 bytes, so the stream sits at block 1)
		// gives the keys, as RFC 8439 §2.6; the payload starts at block 1, as §2.8.
		iv := nonce(seq)
		chacha20.init(&st.ch, key[:], iv[:])
		chacha20.keystream_bytes(&st.ch, st.keys[:])
	}
}

@(private)
stream_xor :: proc(st: ^Stream, dst, src: []u8) {
	if st.aes { aes.xor_bytes_ctr(&st.ac, dst, src) } else { chacha20.xor_bytes(&st.ch, dst, src) }
}

@(private)
stream_reset :: proc(st: ^Stream) {
	if st.aes { aes.reset_ctr(&st.ac) } else { chacha20.reset(&st.ch) }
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
	st: Stream
	stream_init(&st, s.cipher, &s.tx_key, seq)
	stream_xor(&st, dst[:len(pt)], pt)
	poly := short_mac(&st, aad, dst[:len(pt)], tag)
	mem.zero_explicit(&poly, size_of(poly))
	stream_reset(&st)
}

// session_open verifies tag and only then decrypts ct into dst. A false result leaves dst and
// the session as they were. It does not touch the replay window: the caller runs replay_check
// before and replay_mark after a true result.
session_open :: proc(s: ^Session, seq: u64, aad, ct, tag, dst: []u8) -> bool {
	if s.tag != SHORT_TAG_BYTES {
		iv := nonce(seq)
		return aead.open_ctx(session_open_ctx(s), dst, iv[:], aad, ct, tag)
	}
	if len(ct) > MAX_SEAL_BYTES || len(tag) != SHORT_TAG_BYTES { return false }
	st: Stream
	defer stream_reset(&st)
	stream_init(&st, s.cipher, &s.rx_key, seq)
	want: [SHORT_TAG_BYTES]u8
	poly := short_mac(&st, aad, ct, want[:])
	mem.zero_explicit(&poly, size_of(poly))
	if crypto.compare_constant_time(want[:], tag) != 1 { return false }
	stream_xor(&st, dst[:len(ct)], ct)
	return true
}

session_destroy :: proc(s: ^Session) {
	noise.cipherstates_reset(&s.cs)
	mem.zero_explicit(&s.tx_key, size_of(Key))
	mem.zero_explicit(&s.rx_key, size_of(Key))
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
// len(payload) bytes.
handshake_client_begin :: proc(h: ^Handshake, cipher: Cipher, server_public: Key, prologue, payload, dst: []u8) -> (msg: []u8, ok: bool) {
	rs: ecdh.Public_Key
	pk := server_public
	if !ecdh.public_key_set_bytes(&rs, .X25519, pk[:]) { return }
	if noise.handshake_init(&h.hs, true, prologue, nil, &rs, noise_protocol(cipher)) != .Ok { return }
	h.active = true
	m, st := noise.handshake_write_message(&h.hs, payload, dst)
	if st != .Ok && st != .Handshake_Pending { handshake_reset(h); return }
	return m, true
}

// handshake_server_read reads message 1 and returns its payload, written into dst.
handshake_server_read :: proc(h: ^Handshake, cipher: Cipher, kp: ^Keypair, prologue, msg, dst: []u8) -> (payload: []u8, ok: bool) {
	s: ecdh.Private_Key
	defer ecdh.private_key_clear(&s)
	if !ecdh.private_key_set_bytes(&s, .X25519, kp.private[:]) { return }
	if noise.handshake_init(&h.hs, false, prologue, &s, nil, noise_protocol(cipher)) != .Ok { return }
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
