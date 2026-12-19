# Snapshot sync

Part of the [API outline](../api.md). The doc comment above each proc in the source is the full contract.

`godot/netsync.odin` syncs SoA columns from a server to its clients over a raw `ENetConnection`.
Once a tick the server captures its columns into a ring. For each client it encodes a delta
against the newest tick that client acked. Each client checks a whole packet before it changes
anything, then applies it and acks. A column is a `[dynamic]` of pod elements, described the same
way as for [save and load](saveload.md#pod-structs).

v1 is bit-exact: an element goes on the wire when any of its bytes differ from the baseline's,
and the client ends up with the server's bytes. Quantization (fewer bits per float) comes in v2.

## Columns and schemas

```odin
cols := []godot.Net_Column{
	godot.net_column("pos", &pos, godot.pod_vector3),
	godot.net_column("units", &units, unit_pod), // from tools/odin_podgen.py
}
schema, ok := godot.net_schema(cols)
defer godot.net_schema_destroy(&schema)
server := godot.Net_Server{schema = &schema}
defer godot.net_server_destroy(&server)
```

`net_schema` checks the columns: each name is unique and non-empty, each layout parses, and there
are at most `NET_MAX_COLUMNS`. It hashes names and layouts into the schema hash, which every packet
and ack carries. A client whose schema differs refuses every packet as malformed, and the server
refuses its acks. A client builds its own schema from its own columns, in the same order, and
holds it in a `Net_Client`.

Every column has the same entity count n, the length of its `[dynamic]`. When n grows, the
elements past the baseline's count are always sent. When n shrinks, the client drops the trailing
elements.

## A tick

Server, once a tick, for each client `peer` (a `Net_Peer` per client):

```odin
if godot.net_server_capture(&server) {
	full := godot.net_server_encode(&server, &peer, &pkt)
	godot.net_send(enet_peer, pkt[:], full)
}
// for each received ack: godot.net_server_ack(&server, &peer, ack_bytes)
```

Client, for each received packet, then one ack:

```odin
godot.net_client_apply(&client, pkt) // Net_Refusal: .None, .Malformed, .Stale, .No_Baseline
ack: [godot.NET_ACK_BYTES]u8
godot.net_client_ack(&client, &ack)
godot.net_send(enet_peer, ack[:], false)
```

`Net_Counts`, on both the server and the client, counts captures, fulls, deltas, acks, refusals
and bytes. `net_report` formats them. A packet that fails a check changes nothing and is counted,
with no engine error: bad input comes from the network, it is not a bug.

## Wire format

All little-endian.

| Part | Bytes | Fields |
|---|---|---|
| Header | 24 | u16 magic `NS`, u8 version 1, u8 flags (bit 0 full), u32 tick, u32 baseline tick (0 in a full snapshot), u32 schema hash, u32 entity count n, u16 column count, u16 zero |
| Each column | | u16 column index, in increasing order. A delta adds a changed mask of ceil(n / 8) bytes (bit i of byte i / 8; bits past n zero), then the changed elements in order. A full snapshot holds all n. |
| Ack | 12 | u16 magic `NA`, u8 version 1, u8 zero, u32 the newest tick applied (0 for none), u32 schema hash |

A delta leaves out every column that has no change.

## Constants

| Name | Value | Meaning |
|---|---|---|
| `NET_RING` | 32 | ticks kept on both sides; the oldest baseline a delta can use |
| `NET_MAX_PACKET` | 64 KiB | `net_server_capture` refuses a tick whose full snapshot would not fit |
| `NET_HEADER_BYTES` | 24 | |
| `NET_ACK_BYTES` | 12 | |
| `NET_CHANNELS` | 2 | channels each host opens: `NET_CHANNEL_DELTA` 0, `NET_CHANNEL_FULL` 1 |

## Ticks

The first captured tick is 1, and 0 means none. A u32 tick wraps after 2^32 ticks, about 2.2
years at 60 Hz. `net_server_capture` refuses to go past the last tick rather than wrap. Every
comparison is a plain u32 comparison, so a tick never compares as newer because it wrapped.

## Baselines and acks

The server's baseline for a client is the tick of the last ack it received, not the newest one,
while that tick is still in the ring. A bogus ack (for a tick the client never got) therefore heals
as soon as one of the client's real acks arrives: the client drops what it cannot decode and keeps
acking its own newest tick. The server refuses and counts an ack for a tick its ring does not
hold. With no baseline it sends a full snapshot, then deltas against that snapshot until an ack
arrives. If the snapshot leaves the ring unacked, it sends another full one.

## Transport

`net_send` sends full snapshots reliable, on `NET_CHANNEL_FULL`. ENet fragments and retransmits
them, so a late joiner gets one at any loss rate. Deltas go unreliable with
`FLAG_UNRELIABLE_FRAGMENT` on `NET_CHANNEL_DELTA`: a lost fragment loses that one delta, and the
next delta is still against an acked baseline. Acks go unreliable on `NET_CHANNEL_DELTA`.

v1 uses an `ENetConnection` of its own. It does not share one with the MultiplayerAPI
(`ENetMultiplayerPeer`) or its RPCs.

## Loss

The example suite's link sim drops each 1200-byte fragment on its own, so a packet of k
fragments survives loss p with probability (1 - p)^k. Under heavy loss, deltas grow as the
acked baseline ages, which gives them more fragments, and fewer of them arrive. For 512 entities
at 50% loss, a late joiner joins on its first full snapshot. It then applies 18 of 300 ticks,
because fulls keep it current and few deltas get through. It still converges. Quantization in v2
shrinks deltas, which is what helps here.

## Speed

`demos/project/netsync/netsync_check.gd` syncs the same entities, moved the same way from one seed,
over ENet on 127.0.0.1 three ways, with 10% of entities moving each tick, for 90 ticks. A is a
`MultiplayerSynchronizer` per entity with `position` in on-change mode. B is GDScript that packs
each tick's changed positions into a `PackedByteArray` and sends it reliable. C is this module.
Every client ends equal to the server, bit for bit. Bytes are what both hosts put on the wire, and
sync time is polling and packing per tick, not the moves (4.9-dev, one run):

| Entities | Approach | Bytes per tick | KB/s at 30 Hz | Sync µs per tick |
|---|---|---|---|---|
| 256 | A MultiplayerSynchronizer | 897 | 26.9 | 66.8 |
| 256 | B GDScript | 479 | 14.4 | 23.6 |
| 256 | C Odin netsync | 428 | 12.8 | 10.7 |
| 1024 | A MultiplayerSynchronizer | 2487 | 74.6 | 216.2 |
| 1024 | B GDScript | 2624 | 78.7 | 60.9 |
| 1024 | C Odin netsync | 1554 | 46.6 | 17.2 |

In the example suite's ENet loopback, the engine's share of the client's receive path
(`ENetConnection.service` and reading the packet) is 37.6%, about 3.3 µs per event, against
5.5 µs to apply the packet.
