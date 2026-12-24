package token

import "core:testing"
import "../crypto"

// Made with another library (pycryptodome's ChaCha20_Poly1305, 24-byte nonce) from the layout in
// token.odin: key bytes 0..31, server 32..63, secret 64..95, nonce 96..119, player
// 0x1122334455667788, expires 1800000000, data "team=blue". A login server in another language can
// check itself against it.
VECTOR :: "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj9AQUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVpbXF1eX2BhYmNkZWZnaGlqa2xtbm9wcXJzdHV2dz2u13MSO3Y5I8W0RAFwA75yv9lvShS0IxhUbD3ZPCqut6aFC628Md0nYv3PaiYKprQ8y4KaShK1haTOvPPKnZO+i6LorYmwJlF9d8XL/pDNhZzFvfc+PXMJcLQ2Q0K//YMV1bFkYuREVYAbdH/uIhd3gHN4qhM467dVyxvgSzRo0x6CpJ+xpJNDSmpwSaTUVnBoAmcJCqZj9n+kSGxVc0YxBkWnBRvuOtHqLO4Ps3i6uKE92C6flbF3ehb94Ttq+5UTv7F2cB//aVFRaOtzVIo="

@(private = "file")
counted :: proc($T: typeid, from: u8) -> (k: T) {
	for &b, i in k { b = from + u8(i) }
	return
}

@(test)
test_token_vector :: proc(t: ^testing.T) {
	key, server := counted(Key, 0), counted(crypto.Key, 32)
	want := Ticket{server = server, secret = counted(crypto.Key, 64)}
	seal(&key, &want, 0x1122334455667788, 1800000000, transmute([]u8)string("team=blue"), counted([NONCE_BYTES]u8, 96))
	text := ticket_text(want)
	testing.expect_value(t, string(text[:]), VECTOR)
	got, ok := ticket_parse(VECTOR)
	testing.expect(t, ok && got == want)
	g, opened := open(&key, server, got.sealed[:])
	testing.expect(t, opened)
	testing.expect(t, g.player == 0x1122334455667788 && g.expires == 1800000000 && g.secret == want.secret)
	testing.expect_value(t, string(g.data[:g.data_len]), "team=blue")
}

@(test)
test_token_issue :: proc(t: ^testing.T) {
	key, server := key_generate(), counted(crypto.Key, 1)
	full: [DATA_MAX + 1]u8
	for &b, i in full { b = u8(i & 0xff) }
	for n in ([?]int{0, 1, DATA_MAX}) {
		a, ok := issue(&key, server, max(u64), max(i64), full[:n])
		testing.expect(t, ok && a.server == server)
		g, opened := open(&key, server, a.sealed[:])
		testing.expect(t, opened && g.player == max(u64) && g.expires == max(i64) && g.secret == a.secret)
		testing.expect(t, g.data_len == n && string(g.data[:n]) == string(full[:n]))
	}
	a, _ := issue(&key, server, 1, 1)
	b, _ := issue(&key, server, 1, 1)
	testing.expect(t, a.secret != b.secret && a.sealed != b.sealed, "two tickets share their random parts")
	_, long := issue(&key, server, 1, 1, full[:])
	_, before := issue(&key, server, 1, -1)
	unset: Key
	_, no_key := issue(&unset, server, 1, 1)
	testing.expect(t, !long && !before && !no_key)
}

// One changed bit anywhere, another key, another server or another length: no token.
@(test)
test_token_forged :: proc(t: ^testing.T) {
	key, server := key_generate(), counted(crypto.Key, 1)
	a, _ := issue(&key, server, 7, 100)
	for bit in 0 ..< SEALED_BYTES * 8 {
		bad := a.sealed
		bad[bit / 8] ~= 1 << uint(bit % 8)
		_, ok := open(&key, server, bad[:])
		testing.expectf(t, !ok, "bit %d changed, and it still opens", bit)
	}
	other := key_generate()
	_, wrong_key := open(&other, server, a.sealed[:])
	_, wrong_server := open(&key, counted(crypto.Key, 2), a.sealed[:])
	_, short := open(&key, server, a.sealed[:SEALED_BYTES - 1])
	_, none := open(&key, server, nil)
	testing.expect(t, !wrong_key && !wrong_server && !short && !none)
}

@(test)
test_token_text :: proc(t: ^testing.T) {
	key := key_generate()
	a, _ := issue(&key, counted(crypto.Key, 1), 7, 100)
	text := ticket_text(a)
	back, ok := ticket_parse(string(text[:]))
	testing.expect(t, ok && back == a)
	_, short := ticket_parse(string(text[:TICKET_TEXT - 1]))
	_, empty := ticket_parse("")
	testing.expect(t, !short && !empty)
	for at in 0 ..< TICKET_TEXT {
		for ch in ([?]u8{'=', ' ', '-', '\n', 0, 255}) {
			bad := text
			if bad[at] == ch { continue }
			bad[at] = ch
			_, parsed := ticket_parse(string(bad[:]))
			testing.expectf(t, !parsed, "%d in place %d parses", ch, at)
		}
	}
	// The last character before the padding holds four bits of data: the other two must be zero, or
	// two texts would be one ticket.
	twin := text
	twin[TICKET_TEXT - 2] += 1
	_, parsed := ticket_parse(string(twin[:]))
	testing.expect(t, !parsed, "spare bits set, and it still parses")
}

// A token works once, for as long as it is remembered, and a full table takes no more.
@(test)
test_token_used :: proc(t: ^testing.T) {
	NOW :: 1000
	key, server := key_generate(), counted(crypto.Key, 1)
	u: Used
	if !used_init(&u, 2) { testing.fail_now(t, "no memory") }
	defer used_destroy(&u)
	ticket :: proc(key: ^Key, server: crypto.Key, expires: i64) -> [SEALED_BYTES]u8 {
		a, _ := issue(key, server, 7, expires)
		return a.sealed
	}
	verdict :: proc(key: ^Key, server: crypto.Key, u: ^Used, sealed: [SEALED_BYTES]u8, now: i64) -> Verdict {
		sealed := sealed
		_, v := read(key, server, u, sealed[:], now)
		return v
	}
	late, long := ticket(&key, server, NOW), ticket(&key, server, NOW + LIFE_MAX_S + 1)
	testing.expect_value(t, verdict(&key, server, &u, late, NOW), Verdict.Expired)
	testing.expect_value(t, verdict(&key, server, &u, long, NOW), Verdict.Too_Long)
	testing.expect_value(t, verdict(&key, counted(crypto.Key, 2), &u, late, NOW), Verdict.Bad)
	a, b, c := ticket(&key, server, NOW + 1), ticket(&key, server, NOW + LIFE_MAX_S), ticket(&key, server, NOW + 60)
	for _ in 0 ..< 2 { testing.expect_value(t, verdict(&key, server, &u, a, NOW), Verdict.Ok) }
	testing.expect_value(t, used_add(&u, id_of(a[:]), NOW + 1, NOW), Verdict.Ok)
	testing.expect_value(t, used_add(&u, id_of(a[:]), NOW + 1, NOW), Verdict.Used)
	testing.expect_value(t, verdict(&key, server, &u, a, NOW), Verdict.Used)
	testing.expect_value(t, used_add(&u, id_of(b[:]), NOW + LIFE_MAX_S, NOW), Verdict.Ok)
	testing.expect_value(t, verdict(&key, server, &u, c, NOW), Verdict.Full)
	testing.expect_value(t, used_add(&u, id_of(c[:]), NOW + 60, NOW), Verdict.Full)
	// a's place is free KEEP_S after it expired, and not before.
	testing.expect_value(t, used_add(&u, id_of(c[:]), NOW + 60, NOW + KEEP_S), Verdict.Full)
	testing.expect_value(t, used_add(&u, id_of(c[:]), NOW + 60, NOW + 1 + KEEP_S), Verdict.Ok)
	testing.expect_value(t, verdict(&key, server, &u, b, NOW + 1 + KEEP_S), Verdict.Used)
}
