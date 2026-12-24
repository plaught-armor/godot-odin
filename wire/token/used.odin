package token

// A server's reading of a token: whether it may let someone in now, and which were used before.
//
// The table of used tokens has a fixed size. Full, a server lets nobody in rather than forget one:
// tokens that live a minute keep it nearly empty.

import "core:encoding/endian"
import "../crypto"

// How long a used token is remembered after it expired: a server may take one in time and use it up
// this much later.
KEEP_S :: 10

// The tokens a server has let someone in with, until they expire. One for each token key.
Used :: struct {
	ids:   []u64, // id_of
	until: []i64, // Unix seconds; from then on the place is free
}

Verdict :: enum u8 {
	Ok,
	Bad, // forged, damaged, or made with another key or for another server
	Expired,
	Too_Long, // lives over LIFE_MAX_S more: a wrong clock, or a login server's mistake
	Used,
	Full, // no place to remember it
}

// Memory for n used tokens. False, with nothing kept, when there is none.
@(require_results)
used_init :: proc(u: ^Used, n: int, allocator := context.allocator) -> bool {
	assert(n > 0 && u.ids == nil)
	ids, ids_err := make([]u64, n, allocator)
	if ids_err != nil { return false }
	until, until_err := make([]i64, n, allocator)
	if until_err != nil {
		delete(ids, allocator)
		return false
	}
	u^ = {ids, until}
	return true
}

used_destroy :: proc(u: ^Used, allocator := context.allocator) {
	delete(u.ids, allocator)
	delete(u.until, allocator)
	u^ = {}
}

// The number a used token is remembered by: half its tag, which depends on every byte of it.
@(require_results)
id_of :: proc(sealed: []u8) -> u64 {
	assert(len(sealed) == SEALED_BYTES)
	return endian.unchecked_get_u64le(sealed[SEALED_BYTES - crypto.TAG_BYTES:])
}

// Whether token `id` was used, and a free place for it if not: -1 when there is none.
@(private)
used_find :: proc(u: ^Used, id: u64, now: i64) -> (used: bool, free: int) {
	assert(len(u.ids) == len(u.until))
	free = -1
	for until, i in u.until {
		if until <= now {
			if free < 0 { free = i }
		} else if u.ids[i] == id {
			return true, -1
		}
	}
	return false, free
}

// Server: opens a token and says whether it lets its player in at `now` (Unix seconds). It does not
// use it up: used_add does. g is what the token says for every verdict but .Bad.
@(require_results)
read :: proc(key: ^Key, server: crypto.Key, u: ^Used, sealed: []u8, now: i64) -> (g: Grant, v: Verdict) {
	ok: bool
	if g, ok = open(key, server, sealed); !ok { return g, .Bad }
	if g.expires <= now { return g, .Expired }
	if g.expires - now > LIFE_MAX_S { return g, .Too_Long }
	used, free := used_find(u, id_of(sealed), now)
	if used { return g, .Used }
	if free < 0 { return g, .Full }
	return g, .Ok
}

// Server: token `id`, which expires at `expires`, has let its player in. .Used when it already had, and
// .Full when there is no place to remember it: then the player must go.
@(require_results)
used_add :: proc(u: ^Used, id: u64, expires, now: i64) -> Verdict {
	assert(expires >= 0 && expires <= max(i64) - KEEP_S)
	used, free := used_find(u, id, now)
	if used { return .Used }
	if free < 0 { return .Full }
	u.ids[free], u.until[free] = id, expires + KEEP_S
	return .Ok
}
