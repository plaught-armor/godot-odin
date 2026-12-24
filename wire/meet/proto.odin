package meet

// Meet: how players behind home routers (NATs) reach each other.
//
// A meet server (Server; the program wire/meetd runs one) has a public address and introduces a
// player who hosts a game to the players who join it. The host registers and gets a room code, which
// its player reads out or sends to friends. A joining player gives the code. Both routers block
// packets from outside, except answers to what was sent from inside, so the meet server tells
// each side the other's address, and both send at the same time: each one's packets make its own
// router let the other's in. Where that fails (some routers use a new port for each destination),
// the packets go through the meet server's relay.
//
// Both games use the socket of their own endpoint for all of it, since the address a router gives
// belongs to that socket: a Client puts a second endpoint on it (transport .Shared, endpoint.Side).
// From the first verified packet on the game's endpoint connects as to any server. Everything it
// sends is encrypted from game to game, so the relay carries it without being able to read it.
//
//   proto.odin   the messages and the punch packets
//   server.odin  the meet server: rooms and pairs
//   relay.odin   the meet server: the relay
//   client.odin  both games' side
//
// Who may join. The host's endpoint must take connect tokens (endpoint.Config.tokens). It gives the
// meet server its token key, and the meet server makes a ticket for each player it introduces. So
// only players who came through the meet server get in, each once. Whether the meet server itself
// wants a ticket from a login server, from hosts, from joining players or from both, is its own
// choice (Server_Config.host_tickets, join_tickets). Without, anyone who has a code can join.
//
// What the meet server is trusted with: it hands out the host's public key, and can let anyone into a
// room. Run your own. The peers learn each other's address when they connect directly.
//
// Limits:
//   - Two sides that reach the meet server over different families (one IPv4, one IPv6) meet only
//     over the relay.
//   - A direct connection ends when the host's router gives it another address; joining again helps.
//     Over the relay either side may move.
//   - It asks no router to open a port (UPnP); Godot's UPNP class does.

import "core:crypto/siphash"
import "core:encoding/endian"
import "core:mem"
import "../crypto"
import "../endpoint"
import "../token"
import "../transport"

// Both sides' endpoint.Config.build_hash: "meet" and the version of these messages.
PROTOCOL :: 0x6d656574_00000001
@(private)
CHANNELS := [?]endpoint.Channel_Kind{.Reliable}

// Room codes ------------------------------------------------------------------------------------

// A room's code: 30 random bits, never 0. Six characters to a player (code_text).
Code :: distinct u32
CODE_CHARS :: 6
CODE_BITS :: 5 * CODE_CHARS
@(private)
CODE_ALPHABET :: "0123456789ABCDEFGHJKMNPQRSTVWXYZ" // no I, L, O or U: easy to confuse, or to swear with
#assert(len(CODE_ALPHABET) == 32)

code_text :: proc "contextless" (c: Code) -> (text: [CODE_CHARS]u8) {
	alphabet := CODE_ALPHABET
	for &ch, i in text { ch = alphabet[u32(c) >> uint(5 * (CODE_CHARS - 1 - i)) & 31] }
	return
}

// The code a player typed: small letters, spaces and dashes are fine, and I, L and O are read as the
// digits they look like. False for anything else.
@(require_results)
code_parse :: proc(text: string) -> (c: Code, ok: bool) {
	n := 0
	for ch in transmute([]u8)text {
		v := code_digit(ch)
		if v == SKIP { continue }
		if v == NO_DIGIT || n == CODE_CHARS { return 0, false }
		c = c << 5 | Code(v)
		n += 1
	}
	return c, n == CODE_CHARS && c != 0
}

@(private)
NO_DIGIT :: 255
@(private)
SKIP :: 254

@(private)
code_digit :: proc(ch: u8) -> u8 {
	ch := ch
	if ch >= 'a' && ch <= 'z' { ch -= 'a' - 'A' }
	switch ch {
	case ' ', '-': return SKIP
	case 'I', 'L': return 1
	case 'O':      return 0
	}
	for i in 0 ..< len(CODE_ALPHABET) {
		alphabet := CODE_ALPHABET
		if alphabet[i] == ch { return u8(i) }
	}
	return NO_DIGIT
}

// Messages --------------------------------------------------------------------------------------
//
// One reliable message each way: a host sends Host and gets Room, and then a Peer for each player who
// joins; a player sends Join and gets Found. Either may get Refused instead. All fixed size, integers
// little-endian, inside the encrypted channel.

@(private)
Msg_Kind :: enum u8 {
	Host = 1,
	Room,
	Join,
	Found,
	Peer,
	Refused,
}

Refusal :: enum u8 {
	None,
	No_Room, // no room has this code: a typing mistake, or the host has gone
	Build_Mismatch, // the host runs another build of the game
	Room_Busy, // too many players are joining this room at once; try again in a few seconds
	Server_Full, // no place for another room or pair
	Ticket_Missing, // this meet server wants a ticket from the game's login server
	Ticket_Bad, // forged, or for another server
	Ticket_Expired,
	Ticket_Used,
	Bad_Message, // the two run different versions of wire/meet
}

SECRET_BYTES :: 16
PAIR_KEY_BYTES :: siphash.KEY_SIZE

@(private)
Addr_Wire :: struct #packed {
	ip:   [16]u8,
	port: u16le, // 0: no address
	v6:   u8,
}

@(private)
Host_Msg :: struct #packed {
	kind:       u8,
	has_ticket: u8,
	build:      u64le, // of the game
	server:     crypto.Key, // the public key of the host's endpoint
	token_key:  token.Key, // and its token key
	unix:       i64le, // the host's clock, which reads the tickets
	lan:        Addr_Wire,
	code:       u32le, // the room it had before it lost the meet server, or 0
	secret:     [SECRET_BYTES]u8, // and the proof
	ticket:     [token.SEALED_BYTES]u8,
}

@(private)
Room_Msg :: struct #packed {
	kind:   u8,
	code:   u32le,
	secret: [SECRET_BYTES]u8,
}

@(private)
Join_Msg :: struct #packed {
	kind:       u8,
	has_ticket: u8,
	build:      u64le,
	code:       u32le,
	lan:        Addr_Wire,
	ticket:     [token.SEALED_BYTES]u8,
}

// What each side needs to reach the other.
@(private)
Pair_Wire :: struct #packed {
	id:     u64le,
	key:    [PAIR_KEY_BYTES]u8, // for the punch packets
	public: Addr_Wire, // the other side's address as the meet server sees it
	lan:    Addr_Wire, // only when both are behind one public address
	relay:  u16le, // the relay's port, at the meet server's address; 0 for none
}

@(private)
Found_Msg :: struct #packed {
	kind:   u8,
	pair:   Pair_Wire,
	ticket: token.Ticket, // for the host's endpoint
}

@(private)
Peer_Msg :: struct #packed {
	kind: u8,
	pair: Pair_Wire,
}

@(private)
Refused_Msg :: struct #packed {
	kind: u8,
	why:  u8,
}

// Reads a message of type T. False for another length.
@(private)
@(require_results)
msg_read :: proc(m: ^$T, data: []u8) -> bool {
	if len(data) != size_of(T) { return false }
	mem.copy_non_overlapping(m, raw_data(data), size_of(T))
	return true
}

@(private)
addr_put :: proc "contextless" (a: transport.Addr) -> Addr_Wire {
	return {a.ip, u16le(a.port), u8(a.v6)}
}

// The address, or the zero one (port 0) for none and for one that no player can have.
@(private)
addr_get :: proc "contextless" (w: Addr_Wire) -> transport.Addr {
	if w.port == 0 || w.v6 > 1 || w.ip == {} { return {} }
	return {ip = w.ip, port = u16(w.port), v6 = w.v6 == 1}
}

// Punch packets ---------------------------------------------------------------------------------
//
//   [0] endpoint.WIRE_VERSION, [1] endpoint.Packet_Type.Punch, [2] Stage, [3] Role,
//   [4] u64 pair, [12] u64 nonce, [20] u64 SipHash-2-4 of the first 20 bytes with the pair's key
//
// A Pong gives back the Ping's nonce, from where the Ping arrived. So whoever gets one knows that its
// packets reach the other side at that address, and the other way.

PUNCH_BYTES :: 28

@(private)
Stage :: enum u8 {
	Ping,
	Pong,
}

Role :: enum u8 {
	Host,
	Join,
}
@(private)
ROLE_RELAY :: 2 // Punch.role of the relay's own pings

@(private)
Punch :: struct {
	stage: Stage,
	role:  u8, // who sends it: a Role or ROLE_RELAY
	pair:  u64,
	nonce: u64,
}

@(private)
punch_put :: proc(p: Punch, key: ^[PAIR_KEY_BYTES]u8) -> (b: [PUNCH_BYTES]u8) {
	b[0], b[1], b[2], b[3] = endpoint.WIRE_VERSION, u8(endpoint.Packet_Type.Punch), u8(p.stage), p.role
	endian.unchecked_put_u64le(b[4:], p.pair)
	endian.unchecked_put_u64le(b[12:], p.nonce)
	endian.unchecked_put_u64le(b[20:], siphash.sum_bytes_2_4(b[:20], key[:]))
	return
}

// Reads a punch packet, but not yet its tag, which needs the pair's key (punch_ok).
@(private)
@(require_results)
punch_read :: proc(b: []u8) -> (p: Punch, ok: bool) {
	if len(b) != PUNCH_BYTES || b[0] != endpoint.WIRE_VERSION || b[1] != u8(endpoint.Packet_Type.Punch) { return }
	if b[2] > u8(max(Stage)) || b[3] > ROLE_RELAY { return }
	return {Stage(b[2]), b[3], endian.unchecked_get_u64le(b[4:]), endian.unchecked_get_u64le(b[12:])}, true
}

@(private)
@(require_results)
punch_ok :: proc(b: []u8, key: ^[PAIR_KEY_BYTES]u8) -> bool {
	assert(len(b) == PUNCH_BYTES)
	return siphash.verify_u64_2_4(endian.unchecked_get_u64le(b[20:]), b[:20], key[:])
}
