# Snapshot sync

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

Two packages do the work. `wire/` is plain Odin with no Godot in it: a transport (Linux UDP with
`sendmmsg`/`recvmmsg`, GSO and GRO, or an in-process ring), an endpoint with Noise handshakes,
channels and fragments, and the snapshot codec. `godot/Netsync` is the Godot side: columns
described by a `godot.Pod`, wire's log messages turned into engine errors, and the frame loop that
ties a snapshot to an endpoint's channels.

Once a tick the server captures its columns into a ring. For each client it encodes a delta
against the newest tick that client acked. Each client checks a whole packet before it changes
anything, then applies it and acks. A column is a `[dynamic]` of pod elements, described the same
way as for [save and load](saveload.md#pod-structs).

Stage 1 is bit-exact: an element goes on the wire when any of its bytes differ from the baseline's,
and the client ends up with the server's bytes. Quantization (fewer bits per float) comes in stage 2.

## Building

The `godot` package never imports `wire`, so a project that does not import `godot/Netsync` needs
nothing new. A project that does builds with the `wire` collection:

```sh
odin build src -build-mode:dynamic -collection:wire=<godot-odin>/wire ...
```

`odin test wire -o:speed` runs wire's own tests. The example's `build.sh` runs them before the suite.

## Columns and schemas

```odin
import "<godot-odin>/godot/Netsync" // next to the godot import
import wire "wire:."

cols := []Netsync.Pod_Column{
	Netsync.column("pos", &pos, godot.pod_vector3),
	Netsync.column("units", &units, unit_pod), // from tools/odin_podgen.py
}
schema: Netsync.Schema
ok := Netsync.schema_init(&schema, cols)
defer Netsync.schema_destroy(&schema)
```

`schema_init` checks the columns: each name is unique and non-empty, each layout parses, and there
are at most `wire.SNAP_MAX_COLUMNS`. It hashes names and layouts into the schema hash, which every
packet and ack carries. A client whose schema differs refuses every packet, and the server refuses
its acks. A client builds its own schema from its own columns, in the same order.

The client checks every bool, enum and padding byte the pod describes before it applies a packet,
so a packet can never write a bool that is not 0 or 1, or an enum value the type lacks.

Every column has the same entity count n, the length of its `[dynamic]`. When n grows, the
elements past the baseline's count are always sent. When n shrinks, the client drops the trailing
elements.

## Endpoints

One `wire.Endpoint` per side carries the snapshot. Pass `Netsync.CHANNELS[:]` as its channels, or
start a longer list with those two: `CHANNEL_FULL` (0, `.Reliable`) and `CHANNEL_DELTA` (1,
`.Sequenced`).

```odin
cfg := wire.Endpoint_Config {
	security   = .Encrypted,
	build_hash = GAME_BUILD, // a u64 the game picks: its protocol and build
	channels   = Netsync.CHANNELS[:],
	max_conns  = 64,
	on_event   = server_events,
	user       = game,
}
cfg.transport.log = Netsync.engine_log
cfg.transport.backend, cfg.transport.bind = .Udp, wire.addr4(0, 0, 0, 0, 7777)
cfg.role, cfg.keypair = .Server, server_keypair // the client sets .Client and server_public
wire.endpoint_open(&endpoint, cfg)
```

A server holds a welcomed connection as pending until the first authenticated data packet from
the client, which the client sends as soon as it reads the welcome. Anyone with the server's public
key can forge a valid hello from a spoofed address, so a pending slot emits no `Connected` event
and expires after 5 s. Once half of `max_conns` are pending, a hello must echo a cookie first,
which a spoofer cannot do. With no slot free, a hello takes the oldest pending slot, never a
confirmed one.

`build_hash` goes in every hello and, when encrypted, into the Noise prologue. A server refuses a
client whose hash differs, and both sides log an error naming both hashes. Bump it whenever the
schema, the channel list or anything else on the wire changes.

`security` is one of two modes, and both sides must pick the same one:

- `.Encrypted` runs a Noise NK handshake (X25519, BLAKE2s) against the server's static key, then
  seals every packet with the cipher the two sides agreed on (see Ciphers below). The client knows the server's public key
  beforehand, so nobody in the middle can pose as the server. Make the pair once with
  `wire.keypair_generate`. **The server's private key never goes in a client build.** Clients ship
  only `Keypair.public`. Anyone who has the private half can pose as your server.
- `.Plaintext` skips the handshake and the encryption. **It protects nothing: anyone on the path
  can read packets, inject them, and take over a connection.** Use it only in-process (the ring
  transport), on a LAN you control, or between trusted hosts, such as a server and a relay inside
  one data center.

### Ciphers

`cipher` picks the AEAD for `.Encrypted`. `.Plaintext` ignores it.

- `.ChaCha` is ChaCha20-Poly1305 (Noise_NK_25519_ChaChaPoly_BLAKE2s). It runs at the same speed on
  every CPU.
- `.AES_GCM` is AES-256-GCM (Noise_NK_25519_AESGCM_BLAKE2s). It is 2.2 to 2.7 times faster to seal
  on a CPU with AES-NI and PCLMULQDQ, and far slower without them, because software AES is slow and
  must run in constant time.
- `.Auto`, the default, offers AES-256-GCM when this CPU has the hardware and ChaCha20-Poly1305
  when it does not. It is resolved at every `endpoint_open` and logged once per process.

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
handshake still authenticates the server. Pin `.AES_GCM` on both sides to rule it out.

The welcome echoes the cipher. A client drops a welcome whose echo differs from its offer, counts
it in `bad_cipher`, and keeps waiting for the real one.

### Compatibility

Wire version 2 added the cipher byte (header byte 3). A version 1 peer is refused for its version
and logged on both sides; neither side tries to read its packets.

## A tick

Server: route events to `server_event`, then call `server_tick` once a tick and flush.

```odin
server: Netsync.Server
Netsync.server_init(&server, &schema, max_entities, max_conns)
defer Netsync.server_destroy(&server)

server_events :: proc(user: rawptr, e: ^wire.Endpoint, ev: wire.Event) {
	if Netsync.server_event(&game(user).server, ev) { return } // connects, disconnects, acks
	// the game's own events
}

// each tick
wire.endpoint_poll(&endpoint, now_ns)
Netsync.server_tick(&server, &endpoint, now_ns) // capture, then a full or a delta to each client
wire.endpoint_flush(&endpoint, now_ns)
```

Client: route events to `client_event`, which applies a snapshot and sends the ack.

```odin
client: Netsync.Client
Netsync.client_init(&client, &schema, max_entities)
defer Netsync.client_destroy(&client)

client_events :: proc(user: rawptr, e: ^wire.Endpoint, ev: wire.Event) {
	taken, applied := Netsync.client_event(&game(user).client, e, ev, now())
	if taken { return }
	// the game's own events
}
```

One `Server` or `Client` per endpoint, on the endpoint's thread. `wire.Snap_Stats`, on both sides,
counts captures, fulls, deltas, acks, refusals and bytes. A packet that fails a check changes
nothing and is counted, with no engine error: bad input comes from the network, it is not a bug.
Bad calls from the game (columns of different lengths, too many entities) are logged.

## Wire format

All little-endian.

| Part | Bytes | Fields |
|---|---|---|
| Header | 24 | u16 magic `NS`, u8 version 1, u8 flags (bit 0 full), u32 tick, u32 baseline tick (0 in a full snapshot), u32 schema hash, u32 entity count n, u16 column count, u16 zero |
| Each column | | u16 column index, in increasing order. A delta adds a changed mask of ceil(n / 8) bytes (bit i of byte i / 8; bits past n zero), then the changed elements in order. A full snapshot holds all n. |
| Ack | 12 | u16 magic `NA`, u8 version 1, u8 zero, u32 the newest tick applied (0 for none), u32 schema hash |

A delta leaves out every column that has no change. The endpoint's packet format (hello, refuse,
data packets, fragments) is described at the top of `wire/endpoint.odin` and `wire/channel.odin`.

## Constants

| Name | Value | Meaning |
|---|---|---|
| `wire.SNAP_RING` | 32 | ticks kept on both sides; the oldest baseline a delta can use |
| `wire.MAX_MESSAGE` | 64 KiB | the largest message; `server_init` refuses a schema whose full snapshot of `max_entities` would not fit |
| `wire.SNAP_HEADER` | 24 | |
| `wire.SNAP_ACK_BYTES` | 12 | |
| `wire.MTU_DEFAULT` | 1200 | the largest datagram |
| `wire.FRAG_BYTES` | 1140 | message bytes one data packet carries |

## Ticks

The first captured tick is 1, and 0 means none. A u32 tick wraps after 2^32 ticks, about 2.2
years at 60 Hz. Capture refuses to go past the last tick rather than wrap. Every comparison is a
plain u32 comparison, so a tick never compares as newer because it wrapped.

## Baselines and acks

The server's baseline for a client is the tick of the last ack it received, not the newest one,
while that tick is still in the ring. A bogus ack (for a tick the client never got) therefore heals
as soon as one of the client's real acks arrives: the client drops what it cannot decode and keeps
acking its own newest tick. The server refuses and counts an ack for a tick its ring does not
hold. With no baseline it sends a full snapshot, then deltas against that snapshot until an ack
arrives. If the snapshot leaves the ring unacked, it sends another full one.

## Memory

All memory is allocated when the endpoint and the snapshot open. Nothing grows afterward, except
the client's column `[dynamic]`s, which grow to the entity count.

| Part | Bytes |
|---|---|
| Channels, per connection | `chunks_per_conn × FRAG_BYTES` + `chunks_per_conn × 2` + `sent_packets × 88`, plus `2 × 256 × 144` for each `.Reliable` channel |
| All connections | that, plus 64, times `max_conns`; plus a record of about 7 KiB per connection (its handshake state, keys, and the hello payload it holds while pending) |
| UDP receive pool | `rx_slots × mtu`, or `rx_slots × GRO_SLOT_BYTES` (64 KiB) with GRO on |
| Snapshot ring | `SNAP_RING × max_entities × row bytes` on each side, plus one `MAX_MESSAGE` buffer on the server |

At the defaults (`chunks_per_conn` 128, `sent_packets` 512, Netsync's two channels) a connection
costs about 259 KiB, so 64 connections cost about 16.2 MiB. With GRO on, the default 64 receive
slots cost 4 MiB, against 75 KiB without it. The kernel's own socket buffers come on top:
`sock_buf`, 4 MiB by default, capped at `net.core.rmem_max` and `wmem_max`.

## Loss

The example suite's conditioner drops, duplicates and delays each datagram on its own, so a
message of k fragments survives loss p with probability (1 - p)^k. Under heavy loss, deltas grow
as the acked baseline ages, which gives them more fragments, and fewer of them arrive. For 512
entities at 50% loss, a late joiner joins on its first full snapshot, 31 ticks after it connects.
It then applies 11 of 300 ticks, because fulls keep it current and few deltas get through. It
still converges. Quantization in stage 2 shrinks deltas, which is what helps here.

The handshake retries from 250 ms and gives up after 5 s, so it may not finish at 50% loss. The
late-joiner test connects with loss off, then turns it on.

## Speed

`demos/project/netsync/netsync_check.gd` syncs the same entities, moved the same way from one seed,
with 10% of entities moving each tick, for 90 ticks. A is a `MultiplayerSynchronizer` per entity
with `position` in on-change mode, over ENet on 127.0.0.1. B is GDScript that packs each tick's
changed positions into a `PackedByteArray` and sends it reliable over ENet. C is this module over
UDP on 127.0.0.1, and D is this module over the in-process ring. Every client ends equal to the
server, bit for bit. Bytes are what both hosts put on the wire, and sync time is polling and
packing per tick, not the moves (4.9-dev, one run):

| Entities | Approach | Bytes per tick | KB/s at 30 Hz | Sync µs per tick |
|---|---|---|---|---|
| 256 | A MultiplayerSynchronizer | 845 | 25.4 | 63.0 |
| 256 | B GDScript | 479 | 14.4 | 24.1 |
| 256 | C UDP, encrypted | 524 | 15.7 | 11.8 |
| 256 | C UDP, plaintext | 492 | 14.8 | 9.4 |
| 256 | D ring, encrypted | 524 | 15.7 | 5.0 |
| 256 | D ring, plaintext | 492 | 14.8 | 2.7 |
| 1024 | A MultiplayerSynchronizer | 2270 | 68.1 | 188.7 |
| 1024 | B GDScript | 2551 | 76.5 | 59.5 |
| 1024 | C UDP, encrypted | 1688 | 50.6 | 20.0 |
| 1024 | C UDP, plaintext | 1639 | 49.2 | 15.9 |
| 1024 | D ring, encrypted | 1688 | 50.6 | 11.1 |
| 1024 | D ring, plaintext | 1639 | 49.2 | 6.4 |

Before the move to `wire`, C ran over a raw `ENetConnection`. That baseline, from the same check:

| Entities | Approach | Bytes per tick | Sync µs per tick |
|---|---|---|---|
| 256 | A MultiplayerSynchronizer | 897 | 66.8 |
| 256 | B GDScript | 479 | 23.6 |
| 256 | C over ENet | 428 | 10.7 |
| 1024 | A MultiplayerSynchronizer | 2487 | 216.2 |
| 1024 | B GDScript | 2624 | 60.9 |
| 1024 | C over ENet | 1554 | 17.2 |

Over `wire`, C puts 6 to 22% more bytes on the wire than it did over ENet; the encryption tag
accounts for the gap between plaintext and encrypted. Plaintext over UDP is faster than ENet was
at both sizes. Encrypted UDP costs a little more than ENet did, and it is the only one of them
that authenticates the server and hides the packets.

Encryption is most of the cost. On the ring, ChaCha20-Poly1305 is about 46% of the sync time at
256 entities and 42% at 1024 (both measured with ChaCha20-Poly1305). In the wire benchmark below it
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

Snapshot, 20-byte rows, 10% moving, in ns per entity:

| Entities | Full bytes | Full encode | Full apply | Delta bytes | Delta encode | Delta apply |
|---|---|---|---|---|---|---|
| 256 | 5148 | 1.39 | 1.60 | 666 | 5.40 | 3.59 |
| 1024 | 20508 | 0.54 | 0.79 | 2327 | 4.49 | 2.42 |
| 3000 | 60028 | 0.34 | 0.65 | 6767 | 4.33 | 2.30 |

## Roadmap

1. Done: `wire` (UDP and ring transports, Noise endpoint, channels, snapshot) and `godot/Netsync`.
2. A column codec: quantization and bit packing to shrink deltas, and a per-build shuffle of the packet layout.
3. An io_uring transport.
4. Replication with interest culling: each client gets only the entities it may see, so hidden information never reaches it.
5. Client prediction and reconciliation.
6. Server-side validation of client input, and bot detection that flags players rather than banning them.
7. NAT traversal, connect tokens, and tools to inspect traffic.
