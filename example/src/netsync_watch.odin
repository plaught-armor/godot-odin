// The checks that a person made the inputs (package wire/watch) on a real connection. The client of
// netsync_predict.odin turns its stick into an aim and a trigger: across is the way it looks, up
// fires. Enemies appear, one at a time; a trigger bot answers each two ticks after it has it, a
// person takes 200 to 300 ms and turns on the way. The bot must be flagged and the person must not, and
// the bot's clip alone must show the shot that raised the flag.
package example

import "base:intrinsics"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:math/rand"
import "wire:codec"
import "wire:replay"
import "wire:transport"
import "wire:watch"
import "../../godot/Netsync"

DUEL_TICKS :: 1100
DUEL_FAR :: 50 // how far away the enemies appear
DUEL_HIT :: 0.05 // radians: a shot this near an enemy is at it

Duel :: struct {
	sim:      Pred_Sim,
	bot:      bool,
	// The client: the enemy it sees, the tick it saw it at, when it fires, and where it aimed then.
	sees:     u32, // 0 for none: the player's own ship has id 0
	saw, due: u32,
	from, at: f32,
	hand:     rand.Default_Random_State,
	// The server: the enemy there is, or the tick the next one appears at.
	enemy:    u32, // 0 for none
	next:     u32,
	dice:     rand.Default_Random_State,
	fired:    bool, // the trigger was down a tick ago
	past:     #soa[]Pred_Ship,
	w:        watch.Watch,
	flags:    int,
	shots:    int, // presses at an enemy
	first:    watch.Flag,
	file:     Replay_File,
}

// The enemy among the ships present, 0 for none.
duel_enemy :: proc(present: u64) -> u32 {
	enemies := present &~ 1
	return u32(intrinsics.count_trailing_zeros(enemies)) if enemies != 0 else 0
}

duel_aim :: proc(across: f32) -> [3]f32 { return {math.cos(across * math.PI), 0, math.sin(across * math.PI)} }

// The client's stick: it knows only what its snapshots showed.
duel_hand :: proc(s: ^Pred_Sim) -> [2]f32 {
	d := container_of(s, Duel, "sim")
	tick := s.client.clock.tick + 1
	sees := duel_enemy(codec.client_present(&s.client.snap, 0)[0]) if s.client.snap.newest != 0 else 0
	if sees != d.sees {
		d.sees, d.saw, d.from = sees, tick, d.at
		d.due = tick + (2 if d.bot else u32(12 + rand.int_max(7, rand.default_random_generator(&d.hand))))
	}
	if sees == 0 { return {d.at, 0} }
	pos := s.cw.pos[sees]
	target := math.atan2(pos.z, pos.x) / math.PI
	turned := f32(1) if d.bot else clamp((f32(tick) - f32(d.saw) - 6) / (f32(d.due) - f32(d.saw) - 6), 0, 1)
	d.at = d.from + (target - d.from) * turned
	return {d.at, 1 if tick == d.due || tick == d.due + 1 else 0}
}

// The server's side of the tick that just ran: what it tells the watch, and the clip of a flag.
duel_server :: proc(d: ^Duel) {
	s := &d.sim
	v, tick, conn := &s.server, s.server.snap.tick, s.server.live[0]
	hit := false
	if v.is_live[0] && v.inputs[0].have_last {
		aim, fire, seen := duel_aim(s.smove.stick.x), s.smove.stick.y > 0.5, Netsync.server_seen(v, conn)
		if !s.repeat[tick - s.origin] { watch.put(&d.w, 0, aim, u32(fire), seen) }
		if fire && !d.fired && d.enemy != 0 && Netsync.server_past(v, 0, d.enemy, max(seen, tick - min(tick, 12)), &d.past) {
			hit = linalg.dot(aim, linalg.normalize(d.past[0].pos)) > math.cos(f32(DUEL_HIT))
		}
		d.fired = fire
	}
	if hit { watch.act(&d.w, 0, d.enemy) }
	for f in watch.tick(&d.w, tick) {
		d.flags += 1
		if d.flags > 1 { continue }
		d.first = f
		note := fmt.tprintf("%v, %d of %d", f.signal, f.hits, f.trials)
		d.file.open = Netsync.server_clip(v, &d.file.clip, conn, f.tick, 120, 60, transmute([]u8)note)
	}
	if d.file.open {
		bytes, state := replay.clip_step(&v.log, &d.file.clip)
		append(&d.file.bytes, ..bytes)
		d.file.open = state == .Copying
	}
	g := rand.default_random_generator(&d.dice)
	if hit {
		d.shots += 1
		watch.cue_end(&d.w, 0, d.enemy)
		codec.server_despawn(&v.snap, 0, d.enemy)
		d.enemy, d.next = 0, tick + u32(45 + rand.int_max(60, g))
	} else if d.enemy == 0 && tick >= d.next {
		id, ok := codec.server_spawn(&v.snap, 0)
		if !ok || id == 0 {
			s.bad += 1
			return
		}
		s.sw.pos[id] = duel_aim(rand.float32_range(-0.9, 0.9, g)) * DUEL_FAR
		d.enemy = id
		watch.cue(&d.w, 0, id, tick + 1) // the first snapshot that has it
	}
}

// One duel. The caller owns d, and closes it whatever this returns.
duel_run :: proc(d: ^Duel, bot: bool) -> (why: string) {
	s := &d.sim
	d.bot, d.next, d.past = bot, 200, make(#soa[]Pred_Ship, 1)
	d.hand, d.dice = rand.create(1), rand.create(2)
	if !pred_sim_open(s, 7) { return "open refused" }
	s.hand = duel_hand
	if !Netsync.server_log_start(&s.server, 4, 1 << 20, 1) { return "log refused" }
	if !watch.init(&d.w, watch.config_default(60, 1), len(s.server.peers), context.allocator, Netsync.engine_log) { return "watch refused" }
	watch.open(&d.w, 0)
	for s.server.snap.tick < DUEL_TICKS {
		was := s.server.snap.tick
		pred_step(s)
		if s.server.snap.tick == was { continue }
		if s.server.snap.tick == 100 {
			if !s.client.connected { return "no connection" }
			transport.conditioner_set_rates(&s.se.t, 50, 0)
			transport.conditioner_set_rates(&s.ce.t, 50, 0)
		}
		duel_server(d)
	}
	return ""
}

duel_close :: proc(d: ^Duel) {
	replay.clip_close(&d.file.clip)
	delete(d.file.bytes)
	delete(d.past)
	watch.destroy(&d.w)
	pred_sim_close(&d.sim)
	free(d)
}

// How many ticks after its inputs knew of the enemy the player fired at the clip's mark, out of the
// clip alone: -1 when the clip does not show it. At least the two the bot takes: when the packet
// that first had the enemy is lost, the client gets it a round trip later, and the clip counts that in.
duel_reaction :: proc(cd: ^codec.Codec, clip: []u8) -> int {
	ships := make(#soa[]Pred_Ship, PRED_SHIPS)
	defer delete(ships)
	r: replay.Reader
	if replay.reader_init(&r, cd, {PRED_SHIPS}, {&ships}, clip, context.allocator, Netsync.engine_log) != .None { return -1 }
	defer replay.reader_destroy(&r)
	enemy, there, had: u32 // the enemy, the first snapshot with it, the first input that knew that one
	fired := false
	for _ in 0 ..= DUEL_TICKS {
		if replay.reader_next(&r) != .Tick { break }
		if now := duel_enemy(codec.client_present(&r.client, 0)[0]); now != enemy { enemy, there, had = now, r.tick, 0 }
		mv: Pred_Move
		if !replay.reader_input(&r, {&mv}) { continue }
		if enemy != 0 && had == 0 && r.seen >= there { had = r.tick }
		fire := mv.stick.y > 0.5
		if r.tick == r.info.mark { return int(r.tick - had) if fire && !fired && had != 0 else -1 }
		fired = fire
	}
	return -1
}

net_case_watch :: proc() -> (string, bool) {
	bot, person := new(Duel), new(Duel)
	defer duel_close(bot)
	defer duel_close(person)
	if why := duel_run(bot, true); why != "" { return fmt.tprintf("watch: %s", why), false }
	if why := duel_run(person, false); why != "" { return fmt.tprintf("watch: %s", why), false }
	took := duel_reaction(&bot.sim.codec, bot.file.bytes[:])
	info, _, _ := replay.clip_info(bot.file.bytes[:])
	ok := bot.sim.bad == 0 && person.sim.bad == 0 && bot.flags > 0 && !bot.file.open && info.mark == bot.first.tick && took >= 2 && took < 6
	ok = ok && person.flags == 0 && person.shots >= 6
	return fmt.tprintf(
			"watch %s (bot: %d shots, %d flags, the first at tick %d, \"%s\", its clip shows a shot %d ticks after the enemy; person: %d shots, %d flags)",
			"ok" if ok else "FAIL", bot.shots, bot.flags, bot.first.tick, string(info.note), took, person.shots, person.flags),
		ok
}
