package wire

// Crypto: Noise_NK_25519_ChaChaPoly_BLAKE2s for the handshake, then ChaCha20-Poly1305 per packet
// with the packet's explicit 64-bit sequence number as the nonce.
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
// Sealing and opening use the AEAD context noise keyed at split (Cipher_State.ctx), with
// aead.seal_ctx / aead.open_ctx, so the per-packet path allocates nothing.

import "core:crypto"
import "core:crypto/aead"
import "core:crypto/ecdh"
import "core:crypto/noise"
import "core:encoding/endian"
import "core:mem"

NOISE_PROTOCOL :: "Noise_NK_25519_ChaChaPoly_BLAKE2s"
KEY_BYTES :: 32
TAG_BYTES :: 16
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
}

session_seal_ctx :: #force_inline proc "contextless" (s: ^Session) -> ^aead.Context {
	return &s.cs.c1_i_to_r.ctx if s.cs.initiator else &s.cs.c2_r_to_i.ctx
}

session_open_ctx :: #force_inline proc "contextless" (s: ^Session) -> ^aead.Context {
	return &s.cs.c2_r_to_i.ctx if s.cs.initiator else &s.cs.c1_i_to_r.ctx
}

@(private = "file")
nonce :: #force_inline proc "contextless" (seq: u64) -> (iv: [12]u8) {
	// The layout noise uses for ChaCha20-Poly1305: 4 zero bytes, then the counter little-endian.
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

// session_seal encrypts pt into dst (len(pt) bytes) and writes the tag into tag, authenticating
// aad (the clear header, which carries seq). dst may alias pt.
session_seal :: proc(s: ^Session, seq: u64, aad, pt, dst, tag: []u8) {
	iv := nonce(seq)
	aead.seal_ctx(session_seal_ctx(s), dst, tag, iv[:], aad, pt)
}

// session_open decrypts ct into dst and verifies tag. It does not touch the replay window: the
// caller runs replay_check before and replay_mark after a true result.
session_open :: proc(s: ^Session, seq: u64, aad, ct, tag, dst: []u8) -> bool {
	iv := nonce(seq)
	return aead.open_ctx(session_open_ctx(s), dst, iv[:], aad, ct, tag)
}

session_destroy :: proc(s: ^Session) {
	noise.cipherstates_reset(&s.cs)
	s^ = {}
}

// Handshake drives one NK handshake: two messages, client first. Both messages carry a payload
// sealed under the handshake keys; the prologue (the wire version and the game's own bytes) is
// mixed in, so peers with a different prologue fail the handshake.
Handshake :: struct {
	hs:     noise.Handshake_State,
	active: bool,
}

// handshake_client_begin writes message 1 into dst, which must hold HANDSHAKE_OVERHEAD +
// len(payload) bytes.
handshake_client_begin :: proc(h: ^Handshake, server_public: Key, prologue, payload, dst: []u8) -> (msg: []u8, ok: bool) {
	rs: ecdh.Public_Key
	pk := server_public
	if !ecdh.public_key_set_bytes(&rs, .X25519, pk[:]) { return }
	if noise.handshake_init(&h.hs, true, prologue, nil, &rs, NOISE_PROTOCOL) != .Ok { return }
	h.active = true
	m, st := noise.handshake_write_message(&h.hs, payload, dst)
	if st != .Ok && st != .Handshake_Pending { handshake_reset(h); return }
	return m, true
}

// handshake_server_read reads message 1 and returns its payload, written into dst.
handshake_server_read :: proc(h: ^Handshake, kp: ^Keypair, prologue, msg, dst: []u8) -> (payload: []u8, ok: bool) {
	s: ecdh.Private_Key
	defer ecdh.private_key_clear(&s)
	if !ecdh.private_key_set_bytes(&s, .X25519, kp.private[:]) { return }
	if noise.handshake_init(&h.hs, false, prologue, &s, nil, NOISE_PROTOCOL) != .Ok { return }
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
