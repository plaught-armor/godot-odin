package codec

// Client prediction and reconciliation over a snapshot Client and an Input_Client.
//
// Ticks are the server's. Snapshot T is the server's state after it stepped with the inputs of
// tick T, captured with write_back (the server default), so it stepped from quantized values. The
// client runs ahead: at its tick N it sets its input structs, and predict_tick captures them
// (written back, as the server will see them), steps the game with them, and captures the
// predicted ids' state, written back too. Every client step, live or replayed, quantizes the same
// way the server's does, so with the same inputs and the same snapshot state the client's step
// lands on the server's values exactly.
//
// When snapshot T is applied, predict_reconcile compares each id predicted at T with the
// snapshot's value at T. All equal: the predicted ids get their tick N values back (the apply
// wrote the snapshot over them). Any one differs: every predicted id is set to its value at T and
// the inputs T+1 to N are replayed, because the game's step may couple them; one wrong id costs a
// replay of all. A snapshot more than PRED_RING - 1 ticks behind N has no inputs left to replay:
// the predicted ids take its values (too_far) and N stays, since the inputs past it are still the
// ones the server applies, but every row turns stale: it holds the timeline before the take, and so
// do the live ticks stepped from it. The next snapshot within reach lands on a stale row: it is
// taken and replayed up to N without a compare (forced, not a mispredict), and the rows are valid
// again. One still too far takes again.
//
// What the step sees: the predicted ids at the tick it steps; every other id (remote entities, and
// the world the game keeps outside the codec) as it is at N, which is the newest snapshot applied,
// in replay as in a live step. A step that reads a remote id that moves therefore mispredicts
// whenever the remote id's motion changes the result; the snapshot corrects it. The step must
// write only predicted ids.
//
// Slots: each predicted kind has up to max ids (at most PRED_MAX), each in a stable slot from
// predict_add to predict_remove. A tick's row records which slots it holds (valid); taking or
// freeing a slot clears that slot from every recorded tick, so an id is compared only at ticks it
// was predicted at itself.
//
// Smoothing: a misprediction moves the predicted ids' state at N from the old prediction to the
// replayed one. Each float and quaternion field takes the jump into an offset (smooth.odin), so
// what predict_draw gives does not move; predict_smooth decays the offsets, halving every
// half_life (PRED_HALF_LIFE, 100 ms), so the drawn values glide onto the state. Corrections stack:
// one before the last decayed adds to what is left. predict_snap_dist sets a distance per kind
// past which a float field's offset is dropped instead (a teleport draws at once). A too_far
// take and a forced replay fold the same way: the take pulls the state back by about the lead and
// the replay pushes it forward again, and the drawn values stay put through both, the offset left
// being the real error. A take ahead does not fold: it moves the state on in time, so the drawn
// values move with it (the old offsets keep decaying); the clock's jump ends the run behind. An id
// added starts with no offset.
//
// A snapshot past the predicted tick (ahead: the client runs behind the server) puts the state at
// its tick T, which becomes the newest predicted tick. Live ticks up to T then capture their input
// and do not step (counted in behind): the state is already past them. The next steps from T, and
// a live tick past T + 1 first steps the ticks between (filled), so every recorded tick holds the
// state of that tick.
//
// Memory is fixed at init: PRED_RING input rows; per predicted kind PRED_RING blocks of max slots,
// two blocks of max_n (capture scratch) and two of max slots' smooth_w f32s (offsets, and the old
// side of a correction). Nothing allocates after init.

import "base:intrinsics"
import "core:math"
import "core:mem"
import "../transport"

PRED_RING :: 64
PRED_MAX :: 64 // the most ids one kind predicts: a tick's valid slots are one u64
PRED_HALF_LIFE :: 0.1 // seconds

#assert(PRED_RING <= SNAP_RING)
#assert(PRED_RING <= INPUT_RING / 2) // a lead of PRED_RING - 1 is never ahead on the server

// Steps the game one tick: the predicted ids, from the input structs given to predict_init.
// replay is true when it re-steps a tick after a misprediction.
Predict_Step :: #type proc(user: rawptr, tick: u32, replay: bool)

Predict_Stats :: struct {
	ticks:       int, // live steps
	checks:      int, // snapshots compared
	mispredicts: int, // snapshots that differed: a rollback and replay
	wrong:       int, // predicted ids that differed, over all mispredicts
	replayed:    int, // ticks replayed
	too_far:     int, // snapshots more than PRED_RING - 1 ticks behind: taken, every row marked stale
	forced:      int, // snapshots onto a stale row: taken and replayed, no compare (not a mispredict)
	ahead:       int, // snapshots past the predicted tick: taken, nothing to compare
	behind:      int, // live ticks at or before a snapshot taken ahead: input captured, no step
	filled:      int, // ticks skipped by the live ticks, stepped with the next one's input
	gone:        int, // predicted ids absent from a snapshot: freed
	resets:      int, // live ticks not after the one before: the history starts over
}

@(private)
Pred_Kind :: struct {
	max:    int, // slots, 0 for a kind not predicted
	ids:    [PRED_MAX]u32, // the id of each taken slot
	used:   u64, // taken slots
	valid:  [PRED_RING]u64, // per ring tick: the slots its row holds
	rows:   []u8, // PRED_RING blocks of max slots, the block of tick t at t % PRED_RING
	cur:    []u8, // max_n slots: capture works here in place, from the fallback for a NaN or Inf field
	masks:  []u64, // max_n: capture's changed-field masks, unread
	list:   [PRED_MAX]u32, // scratch id list
	slots:  [PRED_MAX]u32, // the slot of each id in list
	offs:   []f32, // max slots of the kind's smooth_w smoothing offsets
	save:   []f32, // max of smooth_w: the old side of a correction
	fold:   u64, // the slots saved for the correction being replayed
	snap:   f32, // a correction that takes a float field's offset past it is not smoothed; 0: none
	cap:    Capture_Stats,
}

Predict :: struct {
	client:    ^Client,
	input:     ^Input_Client,
	inputs:    []rawptr, // the game's input structs, as input_client_capture takes them
	step:      Predict_Step,
	user:      rawptr,
	kinds:     []Pred_Kind,
	ticks:     [PRED_RING]u32, // the tick each ring entry holds, 0 for none
	stale:     [PRED_RING]bool, // per ring entry: its row comes from a timeline a too_far take ended, never compared
	in_rows:   []u8, // PRED_RING input rows
	newest:    u32, // the newest predicted tick N, 0 for none
	taken:     u32, // the tick of the last snapshot taken ahead, 0 for none
	store:     []u8,
	stats:     Predict_Stats,
	half_life: f32, // seconds for the smoothing offsets to halve, PRED_HALF_LIFE from init; 0: corrections draw at once
	log:       transport.Log_Proc,
	allocator: mem.Allocator,
}

// max_pred: per kind of the client's codec, the most ids it predicts, 0 to PRED_MAX (0: none).
// p keeps its own copy of inputs; the structs it points to must outlive p, as must c and ic.
predict_init :: proc(p: ^Predict, c: ^Client, ic: ^Input_Client, inputs: []rawptr, max_pred: []int, step: Predict_Step, user: rawptr, allocator: mem.Allocator, log: transport.Log_Proc = nil) -> bool {
	p^ = {client = c, input = ic, step = step, user = user, half_life = PRED_HALF_LIFE, log = log, allocator = allocator}
	cd := c.codec
	if len(max_pred) != len(cd.kinds) || step == nil || cd.input.fields == 0 || len(inputs) == 0 {
		transport.logf(log, .Error, "wire: codec.predict_init: needs one max per kind (%d, got %d), a step proc and the codec's input structs", len(cd.kinds), len(max_pred))
		return false
	}
	total := pred_align(PRED_RING * cd.input.row) + pred_align(len(inputs) * size_of(rawptr))
	for m, k in max_pred {
		if m < 0 || m > PRED_MAX {
			transport.logf(log, .Error, "wire: codec.predict_init: kind %d predicts %d ids, not 0 to %d", k, m, PRED_MAX)
			return false
		}
		if m > 0 { total += pred_align(PRED_RING * m * cd.kinds[k].row) + pred_align(c.max_n[k] * cd.kinds[k].row) + pred_align(c.max_n[k] * size_of(u64)) + 2 * pred_align(m * cd.kinds[k].smooth_w * size_of(f32)) }
	}
	err1, err2: mem.Allocator_Error
	p.kinds, err1 = make([]Pred_Kind, len(cd.kinds), allocator)
	p.store, err2 = mem.make_aligned([]u8, total, 16, allocator)
	if err1 != nil || err2 != nil {
		transport.logf(log, .Error, "wire: codec.predict_init: out of memory")
		predict_destroy(p)
		return false
	}
	at := 0
	take := proc(store: []u8, at: ^int, n: int) -> []u8 {
		b := store[at^:][:n]
		at^ += pred_align(n)
		return b
	}
	p.in_rows = take(p.store, &at, PRED_RING * cd.input.row)
	p.inputs = ([^]rawptr)(raw_data(take(p.store, &at, len(inputs) * size_of(rawptr))))[:len(inputs)]
	copy(p.inputs, inputs)
	for m, k in max_pred {
		if m == 0 { continue }
		pk := &p.kinds[k]
		row := cd.kinds[k].row
		pk.max = m
		pk.rows = take(p.store, &at, PRED_RING * m * row)
		pk.cur = take(p.store, &at, c.max_n[k] * row)
		pk.masks = ([^]u64)(raw_data(take(p.store, &at, c.max_n[k] * size_of(u64))))[:c.max_n[k]]
		w := cd.kinds[k].smooth_w
		pk.offs = ([^]f32)(raw_data(take(p.store, &at, m * w * size_of(f32))))[:m * w]
		pk.save = ([^]f32)(raw_data(take(p.store, &at, m * w * size_of(f32))))[:m * w]
		nl := pred_ids(pk, pred_all(m))
		pred_smooth(p, k, .Reset, nl, nil, 0)
	}
	return true
}

predict_destroy :: proc(p: ^Predict) {
	delete(p.kinds, p.allocator)
	delete(p.store, p.allocator)
	p^ = {}
}

// For a new connection, beside client_reset and input_client_reset: drops the recorded ticks and
// the smoothing offsets. The predicted ids stay registered, and start over from the first snapshot
// that holds them; ones it does not hold are freed, as ever.
predict_reset :: proc(p: ^Predict) {
	p.ticks, p.stale = {}, {}
	p.newest, p.taken = 0, 0
	for &pk, k in p.kinds { pred_smooth(p, k, .Reset, pred_ids(&pk, pk.used), nil, 0) }
}

// Predicts id of kind k from the next live tick on. False, logged, when the kind predicts no
// ids, is full, or already predicts id.
predict_add :: proc(p: ^Predict, k: int, id: u32) -> bool {
	if k < 0 || k >= len(p.kinds) || p.kinds[k].max == 0 || int(id) >= p.client.max_n[k] {
		transport.logf(p.log, .Error, "wire: codec.predict_add: kind %d id %d: not a predicted kind, or past max_n", k, id)
		return false
	}
	pk := &p.kinds[k]
	if _, has := pred_slot(pk, id); has {
		transport.logf(p.log, .Error, "wire: codec.predict_add: kind %d already predicts id %d", k, id)
		return false
	}
	free := ~pk.used & pred_all(pk.max)
	if free == 0 {
		transport.logf(p.log, .Error, "wire: codec.predict_add: kind %d predicts its most ids, %d", k, pk.max)
		return false
	}
	slot := int(intrinsics.count_trailing_zeros(free))
	pred_forget(pk, slot)
	pk.ids[slot] = id
	pk.used |= u64(1) << uint(slot)
	pred_smooth(p, k, .Reset, pred_ids(pk, u64(1) << uint(slot)), nil, 0)
	return true
}

// Stops predicting id of kind k: it follows the snapshots again. False, logged, when not predicted.
predict_remove :: proc(p: ^Predict, k: int, id: u32) -> bool {
	if k >= 0 && k < len(p.kinds) {
		pk := &p.kinds[k]
		if slot, has := pred_slot(pk, id); has {
			pred_free(pk, slot)
			return true
		}
	}
	transport.logf(p.log, .Error, "wire: codec.predict_remove: kind %d does not predict id %d", k, id)
	return false
}

// Is id of kind k predicted?
predict_has :: proc "contextless" (p: ^Predict, k: int, id: u32) -> bool {
	if k < 0 || k >= len(p.kinds) { return false }
	_, has := pred_slot(&p.kinds[k], id)
	return has
}

// Advances the smoothing by dt seconds: each offset decays toward none, halving every half_life.
// Call it once per drawn frame.
predict_smooth :: proc(p: ^Predict, dt: f32) {
	if dt <= 0 { return }
	decay := math.pow(0.5, dt / p.half_life) if p.half_life > 0 else 0 // none: what is left goes at once
	for &pk, k in p.kinds { pred_smooth(p, k, .Decay, pred_ids(&pk, pk.used), nil, decay) }
}

// Writes the drawn values of the predicted ids' float and quaternion fields (state plus offset)
// into dst, one pointer per kind of the codec to storage like the client's (nil: skip the kind).
// The other fields of dst are not written.
predict_draw :: proc(p: ^Predict, dst: []rawptr) {
	assert(len(dst) == len(p.kinds), "wire: codec.predict_draw: one dst per kind")
	for &pk, k in p.kinds {
		if dst[k] != nil { pred_smooth(p, k, .Draw, pred_ids(&pk, pk.used), dst[k:][:1], 0) }
	}
}

// A correction that takes a float field's offset of kind k past dist (the length over its
// components) snaps: the offset is dropped and the field draws where the state is. 0, the
// default, never snaps.
predict_snap_dist :: proc(p: ^Predict, k: int, dist: f32) {
	p.kinds[k].snap = max(dist, 0)
}

// One live tick: captures the game's input structs as tick (written back), steps the game with
// them, and captures the predicted ids. tick should be the one after the last. One at or before
// the last, after a snapshot taken ahead, only captures its input (behind). One less than
// PRED_RING past the last first steps the ticks between with the same input structs, each
// captured and sent as its own (filled: the clock started or jumped ahead). Any other starts the
// history over (counted in resets). False when an input capture was refused (logged), and after
// the last tick, max(u32), ran.
predict_tick :: proc(p: ^Predict, tick: u32) -> bool {
	// The last tick is run: refused before the history below starts over.
	if p.input.newest == max(u32) { return false }
	if p.newest != 0 && p.taken == p.newest && tick <= p.newest {
		if !input_client_capture(p.input, tick, p.inputs) { return false }
		p.stats.behind += 1
		return true
	}
	if p.newest != 0 && tick > p.newest + 1 && tick - p.newest < PRED_RING {
		for t := p.newest + 1; t < tick; t += 1 {
			if !pred_live(p, t) { return false }
			p.stats.filled += 1
		}
	}
	if p.newest != 0 && tick != p.newest + 1 {
		p.stats.resets += 1
		// The history starts over: no row is stale, none was taken ahead.
		p.ticks, p.stale, p.taken = {}, {}, 0
	}
	return pred_live(p, tick)
}

// One live step of tick t: captures the input structs as t, records the row, steps, captures.
@(private)
pred_live :: proc(p: ^Predict, tick: u32) -> bool {
	if !input_client_capture(p.input, tick, p.inputs) { return false }
	row := p.client.codec.input.row
	copy(p.in_rows[int(tick % PRED_RING) * row:][:row], input_row(p.input.blks, row, int(tick % INPUT_COPIES)))
	p.step(p.user, tick, false)
	// A live tick steps from the one before: stale while that is.
	pred_capture(p, tick, p.stale[int((tick - 1) % PRED_RING)])
	p.newest = tick
	p.stats.ticks += 1
	return true
}

// After client_apply took a snapshot: compares, and on a misprediction rolls back and replays.
// Call it after every applied snapshot, before the next predict_tick.
predict_reconcile :: proc(p: ^Predict) {
	c := p.client
	cd := c.codec
	tt := c.newest
	snap := ring_find(&c.ring, tt)
	if snap == nil { return }
	for &pk, k in p.kinds {
		for m := pk.used; m != 0; m &= m - 1 {
			slot := int(intrinsics.count_trailing_zeros(m))
			if !id_has(snap.kinds[k].present, pk.ids[slot]) {
				pred_free(&pk, slot)
				p.stats.gone += 1
			}
		}
	}
	e := int(tt % PRED_RING)
	if p.newest == 0 || tt > p.newest {
		p.stats.ahead += 1
		// Not folded: the take moves the state on in time, it is no error. The drawn values follow
		// the state, the old offsets keep decaying.
		pred_take_snap(p)
		// The state is now tick tt's: record it so the live ticks resume after it.
		pred_capture(p, tt, false)
		p.newest, p.taken = tt, tt
		return
	}
	if p.newest - tt >= PRED_RING || p.ticks[e] != tt {
		// The state takes tick tt's values while the clock stays at N: the inputs past tt are still
		// the ones the server applies, but every predicted row is from before the take.
		p.stats.too_far += 1
		pred_hold(p)
		pred_take_snap(p)
		p.stale = true
		// Row N holds the state as it now is, the old side of whatever reconcile does next.
		pred_capture(p, p.newest, true)
		pred_fold(p)
		return
	}
	if p.stale[e] {
		// Nothing to compare against: the snapshot is the state, replayed up to N.
		p.stats.forced += 1
		pred_hold(p)
		pred_take_snap(p)
		pred_replay(p, tt)
		pred_fold(p)
		return
	}
	p.stats.checks += 1
	wrong := 0
	for &pk, k in p.kinds {
		kd := &cd.kinds[k]
		blk := pred_rows(&pk, kd, e)
		for m := pk.valid[e] & pk.used; m != 0; m &= m - 1 {
			slot := u32(intrinsics.count_trailing_zeros(m))
			wrong += int(!slot_xfer(kd, blk, pk.max, slot, c.hist[k].cur, c.max_n[k], pk.ids[slot], true))
		}
	}
	n := e if p.newest == tt else int(p.newest % PRED_RING)
	when ODIN_DEBUG { assert(!p.stale[e] && !p.stale[n], "wire: codec.predict_reconcile compared a stale row") }
	// The apply wrote the snapshot over the predicted ids: their tick N values go back, to keep
	// (all equal) or as the old side of the correction.
	pred_restore(p, n)
	if wrong == 0 { return }
	pred_save(p, n)
	p.stats.mispredicts += 1
	p.stats.wrong += wrong
	pred_take_snap(p)
	pred_replay(p, tt)
	pred_fold(p)
}

// Before a take without a compare: the ids recorded at N take those values back (the apply wrote
// the snapshot over them) and are saved as the old side of the correction. None recorded at N
// (the first snapshot): nothing saved.
@(private)
pred_hold :: proc(p: ^Predict) {
	n := int(p.newest % PRED_RING)
	if p.newest == 0 || p.ticks[n] != p.newest {
		for &pk in p.kinds { pk.fold = 0 }
		return
	}
	pred_restore(p, n)
	pred_save(p, n)
}

// The ids recorded at ring entry e, in the game's fields, saved as the old side of a correction.
@(private)
pred_save :: proc(p: ^Predict, e: int) {
	for &pk, k in p.kinds {
		pk.fold = pk.valid[e] & pk.used
		pred_smooth(p, k, .Save, pred_ids(&pk, pk.fold), nil, 0)
	}
}

// Every state change reconcile makes folds old - new into the saved ids' offsets (past the kind's
// snap distance: dropped, drawn at once).
@(private)
pred_fold :: proc(p: ^Predict) {
	for &pk, k in p.kinds { pred_smooth(p, k, .Fold, pred_ids(&pk, pk.fold), nil, pk.snap) }
}

// After the snapshot at tt was taken into the state: records it as tt's row and replays the ticks
// after it up to N from the input ring.
@(private)
pred_replay :: proc(p: ^Predict, tt: u32) {
	c := p.client
	cd := c.codec
	e := int(tt % PRED_RING)
	// The snapshot is the row at T now, the fallback of T + 1's capture.
	for &pk, k in p.kinds {
		kd := &cd.kinds[k]
		blk := pred_rows(&pk, kd, e)
		for m := pk.used; m != 0; m &= m - 1 {
			slot := u32(intrinsics.count_trailing_zeros(m))
			slot_xfer(kd, blk, pk.max, slot, c.hist[k].cur, c.max_n[k], pk.ids[slot], false)
		}
		pk.valid[e] = pk.used
	}
	p.stale[e] = false
	ik := &cd.input
	ids := [1]u32{0}
	// Counted by distance: p.newest may be the last u32, which no t is past.
	for d in 1 ..= p.newest - tt {
		t := tt + d
		ik.apply(p.inputs, p.in_rows[int(t % PRED_RING) * ik.row:][:ik.row], 1, &Lanes{s_ids = ids[:]})
		p.step(p.user, t, true)
		pred_capture(p, t, false)
		p.stats.replayed += 1
	}
}

// The ids valid at ring entry e take their values there, in the game's fields.
@(private)
pred_restore :: proc(p: ^Predict, e: int) {
	c := p.client
	for &pk, k in p.kinds {
		kd := &c.codec.kinds[k]
		blk := pred_rows(&pk, kd, e)
		nl := pred_ids(&pk, pk.valid[e] & pk.used)
		for i in 0 ..< nl { slot_xfer(kd, pk.cur, c.max_n[k], pk.list[i], blk, pk.max, pk.slots[i], false) }
		if nl > 0 { kd.apply(c.ptrs[k:][:1], pk.cur, c.max_n[k], &Lanes{s_ids = pk.list[:nl]}) }
	}
}

// Runs the kind's smooth proc on the first nl of pk.list and pk.slots.
@(private)
pred_smooth :: proc(p: ^Predict, k: int, op: Smooth_Op, nl: int, dst: []rawptr, x: f32) {
	pk := &p.kinds[k]
	kd := &p.client.codec.kinds[k]
	if nl == 0 || kd.smooth_w == 0 || (p.half_life <= 0 && (op == .Save || op == .Fold)) { return }
	kd.smooth(op, p.client.ptrs[k:][:1], dst, pk.list[:nl], pk.slots[:nl], pk.offs, pk.save, x if op == .Fold else 0, x if op == .Decay else 1)
}

// Every predicted id takes its value at the newest applied snapshot, all fields.
@(private)
pred_take_snap :: proc(p: ^Predict) {
	c := p.client
	for &pk, k in p.kinds {
		nl := pred_ids(&pk, pk.used)
		if nl > 0 { c.codec.kinds[k].apply(c.ptrs[k:][:1], c.hist[k].cur, c.max_n[k], &Lanes{s_ids = pk.list[:nl]}) }
	}
}

// Captures the predicted ids of every kind as tick t, written back; stale marks the row.
@(private)
pred_capture :: proc(p: ^Predict, t: u32, stale: bool) {
	c := p.client
	e := int(t % PRED_RING)
	pe := int((t - 1) % PRED_RING)
	have_prev := t > 1 && p.ticks[pe] == t - 1
	for &pk, k in p.kinds {
		if pk.max == 0 { continue }
		kd := &c.codec.kinds[k]
		n := c.max_n[k]
		nl := pred_ids(&pk, pk.used)
		pblk := pred_rows(&pk, kd, pe)
		for i in 0 ..< nl {
			id := pk.list[i]
			slot, _ := pred_slot(&pk, id)
			if have_prev && pk.valid[pe] & (u64(1) << uint(slot)) != 0 {
				slot_xfer(kd, pk.cur, n, id, pblk, pk.max, u32(slot), false)
			} else {
				slot_zero(kd, pk.cur, n, id)
			}
		}
		// In place over the fallback; old aliases cur, as capture saves each slot before it writes it.
		if nl > 0 { kd.capture(c.ptrs[k:][:1], pk.cur, pk.masks, n, pk.list[:nl], nil, true, &pk.cap, p.log) }
		blk := pred_rows(&pk, kd, e)
		for m := pk.used; m != 0; m &= m - 1 {
			slot := u32(intrinsics.count_trailing_zeros(m))
			slot_xfer(kd, blk, pk.max, slot, pk.cur, n, pk.ids[slot], false)
		}
		pk.valid[e] = pk.used
	}
	p.ticks[e] = t
	p.stale[e] = stale
}

// The ids of the slots in m, in slot order, into pk.list.
@(private)
pred_ids :: proc "contextless" (pk: ^Pred_Kind, m: u64) -> int {
	nl := 0
	for b := m; b != 0; b &= b - 1 {
		pk.slots[nl] = u32(intrinsics.count_trailing_zeros(b))
		pk.list[nl] = pk.ids[pk.slots[nl]]
		nl += 1
	}
	return nl
}

// Blocks start on 16 bytes, for their u32 lanes.
@(private)
pred_align :: #force_inline proc "contextless" (n: int) -> int { return (n + 15) &~ 15 }

@(private)
pred_rows :: #force_inline proc "contextless" (pk: ^Pred_Kind, kd: ^Kind, e: int) -> []u8 {
	size := pk.max * kd.row
	return pk.rows[e * size:][:size]
}

@(private)
pred_all :: #force_inline proc "contextless" (n: int) -> u64 {
	return max(u64) if n >= 64 else u64(1) << uint(n) - 1
}

@(private)
pred_slot :: proc "contextless" (pk: ^Pred_Kind, id: u32) -> (int, bool) {
	for m := pk.used; m != 0; m &= m - 1 {
		slot := int(intrinsics.count_trailing_zeros(m))
		if pk.ids[slot] == id { return slot, true }
	}
	return 0, false
}

// The slot leaves every recorded tick: rows from before belong to another id.
@(private)
pred_forget :: proc "contextless" (pk: ^Pred_Kind, slot: int) {
	for &v in pk.valid { v &~= u64(1) << uint(slot) }
}

@(private)
pred_free :: proc "contextless" (pk: ^Pred_Kind, slot: int) {
	pk.used &~= u64(1) << uint(slot)
	pred_forget(pk, slot)
}

// Copies one slot between two blocks of a kind with their own slot counts (dst slot di of dn,
// src slot si of sn), or with cmp only says whether they are equal. Lanes as slot_copy.
@(private)
slot_xfer :: proc "contextless" (kd: ^Kind, dst: []u8, dn: int, di: u32, src: []u8, sn: int, si: u32, $CMP: bool) -> bool {
	da, sa := 0, 0
	for size, z in ([3]int{4, 2, 1}) {
		for l in 0 ..< kd.lanes[z] {
			do_ := da + (l * dn + int(di)) * size
			so := sa + (l * sn + int(si)) * size
			when CMP {
				switch size {
				case 4: if (^u32)(&dst[do_])^ != (^u32)(&src[so])^ { return false }
				case 2: if (^u16)(&dst[do_])^ != (^u16)(&src[so])^ { return false }
				case: if dst[do_] != src[so] { return false }
				}
			} else {
				switch size {
				case 4: (^u32)(&dst[do_])^ = (^u32)(&src[so])^
				case 2: (^u16)(&dst[do_])^ = (^u16)(&src[so])^
				case: dst[do_] = src[so]
				}
			}
		}
		da += kd.lanes[z] * size * dn
		sa += kd.lanes[z] * size * sn
	}
	return true
}
