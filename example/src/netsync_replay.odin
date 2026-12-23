// The server's log through godot/Netsync: server_log_start, then clips by server_clip while the
// client of netsync_predict.odin flies at 25% loss, leaves, and comes back under the same index. Every
// clip must play back what the server had at each tick: its ships, and the input server_input gave.
package example

import "core:fmt"
import "wire:transport"
import "wire:endpoint"
import "wire:codec"
import "wire:replay"
import "../../godot/Netsync"

REPLAY_LEAVES :: 600 // the tick the player leaves at
REPLAY_BACK :: 660 // and connects again
REPLAY_TICKS :: 900

// What the server had at a tick, to hold the clips against.
Replay_Truth :: struct {
	pos:     [PRED_SHIPS][3]u32, // in the codec's steps
	present: u64,
	conn:    endpoint.Conn_Handle, // whose input was taken, if taken
	taken:   bool,
	fresh:   bool,
	seen:    u32,
	stick:   [2]f32,
}

// A clip and the file it goes to.
Replay_File :: struct {
	clip:  replay.Clip,
	bytes: [dynamic]u8,
	open:  bool,
}

Replay_Name :: enum u8 {
	Match,  // the world alone, from the first tick, without end
	Flag,   // around tick 400, both ends in the log or soon to be
	Stays,  // of the first player, going on past the second one's join
	Left,   // of the first player, opened after they left
	Second, // of the second player
}

replay_close :: proc(files: ^[Replay_Name]Replay_File) {
	for &f in files {
		replay.clip_close(&f.clip)
		delete(f.bytes)
	}
}

// Runs to the server's tick `until`: notes the truth of each tick, and steps the open clips.
replay_run :: proc(s: ^Pred_Sim, truth: ^[REPLAY_TICKS + 1]Replay_Truth, files: ^[Replay_Name]Replay_File, until: u32) {
	for s.server.snap.tick < until {
		was := s.server.snap.tick
		pred_step(s)
		tick := s.server.snap.tick
		if tick == was { continue }
		t := &truth[tick]
		for &p, id in t.pos { p = pred_steps(s.sw.pos[id]) }
		t.present = codec.server_present(&s.server.snap, 0)[0]
		if s.server.is_live[0] && s.server.inputs[0].have_last {
			t.conn, t.taken, t.fresh = s.server.live[0], true, !s.repeat[tick - s.origin]
			t.seen, t.stick = Netsync.server_seen(&s.server, t.conn), s.smove.stick
		}
		for &f in files {
			if !f.open { continue }
			bytes, state := replay.clip_step(&s.server.log, &f.clip)
			append(&f.bytes, ..bytes)
			f.open = state == .Copying
		}
	}
}

// Plays clip bytes to its end against the truth; conn is the player's, nil for the world alone.
replay_play :: proc(cd: ^codec.Codec, truth: ^[REPLAY_TICKS + 1]Replay_Truth, clip: []u8, conn: Maybe(endpoint.Conn_Handle)) -> (first, last: u32, inputs, repeats: int, ok: bool) {
	ships := make(#soa[]Pred_Ship, PRED_SHIPS)
	defer delete(ships)
	max_n := [1]int{PRED_SHIPS}
	r: replay.Reader
	if replay.reader_init(&r, cd, max_n[:], {&ships}, clip, context.allocator, Netsync.engine_log) != .None { return }
	defer replay.reader_destroy(&r)
	first, ok = r.info.first, r.info.tick_rate == 60
	for _ in 0 ..= REPLAY_TICKS {
		step := replay.reader_next(&r)
		if step != .Tick {
			ok = ok && step == .End
			break
		}
		last = r.tick
		t := &truth[r.tick]
		present := codec.client_present(&r.client, 0)[0]
		ok = ok && present == t.present
		for id in 0 ..< PRED_SHIPS { if present & (1 << uint(id)) != 0 { ok = ok && pred_steps(ships.pos[id]) == t.pos[id] } }
		mv: Pred_Move
		taken := replay.reader_input(&r, {&mv})
		ok = ok && taken == (t.taken && t.conn == conn)
		if !taken { continue }
		ok = ok && mv.stick == t.stick && r.fresh == t.fresh && r.seen == t.seen
		inputs += 1
		repeats += int(!r.fresh)
	}
	return
}

net_case_replay :: proc() -> (string, bool) {
	s := new(Pred_Sim)
	defer free(s)
	defer pred_sim_close(s)
	if !pred_sim_open(s, 7) { return "replay: open refused", false }
	if !Netsync.server_log_start(&s.server, 4, 1 << 20, 1) { return "replay: log refused", false }
	truth := new([REPLAY_TICKS + 1]Replay_Truth)
	defer free(truth)
	files: [Replay_Name]Replay_File
	defer replay_close(&files)
	files[.Match].open = replay.clip_open(&s.server.log, &files[.Match].clip, replay.NO_PLAYER, 1, 0, max(u32))
	replay_run(s, truth, &files, 30)
	if !s.client.connected { return "replay: no connection", false }
	for id in 1 ..< u32(PRED_SHIPS) {
		if got, ok := codec.server_spawn(&s.server.snap, 0); !ok || got != id { return "replay: spawn refused", false }
		s.sw.pos[id] = {f32(id), 1, 0}
	}
	transport.conditioner_set_rates(&s.se.t, 250, 0)
	transport.conditioner_set_rates(&s.ce.t, 250, 0)

	v, one := &s.server, s.server.live[0]
	note := "flag"
	replay_run(s, truth, &files, 400)
	files[.Flag].open = Netsync.server_clip(v, &files[.Flag].clip, one, 400, 120, 60, transmute([]u8)note)
	replay_run(s, truth, &files, 500)
	files[.Stays].open = Netsync.server_clip(v, &files[.Stays].clip, one, 500, 60, 350)
	replay_run(s, truth, &files, REPLAY_LEAVES)
	transport.conditioner_set_rates(&s.ce.t, 0, 0) // the goodbye arrives
	endpoint.disconnect(&s.ce, s.client.conn, s.now)
	Netsync.client_event(&s.client, {kind = .Disconnected, conn = s.client.conn})
	replay_run(s, truth, &files, REPLAY_BACK)
	left := !v.is_live[0]
	files[.Left].open = Netsync.server_clip(v, &files[.Left].clip, one, REPLAY_LEAVES, 60, 0)
	s.rejoin = true
	replay_run(s, truth, &files, REPLAY_TICKS - 60)
	two := v.live[0]
	none: replay.Clip
	refused := two != one && v.is_live[0] && !Netsync.server_clip(v, &none, one, REPLAY_LEAVES, 60, 0)
	files[.Second].open = Netsync.server_clip(v, &files[.Second].clip, two, REPLAY_TICKS - 60, max(u32), 60)
	replay_run(s, truth, &files, REPLAY_TICKS)

	info, _, _ := replay.clip_info(files[.Flag].bytes[:])
	ok := left && refused && string(info.note) == note && info.mark == 400 && info.player == int(one.index)
	line := fmt.tprintf("left %v, old player refused %v", left, refused)
	want := [Replay_Name][2]u32{.Match = {1, REPLAY_TICKS}, .Flag = {280, 460}, .Stays = {440, 850}, .Left = {540, REPLAY_LEAVES}, .Second = {REPLAY_BACK + 1, REPLAY_TICKS}}
	who := [Replay_Name]Maybe(endpoint.Conn_Handle){.Match = nil, .Flag = one, .Stays = one, .Left = one, .Second = two}
	for &f, name in files {
		first, last, inputs, repeats, played := replay_play(&s.codec, truth, f.bytes[:], who[name])
		same := played && f.open == (name == .Match) && first <= want[name][0] && last == want[name][1] && (inputs > 0) == (name != .Match)
		ok = ok && same
		line = fmt.tprintf("%s, %v %s ticks %d-%d with %d inputs (%d repeated)", line, name, "ok" if same else "FAIL", first, last, inputs, repeats)
	}
	return fmt.tprintf("replay %s (%s)", "ok" if ok else "FAIL", line), ok
}
