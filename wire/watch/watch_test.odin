package watch

import "core:log"
import "core:math"
import "core:math/linalg"
import "core:math/rand"
import "core:testing"

FIRE :: 1

@(private = "file")
gen_make :: proc(state: ^rand.Default_Random_State, seed: u64) -> rand.Generator {
	state^ = rand.create(seed)
	return rand.default_random_generator(state)
}

// How a modelled player's client runs, and the numbers of the hand, or of the cheat, that plays.
@(private = "file")
Model :: struct {
	fps:    f64,
	loss:   f32, // the share of its inputs that never arrive
	hitch:  f32, // the chance of a frame of 0.15 to 0.3 s
	cheat:  bool,
	speed:  f64, // each model's own: what it means is said there
	spread: f64,
	extra:  f64,
	turns:  f64, // follow_move: the seconds a target runs one way
}

// A modelled player: move works out its aim and buttons at the time of the client's frame.
@(private = "file")
Player :: struct {
	using m:   Model,
	g:         rand.Generator,
	frame:     f64, // the time of the frame shown
	frame_end: f64,
	newest:    u32, // the newest snapshot it has
	yaw:       f64,
	buttons:   u32,
	from, to, start, length: f64,
	press, up: f64,
	cue_at:    f64, // when the open cue is given
	cue_snap:  u32, // its snapshot, 0 for none given
	target, target_v, target_turn: f64,
	eye, eye_v, eye_turn: f64,
	aim_err:   f64,
	past:      [64]f64, // the target at the last frames' times, by tick
}

@(private = "file")
Move :: #type proc(w: ^Watch, i: int, p: ^Player, now: f64, tick: u32)

// Runs every model for seconds at hz and gives each one's hits and trials of s. With flags false,
// scores only count, which shows the rates that Config.odds claims.
@(private = "file")
model_run :: proc(t: ^testing.T, w: ^Watch, s: Signal, hz, seconds: int, models: []Model, move: Move, flags := false) {
	state: rand.Default_Random_State
	g := gen_make(&state, u64(hz) * 1000 + u64(s))
	cfg := config_default(hz, FIRE)
	cfg.signals = {s}
	if !testing.expect(t, init(w, cfg, len(models), context.allocator)) { return }
	if !flags { w.gain[s], w.loss[s], w.limit[s] = 1, 1, max(f32) }
	players := make([]Player, len(models))
	defer delete(players)
	for m, i in models {
		players[i] = {m = m, g = g, frame_end = rand.float64(g) / m.fps}
		open(w, i)
	}
	for now in u32(1) ..= u32(seconds * hz) {
		for &p, i in players {
			time := f64(now) / f64(hz)
			for _ in 0 ..< 1000 {
				if p.frame_end > time { break }
				p.frame = p.frame_end
				p.frame_end += rand.float64_range(0.15, 0.3, g) if rand.float32(g) < p.hitch else 1 / p.fps
				move(w, i, &p, p.frame, now)
			}
			// 40 ms behind, unevenly; what the client has only gets newer.
			behind := u32((0.04 + 0.02 * rand.float64(g)) * f64(hz)) + 1
			p.newest = max(p.newest, now - min(now, behind))
			move(w, i, &p, -1, now)
			if rand.float32(g) < p.loss { continue }
			put(w, i, {f32(-math.sin(p.yaw)), 0, f32(-math.cos(p.yaw))}, p.buttons, p.newest)
		}
		tick(w, now)
	}
}

// The clients people have, from 12 frames a second to 240, some with lost inputs and hitches.
@(private = "file")
clients :: proc(models: []Model, m: Model) {
	rates := [?]f64{12, 15, 20, 30, 60, 90, 144, 240}
	for &o, i in models {
		o = m
		o.fps, o.loss, o.hitch = rates[i % 8], 0.01 * f32(i / 8 % 3), 0.002 * f32(i / 8 % 2)
	}
}

// Logs the rate of hits and holds it to what Config.odds says of a player, or of a cheat.
@(private = "file")
rate_check :: proc(t: ^testing.T, w: ^Watch, s: Signal, hz: int, cheat: bool, trials_min: u32, what: string) {
	hits, trials: u32
	for sc in w.scores {
		hits += sc[s].hits
		trials += sc[s].trials
	}
	rate, o := f32(hits) / f32(max(trials, 1)), w.odds[s]
	log.infof("%v at %d Hz, %s: %.3f of %d trials hit", s, hz, what, rate, trials)
	testing.expectf(t, trials >= trials_min, "%v at %d Hz, %s: %d trials", s, hz, what, trials)
	testing.expectf(t, rate >= o.cheat if cheat else rate <= o.honest, "%v at %d Hz, %s: %d hits of %d, %.3f where the odds say %.3f", s, hz, what, hits, trials, rate, o.cheat if cheat else o.honest)
}

// Both sides of a signal at the rates games run at: people at each of them, cheats at 60.
@(private = "file")
both_run :: proc(t: ^testing.T, s: Signal, move: Move, hand, cheat: Model, minutes: int, trials_min: u32) {
	for hz in ([]int{20, 30, 60, 128}) {
		w: Watch
		models: [48]Model
		clients(models[:], hand)
		model_run(t, &w, s, hz, minutes * 60, models[:], move)
		rate_check(t, &w, s, hz, false, trials_min if s in w.signals else 0, "people")
		destroy(&w)
	}
	w: Watch
	models: [8]Model
	clients(models[:], cheat)
	for &m in models { m.fps, m.cheat = max(m.fps, 60), true }
	model_run(t, &w, s, 60, minutes * 60, models[:], move)
	rate_check(t, &w, s, 60, true, 1, "cheats")
	destroy(&w)
	// And with the config's own odds, every cheat is flagged and no person is.
	mixed: [56]Model
	copy(mixed[:8], models[:])
	clients(mixed[8:], hand)
	model_run(t, &w, s, 60, 60 * 60, mixed[:], move, flags = true)
	defer destroy(&w)
	for m, i in mixed { testing.expectf(t, (w.scores[i][s].count > 0) == m.cheat, "%v: player %d, %v, has %d flags", s, i, m, w.scores[i][s].count) }
}

// The share of a hand's move done at x in 0..1: least jerk, the bell-shaped speed of aimed moves.
@(private = "file")
hand_share :: proc(done: f64) -> f64 {
	x := clamp(done, 0, 1)
	return x * x * x * (10 - 15 * x + 6 * x * x)
}

// Turns of 5 to 170 degrees, still for 0.2 to 1 s between. speed: the least time one takes; spread:
// the seconds each doubling of the angle adds.
@(private = "file")
turn_move :: proc(w: ^Watch, i: int, p: ^Player, now: f64, tick: u32) {
	if now < 0 { return }
	if now > p.start + p.length {
		by := rand.float64_range(5, 170, p.g)
		p.start, p.from = now + rand.float64_range(0.2, 1, p.g), p.to
		p.to += by * math.RAD_PER_DEG * (1 if rand.int31(p.g) & 1 == 0 else -1)
		p.length = (p.speed + p.spread * math.log2(by / 4 + 1)) * rand.float64_range(0.6, 1.4, p.g)
	}
	p.yaw = p.from + (p.to - p.from) * hand_share((now - p.start) / p.length)
}

// Even the fastest hands, 0.1 s for a flick, take longer than an aim bot that turns in two frames.
@(test)
watch_snap :: proc(t: ^testing.T) {
	both_run(t, .Snap, turn_move, {speed = 0.06, spread = 0.03}, {speed = 0.015, spread = 0}, 20, 1000)
}

// A cue every few seconds and one press for it. speed: the seconds from the frame that shows it to
// the press; spread: of those; extra: the share of guesses, pressed at any time around it.
@(private = "file")
cue_move :: proc(w: ^Watch, i: int, p: ^Player, now: f64, tick_now: u32) {
	time := f64(tick_now) / f64(w.hz)
	if now < 0 {
		if p.cue_snap != 0 && p.buttons & FIRE != 0 { act(w, i, 7) }
		if p.cue_snap == 0 && time >= p.cue_at {
			p.cue_snap, p.press = tick_now, 0
			cue(w, i, 7, tick_now)
			if rand.float64(p.g) < p.extra { p.press = time + rand.float64_range(0.01, 0.4, p.g) }
		}
		return
	}
	if p.cue_snap != 0 && p.press == 0 && p.newest >= p.cue_snap {
		p.press = now + max(rand.float64_normal(p.speed, p.spread, p.g), p.speed / 2)
	}
	p.buttons = 0
	if p.cue_snap != 0 && p.press != 0 && now >= p.press {
		p.buttons = FIRE
		if now >= p.press + 0.06 { p.cue_snap, p.cue_at = 0, now + rand.float64_range(1.5, 4, p.g) }
	}
}

@(test)
watch_reaction :: proc(t: ^testing.T) {
	both_run(t, .Reaction, cue_move, {speed = 0.2, spread = 0.03, extra = 0.15}, {speed = 0.03, spread = 0.02}, 20, 1000)
}

// Follows a target 15 m off that runs from side to side at up to 6 m/s and turns when it likes.
// speed: the seconds the aim is behind it; spread: the aim's own error in radians; extra: the speed
// in m/s at which the player moves itself, which it makes up for at once. A person knows how delayed
// its eyes are and aims ahead by as much, so it is behind only when the target turns.
@(private = "file")
follow_move :: proc(w: ^Watch, i: int, p: ^Player, now: f64, tick_now: u32) {
	step := 1 / f64(w.hz)
	if now >= 0 {
		// What the client shows at this frame, speed ago as the hand answers it.
		back := clamp(int(p.speed * f64(w.hz) + 0.5), 0, 63)
		seen, before := p.past[(int(tick_now) + 63 - back) % 64], p.past[(int(tick_now) + 62 - back) % 64]
		if !p.cheat { seen += (seen - before) * f64(back) }
		p.aim_err += rand.float64_normal(0, p.spread, p.g) - p.aim_err * 0.2
		p.yaw = -math.atan2(seen - p.eye, 15) + p.aim_err
		return
	}
	time := f64(tick_now) * step
	if time >= p.target_turn {
		p.target_v = (6 if p.target_v <= 0 else -6) * rand.float64_range(0.5, 1, p.g)
		p.target_turn = time + rand.float64_range(0.3, 1.4, p.g) * p.turns
	}
	if time >= p.eye_turn {
		p.eye_v = p.extra if p.eye_v <= 0 else -p.extra
		p.eye_turn = time + rand.float64_range(0.2, 1, p.g)
	}
	p.target += (p.target_v - p.target * 0.5) * step
	p.eye += (p.eye_v - p.eye * 0.5) * step
	p.past[tick_now % 64] = p.target
	follow(w, i, 7, {f32(p.eye), 0, 0}, {f32(p.target), 0, -15})
}

@(test)
watch_tracking :: proc(t: ^testing.T) {
	cheat := Model{speed = 0.02, spread = 0.0005, extra = 5, turns = 0.7}
	both_run(t, .Tracking, follow_move, {speed = 0.19, spread = 0.002, extra = 5, turns = 0.7}, cheat, 20, 1000)
	both_run(t, .Tracking, follow_move, {speed = 0.17, spread = 0.001, turns = 4}, cheat, 20, 1000) // long runs
	both_run(t, .Tracking, follow_move, {speed = 0.2, spread = 0.06, extra = 5, turns = 0.7}, cheat, 20, 0) // a poor aim
}

// Presses one button on and on. speed: the seconds from press to press; spread: the share of that by
// which each differs from the one before; extra: the seconds of a pause, which comes now and then.
@(private = "file")
press_move :: proc(w: ^Watch, i: int, p: ^Player, now: f64, tick_now: u32) {
	if now < 0 { return }
	if now >= p.press + p.length {
		p.press += p.length
		p.length = p.speed * max(1 + rand.float64_normal(0, p.spread, p.g), 0.3)
		if rand.float64(p.g) < 0.005 { p.length += p.extra }
	}
	p.buttons = FIRE if now < p.press + p.speed * 0.5 else 0
}

@(test)
watch_press_rhythm :: proc(t: ^testing.T) {
	both_run(t, .Press_Rhythm, press_move, {speed = 0.14, spread = 0.05, extra = 1.5}, {speed = 0.1}, 20, 100)
}

@(test)
watch_press_rate :: proc(t: ^testing.T) {
	both_run(t, .Press_Rate, press_move, {speed = 0.077, spread = 0.12, extra = 0.5}, {speed = 0.055, spread = 0.1}, 20, 500)
}

// Plays in rounds: a key held, a turn, a few shots, over and over. speed: the length of a round in
// seconds; spread: how much a person's rounds differ, 0 for a macro.
@(private = "file")
round_move :: proc(w: ^Watch, i: int, p: ^Player, now: f64, tick_now: u32) {
	if now < 0 { return }
	if now >= p.start + p.length {
		vary :: proc(p: ^Player) -> f64 { return max(1 + rand.float64_normal(0, p.spread, p.g), 0.2) }
		p.start += p.length
		p.length = p.speed * vary(p)
		p.press, p.up = 0.5 * p.length * vary(p), 0.25 * p.length * vary(p) // how long the key is down, the time of the shots
		p.from, p.to = p.to, p.to + 0.8 * vary(p)
	}
	at := now - p.start
	p.buttons = 2 if at < p.press else 0
	if at > p.up && at < p.up + 0.6 && int((at - p.up) / 0.1) & 1 == 0 { p.buttons |= FIRE }
	p.yaw = p.from + (p.to - p.from) * hand_share(at / (0.2 * p.length))
}

@(test)
watch_automation :: proc(t: ^testing.T) {
	both_run(t, .Automation, round_move, {speed = 4, spread = 0.25}, {speed = 4}, 30, 1000)
}

// Trials that hit as often as Config.odds lets an honest player's raise no more flags than one in
// flag_hours for all the signals; a cheat's rate raises one in few trials, the next in fewer.
@(test)
watch_flag_rate :: proc(t: ^testing.T) {
	state: rand.Default_Random_State
	g := gen_make(&state, 1)
	cfg := config_default(60, FIRE)
	cfg.flag_hours = 10
	w: Watch
	if !testing.expect(t, init(&w, cfg, 1, context.allocator)) { return }
	defer destroy(&w)
	open(&w, 0)
	first_all, next_all := 0, 0
	for s in Signal {
		o := cfg.odds[s]
		flags := 0
		RUNS :: 100 // times flag_hours
		for _ in 0 ..< int(o.hourly * cfg.flag_hours) * RUNS {
			w.flags_n = 0
			trial(&w, s, 0, rand.float32(g) < o.honest)
			flags += w.flags_n
		}
		// Each signal has a sixth of the flags; 4 standard deviations over it.
		allowed := f64(RUNS) / len(Signal)
		testing.expectf(t, f64(flags) <= allowed + 4 * math.sqrt(allowed), "%v: %d flags where %.0f are allowed", s, flags, allowed)
		trials_to_flag :: proc(w: ^Watch, s: Signal, g: rand.Generator) -> int {
			w.flags_n = 0
			for n in 1 ..= 1000 {
				trial(w, s, 0, rand.float32(g) < w.odds[s].cheat)
				if w.flags_n > 0 { return n }
			}
			return 1000
		}
		first, next := 0, 0
		for _ in 0 ..< 200 {
			w.scores[0][s] = {}
			first += trials_to_flag(&w, s, g)
			testing.expect_value(t, w.scores[0][s].score, w.limit[s] / 2)
			next += trials_to_flag(&w, s, g)
			testing.expect_value(t, w.scores[0][s].count, 2)
		}
		log.infof("%v: %d false flags where %.0f are allowed; a cheat's first flag after %.1f trials, the next after %.1f", s, flags, allowed, f64(first) / 200, f64(next) / 200)
		testing.expectf(t, first < 60 * 200, "%v: %d trials", s, first / 200)
		first_all += first
		next_all += next
	}
	testing.expect(t, f64(next_all) < 0.65 * f64(first_all))
}

// One player watched for one signal at 60 ticks a second, every trial only counted.
@(private = "file")
one_make :: proc(t: ^testing.T, w: ^Watch, s: Signal) -> bool {
	cfg := config_default(60, FIRE)
	cfg.signals = {s}
	if !testing.expect(t, init(w, cfg, 65, context.allocator)) { return false }
	w.gain[s], w.loss[s], w.limit[s] = 1, 1, max(f32)
	open(w, 64)
	return true
}

@(private = "file")
trials_expect :: proc(t: ^testing.T, w: ^Watch, s: Signal, hits, trials: u32, loc := #caller_location) {
	testing.expect_value(t, w.scores[64][s].hits, hits, loc)
	testing.expect_value(t, w.scores[64][s].trials, trials, loc)
}

AHEAD :: [3]f32{0, 0, -1}
RIGHT :: [3]f32{1, 0, 0}

// n ticks of one aim and one set of buttons, with the snapshot of the tick before.
@(private = "file")
hold :: proc(w: ^Watch, n: int, aim: [3]f32 = AHEAD, buttons: u32 = 0) {
	for _ in 0 ..< n {
		put(w, 64, aim, buttons, w.now)
		tick(w, w.now + 1)
	}
}

@(test)
watch_snap_edges :: proc(t: ^testing.T) {
	w: Watch
	if !one_make(t, &w, .Snap) { return }
	defer destroy(&w)
	mid := [3]f32{math.SQRT_TWO / 2, 0, -math.SQRT_TWO / 2}
	small := [3]f32{math.sin(f32(0.5)), 0, -math.cos(f32(0.5))} // under 30 degrees
	hold(&w, 10)
	hold(&w, 5, RIGHT) // the first still tick is the one after the turn: five ticks are four of them
	trials_expect(t, &w, .Snap, 0, 0)
	hold(&w, 2, RIGHT)
	trials_expect(t, &w, .Snap, 1, 1)
	// Three ticks are 50 ms, the fourth is too long.
	hold(&w, 2, mid)
	hold(&w, 10)
	trials_expect(t, &w, .Snap, 2, 2)
	hold(&w, 3, mid)
	hold(&w, 10, RIGHT)
	trials_expect(t, &w, .Snap, 2, 3)
	// Too small a turn, a turn out of motion, and one the game made are none.
	hold(&w, 10)
	trials_expect(t, &w, .Snap, 3, 4)
	hold(&w, 10, small)
	hold(&w, 10)
	for i in 0 ..< 20 { hold(&w, 1, mid if i & 1 == 0 else AHEAD) }
	hold(&w, 10, RIGHT)
	trials_expect(t, &w, .Snap, 3, 5) // the shaking is one long turn
	aim_reset(&w, 64)
	hold(&w, 10)
	trials_expect(t, &w, .Snap, 3, 5)
	// Nor is one across an input that never came, or across ticks that were not watched.
	tick(&w, w.now + 1)
	hold(&w, 10, RIGHT)
	trials_expect(t, &w, .Snap, 3, 5)
	put(&w, 64, AHEAD, 0, w.now)
	tick(&w, w.now + 2)
	hold(&w, 10)
	trials_expect(t, &w, .Snap, 3, 5)
	// A turn of a second and more is no trial.
	for i in 0 ..< 62 { hold(&w, 1, mid if i & 1 == 0 else AHEAD) }
	hold(&w, 10, RIGHT)
	trials_expect(t, &w, .Snap, 3, 5)
}

@(test)
watch_reaction_edges :: proc(t: ^testing.T) {
	w: Watch
	if !one_make(t, &w, .Reaction) { return }
	defer destroy(&w)
	// A press for key 7, wait ticks after the first input that has the cue.
	answer :: proc(w: ^Watch, wait: int, key: u32 = 7, press := true) {
		cue(w, 64, 7, w.now + 1)
		hold(w, 1) // has the snapshot before the cue's
		hold(w, wait)
		act(w, 64, key)
		hold(w, 1, buttons = FIRE if press else 2)
		hold(w, 90)
	}
	answer(&w, 0)
	trials_expect(t, &w, .Reaction, 1, 1)
	answer(&w, 5) // 83 ms
	trials_expect(t, &w, .Reaction, 2, 2)
	answer(&w, 6) // 100 ms
	trials_expect(t, &w, .Reaction, 2, 3)
	answer(&w, 60)
	trials_expect(t, &w, .Reaction, 2, 4)
	answer(&w, 61) // over a second
	trials_expect(t, &w, .Reaction, 2, 4)
	answer(&w, 3, key = 8)
	answer(&w, 3, press = false)
	trials_expect(t, &w, .Reaction, 2, 4)
	// A guess: the press comes with the snapshot before the cue's; the second press is no answer.
	cue(&w, 64, 7, w.now + 1)
	act(&w, 64, 7)
	hold(&w, 1, buttons = FIRE)
	hold(&w, 1)
	act(&w, 64, 7)
	hold(&w, 1, buttons = FIRE)
	hold(&w, 90)
	trials_expect(t, &w, .Reaction, 2, 4)
	// Firing all the time, up to half a second before the cue was seen.
	hold(&w, 1, buttons = FIRE)
	hold(&w, 28) // the cue is seen 30 ticks after the press
	answer(&w, 3)
	trials_expect(t, &w, .Reaction, 2, 4)
	hold(&w, 1, buttons = FIRE)
	hold(&w, 29)
	answer(&w, 3)
	trials_expect(t, &w, .Reaction, 3, 5)
	// Out of sight again, or first seen after an input that never came: not known, so no trial.
	cue(&w, 64, 7, w.now)
	cue_end(&w, 64, 7)
	act(&w, 64, 7)
	hold(&w, 1, buttons = FIRE)
	hold(&w, 90)
	cue(&w, 64, 7, w.now + 1)
	tick(&w, w.now + 1)
	hold(&w, 1)
	act(&w, 64, 7)
	hold(&w, 1, buttons = FIRE)
	hold(&w, 90)
	trials_expect(t, &w, .Reaction, 3, 5)
	// One cue more than there is room for takes the place of the oldest.
	for i in 0 ..= u32(CUES) {
		cue(&w, 64, 100 + i, w.now)
		hold(&w, 1)
	}
	act(&w, 64, 100)
	hold(&w, 1, buttons = FIRE)
	trials_expect(t, &w, .Reaction, 3, 5)
	// The same key starts again in its own place, which leaves another as the oldest.
	hold(&w, 1)
	cue(&w, 64, 100 + CUES, w.now)
	testing.expect_value(t, w.cues[64].held, 0xFF)
	testing.expect_value(t, w.cues[64].key, [CUES]u32{108, 101, 102, 103, 104, 105, 106, 107})
	cue(&w, 64, 200, w.now)
	testing.expect_value(t, w.cues[64].key, [CUES]u32{108, 200, 102, 103, 104, 105, 106, 107})
}

@(test)
watch_press_edges :: proc(t: ^testing.T) {
	w: Watch
	if !one_make(t, &w, .Press_Rate) { return }
	press :: proc(w: ^Watch, n: int) {
		for _ in 0 ..< n {
			hold(w, 1, buttons = FIRE)
			hold(w, 1)
		}
		hold(w, 60 - int(w.now % 60))
	}
	hold(&w, 1, buttons = FIRE) // down from before it was watched: no press
	testing.expect_value(t, w.press[64].fired, 0)
	hold(&w, 59)
	press(&w, 15) // at the limit: a miss
	press(&w, 16) // a hit
	press(&w, 4) // too few to say
	press(&w, 5)
	press(&w, 1)
	trials_expect(t, &w, .Press_Rate, 1, 3)
	destroy(&w)
	if !one_make(t, &w, .Press_Rhythm) { return }
	defer destroy(&w)
	// 33 presses 10 ticks apart are one trial; each 32 more another.
	beat :: proc(w: ^Watch, n: int, gap := 10) {
		for _ in 0 ..< n {
			hold(w, 1, buttons = FIRE)
			hold(w, gap - 1)
		}
	}
	hold(&w, 1)
	beat(&w, 32)
	trials_expect(t, &w, .Press_Rhythm, 0, 0)
	beat(&w, 1)
	trials_expect(t, &w, .Press_Rhythm, 1, 1)
	beat(&w, 32)
	trials_expect(t, &w, .Press_Rhythm, 2, 2)
	beat(&w, 16) // half in a slower beat
	beat(&w, 16, 11)
	trials_expect(t, &w, .Press_Rhythm, 2, 3)
	// A pause of over a second, and an input that never came, start anew.
	hold(&w, 61)
	beat(&w, 20)
	hold(&w, 61)
	beat(&w, 20)
	tick(&w, w.now + 1)
	beat(&w, 20)
	trials_expect(t, &w, .Press_Rhythm, 2, 3)
}

// Another target, a tick with none and an input that never came each start following anew.
@(test)
watch_tracking_edges :: proc(t: ^testing.T) {
	w: Watch
	if !one_make(t, &w, .Tracking) { return }
	defer destroy(&w)
	at :: proc(w: ^Watch, n: int, key: u32) {
		for _ in 0 ..< n {
			follow(w, 64, key, {}, {0, 0, -15})
			hold(w, 1)
		}
	}
	f := &w.follow[64]
	at(&w, 41, 7)
	testing.expect_value(t, f.have, u8(w.lags))
	testing.expect_value(t, f.n, u16(40 / w.stride - w.lags + 1))
	at(&w, 1, 8)
	testing.expect_value(t, f.have, 1)
	at(&w, 4, 8)
	testing.expect_value(t, f.have, 3)
	hold(&w, 1)
	testing.expect_value(t, f.have, 0)
	at(&w, 5, 8)
	testing.expect_value(t, f.have, 3)
	tick(&w, w.now + 1)
	at(&w, 1, 8)
	testing.expect_value(t, f.have, 1)
	aim_reset(&w, 64)
	at(&w, 1, 8)
	testing.expect_value(t, f.have, 1)
	// Keeping the aim on a target that stands still while moving oneself answers nothing.
	for i in 0 ..< 100 {
		x := 0.1 * f32(i % 20)
		follow(&w, 64, 9, {x, 0, 0}, {0, 0, -15})
		to := linalg.normalize([3]f32{-x, 0, -15})
		hold(&w, 1, to)
	}
	testing.expect(t, f.n > 30 && f.aa < 1e-9 && f.uu[0] == 0, "own movement")
}

@(test)
watch_automation_edges :: proc(t: ^testing.T) {
	w: Watch
	if !one_make(t, &w, .Automation) { return }
	defer destroy(&w)
	// A minute with a key down for held ticks, presses of fire and the aim moved sway times.
	minute :: proc(w: ^Watch, held, presses, sway: int) {
		for i in 0 ..< 3600 {
			buttons := u32(2 if i < held else 0) | (FIRE if i < 2 * presses && i & 1 == 1 else 0)
			hold(w, 1, RIGHT if i < sway && i & 1 == 1 else AHEAD, buttons)
		}
	}
	minute(&w, 1000, 100, 200) // nothing to compare it with
	trials_expect(t, &w, .Automation, 0, 0)
	minute(&w, 1000, 100, 200)
	trials_expect(t, &w, .Automation, 1, 1)
	minute(&w, 1000, 28, 200) // too few presses: with the key's, 29
	minute(&w, 1000, 28, 200)
	trials_expect(t, &w, .Automation, 1, 1)
	// One thing that differs by more than mix_same makes another minute.
	minute(&w, 1100, 100, 200)
	trials_expect(t, &w, .Automation, 1, 2)
	minute(&w, 1000, 110, 200)
	trials_expect(t, &w, .Automation, 1, 3)
	minute(&w, 1000, 100, 220)
	trials_expect(t, &w, .Automation, 1, 4)
	// The last four are 1000 100, 1100 100, 110 and 220: one of them, and then not the first two.
	minute(&w, 1100, 100, 200)
	trials_expect(t, &w, .Automation, 2, 5)
	minute(&w, 2000, 100, 200)
	minute(&w, 2500, 100, 200)
	minute(&w, 3000, 100, 200)
	trials_expect(t, &w, .Automation, 2, 8)
	minute(&w, 1000, 100, 200)
	trials_expect(t, &w, .Automation, 2, 9)
}

// Nothing is done for a player who is not open, and open forgets all of the one before.
@(test)
watch_players :: proc(t: ^testing.T) {
	w: Watch
	cfg := config_default(60, FIRE)
	if !testing.expect(t, init(&w, cfg, 65, context.allocator)) { return }
	defer destroy(&w)
	for p in ([]int{-1, 0, 65, 1000}) {
		put(&w, p, AHEAD, FIRE, 1)
		cue(&w, p, 7, 1)
		act(&w, p, 7)
		cue_end(&w, p, 7)
		follow(&w, p, 7, {}, AHEAD)
		aim_reset(&w, p)
	}
	testing.expect_value(t, len(tick(&w, 1)), 0)
	testing.expect(t, w.input[0] == {} && w.cues[0].held == 0 && !w.follow[0].given)
	open(&w, 64)
	for i in 1 ..= 5 {
		w.flags_n = 0
		for w.flags_n == 0 { trial(&w, .Snap, 64, true) }
		f := w.flags[0]
		testing.expect(t, f.player == 64 && f.signal == .Snap && f.tick == 1 && f.count == u32(i), "flag")
		testing.expect(t, f.hits == f.trials && f.score >= w.limit[.Snap])
		if i > 1 { testing.expect_value(t, f.trials, u32(math.ceil(w.limit[.Snap] / 2 / w.gain[.Snap]))) }
	}
	// Clean play buys no credit.
	open(&w, 64)
	testing.expect_value(t, w.scores[64][.Snap], Score{})
	for _ in 0 ..< 1000 { trial(&w, .Snap, 64, false) }
	testing.expect_value(t, w.scores[64][.Snap], Score{})
	w.flags_n = 0
	for w.flags_n == 0 { trial(&w, .Snap, 64, true) }
	testing.expect_value(t, w.flags[0].trials, u32(math.ceil(w.limit[.Snap] / w.gain[.Snap])))
	close(&w, 64)
	put(&w, 64, AHEAD, 0, 1)
	testing.expect(t, w.fresh[1] == 0)
}

@(test)
watch_config :: proc(t: ^testing.T) {
	bad :: proc(t: ^testing.T, change: proc(c: ^Config), players := 4, loc := #caller_location) {
		w: Watch
		cfg := config_default(60, FIRE)
		change(&cfg)
		testing.expect(t, !init(&w, cfg, players, context.allocator), loc = loc)
		testing.expect(t, w.live == nil && w.n == 0, loc = loc)
	}
	bad(t, proc(c: ^Config) {}, players = 0)
	bad(t, proc(c: ^Config) { c.hz = 0 })
	bad(t, proc(c: ^Config) { c.hz = 1001 })
	bad(t, proc(c: ^Config) { c.fire = 0x1F })
	bad(t, proc(c: ^Config) { c.flag_hours = 0 })
	bad(t, proc(c: ^Config) { c.flag_hours = math.nan_f32() })
	bad(t, proc(c: ^Config) { c.snap_ms = 0 })
	bad(t, proc(c: ^Config) { c.rhythm_ms = 70_000 })
	bad(t, proc(c: ^Config) { c.lag_ms = c.lag_max_ms })
	bad(t, proc(c: ^Config) { c.press_rate = 0 })
	bad(t, proc(c: ^Config) { c.odds[.Snap].honest = 0 })
	bad(t, proc(c: ^Config) { c.odds[.Snap].cheat = 0.1 })
	bad(t, proc(c: ^Config) { c.odds[.Snap].cheat = 1 })
	bad(t, proc(c: ^Config) { c.odds[.Snap].hourly = 0.001 })
	w: Watch
	cfg := config_default(30, FIRE)
	cfg.odds[.Snap] = {} // a signal that is off needs no odds
	cfg.signals -= {.Snap}
	testing.expect(t, init(&w, cfg, 1, context.allocator))
	testing.expect_value(t, w.signals, bit_set[Signal]{.Reaction, .Tracking, .Press_Rhythm, .Automation})
	destroy(&w)
	// At every tick rate there is, the rings and the counters hold.
	for hz in 1 ..= 1000 {
		testing.expect(t, init(&w, config_default(hz, FIRE), 1, context.allocator))
		testing.expectf(t, w.lags <= LAGS && w.stride < 255 && w.lag_t < w.lags * w.stride, "%d Hz", hz)
		destroy(&w)
	}
}
