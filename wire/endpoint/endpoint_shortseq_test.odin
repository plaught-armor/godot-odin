package endpoint

// The short form's five seq bits under deep reorder: a packet that more than SHORT_BEHIND later
// ones overtook is placed 32k too far ahead and found by its tag at a lower seq. The scripted
// tests hold the client's packets on the Ring and hand them to the server in a chosen order; the
// conditioned ones run on every backend.

import "core:encoding/endian"
import "core:slice"
import "core:testing"
import "../crypto"
import "../transport"

@(private = "file")
Held :: struct {
	pkts: [dynamic][]u8,
	addr: transport.Addr, // the client's, as the server sees it
}

@(private = "file")
held_free :: proc(h: ^Held) {
	for b in h.pkts { delete(b) }
	delete(h.pkts)
}

// Sends n one-packet messages on channel 1 (unreliable) from the client, numbered from
// len(h.pkts), and keeps the packets the server would receive, unread. Before each the client
// learns the server's top, as from an ack that came at once, so it keeps the short form while
// the server has what came before (send_long).
@(private = "file")
hold :: proc(p: ^Pair, h: ^Held, n: int) {
	sh, _ := server(&p.c)
	sc := &p.s.conns[conn_of(&p.s, p.rs.conn)]
	buf: [8]u8
	for _ in 0 ..< n {
		p.c.conns[0].cs.peer_top = sc.sess.rx.top
		p.c.conns[0].last_recv_ns = p.now
		p.c.conns[0].last_long_ns = p.now // no migration long form
		endian.unchecked_put_u64le(buf[:], u64(len(h.pkts)))
		send(&p.c, sh, 1, buf[:], p.now)
		flush(&p.c, p.now)
		rx := transport.recv_batch(&p.s.t, p.now)
		for &d in rx {
			h.addr = d.addr
			append(&h.pkts, slice.clone(d.buf[:d.len]))
		}
		transport.recv_done(&p.s.t)
	}
}

@(private = "file")
give :: proc(p: ^Pair, h: ^Held, i: int) {
	b := slice.clone(h.pkts[i])
	defer delete(b)
	d := transport.Datagram{buf = b, len = len(b), addr = h.addr}
	p.s.now = p.now
	packet_in(&p.s, &d)
}

// A copy of held packet i, which the server took: refused as replayed with no failed tag and no
// message. It is tried only when its residue places it ahead of top, and that one try is charged
// to the key (a forgery that keeps a tag prefix gains nothing); placed at or below top it costs
// no try at all.
@(private = "file")
dup_back :: proc(t: ^testing.T, p: ^Pair, h: ^Held, i: int, loc := #caller_location) {
	sc := &p.s.conns[conn_of(&p.s, p.rs.conn)]
	b := h.pkts[i]
	top := sc.sess.rx.top
	want_t := 0
	if b[0] & HDR_LONG == 0 && seq_place(top, u64(b[0] & HDR_SEQ), SHORT_BEHIND - 1, 5) > top { want_t = 1 }
	st, fails, n := p.s.stats, sc.auth_fails + sc.rk.fails_next, len(p.rs.msgs)
	give(p, h, i)
	testing.expectf(t, p.s.stats.replayed - st.replayed == 1, "dup %d: replayed +%d", i, p.s.stats.replayed - st.replayed, loc = loc)
	testing.expectf(t, p.s.stats.auth_failed == st.auth_failed, "dup %d: auth_failed +%d", i, p.s.stats.auth_failed - st.auth_failed, loc = loc)
	testing.expectf(t, p.s.stats.tag_checks - st.tag_checks == want_t, "dup %d: %d tries, want %d", i, p.s.stats.tag_checks - st.tag_checks, want_t, loc = loc)
	charged := sc.auth_fails + sc.rk.fails_next - fails // to the key it was tried under
	testing.expectf(t, charged == u64(want_t), "dup %d: %d charged, want %d", i, charged, want_t, loc = loc)
	testing.expectf(t, len(p.rs.msgs) == n, "dup %d: a message arrived", i, loc = loc)
}

// The messages numbered want arrived at the server, each once, and nothing else on channel 1.
@(private = "file")
got_exactly :: proc(t: ^testing.T, p: ^Pair, from: int, want: []int) -> bool {
	seen: [dynamic]int
	defer delete(seen)
	for m in p.rs.msgs[from:] {
		if m.chan != 1 { continue }
		if len(m.data) != 8 { return testing.expect(t, false, "a changed message") }
		append(&seen, int(endian.unchecked_get_u64le(m.data)))
	}
	ok := testing.expect_value(t, len(seen), len(want))
	for w in want {
		n := 0
		for s in seen { if s == w { n += 1 } }
		ok &= testing.expectf(t, n == 1, "message %d arrived %d times", w, n)
	}
	return ok
}

@(private = "file")
short_pair :: proc(t: ^testing.T, p: ^Pair, cipher: crypto.Cipher, tag: int) -> bool {
	cfg := Config{channels = CHANS[:], cipher = cipher, tag = tag, sent_packets = 4096}
	if !testing.expect(t, pair_open(p, cfg, cfg)) { return false }
	if !testing.expect(t, pair_connect(t, p)) { return false }
	warm(p)
	step(p, 5)
	return true
}

// One packet held back behind d later ones, under every cipher and tag, in and out of a rekey
// switch window: it arrives at its true seq (or, at d = 1024, out of the window, is refused as
// replayed), and no legit packet counts in auth_failed.
@(test)
test_short_late :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return } // holds packets on the Ring
	DEPTHS :: [?]int{1, 7, 8, 9, 23, 24, 25, 31, 32, 33, 39, 40, 41, 64, 65, 500, 1000, 1015, 1016, 1023, 1024, 1100}
	for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{crypto.SHORT_TAG_BYTES, crypto.TAG_BYTES}) {
			for window in ([?]bool{false, true}) {
				for d in DEPTHS {
					p: Pair
					defer pair_close(&p)
					if !short_pair(t, &p, cipher, tag) { return }
					failed := 0
					if window {
						// The server asks for a rekey and the switch runs: the held packets are under
						// the next key, with the old one still live.
						ci := conn_of(&p.s, p.rs.conn)
						c := &p.s.conns[ci]
						at := rekey_at(&c.sess)
						if c.auth_fails < at - 1 { c.auth_fails = at - 1 }
						forge_long(&p.s, ci, p.now)
						testing.expect_value(t, c.rk.state, Rekey_State.Asked)
						failed = 1
						step(&p, 5)
						testing.expect_value(t, c.rk.state, Rekey_State.Live)
					}
					h: Held
					defer held_free(&h)
					from := len(p.rs.msgs)
					hold(&p, &h, 1)
					for i in 1 ..= d { hold(&p, &h, 1); give(&p, &h, i) }
					if !testing.expect_value(t, len(h.pkts), d + 1) { return }
					longs := 0
					for b in h.pkts { if b[0] & HDR_LONG != 0 { longs += 1 } }
					testing.expect_value(t, longs, 0)
					st := p.s.stats
					give(&p, &h, 0)
					want := make([dynamic]int, 0, d + 1)
					defer delete(want)
					if d < crypto.REPLAY_BITS { append(&want, 0) }
					for i in 1 ..= d { append(&want, i) }
					got_exactly(t, &p, from, want[:])
					testing.expectf(t, st.auth_failed == failed, "%v tag %d window %v d %d: auth_failed %d", cipher, tag, window, d, st.auth_failed)
					tries := p.s.stats.tag_checks - st.tag_checks
					retries := p.s.stats.short_retries - st.short_retries
					trials := p.s.stats.rekey_trials - st.rekey_trials
					if d >= crypto.REPLAY_BITS {
						// Out of the window: refused, untried when its residue places it at or below
						// top, else after one failed try there (it cannot be told from a forgery).
						k := (d - SHORT_BEHIND) / SHORT_SPAN + 1
						want_t := 1 if k * SHORT_SPAN > d else 0
						testing.expectf(t, tries == want_t, "d %d: %d tries, want %d", d, tries, want_t)
						testing.expect_value(t, p.s.stats.replayed - st.replayed, 1 - want_t)
						testing.expect_value(t, p.s.stats.auth_failed - st.auth_failed, want_t)
					} else {
						// Placed at the nearest seq of its residue above top - SHORT_BEHIND; every seq
						// between that and the true one was seen, so there is one try there if it is
						// ahead of top, then the true seq.
						k := 0 if d < SHORT_BEHIND else (d - SHORT_BEHIND) / SHORT_SPAN + 1
						want_r := 1 if k * SHORT_SPAN > d else 0
						testing.expectf(t, retries == want_r, "%v tag %d window %v d %d: %d retries, want %d", cipher, tag, window, d, retries, want_r)
						testing.expectf(t, tries == 1 + retries + trials, "d %d: %d tries, %d retries, %d trials", d, tries, retries, trials)
					}
					// Copies of taken packets, near and deep in the window: replays, never tag failures.
					for i in ([?]int{0, 1, d / 2, d - 1, d}) {
						if i < 0 || (d >= crypto.REPLAY_BITS && i == 0) || d - i > 900 { continue }
						dup_back(t, &p, &h, i)
					}
					testing.expect_value(t, nlogged, 0)
				}
			}
		}
	}
}

// One long-form junk packet far ahead, to take the receiver to rekey_at.
@(private = "file")
forge_long :: proc(e: ^Endpoint, ci: int, now: i64) {
	c := &e.conns[ci]
	b: [80]u8
	for &x, j in b { x = u8(j * 17 + 5) } // wraps: fill pattern
	b[0] = DATA_MARK | HDR_LONG
	endian.unchecked_put_u32le(b[1:], c.id)
	endian.unchecked_put_u32le(b[5:], u32(c.sess.rx.top + 1 << 20))
	d := transport.Datagram{buf = b[:], len = len(b), addr = c.addr}
	e.now = now
	packet_in(e, &d)
}

// Several late packets at one residue, among holes left by loss: every packet given arrives once,
// the dropped ones never, no failed tag; and the sender's long form across loss bursts of 25,
// 32 and 100 places exactly.
@(test)
test_short_late_with_holes :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return }
	for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{crypto.SHORT_TAG_BYTES, crypto.TAG_BYTES}) {
			p: Pair
			defer pair_close(&p)
			if !short_pair(t, &p, cipher, tag) { return }
			h: Held
			defer held_free(&h)
			late := [?]int{0, 1, 32, 33, 64, 96, 128, 200}
			is_late :: proc(late: []int, i: int) -> bool { for l in late { if l == i { return true } }; return false }
			dropped :: proc(i: int) -> bool { return (i >= 40 && i < 45) || (i >= 70 && i < 95) || (i >= 130 && i < 162) || (i >= 170 && i < 199) }
			from := len(p.rs.msgs)
			want: [dynamic]int
			defer delete(want)
			for i in 0 ..< 300 {
				hold(&p, &h, 1)
				if dropped(i) || is_late(late[:], i) { continue }
				give(&p, &h, i)
				append(&want, i)
			}
			#reverse for l in late { give(&p, &h, l); append(&want, l) }
			got_exactly(t, &p, from, want[:])
			testing.expect_value(t, p.s.stats.auth_failed, 0)
			testing.expect(t, p.s.stats.short_retries > 0)
			// Copies of every late packet, their neighbours and the newest, among the holes.
			for l in late { for i in ([?]int{l, l + 2, l + 31}) { if !dropped(i) { dup_back(t, &p, &h, i) } } }
			for i in 295 ..< 300 { dup_back(t, &p, &h, i) }
			testing.expect_value(t, p.s.stats.auth_failed, 0)
			testing.expect_value(t, nlogged, 0)
			// Loss bursts with the sender's rule: drop b packets (unacked), then resume.
			for b in ([?]int{25, 32, 100}) {
				step(&p, 20) // acks: peer_top catches up
				h2: Held
				defer held_free(&h2)
				f2 := len(p.rs.msgs)
				want2: [dynamic]int
				defer delete(want2)
				longs := 0
				for i in 0 ..< b + 40 {
					hold(&p, &h2, 1)
					if i < b { continue }
					if h2.pkts[i][0] & HDR_LONG != 0 { longs += 1 }
					give(&p, &h2, i)
					append(&want2, i)
				}
				testing.expectf(t, longs > 0, "burst %d: no long form past SHORT_AHEAD", b)
				got_exactly(t, &p, f2, want2[:])
				testing.expect_value(t, p.s.stats.auth_failed, 0)
				// Back to the short form once the acks catch up.
				step(&p, 20)
				h3: Held
				defer held_free(&h3)
				hold(&p, &h3, 1)
				testing.expectf(t, len(h3.pkts) == 1 && h3.pkts[0][0] & HDR_LONG == 0, "no short form after the ack: %d packets, first %x, tx %d peer_top %d", len(h3.pkts), h3.pkts[0][0] if len(h3.pkts) > 0 else 0, p.c.conns[0].sess.tx_seq, p.c.conns[0].cs.peer_top)
			}
		}
	}
}

// Forged short packets at every residue, with holes in the window: each is tried at the placed
// seq if it is a hole and at every hole of its residue below, nearest first; it counts once in
// auth_failed and once per try against the key.
@(test)
test_short_junk_tries :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return }
	for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{crypto.SHORT_TAG_BYTES, crypto.TAG_BYTES}) {
			for lossy in ([?]bool{false, true}) {
				p: Pair
				defer pair_close(&p)
				if !short_pair(t, &p, cipher, tag) { return }
				h: Held
				defer held_free(&h)
				for i in 0 ..< 1200 {
					hold(&p, &h, 1)
					if lossy && (i % 3 == 0 || (i >= 400 && i < 700)) { continue }
					give(&p, &h, i)
				}
				ci := conn_of(&p.s, p.rs.conn)
				c := &p.s.conns[ci]
				for r in 0 ..< 32 {
					rx := c.sess.rx
					placed := seq_place(rx.top, u64(r), SHORT_BEHIND - 1, 5)
					want := 0
					for k in 0 ..< SHORT_TRIES {
						s := placed - u64(k * SHORT_SPAN)
						if u64(k * SHORT_SPAN) >= placed { break }
						if crypto.replay_check(&rx, s) { want += 1 }
					}
					checks, failed, fails := p.s.stats.tag_checks, p.s.stats.auth_failed, c.auth_fails
					replayed := p.s.stats.replayed
					b: [64]u8
					for &x, j in b { x = u8(r * 29 + j * 13 + 1) } // wraps: fill pattern
					b[0] = DATA_MARK | u8(r)
					d := transport.Datagram{buf = b[:], len = len(b), addr = h.addr}
					p.s.now = p.now
					packet_in(&p.s, &d)
					testing.expectf(t, p.s.stats.tag_checks - checks == want, "residue %d lossy %v: %d tries, want %d", r, lossy, p.s.stats.tag_checks - checks, want)
					testing.expect_value(t, c.auth_fails - fails, u64(want))
					if want > 0 {
						testing.expect_value(t, p.s.stats.auth_failed - failed, 1)
					} else {
						testing.expect_value(t, p.s.stats.replayed - replayed, 1)
					}
					if !lossy { testing.expect(t, want <= 1, "a hole without loss") }
				}
				testing.expect_value(t, nlogged, 0)
			}
		}
	}
}

// The candidate walk at the seq edges: never below seq 1, never out of the window, and the same
// at the long form's 32-bit wrap and just under SEQ_LIMIT.
@(test)
test_short_next_edges :: proc(t: ^testing.T) {
	r: crypto.Replay
	crypto.replay_init(&r)
	// A young connection: top 40, seqs 1..40 seen but 3 and 35.
	for s in u64(1) ..= 40 { if s != 3 && s != 35 { crypto.replay_mark(&r, s) } }
	testing.expect_value(t, short_next(&r, 67), 35)
	testing.expect_value(t, short_next(&r, 35), 3)
	testing.expect_value(t, short_next(&r, 3), 0)
	testing.expect_value(t, short_next(&r, 32), 0) // 0 is no seq
	testing.expect_value(t, short_next(&r, 33), 0) // 1 seen
	for base in ([?]u64{1 << 32 - 600, 1 << 32 - 10, 1 << 32, crypto.SEQ_LIMIT - 2000}) {
		crypto.replay_init(&r)
		top := base + 1100
		for s in base ..= top { crypto.replay_mark(&r, s) }
		testing.expect_value(t, short_next(&r, top + 20), 0) // every slot seen
		// The oldest slot in the window, and the first one past it.
		old := top - (crypto.REPLAY_BITS - 1)
		r2 := r
		r2.bits[(old / 64) % len(r2.bits)] &~= u64(1) << (old % 64)
		testing.expect(t, crypto.replay_check(&r2, old))
		placed := old + 32 * ((top + 24 - old) / 32)
		testing.expect_value(t, short_next(&r2, placed), old)
		gone := old - 1
		testing.expect(t, !crypto.replay_check(&r2, gone))
		placed = gone + 32 * ((top + 24 - gone) / 32)
		testing.expect_value(t, short_next(&r2, placed), 0)
		// A hole at every residue slot below: nearest first.
		r3 := r
		for k in u64(1) ..= 3 {
			s := top - 32 * k
			r3.bits[(s / 64) % len(r3.bits)] &~= u64(1) << (s % 64)
		}
		testing.expect_value(t, short_next(&r3, top), top - 32)
		testing.expect_value(t, short_next(&r3, top - 32), top - 64)
		testing.expect_value(t, short_next(&r3, top - 96), 0)
	}
	// The most tries one packet can take: placed at top + 24, holes back to the window's end.
	crypto.replay_init(&r)
	top := u64(5000)
	crypto.replay_mark(&r, top)
	n := 1
	for s := short_next(&r, top + 24); s != 0; s = short_next(&r, s) { n += 1 }
	testing.expect_value(t, n, SHORT_TRIES)
}

// An on-path attacker drops packets to make holes (here every other one, and bursts), then
// floods short junk from the client's address: every junk packet costs 1 + holes tries, the
// receiver rekeys on the tries and stays up, and reliable traffic loses nothing but the dropped
// packets, which it resends.
@(test)
test_short_holes_flood :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return }
	for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{crypto.SHORT_TAG_BYTES, crypto.TAG_BYTES}) {
			p: Pair
			defer pair_close(&p)
			cfg := Config{channels = CHANS[:], cipher = cipher, tag = tag, sent_packets = 4096, chunks_per_conn = 2048}
			if !testing.expect(t, pair_open(&p, cfg, cfg)) { return }
			if !testing.expect(t, pair_connect(t, &p)) { return }
			warm(&p)
			ci := conn_of(&p.s, p.rs.conn)
			c := &p.s.conns[ci]
			at := rekey_at(&c.sess)
			if at > 3000 { c.auth_fails = at - 3000 } // a small WIRE_REKEY_AT is reached by the flood alone
			sh, _ := server(&p.c)
			buf: [100]u8
			sent, junk, n := 0, 0, 0
			from := len(p.rs.msgs)
			addr: transport.Addr
			for round in 0 ..< 600 {
				for _ in 0 ..< 4 {
					if send(&p.c, sh, 0, pattern(buf[:], sent, len(buf)), p.now) == .Ok { sent += 1 }
				}
				p.now += 1_000_000
				poll(&p.c, p.now)
				// The attacker: every other packet the client sends, and bursts of 30, never arrive.
				rx := transport.recv_batch(&p.s.t, p.now)
				for &d in rx {
					n += 1
					addr = d.addr
					if n % 2 == 0 || (round % 50 >= 10 && round % 50 < 18) { continue }
					p.s.now = p.now
					packet_in(&p.s, &d)
				}
				transport.recv_done(&p.s.t)
				if p.s.conns[ci].state != .Connected { break }
				for j in 0 ..< 40 {
					b: [64]u8
					for &x, k in b { x = u8(round * 7 + j * 31 + k * 13) } // wraps: fill pattern
					b[0] = DATA_MARK | u8((round + j) % 32)
					d := transport.Datagram{buf = b[:], len = len(b), addr = addr}
					p.s.now = p.now
					packet_in(&p.s, &d)
					junk += 1
				}
				poll(&p.s, p.now)
			}
			// Let reliable traffic finish with no attacker, and the switch commit.
			for spin := 0; spin < 5000 && (len(p.rs.msgs) - from < sent || p.s.stats.rekeys == 0); spin += 1 { step(&p, 1) }
			testing.expect_value(t, len(p.rs.msgs) - from, sent)
			for m, i in p.rs.msgs[from:] { if !is_pattern(m.data, i) { testing.expect(t, false, "a message changed or reordered"); break } }
			testing.expect_value(t, conn_count(&p.s), 1)
			testing.expect(t, p.s.stats.rekeys >= 1, "no rekey")
			testing.expect_value(t, p.s.stats.integrity_closed, 0)
			testing.expect(t, p.s.stats.short_retries > junk, "junk took no extra tries")
			testing.expect_value(t, p.s.stats.wrong_addr, 0)
			// Junk whose residue has no hole and places at or below top is refused untried.
			testing.expect_value(t, p.s.stats.auth_failed + p.s.stats.replayed, junk)
			testing.expect(t, p.s.stats.auth_failed > junk / 2, "junk was not tried")
			testing.expect_value(t, nlogged, 0)
		}
	}
}

// Deep reorder from the conditioner on every backend: 32 messages a step under 20 ms jitter and
// loss. No packet fails its tag and every message arrives. With duplicates too, only a duplicate
// may fail: one of a packet already taken, late past SHORT_BEHIND, that its residue places
// ahead of top, is tried there once (it cannot be told from a forgery).
@(test)
test_short_conditioned :: proc(t: ^testing.T) {
	for dup in ([?]int{0, 30}) {
		for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
			for tag in ([?]int{crypto.SHORT_TAG_BYTES, crypto.TAG_BYTES}) {
				p: Pair
				defer pair_close(&p)
				cond := transport.Conditioner_Config{enabled = true, loss_permille = 50, dup_permille = dup, latency_ns = 10_000_000, jitter_ns = 20_000_000, seed = 21, capacity = 8192}
				scfg := Config{channels = CHANS[:], cipher = cipher, tag = tag, chunks_per_conn = 4096, sent_packets = 4096}
				ccfg := scfg
				scfg.transport.cond = cond
				cond.seed = 22
				ccfg.transport.cond = cond
				if !testing.expect(t, pair_open(&p, scfg, ccfg)) { return }
				if !testing.expect(t, pair_connect(t, &p)) { return }
				sh, _ := server(&p.c)
				buf: [100]u8
				cs, ss := 0, 0
				c0, s0 := len(p.rs.msgs), len(p.rc.msgs)
				for _ in 0 ..< 300 {
					for _ in 0 ..< 16 {
						if send(&p.c, sh, 0, pattern(buf[:], cs, len(buf)), p.now) == .Ok { cs += 1 }
						if send(&p.s, p.rs.conn, 0, pattern(buf[:], ss, len(buf)), p.now) == .Ok { ss += 1 }
					}
					step(&p, 1)
				}
				for spin := 0; spin < 20_000 && (len(p.rs.msgs) - c0 < cs || len(p.rc.msgs) - s0 < ss); spin += 1 { step(&p, 1) }
				testing.expect_value(t, len(p.rs.msgs) - c0, cs)
				testing.expect_value(t, len(p.rc.msgs) - s0, ss)
				for m, i in p.rs.msgs[c0:] { if !is_pattern(m.data, i) { testing.expect(t, false, "a message changed or reordered"); break } }
				for m, i in p.rc.msgs[s0:] { if !is_pattern(m.data, i) { testing.expect(t, false, "a message changed or reordered"); break } }
				for e, i in ([?]^Endpoint{&p.s, &p.c}) {
					peer := &p.c if i == 0 else &p.s
					testing.expectf(t, e.stats.auth_failed == 0, "%v tag %d dup %d: %d packets failed, %d duplicated", cipher, tag, dup, e.stats.auth_failed, peer.t.stats.cond_duped)
					if dup > 0 { testing.expect(t, e.stats.replayed > 0, "no duplicate arrived") }
					testing.expect(t, e.stats.short_retries > 0, "no deep reorder")
				}
				testing.expect_value(t, nlogged, 0)
			}
		}
	}
}


// Packets taken under the old key, copied after the switch committed: replays, no failed tag
// (the tags stay across a rekey).
@(test)
test_short_dup_after_rekey :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return }
	for cipher in ([?]crypto.Cipher{.ChaCha, .AES}) {
		for tag in ([?]int{crypto.SHORT_TAG_BYTES, crypto.TAG_BYTES}) {
			p: Pair
			defer pair_close(&p)
			if !short_pair(t, &p, cipher, tag) { return }
			h: Held
			defer held_free(&h)
			for i in 0 ..< 40 { hold(&p, &h, 1); give(&p, &h, i) }
			ci := conn_of(&p.s, p.rs.conn)
			c := &p.s.conns[ci]
			rekeys := p.s.stats.rekeys
			at := rekey_at(&c.sess)
			if c.auth_fails < at - 1 { c.auth_fails = at - 1 }
			forge_long(&p.s, ci, p.now)
			for spin := 0; spin < 100 && !(c.rk.state == .None && p.s.stats.rekeys > rekeys); spin += 1 {
				hold(&p, &h, 1)
				give(&p, &h, len(h.pkts) - 1)
				step(&p, 1, 100_000_000)
			}
			if !testing.expectf(t, c.rk.state == .None && p.s.stats.rekeys == rekeys + 1, "the switch did not commit: %v", c.rk.state) { return }
			failed := p.s.stats.auth_failed
			for i in 0 ..< 40 { dup_back(t, &p, &h, i) }
			testing.expect_value(t, p.s.stats.auth_failed, failed)
			testing.expect_value(t, nlogged, 0)
		}
	}
}

// A slot freed and taken by a new connection starts with no tags, so none left by the old one
// can match: the new one's late packets all arrive, none counts as replayed.
@(test)
test_short_slot_reuse :: proc(t: ^testing.T) {
	if TEST_BACKEND != .Ring { return }
	p: Pair
	defer pair_close(&p)
	if !short_pair(t, &p, .ChaCha, crypto.SHORT_TAG_BYTES) { return }
	h: Held
	defer held_free(&h)
	for i in 0 ..< 64 { hold(&p, &h, 1); give(&p, &h, i) }
	ci := conn_of(&p.s, p.rs.conn)
	tags := p.s.tags[ci * crypto.REPLAY_BITS:][:crypto.REPLAY_BITS]
	nz := 0
	for x in tags { if x != 0 { nz += 1 } }
	testing.expect(t, nz >= 64, "the taken packets left no tags")
	sh, _ := server(&p.c)
	disconnect(&p.c, sh, p.now)
	step(&p, 3)
	if !testing.expect_value(t, conn_count(&p.s), 0) { return }
	nz = 0
	for x in tags { if x != 0 { nz += 1 } }
	testing.expect_value(t, nz, 0)
	if !testing.expect(t, pair_connect(t, &p)) { return }
	warm(&p)
	step(&p, 5)
	testing.expect_value(t, conn_of(&p.s, p.rs.conn), ci)
	h2: Held
	defer held_free(&h2)
	from := len(p.rs.msgs)
	replayed := p.s.stats.replayed
	hold(&p, &h2, 1)
	for i in 1 ..< 64 { hold(&p, &h2, 1); give(&p, &h2, i) }
	give(&p, &h2, 0)
	want: [64]int
	for &w, i in want { w = i }
	got_exactly(t, &p, from, want[:])
	testing.expect_value(t, p.s.stats.replayed, replayed)
	testing.expect_value(t, p.s.stats.auth_failed, 0)
	testing.expect_value(t, nlogged, 0)
}
