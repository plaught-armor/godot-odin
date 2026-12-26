# Snapshot sync

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

Two parts do the work. `wire/` is plain Odin with no Godot in it, in eleven packages:
`wire:bits` (the bit writer and reader), `wire:transport` (Linux UDP with `sendmmsg`/`recvmmsg`,
GSO and GRO, or an in-process ring, and the log type), `wire:crypto` (Noise handshakes and
sessions), `wire:endpoint` (connections, channels and fragments; channels live in the endpoint
package, there is no `wire:channel`), `wire:token` (connect tokens from a login server),
`wire:meet` (room codes and NAT traversal, for players who host at home), `wire:codec` (the snapshot and input sync and the codec helpers), `wire:interest` (which entities a
client may see), `wire:watch` (flags inputs no hand made), `wire:replay` (a log of the last
seconds, and clips of it), and `wire:inspect` (recordings of an endpoint's traffic, which the program
`wire/netreport` sums up). `tools/codecgen` writes the codec, the procs that quantize and bit-pack a game's synced structs. `godot/Netsync` is the Godot side: wire's
log messages turned into engine errors, and the frame loop that ties snapshots and inputs to an
endpoint's channels.

Once a tick the server captures its entities into a ring. For each client it encodes a delta
against the newest tick that client acked. Each client checks a whole packet before it changes
anything, then applies it. Once a tick each client sends an input packet, which carries its
inputs and the ack of its newest snapshot; a spectator sends one with only the ack.

## Building

The `godot` package never imports `wire`, so a project that does not import `godot/Netsync` needs
nothing new. A project that does builds with the `wire` collection and imports the packages it
uses, such as `import "wire:endpoint"` and `import "wire:codec"`:

```sh
odin build src -build-mode:dynamic -collection:wire=<godot-odin>/wire ...
```

### A server without Godot

`godot/Netsync` also works in a plain program that no engine loaded, so a dedicated server can be an
ordinary executable: no engine build, no export and no project files on the machine. Build it from a
package with a `main` that has the game's simulation and its codec, and give it the same `Netsync`
calls:

```sh
odin build server -o:speed -use-separate-modules -collection:wire=<godot-odin>/wire
```

Keep `-use-separate-modules`: without it an optimized executable is one module, and a game's worth of
code took over two minutes to compile that takes 12 seconds with it.

What differs there:

- The log. `godot.print` writes to stdout, and `godot.warn` and `godot.error` to stderr in the
  engine's layout, so `Netsync.engine_log` works as it is.
- Threads. There is no worker pool: `server_tick` does all its work on the thread that calls it, with
  the same result (see [Threads](#threads)).
- Recordings. `server_record` takes a path of the operating system, not `user://`.
- Monitors. `server_monitors` needs the engine's Performance singleton and stops with an assert.

The math of the `godot` package that is written in Odin, such as the vectors', works as well. A call
that reaches the engine, such as one on an object, a String or a Variant, crashes, so keep those out of
the code that the server shares with the game. `example/plain/src/main.odin` is such a server with 160
clients, and `example/build.sh` runs it.

### Tests

`odin test wire/<package> -o:speed` runs each package's own tests. The example's `build.sh` runs
them before the suite, and checks that every committed codec is the one codecgen makes now.

## State, inputs and the codec

Each kind of synced entity is a struct; its fields carry `wire:"..."` tags that say how they are
quantized. Inputs are structs too, one row a client tick.

```odin
Unit :: struct {
	pos:   godot.Vector3 `wire:"min=-4096,max=4096,q=0.01"`, // 1 cm steps
	yaw:   f32 `wire:"min=0,max=6.2831855,q=0.01,wrap"`,
	hp:    u16 `wire:"min=0,max=1000"`,
	team:  Team, // an enum: sent as its index
	alive: bool,
}

Move :: struct {
	dir:  godot.Vector2 `wire:"min=-1,max=1,q=0.01,norm<=1"`,
	jump: bool,
}
```

```sh
odin run <godot-odin>/tools/codecgen -- src --out src/gen_codec.odin --package game \
    --prefix game_ --state Unit --input Move
```

`tools/codecgen/main.odin` lists every tag. The generated file holds `game_codec`, which returns
the `codec.Codec`, and `GAME_BUILD_HASH` (also as `cd.build_hash`), which `Netsync.build_hash`
mixes into the hash for `endpoint.Config.build_hash`. Its `#assert`s fail the build when a synced struct changes and the file was
not made again. A server and a client with a different codec are refused at hello, both sides
logging both hashes, so packets carry no schema of their own.

A value outside its tag's range is clamped when the server captures it, logged once per field
and counted in `Capture_Stats.clamped`; a NaN or Inf sends the field's last value instead. The server
writes every captured value back, quantized, so it simulates with exactly the values the clients
see. A capture quantizes again only the entities whose fields changed bit for bit since their last
capture, new ones, and ones clamped or sent their last value then; the rest keep their values, so a
still entity costs a compare (`Stats.quantized` counts the ids quantized). Enums must have implicit
values 0, 1, 2, and so on.

`q` is rounded down to fit the range a whole number of times, so the last step is `max` and a
`wrap` field wraps at `max - min`: `min=0,max=1,q=0.6` sends 0, 0.5 and 1. A value comes back at
most `q / 2` off.

An integer's `min` and `max` must fit its type, or codecgen stops: `u8` with `min=1,max=256` would
come back as 0 at the top. A 64-bit one takes bounds up to 2^53 - 1 either way.

`norm<=L` holds a vector to a length of `L`. A longer one is shortened when it is captured or put in a
message, logged and counted as a clamp; one that arrives longer than `L` is refused with its packet,
so a client cannot send a stick that moves it faster. Zero must be a step of the field's grid, a whole
number of steps from `min` and inside the range, or codecgen stops and says what to change.

`quat=N` sends a rotation as its three smaller parts in `N` bits each, 3 to 23, and 2 bits more for
which part is left out. A packet whose three parts no unit quaternion has is refused, so a decoded
rotation always has length 1.

An `f32` with no tag is sent as its 32 bits, so any finite value arrives exactly. A NaN or Inf in an
input or a message is refused with its whole packet or batch, so game code never gets one from a
client.

The seed. By default codecgen seeds from a hash of `git rev-parse HEAD`, and the seed permutes
kinds, fields and lanes and picks each lane's offset and xor mask, so the packet layout changes
every release. **This is obfuscation, not security:** it makes a packet sniffer for one build
useless on the next, but anyone with the client binary can read the layout back. Encryption is
what protects the traffic. Pass `--seed` for a file that stays the same across commits (the
example and demos do, for their goldens); `--no-shuffle` keeps declared order.

The game keeps each kind in a `#soa[]` slice of `max_n` id slots. The server spawns and despawns
through `codec.server_spawn` and `codec.server_despawn` and keeps an entity's values at
its id; a client sees the same ids. A despawned id is released once no client holds it, and reused
no sooner than `SNAP_RING` ticks after that, so `max_n` must cover the live entities plus the recent
despawns: about 1 s of them with honest clients on good links, about 21 s if the game wants to
survive a hostile client ([why](#despawned-ids)).
A codec has at most `codec.KINDS_MAX` (16) kinds; `codec.server_init` and `codec.client_init`
refuse more and log an error.

## Endpoints

One `endpoint.Endpoint` per side carries the snapshots and inputs. Pass `Netsync.CHANNELS[:]` as its
channels, or start a longer list with those four: `CHANNEL_FULL` (0, `.Reliable`),
`CHANNEL_DELTA` (1, `.Sequenced`), `CHANNEL_INPUT` (2, `.Unreliable`) and `CHANNEL_MSG` (3,
`.Reliable`).

```odin
cfg := endpoint.Config {
	security   = .Encrypted,
	build_hash = Netsync.build_hash(&cd, max_n[:], tick_rate), // the same on both sides
	channels   = Netsync.CHANNELS[:],
	max_conns  = 64,
	on_event   = server_events,
	user       = game,
}
cfg.transport.log = Netsync.engine_log
cfg.transport.backend, cfg.transport.bind = .Uring, transport.addr4(0, 0, 0, 0, 7777)
cfg.role, cfg.keypair = .Server, server_keypair // the client sets .Client and server_public
if !endpoint.open(&ep, cfg, context.allocator) { return } // the log says what was wrong
```

A server holds a welcomed connection as pending until the first authenticated data packet from
the client, which the client sends as soon as it reads the welcome. Anyone with the server's public
key can forge a valid hello from a spoofed address, so a pending slot emits no `Connected` event
and expires after 5 s. Once half of the slots that are not confirmed are pending, a hello must echo a
cookie first, which a spoofer cannot do. With no slot free, a hello takes the oldest pending slot,
never a confirmed one. A server whose slots are all confirmed refuses a hello as `Full` at once.

Hellos are limited per source IP, `hello_rate` a second with a burst of `hello_burst`. A source IP can
be spoofed too, so a hello over the limit is answered with a cookie, and one that echoes a valid
cookie has a second limit of the same size: a flood that spoofs a player's IP does not keep that
player out.

`cfg.transport.bind` is an IPv4 address, or an IPv6 one with `v6` set. A server bound to `0.0.0.0` or
`::` answers each client from the address that client dialled, so it works on a machine with several.
A server on `::` takes IPv4 clients too (unless `net.ipv6.bindv6only` is on) and sees them as
`::ffff:a.b.c.d`. A client reaches IPv4 and IPv6 servers when it binds `::`, and only IPv4 ones when it
binds `0.0.0.0`: `endpoint.connect` logs an error and returns false for an address its socket cannot
reach. It also refuses an IPv6 link-local address (`fe80::`), as `transport.Addr` does not name an
interface; a server does answer a client that has one.

`cfg.transport.mtu` is the largest UDP payload this side sends: `MTU_DEFAULT` (1200) to `MTU_MAX` (1472).
Every side receives up to `MTU_MAX`, so the two ends may differ. Only raise it where the whole path
carries it: a larger packet is split into IP fragments, a lost fragment loses the packet, and GSO does
not work for it.

### Transport backends

`cfg.transport.backend` picks how datagrams move:

- `.Udp`: a non-blocking UDP socket, sent with `sendmmsg` and received with `recvmmsg`, with GSO
  and GRO when the kernel has them.
- `.Uring`: the same socket, received through io_uring: one multishot `RECVMSG` over a provided
  buffer ring, so a receive costs no syscall while completions are waiting. Sends are `.Udp`'s
  `sendmmsg`. It needs Linux 6.1 (`SINGLE_ISSUER` and `DEFER_TASKRUN`) and the kernel's
  `RECVMSG` and `ASYNC_CANCEL` opcodes, checked by probe. If any setup step fails, `open` logs an
  error naming the step and the errno and opens as `.Udp` on the same socket. An error once
  open (a completion the backend cannot account for) does the same, after the multishot is
  cancelled and drained. Both socket backends are Linux only: elsewhere `open` logs an error and
  returns false.
- `.Ring`: an in-process pair of rings, no socket, for a host who also plays and for tests.

On Linux, `.Uring` is the backend to open sockets with; the example and the demos do. `.Udp` stays
as its fallback and for kernels before 6.1.

The endpoint tests run on the Ring by default. `odin test wire/endpoint
-define:WIRE_TEST_BACKEND=Udp` (or `=Uring`) runs them over loopback sockets instead, which adds the
worst-case tests in `endpoint_worst_test.odin`: a junk flood, the spoofed failed-tag attack, a ring
fault under load and io_uring unavailable at open. Tests that need the Ring skip there.

**A `.Uring` transport belongs to the thread that opened it.** The ring is bound to that thread:
the kernel posts completions only when it enters the ring. Open, poll and close the endpoint on
one thread; a game that runs its network off the main thread opens the endpoint on that thread.
A call from another thread panics under `-debug` and, in a release build, logs one error and
does nothing.

`endpoint.close` may be called in an `on_event` callback, on a "kicked" message for example. It takes
effect when that `poll` returns, and no event follows it. Keep the `Endpoint` and what `user` points
to until then, and open it again only after.

`build_hash` goes in every hello and, when encrypted, into the Noise prologue. A server refuses a
client whose hash differs, and both sides log an error naming both hashes. `Netsync.build_hash`
makes it from the codec's hash, which changes with every synced struct, tag and seed, every kind's
`max_n` and the tick rate. Both sides must have the same three: with another `max_n` a client
would show entities at the wrong ids or refuse every snapshot, and with another tick rate its
prediction clock would jump. A `max_n` that follows the map must follow it on both sides. A game
that changes its channel list or anything else on the wire mixes that into the hash it passes.

`security` is one of two modes, and both sides must pick the same one:

- `.Encrypted` runs a Noise NK handshake (X25519, BLAKE2s) against the server's static key, then
  seals every packet with the cipher the two sides agreed on (see Ciphers below). The client knows the server's public key
  beforehand, so nobody in the middle can pose as the server. Make the pair once with
  `crypto.keypair_generate`. **The server's private key never goes in a client build.** Clients ship
  only `Keypair.public`. Anyone who has the private half can pose as your server.
- `.Plaintext` skips the handshake and the encryption. **It protects nothing: anyone on the path
  can read packets, inject them, and take over a connection.** Use it only in-process (the ring
  transport), on a LAN you control, or between trusted hosts, such as a server and a relay inside
  one data center.

### Connect tokens

By default a server takes anyone who reaches it with the right build. A game with its own login server
can demand a connect token instead, and then only players that login server let in get a connection.
The login server and the game server share a `token.Key`; for each player who has logged in, the login
server makes a ticket for one game server:

```odin
expires := time.time_to_unix(time.now()) + 60 // long enough to connect, at most an hour
ticket, ok := token.issue(&token_key, server_public, account_id, expires)
if !ok { return }
text := token.ticket_text(ticket) // base64, for the reply to the player over HTTPS
```

The game server sets the same key before `endpoint.open`:

```odin
cfg.tokens, cfg.token_key = true, token_key
```

The player's client passes the ticket on, which also names the server's public key:

```odin
ticket, ok := token.ticket_parse(text)
if !ok || !endpoint.connect(&ep, server_addr, nil, now_ns, &ticket) { return }
```

The server's `Connected` event then holds `player`, the number the login server gave `issue`, and
`token`, up to 136 bytes of the game's own that it may add (a team, a skin, a rank). Trust those rather
than anything the client says about itself.

- A token works once. Each connect needs a new one, a reconnect too. The server forgets a used token
  only after it has expired. It remembers them in memory, per endpoint, so make a new `token_key`
  (`token.key_generate`) each time a game server starts, and tell the login server.
- A token copied off the network is useless: the secret that goes with it never leaves the ticket,
  and the handshake fails without it. The ticket itself is the player's way in, so it travels over
  HTTPS only. In `.Plaintext` there is no handshake, and whoever copies a token can use it first.
- **The token key never goes in a client build.** Whoever has it can let anyone in; `endpoint.open`
  refuses a client that has one.
- The server opens the token before the handshake's elliptic curve work and before the limit on all
  hellos, so a flood of hellos with forged tokens takes no connection slot and about 0.6 µs each. A
  forged handshake costs a server without tokens about 65 µs (`wire/bench hello`).
- The two clocks must agree to within the life of a token. A client that comes too late is refused
  with `.Token_Expired`; the other reasons are `.Token_Missing`, `.Token_Bad` (forged, or for another
  server) and `.Token_Used`. A ticket for a server that takes none gives `.Config_Mismatch`.
- `token_table` is how many used tokens the server can remember, at least 1024. With the table full
  it refuses new clients as `.Full` and logs an error. Tokens that live a minute keep it nearly empty.

A login server in another language makes the 296 bytes itself: the layout is at the top of
`wire/token/token.odin`. It needs XChaCha20-Poly1305, which libsodium has.

### Players who host at home

A player's router blocks packets from outside, so nobody can connect to a game that runs at home. With
`wire:meet` nobody needs to open a port. A meet server with a public address, which you run, gives the
hosting player a six-character room code. A friend types that code, the meet server introduces the two, and their
games connect directly, or over its relay where the routers do not allow that.

The host opens its endpoint as a server that takes connect tokens (`cfg.tokens = true` and
`cfg.token_key = token.key_generate()`), then a `meet.Client` on it:

```odin
ok := meet.open(&rooms, &ep, {role = .Host, server = meet_addr, server_public = meet_public, on_event = room_events}, now_ns)
```

The joining player opens a client endpoint, and then this in place of `endpoint.connect`:

```odin
code, typed_ok := meet.code_parse(typed) // "k7f 2qd" is fine too
if !typed_ok { return }
ok := meet.open(&rooms, &ep, {role = .Join, server = meet_addr, server_public = meet_public, code = code, on_event = room_events}, now_ns)
```

Both call `meet.poll(&rooms, now_ns)` each frame after `endpoint.poll`, and `meet.close(&rooms)` before
`endpoint.close`. What happens comes as events:

```odin
room_events :: proc(user: rawptr, c: ^meet.Client, ev: meet.Event) {
	switch ev.kind {
	case .Room: // the host: show the code
		text := meet.code_text(ev.code)
		fmt.println(string(text[:]))
	case .Found: // a player: the endpoint is connecting now, its Connected event comes next
	case .Refused: // ev.why: no such room, another build of the game, ...
	case .Unreachable, .No_Path:
	}
}
```

From there on it is an ordinary server and client: a player who joined appears at the host as
`Connected`, and everything between the two is encrypted from game to game. Leave both clients open for as
long as the game runs. The host's keeps the room open, and a player's keeps a relayed connection alive when
a router changes its address.

The meet server is a program, for Linux. It needs a public address and the UDP ports 7850 to 7882:

```sh
odin build wire/meetd -o:speed -out:meetd
./meetd -new-key -key:meet.key    # once; prints the public key, for meet_public (crypto.key_parse)
./meetd -key:meet.key
```

- **Direct or relayed.** Studies put the share of pairs that can connect directly at 70 to over 80%. That
  takes a few round trips. The relay is tried after a second, and a player hears `.No_Path` after ten.
  The relay carries all of a player's traffic, up to `-relay-rate` bytes a second each way, and takes
  about 3 µs of one core for each packet. `-no-relay` switches it off.
- **Who can join.** Anyone who has the code. There are a billion codes, and the meet server limits how
  fast one address can try them. Only players it introduced can connect to a host, each once.
- **With a login server** the meet server can ask for a ticket too (`-token-key` with `-host-tickets`,
  `-join-tickets` or both). The login server issues it for the meet server's public key, and the game
  passes it as `ticket`. The `player` and `token` of a joining player's ticket then reach the host in its
  `Connected` event. Without `-join-tickets`, someone who has a code can also keep others out of that room
  by joining it over and over.
- **Players see each other's address** when they connect directly, as in any game without a server of its own.
- The host's `hello_rate` counts by address, and all relayed players come from the meet server's. When more
  than eight of them join within a second or two, some take a few seconds longer; raise `hello_burst` for that.
- A direct connection ends when the host's router gets another address. The player then joins again with the
  same code. A relayed one goes on, about a second later.
- When the meet server restarts, those who are playing directly notice nothing and rooms keep their
  codes. Relayed players lose their connection and join again.
- Your servers in a data center need none of this. **A game that a player hosts is not server
  authoritative**: that player's computer decides, and can cheat.

`tools/nat_test.sh` runs the program, a host and a player behind simulated routers of the common kinds.

### Ciphers

`cipher` picks the AEAD for `.Encrypted`. `.Plaintext` ignores it.

- `.ChaCha` is ChaCha20-Poly1305 (Noise_NK_25519_ChaChaPoly_BLAKE2s). It runs at the same speed on
  every CPU.
- `.AES` is AES-256-GCM (Noise_NK_25519_AESGCM_BLAKE2s). It is 2.2 to 2.7 times faster to seal
  on a CPU with AES-NI and PCLMULQDQ, and far slower without them, because software AES is slow and
  must run in constant time.
- `.Auto`, the default, offers AES-256-GCM when this CPU has the hardware and ChaCha20-Poly1305
  when it does not. It is resolved at every `endpoint.open` and logged once per process.

The client offers its cipher in the hello. The cipher is bound twice: the hello header carries it,
and the Noise protocol name and prologue include it, so a rewritten offer fails the handshake. A
server takes:

- on `.Auto`, both ciphers when its CPU has AES hardware, and only ChaCha20-Poly1305 when it does
  not, so a server without AES-NI never pays for software AES;
- when pinned, only its own cipher.

A server refuses any other offer with `Cipher_Mismatch`, naming the cipher it would take, and
counts it in `refused_cipher`. A pinned server logs the first refusal as an error. A client on
`.Auto` retries once with the named cipher and logs the retry. A pinned client, or one that has
already retried, fails with `Refused`. A client ignores a refuse that names no known cipher or the
cipher it offered, and counts it in `refuse_ignored`.

A refuse is not authenticated, so a forged one can move an `.Auto` client from AES-256-GCM to
ChaCha20-Poly1305. That costs speed only, not security: both ciphers are full-strength, and the
handshake still authenticates the server. Pin `.AES` on both sides to rule it out.

The welcome echoes the cipher. A client drops a welcome whose echo differs from its offer, counts
it in `bad_cipher`, and keeps waiting for the real one.

### Tags, headers and migration

A data packet's header is 1 byte in the common case: a marker, a disconnect bit and the low 5
bits of the packet's seq. The receiver places the seq next to the highest one it accepted, so the
rest never crosses the wire. Until the peer acks, after a gap of more than 24 unacked packets, and
on the client's migration timers, a packet uses the 9-byte long form instead, which adds the
connection id and the low 32 seq bits.

- `tag` is 8 (the default) or 16 bytes, `.Encrypted` only. Each cipher builds its tag as the
  table below shows. At half its cipher's limit of failed tags a key moves on (see Rekey
  below); a key at the full limit closes the connection with `.Integrity_Limit`
  (`integrity_closed`), and the endpoint logs the close.
- `header` is `.Short` (the default) or `.Long`, which sends the long form on every packet.
- `migrate_ms` (default 1000; -1 off) is how often a client sends the long form, so a server can
  follow it when a NAT gives it a new address. A long-form packet from a new address that is ahead
  of every seq seen and passes its tag moves the connection there, on probation: the server keeps
  sending to the old address until the client acks a probe, a small empty packet sent to the new
  one. So a client whose address changed hears from the server again about one more round trip
  later. A packet from the old address moves the connection back. A client that acks a probe it
  never got, to aim the server's traffic at somebody else, has to guess a number; a wrong guess
  closes the connection with an error in the log (`probe_guessed`). An address that another
  connection already has stays that connection's until the probe is acked, so naming another
  player's address takes nothing from them. `.Plaintext` never migrates.

| Cipher | Tag | Construction | Failed tags a key takes (rekey at half) |
|---|---|---|---|
| ChaCha | 16 | ChaCha20-Poly1305 (RFC 8439) | 2^32 |
| AES | 16 | AES-256-GCM | 2^32 |
| ChaCha | 8 | ChaCha20 with Poly1305, then SipHash-2-4 of the 16-byte Poly1305 tag | 2^32 |
| AES | 8 | AES-256-GCM with its tag truncated to the first 8 bytes (NIST SP 800-38D 64-bit tag) | 2^26 |

At tag 8 both ciphers seal under data keys derived once per direction from the handshake keys
(Noise REKEY), and both check the tag in constant time before they decrypt. Through SipHash, a
ChaCha forgery needs a full Poly1305 collision or a SipHash guess: about 2^-64 per try, with no
loss as tries add up. A truncated GCM tag is weaker: per try a forgery succeeds with odds of about
(n + 1) / 2^64 for a packet of n 16-byte blocks, and n is at most about 2^7 at a 1200-byte
datagram. Each success also leaks bits of the GHASH key, which makes the next forgery easier
(SP 800-38D Appendix C; Ferguson, "Authentication weaknesses in GCM", 2005). So one AES tag-8
key takes at most 2^26 failed tags, which keeps the forgery odds under that key near
2^26 × 2^7 / 2^64 = 2^-31; a ChaCha tag-8 key stays under 2^32 × 2^-64 = 2^-32. `.Auto` picks AES
only on a CPU with AES-NI and PCLMULQDQ, so on such a CPU an Auto connection at tag 8 has the 2^26
limit; pin `.ChaCha` or set `tag = 16` for the larger one.

### Rekey

Each side counts the failed tags under the key it receives with. At half its cipher's limit (2^25
for AES at tag 8, 2^31 otherwise) it asks the peer, in a control frame inside an authenticated
packet, to move its send key on: Noise `REKEY` of that direction's key, then at tag 8 a new data
key from it, so a new GHASH key that nothing learned about the old one applies to. Through the
switch the receiver tries each packet under the old key, the new one or both, by where its seq lies
against the seq the sender moved at. A packet counts as one failed tag only when every key it was
tried under fails it, charged to each of those keys; a real packet under the new key never counts.
The old key goes one second after the first packet under the new one verifies (a later packet
below that seq is dropped untried, `rekey_stale`), and the count goes on under the new key alone.
If no packet under the new key verifies within max(4 RTT, 250 ms), the receiver keeps the old key,
stops trying the new one, logs a warning and asks again in a later window. A side asks at most once
a second, and a sender moves at most once a second (`rekey_refused`); a request for a key already
moved on is a no-op (`rekey_dup`). A malformed control frame drops its packet (`control_bad`), and
games cannot send on its channel (0xFF; `send` returns `.Bad_Channel`). A key that reaches the full
limit still closes the connection with `.Integrity_Limit` (`integrity_closed`): that takes a peer
that never answers, or a flood of about 2^24 forgeries a second. Stats: `rekey_requests`, `rekeys`
(receive keys switched), `rekeys_tx` (send keys moved), `rekey_timeouts`, `rekey_trials` (second tag
checks). The seq goes on across a rekey; at 2^60 packets one way the connection closes.

Spoofed packets count toward the limit too. A forgery needs only the connection id, which every
long-form header carries in the clear. Anyone who sees a connection's packets can send long-form
packets naming it, from any address and ahead of its seqs, and the migration path takes each one
to the tag check, where it fails and counts. Measured on one core over loopback
(`test_worst_fail_limit` in `wire/endpoint`, `-o:speed`, both socket backends alike), a server
checks about 460,000 such forgeries a second with AES and 400,000 with ChaCha: 2^25 in about 72
seconds. At that point the server rekeys and the flood starts over against a new key: the full
2^25-forgery AES tag-8 flood (`-define:WIRE_LONG_TESTS=true`) rekeys once, with reliable traffic
through it intact, and the connection stays up.

- Only the authenticated peer moves a key. Forgeries can make a receiver ask; the request itself is
  sealed, so they cannot make a sender move, and a replayed request fails the replay window.
- Over 24 hours at 430,000 forgeries a second, about 2^35 tries in all, the odds that any one of
  them is accepted are at most about 2^35 × 2^7 / 2^64 = 2^-22 at AES tag 8 and 2^35 / 2^64 = 2^-29
  at ChaCha tag 8 (each key's bound holds on its own, so they add).
- The cost left to the attacker is CPU. During a switch window, about one RTT and then one second,
  a forgery whose seq lies below the switch seq is checked under both keys. A window opens at most
  once per 2^25 failed tags, so the extra verify work is at most window × rate / 2^25: 1.25 s ×
  430,000 / 2^25 ≈ 1.6% (1.7% at 460,000). Forgeries above the switch seq, like those of the
  measured flood, are checked once.
- A short-form forgery costs more tries. It must come from the peer's own address, so the
  attacker has to spoof that too. A short-form packet whose tag fails is tried again lower down
  at each hole of its residue (mod 32) in the replay window, nearest first, so one forgery costs
  up to 1 + holes tries, at most 33. Only real loss makes holes. Measured after 2000 packets with
  random loss, one junk packet costs 0.75 tries with no loss, 1.16 at 1% loss and
  16.5 at 50%. At 430,000 tries a second a server keeps up with about 370,000 junk packets a
  second at 1% loss and about 26,000 at 50%. Each try counts toward the key's limit like any
  failed tag, and the flood rekeys as above (`test_short_holes_flood`).

An attacker off the path must guess the 32-bit id first: a wrong id lands in `unknown_conn` and
costs no tag check. Watch `auth_failed` and `rekeys`: a connection that is meant to be quiet and
climbs fast is under attack.

`tag` and `header` change how a packet parses, so both sides must set them the same. The hello
carries them and the prologue binds them; a server refuses a client whose settings differ with
`Config_Mismatch`, counts it in `refused_config`, and both sides log the first.

`.Plaintext` has no tag to catch a seq placed wrong, so it uses the 1-byte form only where packets
cannot arrive out of order: on the ring transport without the conditioner, whose rings are strictly
FIFO. Everywhere else (UDP, or the ring with the conditioner on) it sends the 9-byte long form on
every packet, whose 32 seq bits place a packet exactly up to 2^31 late: one more than 1024 late is
dropped and counted (`replayed`), never taken at a wrong seq, and a short-form packet there is
dropped (`bad_seq`). `.Encrypted` uses 1 byte everywhere: a misplaced seq fails the tag. A packet
that arrives more than 8 late is placed a multiple of 32 too high, fails there, and is tried at each
lower seq of its residue that the window has not seen, nearest first, so it lands at its true seq up
to 1023 late (`short_retries` counts the extra tries). A legit packet never counts in `auth_failed`.
A copy of a packet already taken counts as `replayed`, not `auth_failed`: the receiver keeps the
first 4 tag bytes of each packet it took, and a short-form packet whose tag prefix matches one taken
at a seq of its residue is a duplicate. That costs no try when the packet is placed at a seq already
seen, and one try, charged to the key, when its residue places it ahead of the highest seq: a prefix
match never accepts a packet, so a forgery that keeps a real prefix gains nothing. A late packet
whose prefix matches another by chance (about 2^-27) is dropped, which is plain loss. A packet more
than 1023 late is refused as `replayed`, or after one failed try when its residue places it ahead of
the highest seq: it cannot be told from a forgery then.

## A tick

Server: route events to `server_event`, read each client's input with `server_input`, call
`server_tick` once a tick, and flush.

```odin
cd, ok := game_codec(Netsync.engine_log)
units := make(#soa[]Unit, MAX_UNITS)
max_n := [1]int{MAX_UNITS}
src := [1]rawptr{&units} // one ^#soa[]Kind per --state struct, in codecgen's order
server: Netsync.Server
Netsync.server_init(&server, &cd, max_n[:], src[:], max_conns)
defer Netsync.server_destroy(&server)

server_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	if Netsync.server_event(&game(user).server, ev) { return } // input packets
	// the game's own events, connects and disconnects among them
}

// each tick
endpoint.poll(&ep, now_ns)
for conn in players {
	move: Move
	dst := [1]rawptr{&move} // one pointer per --input struct
	Netsync.server_input(&server, conn, tick, dst[:]) // the input conn captured as tick; false: the last one repeats
}
// simulate; spawn and despawn through codec.server_spawn and codec.server_despawn
Netsync.server_tick(&server, &ep, now_ns) // capture, cull, then a full or a delta to each client
endpoint.flush(&ep, now_ns)
```

Client: route events to `client_event`, which applies snapshots, and send an input packet once a
tick with `client_send_input`; it carries the ack of the newest snapshot applied.

```odin
client: Netsync.Client
dst := [1]rawptr{&units} // the client's own #soa slices, max_n slots each
Netsync.client_init(&client, &cd, max_n[:], dst[:])
defer Netsync.client_destroy(&client)

client_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	taken, _ := Netsync.client_event(&game(user).client, ev) // the second result: a snapshot was applied
	if taken { return }
	// the game's own events
}

// each tick, after polling
src := [1]rawptr{&move} // nil for a spectator: the packet carries only the ack
Netsync.client_send_input(&client, &ep, src[:], tick, now_ns)
endpoint.flush(&ep, now_ns)
```

After an applied snapshot, `codec.client_present(&client.snap, kind)` is the presence bitset
by id, and `client.snap.events[kind]` lists the ids that spawned and despawned. The client writes
its captured input back quantized, so it predicts with the values the server will see.

A client that connects again, to the same server or a new one, keeps the entities it holds until
the new connection's first snapshot applies. That one snapshot replaces the whole world: every
id held is in `despawned` and every id the server sent is in `spawned`, so an id can be in both.
Handle `despawned` first. The inputs, the clock and the prediction start again with it, and no
tick runs until then. Ids added with `predict_add` stay predicted: once the snapshot has applied,
call `predict_remove` for one that is no longer the client's.

A predicting client runs ahead of the server, at the tick its input must reach the server by.
`codec.client_clock(&clock, &client.snap, now_ns)` (after `codec.clock_init(&clock, rate)`) says
how many ticks to run this frame: the client runs ticks `clock.tick - n + 1` to `clock.tick`. Each
snapshot carries the slack the server saw, the newest input tick it received from the client minus
its own tick. The clock steers that slack to `1 + jitter`, the spread of the last `CLOCK_SAMPLES`
snapshot arrival times in ticks. Off by 1 to `CLOCK_JUMP_AT` ticks, it runs each tick
`CLOCK_DILATE` longer or shorter; further off (at the join, after a route change or a long stall)
it jumps, running up to `CLOCK_JUMP` extra ticks in one frame or holding for up to as many, and
keeps jumping until it is within a tick. After a jump it holds its pace until the slack shows an
input sent after it. A host frame longer than `CLOCK_JUMP + 1` ticks drops the rest of its time
and skips forward, so one frame runs at most `2 × CLOCK_JUMP + 2` ticks. `clock.stats` counts
the ticks run, skipped, stalled, run short and long, and the host time dropped. At 60 Hz the clock
settles within 2 s plus a round trip of the join, and within 2 s of a 300 ms route change or a 2 s
stall of the client.

When the snapshots stop, prediction freezes `PRED_RING - 1` ticks (about 1 s at 60 Hz) later: the
client runs no tick and sends no new input until one arrives, and `clock.stats.lagged` counts the
time dropped. So when the server stood still, the clock settles as fast after a minute as after a
few seconds: within 1.6 s at a round trip of 60 ms, 2.4 s at 200 ms and 5 s at 500 ms. The price is
paid when only the way down is cut: the server then repeats the client's last input after that
second, though the way up still works. While a jump holds and no tick runs, `client_frame` still
acks each new snapshot, in an input packet with no new input.

### What a player saw

A player aims at what the client showed, which is older than the server's state by the trip down
and back. `Netsync.server_seen` gives the newest snapshot tick the client had applied when it made
the input `server_input` gave last, and `Netsync.server_past` writes what an entity was at that
tick, so a hit test runs against the target the player aimed at:

```odin
SEEN_MAX :: 12 // the furthest back a shot reaches, in ticks: 200 ms at 60 Hz

past := make(#soa[]Unit, 1) // once, kept by the server
defer delete(past)

// each shot
now := server.snap.tick // the newest captured tick
seen := max(Netsync.server_seen(&server, conn), now - min(now, SEEN_MAX))
if Netsync.server_past(&server, 0, target, seen, &past) { // kind 0: the first --state struct
	// test the shot against past[0]
}
```

The tick is the client's own word, never past the server's. A cheat can claim an older one to
shoot at where a target used to be, so bound how far back a shot reaches, as `SEEN_MAX` does. A
client that draws other entities some ticks behind its newest snapshot has shown them that much
older: subtract those ticks. When an input's own packet was lost, the tick is the one of the later
packet that brought the input.

`server_past` reads the snapshot ring, so it reaches back `SNAP_RING - 1` ticks (with a history
cap, as far as the cap holds) and keeps nothing of its own. It gives the values the clients got,
quantized, and false for a tick it no longer has or an entity that was not there. Call it from the
thread that runs `server_tick`.

### Prediction

`Netsync.client_predict` turns a client's prediction on (`codec.Predict`, with the clock above):
the client runs its own ids ahead of the snapshots, from its inputs, so its avatar answers at
once. The server marks those ids with `Netsync.set_owned`, so their changes go the tick they
happen.

```odin
// once, after client_init
inputs := [1]rawptr{&move} // the game's --input structs, captured each tick
max_pred := [1]int{1}     // per kind, the most ids predicted, up to codec.PRED_MAX (64)
Netsync.client_predict(&client, inputs[:], max_pred[:], step, game, tick_rate)
// once the avatar is known (its id from a message, say)
Netsync.predict_add(&client, 0, avatar)

// step: one tick of the predicted ids, from the input structs; it writes only them
step :: proc(user: rawptr, tick: u32, replay: bool) {
	d := game(user).move.dir * SPEED / TICK_RATE
	game(user).units[avatar].pos += {d.x, 0, d.y}
}

// each frame, after polling: set move, then
Netsync.client_frame(&client, &ep, now_ns) // runs the ticks due and sends their inputs
endpoint.flush(&ep, now_ns)
draw := [1]rawptr{&drawn} // storage like dst; nil skips a kind
Netsync.client_draw(&client, draw[:]) // the predicted ids' floats and quaternions, smoothed
```

The server's side is unchanged: `set_owned(&server, conn, 0, avatar)` after the spawn, and the
same `server_input` and step each tick. The step must match the server's, quantized the same
way: the client's captures write each value back as the server will see it.

Each snapshot applied in `client_event` reconciles: every predicted id is compared with the
snapshot at its tick. All equal, the prediction stands. Any one differs, every predicted id
takes the snapshot's value and the inputs since are replayed, `replay` true in the step. The
jump from the old prediction to the new one goes into an offset per float and quaternion field,
which `client_frame` halves every `codec.PRED_HALF_LIFE` (100 ms), so `client_draw` glides onto
the state instead of jumping. `set_snap_dist(&client, kind, dist)` draws a correction that takes
a float field's offset past `dist` at once (a teleport). A snapshot more than `PRED_RING - 1`
(63) ticks behind has no inputs left to replay: it is taken as it is, the clock stays where it
is, and every recorded tick turns stale, since it holds the timeline before the take. The next
snapshot within reach is taken and replayed up to the clock without a compare (`forced`, not a
misprediction); the ticks compare again from there. A too_far take and the forced replay after it
go into the offsets the same way: the drawn values stay put through both, and only the real error
is left to glide. A snapshot past the predicted tick (the client behind, as at the start) is taken
as the newest predicted tick, with no fold: it moves the state on in time, so the drawn values move
with it while the old offsets decay. The live ticks up to it send their inputs but do not step, and when the clock starts or jumps ahead,
the ticks it skips are stepped with the next tick's input and sent, so each recorded tick holds
that tick's state. `client.pred.stats` counts
the checks, mispredictions, replayed ticks and the rest. A predicting client sends its inputs
only through `client_frame`: `client_send_input` refuses a `src` for it.

One `Server` or `Client` per endpoint, on the endpoint's thread. `codec.Stats` and
`codec.Input_Stats` count captures, fulls, deltas, acks, refusals and bytes. A packet that fails a
check changes nothing and is counted, with no engine error: bad input comes from the network, it
is not a bug. Bad calls from the game (a value out of range, no free id) are logged.

### Flagging inputs no hand made

The server simulates every input itself, so a client cannot move too fast or shoot too often. What
is left to a cheat is input that is legal tick by tick but that no person makes: an aim bot, a
trigger bot, an auto clicker, a macro. `wire:watch` looks for those and returns the players to look
at. It never refuses an input, and what a flag leads to is the game's choice.

```odin
FIRE :: 1 // the buttons that shoot, a bit each: at most watch.FIRE_MAX (4) of them

// once, after server_init
w: watch.Watch
cfg := watch.config_default(tick_rate, FIRE)
if !watch.init(&w, cfg, max_conns, context.allocator, Netsync.engine_log) { return }
defer watch.destroy(&w)

// when a player joins; watch.close(&w, player) when it leaves
player := int(conn.index)
watch.open(&w, player)

// when an enemy comes into the player's view, and when it goes out of it
watch.cue(&w, player, enemy, server.snap.tick + 1) // the first snapshot that shows it
watch.cue_end(&w, player, enemy)

// each tick, for each player, after its server_input
seen := Netsync.server_seen(&server, conn)
if fresh { watch.put(&w, player, aim, buttons, seen) } // aim: a unit vector; fresh: what server_input returned
if pressed_at != 0 { watch.act(&w, player, pressed_at) } // it pressed fire with its aim on this enemy
if near != 0 && Netsync.server_past(&server, 0, near, seen, &past) { // the enemy nearest its crosshair
	watch.follow(&w, player, near, eye, ([3]f32)(past[0].pos))
}

// each tick, once, after all of them
for f in watch.tick(&w, tick) {
	fmt.printfln("player %d: %v, %d of %d", f.player, f.signal, f.hits, f.trials)
}
```

| Signal | A hit is | Needs | Hits in a row to a flag |
|---|---|---|---|
| `Reaction` | a shot under 100 ms after the enemy came into view | `cue`, `act` | 7 |
| `Snap` | a turn over 30 degrees, from still to still, in 50 ms or less | `put` | 9 |
| `Tracking` | 2 s in which the aim answers the target's changes of direction within 100 ms | `follow` | 8 |
| `Press_Rate` | a second with over 15 presses of one fire button | `put` | 5 |
| `Press_Rhythm` | 32 presses as even as a clock's | `put` | 31 |
| `Automation` | a minute whose mix of input equals one of the 4 before | `put` | 13 |

Each hit adds to the player's score for that signal, each miss takes away, and the score never goes
below 0, so clean play buys no credit. The first flag comes at the limit, and the score then goes
on from half of it: a player flagged once is flagged again on half the evidence. Every number is in
`watch.Config`, and `cfg.signals` picks the signals.

`cfg.flag_hours` sets how often an honest player is flagged by mistake: by default at most once in
1,000 hours of play on average, over all six signals together, repeats included. That is still one
false flag an hour on a server with 1,000 honest players, so look at a player with several flags, or
at the clip (below), before doing anything. The limit is proved in Lean (`tools/proofs`), on two
conditions the proof cannot check: an honest player's trials hit no more often than
`cfg.odds[signal].honest`, whatever came before, and there are at most `hourly` of them in an hour.
The default odds are estimates from published studies, not measurements of your game. So first run
the game with the flags only logged, and set the odds from its own players.

Time counts in the client's own ticks, from the input that first had the snapshot, so ping and
jitter do not make a player look fast. When the packet that first had the enemy is lost, the client
gets it a round trip later: loss makes a player look slower, never faster. A tick without an input
breaks off what was being measured. A client that draws enemies some ticks behind its newest
snapshot shows them that much later: subtract those ticks from `seen`, as for a hit test, or
reactions come out too long and bots pass.

Honest players it can take for a cheat, so leave the button or the signal out:

- A fire button that may be bound to the mouse wheel, or a worn mouse switch that clicks twice:
  `Press_Rate`.
- A button pressed to a beat, as in a rhythm game or for an attack on a fixed cooldown:
  `Press_Rhythm`.
- Aim assist, a turn key or a teleport: call `watch.aim_reset` when the game turns the aim itself,
  and do not call `follow` while assist is on.
- A target that moves on a fixed path, which a player can learn: no `follow` for it.

Cheats it misses: a bot that stays within human limits, such as one that waits 200 ms, turns
smoothly or clicks unevenly; a clicker held down by a client's low frame rate; and a client under 10
frames a second, whose turns are no trials.

`watch.tick` takes 21 to 41 ns a player on a Ryzen 7 7700X, up to 49 ns with the machine under load.
The example runs a trigger bot and a person through it: `example/src/netsync_watch.odin`.

### The last seconds, and clips of them

`Netsync.server_log_start` keeps the last seconds of the game in memory: the world once for all
players, and each player's inputs with the snapshot it had seen. `Netsync.server_clip` cuts one
player's part out of it, to show what happened around a flag or a report. The log keeps what already
passed, so a clip can start before anyone knew there was a reason for it.

```odin
// once, after server_init: the last 30 s, the world in at most 16 MiB
if !Netsync.server_log_start(&server) { return }

clip: replay.Clip
file: ^os.File

// on a flag f of conn's player: from 10 s before it to 3 s after
if file == nil {
	note := fmt.tprintf("%v, %d of %d", f.signal, f.hits, f.trials) // the game's own, up to 4 KiB
	if Netsync.server_clip(&server, &clip, conn, f.tick, 10 * tick_rate, 3 * tick_rate, transmute([]u8)note) {
		err: os.Error
		file, err = os.create("flag.clip")
		if err != nil { replay.clip_close(&clip) }
	}
}

// each tick, after server_tick
if file != nil {
	bytes, state := replay.clip_step(&server.log, &clip)
	_, err := os.write(file, bytes)
	if state != .Copying || err != nil {
		os.close(file)
		file = nil
		replay.clip_close(&clip)
	}
}
```

`clip_step` copies at most 256 KiB a call, so a long clip is spread over ticks. It ends `.Done`, or
`.Lost`, logged, when the log no longer had the next tick. A clip starts at a full snapshot, one of
which is recorded every 5 s, so it can start up to 5 s earlier than asked. The player may leave
while it is copied, or before it is opened, as long as nobody else has taken its connection index.

`replay.clip_open(&server.log, &clip, replay.NO_PLAYER, tick, 0, max(u32))` is the world alone,
without an end: step it every tick, and it is the replay of a whole match.

To play one back, a program with the same codec reads the world into `#soa` slices, as a client has
them, and the input beside it:

```odin
units := make(#soa[]Unit, MAX_UNITS)
defer delete(units)
dst := [1]rawptr{&units}
r: replay.Reader
if replay.reader_init(&r, &cd, max_n[:], dst[:], clip, context.allocator, Netsync.engine_log) != .None { return }
defer replay.reader_destroy(&r)

// each tick played
if replay.reader_next(&r) != .Tick { return } // .End, or .Broken
present := codec.client_present(&r.client, 0) // the ids to draw from units
move: Move
inputs := [1]rawptr{&move}
if replay.reader_input(&r, inputs[:]) {
	// what the player pressed at tick r.tick, when the newest snapshot it had was r.seen
}
```

`r.info` has the tick the clip is about (`mark`), the tick rate, the first and last tick, and the
note. The slices show the world as the server had it at `r.tick`. For what the player saw, step a
second reader of the same clip to `r.seen`. `replay.reader_rewind` starts over. `reader_init`
refuses a clip from another build: the world is stored as that build's packets.

A clip holds every entity, also those that culling kept from the player: keep the files on the
server's side.

With 4096 ships and 1000 players the log costs 4.4 ns an input and 49 us a tick for the world on the
same CPU, and a clip of 30 s is 2.3 MB.

### Seeing the traffic

`Netsync.server_monitors` and `client_monitors` add graphs to the Monitors tab of the editor's
debugger, which shows them while the game runs from the editor:

```odin
// monitors is a global or a field: a Netsync.Monitors stays where it is until monitors_remove

// once, on the main thread, after server_init
if !Netsync.server_monitors(&monitors, &server, &ep, now_ns) { return }

// after every endpoint.poll
Netsync.monitors_tick(&monitors, now_ns)

// before the server or the endpoint goes
Netsync.monitors_remove(&monitors)
```

| Graph | Of | Shows |
|---|---|---|
| in, out per second | both | bytes, whole datagrams |
| packets in, out per second | both | |
| round trip | both | the smoothed time; a server's is the mean over its players |
| worst round trip | server | the slowest player's |
| loss in, loss out | both | the share of packets lost in the last second, each way |
| snapshot size | both | the mean one, in bytes |
| players | server | connections |
| input slack in ticks | predicting client | how early its inputs reach the server; under 0 they come late |
| mispredictions per second | predicting client | snapshots that corrected it |

They change once a second. A script or an exported game reads the same numbers from the engine:
`Performance.get_custom_monitor("Net server/round trip")`. The part before the slash is `group`; a
second server or client in one process needs one of its own.

The round trip counts what the peer waits until its next poll. It is measured while the peer sends
20 packets a second or more, or while reliable messages go out, and is 100 ms before the first.

To see which kinds and fields the bandwidth goes to, record the endpoint and read the file with
`netreport`:

```odin
// recorder too: an inspect.Recorder stays where it is until record_close

// once, after server_init; client_record is a client's
if !Netsync.server_record(&recorder, &server, &ep, "user://match.wirecap", now_ns) { return }

// after every endpoint.poll
inspect.record_tick(&recorder, &ep, now_ns)

// before the server or the endpoint goes
inspect.record_close(&recorder, &ep, now_ns)
```

```
$ odin run wire/netreport -- match.wirecap
NETWORK, all connections             kB/s  packets/s bytes each
sent                                 6.28       66.3       94.7
  sent again, unacked in time        0.01        0.9        9.3
received                             8.74      198.6       44.0

SENT, by field                       kB/s   share      times  bits each
Net_Unit                             3.76   89.3%       1685       59.6
  pos                                2.20   52.3%       1676       35.1
  hp                                 0.38    9.1%       1364        7.5
  kind                               0.04    1.0%        486        2.2
  alive                              0.02    0.4%        521        1.0
  (which ones)                       0.88   20.9%       2170       10.8
  (which fields)                     0.24    5.7%       1685        3.8
(snapshot headers)                   0.40    9.5%        195       54.6
```

Here `pos` takes half: a larger `q` for it saves the most. The report also lists the channels,
the game's messages by struct, each connection's round trip and loss, and the largest messages.
`-from` and `-to` pick a part of the recording in seconds, `-conn` one connection's messages, and
`-seconds` adds a line for every second. It needs only the file, not the game.

A recording holds the snapshots and inputs whole, so it shows where everyone was: keep a server's on
the server. Of the game's own messages it holds which struct and how long, never what they say. It is
written by the thread that polls and stops by itself at 256 MB (`max_bytes`): record to look at a
problem, not all the time.

## Messages

One-off messages (a purchase, a chat line, an RPC) are sent once and reliably, never diffed. Tag
each message struct for codecgen with `--message <Struct>`; it writes a put and a get proc per
struct and a `Msg` union of the message types (`Game_Msg` with `--prefix game_`). A message must be
a struct: a bare value, such as a chat line, is a struct of one field. Fields take the snapshot
tags, plus `max=N` on a `string`, `[]u8` or `[]T` (its most bytes or entries) and `nil` on a union
that may be empty. Strings and slices in a decoded message point into the side's arena.

```odin
Net_Chat :: struct { text: string `wire:"max=200"` }

m: Game_Msg = Net_Chat{text = "gg"}
Netsync.server_msg(&server, e, conn, &m, now_ns) // or Netsync.client_msg(&client, e, &m, now_ns)
```

`server_msg` and `client_msg` queue a message; `server_tick` and `client_send_input` (`client_frame`
on a predicting client) send what is queued, as one batch on `CHANNEL_MSG`. A batch that fills (1 KiB) goes out at once, and a message
larger than a batch goes alone, up to 64 KiB. When the endpoint takes no more (the peer is silent
and the reliable window is full) the open batch waits and goes with a later send; once it is full
too, `server_msg` and `client_msg` return false and the message was not taken: queue it again later.
They also return false for a message that is itself refused (logged; see below), where trying again
never works, and for a connection that is gone. `blocked` in the connection's `Msg_Conn` tells them
apart: it rises only when the endpoint took no more. A message for which they returned true arrives,
once and in order, as long as the connection lasts. Read what came in after a `server_event` or
`client_event` with `Netsync.inbox(&server.inbox, Game_Msg)`; the slice, and the strings in it, are
valid until the next event.

Each side has one Inbox: `MSG_BATCH_MAX` (256) decode slots, the codec's arena (its bound for one
batch, so a valid peer never runs out) and a 64 KiB scratch for a lone large message, shared by
every connection. Each connection has a `Msg_Conn`: its batch, `blocked` (sends `endpoint.send`
refused, the first of them logged), `stats` (batches and messages decoded, and faults) and `refused`.

Encode never sends what decode would refuse: an out-of-range number is clamped and a NaN, an
overlong string or slice, a string that is not UTF-8 or a disallowed nil is refused, each logged
once per field. Decode refuses the whole batch on any fault. The channel is reliable, so loss and
reordering never reach decode, and a refused batch is never packet loss: the peer is broken or
hostile, and it is counted in `refused`. A batch the arena cannot hold is also logged, once per
connection.

On the wire a batch is `{1, message}* 0`, zero bits to the byte; a message is its id and its fields
in the seed's order (layout at the top of `wire/codec/message.odin`). A 64 KiB message takes 57 of
the 128 chunks a connection has by default, which its full snapshots share, so two of them cannot
be in flight at once; send large data in smaller pieces.

Each side keeps chunks free for the peer's next reliable message: half its pool, at most 57. That
way two peers that both send large messages always finish, however full their pools are. A reliable
send that would use those chunks gets `.No_Memory`; try it again later. Small sends (one packet)
may use them while no large one is ahead of them on their channel. In a pool under 114 chunks
(`chunks_per_conn`) this does not cover a reliable message that needs more than half the pool:
two such messages, one from each side, can block each other for good. The default pool is not
affected.

## Wire format

Snapshots and inputs are bit streams, packed by the codec; the endpoint's encryption seals each
datagram. The full layout is at the top of `wire/codec/snapshot.odin` and `wire/codec/input.odin`.

| Packet | Fields |
|---|---|
| Snapshot | tick 32 bits, input slack 8 bits (signed: the newest input tick the server received from the client, late or ahead ones too, minus tick, clamped to ±127; -128 before any input), baseline back-offset 6 bits (0 for a full snapshot), gap 4 bits (0 for none; else the tick the client applied just before the baseline is baseline - gap); per kind, 1 bit for no change, else the spawned, despawned and changed id sets (an id in both the despawned and spawned sets is a refresh; the changed ids go as a flag for each row the client holds where that is smaller than the ids), a field mask per spawned and changed id, with a gap whether the changed ids are extrapolated (for the kind, then for all of them or each), and the changed fields, quantized and delta coded |
| Input | ack 32 bits, applied mask 32 bits (bit i: the client applied tick ack - 1 - i), newest input tick 32 bits, count 3 bits; then the last count inputs, the oldest whole and each later one as a delta against the one before |

A client sends its last 3 input ticks in each packet by default (`redundancy` in
`codec.input_client_init`, 1 to 7), so a lost packet costs no input unless 3 in a row are lost.

A delta leaves out every kind and every field that has no change. What moves steadily costs the least:
its fields are coded against where its last two acked values lead, not against the last one (see
[Extrapolated deltas](#extrapolated-deltas)). The endpoint's packet format
(hello, refuse, data packets, fragments) is described at the top of `wire/endpoint/endpoint.odin` and
`wire/endpoint/channel.odin`.

## Constants

| Name | Value | Meaning |
|---|---|---|
| `codec.SNAP_RING` | 64 | ticks kept on both sides; the oldest baseline a delta can use |
| `codec.INPUT_RING` | 128 | input ticks the server keeps per client |
| `codec.SLACK_NONE` | -128 | a snapshot's slack before the server has any input from the client |
| `codec.CLOCK_SAMPLES` | 32 | snapshot arrival times the client clock measures jitter over |
| `codec.CLOCK_JUMP_AT` | 8 | ticks of slack error past which the clock jumps instead of dilating |
| `codec.CLOCK_JUMP` | 16 | the most ticks one jump skips or stalls |
| `codec.CLOCK_DILATE` | 0.05 | how much longer or shorter a tick runs while the slack is off |
| `endpoint.MAX_MESSAGE` | 64 KiB | the largest message; a snapshot never passes it, and what does not fit goes in later ticks |
| `codec.FLY` | 32 | snapshots in flight per client; the ack mask covers them, and one unacked this long brings a full snapshot |
| `transport.MTU_DEFAULT` | 1200 | the largest datagram |
| `Config.rx_slots` | 64 | datagrams one `recv_batch` takes; for `.Uring`, rounded up to a power of two, the buffers in its ring |
| `endpoint.FRAG_BYTES` | 1151 | message bytes one data packet carries |

## Ticks

The first captured tick is 1, and 0 means none. Ticks do not wrap: every comparison is a plain
u32 comparison.

**Tick limit.** The last tick is 2^32 - 1, which a server at 60 Hz reaches after about 2.2 years,
and one at 128 Hz after about 1.1. It is a tick like any other, and the last one:

- `server_tick` logs one error as it captures it. Every later call sends the queued messages,
  captures nothing and returns false, with no further error.
- A predicting client runs ahead of the server, so it gets there first. `client_frame` logs one
  error as it takes that tick's input, then runs no tick and captures no input.
- The connection stays up, and messages still arrive both ways. The state on both sides stands
  still. A snapshot lost in the last ticks is not sent again, so a client can end a few ticks behind.
- A client that joins in the last ticks gets a snapshot but may run no tick; one that joins after
  the end gets none.

Restart the server before then: a new one counts from 1, and a client that connects to it starts
over (`client_event`).

## Baselines and acks

The server keeps a view per client: per kind, which entities the client holds as of the newest
tick it acked, which of those hold a stale value, and which ids are in a packet whose fate is not
known yet. A snapshot at tick T is coded against that acked tick, and it lists, in this order and
while the client's budget lasts:

| Class | Ids | Coded as |
|---|---|---|
| leave | held, and no longer present or relevant | a despawn |
| enter | present and relevant, not held | a spawn, every field absolute |
| refresh | held, relevant and stale | a despawn plus a spawn on one id: every field, absolute, with no spawn or despawn event on the client |
| fresh | held, relevant, not stale, and changed since the acked tick | a delta against the acked tick's value, or the value extrapolated from it |

An id with a spawn or despawn in flight gets no other op until its fate is known, and an id whose
refresh or delta is in flight is not sent again until it changes once more, except an id the
client owns, which is repeated every tick until the change is acked (see `set_owned` below). The
client may hold the packet in flight, so a later delta against the acked tick also carries every
field that a refresh or delta still in flight carries, even one that came back to the acked tick's
value; the server keeps those fields per id until each packet's fate is known. Each class walks
one ring over every kind's ids, with a cursor per kind that never restarts and a turn that moves
to the kind where the budget ran out, so every candidate goes out within a bounded number of
ticks, and a lost spawn or despawn moves its cursor back and the turn to its kind so the retry
goes first.

The classes go in order: despawns, spawns, refreshes, deltas. A class gets only what the ones
before it leave of the budget, so the bound holds while the despawn and spawn rate stays below
the budget: then a stale id waits at most until the budget left over, summed over its wait,
covers one walk of the refresh ring (held ids times the largest entity size). Despawn and spawn
churn at or past the budget, such as a whole crowd entering view each tick, starves refreshes
and deltas for as long as it lasts. `snap_lag_classes` tests both sides: churn taking about 87%
of the budget keeps refreshes within the bound and still sends deltas; churn past it starves
them.

The client applies each snapshot onto its newest state, not onto a copy of the baseline: a delta
reads only its changed ids' old values, from the acked tick and, when it extrapolates, the tick the
client applied before that one. It applies an increasing run of the
packets it receives and acks the newest with a 32-bit mask of which of the 32 ticks before it
were applied. The server folds each packet's fate in tick order, the way the client applied it,
so its record of what the client holds stays exact under loss, duplication and reorder. A packet
the client refused as stale folds exactly as a lost one.

A packet goes at most 32 ticks (`codec.FLY`) without an ack. Past that, or when the client falls
`SNAP_RING` ticks behind, or at join, the server sends a full snapshot of what fits, on the
reliable channel, and no deltas until the client applies one. A bogus ack (for a tick the client
never got) is refused and counted; the client's next real one heals it. Acks ride on the input
packets, so a client sends one every tick, a spectator too.

The round trip must stay under 31 server ticks: 517 ms at 60 Hz, 242 ms at 128 Hz. At 31 or more
an ack comes back too late to count, the server takes every delta for lost and sends full snapshots
in their place, and clients fall up to 48 ticks behind.

A client whose newest acked snapshot, or whose connect while it acked none, is more than 10 s of
server ticks behind (`Netsync.ACK_LIMIT_S`) is dropped: logged as a warning, counted in
`Server.cut`, and the game's `on_event` gets its `.Disconnected` from inside `server_tick`, where it
may despawn, disconnect others or take in new ones. So a client that calls neither
`client_send_input` nor `client_frame` for 10 s loses its connection. The limit counts ticks: a
server that stands still drops nobody for it, and `tick_rate` in `server_init` must be the rate at
which the game calls `server_tick`. A dropped client may connect again.

Under loss an entity's value can lag the server's by about one round trip: a change whose packet
is lost or unacked is sent again only once its fate is known. Once the loss stops and the world
rests, the client converges to exactly the server's relevant entities and values.

### Extrapolated deltas

A value that changes at a steady rate is predicted from the two newest snapshots the server knows
the client applied: the acked tick, and the one before it. The delta then holds only the difference
from the prediction, which is 0 for steady motion. It needs no tag and no call. It applies to
quantized floats, wrapping angles, quaternions, enums and integers with a `min` and `max`; bools,
bit_sets, and floats and integers without a tag are always coded against the acked tick.

- The encoder picks per field, on a sample of the changed ids, whichever baseline leaves the
  shorter differences. A value that jitters around one place keeps the plain delta.
- Only an id whose value the client held exactly at both ticks is extrapolated. One that was stale,
  or had an op in flight, at the earlier tick gets the plain delta.
- The gap between the two ticks must be 15 or less. The first delta after a full snapshot has no
  earlier tick, so it extrapolates nothing.
- The gain shrinks as the round trip grows and as motion turns: most for constant velocity, little
  for a player who starts and stops every few ticks.
- The arithmetic is on the quantized integers, so both sides get the same prediction on any machine.

## Culling and budgets

By default every kind goes whole to every client, as fast as the 64 KiB message cap allows.
`server_interest` culls a kind: a client then gets only the entities near its view, in a group it
joined, or relevant to everyone. The relevant set comes from `wire/interest`, rebuilt each
`server_tick` from the kind's positions.

```odin
Netsync.server_init(&server, &cd, max_n[:], src[:], max_conns, tick_rate = 60)
Netsync.server_interest(&server, UNITS, 3, 100, max_groups = 16) // kind, dims, radius, groups
Netsync.set_positions_3d(&server, UNITS, positions) // [][3]f32 by id, read each tick

// per connection, after its Connected event
Netsync.set_view(&server, conn, UNITS, eye, exact = true)
Netsync.join_group(&server, conn, UNITS, team)
cap, ok := Netsync.set_budget(&server, &ep, conn, 6000) // bytes a second; 0 for none

// per entity
Netsync.group_add(&server, UNITS, team, id)
Netsync.set_always(&server, UNITS, flag_id, true)
```

| Call | Effect |
|---|---|
| `server_interest(s, kind, dims, radius, max_groups, max_relevant)` | culls the kind. `dims` is 2 or 3; `radius` is both the view radius and the grid's cell size; `max_relevant` (default 1024) caps a client's relevant set |
| `set_positions_2d`, `set_positions_3d` | the kind's id-indexed positions, read for present ids each tick; they must outlive the server |
| `set_view(s, conn, kind, pos, exact)` | puts the client's view at `pos` (z ignored in 2D). The client sees the 3×3 (or 3×3×3) cells around it; `exact` also drops what lies past the radius, at a cost of that neighbourhood's size per client |
| `clear_view` | takes the view away: groups and always-relevant entities only |
| `join_group`, `leave_group` | the client sees every entity of the group, or no longer |
| `group_add`, `group_remove` | puts an entity in a group, or takes it out. A group per client holds what it owns |
| `set_always(s, kind, id, on)` | the entity is relevant to every client, or no longer |
| `set_budget(s, e, conn, bytes_per_second)` | caps the client's snapshot bytes, with the endpoint's packet header and tag counted |

The grid is the default: each distinct view cell is built once, and the views in it copy it.
A client with no view, no groups and nothing always relevant gets none of a culled kind.

Each client's relevant set is a sorted list of ids, at most `max_relevant`. Past that every
always-relevant id stays in it, and the others take turns in the places left: a window that rotates
through them, a quarter of the window a tick, so every relevant id still comes round. The tick logs
an error, so raise the cap. With `max_relevant` always-relevant ids or more there is no place left
for the others: the always-relevant ids alone take turns, and the error names both counts. Views in
one grid cell share a rotation, which moves at the pace of the slowest of them. A client that connects
after `server_interest` tracks at most `2 × max_relevant` ids of the kind (those it holds, and those with a spawn or despawn
in flight); while that list is full no new id enters, and despawns free room. So a client's memory
and encode work follow its relevant set, not the kind's `max_n`. A group, and the always-relevant
set, hold at most `max_n` ids each.

A mark (`set_always`, `group_add`, `set_owned`) is the entity's, not the id's: set it once
`codec.server_spawn` has returned the id, in the same tick if you like. `server_tick` takes the marks
of despawned entities off, so the next entity with the id starts with none. A mark on an id that is
not spawned is refused and logged.

A kind whose hold cap is under 5% of `max_n` (`DENSE_MIN_PERCENT` in `wire/codec/view.odin`)
stores each client's set sparsely, a sorted list of ids with their flags, so its encode work
follows the ids held. At 5% and up it stores four bitsets over `max_n` and finds its candidates
a 64-bit word at a time, taking spawns off the relevant list when it averages under `RUN_IDS`
(8) ids a word. Games whose relevant sets really fill a 2–5% cap pay up to about 23% more encode
on the sparse layout than the dense one would cost. The pick is per kind at connect, and the
first client of each layout logs it once. The codec suite builds with
`-define:WIRE_CODEC_LAYOUT=sparse` or `=dense` to run every kind on one layout, and with
`-define:WIRE_CODEC_HELD=true` to send every changed set as flags over the held rows.

The budget is bytes a second, split over `tick_rate` ticks; what does not fit waits for later
ticks, oldest change first, and unspent credit carries over, so a small rate sends a fuller
packet every few ticks. The cap a packet never passes is the larger of the rate's share of a tick
and the floor: the header plus the largest single entity's ops. A rate below the floor is raised
to it, logged as a warning. `set_budget` returns the cap in bytes a tick.

A client's own entities (its avatar, its projectiles) go the tick they change, whatever the
budget: `Netsync.set_owned(s, conn, kind, id, on)` marks up to `OWNED_MAX` (8) ids of each kind.
An owned id is relevant even when the culled set lacks it, and its ops come out of a reserve the
rest of the packet cannot spend: budget, packet ids and room in the hold list. A packet trimmed to
the cap keeps them, so owned ops alone may pass the budget, though never the 64 KiB message cap;
the credit then goes below zero, at most one packet's worth, and later ticks pay it back. An owned
id's change is not sent once but every tick until the client acks it, so for one round trip after
its last change: a predicting client would otherwise take a snapshot that lacks the change,
because the packet with it was lost or is late, and correct its prediction to the old value. An id
the client predicts but does not own has no such repeat, and can still be corrected to an old
value for a round trip: mark the ids a client predicts as its own. A full snapshot in flight still
holds every op back, owned ones too, until it is acked or lost, and the full carries them.
`set_owned` refuses, logged as an error, an id that would break the reserve: a ninth of a kind, an
untracked id when the other tracked ids and the owned ones would pass the hold cap, or one that
would take the owned ops alone past half the message cap (`owned_bits` against `OWNED_BITS_MAX`).
Turning ownership off never fails. So every owned op goes; one that could not would count in
`Peer_Stats.owned_late` and `Stats.owned_late`, logged as an error.

### Despawned ids

A despawned id stays out of the free list while any client still holds it, and goes back once
the last holder acked its despawn or dropped. So `max_n` must also cover the ids clients still
hold; past that, spawn fails, logged.

A client that still holds an id 10 s of ticks after its despawn is sent a full snapshot, and no
delta until it acks one: that ack frees every despawned id it held. On a bad link this is one late
snapshot, and the client stays. It is logged and counted in `codec.Stats.held_late`. A client that
does not ack the full either is dropped by the 10 s ack limit. So no id is held past about 21 s,
however many clients misbehave: 10 s to the limit, up to 1 s until the check, which runs once a
second, and 10 s for the ack. That is the room `max_n` needs to survive a hostile client.

### Threads

`server_init`'s `workers` is the most threads `server_tick` uses (0, the default, for one per
core); each holds its own scratch, sized at init. A tick runs in two parallel steps on the
engine's worker pool, and the server ends each as one thread would leave it:

- **Interest.** A culled kind with more than 64 connection slots splits `interest.update` into
  three passes over ranges of the view bitset words, 64 views a word, one range per interest
  worker: cell owners build their neighbourhood's set; the other views in a cell copy it; then
  exact views filter and the always and group ids merge in. Each pass ends before the next
  starts. A kind with 64 slots or fewer updates on the main thread.
- **Acks and encodes.** The live clients split into ranges of at least 64 (`STEP_MIN`; a smaller
  range costs more in the pool than it saves). Each range folds its clients' acks and encodes
  their packets on one `codec.Worker`, which writes only that range's peers and a log of its hold
  count changes. The main thread then replays the logs in range order and sends the packets.

In a [server without Godot](#a-server-without-godot) there is no pool, and one thread does every
range in order.

A game that drives `wire/codec` itself gets the same split from `codec.worker_init`,
`codec.server_step_range(s, peers, acks, wk)` on each thread, and `codec.worker_replay(s, wk)`
for each worker on the main thread, in range order. `server_step_range` returns false when a
packet buffer or the log could not grow: `wk.failed` is the index of the peer it stopped at, and
the tick should send nothing. `interest.update_begin`, `update_build_range`, `update_copy_range`,
`update_finish_range` and `update_end` are the interest passes, with an `interest.Worker` per
range.

`wire/bench view-par` steps 4096 clients over 100,000 entities, each client holding at most 2048
(tick ms, p99 in brackets, default layout, one run on a 16-thread host):

| Workers | Grid views | Exact views |
|---|---|---|
| 1 | 29.49 (35.55) | 21.38 (23.54) |
| 8 | 7.21 (7.92) | 5.61 (6.65) |
| 16 | 6.86 (11.96) | 5.26 (6.84) |

Gains flatten past 8 workers; the cause is not measured.

## Memory

All memory is allocated when the endpoint and the snapshot open: the game's `#soa` slices are `max_n`
slots from the start. Three things allocate later: `set_budget` makes the connection's in-flight lists
again, a worker's log of hold changes grows when a tick outruns it, and `server_clip` makes the
clip's buffer.

| Part | Bytes |
|---|---|
| Channels, per connection | `chunks_per_conn × FRAG_BYTES` + `chunks_per_conn × 2` + `sent_packets × 88`, plus `2 × 256 × 144` for each `.Reliable` channel |
| All connections | that, plus 64, times `max_conns`; plus a record of about 13 KiB per connection (its handshake state, keys, and the hello payload it holds while pending) |
| Connect tokens (`Config.tokens`) | 200 bytes per connection, and 16 for each of `token_table` used tokens (at least 1024) |
| UDP receive pool | `rx_slots × MTU_MAX` (1472), or `rx_slots × GRO_SLOT_BYTES` (64 KiB) with GRO on |
| io_uring receive pool (`.Uring`) | `nbufs × stride`: `nbufs` is `rx_slots` rounded up to a power of two, and `stride` is `URING_HDR` (112) plus the UDP slot, rounded up to 64; plus a 16-byte buffer-ring entry per buffer, the ring (4 submissions, `2 × nbufs` completions), and `nbufs` Datagram views (`× GSO_MAX_SEGMENTS` with GRO on) |
| Snapshot ring | `SNAP_RING × max_n × slot bytes` per kind on each side, plus one more snapshot (two on the client) and 24 bytes per id of bitsets, ranks, ids and masks; plus one `MAX_MESSAGE` buffer on the server |
| Inputs | `INPUT_RING × (input slot bytes + 8)` per connection on the server |
| Client clock | a `codec.Clock`, about 400 bytes, on a predicting client |
| Prediction | `PRED_RING` (64) input rows; per predicted kind `PRED_RING × max_pred` slots, two blocks of `max_n` slots, and `2 × max_pred` smoothing offsets of 4 bytes per float (16 per quaternion), plus about 1.3 KiB of ids and masks per kind |
| Views, per connection | `codec.peer_memory`: per kind 5 bytes per id it may track (`2 × max_relevant` for a culled kind, else `max_n`), or 5 bits per id of `max_n` when that cap is at least 5% of `max_n`, plus the ids in flight: `FLY × 4` bytes for each of `cap / 20` ids, where `cap` is the budget in bits a tick (with no budget, `MAX_MESSAGE × 8 / 20`, at most the kinds' `max_n` in all; 3.4 MB at 100k entities), plus 40 bytes per kind for its owned ids |
| Views, per server | `codec.view_memory`: about 18 bytes per id: 2 of hold count, a bit for a despawned id still held, and 16 for the 128 bitsets (two per ring tick) of what changed; plus the encode scratch of the main thread |
| Encode scratch, main thread and each worker | about 30 bytes and two rows per id: 21 bytes to find and order a packet's ops, the rest to join owned ids into a relevant set and to compare rows |
| Workers, each | the encode scratch, plus 24 bytes and 4 per field for each id, and one `MAX_MESSAGE` buffer. There are `workers` of them, one per core by default |
| Interest, per culled kind | per connection, 4 bytes per id of `max_relevant` for its set and a bitset of its groups; per group and for the always-relevant set, 4 bytes per id of `max_n`; per entity, 20 bytes of cell order and merge space, and the cell table |
| Short-form tags (`.Encrypted`) | 4 KiB per connection: the first 4 tag bytes for each of the 1024 seqs of the replay window, cleared when a connection opens in the slot and kept across a rekey |
| Watch (`wire:watch`), per player | 1952 bytes at 60 ticks a second |
| Log (`server_log_start`) | `world_bytes` (16 MiB by default); per tick kept and per connection, the input row, 4 bytes and 2 bits; 28 bytes more per tick; one more view and a packet buffer the size of a full snapshot |
| Clip being cut | 256 KiB, or the largest snapshot if that is more; plus the note and an input row |
| Messages, per connection | a `Msg_Conn`, 2880 bytes (two batches of buffer, its log and counters) |
| Messages, per side | one Inbox: `MSG_BATCH_MAX × stride` (the `Msg` union's size), the codec's arena bound, and 64 KiB plus 8 for a lone large message |

At the defaults (`chunks_per_conn` 128, `sent_packets` 512, Netsync's four channels, two of them
reliable) a connection costs about 345 KiB, plus 4 KiB of short-form tags with `.Encrypted`, so
64 connections cost about 21.8 MiB (the tags 256 KiB of it). A server of 100,000 entities with 4
fields and 16-byte rows holds 122 MB, 102 MB of it the snapshot ring, and 10.3 MB more for each worker:
165 MB on 16 threads. A worker's pages that no tick has written yet are reserved, not resident. With GRO on, the default 64 receive
slots cost 4 MiB, against 75 KiB without it. `.Uring` at the default 64 slots and 1200-byte MTU
costs 64 × 1344 = 84 KiB of pool. The kernel's own socket buffers come on top:
`sock_buf`, 4 MiB by default, capped at `net.core.rmem_max` and `wmem_max`. Past the cap the
transport tries `SO_RCVBUFFORCE` (it needs `CAP_NET_ADMIN`), and a `sock_buf` set in the
config that the kernel still caps logs a warning with the size granted. `transport.kernel_queue`
reads the queue as the kernel counts it: its drops, the bytes queued and the limit.

A server that drains once a tick must queue a whole tick of arrivals while it sleeps. The kernel
charges each queued datagram its truesize, not its payload: 960 bytes for a 100-byte datagram on
loopback here. Its limit is twice `sock_buf`. So the `sock_buf` that drops nothing is

    sock_buf = arrivals per second × tick length × truesize × 1.25 / 2

with 25% headroom. 1024 clients at 30 datagrams a second each at 60 Hz need 1024 × 30 / 60 × 960 ×
1.25 / 2 = 300 KiB, under the default.

## Loss

The example suite's conditioner drops, duplicates and delays each datagram on its own, so a
message of k fragments survives loss p with probability (1 - p)^k. Under heavy loss, deltas grow
as the acked baseline ages, which gives them more fragments, and fewer of them arrive. For 512
entities at 50% loss, a late joiner joins on its first full snapshot, 34 ticks after it connects.
It then applies 131 of 300 ticks: quantized deltas are small enough to fit few fragments, where
stage 1's bit-exact deltas let only 11 of 300 through. It converges once the loss stops.

The handshake retries from 250 ms and gives up after 5 s, so it may not finish at 50% loss. The
late-joiner test connects with loss off, then turns it on.

## Speed

`demos/project/netsync/netsync_check.gd` syncs the same entities, moved the same way from one seed,
with 10% of entities moving each tick, for 90 ticks. A is a `MultiplayerSynchronizer` per entity
with `position` in on-change mode, over ENet on 127.0.0.1. B is GDScript that packs each tick's
changed positions into a `PackedByteArray` and sends it reliable over ENet. C is this module over
UDP on 127.0.0.1, and D is this module over the in-process ring. C and D carry positions in 1 cm
steps (`min=-4096,max=4096,q=0.01`); the moves are whole units, so every client ends equal to the
server, bit for bit. Bytes are what both hosts put on the wire, and sync time is polling and
packing per tick, not the moves (4.9-dev, one run):

| Entities | Approach | Bytes per tick | KB/s at 30 Hz | Sync µs per tick |
|---|---|---|---|---|
| 256 | A MultiplayerSynchronizer | 895 | 26.8 | 67.3 |
| 256 | B GDScript | 479 | 14.4 | 22.3 |
| 256 | C UDP, encrypted | 195 | 5.9 | 14.4 |
| 256 | C UDP, plaintext | 195 | 5.9 | 13.0 |
| 256 | D ring, encrypted | 195 | 5.9 | 7.1 |
| 256 | D ring, plaintext | 179 | 5.4 | 6.2 |
| 1024 | A MultiplayerSynchronizer | 2291 | 68.7 | 187.1 |
| 1024 | B GDScript | 2624 | 78.7 | 61.2 |
| 1024 | C UDP, encrypted | 537 | 16.1 | 28.7 |
| 1024 | C UDP, plaintext | 536 | 16.1 | 27.6 |
| 1024 | D ring, encrypted | 537 | 16.1 | 21.5 |
| 1024 | D ring, plaintext | 520 | 15.6 | 20.4 |

The generated codec and the short header cut C's bytes to 37% of stage 1's bit-exact rows at 256
entities and to about a third at 1024 (524 and 1688 bytes encrypted). The header and the 8-byte
tag alone took 55 bytes a tick off the encrypted rows (250 and 592 bytes before), and 36 to 39 off
ring plaintext. UDP plaintext sends the 9-byte long form (no tag to tell a stale short seq from a
fresh one), 7 bytes a packet more than the 2-byte form it used before: 14 bytes a tick, level with
the encrypted rows. Sync time rose: 14.4 against 11.8 µs at 256 encrypted over UDP, 28.7 against 20.0 at
1024: the codec quantizes every field on
capture and checks every field on apply, where stage 1 compared and copied bytes.

Stage 1, bit-exact rows over `wire`, from the same check:

| Entities | Approach | Bytes per tick | Sync µs per tick |
|---|---|---|---|
| 256 | C UDP, encrypted | 524 | 11.8 |
| 256 | C UDP, plaintext | 492 | 9.4 |
| 256 | D ring, encrypted | 524 | 5.0 |
| 256 | D ring, plaintext | 492 | 2.7 |
| 1024 | C UDP, encrypted | 1688 | 20.0 |
| 1024 | C UDP, plaintext | 1639 | 15.9 |
| 1024 | D ring, encrypted | 1688 | 11.1 |
| 1024 | D ring, plaintext | 1639 | 6.4 |

Before the move to `wire`, C ran over a raw `ENetConnection`. That baseline, from the same check:

| Entities | Approach | Bytes per tick | Sync µs per tick |
|---|---|---|---|
| 256 | A MultiplayerSynchronizer | 897 | 66.8 |
| 256 | B GDScript | 479 | 23.6 |
| 256 | C over ENet | 428 | 10.7 |
| 1024 | A MultiplayerSynchronizer | 2487 | 216.2 |
| 1024 | B GDScript | 2624 | 60.9 |
| 1024 | C over ENet | 1554 | 17.2 |

With the codec, C puts 54 to 66% fewer bytes on the wire than it did over ENet; the encryption
tag accounts for the gap between plaintext and encrypted, and encrypted UDP is the only one of
them that authenticates the server and hides the packets.

In stage 1, encryption was most of the cost: on the ring, ChaCha20-Poly1305 was about 46% of the
sync time at 256 entities and 42% at 1024. In the wire benchmark below it
is about 97% of the cost of an endpoint message on the ring. Building with `-microarch:x86-64-v3`
does not change this. AES-256-GCM, which `.Auto` picks on a CPU with AES-NI, raises encrypted
endpoint throughput 2.5 times on the ring and 2.3 times over UDP with GSO and GRO.

### Benchmarks

```sh
odin run wire/bench -o:speed -out:tmp/wire_bench && rm tmp/wire_bench
```

Measured on an AMD Ryzen 7 7700X (AES-NI and PCLMULQDQ), Linux, Odin with `-o:speed` and the
default microarchitecture.

Seal, one packet body after a real handshake, in ns per packet:

| Bytes | ChaCha20-Poly1305 | AES-256-GCM |
|---|---|---|
| 64 | 364 | 142 |
| 256 | 451 | 180 |
| 1200 | 1091 | 402 |

Transport, 1200-byte datagrams on loopback:

| Mode | k datagrams/s | Gbit/s |
|---|---|---|
| UDP | 522 | 5.0 |
| UDP, GSO | 1774 | 17.0 |
| UDP, GRO | 518 | 5.0 |
| UDP, GSO and GRO | 6531 | 62.7 |
| Ring (no payload copy) | 165,000 | |

Endpoint, 1100-byte messages on an `.Unreliable` channel:

| Mode | k messages/s |
|---|---|
| UDP, ChaCha20-Poly1305 | 239 |
| UDP, AES-256-GCM | 355 |
| UDP, plaintext | 504 |
| UDP with GSO and GRO, ChaCha20-Poly1305 | 412 |
| UDP with GSO and GRO, AES-256-GCM | 940 |
| UDP with GSO and GRO, plaintext | 4262 |
| Ring, ChaCha20-Poly1305 | 439 |
| Ring, AES-256-GCM | 1123 |
| Ring, plaintext | 16618 |

The tables measure the default 16-byte tags; the bench also runs each cipher at tag 8. An AES
tag-8 seal costs the same as tag 16 (core's AES-GCM, its tag cut). An AES tag-8 open checks the
tag before it decrypts, so it runs GHASH and CTR as two passes where core's full-tag open fuses
them: about 20 ns faster than a tag-16 open at 64 bytes and about 100 ns slower at 1100 bytes.

The 1-byte header costs the in-process ring plaintext row about 4% against the 9-byte header it
replaced (about 40 more instructions per packet to place the seq). That row does no crypto and no
system calls, so the header work is all it measures; every encrypted and UDP row is unchanged.

Snapshot, `Bench_Unit` (`wire/bench/types.odin`: a position at 1 cm steps, hp at 0.1, a kind
byte and a bool), 10% moving, shuffle on, in ns per entity. Delta bytes are for the tick's packet:

| Entities | Full bytes | Full encode | Full apply | Delta bytes | Delta encode | Delta apply |
|---|---|---|---|---|---|---|
| 256 | 2470 | 11.94 | 19.51 | 93 | 5.04 | 4.99 |
| 1024 | 9862 | 10.79 | 18.37 | 305 | 3.47 | 3.06 |
| 3000 | 29018 | 10.68 | 18.40 | 890 | 3.20 | 2.77 |

Stage 1 sent the same entities as 20-byte rows:

| Entities | Full bytes | Full encode | Full apply | Delta bytes | Delta encode | Delta apply |
|---|---|---|---|---|---|---|
| 256 | 5148 | 1.39 | 1.60 | 666 | 5.40 | 3.59 |
| 1024 | 20508 | 0.54 | 0.79 | 2327 | 4.49 | 2.42 |
| 3000 | 60028 | 0.34 | 0.65 | 6767 | 4.33 | 2.30 |

The codec's deltas are 7 to 8 times smaller and encode faster. The bench prints stage 1's delta
encode for comparison only, since absolute times do not carry across machines; it fails if shuffle
on delta encodes more than 10% slower than shuffle off in the same run. Full snapshots are half the bytes but quantize and pack every field, so they
cost about 11 ns to encode and 18 ns to apply per entity, against stage 1's copies; a client takes
one when it joins or falls out of the ring. Delta apply costs 0.5 to 1.4 ns more per entity, for
its field checks. The shuffle (`--no-shuffle` against the default) costs within run-to-run noise.

Messages (`wire/bench/messages.odin`), in ns a message and bytes a message, batches of 1 KiB.
`Bench_Purchase` is an item (0 to 4095) and a count (1 to 64); `Bench_World` is 50 entities of a
position at 1 cm steps, hp at 0.1, a team enum and a bool. Times are the medians of 5 interleaved
runs:

| Encoder | Purchase encode | Purchase decode | Purchase bytes | World encode | World decode | World bytes |
|---|---|---|---|---|---|---|
| Generated codec | 6.1 | 5.4 | 2.5 | 293.7 | 202.7 | 482.5 |
| LEB128 of the quantized steps | 1.8 | 2.1 | 4.0 | 336.6 | 227.8 | 650.1 |
| LEB128, raw floats | 1.6 | 2.1 | 4.0 | 54.8 | 69.8 | 902.0 |
| Hand-packed, raw floats | 1.1 | 1.5 | 4.0 | 54.7 | 69.2 | 902.0 |

LEB128 of the quantized steps checks and clamps as the codec does, so it is the fair comparison;
the bench fails if the codec takes more bytes than LEB128, or if its World encode or decode median
is slower. The raw-float rows do no checks and send floats whole. A Purchase is a few ns either
way: the codec's cost there is its framing and id bits, and it is 1.5 bytes smaller. A World
message is about half a batch, so about half of them run past a batch's end and split it in place.

`.Uring` against `.Udp`, from one run (`wire/bench`'s transport, endpoint and uring rows), so the
two columns compare; the tables above come from an earlier, faster run of the same machine:

| Mode | `.Udp` | `.Uring` |
|---|---|---|
| Transport, k datagrams/s | 454 | 441 |
| Transport with GSO and GRO, k datagrams/s | 5445 | 5419 |
| Endpoint, ChaCha20-Poly1305, k messages/s | 206 | 206 |
| Endpoint with GSO and GRO, ChaCha20-Poly1305, k messages/s | 360 | 352 |
| Endpoint, ChaCha20-Poly1305 tag 8, k messages/s | 193 | 201 |

Those rows pair one sender with one receiver on loopback, so the send side's syscalls dominate and
the backends land within run-to-run noise. The receive gate (`wire/bench uring`) measures what the
backend changes: two servers, one `.Udp` and one under test, take the same traffic from `n`
`.Udp` clients in alternating rounds, and each round times only the server's drain and its reply
`send_batch`. Medians of 5 runs, in ns a datagram:

| n | rx_slots | Server | Receive | Send | Drops | Rearms |
|---|---|---|---|---|---|---|
| 64 | 64 | `.Udp` against `.Udp` | 320.9 / 316.9 (-1.3%) | 2084.9 / 2076.1 (-0.4%) | 0 | 0 |
| 64 | 64 | `.Udp` against `.Uring` | 307.9 / 268.7 (-12.7%) | 2061.2 / 2089.1 (+1.4%) | 0 | 7805 |
| 256 | 64 | `.Udp` against `.Udp` | 327.6 / 331.9 (+1.3%) | 2033.1 / 2030.7 (-0.1%) | 0 | 0 |
| 256 | 64 | `.Udp` against `.Uring` | 299.4 / 247.1 (-17.5%) | 1858.2 / 1852.4 (-0.3%) | 0 | 19995 |
| 1024 | 64 | `.Udp` against `.Udp` | 307.7 / 307.2 (-0.1%) | 1940.1 / 1941.9 (+0.1%) | 0 | 0 |
| 1024 | 64 | `.Udp` against `.Uring` | 314.4 / 262.9 (-16.4%) | 2045.5 / 2046.5 (+0.1%) | 0 | 79995 |
| 1024 | 256 | `.Udp` against `.Uring` | 328.2 / 278.9 (-15.0%) | 2082.9 / 2086.7 (+0.2%) | 0 | 19995 |
| 1024 | 1024 | `.Udp` against `.Uring` | 355.1 / 313.2 (-11.8%) | 1958.9 / 2001.2 (+2.2%) | 0 | 0 |

The `.Udp` against `.Udp` rows are the noise floor: the second server runs up to about 2% off the
first, either way. The bench fails if `.Uring` receives slower than `.Udp` or drops more at any
`n` with the default 64 slots; the send column is reported only, since both backends send through
the same `sendmmsg`. A rearm is the multishot receive ending when the provided buffers run out
(`nobufs`) and being submitted again. Even with the rearms, 64 slots receive faster than the
`recvmmsg` they replace. 1024 slots end the rearms but spend 1.3 MiB of pool and show no stable
gain over 64: their receive p99 against `.Udp` has ranged from 17% worse to 7.4% better across
four runs, so 64 stays the default.

Each row also reports the tail of its rounds' ns a datagram, pooled over the 5 runs; each run takes at least
1000 rounds (`100000 / n`, so 1562 at `n` 64), so a p99 never rests on a handful. With the
default 64 slots, at every `n`, the gate holds `.Uring`'s receive p99 to no more than `.Udp`'s plus
an allowance: the gap between the two servers' pooled p99 in the `.Udp` against `.Udp` row at
the same `n`, or 3% of `.Udp`'s p99, whichever is larger. A sleep of 30 µs on every 64th `.Uring`
receive, added for the check and removed, trips all three gated rows (receive p99 up 42 to 241%)
while the medians still pass. Every gate compares the two servers within the same run, never
against a time from another machine. A gated row that fails, on its median, drops or p99, runs once
more under the same bound and the gate takes the rerun, so one noisy run does not fail the bench
and a regression fails both; the log prints both attempts. The send tail and the rows
with more slots are reported only. The bench runs every row, prints each failed gate at the end,
and exits nonzero if any failed:

| n | rx_slots | Receive p99 | Allowance | Receive p99.9 | Receive max | Send p99 | Send p99.9 | Send max |
|---|---|---|---|---|---|---|---|---|
| 64 | 64 | 402.3 / 363.0 | +12.1 | 3679.0 / 6358.7 | 8731.1 / 19130.9 | 5194.4 / 5479.7 | 12580.6 / 18057.1 | 30572.7 / 28489.0 |
| 256 | 64 | 396.0 / 352.8 | +16.3 | 750.8 / 630.3 | 2506.9 / 4344.8 | 2457.3 / 2422.6 | 4496.9 / 3576.9 | 9069.7 / 8753.9 |
| 1024 | 64 | 479.0 / 417.7 | +14.4 | 710.6 / 631.9 | 2358.8 / 872.2 | 2765.7 / 2788.7 | 3435.3 / 4108.1 | 5961.7 / 7447.5 |
| 1024 | 256 | 519.6 / 469.4 | report | 656.7 / 605.6 | 2203.8 / 961.9 | 2853.5 / 2876.0 | 3661.8 / 3743.8 | 5352.7 / 7039.9 |
| 1024 | 1024 | 645.3 / 633.8 | report | 986.5 / 945.6 | 1579.2 / 2159.3 | 3530.8 / 3559.6 | 4408.3 / 4708.9 | 5080.4 / 6210.1 |

Each cell is `.Udp` / `.Uring`. With 64 slots `.Uring`'s receive p99 is lower at every `n`, by 9.8
to 12.8%; its send p99 sits within 5.5% of `.Udp`'s, as the `.Udp` against `.Udp` rows do (+5.6% at
`n` 64). The p99.9 and max columns rest on a handful of rounds and swing either way from run to
run, so they are reported only. The largest outliers, the 19 µs receive and 30 µs send maxima at
`n` 64, are single rounds preempted on a desktop host and land on either backend.

Zero-copy send (`IORING_OP_SEND_ZC` on the same ring) was measured against `sendmmsg` and dropped:
on loopback it ran 27 to 32% slower, at 2468 and 2582 ns a 1200-byte datagram against 1856 to
1996, and 411 and 428 ns a datagram in a 64 KiB GSO batch against 314 to 336. Each send completes
twice (the result, then the buffer's release), and loopback copies the payload anyway, so the
notification is pure cost there.

The flood gate (`wire/bench flood`) sends more than a server can take: 1024 `.Udp` clients
split over 4 threads for 1 s, or one client sending datagrams back to back, into one server with
64 slots. After the load it drains the queue (the recovery time, to its last datagram), then every
client sends one datagram, and all must arrive. On every row the datagrams lost match the kernel's
drop count exactly. The bench runs every row, prints each failed gate at the end and exits nonzero
if any failed. Medians of 3 runs, each cell `.Udp` / `.Uring`:

| Load | Sent | Received | Drops | Drain, ns a datagram | Recovery, ms | Gate |
|---|---|---|---|---|---|---|
| Continuous, full rate | 2027520 / 1968128 | 100% / 100% | 0 / 0 | 416.7 / 406.6 | 1.31 / 1.50 | drops |
| 60 Hz, full rate | 1943552 / 1945600 | 84.1% / 57.2% | 309227 / 833135 | 381.0 / 316.6 | 4.39 / 3.47 | drain |
| 60 Hz, full rate, `sock_buf` asked for a tick | 1828864 / 1898496 | 79.8% / 57.8% | 369386 / 800519 | 392.4 / 325.7 | 4.74 / 3.28 | report |
| 60 Hz, paced, every sender's tick at once | 424784 / 423408 | 98.8% / 99.7% | 3233 / 202 | 359.2 / 296.8 | 2.11 / 1.90 | report |
| 60 Hz, paced in 1 ms steps | 419408 / 419408 | 100% / 100% | 0 / 0 | 323.8 / 297.7 | 1.72 / 1.94 | no drops |
| One source burst, 65536 | 65536 / 65536 | 99.2% / 99.3% | 502 / 437 | 400.5 / 290.5 | 1.55 / 1.44 | drain |
| One source burst, sized to the queue | 6990 / 6990 | 100% / 100% | 0 / 0 | 1420.0 / 1000.0 | 3.78 / 2.96 | no drops |

The continuous row gates on `.Uring` dropping no more than `.Udp`. At 60 Hz the server empties
the queue each tick, then sleeps to the next one, and its drops reward the slower drainer. With
arrivals at r_a and draining at r_d, a tick that starts with Q0 queued drains for Q0 / (r_d - r_a)
and takes Q0 × r_d / (r_d - r_a) datagrams. A faster drain empties the queue sooner and sleeps
longer, so more of the tick's arrivals overflow the socket buffer while it sleeps. That row's drops
are reported only; it gates on the drain, and `.Uring` drains 17% faster. The 65536-datagram burst
is the same case: one tick of its arrivals, about 8100, barely fits the 8738 the queue holds, so
it too gates on the drain and reports the drops.

The full-rate sized row asks `sock_buf` for one tick of arrivals plus 25% by the formula under
Memory, at the rate the row before measured (1.94 M datagrams a second, far past any real
server's): 39 MB of queue. This host's `net.core.rmem_max` is 4 MiB, so the kernel grants an
8 MiB queue and the row is a synthetic overload, reported with the cap. The paced rows turn the
formula around: they send at the rate whose tick plus 25% fits the queue the kernel granted
(419430 datagrams a second, 1747 a tick from each of 4 senders). Metered out in 1 ms steps, the
steady arrivals of many clients in free phase that the formula models, both backends drop nothing,
and that row is gated. When every sender instead sends its tick at once, all in phase, two bursts
can land between drains and both backends drop; that row is reported only. The sized burst is
shrunk until the granted queue holds it with 25% to spare (6990 datagrams), and both backends must
drop nothing. The drain time counts every receive call, the empty polls between ticks included,
a fixed cost that 6990 datagrams spread thin.

Prediction (`wbench predict`), one client predicting n_pred owned ships (position, rotation and
velocity, smoothed) against an in-process server. The snapshot of each server tick is applied at
once while the client runs D ticks ahead, so each reconcile compares the row D ticks back. In µs,
the median per call:

| n_pred | D | `predict_tick` | `predict_reconcile`, clean | `predict_reconcile`, mispredict |
|---|---|---|---|---|
| 1 | 4 | 0.41 | 0.35 | 0.82 |
| 1 | 16 | 0.41 | 0.35 | 1.97 |
| 1 | 62 | 0.41 | 0.34 | 6.45 |
| 8 | 4 | 0.73 | 0.53 | 2.45 |
| 8 | 16 | 0.73 | 0.53 | 7.24 |
| 8 | 62 | 0.74 | 0.53 | 25.7 |
| 64 | 4 | 4.71 | 1.99 | 21.4 |
| 64 | 16 | 4.73 | 1.98 | 73.3 |
| 64 | 62 | 4.72 | 2.00 | 277 |

Clean: both sides step the ships the same, and every reconcile compares equal. Mispredict: the
server nudges every owned ship each tick, so every reconcile rolls back, folds the correction into
the offsets and replays D ticks. Each replayed tick costs about what a live tick does (the game's
step plus the capture), so a misprediction costs about D live ticks. The run gates on each row's
reconciles being the kind it names: 600 checks with no misprediction when clean, and 600
mispredictions replaying 600 × D ticks otherwise.

## Roadmap

1. Done: `wire` (UDP and ring transports, Noise endpoint, channels, snapshot) and `godot/Netsync`.
2. Done: the generated codec (`tools/codecgen`): quantization, bit packing, id-based spawns and despawns, inputs with the ack, and a per-build shuffle of the packet layout.
3. Done: the io_uring transport (`.Uring`).
4. Done: replication with interest culling: each client gets only the entities it may see, so hidden information never reaches it.
5. Done: client prediction and reconciliation, with a clock that keeps the inputs on time and smoothed corrections.
6. Done: bot detection that flags players rather than banning them (`wire:watch`), and clips of what they did (`wire:replay`).
7. Done: connect tokens from a login server (`wire:token`), NAT traversal (`wire:meet`), and graphs and recordings of the traffic (`wire:inspect`).
