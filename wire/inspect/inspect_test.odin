package inspect

import "core:fmt"
import "core:math/rand"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:testing"
import "../codec"
import "../crypto"
import "../endpoint"
import "../transport"

@(private = "file")
MS :: 1_000_000
@(private = "file")
SHIPS, MINES :: 40, 10
@(private = "file")
CHAN_SNAP, CHAN_INPUT, CHAN_MSG, CHAN_FILE :: 0, 1, 2, 3
@(private = "file")
SECRET :: "the vault code is 4471"

@(private = "file")
kinds := [?]endpoint.Channel_Kind{CHAN_SNAP = .Reliable, CHAN_INPUT = .Unreliable, CHAN_MSG = .Reliable, CHAN_FILE = .Reliable}
@(private = "file")
channels := [?]Channel{CHAN_SNAP = {"snapshots", .Snapshot}, CHAN_INPUT = {"inputs", .Input}, CHAN_MSG = {"messages", .Messages}, CHAN_FILE = {"files", .Size}}
@(private = "file")
max_n := [?]int{SHIPS, MINES}

// What went through one end's channels, counted apart from the Recorder.
@(private = "file")
Seen :: struct {
	sent, got:             [len(kinds)]Channel_Sum,
	buys, says:            int,
	snaps:                 [2]int, // sent up to Match.half_ns, and after it
}

// A game of one server and one client on the ring, which loses nothing.
@(private = "file")
Match :: struct {
	link:         transport.Ring_Link,
	s, c:         endpoint.Endpoint,
	now, half_ns: i64,
	on_s, on_c:   Seen,
	cd:           codec.Codec,
	ships:        #soa[]Cap_Ship,
	mines:        #soa[]Cap_Mine,
	world:        codec.Server,
	peer:         codec.Peer,
	up:           codec.Input_Client,
	down:         codec.Input_Server,
	tick:         u32,
	out:          codec.Msg_Out,
	out_log:      codec.Msg_Log,
	out_buf:      [codec.MSG_BUF_BYTES]u8,
	out_big:      []u8,
	dir:          string,
}

@(private = "file", thread_local)
nlogs: [transport.Log_Level]int

@(private = "file")
count_logs :: proc(level: transport.Log_Level, _: string) { if level != .Info { nlogs[level] += 1 } }

@(private = "file")
sum_add :: proc(c: ^Channel_Sum, n: int) {
	c.messages += 1
	c.bytes += n
	c.largest = max(c.largest, n)
}

@(private = "file")
on_event :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	if ev.kind != .Message { return }
	m := (^Match)(user)
	seen := &m.on_s if e == &m.s else &m.on_c
	sum_add(&seen.got[ev.channel], len(ev.data))
	if e == &m.s && ev.channel == CHAN_INPUT {
		ack, ok := codec.input_server_take(&m.down, ev.data, m.world.tick)
		if ok { codec.server_ack(&m.world, &m.peer, ack) }
	}
}

@(private = "file")
send :: proc(t: ^testing.T, m: ^Match, e: ^endpoint.Endpoint, channel: int, data: []u8, loc := #caller_location) {
	h: endpoint.Conn_Handle
	ok := true
	if e == &m.c { h, ok = endpoint.server(e) } else { h = endpoint.handle_of(e, 0) }
	testing.expect(t, ok, loc = loc)
	testing.expect_value(t, endpoint.send(e, h, channel, data, m.now), endpoint.Send_Result.Ok, loc = loc)
	sum_add(&(&m.on_s if e == &m.s else &m.on_c).sent[channel], len(data))
}

@(private = "file")
batch_send :: proc(user: rawptr, batch: []u8) -> bool {
	m := (^Match)(user)
	sum_add(&m.on_s.sent[CHAN_MSG], len(batch))
	return endpoint.send(&m.s, endpoint.handle_of(&m.s, 0), CHAN_MSG, batch, m.now) == .Ok
}

@(private = "file")
match_open :: proc(t: ^testing.T, m: ^Match) -> bool {
	nlogs = {}
	m.now = 5_000_000_000
	kp, ok := crypto.keypair_generate()
	ok or_return
	transport.ring_link_init(&m.link, 512, transport.MTU_DEFAULT, context.allocator) or_return
	cfg := endpoint.Config{role = .Server, keypair = kp, channels = kinds[:], on_event = on_event, user = m, transport = {backend = .Ring, link = &m.link, side = 0, log = count_logs}}
	endpoint.open(&m.s, cfg, context.allocator) or_return
	cfg.role, cfg.keypair, cfg.server_public, cfg.transport.side = .Client, {}, kp.public, 1
	endpoint.open(&m.c, cfg, context.allocator) or_return
	m.cd = cap_codec() or_return
	m.ships, m.mines = make(#soa[]Cap_Ship, SHIPS), make(#soa[]Cap_Mine, MINES)
	codec.server_init(&m.world, &m.cd, max_n[:], {&m.ships, &m.mines}, context.allocator) or_return
	codec.peer_init(&m.world, &m.peer) or_return
	codec.input_client_init(&m.up, &m.cd, context.allocator) or_return
	codec.input_server_init(&m.down, &m.cd, context.allocator) or_return
	m.out_big = make([]u8, codec.MSG_MAX_BYTES + 8)
	codec.msg_out_init(&m.out, &m.cd, m.out_buf[:], m.out_big, &m.out_log, count_logs, batch_send, m)
	err: os.Error
	m.dir, err = os.make_directory_temp("", "wire-inspect-*", context.allocator)
	testing.expect_value(t, err, nil)
	return err == nil
}

@(private = "file")
match_close :: proc(t: ^testing.T, m: ^Match) {
	endpoint.close(&m.c, m.now)
	endpoint.close(&m.s, m.now)
	transport.ring_link_destroy(&m.link, context.allocator)
	codec.input_client_destroy(&m.up)
	codec.input_server_destroy(&m.down)
	codec.peer_destroy(&m.world, &m.peer)
	codec.server_destroy(&m.world)
	delete(m.ships)
	delete(m.mines)
	delete(m.out_big)
	testing.expect_value(t, os.remove_all(m.dir), nil)
	delete(m.dir)
}

@(private = "file")
path_of :: proc(m: ^Match, name: string) -> string { return fmt.tprintf("%s/%s", m.dir, name) }

@(private = "file")
polls :: proc(m: ^Match, rs, rc: ^Recorder) {
	endpoint.poll(&m.s, m.now)
	if rs != nil { record_tick(rs, &m.s, m.now) }
	endpoint.poll(&m.c, m.now)
	if rc != nil { record_tick(rc, &m.c, m.now) }
}

@(private = "file")
match_connect :: proc(t: ^testing.T, m: ^Match) {
	testing.expect(t, endpoint.connect(&m.c, {}, nil, m.now))
	for _ in 0 ..< 200 {
		m.now += 5 * MS
		polls(m, nil, nil)
	}
	_, ok := endpoint.server(&m.c)
	testing.expect(t, ok && endpoint.conn_count(&m.s) == 1)
}

// A second of 50 ticks: ships move, a mine is laid now and then, the client steers, and there is a
// purchase, a word and a file.
@(private = "file")
play :: proc(t: ^testing.T, m: ^Match, ticks: int, rs, rc: ^Recorder) {
	junk: [3000]u8
	for _ in 0 ..< ticks {
		m.tick += 1
		m.now += 20 * MS
		if m.tick % 5 == 1 { _, _ = codec.server_spawn(&m.world, int(m.tick / 5 % 2)) }
		for &s, i in m.ships { if i % 3 != 0 { s.pos.x = clamp(s.pos.x + rand.float32_range(-3, 3), -4000, 4000) } }
		if m.tick % 7 == 0 { m.ships[rand.int_max(SHIPS)].hp = u16(rand.int_max(1000)) }
		testing.expect(t, codec.server_capture(&m.world))
		pkt, _ := codec.server_encode(&m.world, &m.peer)
		if len(pkt) > 0 { send(t, m, &m.s, CHAN_SNAP, pkt); m.on_s.snaps[int(m.now > m.half_ns)] += 1 }
		move := Cap_Move{yaw = rand.float32_range(0, 6.28), keys = u8(rand.int_max(4))}
		testing.expect(t, codec.input_client_capture(&m.up, m.tick, {&move}))
		send(t, m, &m.c, CHAN_INPUT, codec.input_client_encode(&m.up, {newest = m.world.tick - 1}))
		if m.tick % 4 == 0 { testing.expect(t, cap_msg_put(&m.out, Cap_Buy{item = u16(rand.int_max(1000))})); m.on_s.buys += 1 }
		if m.tick % 25 == 0 { testing.expect(t, cap_msg_put(&m.out, Cap_Say{text = SECRET})); m.on_s.says += 1 }
		if m.tick % 10 == 0 { testing.expect(t, codec.msg_flush(&m.out)) }
		if m.tick % 50 == 20 { send(t, m, &m.s, CHAN_FILE, junk[:1000 + rand.int_max(2000)]) }
		polls(m, rs, rc)
	}
	testing.expect(t, codec.msg_flush(&m.out))
	for _ in 0 ..< 20 { m.now += 5 * MS; polls(m, rs, rc) }
}

@(private = "file")
report_of :: proc(t: ^testing.T, path: string, filter: Filter, loc := #caller_location) -> ^Report {
	file, err := os.read_entire_file(path, context.allocator)
	testing.expect_value(t, err, nil, loc = loc)
	rep, fault := report_make(file, filter, context.allocator)
	testing.expect_value(t, fault, Read_Fault.None, loc = loc)
	if rep != nil { testing.expect_value(t, rep.fault, Read_Fault.None, loc = loc) }
	return rep
}

@(private = "file")
way_check :: proc(t: ^testing.T, w: ^Way, want: [len(kinds)]Channel_Sum, loc := #caller_location) {
	bytes := 0
	for x, i in want {
		testing.expect_value(t, w.channels[i], x, loc = loc)
		bytes += x.bytes
	}
	testing.expect_value(t, w.bytes, bytes, loc = loc)
	testing.expect_value(t, w.unread, 0, loc = loc)
	testing.expect_value(t, w.snaps.bits, want[CHAN_SNAP].bytes * 8, loc = loc)
	testing.expect_value(t, w.snaps.packets, want[CHAN_SNAP].messages, loc = loc)
	testing.expect_value(t, w.inputs.bits, want[CHAN_INPUT].bytes * 8, loc = loc)
	testing.expect_value(t, w.inputs.packets, want[CHAN_INPUT].messages, loc = loc)
	parts := w.snaps.head_bits + w.inputs.head_bits + codec.kind_bits(&w.inputs.input)
	for &k in w.snaps.kinds { parts += codec.kind_bits(&k) }
	testing.expect_value(t, parts, w.snaps.bits + w.inputs.bits, loc = loc)
}

// Both ends record a match. Each report must tell what was counted beside it, and the network's
// figures the endpoint's own.
@(test)
test_record_match :: proc(t: ^testing.T) {
	arena: virtual.Arena
	if !testing.expect(t, virtual.arena_init_growing(&arena) == nil) { return }
	defer virtual.arena_destroy(&arena)
	m := new(Match)
	defer free(m)
	if !testing.expect(t, match_open(t, m)) { return }
	defer match_close(t, m)
	match_connect(t, m)
	rs, rc: Recorder
	set := Setup{channels = channels[:], codec = &m.cd, max_n = max_n[:], tick_rate = 50, log = count_logs}
	before := m.s.stats
	m.half_ns = m.now + 2000 * MS
	testing.expect(t, record_open(&rs, path_of(m, "s"), &m.s, set, m.now) && recording(&rs))
	testing.expect(t, record_open(&rc, path_of(m, "c"), &m.c, set, m.now))
	play(t, m, 250, &rs, &rc)
	after := m.s.stats
	record_close(&rs, &m.s, m.now)
	record_close(&rc, &m.c, m.now)
	testing.expect(t, !recording(&rs) && m.s.tap == {} && m.c.tap == {} && rs.buf == nil)
	testing.expect(t, m.on_s.sent == m.on_c.got && m.on_c.sent == m.on_s.got && m.on_s.sent[CHAN_SNAP].messages > 240)
	testing.expect_value(t, nlogs, [transport.Log_Level]int{})
	total: Total
	total.tx_packets, total.tx_bytes = int(after.tx_packets - before.tx_packets), int(after.tx_bytes - before.tx_bytes)
	total.rx_packets, total.rx_bytes = int(after.rx_packets - before.rx_packets), int(after.rx_bytes - before.rx_bytes)
	match_check(t, m, &arena, total)
}

@(private = "file")
match_check :: proc(t: ^testing.T, m: ^Match, arena: ^virtual.Arena, total: Total) {
	context.allocator = virtual.arena_allocator(arena)
	s, c := report_of(t, path_of(m, "s"), {conn = -1}), report_of(t, path_of(m, "c"), {conn = -1})
	if s == nil || c == nil { return }
	testing.expect(t, s.head.server && !c.head.server && s.head.tick_rate == 50)
	way_check(t, &s.sent, m.on_s.sent)
	way_check(t, &s.received, m.on_s.got)
	way_check(t, &c.sent, m.on_c.sent)
	way_check(t, &c.received, m.on_c.got)
	for r in ([2]^Report{s, c}) {
		stop, ok := r.stop.?
		testing.expect(t, ok && stop == .Closed)
		names, sums := r.head.codec.msgs.names, r.sent.messages if r == s else r.received.messages
		for n, i in names {
			testing.expect_value(t, sums[i].count, m.on_s.buys if n == "Cap_Buy" else m.on_s.says if n == "Cap_Say" else 0)
		}
		testing.expect_value(t, sums[len(names)].count, 0)
		testing.expect_value(t, len(r.conns), 1)
		testing.expect(t, r.conns[0].rtt_n >= 5 && r.conns[0].worst_in == 0 && r.conns[0].worst_out == 0)
	}
	sum, secs, ok := report_total(s)
	testing.expect(t, ok && secs > 5 && secs < 5.2)
	testing.expect_value(t, sum, total)
	secret_check(t, m)
	filter_check(t, m, s)
	print_check(t, m, s)
}

// What players write is not in either file.
@(private = "file")
secret_check :: proc(t: ^testing.T, m: ^Match) {
	testing.expect(t, m.on_s.says == 10)
	for n in ([2]string{"s", "c"}) {
		file, err := os.read_entire_file(path_of(m, n), context.allocator)
		testing.expect(t, err == nil && len(file) > 10_000)
		// At any bit, as a message starts at any.
		for shift in uint(0) ..< 8 {
			moved := make([]u8, len(file) - 1)
			for &b, i in moved { b = u8((u16(file[i]) | u16(file[i + 1]) << 8) >> shift & 0xFF) }
			testing.expect(t, !strings.contains(string(moved), SECRET[:8]))
		}
	}
}

@(private = "file")
filter_check :: proc(t: ^testing.T, m: ^Match, all: ^Report) {
	a, b := report_of(t, path_of(m, "s"), {to = 2, conn = -1}), report_of(t, path_of(m, "s"), {from = 2.000001, conn = -1})
	testing.expect_value(t, a.sent.bytes + b.sent.bytes, all.sent.bytes)
	testing.expect_value(t, a.sent.snaps.packets, m.on_s.snaps[0])
	testing.expect_value(t, b.sent.snaps.packets, m.on_s.snaps[1])
	testing.expect(t, a.last_us <= 2_000_000 && b.first_us > 2_000_000 && b.last_us == all.last_us)
	none := report_of(t, path_of(m, "s"), {conn = 7})
	testing.expect(t, none.sent.bytes == 0 && none.received.bytes == 0 && len(none.conns) == 0 && len(none.samples) == len(all.samples))
	one := report_of(t, path_of(m, "s"), {conn = 0})
	testing.expect(t, one.sent.bytes == all.sent.bytes && len(one.conns) == 1)
	past := report_of(t, path_of(m, "s"), {from = 1000, conn = -1})
	testing.expect(t, past.sent.bytes == 0 && past.first_us == 0)
	for r in ([3]^Report{none, one, past}) {
		sb := strings.builder_make()
		report_print(&sb, r, {top = 5, seconds = true})
		testing.expect(t, !strings.contains(strings.to_string(sb), "NaN") && !strings.contains(strings.to_string(sb), "Inf"))
	}
}

@(private = "file")
print_check :: proc(t: ^testing.T, m: ^Match, rep: ^Report) {
	sb := strings.builder_make()
	report_print(&sb, rep, {top = 3, seconds = true})
	text := strings.to_string(sb)
	for want in ([?]string{
		"Recorded by a server from 20", ", 50 ticks a second.\n", "\nNETWORK", "\nSENT, by channel", "\nsnapshots ", "\nSENT, by field", "\nCap_Ship ",
		"\n  pos ", "\n  hp ", "\nCap_Mine ", "\nSENT, by message", "\nCap_Say ", "\nRECEIVED, by field", "\ninput ", "\n  Cap_Move.keys ", "\nCONNECTIONS", "\n0.", "\nLARGEST SENT", "\nSECOND ",
	}) { testing.expectf(t, strings.contains(text, want), "no %q in:\n%s", want, text) }
	if os.get_env("WIRE_SHOW_REPORT", context.allocator) != "" { fmt.println(text) }
}

// The refusals and the ways a recording ends by itself.
@(test)
test_record_stops :: proc(t: ^testing.T) {
	arena: virtual.Arena
	if !testing.expect(t, virtual.arena_init_growing(&arena) == nil) { return }
	defer virtual.arena_destroy(&arena)
	m := new(Match)
	defer free(m)
	if !testing.expect(t, match_open(t, m)) { return }
	defer match_close(t, m)
	match_connect(t, m)
	r, other: Recorder
	set := Setup{channels = channels[:], codec = &m.cd, max_n = max_n[:], max_bytes = 20_000, log = count_logs}
	testing.expect(t, !record_open(&r, path_of(m, "no/such"), &m.s, set, m.now) && m.s.tap == {} && r.buf == nil && nlogs[.Error] == 1)
	testing.expect(t, record_open(&r, path_of(m, "small"), &m.s, set, m.now))
	testing.expect(t, !record_open(&other, path_of(m, "second"), &m.s, set, m.now) && other.buf == nil && nlogs[.Error] == 2)
	testing.expect(t, !os.exists(path_of(m, "second")))
	play(t, m, 250, &r, nil)
	testing.expect(t, !recording(&r) && nlogs[.Warning] == 1)
	record_close(&r, &m.s, m.now)
	record_close(&r, &m.s, m.now) // nothing to do
	testing.expect(t, m.s.tap == {} && r.buf == nil)
	testing.expect(t, !record_open(&r, path_of(m, "small"), &m.s, set, m.now) && nlogs[.Error] == 3) // never over a file
	{
		context.allocator = virtual.arena_allocator(&arena)
		file, _ := os.read_entire_file(path_of(m, "small"), context.allocator)
		testing.expect(t, len(file) <= 20_000 && len(file) > 18_000)
		rep := report_of(t, path_of(m, "small"), {conn = -1})
		stop, ok := rep.stop.?
		testing.expect(t, ok && stop == .Full && rep.sent.snaps.packets > 20)
	}
	when ODIN_OS == .Linux {
		// A full disk: the game goes on, the recording ends with one error.
		set.max_bytes = 0
		testing.expect(t, record_open(&r, path_of(m, "full"), &m.s, set, m.now))
		testing.expect_value(t, os.close(r.file), nil)
		err: os.Error
		r.file, err = os.open("/dev/full", {.Write})
		testing.expect_value(t, err, nil)
		play(t, m, 100, &r, nil)
		testing.expect(t, !recording(&r) && nlogs[.Error] == 4 && nlogs[.Warning] == 1)
		record_close(&r, &m.s, m.now)
		testing.expect(t, m.s.tap == {} && r.buf == nil)
	}
}

// A file cut anywhere is read up to the cut, and damaged ones are reported or refused, without a
// read past their end.
@(test)
test_hostile_files :: proc(t: ^testing.T) {
	arena: virtual.Arena
	if !testing.expect(t, virtual.arena_init_growing(&arena) == nil) { return }
	defer virtual.arena_destroy(&arena)
	m := new(Match)
	defer free(m)
	if !testing.expect(t, match_open(t, m)) { return }
	defer match_close(t, m)
	match_connect(t, m)
	r: Recorder
	testing.expect(t, record_open(&r, path_of(m, "f"), &m.s, {channels = channels[:], codec = &m.cd, max_n = max_n[:]}, m.now))
	play(t, m, 60, &r, nil)
	record_close(&r, &m.s, m.now)
	file, err := os.read_entire_file(path_of(m, "f"), context.allocator)
	defer delete(file)
	testing.expect(t, err == nil)
	head := len(MAGIC) + 4 + int(file[8]) + int(file[9]) << 8
	last := 0
	for n in 0 ..= len(file) {
		if n > head + 600 && n < len(file) - 300 && n % 97 != 0 { continue }
		part := make([]u8, n) // its own block, for the sanitizer
		defer delete(part)
		copy(part, file)
		rep, fault := report_make(part, {conn = -1}, virtual.arena_allocator(&arena))
		testing.expectf(t, fault == (.Not_A_Recording if n < 12 else .Bad_Header if n < head else .None), "%d of %d bytes: %v", n, len(file), fault)
		if fault == .None {
			testing.expect(t, rep.fault == .None && (rep.stop != nil) == (n == len(file)) && rep.sent.bytes >= last)
			last = rep.sent.bytes
		}
		virtual.arena_free_all(&arena)
	}
	hostile_flips(t, &arena, file, head)
}

@(private = "file")
hostile_flips :: proc(t: ^testing.T, arena: ^virtual.Arena, file: []u8, head: int) {
	rand.reset(0xF11B)
	count: [Read_Fault]int
	bad := make([]u8, len(file))
	defer delete(bad)
	for i in 0 ..< 6000 {
		copy(bad, file)
		for _ in 0 ..= rand.int_max(3) {
			at := 8 + rand.int_max(head - 8) if i % 2 == 0 else head + rand.int_max(len(file) - head)
			bad[at] = u8(rand.int_max(256)) if i % 4 < 2 else bad[at] ~ (1 << uint(rand.int_max(8)))
		}
		context.allocator = virtual.arena_allocator(arena)
		rep, fault := report_make(bad, {conn = -1}, context.allocator)
		if fault == .None {
			fault = rep.fault
			sb := strings.builder_make()
			report_print(&sb, rep, {top = 10, seconds = i % 50 == 0})
			for c in transmute([]u8)strings.to_string(sb) { testing.expect(t, c == '\n' || c >= ' ' && c != 0x7F) }
		}
		count[fault] += 1
		virtual.arena_free_all(arena)
	}
	testing.expectf(t, count[.None] > 500 && count[.Bad_Header] > 500 && count[.Bad_Record] > 100 && count[.No_Memory] == 0, "%v", count)
}

@(test)
test_big_add :: proc(t: ^testing.T) {
	w := new(Way)
	defer free(w)
	all: [500]Rank
	for &x, i in all {
		x = {rand.int_max(60), i}
		big_add(w, {bytes = x.weight, at_us = i64(i)})
	}
	rank(all[:])
	testing.expect_value(t, w.nbig, BIG_MAX)
	for b, i in w.big { testing.expect(t, b.bytes == all[i].weight && int(b.at_us) == all[i].index) }
}
