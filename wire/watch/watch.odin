// Flags players whose inputs no hand made: aim bots, trigger bots, auto clickers and macros.
//
// A server that simulates every input itself already refuses the impossible ones. What is left is
// input that is legal tick by tick, but that no person makes. Each tick the game writes every
// player's aim and buttons (put), says when an enemy came into a player's sight (cue), when the
// player shot at it (act) and what the player's aim follows (follow), then calls tick, which
// returns the players to look at. It never refuses an input: what a flag leads to is the game's.
//
// Six signals, each a run of trials that hit or miss:
//   Reaction      an act on a cue under Config.reaction_ms after the client got it. Mean human
//                 reaction to a light is 213 to 231 ms; about 100 ms is the floor.
//   Snap          a turn past snap_angle, from still to still, done within snap_ms.
//   Tracking      over follow_ms of following a target, the aim answers the target's own changes of
//                 direction within lag_ms. People lag 180 to 200 ms behind a target they cannot
//                 predict.
//   Press_Rate    a second with over press_rate presses of one button.
//   Press_Rhythm  2 x BEAT presses of one button whose timing errors do not add up, as a clock's do
//                 not and a hand's do.
//   Automation    a minute whose mix of input equals one of the MIX_PAST minutes before.
//
// Time is counted in the client's own ticks, from the input tick that first had the cue's snapshot,
// so neither ping nor jitter makes a player look fast or slow.
//
// Every signal keeps a score per player: a hit adds log(cheat / honest), a miss adds
// log((1 - cheat) / (1 - honest)), with the two rates of Config.odds, and it never goes below 0, so
// clean play buys no credit for later. It flags at h = 2 log K, where K * K - K = trials an hour x
// flag_hours x signals x (cheat - honest), and then goes on from h / 2, so a second flag needs half the
// evidence; the limits themselves never tighten. An honest player who hits no more often than
// odds.honest, whatever came before, in no more trials than odds.hourly gets at most one flag in
// flag_hours on average, over all the signals together and repeats included. tools/proofs has the proof.
//
// The odds are estimates from published studies. A game must first run with flags only logged, and
// set odds.honest from its own players. A flag is a reason to look, not proof; a cheat that stays
// inside human limits is not flagged.
//
// All memory is allocated in init. One thread at a time.
package watch

import "base:intrinsics"
import "core:math"
import "core:math/linalg"
import "core:mem"
import "../transport"

Signal :: enum u8 {
	Reaction,
	Snap,
	Tracking,
	Press_Rate,
	Press_Rhythm,
	Automation,
}

// What a trial of a signal is worth.
Odds :: struct {
	honest: f32, // the most often an honest player's trial hits
	cheat:  f32, // how often a cheat's does
	hourly: f32, // the most trials a player makes in an hour
}

Config :: struct {
	hz:           int, // ticks a second
	fire:         u32, // the buttons that act, at most FIRE_MAX bits; not one a mouse wheel may be bound to
	signals:      bit_set[Signal],
	flag_hours:   f32, // player hours of honest play for each false flag, all signals together
	odds:         [Signal]Odds,
	reaction_ms:  f32,
	quiet_ms:     f32, // an act counts only with no fire press this long before the cue: not for a player who fires all the time
	answer_ms:    f32, // an act this long after the cue is not an answer to it
	snap_angle:   f32, // radians
	snap_ms:      f32,
	still_ms:     f32, // how long the aim is still on both sides of a turn; keeps clients down to 1000 / still_ms frames a second out
	still_speed:  f32, // radians a second
	turn_ms:      f32, // a longer turn is no trial
	lag_ms:       f32,
	lag_max_ms:   f32, // the longest lag looked for, at most LAGS steps
	follow_ms:    f32,
	follow_match: f32, // the correlation at the best lag below which following says nothing
	follow_turn:  f32, // radians a second, root mean square: how much the target's motion must change
	press_rate:   int,
	rhythm_ms:    f32, // the timing error up to which presses are a clock's: a frame of the client
	mix_same:     f32, // the share by which two minutes may differ and be equal
	mix_presses:  int, // a minute with fewer presses is no trial
}

FIRE_MAX :: 4 // fire buttons
CUES :: 8 // cues a player can have open; one more replaces the oldest
LAGS :: 24 // the most steps of lag Tracking looks for, each 1/30 s or a little less
BEAT :: 16 // presses on each side of a Press_Rhythm trial, at 60 ticks a second or more
MIX_PAST :: 4 // minutes a minute is compared with
@(private)
TRIALS :: 4 + 2 * FIRE_MAX // the most trials a player has in a tick: the press signals have one per button

Flag :: struct {
	player: u32,
	signal: Signal,
	tick:   u32,
	hits:   u32, // of the trials since the score last left 0
	trials: u32,
	score:  f32,
	count:  u32, // the player's flags of this signal, this one included
}

config_default :: proc(hz: int, fire: u32) -> Config {
	return {
		hz = hz, fire = fire, signals = ~{}, flag_hours = 1000,
		odds = {
			.Reaction     = {0.1, 0.8, 360},
			.Snap         = {0.1, 0.6, 720},
			.Tracking     = {0.1, 0.8, 1800},
			.Press_Rate   = {0.02, 0.7, 1800},
			.Press_Rhythm = {0.6, 0.97, 900},
			.Automation   = {0.3, 0.8, 60},
		},
		reaction_ms = 100, quiet_ms = 500, answer_ms = 1000,
		snap_angle = math.PI / 6, snap_ms = 50, still_ms = 100, still_speed = math.PI / 4, turn_ms = 1000,
		lag_ms = 100, lag_max_ms = 350, follow_ms = 2000, follow_match = 0.5, follow_turn = 0.05,
		press_rate = 15, rhythm_ms = 17, mix_same = 0.02, mix_presses = 30,
	}
}

Watch :: struct {
	using cfg: Config,
	n:         int, // players
	now:       u32, // the newest tick
	live:      []u64, // players open
	fresh:     []u64, // players with a put this tick
	input:     #soa[]Input,
	aim:       #soa[]Aim,
	press:     []Press,
	cues:      []Cues,
	follow:    []Follow,
	mix:       []Mix,
	scores:    [][Signal]Score,
	gain:      [Signal]f32, // a hit's
	loss:      [Signal]f32, // a miss's, below 0
	limit:     [Signal]f32, // h
	// Config's times in ticks. A time under a limit is one of at most this many ticks.
	reaction_t, quiet_t, answer_t, snap_t, still_t, turn_t, lag_t, rhythm_t: int,
	stride, lags, follow_n: int, // Tracking's: ticks a step; steps of lag; steps a trial
	beat:      u32, // presses on each side of a Press_Rhythm trial
	still_d, snap_d: f32, // chords: of a tick at still_speed, of a turn of snap_angle
	flags:     []Flag, // TRIALS per player: a tick raises no more
	flags_n:   int,
	allocator: mem.Allocator,
}

// What the game wrote for this tick.
@(private)
Input :: struct {
	aim:     [3]f32,
	buttons: u32,
	seen:    u32,
}

@(private)
Score :: struct {
	score:        f32,
	hits, trials: u32,
	count:        u32,
}

// False, logged, for a config that makes no sense or no memory; w then holds nothing.
init :: proc(w: ^Watch, cfg: Config, max_players: int, allocator: mem.Allocator, log: transport.Log_Proc = nil) -> bool {
	w^ = {cfg = cfg, n = max_players, allocator = allocator}
	if why := config_fault(cfg, max_players); why != "" {
		transport.logf(log, .Error, "wire: watch.init: %s", why)
		w^ = {}
		return false
	}
	// Above a press on every other tick there is nothing to see.
	if cfg.hz <= 2 * cfg.press_rate { w.signals -= {.Press_Rate} }
	w.reaction_t, w.snap_t, w.lag_t = ticks_under(w, cfg.reaction_ms), max(ticks_in(w, cfg.snap_ms), 1), ticks_under(w, cfg.lag_ms)
	w.quiet_t, w.answer_t, w.still_t = ticks_in(w, cfg.quiet_ms), ticks_in(w, cfg.answer_ms), max(ticks_in(w, cfg.still_ms), 2)
	w.turn_t, w.stride = ticks_in(w, cfg.turn_ms), max(cfg.hz / 30, 1)
	w.follow_n = max(ticks_in(w, cfg.follow_ms) / w.stride, 1)
	// Coarser ticks hide a hand's errors, which grow with the square root of the presses.
	w.rhythm_t, w.beat = max(ticks_in(w, cfg.rhythm_ms), 1), u32(BEAT * max((3600 + cfg.hz * cfg.hz - 1) / (cfg.hz * cfg.hz), 1))
	w.lags = min(ticks_in(w, cfg.lag_max_ms) / w.stride + 1, LAGS)
	w.still_d, w.snap_d = cfg.still_speed / f32(cfg.hz), 2 * math.sin(cfg.snap_angle / 2)
	for s in w.signals {
		o := cfg.odds[s]
		w.gain[s], w.loss[s] = math.ln(o.cheat / o.honest), math.ln((1 - o.cheat) / (1 - o.honest))
		// 2 log K, K * K - K = the trials' most gain: honest_flags in tools/proofs/FlagProofs.lean.
		gain := o.hourly * cfg.flag_hours * f32(card(w.signals)) * (o.cheat - o.honest)
		w.limit[s] = 2 * math.ln((1 + math.sqrt(1 + 4 * gain)) / 2)
	}
	words := (max_players + 63) / 64
	err: [9]mem.Allocator_Error
	w.live, err[0] = make([]u64, words, allocator)
	w.fresh, err[1] = make([]u64, words, allocator)
	w.input, err[2] = make(#soa[]Input, max_players, allocator)
	w.aim, err[3] = make(#soa[]Aim, max_players, allocator)
	w.press, err[4] = make([]Press, max_players, allocator)
	w.cues, err[5] = make([]Cues, max_players, allocator)
	w.follow, err[6] = make([]Follow, max_players, allocator)
	w.mix, err[7] = make([]Mix, max_players, allocator)
	w.scores, err[8] = make([][Signal]Score, max_players, allocator)
	flags_err: mem.Allocator_Error
	w.flags, flags_err = make([]Flag, max_players * TRIALS, allocator)
	ok := flags_err == nil
	for e in err { ok &&= e == nil }
	if !ok {
		transport.logf(log, .Error, "wire: watch.init: out of memory")
		destroy(w)
	}
	return ok
}

destroy :: proc(w: ^Watch) {
	delete(w.live, w.allocator)
	delete(w.fresh, w.allocator)
	delete(w.input, w.allocator)
	delete(w.aim, w.allocator)
	delete(w.press, w.allocator)
	delete(w.cues, w.allocator)
	delete(w.follow, w.allocator)
	delete(w.mix, w.allocator)
	delete(w.scores, w.allocator)
	delete(w.flags, w.allocator)
	w^ = {}
}

@(private)
config_fault :: proc(cfg: Config, max_players: int) -> string {
	if max_players < 1 { return "max_players below 1" }
	if cfg.hz < 1 || cfg.hz > 1000 { return "hz not in 1..1000" }
	if intrinsics.count_ones(cfg.fire) > FIRE_MAX { return "more than FIRE_MAX fire buttons" }
	if !(cfg.flag_hours > 0) { return "flag_hours not above 0" }
	for ms in ([]f32{cfg.reaction_ms, cfg.quiet_ms, cfg.answer_ms, cfg.snap_ms, cfg.still_ms, cfg.turn_ms, cfg.lag_ms, cfg.lag_max_ms, cfg.follow_ms, cfg.rhythm_ms}) {
		if !(ms > 0 && ms <= 60_000) { return "a time not in 0..60 s" }
	}
	if !(cfg.lag_ms < cfg.lag_max_ms) { return "lag_ms not below lag_max_ms" }
	if cfg.press_rate < 1 { return "press_rate below 1" }
	for s in cfg.signals {
		o := cfg.odds[s]
		if !(0 < o.honest && o.honest < o.cheat && o.cheat < 1) { return "odds not 0 < honest < cheat < 1" }
		if !(o.hourly * cfg.flag_hours > 1) { return "odds.hourly x flag_hours not above 1" }
	}
	return ""
}

// The whole ticks in ms.
@(private)
ticks_in :: proc(w: ^Watch, ms: f32) -> int { return int(ms * f32(w.hz) / 1000 + 0.001) }

// The most ticks that take less than ms.
@(private)
ticks_under :: proc(w: ^Watch, ms: f32) -> int { return int(math.ceil(ms * f32(w.hz) / 1000 - 0.001)) - 1 }

// Starts watching a player, by connection index, from nothing: for a new connection.
open :: proc(w: ^Watch, player: int) {
	assert(player >= 0 && player < w.n, "wire: watch.open: no such player")
	w.live[player >> 6] |= 1 << uint(player & 63)
	w.fresh[player >> 6] &~= 1 << uint(player & 63)
	w.aim[player], w.press[player], w.cues[player] = {}, {}, {act = NONE}
	w.follow[player], w.mix[player], w.scores[player] = {}, {}, {}
}

close :: proc(w: ^Watch, player: int) {
	assert(player >= 0 && player < w.n, "wire: watch.close: no such player")
	w.live[player >> 6] &~= 1 << uint(player & 63)
	w.fresh[player >> 6] &~= 1 << uint(player & 63)
}

@(private)
is_live :: #force_inline proc "contextless" (w: ^Watch, player: int) -> bool {
	return player >= 0 && player < w.n && w.live[player >> 6] & (1 << uint(player & 63)) != 0
}

// The player's input for the coming tick: the way it aims, a unit vector, its buttons down, and the
// newest snapshot tick it had (Netsync.server_seen). Only for an input that arrived: a tick without
// one (Netsync.server_input gave false) breaks off what was being measured. Ignored for a player
// not open, as are cue, act, follow and aim_reset.
put :: proc(w: ^Watch, player: int, aim: [3]f32, buttons, seen: u32) {
	if !is_live(w, player) { return }
	w.input[player] = {aim, buttons, seen}
	w.fresh[player >> 6] |= 1 << uint(player & 63)
}

// The game moved the player's aim itself (a respawn, a teleport, a turn key): the next put starts anew.
aim_reset :: proc(w: ^Watch, player: int) {
	if !is_live(w, player) { return }
	aim_break(w, player)
}

@(private)
aim_break :: #force_inline proc(w: ^Watch, p: int) {
	w.aim[p].known = false
	w.follow[p].have = 0
}

// Takes the puts, cues, acts and follows since the last call as tick now, one past the last. Returns
// the flags raised, valid until the next call.
tick :: proc(w: ^Watch, now: u32) -> []Flag {
	assert(now > w.now, "wire: watch.tick: now not past the last tick")
	skipped := w.now != 0 && now != w.now + 1
	w.now, w.flags_n = now, 0
	for wi in 0 ..< len(w.live) {
		for m := w.live[wi]; m != 0; m &= m - 1 {
			p := wi << 6 + int(intrinsics.count_trailing_zeros(m))
			fresh := w.fresh[wi] & (m & -m) != 0
			if skipped || !fresh { input_break(w, p) }
			if fresh { player_tick(w, p) }
		}
		w.fresh[wi] = 0
	}
	return w.flags[:w.flags_n]
}

@(private)
player_tick :: proc(w: ^Watch, p: int) {
	in_ := w.input[p]
	pr := &w.press[p]
	pressed := in_.buttons &~ pr.down
	if !pr.known { pressed = 0 }
	pr.known, pr.down = true, in_.buttons
	step := aim_tick(w, p, in_.aim)
	follow_tick(w, p, in_.aim)
	mix_tick(w, p, in_.buttons, pressed, math.sqrt(linalg.length2(step)))
	cues_tick(w, p, in_.seen, pressed & w.fire != 0)
	if pressed & w.fire != 0 { press_tick(w, p, pressed) }
}

// No input came for a tick: what it was is not known, so nothing is measured across it.
@(private)
input_break :: proc(w: ^Watch, p: int) {
	aim_break(w, p)
	w.follow[p].given = false
	w.cues[p].act, w.cues[p].gap = NONE, true
	for &b in w.press[p].beats { b.n = 0 }
}

// Takes one trial of signal s for player p.
@(private)
trial :: proc(w: ^Watch, s: Signal, p: int, hit: bool) {
	if s not_in w.signals { return }
	c := &w.scores[p][s]
	c.score += w.gain[s] if hit else w.loss[s]
	if c.score <= 0 {
		c.score, c.hits, c.trials = 0, 0, 0
		return
	}
	c.hits += u32(hit)
	c.trials += 1
	if c.score < w.limit[s] { return }
	c.count += 1
	w.flags[w.flags_n] = {u32(p), s, w.now, c.hits, c.trials, c.score, c.count}
	w.flags_n += 1
	c.score, c.hits, c.trials = w.limit[s] / 2, 0, 0
}
