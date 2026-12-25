// A game server that is a plain program: godot/Netsync over real sockets with no engine anywhere.
// `plain <dir>` runs one with PLAYERS clients in the same process, enough that the server splits its
// work into ranges, records its endpoint to a file in dir, and logs a warning and an error of each
// form. Units go to every client, crates only to those near them. Once the world rests, every client
// must hold the server's values. build.sh runs it and compares its stderr with golden/plain.txt.
package plain

import "core:fmt"
import "core:mem"
import "core:os"
import "../../../godot"
import "../../../godot/Netsync"
import "wire:codec"
import "wire:crypto"
import "wire:endpoint"
import "wire:inspect"
import "wire:transport"

Unit :: struct {
	pos: godot.Vector3 `wire:"min=-1024,max=1024,q=0.01"`,
	hp:  u16 `wire:"min=0,max=1000"`,
}

Crate :: struct {
	at: godot.Vector2 `wire:"min=-1024,max=1024,q=0.01"`,
}

UNIT :: 0 // the kinds, in codecgen's --state order
CRATE :: 1

PLAYERS :: 160 // two ranges of Netsync.STEP_MIN clients, and three words of views
UNITS :: 32
CRATES :: 64
SPACING :: 10 // between crates, on a line
RADIUS :: 25
TICK_NS :: 1_000_000_000 / 60

World :: struct {
	units:  #soa[]Unit,
	crates: #soa[]Crate,
	ptrs:   [2]rawptr,
	max_n:  [2]int,
}

Player :: struct {
	ep:     endpoint.Endpoint,
	client: Netsync.Client,
	world:  World,
}

Game :: struct {
	codec:   codec.Codec,
	server:  Netsync.Server,
	ep:      endpoint.Endpoint,
	world:   World,
	rec:     inspect.Recorder,
	players: [PLAYERS]Player, // the first `opened` are open
	opened:  int,
	numbers: [PLAYERS]u8, // by connection index: which player it is, from its hello
	joined:  int,
	gone:    int,
	now:     i64,
}

main :: proc() {
	if len(os.args) != 2 {
		fmt.eprintln("usage: plain <dir for the recording>")
		os.exit(2)
	}
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	why := run(os.args[1])
	if why == "" && len(track.allocation_map) > 0 { why = fmt.tprintf("%d allocations leaked", len(track.allocation_map)) }
	if why != "" {
		fmt.println("plain: FAIL", why)
		os.exit(1)
	}
	fmt.println("plain: PASS")
}

// What went wrong, or "".
run :: proc(dir: string) -> string {
	path := fmt.aprintf("%s/plain.rec", dir) // not in temp memory: tick frees that
	defer delete(path)
	g := new(Game)
	defer free(g)
	g.now = 1_000_000_000
	ok: bool
	if g.codec, ok = plain_codec(Netsync.engine_log); !ok { return "codec refused" }
	world_init(&g.world)
	defer world_destroy(&g.world)
	if !Netsync.server_init(&g.server, &g.codec, g.world.max_n[:], g.world.ptrs[:], PLAYERS, workers = 4) { return "server_init refused" }
	defer Netsync.server_destroy(&g.server)
	if !world_fill(g) { return "the world was refused" }
	keys, keys_ok := crypto.keypair_generate()
	if !keys_ok { return "no keys" }
	if !server_open(g, keys) { return "the server's endpoint was refused" }
	defer endpoint.close(&g.ep, g.now)
	if !Netsync.server_record(&g.rec, &g.server, &g.ep, path, g.now) { return "the recording was refused" }
	defer inspect.record_close(&g.rec, &g.ep, g.now)
	defer for &p in g.players[:g.opened] { player_close(&p, g.now) }
	for &p in g.players {
		if !player_open(g, &p, keys.public) { return "a client was refused" }
	}
	for _ in 0 ..< 120 {
		if g.joined == PLAYERS { break }
		if !tick(g, false) { return "a tick was refused while joining" }
	}
	if g.joined != PLAYERS { return fmt.tprintf("%d of %d clients joined", g.joined, PLAYERS) }
	if !views_set(g) { return "a view was refused" }
	if !log_each(g) { return "a call that must be refused was not" }
	for _ in 0 ..< 120 { if !tick(g, true) { return "a tick was refused" } }
	for _ in 0 ..< 30 { if !tick(g, false) { return "a tick was refused at rest" } }
	return check(g, path)
}

world_init :: proc(w: ^World) {
	w.units, w.crates = make(#soa[]Unit, UNITS), make(#soa[]Crate, CRATES)
	w.ptrs, w.max_n = {&w.units, &w.crates}, {UNITS, CRATES}
}

world_destroy :: proc(w: ^World) {
	delete(w.units)
	delete(w.crates)
}

world_fill :: proc(g: ^Game) -> bool {
	for i in 0 ..< UNITS {
		id := codec.server_spawn(&g.server.snap, UNIT) or_return
		g.world.units[id] = {pos = {f32(i), 0, 0}, hp = 1000}
	}
	for i in 0 ..< CRATES {
		id := codec.server_spawn(&g.server.snap, CRATE) or_return
		g.world.crates[id] = {at = {f32(i * SPACING), 0}}
	}
	Netsync.server_interest(&g.server, CRATE, 2, RADIUS) or_return
	return Netsync.set_positions_2d(&g.server, CRATE, ([^][2]f32)(raw_data(g.world.crates.at))[:CRATES])
}

config :: proc(g: ^Game) -> endpoint.Config {
	cfg := endpoint.Config {
		security    = .Encrypted,
		build_hash  = Netsync.build_hash(&g.codec, g.world.max_n[:]),
		channels    = Netsync.CHANNELS[:],
		max_conns   = PLAYERS,
		hello_rate  = PLAYERS, // every client has the same address here
		hello_burst = PLAYERS,
	}
	cfg.transport.log = Netsync.engine_log
	cfg.transport.backend, cfg.transport.bind = .Udp, transport.addr4(127, 0, 0, 1, 0)
	return cfg
}

server_open :: proc(g: ^Game, keys: crypto.Keypair) -> bool {
	cfg := config(g)
	cfg.role, cfg.keypair, cfg.on_event, cfg.user = .Server, keys, server_events, g
	return endpoint.open(&g.ep, cfg, context.allocator)
}

server_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	g := (^Game)(user)
	Netsync.server_event(&g.server, ev)
	#partial switch ev.kind { // the others are Netsync's
	case .Connected:
		g.numbers[ev.conn.index] = ev.data[0]
		g.joined += 1
	case .Disconnected, .Timed_Out: g.gone += 1
	}
}

// Opens the next player and starts its connection. What it opened is closed when it returns false.
player_open :: proc(g: ^Game, p: ^Player, server_public: [32]u8) -> bool {
	world_init(&p.world)
	if !Netsync.client_init(&p.client, &g.codec, p.world.max_n[:], p.world.ptrs[:]) {
		world_destroy(&p.world)
		return false
	}
	cfg := config(g)
	cfg.role, cfg.server_public, cfg.on_event, cfg.user = .Client, server_public, client_events, p
	if !endpoint.open(&p.ep, cfg, context.allocator) {
		Netsync.client_destroy(&p.client)
		world_destroy(&p.world)
		return false
	}
	number := [1]u8{u8(g.opened)}
	g.opened += 1
	return endpoint.connect(&p.ep, transport.addr4(127, 0, 0, 1, transport.local(&g.ep.t).port), number[:], g.now)
}

player_close :: proc(p: ^Player, now: i64) {
	endpoint.close(&p.ep, now)
	Netsync.client_destroy(&p.client)
	world_destroy(&p.world)
}

client_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	Netsync.client_event(&(^Player)(user).client, ev)
}

tick :: proc(g: ^Game, moving: bool) -> bool {
	if moving {
		for &u in g.world.units {
			u.pos += {0.25, 0, -0.5}
			u.hp -= 1
		}
	}
	Netsync.server_tick(&g.server, &g.ep, g.now) or_return
	endpoint.flush(&g.ep, g.now)
	g.now += TICK_NS
	for &p in g.players[:g.opened] {
		endpoint.poll(&p.ep, g.now)
		// Before it has connected there is nobody to send to; check tells whether each one got here.
		if p.client.connected { Netsync.client_send_input(&p.client, &p.ep, nil, p.client.snap.newest, g.now) or_return }
		endpoint.flush(&p.ep, g.now)
	}
	endpoint.poll(&g.ep, g.now)
	inspect.record_tick(&g.rec, &g.ep, g.now)
	endpoint.flush(&g.ep, g.now)
	free_all(context.temp_allocator)
	return true
}

// Where player n looks: at a crate.
view_x :: proc(n: int) -> f32 { return f32(n % CRATES * SPACING) }

views_set :: proc(g: ^Game) -> bool {
	for conn in g.server.live { Netsync.set_view(&g.server, conn, CRATE, {view_x(int(g.numbers[conn.index])), 0, 0}, true) or_return }
	return true
}

// One line in each form the log has: a warning and an error, each with and without a cause.
log_each :: proc(g: ^Game) -> bool {
	conn := g.server.live[0]
	_, ok := Netsync.set_budget(&g.server, &g.ep, conn, 60) // a byte a tick: raised, with a warning
	_, back := Netsync.set_budget(&g.server, &g.ep, conn, 0)
	godot.warn("plain: a warning with a cause", cause = "the cause")
	refused := !Netsync.set_view(&g.server, conn, UNIT, {}) // units are not culled: an error
	godot.error("plain: an error with a cause", cause = "the cause")
	return ok && back && refused
}

// Whether the server split its work, nobody left, and every client holds the server's values.
check :: proc(g: ^Game, path: string) -> string {
	if g.server.ranges != 2 || len(g.server.iworkers[CRATE]) != 3 {
		return fmt.tprintf("%d ranges of clients and %d of views, not 2 and 3", g.server.ranges, len(g.server.iworkers[CRATE]))
	}
	if g.gone != 0 || g.server.dropped != 0 { return fmt.tprintf("%d clients gone, %d snapshots dropped", g.gone, g.server.dropped) }
	if g.world.units[0].hp != 1000 - 120 { return "the units did not move" }
	if info, err := os.stat(path, context.temp_allocator); err != nil || info.size == 0 { return "the recording is empty" }
	for &p, n in g.players {
		units, crates := codec.client_present(&p.client.snap, UNIT), codec.client_present(&p.client.snap, CRATE)
		if units == nil || crates == nil { return fmt.tprintf("player %d has no snapshot", n) }
		for id in 0 ..< u32(UNITS) {
			if !codec.id_has(units, id) || p.world.units[id] != g.world.units[id] { return fmt.tprintf("player %d: unit %d differs", n, id) }
		}
		for id in 0 ..< u32(CRATES) {
			near := abs(g.world.crates[id].at.x - view_x(n)) <= RADIUS
			if codec.id_has(crates, id) != near { return fmt.tprintf("player %d: crate %d is not culled right", n, id) }
			if near && p.world.crates[id] != g.world.crates[id] { return fmt.tprintf("player %d: crate %d differs", n, id) }
		}
	}
	return ""
}
