package token

// Connect tokens: how a game's own login server lets one player into one game server.
//
// The login server and a game server share a Key. When a player has logged in, the login server
// makes a Ticket for that game server (issue) and sends it to the player over HTTPS. The player's
// client passes it to endpoint.connect, and the game server, with endpoint.Config.tokens set, takes
// no client without one. It learns who the player is from the token, not from the client.
//
// The parts of a ticket, all plain bytes, so a login server in any language can make one:
//
//   ticket  [32]u8 the game server's public key, [32]u8 secret, [232]u8 sealed
//   sealed  [24]u8 nonce, then XChaCha20-Poly1305 of the body: [192]u8 ciphertext, [16]u8 tag
//   body    u64 player, u64 expires (Unix seconds), [32]u8 secret, u16 data length, 6 zero bytes,
//           [136]u8 the game's data, zero padded (integers little-endian)
//
// The key is the shared Key; the associated data is AD_PREFIX, then the game server's public key.
// Secret and nonce are fresh random bytes for each ticket.
//
// What this gives:
//   - Only the login server can make a token, and only the server it names can read it.
//   - The client sends `sealed` in the clear, but not the secret: it goes into the Noise handshake as
//     the pre-shared key (NKpsk0). Someone who copies a token off the network cannot use it.
//   - A server drops a forged token before the handshake's elliptic curve work, so forged hellos
//     take no connection slot and little time.
//   - A token works once (a server keeps the used ones until they expire: Used), and for at most LIFE_MAX_S.
// In endpoint's .Plaintext mode there is no handshake to put the secret in, so there whoever copies
// a token can use it first.
//
// A key made for each game server, when it starts, keeps a stolen one from being worth anything
// elsewhere: with it one can only make tokens for that server.

import "core:crypto/chacha20poly1305"
import "core:encoding/base64"
import "core:encoding/endian"
import "core:mem"
import "../crypto"

NONCE_BYTES :: chacha20poly1305.XIV_SIZE
DATA_MAX :: 136
BODY_HEADER :: 56
BODY_BYTES :: BODY_HEADER + DATA_MAX
SEALED_BYTES :: NONCE_BYTES + BODY_BYTES + chacha20poly1305.TAG_SIZE
TICKET_BYTES :: size_of(Ticket)
TICKET_TEXT :: (TICKET_BYTES + 2) / 3 * 4
// The longest a token may still have to live when a server reads it. The server remembers each used
// token until it expires, so a long life would fill that memory; and a token is for joining now.
LIFE_MAX_S :: 3600
AD_PREFIX :: "wire connect token 1"
#assert(SEALED_BYTES == 232)
#assert(TICKET_BYTES == 296)

// What a login server and one game server share. Secret: whoever has it can let anyone in.
Key :: distinct [chacha20poly1305.KEY_SIZE]u8

// What the player gets. Secret too: until it is used or expires, it is the player's way in.
Ticket :: struct {
	server: crypto.Key, // the game server's public key
	secret: crypto.Key,
	sealed: [SEALED_BYTES]u8,
}

// What a game server reads from a token.
Grant :: struct {
	player:   u64,
	expires:  i64, // Unix seconds
	secret:   crypto.Key,
	data:     [DATA_MAX]u8, // the game's own bytes, data_len of them
	data_len: int,
}

key_generate :: proc() -> (k: Key) {
	crypto.random_bytes(k[:])
	return
}

@(private)
ad_make :: proc "contextless" (server: crypto.Key) -> (ad: [len(AD_PREFIX) + crypto.KEY_BYTES]u8) {
	server := server
	copy(ad[:], AD_PREFIX)
	copy(ad[len(AD_PREFIX):], server[:])
	return
}

// Login server: makes a ticket that lets `player` into the game server with public key `server` until
// `expires` (Unix seconds, at most LIFE_MAX_S ahead of that server's clock; a minute is plenty). data,
// at most DATA_MAX bytes, reaches the game server in its Connected event. False for more data, a key
// never set, or an expires before 1970.
@(require_results)
issue :: proc(key: ^Key, server: crypto.Key, player: u64, expires: i64, data: []u8 = nil) -> (t: Ticket, ok: bool) {
	if len(data) > DATA_MAX || key^ == {} || expires < 0 { return }
	nonce: [NONCE_BYTES]u8
	crypto.random_bytes(t.secret[:])
	crypto.random_bytes(nonce[:])
	t.server = server
	seal(key, &t, player, expires, data, nonce)
	return t, true
}

// Fills t.sealed from t.server, t.secret and the rest.
@(private)
seal :: proc(key: ^Key, t: ^Ticket, player: u64, expires: i64, data: []u8, nonce: [NONCE_BYTES]u8) {
	assert(len(data) <= DATA_MAX && expires >= 0)
	nonce := nonce
	body: [BODY_BYTES]u8
	defer mem.zero_explicit(&body, size_of(body))
	endian.unchecked_put_u64le(body[0:], player)
	endian.unchecked_put_u64le(body[8:], u64(expires))
	copy(body[16:48], t.secret[:])
	endian.unchecked_put_u16le(body[48:], u16(len(data)))
	copy(body[BODY_HEADER:], data)
	copy(t.sealed[:], nonce[:])
	ad := ad_make(t.server)
	ctx: chacha20poly1305.Context
	chacha20poly1305.init_xchacha(&ctx, key[:])
	defer chacha20poly1305.reset(&ctx)
	chacha20poly1305.seal(&ctx, t.sealed[NONCE_BYTES:][:BODY_BYTES], t.sealed[NONCE_BYTES + BODY_BYTES:], nonce[:], ad[:], body[:])
}

// Game server: opens the sealed part of a ticket made for the server with this public key. False
// for one that is forged, damaged, or made with another key or for another server. It checks neither
// the time nor whether the token was used: read does.
@(require_results)
open :: proc(key: ^Key, server: crypto.Key, sealed: []u8) -> (g: Grant, ok: bool) {
	if len(sealed) != SEALED_BYTES { return }
	body: [BODY_BYTES]u8
	defer mem.zero_explicit(&body, size_of(body))
	ad := ad_make(server)
	ctx: chacha20poly1305.Context
	chacha20poly1305.init_xchacha(&ctx, key[:])
	defer chacha20poly1305.reset(&ctx)
	if !chacha20poly1305.open(&ctx, body[:], sealed[:NONCE_BYTES], ad[:], sealed[NONCE_BYTES:][:BODY_BYTES], sealed[NONCE_BYTES + BODY_BYTES:]) { return }
	expires := endian.unchecked_get_u64le(body[8:])
	n := int(endian.unchecked_get_u16le(body[48:]))
	if expires > u64(max(i64)) || n > DATA_MAX { return }
	g.player, g.expires, g.data_len = endian.unchecked_get_u64le(body[0:]), i64(expires), n
	copy(g.secret[:], body[16:48])
	copy(g.data[:], body[BODY_HEADER:][:n])
	return g, true
}

// A ticket as base64 text, for a JSON reply.
ticket_text :: proc(t: Ticket) -> (text: [TICKET_TEXT]u8) {
	raw := transmute([TICKET_BYTES]u8)t
	_, err := base64.encode_into_buf(text[:], raw[:])
	assert(err == nil) // the text is exactly as long as it must be
	return
}

// The ticket in base64 text. False unless it is exactly one ticket, in the one way to write it.
@(require_results)
ticket_parse :: proc(text: string) -> (t: Ticket, ok: bool) {
	raw: [TICKET_BYTES]u8
	if len(text) != TICKET_TEXT { return }
	got, err := base64.decode_into_buf(raw[:], text, options = {.Strict})
	if err != nil || len(got) != TICKET_BYTES { return }
	return transmute(Ticket)raw, true
}
