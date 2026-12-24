package endpoint

// Endpoint: connections over one transport. A server takes many clients; a client has one
// connection, to one server.
//
// One endpoint, one thread. Every endpoint proc must run on the thread that opened it; debug
// builds assert it. Run several endpoints on several threads instead of sharing one.
//
// Time comes in: every proc that can send or time out takes now_ns, a monotonic clock in
// nanoseconds the caller reads once per tick. wire reads a clock itself only to see whether a
// connect token has expired (Config.unix_now).
//
// Security (Config.security, fixed at open):
//   .Encrypted  (default) Noise NK handshake, then an AEAD on every packet: ChaCha20-Poly1305 or
//               AES-256-GCM (Config.cipher; see crypto.odin for how .Auto picks).
//   .Plaintext  the same packets, checks, limits, cookie path and replay window, with the AEAD
//               step skipped. It gives NO protection: anyone on the path can read every packet,
//               inject packets and take over the connection. Use it only in process (the Ring
//               backend), on a LAN or on another link you trust.
// The hello carries the mode, and in .Encrypted the mode is mixed into the Noise prologue, so an
// on-path rewrite of it breaks the handshake. Both sides must be set the same: a server refuses
// a hello in the other mode, and a client never offers or accepts the other mode. A mismatch
// fails the connection with a logged error on both sides (the server logs the first one and
// counts the rest in Stats.refused_mode, so a flood cannot fill the log).
//
// Build hash (Config.build_hash): a 64-bit hash of the protocol and build, chosen by the
// game. The hello carries it, and in .Encrypted it is mixed into the Noise prologue next to the
// mode. A server refuses a client whose hash differs, and both sides log an error naming both
// hashes (the server only the first time; Stats.refused_build counts them all).
//
// crypto.Cipher (Config.cipher, .Encrypted only): the hello carries the client's offer in byte 3
// and the prologue binds it. A server refuses an offer it does not take (Refuse_Reason
// .Cipher_Mismatch, naming the cipher it would take; Stats.refused_cipher counts them; a pinned
// server logs the first); an .Auto client retries once with the named cipher, a pinned one fails. The
// welcome echoes the cipher, and the client drops a welcome whose echo is not its offer before
// it touches the handshake. In .Plaintext the cipher setting is ignored: byte 3 is 0, and a
// server drops a Plaintext hello with any other value (Stats.bad_cipher).
//
// Tag and header (Config.tag, Config.header): the tag is 8 bytes (default) or 16, .Encrypted only;
// the header is .Short (default: the 1-byte form wherever it is exact, see data below) or .Long
// (the 9-byte form on every packet). An 8-byte tag is SipHash-2-4 over the 16-byte Poly1305 tag
// for .ChaCha, and the AES-256-GCM tag truncated to 8 bytes for .AES (see crypto.odin). Both settings change how a data packet parses, so both sides must
// match: the hello carries them in byte 30 and the prologue binds them, and a server refuses a
// client whose differ (Refuse_Reason .Config_Mismatch, naming the server's; Stats.refused_config
// counts them; both sides log the first).
//
// Connect tokens (Config.tokens, connect's ticket): a server can take only clients whose login server
// let them in, and learn from it who each one is (Event.player). See token.odin and wire/token. A
// hello with a token has bit 2 of byte 30 set and the token between its header and its body.
//
// Migration (Config.migrate_ms, .Encrypted only): a NAT may rebind a client to a new address. The
// client sends the long form at least every migrate_ms (default 1000) and after receiving nothing
// for MIGRATE_SILENT_NS. A long-form packet from a new address that is ahead of every seq seen
// and whose tag verifies moves the connection there, on probation: the server keeps sending to the
// old address, and sends the new one only probes. A packet from the old address while on probation
// moves it back (Stats.migrations, migrations_reverted). -1 turns migration off on either side.
// .Plaintext never migrates: without a tag anyone could move it.
//
// A source address can be forged, so packets from the new address prove nothing: only an ack of a
// probe does, since it shows that what goes there reaches the client. A probe is an empty data
// packet under a random seq of the next PROBE_SKIP, and the others of that block are never sent.
// So a client that acks a probe it did not get, to have the server send its stream to a
// stranger, must guess, and an ack naming a skipped seq closes the connection (Stats.probe_guessed).
// Probes answer packets from the new address. A move's first one goes PROBE_FIRST_NS after the last
// probe at the earliest, and each one sent doubles that wait: an ack that comes after the next probe
// left no longer confirms, so the wait must outgrow the round trip.
//
// Integrity limit and rekey: each receiver counts failed tag checks under its current key
// (Conn.auth_fails). The limit is per key and per cipher (crypto.session_fail_limit): 2^26 for
// AES-GCM with its tag cut to 8 bytes, whose forgery odds grow with each try and each success
// (SP 800-38D Appendix C), and 2^32 otherwise; crypto.odin's top comment derives both numbers.
// At half the limit (rekey_at) the receiver asks its peer to move that direction's key on: a
// control frame on CONTROL_CHANNEL naming the receiver's epoch (channel.odin), inside an
// authenticated packet, so only the peer can move a key. The receiver derives the next key and
// opens a switch window (Rekey): the sender moves at some seq S, every packet below S is under
// the old key, every one from S under the next, and S lies in (lo, hi], lo the highest seq the
// old key opened in the window, hi the lowest the next key opened. A packet is tried under the
// keys its seq allows, old first; one that fails all of them counts once against each key it was
// tried under, and a packet the next key opens counts nothing. REKEY_STRAGGLE_NS after the next
// key first verifies (or REPLAY_BITS packets on) the receiver commits: the next key becomes the
// current one and its count the count. A window whose next key never verifies times out (the
// old key stays, the next key's count is kept for the next window). A key at the limit closes
// the connection with .Integrity_Limit, logged, and emits Disconnected (Stats.integrity_closed).
//
// A packet of any other WIRE_VERSION is dropped before it is read (Stats.bad_version).
// A peer built from another codec is refused at hello by its build hash.
//
// Packets (integers little-endian; see channel.odin for what a data packet carries):
//
//   hello      u8 version, u8 type, u8 mode, u8 cipher, u64 client_id, [16]u8 cookie, u16 body_len,
//              u8 shape (bit 0 8-byte tags, bit 1 the long form on every packet), u8 0,
//              u64 build_hash, body (Encrypted: Noise message 1 with the client's payload; Plaintext: the
//              payload), zero padding to HELLO_BYTES. A shorter hello is dropped, so no server
//              reply is ever larger than the request (anti-amplification).
//   cookie     u8 version, u8 type, u8 mode, u8 0, u64 client_id, [16]u8 cookie
//   welcome    u8 version, u8 type, u8 mode, u8 cipher, u64 client_id, then Encrypted: Noise message 2
//              whose payload is the u64 connection id; Plaintext: the u64 connection id. The id
//              is random, nonzero and unique on the server, and fits in a u32.
//   refuse     u8 version, u8 type, u8 mode, u8 reason, u64 client_id, u64 the server's build_hash,
//              u8 the cipher the server would take (.Cipher_Mismatch), the server's shape byte
//              (.Config_Mismatch), else 0
//   data       a header, body, tag (none in Plaintext). The header is the tag's associated data.
//              Its first byte: bit 7 L, bit 6 1 (the data marker; a handshake packet's version
//              byte has it clear), bit 5 D, bits 4..0 seq mod 32.
//                short  the byte
//                long   L set: the byte, u32 connection id, u32 seq bits 0..31
//              The receiver places the seq near the highest one it accepted (see data_in), so
//              the high bits never cross the wire. An Encrypted short form that fails its tag
//              is tried at the lower seqs of its residue the window has not seen (open_short). The sender uses the long form until the
//              peer acks, across a gap of more than SHORT_AHEAD unacked packets, and (client)
//              on the migration timers.
//   disconnect as data with D set and a 1-byte body (the reason); sent DISCONNECT_COPIES times.
//
// Before anything is decrypted a packet must pass, in order: length, connection (by id in the
// long form, by source address in the short form), source address (it must match the
// connection's, except a long-form migration candidate ahead of every seq seen), seq placement
// and the replay window. Then one tag check, and only a packet that passes changes any state. A
// failure only bumps a counter in Stats; nothing is logged per packet.
//
// Handshake: the client sends its hello at once, then again after 250 ms, doubling the gap, and
// gives up HANDSHAKE_GIVE_UP_NS after the first try. The server answers a repeated hello with
// the same welcome. Hellos are rate limited per source IP (a keyed hash into HELLO_BUCKETS token
// buckets, hello_rate per second, burst hello_burst) and in total (global_rate, global_burst). A
// source IP can be spoofed, so a hello whose bucket is empty is answered with a cookie (below), and
// one with a valid cookie draws from a second bucket of the same size and rate, which only a client
// that receives at its address can empty.
// When the global bucket is under half full, or half of the slots no confirmed connection holds are
// pending, the server is under load and answers a hello that has no valid cookie with a cookie (a
// keyed MAC of the address, client id and time), doing no Diffie-Hellman until the client proves it
// receives at its address. A server whose slots are all confirmed refuses Full at once.
//
// A welcomed connection is pending until the first authenticated data packet from the client (the
// client sends one as soon as it reads the welcome). Anyone holding the server's public key can
// forge a valid hello from a spoofed address, so a pending slot is no connection: it emits no
// Connected event, the game cannot send on it, and it expires PENDING_TIMEOUT_NS after its welcome.
// A spoofer cannot echo a cookie, so it holds at most half, rounded up, of the slots that are not
// confirmed. When no slot is free, a hello takes the oldest pending slot, never a confirmed one; it
// always has a valid cookie then, since every slot left is pending.
//
// A connected peer that has sent nothing for KEEPALIVE_NS gets an empty data packet; one that
// has received nothing for TIMEOUT_NS times out.

import "core:crypto/siphash"
import "core:encoding/endian"
import "core:mem"
import "core:sync"
import "../transport"
import "../crypto"
import "../token"

WIRE_VERSION :: 2
HELLO_BYTES :: transport.MTU_DEFAULT
HELLO_HEADER :: 40
COOKIE_BYTES :: 16
COOKIE_PACKET :: 12 + COOKIE_BYTES
REFUSE_PACKET :: 21
WELCOME_HEADER :: 12
WELCOME_MAX :: WELCOME_HEADER + crypto.HANDSHAKE_OVERHEAD + 8
// Data packet header byte: bit 7 the long form, bit 6 the data marker (a handshake packet's
// first byte, WIRE_VERSION, has bits 7 and 6 clear), bit 5 disconnect, bits 4..0 seq mod 32.
DATA_MARK :: 0x40
HDR_LONG :: 0x80
HDR_DISCONNECT :: 0x20
HDR_SEQ :: 0x1f
SHORT_HEADER :: 1
LONG_HEADER :: 9 // the byte, u32 connection id, u32 seq low bits
DATA_HEADER_MAX :: LONG_HEADER
// A short-form seq is placed in (top - behind, top + SHORT_AHEAD], top the highest accepted.
SHORT_BEHIND :: 8
SHORT_AHEAD :: 24
// An Encrypted short form that fails its tag is tried again at the placed seq less 32, 64, ...,
// at each such seq that is a hole in the replay window. The placed seq is at most top +
// SHORT_AHEAD and the window's oldest top - (REPLAY_BITS - 1), so at most SHORT_TRIES tries.
// A copy of a packet already taken is found by its tag prefix (short_dup) and counts as replayed:
// no try when placed at a seen seq, one (charged to the key) when placed ahead of top.
SHORT_SPAN :: 32
SHORT_TRIES :: (crypto.REPLAY_BITS - 1 + SHORT_AHEAD) / SHORT_SPAN + 1
#assert(SHORT_BEHIND + SHORT_AHEAD == SHORT_SPAN)
MIGRATE_SILENT_NS :: 250_000_000 // client: a long form after receiving nothing for this long
// Probes of a migrated connection's new address: the seqs one takes, and how long after the last
// probe, of any address, the first may go. Each one sent doubles the wait for the next.
//
// Short forms find their connection by address. One on probation at an address whose entry another
// connection holds leaves that entry alone, and takes it only when a probe's ack confirms it there.
PROBE_SKIP :: 1 << 8
PROBE_FIRST_NS :: 100_000_000
// The gap in the seqs a probe leaves must stay well inside the peer's replay window.
#assert(2 * PROBE_SKIP <= crypto.REPLAY_BITS)
MAX_HELLO_PAYLOAD :: HELLO_BYTES - HELLO_HEADER - crypto.HANDSHAKE_OVERHEAD
MAX_PROLOGUE :: 256
PROLOGUE_FIXED :: 17 // "wire", version, mode, cipher, build hash, tag bytes, header form
PROLOGUE_CIPHER :: 6
HELLO_BUCKETS :: 4096
HANDSHAKE_FIRST_NS :: 250_000_000
HANDSHAKE_GIVE_UP_NS :: 5_000_000_000
KEEPALIVE_NS :: 1_000_000_000
// Rekey (see the top comment): a receiver asks once its key's failed tags reach rekey_at; a
// sender moves on at most once per REKEY_MIN_NS per direction, and a receiver opens a new switch
// window at most as often. A window whose next key never verifies closes after
// max(4 RTT, REKEY_WAIT_NS); the old key stays REKEY_STRAGGLE_NS after the next one verifies.
REKEY_MIN_NS :: 1_000_000_000
REKEY_WAIT_NS :: 250_000_000
REKEY_STRAGGLE_NS :: 1_000_000_000
// Test-only: failed tags before a rekey request, 0 for the real value (half of
// crypto.session_fail_limit). Any build but odin test refuses another value.
WIRE_REKEY_AT :: #config(WIRE_REKEY_AT, 0)
#assert(WIRE_REKEY_AT == 0 || ODIN_TEST, "wire: WIRE_REKEY_AT is for tests only")
TIMEOUT_NS :: 10_000_000_000
PENDING_TIMEOUT_NS :: HANDSHAKE_GIVE_UP_NS // server: a welcome no data packet answered
COOKIE_EPOCH_NS :: 4_000_000_000
DISCONNECT_COPIES :: 3
CONN_ID_TRIES :: 8

Security :: enum u8 {
	Encrypted,
	Plaintext,
}

// Config.header: .Long sends every data packet in the long form (9 header bytes), which
// carries the connection id and 32 seq bits; .Short uses the short form once the peer acks.
Header :: enum u8 {
	Short,
	Long,
}

Role :: enum u8 {
	Server,
	Client,
}

Packet_Type :: enum u8 {
	Hello = 1,
	Cookie,
	Welcome,
	Refuse,
	Data,
	Disconnect,
	Punch, // opens a way through a NAT before there is a connection; for Side, never for an endpoint itself
}

Refuse_Reason :: enum u8 {
	None,
	Mode_Mismatch,
	Build_Mismatch,
	Full,
	Cipher_Mismatch,
	Config_Mismatch, // tag length or header form differs, or a token for a server that takes none; the refuse names the server's (hello byte 30)
	Token_Missing, // the server takes only clients with a connect token
	Token_Bad, // forged, for another server, or made with another token key
	Token_Expired,
	Token_Used, // each connect needs its own token
}

Disconnect_Reason :: enum u8 {
	Closed,
	Seq_Exhausted,
	Integrity_Limit, // crypto.session_fail_limit tags failed on the connection
}

Conn_Handle :: struct {
	index: u32,
	gen:   u32,
}

Event_Kind :: enum u8 {
	Connected, // data: the client's hello payload (server side)
	Message, // data: one message on channel, valid until the callback returns
	Disconnected, // the peer said goodbye, or we closed it at its failed-tag limit
	Timed_Out,
	Connect_Failed, // client: no welcome within HANDSHAKE_GIVE_UP_NS
	Refused, // client: the server refused (refuse holds why)
}

Event :: struct {
	kind:    Event_Kind,
	conn:    Conn_Handle,
	channel: int,
	data:    []u8,
	refuse:  Refuse_Reason,
	// Connected, on a server with Config.tokens: who the login server says this is, and the bytes it
	// put in the token, valid until the callback returns.
	player:  u64,
	token:   []u8,
}

// Who else uses this endpoint's socket (Endpoint.side): on_packet gets every datagram from addr, and
// every Punch packet, and this endpoint does not. A second endpoint, on a .Shared transport, gets
// its datagrams that way (feed). on_packet runs inside poll; the datagram is valid until it returns.
Side :: struct {
	addr:      transport.Addr, // as transport.dial_addr gives it
	on_packet: proc(user: rawptr, d: ^transport.Datagram), // nil for no side
	user:      rawptr,
}

// Who watches this endpoint's messages (Endpoint.tap): on_message gets each one that send took, once
// however often it is resent, and each one received, just before its Message event.
Tap :: struct {
	on_message: proc(user: rawptr, m: Tap_Message), // nil for no tap; must not call the endpoint
	user:       rawptr,
}

Tap_Message :: struct {
	conn:    Conn_Handle,
	channel: int,
	sent:    bool, // false: received
	data:    []u8, // valid until on_message returns
	now_ns:  i64,
}

// What one connection's packets came to since it began. The bytes are whole datagrams, without the
// 28 (IPv4) or 48 (IPv6) bytes the network adds to each. For a rate, take the difference of two
// (link_loss does).
Link :: struct {
	rtt_ns:     i64, // as rtt_ns gives it
	rx_packets: int,
	rx_bytes:   int,
	rx_span:    int, // rx_packets and those missing between them, but for gaps of over 64
	tx_packets: int,
	tx_bytes:   int,
	tx_acked:   int, // sent more than 64 packets before the newest the peer acked, and acked
	tx_lost:    int, // the same, and not acked: lost, or the peer had no room for its messages
}

// How a short-form data packet carries its seq. Fixed at open; see data_in.
@(private)
Header_Form :: enum u8 {
	Short, // 1 byte, 5 seq bits: Encrypted (the tag catches a misplaced seq), or Plaintext on a FIFO link
	Long, // always the long form: header .Long, or Plaintext on a link that can reorder
}

Event_Proc :: #type proc(user: rawptr, e: ^Endpoint, ev: Event)

Config :: struct {
	role:            Role,
	security:        Security,
	cipher:          crypto.Cipher, // .Encrypted: .Auto (default), .ChaCha or .AES; see crypto.odin
	build_hash:      u64, // protocol and build; both sides must match
	tag:             int, // .Encrypted: tag bytes, 8 or 16; 0 for 8. Both sides must match
	header:          Header, // both sides must match
	migrate_ms:      int, // client: a long form at least this often, so a server follows a NAT rebind; server: 0 or more accepts migration. 0 for 1000, -1 off
	transport:       transport.Config,
	keypair:         crypto.Keypair, // server, .Encrypted
	server_public:   crypto.Key, // client, .Encrypted
	prologue:        []u8, // the game's own bytes, mixed into the handshake; at most MAX_PROLOGUE
	channels:        []Channel_Kind, // the same list on both sides
	max_conns:       int, // server; 0 for 64
	// 0 for 128: FRAG_BYTES each. Half of them, at most MAX_FRAGS, stay free for the peer's next
	// reliable message, so two full peers cannot block each other. A pool under 2 * MAX_FRAGS (114)
	// gives no such guarantee for a reliable message of more fragments than that half.
	chunks_per_conn: int,
	sent_packets:    int, // sent packet table entries per connection, a power of two; 0 for 512
	hello_rate:      int, // per source IP per second; 0 for 4
	hello_burst:     int, // 0 for 8
	global_rate:     int, // all hellos per second; 0 for 1000
	global_burst:    int, // 0 for 200
	tokens:          bool, // server: take only clients with a connect token; see token.odin
	token_key:       token.Key, // server, with tokens: the key shared with the login server
	token_table:     int, // server: how many used tokens it can remember; 0 for 4 per connection, at least 1024
	unix_now:        proc() -> i64, // server, with tokens: the time in Unix seconds; nil for the system's clock
	on_event:        Event_Proc,
	user:            rawptr,
}

Stats :: struct {
	// dropped before decrypt
	short:            int,
	bad_version:      int,
	bad_type:         int,
	unknown_conn:     int,
	unknown_addr:     int, // server: short form from an address no connection has
	wrong_addr:       int,
	bad_seq:          int, // seq 0, at SEQ_LIMIT, or a short form where every packet is long
	replayed:         int,
	unpadded_hello:   int,
	// tags
	tag_checks:       int, // every tag checked; tag_checks - auth_failed packets passed
	auth_failed:      int,
	// dropped after decrypt
	bad_frames:       int,
	bad_ack:          int,
	no_memory:        int, // reliable frames that found no chunk; their packets are not acked
	// handshake
	hello_limited:    int, // hellos with a valid cookie whose IP has both buckets empty
	global_limited:   int,
	cookies_sent:     int,
	cookie_bad:       int,
	handshake_failed: int,
	bad_welcome:      int, // client: a welcome whose connection id is 0 or at least 2^32
	conns_full:       int,
	refused_mode:     int,
	refused_build:    int,
	refused_cipher:   int, // server: offers refused; client: refusals received
	refused_config:   int, // server: tag length or header form differs
	token_missing:    int, // server, Config.tokens: hellos without one
	token_bad:        int, // forged, for another server, made with another key, or living over an hour
	token_expired:    int,
	token_used:       int, // used before; also connections closed because another confirmed first
	token_full:       int, // no place left to remember a used token
	bad_cipher:       int, // hello or welcome with a cipher byte that cannot be
	refuse_ignored:   int, // client: a cipher refuse naming no cipher it could take
	conn_id_rerolls:  int,
	pending_expired:  int, // welcomed, never answered with data
	pending_evicted:  int, // pending slot taken by a newer hello when none was free
	// traffic
	rx_packets:       int,
	rx_bytes:         int, // of the rx_packets, whole datagrams
	tx_packets:       int,
	tx_bytes:         int,
	tx_full:          int,
	resent_frags:     int,
	resent_bytes:     int, // their data
	reasm_expired:    int,
	reasm_dropped:    int,
	// migration
	migrations:       int, // server: a connection moved to a new address
	migrations_reverted: int, // server: moved back on a packet from the old address
	probes:           int, // server: probes sent to a new address
	probe_guessed:    int, // server: connections closed for an ack of a seq a probe skipped
	integrity_closed: int, // connections closed at crypto.session_fail_limit failed tags
	// rekey (receiver: asks, switches, times out; sender: answers)
	rekey_requests:   int, // requests sent, resends included
	rekeys:           int, // receive keys switched (committed)
	rekeys_tx:        int, // send keys moved on at a request
	rekey_dup:        int, // requests for a key already moved on: no-op
	rekey_refused:    int, // requests inside REKEY_MIN_NS of the last move: dropped, resent later
	rekey_timeouts:   int, // windows closed with the next key never verified
	rekey_trials:     int, // second tag checks: a packet tried under both keys
	rekey_stale:      int, // packets below the switch seq after the old key was dropped
	short_retries:    int, // short-form tries past the first: a packet more than SHORT_BEHIND late, or junk
	control_bad:      int, // packets dropped for a malformed control frame
}

@(private)
Conn_State :: enum u8 {
	Free,
	Connecting, // client: hellos out, no welcome yet
	Pending, // server: welcomed, no authenticated data from the client yet
	Connected,
}

@(private)
Conn :: struct {
	state:        Conn_State,
	gen:          u32,
	id:           u32,
	client_id:    u64,
	addr:         transport.Addr,
	local:        transport.Local, // server: the address of ours the client sends to, which answers leave from
	sess:         crypto.Session,
	hs:           crypto.Handshake,
	last_recv_ns: i64,
	last_send_ns: i64,
	last_long_ns: i64, // client: the last long-form packet sent
	rx_packets:   int, // for link: see Link
	rx_bytes:     int,
	rx_skip:      u64, // the seqs up to sess.rx.top that rx_span leaves out
	tx_bytes:     int,
	tx_skip:      u64, // the seqs up to sess.tx_seq that no packet had
	cipher:       crypto.Cipher, // .Encrypted: client: the offer; server: the one taken
	retried:      bool, // client: the hello was rebuilt once for a cipher refuse
	start_ns:     i64, // client: first hello; server: the welcome
	next_ns:      i64, // client: next hello resend
	gap_ns:       i64,
	welcome:      [WELCOME_MAX]u8, // server: repeated for a repeated hello
	welcome_len:  int,
	payload:      [MAX_HELLO_PAYLOAD]u8, // server, while pending: the hello payload, for Connected; client: for a retry
	payload_len:  int,
	// server, migration: while on probation the new address is unconfirmed, and all but the
	// probes goes to old_addr
	old_addr:     transport.Addr,
	old_local:    transport.Local,
	probation:    bool,
	probe_due:    bool, // a packet came from the new address since the last probe
	probe_lo:     u64, // the last probe's block of seqs, 0 before the first one to this address
	probe_seq:    u64, // the one it was sent under
	probe_ns:     i64, // when it was sent; kept over moves, so moving often buys no more probes
	probe_gap:    i64, // least time from it to the next; doubles with each
	auth_fails:   u64, // failed tags under the current receive key
	rk:           Rekey,
	cs:           Chan_Set,
}

// One connection's rekey state; see the top comment. state stays .None outside a switch, the
// only field the per-packet path reads then.
@(private)
Rekey_State :: enum u8 {
	None,
	Asked, // the next receive key is derived, a request is out, nothing verified under it yet
	Live, // the next key verified at hi; the old one opens what lies below hi until it drops
	Settling, // the old key is gone; seqs below hi are refused untried until they leave the window
}

@(private)
Rekey :: struct {
	state:      Rekey_State,
	lo:         u64, // highest seq verified under the old key since the window opened
	hi:         u64, // lowest seq verified under the next key; max(u64) before one
	fails_next: u64, // failed tags under the next key: kept across windows that time out, since
	                 // the next key stays the same until a commit
	window_ns:  i64, // when the last window opened (the receiver's rate limit)
	live_ns:    i64, // when the next key first verified
	settle_ns:  i64, // when the old key dropped
	ask_ns:     i64, // next request (re)send
	tx_ns:      i64, // sender: the last time the send key moved on
	windows:    u32, // windows opened
	moved:      u32, // send keys moved on
}

@(private)
Bucket :: struct {
	tokens:  f64,
	last_ns: i64,
}

@(private)
Open_Packet :: struct {
	d:     ^transport.Datagram,
	ci:    int,
	len:   int,
	seq:   u64,
	typ:   Packet_Type, // .Data or .Disconnect
	hdr:   int, // header bytes
	probe: bool, // goes to an address on probation
	nrefs: int,
	refs:  [MAX_REFS]Ref,
}

Endpoint :: struct {
	cfg:        Config,
	t:          transport.Transport,
	conns:      []Conn,
	ids:        Id_Table, // connection id -> conn index
	hellos:     Id_Table, // keyed hash of (address, client id) -> conn index, while pending
	addrs:      Id_Table, // server: keyed hash of the address -> conn index, once connected
	hit:        int, // server: 1 + the conn index the last short form found, or 0
	hit_addr:   transport.Addr,
	form:       Header_Form,
	migrate_ns: i64, // Config.migrate_ms; client: the long form interval; server: migration on; 0 for off
	block:      []u8,
	scratch:    []u8, // MAX_MESSAGE: one reassembled message
	tags:       []u32, // .Encrypted: per connection slot, the first 4 tag bytes of the packet taken at each seq, by seq % REPLAY_BITS (short_dup)
	hello:      []u8, // client: HELLO_BYTES, resent as is
	prologue:   [PROLOGUE_FIXED + MAX_PROLOGUE]u8,
	prolen:     int,
	buckets:    []Bucket, // server: per source IP, see ip_bucket
	proven_buckets: []Bucket, // server: the same for hellos with a valid cookie whose IP has none left in buckets
	global:     Bucket,
	bucket_key: [siphash.KEY_SIZE]u8,
	cookie_key: [siphash.KEY_SIZE]u8,
	hello_key:  [siphash.KEY_SIZE]u8,
	addr_key:   [siphash.KEY_SIZE]u8,
	txb:        []transport.Datagram,
	txn:        int,
	op:         Open_Packet,
	npending:   int, // server: conns in .Pending
	nconfirmed: int, // server: conns in .Connected
	now:        i64,
	polling:    bool, // inside poll: close waits for its end
	closing:    bool, // close was called in that poll: no more events
	thread:     int,
	offer:      crypto.Cipher, // .Encrypted: what a client offers, and what a server names in a refuse
	takes:      bit_set[crypto.Cipher], // server, .Encrypted: offers it accepts
	mode_logged: bool,
	build_logged: bool,
	cipher_logged: bool,
	config_logged: bool,
	tag:        int, // tag bytes: Config.tag in .Encrypted, 0 in .Plaintext
	allocator:  mem.Allocator,
	stats:      Stats,
	ticket:     token.Ticket, // client: while connecting with one
	has_ticket: bool,
	grants:     []Grant, // server, Config.tokens: per connection slot
	used:       token.Used,
	side:       Side, // set it between polls
	tap:        Tap, // set it between polls
	token_logged: bit_set[Refuse_Reason; u16],
}

@(private)
check_thread :: #force_inline proc "contextless" (e: ^Endpoint) {
	when ODIN_DEBUG {
		if sync.current_thread_id() != e.thread {
			panic_contextless("wire: an endpoint was used from a thread other than the one that opened it")
		}
	}
}

@(private)
tag_len :: #force_inline proc "contextless" (e: ^Endpoint) -> int {
	return e.tag
}

// The bytes each data packet adds around its message: the header in the form this endpoint
// sends where it is exact (a reordering plaintext link sends some in the long form) and the tag.
packet_overhead :: proc "contextless" (e: ^Endpoint) -> int {
	return (LONG_HEADER if e.form == .Long else SHORT_HEADER) + e.tag
}

// Hello byte 30, and prologue bytes 15 and 16 in another form: what both sides must share for
// a data packet to parse. Bit 0: 8-byte tags; bit 1: the long form on every packet. Bit 2, in the
// hello only: it has a connect token. The handshake binds that one by its name (NKpsk0 or NK).
@(private)
shape_byte :: proc(e: ^Endpoint) -> u8 {
	return u8(e.tag == crypto.SHORT_TAG_BYTES) | u8(e.form == .Long) << 1 | (SHAPE_TOKEN if e.cfg.tokens || e.has_ticket else 0)
}

// Set by the first endpoint that resolves cipher .Auto, so the choice is logged once per process.
@(private)
auto_cipher_logged: bool

// Open / close ---------------------------------------------------------------------------------

open :: proc(e: ^Endpoint, cfg: Config, allocator: mem.Allocator) -> bool {
	e^ = {}
	e.allocator = allocator
	e.thread = sync.current_thread_id()
	c := cfg
	if c.max_conns <= 0 { c.max_conns = 64 }
	if c.role == .Client { c.max_conns = 1 }
	if c.chunks_per_conn <= 0 { c.chunks_per_conn = 128 }
	if c.sent_packets <= 0 { c.sent_packets = 512 }
	if c.hello_rate <= 0 { c.hello_rate = 4 }
	if c.hello_burst <= 0 { c.hello_burst = 8 }
	if c.global_rate <= 0 { c.global_rate = 1000 }
	if c.global_burst <= 0 { c.global_burst = 200 }
	if c.tag == 0 { c.tag = crypto.SHORT_TAG_BYTES }
	if c.migrate_ms == 0 { c.migrate_ms = 1000 }
	if c.unix_now == nil { c.unix_now = unix_now_system }
	log := c.transport.log
	if !tokens_config_ok(c) { return false }
	if (c.tag != crypto.SHORT_TAG_BYTES && c.tag != crypto.TAG_BYTES) || c.header > .Long || c.migrate_ms < -1 {
		transport.logf(log, .Error, "wire: endpoint.open: bad config (tag %d: 8 or 16; header %d; migrate_ms %d: -1 or more)", c.tag, u8(c.header), c.migrate_ms)
		return false
	}
	if len(c.channels) > MAX_CHANNELS || len(c.prologue) > MAX_PROLOGUE || c.chunks_per_conn > 65535 ||
	   c.sent_packets & (c.sent_packets - 1) != 0 || c.sent_packets < 64 {
		transport.logf(log, .Error, "wire: endpoint.open: bad config (channels %d of %d, prologue %d of %d, chunks %d, sent_packets %d: a power of two, at least 64)",
			len(c.channels), MAX_CHANNELS, len(c.prologue), MAX_PROLOGUE, c.chunks_per_conn, c.sent_packets)
		return false
	}
	if c.transport.mtu != 0 && c.transport.mtu < transport.MTU_DEFAULT {
		transport.logf(log, .Error, "wire: endpoint.open: mtu %d is under %d", c.transport.mtu, transport.MTU_DEFAULT)
		return false
	}
	if c.security == .Encrypted {
		hw := crypto.aes_hw()
		e.offer, e.takes = crypto.cipher_resolve(c.cipher, hw)
		if c.cipher == .Auto && !sync.atomic_exchange(&auto_cipher_logged, true) {
			if c.role == .Client {
				transport.logf(log, .Info, "wire: cipher Auto offers %s (%s)", crypto.cipher_name(e.offer), "AES-NI and PCLMULQDQ present" if hw else "no AES-NI or PCLMULQDQ")
			} else {
				transport.logf(log, .Info, "wire: cipher Auto takes %s", "AES-256-GCM and ChaCha20-Poly1305" if hw else "only ChaCha20-Poly1305 (no AES-NI or PCLMULQDQ)")
			}
		}
	}
	e.cfg = c
	e.tag = c.tag if c.security == .Encrypted else 0
	// Five seq bits place a packet exactly unless it arrives more than SHORT_BEHIND late. Encrypted
	// drops a misplaced packet at its tag. Plaintext has no tag, so it uses 5 bits only on the
	// Ring without the conditioner, whose SPSC rings are strictly FIFO, and the long form (32 seq
	// bits) elsewhere.
	e.form = .Short
	if c.header == .Long || (c.security == .Plaintext && (c.transport.backend != .Ring || c.transport.cond.enabled)) {
		e.form = .Long
	}
	e.migrate_ns = i64(max(c.migrate_ms, 0)) * 1_000_000
	prologue := [7]u8{'w', 'i', 'r', 'e', WIRE_VERSION, u8(c.security), 0}
	copy(e.prologue[:], prologue[:])
	endian.unchecked_put_u64le(e.prologue[7:], c.build_hash)
	e.prologue[15], e.prologue[16] = u8(e.tag), u8(e.form)
	copy(e.prologue[PROLOGUE_FIXED:], c.prologue)
	e.prolen = PROLOGUE_FIXED + len(c.prologue)
	c.transport.report_local = c.role == .Server
	if !transport.open(&e.t, c.transport, allocator) { transport.close(&e.t); return false }
	per := chan_bytes(c.channels, c.chunks_per_conn, c.sent_packets) + 64
	err: mem.Allocator_Error
	ok := true
	if e.conns, err = make([]Conn, c.max_conns, allocator); err != nil { ok = false }
	if ok { if e.block, err = make([]u8, per * c.max_conns, allocator); err != nil { ok = false } }
	if ok { if e.scratch, err = make([]u8, MAX_MESSAGE, allocator); err != nil { ok = false } }
	if ok && c.security == .Encrypted { if e.tags, err = make([]u32, c.max_conns * crypto.REPLAY_BITS, allocator); err != nil { ok = false } }
	if ok && c.role == .Client { if e.hello, err = make([]u8, HELLO_BYTES, allocator); err != nil { ok = false } }
	if ok && c.role == .Server { if e.buckets, err = make([]Bucket, HELLO_BUCKETS, allocator); err != nil { ok = false } }
	if ok && c.role == .Server { if e.proven_buckets, err = make([]Bucket, HELLO_BUCKETS, allocator); err != nil { ok = false } }
	if ok { ok = id_table_init(&e.ids, c.max_conns, allocator) && id_table_init(&e.hellos, c.max_conns, allocator) && id_table_init(&e.addrs, c.max_conns, allocator) && tokens_open(e) }
	if !ok {
		transport.logf(log, .Error, "wire: endpoint.open: out of memory for %d connections (%d bytes each)", c.max_conns, per)
		endpoint_free(e)
		return false
	}
	for &conn, i in e.conns { chan_init(&conn.cs, c.channels, c.chunks_per_conn, c.sent_packets, e.block[i * per:][:per]) }
	for &b in e.buckets { b.tokens = f64(c.hello_burst) }
	for &b in e.proven_buckets { b.tokens = f64(c.hello_burst) }
	e.global.tokens = f64(c.global_burst)
	crypto.random_bytes(e.bucket_key[:])
	crypto.random_bytes(e.cookie_key[:])
	crypto.random_bytes(e.hello_key[:])
	crypto.random_bytes(e.addr_key[:])
	e.op.ci = -1
	return true
}

// Says goodbye to every connection, sends what is queued, and frees everything. In an on_event
// callback it takes effect when that poll ends, and no event follows it: keep e until poll returns,
// and open it again only after. Closing twice does nothing.
close :: proc(e: ^Endpoint, now_ns: i64) {
	check_thread(e)
	if e.polling { e.closing = true; return }
	e.now = now_ns
	for &c, i in e.conns {
		if c.state == .Connected || c.state == .Pending { send_disconnect(e, i, .Closed) }
		if c.state != .Free { conn_free(e, i) }
	}
	tx_flush(e)
	endpoint_free(e)
}

@(private)
endpoint_free :: proc(e: ^Endpoint) {
	transport.close(&e.t)
	tokens_close(e)
	id_table_destroy(&e.ids, e.allocator)
	id_table_destroy(&e.addrs, e.allocator)
	id_table_destroy(&e.hellos, e.allocator)
	delete(e.conns, e.allocator)
	delete(e.block, e.allocator)
	delete(e.scratch, e.allocator)
	delete(e.tags, e.allocator)
	delete(e.hello, e.allocator)
	delete(e.buckets, e.allocator)
	delete(e.proven_buckets, e.allocator)
	e.conns, e.block, e.scratch, e.tags, e.hello, e.buckets, e.proven_buckets = nil, nil, nil, nil, nil, nil, nil
}

// Connections ----------------------------------------------------------------------------------

// The handle of connection slot ci, of 0 ..< len(conns): one of no connection when the slot has none.
handle_of :: #force_inline proc "contextless" (e: ^Endpoint, ci: int) -> Conn_Handle {
	return {u32(ci), e.conns[ci].gen}
}

@(private)
conn_of :: proc "contextless" (e: ^Endpoint, h: Conn_Handle) -> int {
	if int(h.index) >= len(e.conns) { return -1 }
	c := &e.conns[h.index]
	if c.state != .Connected || c.gen != h.gen { return -1 }
	return int(h.index)
}

// The connection whose peer is at address a, as transport.dial_addr gives it.
@(require_results)
conn_at :: proc(e: ^Endpoint, a: transport.Addr) -> (h: Conn_Handle, ok: bool) {
	check_thread(e)
	if len(e.conns) == 0 { return }
	ci := addr_find(e, a) if e.cfg.role == .Server else 0
	if ci < 0 || e.conns[ci].state != .Connected || e.conns[ci].addr != a { return }
	return handle_of(e, ci), true
}

@(private)
emit :: proc(e: ^Endpoint, ev: Event) {
	if e.cfg.on_event != nil && !e.closing { e.cfg.on_event(e.cfg.user, e, ev) }
}

@(private)
hello_key :: proc(e: ^Endpoint, a: transport.Addr, client_id: u64) -> u64 {
	buf: [27]u8
	ip := a.ip
	copy(buf[:16], ip[:])
	endian.unchecked_put_u16le(buf[16:], a.port)
	buf[18] = u8(a.v6)
	endian.unchecked_put_u64le(buf[19:], client_id)
	return siphash.sum_bytes_2_4(buf[:], e.hello_key[:]) | 1
}

// Server address table: a keyed SipHash-1-3 of the address, then a full compare on lookup.
@(private)
addr_key :: proc(e: ^Endpoint, a: transport.Addr) -> u64 {
	buf: [19]u8
	ip := a.ip
	copy(buf[:16], ip[:])
	endian.unchecked_put_u16le(buf[16:], a.port)
	buf[18] = u8(a.v6)
	return siphash.sum_bytes_1_3(buf[:], e.addr_key[:]) | 1
}

@(private)
addr_find :: proc(e: ^Endpoint, a: transport.Addr) -> int {
	if e.hit > 0 && e.hit_addr == a { return e.hit - 1 }
	ci := id_table_find(&e.addrs, addr_key(e, a))
	if ci < 0 { return -1 }
	c := &e.conns[ci]
	if c.addr != a && !(c.probation && c.old_addr == a) { return -1 } // a hash collision is a miss
	e.hit, e.hit_addr = ci + 1, a
	return ci
}

// The last connection proven at an address (its handshake or a probe's ack) owns its entry; an
// older one at the same address loses its short-form path and times out.
@(private)
addr_insert :: proc(e: ^Endpoint, ci: int) {
	id_table_insert(&e.addrs, addr_key(e, e.conns[ci].addr), ci)
	e.hit = 0
}

// Removes the entry for address a, if connection ci owns it.
@(private)
addr_remove :: proc(e: ^Endpoint, ci: int, a: transport.Addr) {
	k := addr_key(e, a)
	if id_table_find(&e.addrs, k) == ci { id_table_remove(&e.addrs, k) }
	e.hit = 0
}

@(private)
conn_free :: proc(e: ^Endpoint, ci: int) {
	if e.op.d != nil && e.op.ci == ci { pkt_end(e) }
	c := &e.conns[ci]
	if c.id != 0 { id_table_remove(&e.ids, u64(c.id)) }
	if c.state == .Connected && e.cfg.role == .Server {
		addr_remove(e, ci, c.addr)
		if c.probation { addr_remove(e, ci, c.old_addr) }
		e.nconfirmed -= 1
	}
	if c.state == .Pending {
		id_table_remove(&e.hellos, hello_key(e, c.addr, c.client_id))
		e.npending -= 1
	}
	crypto.session_destroy(&c.sess)
	crypto.handshake_reset(&c.hs)
	chan_reset(&c.cs)
	// The next connection in this slot starts with no tags: none of these may match its packets.
	if len(e.tags) > 0 { mem.zero_slice(e.tags[ci * crypto.REPLAY_BITS:][:crypto.REPLAY_BITS]) }
	if len(e.grants) > 0 { e.grants[ci] = {} }
	if e.has_ticket { ticket_drop(e) }
	gen := c.gen + 1
	cs := c.cs
	c^ = {}
	c.cs, c.gen = cs, gen
}

// Ends a connection from our side: DISCONNECT_COPIES disconnect packets, then free.
disconnect :: proc(e: ^Endpoint, h: Conn_Handle, now_ns: i64) {
	check_thread(e)
	e.now = now_ns
	ci := conn_of(e, h)
	if ci < 0 { return }
	send_disconnect(e, ci, .Closed)
	conn_free(e, ci)
}

@(private)
send_disconnect :: proc(e: ^Endpoint, ci: int, why: Disconnect_Reason) {
	for _ in 0 ..< DISCONNECT_COPIES {
		if !pkt_begin(e, ci, .Disconnect) { return }
		e.op.d.buf[e.op.len] = u8(why)
		e.op.len += 1
		pkt_end(e)
	}
}

conn_count :: proc(e: ^Endpoint) -> int {
	n := 0
	for c in e.conns { if c.state == .Connected { n += 1 } }
	return n
}

// The connected peer's address, or false.
conn_addr :: proc(e: ^Endpoint, h: Conn_Handle) -> (transport.Addr, bool) {
	ci := conn_of(e, h)
	if ci < 0 { return {}, false }
	return e.conns[ci].addr, true
}

// Smoothed round trip time, 100 ms until the first is known. It takes in the peer's wait for its next
// poll. It is measured while reliable messages go out or the peer sends 20 packets a second or more.
rtt_ns :: proc(e: ^Endpoint, h: Conn_Handle) -> i64 {
	ci := conn_of(e, h)
	if ci < 0 { return 0 }
	return e.conns[ci].cs.srtt_ns
}

// What the connection's packets came to so far; false when it is gone.
@(require_results)
link :: proc(e: ^Endpoint, h: Conn_Handle) -> (l: Link, ok: bool) {
	check_thread(e)
	ci := conn_of(e, h)
	if ci < 0 { return }
	c := &e.conns[ci]
	open := 1 if e.op.d != nil && e.op.ci == ci else 0 // has a seq, but is not sent yet
	return {
		rtt_ns = c.cs.srtt_ns,
		rx_packets = c.rx_packets,
		rx_bytes = c.rx_bytes,
		rx_span = int(c.sess.rx.top - c.rx_skip),
		tx_packets = int(c.sess.tx_seq - c.tx_skip) - open,
		tx_bytes = c.tx_bytes,
		tx_acked = c.cs.out_acked,
		tx_lost = c.cs.out_lost,
	}, true
}

// The share of packets lost each way between two looks at the same connection, 0 to 1. What we sent
// counts once the peer acked a packet 64 later, so out is late by as many packets.
@(require_results)
link_loss :: proc "contextless" (a, b: Link) -> (into, out: f32) {
	span, got := b.rx_span - a.rx_span, b.rx_packets - a.rx_packets
	if span > 0 { into = clamp(1 - f32(got) / f32(span), 0, 1) } // a late packet may land past a
	lost, acked := b.tx_lost - a.tx_lost, b.tx_acked - a.tx_acked
	if lost + acked > 0 { out = f32(lost) / f32(lost + acked) }
	return
}

// Client: start connecting. payload (at most MAX_HELLO_PAYLOAD bytes) reaches the server in its
// Connected event. A Connected, Refused or Connect_Failed event follows from a later poll. False, with
// an error logged, for an address this client's socket cannot reach (transport.dial_addr).
//
// ticket, from the game's login server (token.ticket_parse), is for a server that takes only clients
// with a connect token. It names the server's public key, which replaces Config.server_public; the
// payload may then hold MAX_HELLO_PAYLOAD_TICKET bytes. It works for one connection.
connect :: proc(e: ^Endpoint, server: transport.Addr, payload: []u8, now_ns: i64, ticket: ^token.Ticket = nil) -> bool {
	check_thread(e)
	e.now = now_ns
	c := &e.conns[0]
	if e.cfg.role != .Client || c.state != .Free || len(payload) > (MAX_HELLO_PAYLOAD if ticket == nil else MAX_HELLO_PAYLOAD_TICKET) { return false }
	to := transport.dial_addr(&e.t, server) or_return
	id := client_id_draw(crypto.random_bytes)
	if id == 0 {
		transport.logf(e.t.log, .Error, "wire: endpoint.connect: no client id after %d tries; the entropy source looks broken", CONN_ID_TRIES)
		return false
	}
	c.client_id = id
	c.addr = to
	c.cipher = e.offer
	c.payload_len = copy(c.payload[:], payload)
	if ticket != nil { e.ticket, e.has_ticket = ticket^, true }
	mem.zero_slice(e.hello)
	if !hello_build(e) {
		transport.logf(e.t.log, .Error, "wire: endpoint.connect: bad server public key")
		conn_free(e, 0)
		return false
	}
	c.state = .Connecting
	c.start_ns, c.next_ns, c.gap_ns = now_ns, now_ns, HANDSHAKE_FIRST_NS
	return true
}

// A client id from random: never 0, which means none. 0 when CONN_ID_TRIES draws all gave 0.
@(private)
client_id_draw :: proc(random: proc(dst: []u8)) -> u64 {
	b: [8]u8
	for _ in 0 ..< CONN_ID_TRIES {
		random(b[:])
		if id := endian.unchecked_get_u64le(b[:]); id != 0 { return id }
	}
	return 0
}

// Client: writes the hello for conns[0] into e.hello, offering c.cipher. The cookie bytes are
// kept, so a rebuild after a cipher refuse still carries a cookie the server sent.
@(private)
hello_build :: proc(e: ^Endpoint) -> bool {
	c := &e.conns[0]
	h := e.hello
	mem.zero_slice(h[:12])
	mem.zero_slice(h[28:])
	h[0], h[1], h[2] = WIRE_VERSION, u8(Packet_Type.Hello), u8(e.cfg.security)
	endian.unchecked_put_u64le(h[4:], c.client_id)
	payload := c.payload[:c.payload_len]
	server, psk, at := e.cfg.server_public, (^crypto.Key)(nil), HELLO_HEADER
	if e.has_ticket {
		server, psk = e.ticket.server, &e.ticket.secret
		at += copy(h[HELLO_HEADER:], e.ticket.sealed[:])
	}
	body: []u8
	switch e.cfg.security {
	case .Encrypted:
		h[3] = u8(c.cipher)
		e.prologue[PROLOGUE_CIPHER] = u8(c.cipher)
		crypto.handshake_reset(&c.hs)
		ok: bool
		body, ok = crypto.handshake_client_begin(&c.hs, c.cipher, server, e.prologue[:e.prolen], payload, h[at:], psk)
		if !ok { return false }
	case .Plaintext:
		body = h[at:][:len(payload)]
		copy(body, payload)
	}
	endian.unchecked_put_u16le(h[28:], u16(len(body)))
	h[30] = shape_byte(e)
	endian.unchecked_put_u64le(h[32:], e.cfg.build_hash)
	return true
}

// conn_cipher is the cipher a connection seals with (.Auto, meaning none, in .Plaintext).
conn_cipher :: proc(e: ^Endpoint, h: Conn_Handle) -> crypto.Cipher {
	ci := conn_of(e, h)
	if ci < 0 { return .Auto }
	return e.conns[ci].cipher
}

// Client: the one connection's handle once connected.
server :: proc(e: ^Endpoint) -> (Conn_Handle, bool) {
	if len(e.conns) == 0 || e.conns[0].state != .Connected { return {}, false }
	return handle_of(e, 0), true
}

// Poll -----------------------------------------------------------------------------------------

// Receives everything waiting, runs timers and resends, and sends what is queued. Events arrive
// through cfg.on_event during the call.
poll :: proc(e: ^Endpoint, now_ns: i64) {
	check_thread(e)
	e.now = now_ns
	e.polling = true
	for _ in 0 ..< 64 {
		rx := transport.recv_batch(&e.t, now_ns)
		if e.t.rx_raw == 0 { break } // not len(rx) == 0: a batch of dropped datagrams is empty too
		for &d in rx { packet_in(e, &d) }
		transport.recv_done(&e.t)
	}
	for &c, i in e.conns {
		switch c.state {
		case .Free:
		case .Connecting:
			if now_ns - c.start_ns >= HANDSHAKE_GIVE_UP_NS {
				conn_free(e, i)
				emit(e, {kind = .Connect_Failed})
			} else if now_ns >= c.next_ns {
				raw_send(e, c.addr, {}, e.hello)
				c.next_ns = now_ns + c.gap_ns
				c.gap_ns *= 2
			}
		case .Pending:
			if now_ns - c.start_ns >= PENDING_TIMEOUT_NS {
				conn_free(e, i)
				e.stats.pending_expired += 1
			}
		case .Connected:
			if now_ns - c.last_recv_ns >= TIMEOUT_NS {
				h := handle_of(e, i)
				conn_free(e, i)
				emit(e, {kind = .Timed_Out, conn = h})
				continue
			}
			reasm_expire(e, &c.cs)
			chan_resend(e, i)
			if c.rk.state != .None && c.state == .Connected { rekey_tick(e, i) }
			if c.probation && c.state == .Connected { probe_tick(e, i) }
			if c.state == .Connected && (c.cs.ack_due || now_ns - c.last_send_ns >= KEEPALIVE_NS) {
				if pkt_begin(e, i, .Data) { pkt_end(e) }
			}
		}
	}
	tx_flush(e)
	poll_end(e)
}

@(private)
poll_end :: proc(e: ^Endpoint) {
	e.polling = false
	if e.closing {
		e.closing = false
		close(e, e.now)
	}
}

// One datagram for an endpoint on a .Shared transport, from its parent's Side.on_packet. Does with it
// what poll does with those it receives itself; answers go out at the next poll. After a close in
// one of its callbacks it does nothing.
feed :: proc(e: ^Endpoint, d: ^transport.Datagram, now_ns: i64) {
	if len(e.conns) == 0 { return }
	check_thread(e)
	assert(!e.polling, "wire: endpoint.feed: called in one of this endpoint's own callbacks")
	e.now, e.polling = now_ns, true
	packet_in(e, d)
	poll_end(e)
}

// Queues one datagram that belongs to no connection, a Punch, from this endpoint's socket. It leaves at
// the next flush or poll. `to` is as transport.dial_addr gives it.
send_raw :: proc(e: ^Endpoint, to: transport.Addr, via: transport.Local, b: []u8, now_ns: i64) {
	check_thread(e)
	assert(len(b) <= transport.MTU_DEFAULT)
	e.now = now_ns
	raw_send(e, to, via, b)
}

// Sends what is queued without waiting for the next poll.
flush :: proc(e: ^Endpoint, now_ns: i64) {
	check_thread(e)
	e.now = now_ns
	tx_flush(e)
}

// Queues a message. Unreliable and sequenced messages go out at the next flush or poll and are
// never stored; reliable ones are stored until acked.
send :: proc(e: ^Endpoint, h: Conn_Handle, channel: int, data: []u8, now_ns: i64) -> Send_Result {
	check_thread(e)
	e.now = now_ns
	ci := conn_of(e, h)
	if ci < 0 { return .Not_Connected }
	when ODIN_DEBUG { assert(channel != int(CONTROL_CHANNEL), "wire: send: channel 0xFF is wire's own (CONTROL_CHANNEL)") }
	if channel < 0 || channel >= len(e.cfg.channels) { return .Bad_Channel }
	if len(data) > MAX_MESSAGE { return .Too_Big }
	res := chan_send(e, ci, channel, data)
	if res == .Ok && e.tap.on_message != nil {
		e.tap.on_message(e.tap.user, {conn = h, channel = channel, sent = true, data = data, now_ns = now_ns})
	}
	return res
}

@(private)
packet_in :: proc(e: ^Endpoint, d: ^transport.Datagram) {
	p := d.buf[:d.len]
	if e.side.on_packet != nil && d.addr == e.side.addr { e.side.on_packet(e.side.user, d); return }
	if len(p) > 0 && p[0] & DATA_MARK != 0 { data_in(e, d.addr, d.local, p); return }
	if len(p) < 12 { e.stats.short += 1; return }
	if p[0] != WIRE_VERSION { e.stats.bad_version += 1; return }
	switch Packet_Type(p[1]) {
	case .Hello:
		if e.cfg.role != .Server { e.stats.bad_type += 1; return }
		hello_in(e, d.addr, d.local, p)
	case .Cookie, .Welcome, .Refuse:
		if e.cfg.role != .Client { e.stats.bad_type += 1; return }
		client_in(e, d.addr, p)
	case .Punch:
		if e.side.on_packet == nil { e.stats.bad_type += 1; return }
		e.side.on_packet(e.side.user, d)
	case .Data, .Disconnect: // never in a handshake packet's type byte
		e.stats.bad_type += 1
	case:
		e.stats.bad_type += 1
	}
}

// A data packet. Before any crypto: length, the connection (by id in the long form, by source
// address in the short form), the address, the seq placed and checked against the replay window.
// Then the tag check: one, except for an Encrypted short form that fails it, which is tried at the
// lower seqs it may be (open_short), or in a rekey switch window. Only a packet that passes
// changes any state but the failure counts.
@(private)
data_in :: proc(e: ^Endpoint, from: transport.Addr, via: transport.Local, p: []u8) {
	h := p[0]
	typ := Packet_Type.Disconnect if h & HDR_DISCONNECT != 0 else .Data
	long := h & HDR_LONG != 0
	hl := LONG_HEADER if long else SHORT_HEADER
	tl := tag_len(e)
	min_body := ACK_BYTES if typ == .Data else 1
	if len(p) < hl + min_body + tl { e.stats.short += 1; return }
	ci := -1
	if long {
		id := endian.unchecked_get_u32le(p[1:])
		if e.cfg.role == .Server {
			ci = id_table_find(&e.ids, u64(id))
		} else if e.conns[0].state == .Connected && e.conns[0].id == id {
			ci = 0
		}
		if ci < 0 { e.stats.unknown_conn += 1; return }
	} else if e.cfg.role == .Server {
		ci = addr_find(e, from)
		if ci < 0 { e.stats.unknown_addr += 1; return }
	} else {
		if e.conns[0].state != .Connected { e.stats.unknown_conn += 1; return }
		ci = 0
	}
	c := &e.conns[ci]
	// A packet from another address: on the server, a long-form Encrypted packet may move the
	// connection there (if it is ahead of every seq seen and its tag verifies), and while the new
	// address is on probation one from the old address moves it back.
	moved := c.addr != from
	back := moved && c.probation && from == c.old_addr
	if moved && !back && !(long && e.cfg.role == .Server && c.state == .Connected && e.migrate_ns > 0 && e.cfg.security == .Encrypted) {
		e.stats.wrong_addr += 1
		return
	}
	top := c.sess.rx.top
	seq: u64
	if long {
		seq = seq_place(top, u64(endian.unchecked_get_u32le(p[5:])), 1 << 31 - 1, 32)
	} else if e.form == .Long {
		// The peer sends only the long form: a short one is not the peer's, and five bits cannot
		// place a Plaintext packet on a link that reorders.
		e.stats.bad_seq += 1
		return
	} else {
		seq = seq_place(top, u64(h & HDR_SEQ), SHORT_BEHIND - 1, 5)
	}
	if seq == 0 || seq >= crypto.SEQ_LIMIT { e.stats.bad_seq += 1; return }
	// An Encrypted short form may be a packet that more than SHORT_BEHIND later ones overtook: then
	// its seq is the placed one less a multiple of 32, at a hole in the replay window. Its tag
	// decides which (short_next). Every other form places exactly.
	short := !long && e.form == .Short && e.cfg.security == .Encrypted
	tag := p[len(p) - tl:]
	if !crypto.replay_check(&c.sess.rx, seq) {
		if short && short_dup(e, ci, seq, tag) { e.stats.replayed += 1; return }
		alt := short_next(&c.sess.rx, seq) if short else 0
		if alt == 0 { e.stats.replayed += 1; return }
		seq = alt
	}
	if moved && !back && seq <= top { e.stats.wrong_addr += 1; return }
	body := p[hl:len(p) - tl]
	switch e.cfg.security {
	case .Encrypted:
		if !open_short(e, ci, seq, short, p[:hl], body, tag, &seq) { return }
		e.tags[ci * crypto.REPLAY_BITS + int(seq % crypto.REPLAY_BITS)] = endian.unchecked_get_u32le(tag)
	case .Plaintext:
	}
	crypto.replay_mark(&c.sess.rx, seq)
	e.stats.rx_packets += 1
	e.stats.rx_bytes += len(p)
	c.rx_packets += 1
	c.rx_bytes += len(p)
	// A longer gap is an outage, or a block of seqs that a probe skipped: no measure of the link.
	if seq > top + 64 { c.rx_skip += seq - top - 1 }
	busy := e.now - c.last_recv_ns <= RTT_BUSY_NS
	c.last_recv_ns = e.now
	if !moved && seq > top { c.local = via } // the server's own address may change under a connection
	if (moved || c.probation) && !path_in(e, ci, from, via, typ, body) { return }
	if c.state == .Pending {
		// The client read the welcome: the connection is real. A pending peer that says goodbye
		// was never seen by the game, so it goes without an event.
		if typ == .Disconnect { conn_free(e, ci); return }
		id_table_remove(&e.hellos, hello_key(e, c.addr, c.client_id))
		e.npending -= 1
		e.nconfirmed += 1
		c.state = .Connected
		addr_insert(e, ci)
		h := handle_of(e, ci)
		ev := Event{kind = .Connected, conn = h, data = c.payload[:c.payload_len]}
		if e.cfg.tokens {
			if !token_burn(e, ci) { send_disconnect(e, ci, .Closed); conn_free(e, ci); return }
			g := &e.grants[ci]
			ev.player, ev.token = g.player, g.data[:g.data_len]
		}
		emit(e, ev)
		if conn_of(e, h) < 0 { return } // the game closed it in the callback
	} else if long && e.cfg.role == .Server && e.form == .Short {
		// The entry of its address, if no connection has it: it just moved there, or another took the
		// entry and left.
		if id_table_find(&e.addrs, addr_key(e, c.addr)) < 0 { addr_insert(e, ci) }
	}
	if typ == .Disconnect {
		h := handle_of(e, ci)
		conn_free(e, ci)
		emit(e, {kind = .Disconnected, conn = h})
		return
	}
	chan_receive(e, ci, seq, body, busy)
}

// A verified packet from an address on probation, or from another than the connection's: confirms
// the address, moves the connection, or closes it (false).
@(private)
path_in :: proc(e: ^Endpoint, ci: int, from: transport.Addr, via: transport.Local, typ: Packet_Type, body: []u8) -> bool {
	c := &e.conns[ci]
	acked := false
	if c.probe_lo != 0 && typ == .Data {
		guessed: bool
		acked, guessed = probe_acked(c, body)
		if guessed { probe_close(e, ci); return false }
	}
	if from != c.addr {
		addr_move(e, ci, from, via)
	} else if acked {
		addr_remove(e, ci, c.old_addr)
		c.probation, c.probe_lo = false, 0
		addr_insert(e, ci) // from whoever held it: the address is this client's now
	}
	c.probe_due = c.probation
	return true
}

// Moves connection ci to address to after a packet from it, to our address via, verified: back home,
// or on probation.
@(private)
addr_move :: proc(e: ^Endpoint, ci: int, to: transport.Addr, via: transport.Local) {
	c := &e.conns[ci]
	c.probe_lo, c.probe_gap = 0, PROBE_FIRST_NS
	if c.probation && to == c.old_addr {
		addr_remove(e, ci, c.addr)
		c.addr, c.local, c.probation = to, via, false
		e.stats.migrations_reverted += 1
		return
	}
	if c.probation {
		addr_remove(e, ci, c.addr) // the unconfirmed address; old_addr stays the fallback
	} else {
		c.old_addr, c.old_local = c.addr, c.local
	}
	c.addr, c.local, c.probation = to, via, true
	e.stats.migrations += 1
}

// Whether the ack block of a packet names the last probe, and whether it names a seq that probe
// skipped, which was never sent.
@(private)
probe_acked :: proc "contextless" (c: ^Conn, body: []u8) -> (acked, guessed: bool) {
	top := endian.unchecked_get_u64le(body)
	mask := endian.unchecked_get_u64le(body[8:])
	for i in 0 ..= u64(64) {
		if i > 0 && mask & (u64(1) << (i - 1)) == 0 { continue }
		seq := top - i
		if seq - c.probe_lo >= PROBE_SKIP { continue } // wraps: below the block, to a huge number
		if seq == c.probe_seq { acked = true } else { guessed = true }
	}
	return
}

// Probes connection ci's new address when it is time.
@(private)
probe_tick :: proc(e: ^Endpoint, ci: int) {
	c := &e.conns[ci]
	if !c.probe_due || e.now - c.probe_ns < c.probe_gap { return }
	pkt_end(e) // what is open goes to the old address
	r: [1]u8
	crypto.random_bytes(r[:])
	last := c.sess.tx_seq
	c.sess.tx_seq += u64(r[0])
	gen := c.gen
	if !pkt_begin(e, ci, .Data) {
		if c.gen == gen { c.sess.tx_seq = last } // no send slot: at the next poll
		return
	}
	c.probe_lo, c.probe_seq = last + 1, e.op.seq
	c.sess.tx_seq = last + PROBE_SKIP
	c.cs.out_skip = c.sess.tx_seq
	c.tx_skip += PROBE_SKIP - 1
	c.probe_due, c.probe_ns = false, e.now
	c.probe_gap *= 2
	e.op.probe = true
	pkt_end(e)
	e.stats.probes += 1
}

// Closes connection ci: its client acked a seq that was never sent.
@(private)
probe_close :: proc(e: ^Endpoint, ci: int) {
	c := &e.conns[ci]
	transport.logf(e.t.log, .Error, "wire: connection %d closed: it acked a packet that was never sent, to have its traffic sent to an address it may not own", c.id)
	e.stats.probe_guessed += 1
	h := handle_of(e, ci)
	send_disconnect(e, ci, .Closed)
	conn_free(e, ci)
	emit(e, {kind = .Disconnected, conn = h})
}

// One failed try of a packet: charged to each key it was tried under (each try is a forgery
// attempt on that key, so a short-form packet tried at several seqs is charged once per seq). A
// key at its cipher's limit closes the connection (false); the current key at rekey_at asks for
// a rekey.
@(private)
key_failed :: proc(e: ^Endpoint, ci: int, cur, next: bool) -> bool {
	c := &e.conns[ci]
	limit := crypto.session_fail_limit(&c.sess)
	if cur { c.auth_fails += 1 }
	if next { c.rk.fails_next += 1 }
	if c.auth_fails >= limit || c.rk.fails_next >= limit { integrity_close(e, ci); return false }
	if c.rk.state == .None && c.auth_fails >= rekey_at(&c.sess) { rekey_ask(e, ci) }
	return true
}

// Opens a data packet first at seq, then, for a short form (short), at each lower seq
// short_next gives, nearest first, until one opens: at most SHORT_TRIES tries, each under the
// keys open_try allows. On success *opened is the seq it opened at. A packet no try opened
// counts once in auth_failed (none if it was never tried). Tag 16 zeroes body on a failed try,
// so the ciphertext is kept in e.scratch, but only when a second try exists, which tag 16 must
// look up before the first try. Tag 8 leaves body whole and looks it up only after the first try
// fails: a packet in order costs one check, no replay-window walk and no copy.
@(private)
open_short :: proc(e: ^Endpoint, ci: int, seq: u64, short: bool, aad, body, tag: []u8, opened: ^u64) -> bool {
	c := &e.conns[ci]
	at := seq
	early := short && len(tag) != crypto.SHORT_TAG_BYTES
	next_at := short_next(&c.sess.rx, at) if early else 0
	keep := next_at != 0
	if keep { copy(e.scratch, body) }
	tried := false
	for i in 0 ..< SHORT_TRIES {
		if i > 0 {
			if i == 1 && short && !early { next_at = short_next(&c.sess.rx, seq) }
			if next_at == 0 { break }
			at = next_at
			next_at = short_next(&c.sess.rx, at)
			e.stats.short_retries += 1
			if keep { copy(body, e.scratch[:len(body)]) }
		}
		ok, cur, next := open_try(e, ci, at, aad, body, tag)
		if ok { opened^ = at; return true }
		if !cur && !next { continue }
		tried = true
		if !key_failed(e, ci, cur, next) { return false }
		if !short { break }
		// A fresh placed seq that failed may be a duplicate of a packet taken lower down.
		if i == 0 && at == seq && short_dup(e, ci, seq, tag) { e.stats.replayed += 1; return false }
	}
	if tried { e.stats.auth_failed += 1 }
	return false
}

// The nearest seq below seq with the same five low bits that may still arrive: seq - 32k for
// the least k >= 1 that is a hole in the replay window, or 0 if none is (at most SHORT_TRIES - 1
// steps: the window holds no more slots of one residue).
@(private)
short_next :: proc "contextless" (r: ^crypto.Replay, seq: u64) -> u64 {
	s := seq
	for _ in 1 ..< SHORT_TRIES {
		if s <= SHORT_SPAN { return 0 }
		s -= SHORT_SPAN
		if s < r.top && r.top - s >= crypto.REPLAY_BITS { return 0 }
		if crypto.replay_check(r, s) { return s }
	}
	return 0
}

// Whether a short-form packet placed at seq is a duplicate of one already taken: seq or a lower
// seq of its residue in the replay window was taken with the same first 4 tag bytes. A match only
// ever drops a packet, so a forged one costs nothing; a late packet that matches by chance (about
// 2^-27) is lost. At most SHORT_TRIES compares, no tag check.
@(private)
short_dup :: proc(e: ^Endpoint, ci: int, seq: u64, tag: []u8) -> bool {
	r := &e.conns[ci].sess.rx
	tags := e.tags[ci * crypto.REPLAY_BITS:][:crypto.REPLAY_BITS]
	want := endian.unchecked_get_u32le(tag)
	s := seq
	for _ in 0 ..< SHORT_TRIES {
		if s == 0 || (s < r.top && r.top - s >= crypto.REPLAY_BITS) { return false }
		if s <= r.top && !crypto.replay_check(r, s) && tags[s % crypto.REPLAY_BITS] == want { return true }
		if s <= SHORT_SPAN { return false }
		s -= SHORT_SPAN
	}
	return false
}

// Failed tags under one key before the receiver asks for the next: half the limit.
@(private)
rekey_at :: #force_inline proc "contextless" (s: ^crypto.Session) -> u64 {
	when WIRE_REKEY_AT != 0 { return WIRE_REKEY_AT }
	return crypto.session_fail_limit(s) / 2
}

// Opens a switch window on connection ci (receiver): derive the next receive key and send the
// request from the next poll. At most once per REKEY_MIN_NS, and REKEY_MIN_NS after the last
// switch's next key first verified: that was after the sender moved, so the sender's own limit
// (rekey_answer) never refuses a request this sends.
@(private)
rekey_ask :: proc(e: ^Endpoint, ci: int) {
	c := &e.conns[ci]
	if c.state != .Connected { return }
	if c.rk.windows > 0 && (e.now - c.rk.window_ns < REKEY_MIN_NS || e.now - c.rk.live_ns < REKEY_MIN_NS) { return }
	crypto.session_rekey_rx_begin(&c.sess)
	c.rk.state, c.rk.lo, c.rk.hi = .Asked, c.sess.rx.top, max(u64)
	c.rk.window_ns, c.rk.ask_ns = e.now, e.now
	c.rk.windows += 1
}

// One try of a data packet at seq: under the current key, or under the keys a switch window
// allows (see the top comment). It returns whether the packet opened and, if not, the keys it
// failed under, for the caller to charge (key_failed); a packet below the switch seq after the
// old key went is not tried (rekey_stale). A packet that opens under the next key is charged
// nothing for failing the current one.
@(private)
open_try :: proc(e: ^Endpoint, ci: int, seq: u64, aad, body, tag: []u8) -> (ok, cur, next: bool) {
	c := &e.conns[ci]
	rk := &c.rk
	if rk.state == .None {
		e.stats.tag_checks += 1
		if crypto.session_open(&c.sess, seq, aad, body, tag, body) { return true, false, false }
		return false, true, false
	}
	if rk.state == .Settling {
		if seq < rk.hi { e.stats.rekey_stale += 1; return false, false, false }
		e.stats.tag_checks += 1
		if crypto.session_open(&c.sess, seq, aad, body, tag, body) { return true, false, false }
		return false, true, false
	}
	cur, next = seq < rk.hi, seq > rk.lo
	if cur && next {
		// Tag 16's AEADs zero the destination when a tag fails: keep the ciphertext for the
		// second try.
		e.stats.rekey_trials += 1
		copy(e.scratch, body)
	}
	if cur {
		e.stats.tag_checks += 1
		if crypto.session_open(&c.sess, seq, aad, body, tag, body) {
			rk.lo = max(rk.lo, seq)
			return true, false, false
		}
		if next { copy(body, e.scratch[:len(body)]) }
	}
	if next {
		e.stats.tag_checks += 1
		if crypto.session_open_next(&c.sess, seq, aad, body, tag, body) {
			if rk.state == .Asked { rk.state, rk.live_ns = .Live, e.now }
			rk.hi = min(rk.hi, seq)
			return true, false, false
		}
	}
	return false, cur, next
}

// The receiver's timers, from poll while a switch is on: resend the request, time the window
// out, drop the old key, leave Settling.
@(private)
rekey_tick :: proc(e: ^Endpoint, ci: int) {
	c := &e.conns[ci]
	rk := &c.rk
	switch rk.state {
	case .None:
	case .Asked:
		if e.now - rk.window_ns >= max(4 * c.cs.srtt_ns, REKEY_WAIT_NS) {
			transport.logf(e.t.log, .Warning, "wire: connection %x asked for a rekey after %d failed tags and saw no packet under the next key; it keeps the current one", c.id, c.auth_fails)
			crypto.session_rekey_rx_drop(&c.sess)
			rk.state = .None
			e.stats.rekey_timeouts += 1
			return
		}
		if e.now >= rk.ask_ns {
			req: [CONTROL_BYTES]u8
			req[0] = CONTROL_REKEY
			endian.unchecked_put_u32le(req[1:], c.sess.rx_epoch)
			gen := c.gen
			if pkt_frame(e, ci, CONTROL_CHANNEL, 0, req[:], 0, 1, false) != .Ok || c.gen != gen { return }
			rk.ask_ns = e.now + c.cs.srtt_ns * 5 / 4 + 10_000_000
			e.stats.rekey_requests += 1
		}
	case .Live:
		if e.now - rk.live_ns >= REKEY_STRAGGLE_NS || c.sess.rx.top - rk.hi >= crypto.REPLAY_BITS {
			crypto.session_rekey_rx_commit(&c.sess)
			c.auth_fails, rk.fails_next = rk.fails_next, 0
			rk.state, rk.settle_ns = .Settling, e.now
			e.stats.rekeys += 1
		}
	case .Settling:
		// A packet older than this is late anyway; one still below hi fails as junk would.
		if c.sess.rx.top - rk.hi >= crypto.REPLAY_BITS || e.now - rk.settle_ns >= REKEY_STRAGGLE_NS { rk.state = .None }
	}
}

// The sender's answer to a rekey request for epoch (checked by chan_receive: the current send
// epoch, or the one before). The current one moves the send key on unless it moved within
// REKEY_MIN_NS; either way a packet goes out at the next poll, so the receiver sees the key it
// now needs.
@(private)
rekey_answer :: proc(e: ^Endpoint, ci: int, epoch: u32) {
	c := &e.conns[ci]
	if e.cfg.security != .Encrypted { return }
	if epoch != c.sess.tx_epoch { e.stats.rekey_dup += 1; c.cs.ack_due = true; return }
	if c.rk.moved > 0 && e.now - c.rk.tx_ns < REKEY_MIN_NS { e.stats.rekey_refused += 1; return }
	crypto.session_rekey_tx(&c.sess)
	c.rk.tx_ns = e.now
	c.rk.moved += 1
	c.cs.ack_due = true
	e.stats.rekeys_tx += 1
}

// Closes connection ci at its cipher's failed-tag limit: past it a forged 8-byte tag is no longer
// improbable.
@(private)
integrity_close :: proc(e: ^Endpoint, ci: int) {
	c := &e.conns[ci]
	transport.logf(e.t.log, .Error, "wire: connection %d closed after %d failed tag checks (the limit for %s with %d-byte tags)", c.id, c.auth_fails, crypto.cipher_name(c.sess.cipher), crypto.session_tag_bytes(&c.sess))
	e.stats.integrity_closed += 1
	h := handle_of(e, ci)
	send_disconnect(e, ci, .Integrity_Limit)
	conn_free(e, ci)
	emit(e, {kind = .Disconnected, conn = h})
}

// Server side of the handshake.
@(private)
hello_in :: proc(e: ^Endpoint, from: transport.Addr, via: transport.Local, p: []u8) {
	if len(p) < HELLO_BYTES { e.stats.unpadded_hello += 1; return }
	mode := p[2]
	client_id := endian.unchecked_get_u64le(p[4:])
	cookie := p[12:28]
	body_len := int(endian.unchecked_get_u16le(p[28:]))
	body_at := HELLO_HEADER + (token.SEALED_BYTES if p[30] & SHAPE_TOKEN != 0 else 0)
	if body_at + body_len > len(p) || client_id == 0 { e.stats.short += 1; return }
	body := p[body_at:][:body_len]
	slot := ip_bucket(e, from)
	if !bucket_take(&e.buckets[slot], e.cfg.hello_rate, e.cfg.hello_burst, e.now) {
		// Anyone can empty the bucket of an IP it spoofs, so the client gets to prove its address.
		if !cookie_valid(e, from, client_id, cookie) { cookie_ask(e, from, via, client_id, cookie); return }
		if !bucket_take(&e.proven_buckets[slot], e.cfg.hello_rate, e.cfg.hello_burst, e.now) {
			e.stats.hello_limited += 1
			return
		}
	}
	key := hello_key(e, from, client_id)
	if ci := id_table_find(&e.hellos, key); ci >= 0 {
		c := &e.conns[ci]
		if c.state == .Pending && c.addr == from && c.client_id == client_id { raw_send(e, from, via, c.welcome[:c.welcome_len]) }
		return
	}
	if mode != u8(e.cfg.security) {
		e.stats.refused_mode += 1
		if !e.mode_logged {
			e.mode_logged = true
			transport.logf(e.t.log, .Error, "wire: refused a client whose security mode (%d) is not this server's (%v); further ones are only counted", mode, e.cfg.security)
		}
		send_refuse(e, from, via, client_id, .Mode_Mismatch)
		return
	}
	offer := crypto.Cipher(p[3])
	switch e.cfg.security {
	case .Encrypted:
		if offer != .ChaCha && offer != .AES { e.stats.bad_cipher += 1; return }
	case .Plaintext:
		if p[3] != 0 { e.stats.bad_cipher += 1; return }
	}
	if build := endian.unchecked_get_u64le(p[32:]); build != e.cfg.build_hash {
		e.stats.refused_build += 1
		if !e.build_logged {
			e.build_logged = true
			transport.logf(e.t.log, .Error, "wire: refused a client built with hash %16x; this server's is %16x; further ones are only counted", build, e.cfg.build_hash)
		}
		send_refuse(e, from, via, client_id, .Build_Mismatch)
		return
	}
	if e.cfg.tokens && p[30] & SHAPE_TOKEN == 0 {
		e.stats.token_missing += 1
		if token_first(e, .Token_Missing) { transport.logf(e.t.log, .Error, "wire: refused a client without a connect token; further ones are only counted") }
		send_refuse(e, from, via, client_id, .Token_Missing)
		return
	}
	if shape := shape_byte(e); p[30] != shape || p[31] != 0 {
		e.stats.refused_config += 1
		if !e.config_logged {
			e.config_logged = true
			transport.logf(e.t.log, .Error, "wire: refused a client whose tag and header (%s) are not this server's (%s); further ones are only counted", shape_name(p[30]), shape_name(shape))
		}
		send_refuse(e, from, via, client_id, .Config_Mismatch)
		return
	}
	if e.cfg.security == .Encrypted && offer not_in e.takes {
		e.stats.refused_cipher += 1
		// An Auto server without AES-NI refusing AES-256-GCM is normal (Auto clients retry), so
		// only a pinned server's refusal is logged.
		if e.cfg.cipher != .Auto && !e.cipher_logged {
			e.cipher_logged = true
			transport.logf(e.t.log, .Error, "wire: refused a client offering %s; this server takes only %s; further ones are only counted", crypto.cipher_name(offer), crypto.cipher_name(e.offer))
		}
		send_refuse(e, from, via, client_id, .Cipher_Mismatch)
		return
	}
	if e.nconfirmed == len(e.conns) {
		e.stats.conns_full += 1
		send_refuse(e, from, via, client_id, .Full)
		return
	}
	grant: Grant
	defer if e.cfg.tokens { mem.zero_explicit(&grant.secret, size_of(grant.secret)) }
	if e.cfg.tokens {
		if why := token_check(e, p[HELLO_HEADER:][:token.SEALED_BYTES], &grant); why != .None {
			send_refuse(e, from, via, client_id, why)
			return
		}
	}
	bucket_fill(&e.global, e.cfg.global_rate, e.cfg.global_burst, e.now)
	loaded := e.global.tokens < f64(e.cfg.global_burst) / 2 || e.npending * 2 >= len(e.conns) - e.nconfirmed
	if loaded && !cookie_valid(e, from, client_id, cookie) { cookie_ask(e, from, via, client_id, cookie); return }
	if !bucket_take(&e.global, e.cfg.global_rate, e.cfg.global_burst, e.now) { e.stats.global_limited += 1; return }
	ci, oldest := -1, -1
	for c, i in e.conns {
		if c.state == .Free { ci = i; break }
		if c.state == .Pending && (oldest < 0 || c.start_ns < e.conns[oldest].start_ns) { oldest = i }
	}
	assert(ci >= 0 || (oldest >= 0 && loaded), "wire: a slot was taken from a pending client for a hello without a cookie")
	// Message 1 is read into a local state first, so a hello that fails evicts nobody.
	hs: crypto.Handshake
	payload := body
	switch e.cfg.security {
	case .Encrypted:
		ok: bool
		e.prologue[PROLOGUE_CIPHER] = u8(offer)
		payload, ok = crypto.handshake_server_read(&hs, offer, &e.cfg.keypair, e.prologue[:e.prolen], body, e.scratch, &grant.secret if e.cfg.tokens else nil)
		if !ok { e.stats.handshake_failed += 1; return }
	case .Plaintext:
	}
	if ci < 0 {
		send_disconnect(e, oldest, .Closed)
		conn_free(e, oldest)
		e.stats.pending_evicted += 1
		ci = oldest
	}
	c := &e.conns[ci]
	c.hs = hs
	mem.zero_explicit(&hs, size_of(hs))
	id: u32
	for tries := 0; ; tries += 1 {
		b: [4]u8
		crypto.random_bytes(b[:])
		id = endian.unchecked_get_u32le(b[:])
		if id != 0 && id_table_find(&e.ids, u64(id)) < 0 { break }
		e.stats.conn_id_rerolls += 1
		if tries == CONN_ID_TRIES {
			crypto.handshake_reset(&c.hs)
			transport.logf(e.t.log, .Error, "wire: no free connection id after %d tries; the entropy source looks broken", CONN_ID_TRIES)
			return
		}
	}
	w := c.welcome[:]
	w[0], w[1], w[2], w[3] = WIRE_VERSION, u8(Packet_Type.Welcome), u8(e.cfg.security), p[3]
	endian.unchecked_put_u64le(w[4:], client_id)
	idb: [8]u8
	endian.unchecked_put_u64le(idb[:], u64(id))
	switch e.cfg.security {
	case .Encrypted:
		m, ok := crypto.handshake_server_finish(&c.hs, idb[:], w[WELCOME_HEADER:], &c.sess)
		if !ok { e.stats.handshake_failed += 1; return }
		crypto.session_set_tag(&c.sess, offer, e.tag)
		c.welcome_len = WELCOME_HEADER + len(m)
	case .Plaintext:
		copy(w[WELCOME_HEADER:], idb[:])
		c.welcome_len = WELCOME_HEADER + 8
		crypto.replay_init(&c.sess.rx)
		c.sess.ready = true
	}
	c.state, c.id, c.client_id, c.addr, c.local = .Pending, id, client_id, from, via
	c.cipher = offer
	c.start_ns, c.last_recv_ns, c.last_send_ns = e.now, e.now, e.now
	c.payload_len = copy(c.payload[:], payload)
	if e.cfg.tokens {
		e.grants[ci] = grant
		e.grants[ci].secret = {}
	}
	e.npending += 1
	id_table_insert(&e.ids, u64(id), ci)
	id_table_insert(&e.hellos, key, ci)
	raw_send(e, from, via, c.welcome[:c.welcome_len])
}

// Client side of the handshake: cookie, welcome, refuse.
@(private)
client_in :: proc(e: ^Endpoint, from: transport.Addr, p: []u8) {
	c := &e.conns[0]
	if c.state != .Connecting || c.addr != from { e.stats.unknown_conn += 1; return }
	if endian.unchecked_get_u64le(p[4:]) != c.client_id { e.stats.unknown_conn += 1; return }
	switch Packet_Type(p[1]) {
	case .Cookie:
		if len(p) < COOKIE_PACKET { e.stats.short += 1; return }
		copy(e.hello[12:28], p[12:28])
		raw_send(e, c.addr, {}, e.hello)
	case .Refuse:
		why := Refuse_Reason(p[3])
		#partial switch why {
		case .Cipher_Mismatch:
			// Unauthenticated: a forgery can at most move an .Auto client to the other cipher, once.
			named := crypto.Cipher(p[20]) if len(p) >= REFUSE_PACKET else .Auto
			if e.cfg.security != .Encrypted || (named != .ChaCha && named != .AES) || named == c.cipher {
				e.stats.refuse_ignored += 1
				return
			}
			e.stats.refused_cipher += 1
			if e.cfg.cipher == .Auto && !c.retried {
				transport.logf(e.t.log, .Info, "wire: the server does not take %s; retrying once with %s", crypto.cipher_name(c.cipher), crypto.cipher_name(named))
				c.retried = true
				c.cipher = named
				if !hello_build(e) {
					transport.logf(e.t.log, .Error, "wire: rebuilding the hello for %s failed", crypto.cipher_name(named))
					conn_free(e, 0)
					emit(e, {kind = .Connect_Failed})
					return
				}
				c.next_ns, c.gap_ns = e.now, HANDSHAKE_FIRST_NS // the next poll sends it
				return
			}
			transport.logf(e.t.log, .Error, "wire: the server takes only %s; this client offered %s%s", crypto.cipher_name(named), crypto.cipher_name(c.cipher), " and already retried once" if c.retried else " and is pinned to it")
		case .Mode_Mismatch:
			transport.logf(e.t.log, .Error, "wire: the server refused this client's security mode (%v)", e.cfg.security)
		case .Build_Mismatch:
			server := endian.unchecked_get_u64le(p[12:]) if len(p) >= REFUSE_PACKET else 0
			transport.logf(e.t.log, .Error, "wire: the server refused this client's build hash %16x; the server's is %16x", e.cfg.build_hash, server)
		case .Config_Mismatch:
			server := p[20] if len(p) >= REFUSE_PACKET else 0
			transport.logf(e.t.log, .Error, "wire: the server refused this client's tag and header (%s); the server's are %s", shape_name(shape_byte(e)), shape_name(server))
		case:
			token_refused_log(e, why)
		}
		conn_free(e, 0)
		emit(e, {kind = .Refused, refuse = why})
	case .Welcome:
		if p[2] != u8(e.cfg.security) {
			transport.logf(e.t.log, .Error, "wire: the server answered in another security mode (%d, this client is %v)", p[2], e.cfg.security)
			conn_free(e, 0)
			emit(e, {kind = .Refused, refuse = .Mode_Mismatch})
			return
		}
		// Checked before the handshake is touched: a server echoes the cipher it took, which is the
		// offer, so anything else is forged and dropped.
		want := u8(c.cipher) if e.cfg.security == .Encrypted else 0
		if p[3] != want { e.stats.bad_cipher += 1; return }
		idb: []u8
		switch e.cfg.security {
		case .Encrypted:
			ok: bool
			idb, ok = crypto.handshake_client_finish(&c.hs, p[WELCOME_HEADER:], e.scratch, &c.sess)
			if !ok || len(idb) != 8 { e.stats.handshake_failed += 1; return }
			crypto.session_set_tag(&c.sess, c.cipher, e.tag)
		case .Plaintext:
			if len(p) < WELCOME_HEADER + 8 { e.stats.short += 1; return }
			idb = p[WELCOME_HEADER:][:8]
			crypto.replay_init(&c.sess.rx)
			c.sess.ready = true
		}
		id := endian.unchecked_get_u64le(idb)
		if id == 0 || id >= 1 << 32 {
			e.stats.bad_welcome += 1
			transport.logf(e.t.log, .Error, "wire: the server's welcome names connection id %x, which is not a nonzero u32", id)
			conn_free(e, 0)
			emit(e, {kind = .Connect_Failed})
			return
		}
		if e.has_ticket { ticket_drop(e) }
		c.id = u32(id)
		c.state = .Connected
		c.last_recv_ns, c.last_send_ns = e.now, e.now
		// An empty data packet at once confirms the connection to the server, which holds it
		// pending until then.
		if pkt_begin(e, 0, .Data) { pkt_end(e) }
		emit(e, {kind = .Connected, conn = handle_of(e, 0)})
	case .Hello, .Data, .Disconnect, .Punch: // packet_in hands over none of these
	}
}

@(private)
send_refuse :: proc(e: ^Endpoint, to: transport.Addr, via: transport.Local, client_id: u64, why: Refuse_Reason) {
	b: [REFUSE_PACKET]u8
	b[0], b[1], b[2], b[3] = WIRE_VERSION, u8(Packet_Type.Refuse), u8(e.cfg.security), u8(why)
	endian.unchecked_put_u64le(b[4:], client_id)
	endian.unchecked_put_u64le(b[12:], e.cfg.build_hash)
	if why == .Cipher_Mismatch { b[20] = u8(e.offer) }
	if why == .Config_Mismatch { b[20] = shape_byte(e) }
	raw_send(e, to, via, b[:])
}

// A shape byte for a log line.
@(private)
shape_name :: proc(b: u8) -> string {
	switch b {
	case 0: return "16-byte tags or none, short header"
	case 1: return "8-byte tags, short header"
	case 2: return "16-byte tags or none, long header"
	case 3: return "8-byte tags, long header"
	case 4: return "16-byte tags or none, short header, connect token"
	case 5: return "8-byte tags, short header, connect token"
	case 6: return "16-byte tags or none, long header, connect token"
	case 7: return "8-byte tags, long header, connect token"
	}
	return "unknown"
}

@(private)
cookie_mac :: proc(e: ^Endpoint, a: transport.Addr, client_id: u64, epoch: u32) -> u64 {
	buf: [31]u8
	ip := a.ip
	copy(buf[:16], ip[:])
	endian.unchecked_put_u16le(buf[16:], a.port)
	buf[18] = u8(a.v6)
	endian.unchecked_put_u64le(buf[19:], client_id)
	endian.unchecked_put_u32le(buf[27:], epoch)
	return siphash.sum_bytes_2_4(buf[:], e.cookie_key[:])
}

@(private)
send_cookie :: proc(e: ^Endpoint, to: transport.Addr, via: transport.Local, client_id: u64) {
	b: [COOKIE_PACKET]u8
	b[0], b[1], b[2] = WIRE_VERSION, u8(Packet_Type.Cookie), u8(e.cfg.security)
	endian.unchecked_put_u64le(b[4:], client_id)
	epoch := u32(e.now / COOKIE_EPOCH_NS)
	endian.unchecked_put_u32le(b[12:], epoch)
	endian.unchecked_put_u64le(b[16:], cookie_mac(e, to, client_id, epoch))
	raw_send(e, to, via, b[:])
	e.stats.cookies_sent += 1
}

// Answers a hello that carries no valid cookie with one. `cookie` is what it carried.
@(private)
cookie_ask :: proc(e: ^Endpoint, to: transport.Addr, via: transport.Local, client_id: u64, cookie: []u8) {
	if endian.unchecked_get_u64le(cookie[4:]) != 0 { e.stats.cookie_bad += 1 }
	send_cookie(e, to, via, client_id)
}

@(private)
cookie_valid :: proc(e: ^Endpoint, a: transport.Addr, client_id: u64, cookie: []u8) -> bool {
	epoch := endian.unchecked_get_u32le(cookie)
	now := u32(e.now / COOKIE_EPOCH_NS)
	if epoch != now && epoch + 1 != now { return false }
	return endian.unchecked_get_u64le(cookie[4:]) == cookie_mac(e, a, client_id, epoch)
}

@(private)
ip_bucket :: proc(e: ^Endpoint, a: transport.Addr) -> int {
	ip := a.ip
	return int(siphash.sum_bytes_2_4(ip[:], e.bucket_key[:]) & (HELLO_BUCKETS - 1))
}

@(private)
bucket_fill :: proc "contextless" (b: ^Bucket, rate, burst: int, now: i64) {
	dt := now - b.last_ns
	if dt > 0 {
		b.tokens = min(f64(burst), b.tokens + f64(dt) * f64(rate) / 1e9)
		b.last_ns = now
	}
}

@(private)
bucket_take :: proc "contextless" (b: ^Bucket, rate, burst: int, now: i64) -> bool {
	bucket_fill(b, rate, burst, now)
	if b.tokens < 1 { return false }
	b.tokens -= 1
	return true
}

// Packet building ------------------------------------------------------------------------------

@(private)
tx_slot :: proc(e: ^Endpoint) -> ^transport.Datagram {
	if e.txn == len(e.txb) {
		tx_flush(e)
		e.txb = transport.tx_begin(&e.t, max(int))
		if len(e.txb) == 0 { e.stats.tx_full += 1; return nil }
	}
	d := &e.txb[e.txn]
	e.txn += 1
	return d
}

@(private)
tx_flush :: proc(e: ^Endpoint) {
	pkt_end(e)
	if e.txn > 0 { transport.send_batch(&e.t, e.txn, e.now) }
	e.txb, e.txn = nil, 0
}

@(private)
raw_send :: proc(e: ^Endpoint, to: transport.Addr, via: transport.Local, b: []u8) {
	d := tx_slot(e)
	if d == nil { return }
	copy(d.buf, b)
	d.len, d.addr, d.local = len(b), to, via
}

// Starts a packet to connection ci, or keeps the open one when it is already a data packet to ci.
@(private)
pkt_begin :: proc(e: ^Endpoint, ci: int, typ: Packet_Type) -> bool {
	if e.op.d != nil {
		if e.op.ci == ci && typ == .Data && e.op.typ == .Data { return true }
		pkt_end(e)
	}
	c := &e.conns[ci]
	seq, ok := crypto.session_next_seq(&c.sess)
	if !ok {
		transport.logf(e.t.log, .Error, "wire: connection %x sent %d packets, the end of its seq space; closing it", c.id, crypto.SEQ_LIMIT)
		h := handle_of(e, ci)
		conn_free(e, ci)
		emit(e, {kind = .Disconnected, conn = h})
		return false
	}
	d := tx_slot(e)
	if d == nil { c.sess.tx_seq -= 1; return false }
	b := d.buf
	b[0] = DATA_MARK | u8(seq & HDR_SEQ)
	if typ == .Disconnect { b[0] |= HDR_DISCONNECT }
	n := SHORT_HEADER
	if send_long(e, c, seq) {
		b[0] |= HDR_LONG
		endian.unchecked_put_u32le(b[1:], c.id)
		endian.unchecked_put_u32le(b[5:], u32(seq))
		n = LONG_HEADER
		c.last_long_ns = e.now
	}
	hdr := n
	if typ == .Data {
		n += ACK_BYTES // written by pkt_end, so a packet acks what came in while it was open
	}
	e.op = {d = d, ci = ci, len = n, seq = seq, typ = typ, hdr = hdr}
	return true
}

// The sender rule. The peer places a short-form seq in (top - behind, top + SHORT_AHEAD], and
// its top is at least peer_top (it acked from its top), so a short form is exact while
// seq - peer_top <= SHORT_AHEAD. Otherwise, before the first ack, and on the client's migration
// timers (a NAT may have moved it, and only the long form names the connection), the long form.
@(private)
send_long :: proc "contextless" (e: ^Endpoint, c: ^Conn, seq: u64) -> bool {
	if e.form == .Long || c.cs.peer_top == 0 || seq - c.cs.peer_top > SHORT_AHEAD { return true }
	if e.cfg.role != .Client { return false }
	if e.migrate_ns <= 0 { return false }
	if e.now - c.last_long_ns >= e.migrate_ns { return true }
	return e.now - c.last_recv_ns >= MIGRATE_SILENT_NS
}

// The one seq s with s = r (mod 2^bits) in (top - behind, top - behind + 2^bits]. Wraps below
// zero to a value at or past SEQ_LIMIT, which the caller drops.
// wraps: as said above, and r - lo is taken modulo 2^bits
@(private)
seq_place :: #force_inline proc "contextless" (top, r, behind: u64, bits: uint) -> u64 {
	lo := top - behind
	return lo + ((r - lo) & (u64(1) << bits - 1))
}

@(private)
pkt_room :: #force_inline proc "contextless" (e: ^Endpoint) -> int {
	return len(e.op.d.buf) - tag_len(e) - e.op.len
}

// Seals the open packet in its datagram.
@(private)
pkt_end :: proc(e: ^Endpoint) {
	op := &e.op
	if op.d == nil { return }
	c := &e.conns[op.ci]
	if op.nrefs > 0 {
		s := &c.cs.sent[op.seq & u64(len(c.cs.sent) - 1)]
		s.seq, s.sent_ns, s.nrefs = op.seq, e.now, u8(op.nrefs)
		copy(s.refs[:], op.refs[:op.nrefs])
	}
	c.cs.sent_at[op.seq % len(c.cs.sent_at)] = sent_time(e.now)
	b := op.d.buf
	if op.typ == .Data {
		endian.unchecked_put_u64le(b[op.hdr:], c.cs.rx_top)
		endian.unchecked_put_u64le(b[op.hdr + 8:], c.cs.rx_mask)
	}
	switch e.cfg.security {
	case .Encrypted:
		tl := crypto.session_tag_bytes(&c.sess)
		body := b[op.hdr:op.len]
		crypto.session_seal(&c.sess, op.seq, b[:op.hdr], body, body, b[op.len:][:tl])
		op.len += tl
	case .Plaintext:
	}
	op.d.len, op.d.addr, op.d.local = op.len, c.addr, c.local
	if !op.probe {
		if c.probation { op.d.addr, op.d.local = c.old_addr, c.old_local }
		c.last_send_ns = e.now
		c.cs.ack_due = false
	}
	e.stats.tx_packets += 1
	e.stats.tx_bytes += op.len
	c.tx_bytes += op.len
	op^ = {ci = -1}
}

// Writes one frame to connection ci, starting a new packet when the open one is full. rel marks
// a reliable fragment, recorded in the sent packet table.
@(private)
pkt_frame :: proc(e: ^Endpoint, ci: int, chan: u8, id: u16, data: []u8, frag, count: int, rel: bool) -> Send_Result {
	hdr := FRAME_FRAG_HEADER if count > 1 else FRAME_HEADER
	gen := e.conns[ci].gen
	if !pkt_begin(e, ci, .Data) { return .Tx_Full if e.conns[ci].gen == gen else .Not_Connected }
	if pkt_room(e) < hdr + len(data) || (rel && e.op.nrefs == MAX_REFS) {
		pkt_end(e)
		if !pkt_begin(e, ci, .Data) { return .Tx_Full if e.conns[ci].gen == gen else .Not_Connected }
	}
	if rel && e.op.nrefs == 0 && !sent_usable(&e.conns[ci].cs, e.op.seq) { return .Table_Full }
	b := e.op.d.buf[e.op.len:]
	n := put_frame_header(b, chan, id, len(data), frag, count)
	copy(b[n:], data)
	e.op.len += n + len(data)
	if rel {
		e.op.refs[e.op.nrefs] = {chan, u8(frag), id}
		e.op.nrefs += 1
	}
	return .Ok
}

// Id table: open addressing, linear probing, u64 keys (0 is empty) to conn index. -------------

@(private)
Id_Table :: struct {
	keys: []u64,
	vals: []i32,
}

@(private)
id_table_init :: proc(t: ^Id_Table, n: int, allocator: mem.Allocator) -> bool {
	size := 16
	for size < 2 * n { size *= 2 }
	err1, err2: mem.Allocator_Error
	t.keys, err1 = make([]u64, size, allocator)
	t.vals, err2 = make([]i32, size, allocator)
	return err1 == nil && err2 == nil
}

@(private)
id_table_destroy :: proc(t: ^Id_Table, allocator: mem.Allocator) {
	delete(t.keys, allocator)
	delete(t.vals, allocator)
	t^ = {}
}

@(private)
id_table_find :: proc "contextless" (t: ^Id_Table, key: u64) -> int {
	if key == 0 || len(t.keys) == 0 { return -1 }
	m := u64(len(t.keys) - 1)
	for i, n := key & m, 0; n < len(t.keys); i, n = (i + 1) & m, n + 1 {
		if t.keys[i] == key { return int(t.vals[i]) }
		if t.keys[i] == 0 { return -1 }
	}
	return -1
}

@(private)
id_table_insert :: proc "contextless" (t: ^Id_Table, key: u64, v: int) {
	m := u64(len(t.keys) - 1)
	for i, n := key & m, 0; n < len(t.keys); i, n = (i + 1) & m, n + 1 {
		if t.keys[i] == 0 || t.keys[i] == key {
			t.keys[i], t.vals[i] = key, i32(v)
			return
		}
	}
}

@(private)
id_table_remove :: proc "contextless" (t: ^Id_Table, key: u64) {
	m := u64(len(t.keys) - 1)
	i := key & m
	for n := 0; n < len(t.keys); n += 1 {
		if t.keys[i] == 0 { return }
		if t.keys[i] == key { break }
		i = (i + 1) & m
	}
	if t.keys[i] != key { return }
	// Backward shift: pull later entries of the run into the hole.
	t.keys[i] = 0
	j := i
	for {
		j = (j + 1) & m
		k := t.keys[j]
		if k == 0 { return }
		home := k & m
		// k may move to i when its home is not cyclically in (i, j].
		if (j > i && (home <= i || home > j)) || (j < i && (home <= i && home > j)) {
			t.keys[i], t.vals[i] = k, t.vals[j]
			t.keys[j] = 0
			i = j
		}
	}
}
