package watch

import "base:intrinsics"
import "core:math"
import "core:math/linalg"

// ---- Snap

@(private)
Aim :: struct {
	at:    [3]f32, // the last tick's
	from:  [3]f32, // where the turn began
	still: u16, // ticks in a row the aim was still, held at still_t
	turn:  u16, // ticks since the turn began, 0 for none
	len:   u16, // of those, up to the last one that moved
	known: bool, // at is the tick before's
}

// Takes the player's aim: gives its step since the last tick (a chord), 0 when there was no last tick. A turn begins with a move out of still_t still ticks and ends with still_t more.
@(private)
aim_tick :: proc(w: ^Watch, p: int, aim: [3]f32) -> (step: [3]f32) {
	a := &w.aim[p]
	if !a.known {
		a.at, a.still, a.turn, a.known = aim, 0, 0, true
		return {}
	}
	step = aim - a.at
	if linalg.length2(step) <= w.still_d * w.still_d {
		a.still = min(a.still + 1, u16(w.still_t))
		if a.turn > 0 {
			a.turn += 1
			if int(a.still) == w.still_t {
				a.turn = 0
				if linalg.length2(aim - a.from) >= w.snap_d * w.snap_d { trial(w, .Snap, p, int(a.len) <= w.snap_t) }
			}
		}
	} else {
		if a.turn > 0 {
			a.turn += 1
			a.len = a.turn
		} else if int(a.still) == w.still_t {
			a.from, a.turn, a.len = a.at, 1, 1
		}
		a.still = 0
	}
	if int(a.turn) > w.turn_t { a.turn = 0 }
	a.at = aim
	return step
}

// ---- Reaction

@(private)
NONE :: max(u32) // no key

@(private)
Cues :: struct {
	key:  [CUES]u32,
	tick: [CUES]u32, // the snapshot tick that first showed it
	seen: [CUES]u32, // the input tick that first had that snapshot, 0 for none yet
	held: u8, // bit i: cue i is open
	act:  u32, // the key acted on this tick, NONE for none
	gap:  bool, // the tick before had no input
}

// Something the player may answer came into its sight: key (an enemy's id, not max(u32)) is in the
// snapshots from tick snap on, and was hidden or out of view before. A key that is open starts again.
// When the packet that first had it is lost, the client gets it a round trip later than this counts
// from: loss makes a player look slower, never faster.
cue :: proc(w: ^Watch, player: int, key, snap: u32) {
	assert(key != NONE, "wire: watch.cue: key max(u32)")
	if !is_live(w, player) { return }
	c := &w.cues[player]
	at, oldest := -1, 0
	for i in 0 ..< CUES {
		if c.held & (1 << uint(i)) == 0 {
			if at < 0 { at = i }
		} else if c.key[i] == key {
			at = i
			break
		}
		if c.tick[i] < c.tick[oldest] { oldest = i }
	}
	if at < 0 { at = oldest }
	c.key[at], c.tick[at], c.seen[at] = key, snap, 0
	c.held |= 1 << uint(at)
}

// It went out of sight again.
cue_end :: proc(w: ^Watch, player: int, key: u32) {
	if !is_live(w, player) { return }
	c := &w.cues[player]
	for i in 0 ..< CUES { if c.key[i] == key { c.held &~= 1 << uint(i) } }
}

// The input of the coming tick acts on key, such as a shot that is aimed at it. It counts when that
// input also presses a fire button: call it for a press, not for a button held.
act :: proc(w: ^Watch, player: int, key: u32) {
	assert(key != NONE, "wire: watch.act: key max(u32)")
	if !is_live(w, player) { return }
	w.cues[player].act = key
}

@(private)
cues_tick :: proc(w: ^Watch, p: int, seen: u32, fire: bool) {
	c := &w.cues[p]
	for m := c.held; m != 0; m &= m - 1 {
		i := int(intrinsics.count_trailing_zeros(m))
		if c.seen[i] == 0 && seen >= c.tick[i] {
			// An input that never came may have had the snapshot first: when it was seen is not known.
			if c.gap {
				c.held &~= 1 << uint(i)
				continue
			}
			c.seen[i] = w.now
		}
		acted := fire && c.act == c.key[i]
		if c.seen[i] == 0 { continue }
		took := int(w.now - c.seen[i])
		if took > w.answer_t {
			c.held &~= 1 << uint(i)
			continue
		}
		if !acted { continue }
		c.held &~= 1 << uint(i)
		// The press before this one (press_tick runs after): a player firing anyway, or at a guess,
		// answers nothing.
		last := w.press[p].fired
		if last != 0 && last + u32(w.quiet_t) >= c.seen[i] { continue }
		trial(w, .Reaction, p, took <= w.reaction_t)
	}
	c.act, c.gap = NONE, false
}

// ---- Tracking

@(private)
Follow :: struct {
	// What follow gave for this tick, and what stood at the last step.
	key, last_key:       u32,
	eye:                 [3]f32,
	target, last_target: [3]f32,
	to, last_aim:        [3]f32, // the way to the target, the aim
	given:               bool,
	wait:                u8, // ticks since the last step
	have:                u8, // steps in a row the target's motion is known, held at lags; 0 for no last step
	n:                   u16, // steps summed
	mean_u, mean_a:      [3]f32, // the slow part of both motions
	aa:                  f32, // the sum of the aim's motion squared
	// Per lag: the target's motion that many steps ago; its square summed; its product with the
	// aim's summed.
	u:                   [3][LAGS]f32,
	uu, ua:              [LAGS]f32,
}

// The player's aim follows key this tick: the nearest enemy to its crosshair within a few degrees,
// say. eye is where the player looks from; target is where it saw the enemy, at the tick of
// Netsync.server_seen (Netsync.server_past). Ticks the player follows nothing have no call.
follow :: proc(w: ^Watch, player: int, key: u32, eye, target: [3]f32) {
	if !is_live(w, player) { return }
	f := &w.follow[player]
	f.key, f.eye, f.target, f.given = key, eye, target, true
}

// Takes the aim of a tick, in steps of Watch.stride ticks: shorter ones hold more of the hand's
// noise than of the target's motion. The aim's step splits in what the player's own movement asks
// for, which a player makes up for without a delay, and the rest, which answers the target. That
// rest is held against the target's own motion, at every lag up to lag_max_ms; the lag that fits
// best is the player's. A steady motion has every lag alike, so the slow part of both is taken out
// first. A tick without an aim before this one cleared have (aim_break).
@(private)
follow_tick :: proc(w: ^Watch, p: int, aim: [3]f32) {
	f := &w.follow[p]
	if !f.given {
		f.have = 0
		return
	}
	f.given = false
	if f.have == 0 || f.key != f.last_key {
		f.have, f.wait, f.mean_u, f.mean_a, f.u = 1, 0, {}, {}, {}
		f.last_key, f.last_target, f.last_aim = f.key, f.target, aim
		f.to = linalg.normalize0(f.target - f.eye)
		return
	}
	f.wait += 1
	if int(f.wait) < w.stride { return }
	f.wait = 0
	was := f.to
	own := linalg.normalize0(f.last_target - f.eye)
	f.to = linalg.normalize0(f.target - f.eye)
	u := f.to - own
	a := aim - f.last_aim - (own - was)
	f.last_target, f.last_aim = f.target, aim
	k := 2 / f32(w.lags)
	f.mean_u += (u - f.mean_u) * k
	f.mean_a += (a - f.mean_a) * k
	u, a = u - f.mean_u, a - f.mean_a
	sum := int(f.have) >= w.lags
	lags_step(f, u, a, sum)
	if !sum {
		f.have += 1
		return
	}
	f.aa += linalg.dot(a, a)
	f.n += 1
	if int(f.n) >= w.follow_n { follow_end(w, p) }
}

// Moves the target's motion on by a step, u the newest, and with sum adds up every lag. Plain
// loops: written with #simd they took the same time.
@(private)
lags_step :: #force_inline proc "contextless" (f: ^Follow, u, a: [3]f32, sum: bool) {
	for i in 0 ..< 3 {
		#reverse for &v, k in f.u[i] { v = f.u[i][k - 1] if k > 0 else u[i] }
	}
	if !sum { return }
	for k in 0 ..< LAGS {
		x, y, z := f.u[0][k], f.u[1][k], f.u[2][k]
		f.uu[k] += x * x + y * y + z * z
		f.ua[k] += x * a.x + y * a.y + z * a.z
	}
}

@(private)
follow_end :: proc(w: ^Watch, p: int) {
	f := &w.follow[p]
	best, best_lag := f32(0), 0
	for lag in 0 ..< w.lags {
		if d := f.uu[lag] * f.aa; d > 0 {
			if c := f.ua[lag] / math.sqrt(d); c > best { best, best_lag = c, lag }
		}
	}
	// A target that went straight on says nothing: a person aims ahead of it, without a lag.
	turn := w.follow_turn * f32(w.stride) / f32(w.hz)
	if best >= w.follow_match && f.uu[0] >= f32(f.n) * turn * turn { trial(w, .Tracking, p, best_lag * w.stride <= w.lag_t) }
	f.n, f.aa, f.uu, f.ua = 0, 0, {}, {}
}

// ---- Press_Rate and Press_Rhythm

@(private)
Press :: struct {
	down:  u32, // the last tick's buttons
	fired: u32, // the tick of the last fire press, 0 for none
	known: bool,
	beats: [FIRE_MAX]Beat, // per fire button, lowest bit first
}

@(private)
Beat :: struct {
	second:     u32, // the second in (of the tick count)
	presses:    u32, // in it
	first, mid: u32, // the ticks of presses 0 and Watch.beat
	last:       u32,
	n:          u32, // presses since first, it included; 0 for none
}

@(private)
press_tick :: proc(w: ^Watch, p: int, pressed: u32) {
	pr := &w.press[p]
	pr.fired = w.now
	i := 0
	for m := w.fire; m != 0; m &= m - 1 {
		b := &pr.beats[i]
		i += 1
		if pressed & m & -m == 0 { continue }
		second := w.now / u32(w.hz)
		if second != b.second {
			// Fewer presses than a third of the limit say nothing either way.
			if int(b.presses) * 3 >= w.press_rate { trial(w, .Press_Rate, p, int(b.presses) > w.press_rate) }
			b.second, b.presses = second, 0
		}
		b.presses += 1
		if b.n == 0 || w.now - b.last > u32(w.hz) { b.first, b.n = w.now, 0 }
		b.last = w.now
		b.n += 1
		if b.n == w.beat + 1 { b.mid = w.now }
		if b.n < 2 * w.beat + 1 { continue }
		// A clock's presses land within a frame of where the first half says; a hand's errors add up.
		off := i64(w.now) - 2 * i64(b.mid) + i64(b.first)
		trial(w, .Press_Rhythm, p, abs(off) <= i64(w.rhythm_t))
		b.first, b.n = w.now, 1
	}
}

// ---- Automation

@(private)
Mix :: struct {
	now:   Minute,
	past:  [MIX_PAST]Minute,
	ticks: u32, // of the minute so far
	n:     u32, // minutes ended
}

@(private)
Minute :: struct {
	held:    [32]u16, // per button, the ticks it was down
	pressed: [32]u16,
	path:    f32, // how far the aim went
}

@(private)
mix_tick :: proc(w: ^Watch, p: int, down, pressed: u32, path: f32) {
	m := &w.mix[p]
	m.now.path += path
	for b := down; b != 0; b &= b - 1 { m.now.held[intrinsics.count_trailing_zeros(b)] += 1 }
	for b := pressed; b != 0; b &= b - 1 { m.now.pressed[intrinsics.count_trailing_zeros(b)] += 1 }
	m.ticks += 1
	if int(m.ticks) < 60 * w.hz { return }
	presses := 0
	for c in m.now.pressed { presses += int(c) }
	if presses >= w.mix_presses {
		same := false
		have := int(min(m.n, MIX_PAST))
		for &past in m.past[:have] { same ||= minute_same(&m.now, &past, w.mix_same) }
		if have > 0 { trial(w, .Automation, p, same) }
		m.past[m.n % MIX_PAST] = m.now
		m.n += 1
	}
	m.now, m.ticks = {}, 0
}

@(private)
minute_same :: proc(a, b: ^Minute, share: f32) -> bool {
	off, all := [2]int{}, [2]int{}
	for i in 0 ..< 32 {
		off += {abs(int(a.held[i]) - int(b.held[i])), abs(int(a.pressed[i]) - int(b.pressed[i]))}
		all += {int(a.held[i]) + int(b.held[i]), int(a.pressed[i]) + int(b.pressed[i])}
	}
	return f32(off[0]) <= share * f32(all[0]) && f32(off[1]) <= share * f32(all[1]) && abs(a.path - b.path) <= share * (a.path + b.path)
}
