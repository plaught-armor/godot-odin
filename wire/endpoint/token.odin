package endpoint

// Connect tokens on a server: Config.tokens makes it take only clients whose login server let them
// in. wire/token has the tokens themselves; this file reads the one in a hello, and remembers which
// were used.
//
// Order. A hello's token is opened after the cheap checks (per IP limit, repeated hello, mode,
// build, shape, free slots) and before the global limit, the cookie, the connection slot and the
// handshake. So hellos with forged tokens cost one short decryption each, and use up nothing that
// a player with a real one needs.
//
// Once. A token is used up when its connection is confirmed (the client's first data packet), not at
// the hello: a copied hello, which can never be confirmed in .Encrypted, uses up nothing. Two
// hellos with one token may both be pending; the first to confirm gets in and the other is closed.
// The used ones are remembered until they expire, by this endpoint only. A server that restarts, or
// runs several endpoints, should give each its own keypair or token key, else a token works once in
// each.
//
// The table of used tokens has a fixed size (Config.token_table). Full, the server refuses new
// clients (.Full, logged) rather than forget one: tokens that live a minute keep it nearly empty.

import "core:encoding/endian"
import "core:mem"
import "core:time"
import "../crypto"
import "../token"
import "../transport"

// The most connect's payload may hold with a ticket.
MAX_HELLO_PAYLOAD_TICKET :: MAX_HELLO_PAYLOAD - token.SEALED_BYTES
TOKEN_TABLE_MIN :: 1024
// How long a used token is remembered after it expired. A client whose hello came in time may
// confirm this much later, so longer than PENDING_TIMEOUT_NS.
@(private)
TOKEN_KEEP_S :: 10
#assert(TOKEN_KEEP_S * 1_000_000_000 > PENDING_TIMEOUT_NS)
@(private)
SHAPE_TOKEN :: 1 << 2

// One token a client used.
@(private)
Used_Tokens :: struct {
	ids:   []u64, // token_id
	until: []i64, // Unix seconds; from then on the place is free
}

@(private)
unix_now_system :: proc() -> i64 { return time.time_to_unix(time.now()) }

// The number a used token is remembered by: half its tag, which depends on every byte of it.
@(private)
token_id :: proc(sealed: []u8) -> u64 {
	assert(len(sealed) == token.SEALED_BYTES)
	return endian.unchecked_get_u64le(sealed[token.SEALED_BYTES - crypto.TAG_BYTES:])
}

@(private)
tokens_config_ok :: proc(c: Config) -> bool {
	log := c.transport.log
	if c.role == .Client && (c.tokens || c.token_key != {}) {
		transport.logf(log, .Error, "wire: endpoint.open: a client has a token key; only the login server and the game server may know it. A client passes a ticket to connect")
		return false
	}
	if c.tokens != (c.token_key != {}) {
		transport.logf(log, .Error, "wire: endpoint.open: bad config (tokens is %v, but token_key is %s)", c.tokens, "not set" if c.tokens else "set")
		return false
	}
	return true
}

@(private)
@(require_results)
tokens_open :: proc(e: ^Endpoint) -> bool {
	if !e.cfg.tokens { return true }
	n := e.cfg.token_table if e.cfg.token_table > 0 else max(4 * len(e.conns), TOKEN_TABLE_MIN)
	err: mem.Allocator_Error
	if e.grants, err = make([]Grant, len(e.conns), e.allocator); err != nil { return false }
	if e.used.ids, err = make([]u64, n, e.allocator); err != nil { return false }
	if e.used.until, err = make([]i64, n, e.allocator); err != nil { return false }
	return true
}

@(private)
tokens_close :: proc(e: ^Endpoint) {
	mem.zero_explicit(&e.ticket, size_of(e.ticket))
	mem.zero_explicit(&e.cfg.token_key, size_of(e.cfg.token_key))
	delete(e.grants, e.allocator)
	delete(e.used.ids, e.allocator)
	delete(e.used.until, e.allocator)
	e.grants, e.used = nil, {}
}

// What a server keeps of a connection's token.
@(private)
Grant :: struct {
	using g: token.Grant, // secret: only while the handshake is read
	id:      u64, // token_id
}

// Whether token `id` was used, and a free place for it if not: -1 when there is none.
@(private)
used_find :: proc(u: ^Used_Tokens, id: u64, now: i64) -> (used: bool, free: int) {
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

// Server: reads the token of a hello into g. Any answer but .None is for a refuse, and is counted.
@(private)
@(require_results)
token_check :: proc(e: ^Endpoint, sealed: []u8, g: ^Grant) -> Refuse_Reason {
	log := e.t.log
	ok: bool
	if g.g, ok = token.open(&e.cfg.token_key, e.cfg.keypair.public, sealed); !ok {
		e.stats.token_bad += 1
		if token_first(e, .Token_Bad) { transport.logf(log, .Error, "wire: refused a client whose connect token does not open: forged, or made with another token key or for another server; further ones are only counted") }
		return .Token_Bad
	}
	now := e.cfg.unix_now()
	if g.expires <= now {
		e.stats.token_expired += 1
		if token_first(e, .Token_Expired) { transport.logf(log, .Error, "wire: refused player %d: the connect token expired %d s ago; further ones are only counted", g.player, now - g.expires) }
		return .Token_Expired
	}
	if g.expires - now > token.LIFE_MAX_S {
		e.stats.token_bad += 1
		if token_first(e, .Token_Bad) { transport.logf(log, .Error, "wire: refused player %d: the connect token lives %d s more, and %d is the most; are the login server's clock and this one right? Further ones are only counted", g.player, g.expires - now, token.LIFE_MAX_S) }
		return .Token_Bad
	}
	g.id = token_id(sealed)
	used, free := used_find(&e.used, g.id, now)
	if used {
		e.stats.token_used += 1
		if token_first(e, .Token_Used) { transport.logf(log, .Error, "wire: refused player %d: the connect token was used before; each connect needs its own. Further ones are only counted", g.player) }
		return .Token_Used
	}
	if free < 0 {
		token_table_full(e)
		return .Full
	}
	return .None
}

// Server: the connection in slot ci is confirmed, so its token is used up. False when another
// connection used it first, or there is no place to remember it: then this one must go.
@(private)
@(require_results)
token_burn :: proc(e: ^Endpoint, ci: int) -> bool {
	g := &e.grants[ci]
	used, free := used_find(&e.used, g.id, e.cfg.unix_now())
	if used { e.stats.token_used += 1; return false }
	if free < 0 { token_table_full(e); return false }
	e.used.ids[free], e.used.until[free] = g.id, g.expires + TOKEN_KEEP_S
	return true
}

@(private)
token_table_full :: proc(e: ^Endpoint) {
	e.stats.token_full += 1
	if token_first(e, .Full) { transport.logf(e.t.log, .Error, "wire: refused a client: all %d places for used connect tokens are taken. Give tokens a shorter life, or set Config.token_table; further ones are only counted", len(e.used.ids)) }
}

// Whether this is the first refusal for this reason, the only one that is logged.
@(private)
token_first :: proc(e: ^Endpoint, why: Refuse_Reason) -> bool {
	if why in e.token_logged { return false }
	e.token_logged += {why}
	return true
}

// Client: forgets the ticket, once connected or given up.
@(private)
ticket_drop :: proc(e: ^Endpoint) {
	mem.zero_explicit(&e.ticket, size_of(e.ticket))
	e.has_ticket = false
}

// Client: what a refuse about its token means.
@(private)
token_refused_log :: proc(e: ^Endpoint, why: Refuse_Reason) {
	text: string
	#partial switch why { // the rest are not about tokens
	case .Token_Missing: text = "takes only players with a connect token: pass connect the ticket from the login server"
	case .Token_Bad:     text = "cannot open this client's connect token: it was made with another token key or for another server, or lives over an hour"
	case .Token_Expired: text = "says this client's connect token has expired"
	case .Token_Used:    text = "says this client's connect token was used before: each connect needs its own"
	case: return
	}
	transport.logf(e.t.log, .Error, "wire: the server %s", text)
}

// The player whose connect token let connection h in. False when h is gone or not confirmed yet, and
// always on a server without Config.tokens.
@(require_results)
conn_player :: proc(e: ^Endpoint, h: Conn_Handle) -> (player: u64, ok: bool) {
	check_thread(e)
	ci := conn_of(e, h)
	if ci < 0 || len(e.grants) == 0 { return }
	return e.grants[ci].player, true
}
