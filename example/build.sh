#!/usr/bin/env bash
# Build the example extension into example/project/bin, then run its test with the given engine.
#
#   example/build.sh /path/to/godot
#   example/build.sh --update /path/to/godot   # rewrite golden/*.txt from this build
#
# The golden checks compare what the bindings generate and what the example registers and
# returns with the committed copies: the gen_ files, golden/classdb.txt and golden/trace.txt. The
# errors goldens, one per engine version, hold where the errors test.gd, golden_trace.gd,
# task_guard_test.gd, bounds_test.gd, crash_test.gd and release_checks.gd raise on purpose come
# from; every other run fails on any error or warning.
set -euo pipefail
cd "$(dirname "$0")"
update=0
if [ "${1:-}" = "--update" ]; then update=1; shift; fi
mkdir -p ../tmp
scratch=$(mktemp -d "$(cd .. && pwd)/tmp/golden.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
# golden NAME FILE: compares FILE with golden/NAME.txt, or with --update copies it there.
golden() {
	if [ "$update" = 1 ]; then cp "$2" "golden/$1.txt"; echo "$1 golden: UPDATED"; return; fi
	if diff -u "golden/$1.txt" "$2"; then echo "$1 golden: PASS"; else echo "$1 golden: FAIL"; exit 1; fi
}
# What CI's first job checks: no unused or shadowed name in any package, and strict style.
../tools/check_vet.sh
../tools/check_strict.sh
python3 ../tools/check_library_keys.py
# The bindings regenerated from the committed API dumps match the committed gen_ files.
python3 ../tools/odin_bindgen.py ../api "$scratch/bindgen" >/dev/null
for f in gdextension/gen_interface.odin godot/gen_types.odin godot/gen_builtins.odin \
	godot/gen_classes.odin godot/gen_constants.odin godot/gen_utility.odin godot/gen_virtuals.odin godot/gen_calls.odin godot/gen_await.odin \
	godot/gen_skipped.txt; do
	if ! diff -u "../$f" "$scratch/bindgen/$f"; then echo "bindgen golden: FAIL $f"; exit 1; fi
done
echo "bindgen golden: PASS"
# The alias packages regenerated from the committed godot/*.odin match the committed godot/*/ ones.
python3 ../tools/odin_aliasgen.py "$scratch/aliasgen"
# godot/Netsync is hand-written, not an alias package.
alias_dirs() { find "$1" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | grep -vx Netsync | sort; }
if ! diff -u <(alias_dirs ../godot) <(alias_dirs "$scratch/aliasgen/godot"); then echo "alias golden: FAIL package list"; exit 1; fi
for d in $(alias_dirs ../godot); do
	if ! diff -ru "../godot/$d" "$scratch/aliasgen/godot/$d"; then echo "alias golden: FAIL $d"; exit 1; fi
done
echo "alias golden: PASS"
# The bench pairs regenerated from the committed API dump and bindings match the committed ones.
python3 ../tools/bench_gen.py "$scratch/benchgen"
if ! diff -u ../bench/src/gen_replaced.odin "$scratch/benchgen/bench/src/gen_replaced.odin"; then echo "bench golden: FAIL"; exit 1; fi
echo "bench golden: PASS"
# The tables that the api check reads, regenerated from the committed API dump, match the committed ones.
python3 ../tools/api_check_gen.py "$scratch/apicheck"
if ! diff -u src/gen_api_check.odin "$scratch/apicheck/gen_api_check.odin"; then echo "api check golden: FAIL"; exit 1; fi
if ! diff -u ../docs/api/defaults.md "$scratch/apicheck/defaults.md"; then echo "api check golden: FAIL defaults.md"; exit 1; fi
echo "api check golden: PASS"
# The node path constants regenerated from the example's scenes match the committed gen_scene files.
mkdir "$scratch/scenegen"
python3 ../tools/odin_scenegen.py --package example --classes src --import ../../godot project "$scratch/scenegen"
if ! diff -u <(cd src && ls gen_scene_*.odin) <(cd "$scratch/scenegen" && ls gen_scene_*.odin); then echo "scene golden: FAIL file list"; exit 1; fi
for f in "$scratch"/scenegen/gen_scene_*.odin; do
	if ! diff -u "src/${f##*/}" "$f"; then echo "scene golden: FAIL ${f##*/}"; exit 1; fi
done
echo "scene golden: PASS"
# Scenes as the editor writes them, with what the example's have none of.
python3 ../tools/scenegen_test.py "$scratch/scenecases"
# A path the scene does not have fails the build: a package two levels below the repo, as src is,
# with the player scene's constants and one use of a mistyped one.
bad=$(mktemp -d "$(cd .. && pwd)/tmp/scenebad.XXXXXX")
sed 's/^package example$/package scenebad/' src/gen_scene_player.odin >"$bad/gen_scene_player.odin"
cat >"$bad/use.odin" <<'ODIN'
package scenebad

import "../../godot"

use :: proc(root: godot.Node) -> godot.Label {
	return godot.get_node(root, player_helth)
}
ODIN
if bad_out=$(odin check "$bad" -no-entry-point 2>&1); then rm -rf "$bad"; echo "scene typo: FAIL it built"; exit 1; fi
rm -rf "$bad"
if ! grep -q "Undeclared name: player_helth" <<<"$bad_out"; then printf '%s\n' "$bad_out" | head -5; echo "scene typo: FAIL wrong error"; exit 1; fi
echo "scene typo: PASS"
# The std430 checks and GLSL struct regenerated from the example's // std430 structs match the
# committed gen_gpu.odin and compute_probe.glslinc.
mkdir "$scratch/gpugen"
python3 ../tools/odin_gpugen.py --package example --import ../../godot --glsl "$scratch/gpugen/compute_probe.glslinc" src "$scratch/gpugen"
for f in src/gen_gpu.odin project/compute_probe.glslinc; do
	if ! diff -u "$f" "$scratch/gpugen/${f##*/}"; then echo "gpu golden: FAIL ${f##*/}"; exit 1; fi
done
echo "gpu golden: PASS"
# A struct Odin lays out apart from std430 fails the build, naming the field: a 2-vector after one
# scalar, at byte 4 in Odin and 8 in std430.
bad=$(mktemp -d "$(cd .. && pwd)/tmp/gpubad.XXXXXX")
cat >"$bad/bad.odin" <<'ODIN'
package gpubad

import "../../godot"

// std430
Bad :: struct {
	id: u32,
	uv: godot.Vector2,
}
ODIN
python3 ../tools/odin_gpugen.py --package gpubad --glsl "$bad/bad.glslinc" "$bad" "$bad"
if bad_out=$(odin check "$bad" -no-entry-point 2>&1); then rm -rf "$bad"; echo "gpu layout bad: FAIL it built"; exit 1; fi
if ! grep -q "Bad.uv: std430 puts it at byte 8" <<<"$bad_out"; then rm -rf "$bad"; printf '%s\n' "$bad_out" | head -5; echo "gpu layout bad: FAIL wrong error"; exit 1; fi
echo "gpu layout bad: PASS"
# A field type std430 has no match for fails the tool, naming the field.
cat >"$bad/bad.odin" <<'ODIN'
package gpubad

// std430
Bad :: struct {
	speed: f64,
}
ODIN
if bad_out=$(python3 ../tools/odin_gpugen.py --package gpubad --glsl "$bad/bad.glslinc" "$bad" "$bad" 2>&1); then rm -rf "$bad"; echo "gpu type bad: FAIL it ran"; exit 1; fi
rm -rf "$bad"
if ! grep -q "Bad.speed: cannot map f64 to std430" <<<"$bad_out"; then printf '%s\n' "$bad_out"; echo "gpu type bad: FAIL wrong error"; exit 1; fi
echo "gpu type bad: PASS"
# The save checks regenerated from the example's // pod structs match the committed gen_pod.odin.
mkdir "$scratch/podgen"
python3 ../tools/odin_podgen.py --package example --import ../../godot src "$scratch/podgen"
if ! diff -u src/gen_pod.odin "$scratch/podgen/gen_pod.odin"; then echo "pod golden: FAIL"; exit 1; fi
echo "pod golden: PASS"
# A string field fails the tool, naming the field and the column to use instead.
bad=$(mktemp -d "$(cd .. && pwd)/tmp/podbad.XXXXXX")
cat >"$bad/bad.odin" <<'ODIN'
package podbad

// pod
Bad :: struct {
	name: string,
}
ODIN
if bad_out=$(python3 ../tools/odin_podgen.py --package podbad "$bad" "$bad" 2>&1); then rm -rf "$bad"; echo "pod string bad: FAIL it ran"; exit 1; fi
if ! grep -q "Bad.name: cannot save string: text has no fixed size: use a godot.Text_Column" <<<"$bad_out"; then rm -rf "$bad"; printf '%s\n' "$bad_out"; echo "pod string bad: FAIL wrong error"; exit 1; fi
echo "pod string bad: PASS"
# A struct Odin pads past its fields fails the build: the u8 after the u32 leaves 3 bytes unnamed.
cat >"$bad/bad.odin" <<'ODIN'
package podbad

// pod
Bad :: struct {
	id:   u32,
	flag: u8,
}
ODIN
python3 ../tools/odin_podgen.py --package podbad "$bad" "$bad"
if bad_out=$(odin check "$bad" -no-entry-point 2>&1); then rm -rf "$bad"; echo "pod padding bad: FAIL it built"; exit 1; fi
if ! grep -q "Bad: its fields sum to 5 bytes and Odin pads it past that" <<<"$bad_out"; then rm -rf "$bad"; printf '%s\n' "$bad_out" | head -5; echo "pod padding bad: FAIL wrong error"; exit 1; fi
echo "pod padding bad: PASS"
# A field added after the checks were generated fails the build until the tool runs again.
cat >"$bad/bad.odin" <<'ODIN'
package podbad

// pod
Bad :: struct {
	id:   u32,
	flag: u8,
	_:    [3]u8,
}
ODIN
if bad_out=$(odin check "$bad" -no-entry-point 2>&1); then rm -rf "$bad"; echo "pod stale bad: FAIL it built"; exit 1; fi
rm -rf "$bad"
if ! grep -q "Bad: odin_podgen.py read 2 fields: rerun it" <<<"$bad_out"; then printf '%s\n' "$bad_out" | head -5; echo "pod stale bad: FAIL wrong error"; exit 1; fi
echo "pod stale bad: PASS"
# What the help pages take from the comments: a class's first sentence apart from the rest, fields
# declared together, a last enum value without a comma, and a signal by the variable that keeps it.
mkdir "$scratch/docgen"
cat >"$scratch/docgen/lamp.odin" <<'ODIN'
package lamp

// A lamp, e.g. one on a desk. It burns for `hours`. WHY: not in the help.
// Then it goes out.
Lamp :: struct {
	// Where it stands.
	x, y: f32,
	// How long it burns.
	hours: f32,
	// Its owner's.
	secret: rawptr `godot:"-"`,
}

// What a lamp gives.
Glow :: enum {
	// Yellow.
	WARM = 1,
	// Blue.
	COLD
}

// Emitted when it goes out.
went_out: godot.TypedSignal(proc())
// Emitted when it moves.
moved: godot.TypedSignal(proc(x, y: f32))

// Lights it.
lamp_light :: proc(self: ^Lamp) {}

register_lamp :: proc() {
	c := godot.class(Lamp, "Lamp", "Node")
	godot.enumerate(c, "Glow", Glow)
	godot.fields(c)
	godot.method(c, "light", lamp_light)
	went_out = godot.signal(c, "went_out", proc())
	moved = godot.signal(c, "moved", proc(x, y: f32))
}
ODIN
python3 ../tools/odin_docgen.py "$scratch/docgen" >/dev/null
golden docgen "$scratch/docgen/doc_classes.gen.xml"
python3 ../tools/odin_docgen.py src
mkdir -p project/bin
# wire's packages and their tests: the bit coding, the transport, the handshake, the channels
# and the snapshots. wire/bench, wire/meetd and wire/netreport are programs: the bench step and
# check_strict.sh build them, and they hold no tests.
# A failing run prints its whole report, which names the failing tests; a passing one, its summary.
# A leak or a bad free in a test fails it; without the define it is only a warning nobody sees.
wire_test() {
	local test_out
	if ! test_out=$(odin test "$@" -o:speed -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true 2>&1); then
		printf '%s\n' "$test_out" | tail -80
		echo "wire tests: FAIL $*"
		exit 1
	fi
	printf '%s\n' "$test_out" | tail -3
}
for pkg in ../wire ../wire/*/; do
	pkg=${pkg%/}
	case $pkg in ../wire/bench | ../wire/meetd | ../wire/netreport) continue ;; esac
	if ! compgen -G "$pkg/*.odin" >/dev/null; then continue; fi
	wire_test "$pkg"
done
# The endpoint again with rekey_at cut to 1024 failed tags, so its floods rekey on their own.
wire_test ../wire/endpoint -define:WIRE_REKEY_AT=1024
# The check that one thread uses an endpoint is only in a debug build.
wire_test ../wire/endpoint -debug -define:ODIN_TEST_NAMES=endpoint.test_other_thread_poll,endpoint.test_other_thread_close
# The codec's lane arithmetic against its Lean proofs. 77: no Lean on this machine.
../tools/proofs.sh || [ $? = 77 ]
# The generated codecs are current: tools/codecgen makes each one again, byte for byte. The flags
# are the ones wire/codec/codec_test.odin and wire/bench/bench.odin document.
odin build ../tools/codecgen -out:"$scratch/codecgen" -vet
# Every Odin block of README.md and docs/ compiles.
python3 ../tools/check_docs.py "$scratch/codecgen"
mkdir -p "$scratch/codec"
codecs=(
	"bench/codec_on.odin|../wire/bench --package wire_bench --prefix on_ --state Bench_Unit --seed 0xbe4c --wire ../"
	"bench/codec_off.odin|../wire/bench --package wire_bench --prefix off_ --state Bench_Unit --seed 0xbe4c --wire ../ --no-shuffle"
	"bench/codec_msg.odin|../wire/bench --package wire_bench --prefix msg_ --message Bench_Purchase --message Bench_World --seed 0xbe4d --wire ../"
	"bench/codec_pred.odin|../wire/bench --package wire_bench --prefix pred_ --state Bench_Ship --input Bench_Move --seed 0xbe4e --wire ../"
	"codec/codec_gen_test.odin|../wire/codec --package codec --wire ../ --prefix test_ --state Test_Ship --state Test_Unit --input Test_Move --input Test_Aim --seed 0x5eed"
	"codec/codec_gen_seed_test.odin|../wire/codec --package codec --wire ../ --prefix seed_ --state Test_Ship --state Test_Unit --input Test_Move --input Test_Aim --seed 0x5eee"
	"codec/codec_gen_plain_test.odin|../wire/codec --package codec --wire ../ --prefix plain_ --state Test_Ship --state Test_Unit --input Test_Move --input Test_Aim --no-shuffle"
	"codec/codec_gen_wide_test.odin|../wire/codec --package codec --wire ../ --prefix wide_ --state Test_Wide --state Test_Unit --seed 0x77de"
	"codec/codec_gen_edge_test.odin|../wire/codec --package codec --wire ../ --prefix edge_ --state Edge_Row --input Edge_Input --message Edge_Note --message Edge_Pair --message Edge_Far --message Edge_Heat --message Edge_Reach --message Edge_Trail --no-shuffle"
	"codec/codec_gen_msg_test.odin|../wire/codec --package codec --wire ../ --prefix msg_ --message Test_Purchase --message Test_Chat --message Test_Bulk --seed 0x6d73"
	"codec/codec_gen_msg_seed_test.odin|../wire/codec --package codec --wire ../ --prefix msgseed_ --message Test_Purchase --message Test_Chat --message Test_Bulk --seed 0x6d74"
	"codec/codec_gen_msg_one_test.odin|../wire/codec --package codec --wire ../ --prefix one_ --message Test_Purchase --seed 0x6d73"
	"codec/codec_gen_msg_plain_test.odin|../wire/codec --package codec --wire ../ --prefix plainmsg_ --message Test_Purchase --message Test_Chat --message Test_Wrap --no-shuffle"
	"replay/codec_gen_test.odin|../wire/replay --package replay --wire ../ --prefix rep_ --state Rep_Ship --state Rep_Mine --input Rep_Move --input Rep_Fire --seed 0x5e1a"
	"inspect/codec_gen_test.odin|../wire/inspect --package inspect --wire ../ --prefix cap_ --state Cap_Ship --state Cap_Mine --input Cap_Move --message Cap_Buy --message Cap_Say --seed 0xca9e"
)
for entry in "${codecs[@]}"; do
	file=${entry%%|*}
	eval "args=(${entry#*|})"
	out="$scratch/codec/${file//\//_}"
	"$scratch/codecgen" "${args[0]}" --out "$out" "${args[@]:1}" >/dev/null
	if ! diff -u "../wire/$file" "$out"; then echo "codec golden $file: FAIL rerun tools/codecgen"; exit 1; fi
done
# example's own netsync codec, from Net_Unit in src/netsync.odin.
"$scratch/codecgen" src --out "$scratch/codec/example_gen_codec.odin" --package example --prefix net_ --state Net_Unit --message Net_Buy --message Net_Say --seed 0x6e65 >/dev/null
if ! diff -u src/gen_codec.odin "$scratch/codec/example_gen_codec.odin"; then echo "codec golden src/gen_codec.odin: FAIL rerun tools/codecgen"; exit 1; fi
# and the predicted ship's, from Pred_Ship, Pred_Move and Pred_Note in src/netsync_predict.odin.
"$scratch/codecgen" src --out "$scratch/codec/example_gen_pred_codec.odin" --package example --prefix pship_ --state Pred_Ship --input Pred_Move --message Pred_Note --seed 0x7072 >/dev/null
if ! diff -u src/gen_pred_codec.odin "$scratch/codec/example_gen_pred_codec.odin"; then echo "codec golden src/gen_pred_codec.odin: FAIL rerun tools/codecgen"; exit 1; fi
# and the plain server's, from Unit and Crate in plain/src/main.odin.
"$scratch/codecgen" plain/src --out "$scratch/codec/example_gen_plain_codec.odin" --package plain --prefix plain_ --state Unit --state Crate --seed 0x706c >/dev/null
if ! diff -u plain/src/gen_codec.odin "$scratch/codec/example_gen_plain_codec.odin"; then echo "codec golden plain/src/gen_codec.odin: FAIL rerun tools/codecgen"; exit 1; fi
echo "codec golden: PASS"
# godot/Netsync in a program with no engine: a server and 160 clients over real sockets. Its stderr
# holds the warnings and errors it raises on purpose, without the repo's path and the line numbers.
odin build plain/src -out:"$scratch/plain" -o:speed -collection:wire=../wire
if ! "$scratch/plain" "$scratch" >"$scratch/plain.out" 2>"$scratch/plain.err"; then
	tail -20 "$scratch/plain.out" "$scratch/plain.err"
	echo "plain server: FAIL"
	exit 1
fi
sed -E "s|\($(realpath ..)/|(|; s/:[0-9]+\)\$/)/" "$scratch/plain.err" >"$scratch/plain.txt"
golden plain "$scratch/plain.txt"
# Types codecgen refuses: each case is the error it prints, then a package's source.
bad_msgs=(
	'contains itself|Bad :: struct { next: []Bad `wire:"max=4"` }'
	'nests 9 structs deep|Bad :: struct { a: B1 }
B1 :: struct { a: B2 }
B2 :: struct { a: B3 }
B3 :: struct { a: B4 }
B4 :: struct { a: B5 }
B5 :: struct { a: B6 }
B6 :: struct { a: B7 }
B7 :: struct { a: B8 }
B8 :: struct { x: u8 }'
	'needs max=N|Bad :: struct { s: string }'
	'needs max=N|Bad :: struct { s: []u8 }'
	'union variant time.Duration is from another package|U :: union { time.Duration, A }
A :: struct { x: u8 }
Bad :: struct { u: U }'
	'type bits.Writer is not supported|Bad :: struct { v: []bits.Writer `wire:"max=4"` }'
	'nil tag on a #no_nil union|U :: union #no_nil { A, B }
A :: struct { x: u8 }
B :: struct { y: u8 }
Bad :: struct { u: U `wire:"nil"` }'
	'use []T with max=N|Bad :: struct { v: [dynamic]u8 }'
	'has no fields|Bad :: struct {}'
	'given twice|Bad :: struct { x: u8 }|--message Bad'
	'quat=2: 3 to 23 bits|Bad :: struct { r: quaternion128 `wire:"quat=2"` }'
	'quat=24: 3 to 23 bits|Bad :: struct { r: quaternion128 `wire:"quat=24"` }'
	'needs zero on the grid|Bad :: struct { v: [2]f32 `wire:"min=-1,max=1,q=0.3,norm<=1"` }'
	'needs zero in the range|Bad :: struct { v: [2]f32 `wire:"min=1,max=3,q=0.5,norm<=2"` }'
	'max=256 does not fit a u8, 0 to 255|Bad :: struct { v: u8 `wire:"min=1,max=256"` }'
	'max=255 does not fit an i8, -128 to 127|Bad :: struct { v: i8 `wire:"min=0,max=255"` }'
	'min=-1 does not fit a u8, 0 to 255|Bad :: struct { v: u8 `wire:"min=-1,max=1"` }'
	'min=-129 does not fit an i8, -128 to 127|Bad :: struct { v: i8 `wire:"min=-129,max=0"` }'
	'max=65536 does not fit a u16, 0 to 65535|Bad :: struct { v: u16 `wire:"min=1,max=65536"` }'
	'max=32768 does not fit an i16, -32768 to 32767|Bad :: struct { v: i16 `wire:"min=0,max=32768"` }'
	'max=4294967296 does not fit a u32, 0 to 4294967295|Bad :: struct { v: u32 `wire:"min=1,max=4294967296"` }'
	'min=-2147483649 does not fit an i32, -2147483648 to 2147483647|Bad :: struct { v: i32 `wire:"min=-2147483649,max=0"` }'
	'min=-1 does not fit a u64|Bad :: struct { v: u64 `wire:"min=-1,max=1"` }'
	'max=9007199254740992 is past 2^53 - 1|Bad :: struct { v: u64 `wire:"min=9007199254740000,max=9007199254740993"` }'
	'min=-9007199254740992 is past 2^53 - 1|Bad :: struct { v: i64 `wire:"min=-9007199254740992,max=-9007199254740000"` }'
	'says wire, but is not one|Bad :: struct { v: u8 `wire: "min=0,max=5"` }'
	'says wire, but is not one|Bad :: struct { v: u8 `wire:min=0,max=5` }'
	'says wire, but is not one|Bad :: struct { v: u8 `Wire:"min=0,max=5"` }'
	'says wire, but is not one|Bad :: struct { v: u8 `json:"v",wire:"min=0,max=5"` }'
	'says wire, but is not one|Bad :: struct { v: u8 `wire:"min=0" wire:"max=5"` }'
	'unterminated wire tag|Bad :: struct { v: u8 `json:"v wire:"min=0,max=5"` }'
	'max=256 does not fit a u8, 0 to 255|Bad :: struct { v: u8 "wire:\"min=0,max=256\"" }'
	'max is in the wire tag twice|Bad :: struct { v: u8 `wire:"min=0,max=5,max=6"` }'
	'norm<= is for vectors with min, max and q|Bad :: struct { v: u8 `wire:"min=0,max=5,norm<=1"` }'
	'norm<= is for vectors with min, max and q|Bad :: struct { v: f32 `wire:"norm<=1"` }'
	'wrap needs min, max and q|Bad :: struct { v: f32 `wire:"wrap"` }'
	'an enum takes no range|E :: enum { A, B, C }
Bad :: struct { v: E `wire:"min=0,max=1"` }'
	'quat=N takes no other item|Bad :: struct { r: quaternion128 `wire:"quat=9,min=-1,max=1"` }'
	'quat=9.9: a whole number|Bad :: struct { r: quaternion128 `wire:"quat=9.9"` }'
	'is a #raw_union|Bad :: struct #raw_union { a: u8, b: u16 }'
	'E is declared more than once, in|#+build linux
package bad
E :: enum { A, B }
Bad :: struct { v: E }
--- the second file:
#+build windows
package bad
E :: enum { A, B, C }'
)
badpkg=$(mktemp -d "$scratch/badmsg.XXXXXX")
for entry in "${bad_msgs[@]}"; do
	want=${entry%%|*}
	rest=${entry#*|}
	extra=""
	if [[ $rest == *"|--message Bad" ]]; then rest=${rest%|--message Bad}; extra="--message Bad"; fi
	# A case of two files brings its own package lines.
	rm -f "$badpkg/more.odin"
	if [[ $rest == *$'\n--- the second file:\n'* ]]; then
		printf '%s\n' "${rest#*$'\n--- the second file:\n'}" >"$badpkg/more.odin"
		printf '%s\n' "${rest%%$'\n--- the second file:\n'*}" >"$badpkg/types.odin"
	else
		printf 'package bad\n\n%s\n' "$rest" >"$badpkg/types.odin"
	fi
	# shellcheck disable=SC2086
	if bad_out=$("$scratch/codecgen" "$badpkg" --out "$badpkg/gen.odin" --package bad --message Bad $extra 2>&1); then
		rm -rf "${badpkg:?}"; echo "codec refuses ($want): FAIL it generated"; exit 1
	fi
	if ! grep -qF "$want" <<<"$bad_out"; then rm -rf "${badpkg:?}"; printf '%s\n' "$bad_out" | head -5; echo "codec refuses ($want): FAIL wrong error"; exit 1; fi
done
rm -rf "${badpkg:?}"
echo "codec refuses: PASS"
# A codec whose struct changed does not build: a copy of the bench with a field added to Bench_Unit
# fails on the generated file's #assert. The copy sits in wire/ so its import of ".." still works.
bad=$(mktemp -d "$(cd ../wire && pwd)/stalebad.XXXXXX")
cp ../wire/bench/*.odin "$bad"
sed -i 's/^\talive: bool,$/\talive: bool,\n\textra: u8,/' "$bad/types.odin"
if ! grep -q 'extra: u8' "$bad/types.odin"; then rm -rf "$bad"; echo "codec stale: FAIL no field added"; exit 1; fi
if bad_out=$(odin check "$bad" 2>&1); then rm -rf "$bad"; echo "codec stale: FAIL it built"; exit 1; fi
rm -rf "$bad"
if ! grep -q "Bench_Unit changed: rerun tools/codecgen" <<<"$bad_out"; then printf '%s\n' "$bad_out" | head -5; echo "codec stale: FAIL wrong error"; exit 1; fi
echo "codec stale: PASS"
# godot/Netsync imports wire through the wire collection; the godot package itself builds without
# it, as the peer builds below show.
collections=(-collection:wire="$(realpath ../wire)" -collection:res="$(realpath project)")
odin build src -build-mode:shared -debug "${collections[@]}" -out:project/bin/libexample.linux.x86_64.so
# A preload of a file the project does not have fails the build, and so does a path that is not res://.
for entry in 'res://brisk_wlaker.tres|the project has no file at this path' 'brisk_walker.tres|the path must start with res://'; do
	bad=$(mktemp -d "$(cd .. && pwd)/tmp/preloadbad.XXXXXX")
	cat >"$bad/use.odin" <<ODIN
package preloadbad

import "../../godot"

use :: proc() -> godot.Resource {
	return godot.preload("${entry%%|*}", godot.Resource)
}
ODIN
	if bad_out=$(odin check "$bad" -no-entry-point "${collections[@]}" 2>&1); then rm -rf "$bad"; echo "preload bad: FAIL it built with ${entry%%|*}"; exit 1; fi
	rm -rf "$bad"
	if ! grep -qF "${entry#*|}" <<<"$bad_out"; then printf '%s\n' "$bad_out" | head -5; echo "preload bad: FAIL wrong error"; exit 1; fi
done
echo "preload bad: PASS"
# An RPC whose values do not fit its proc, in type or in number, fails the build.
for values in '"five"' '5, 6' ''; do
	bad=$(mktemp -d "$(cd .. && pwd)/tmp/rpcbad.XXXXXX")
	cat >"$bad/use.odin" <<ODIN
package rpcbad

import "../../godot"

Player :: struct {}

hit :: proc(self: ^Player, amount: i64) {}

use :: proc(self: ^Player) -> godot.Error { return godot.rpc(self, hit, $values) }
ODIN
	if bad_out=$(odin check "$bad" -no-entry-point 2>&1); then rm -rf "$bad"; echo "rpc bad: FAIL it built with ($values)"; exit 1; fi
	rm -rf "$bad"
	# With no values one overload is left, and the compiler names the proc's type instead.
	if ! grep -qE "that match with the given arguments|Cannot assign value 'hit'" <<<"$bad_out"; then printf '%s\n' "$bad_out" | head -5; echo "rpc bad: FAIL wrong error"; exit 1; fi
done
echo "rpc bad: PASS"
# A pointer to one of the engine's structures crosses only in an engine virtual, so a method that
# takes one fails the build, where a pointer to a registered class's struct is an object.
bad=$(mktemp -d "$(cd .. && pwd)/tmp/nativebad.XXXXXX")
cat >"$bad/use.odin" <<'ODIN'
package nativebad

import "../../godot"

Player :: struct {}

use :: proc(c: ^godot.Class(Player)) {
	godot.method(c, "draw", proc(self: ^Player, glyph: ^godot.Glyph) {}, {"glyph"})
}
ODIN
if bad_out=$(odin check "$bad" -no-entry-point 2>&1); then rm -rf "$bad"; echo "native bad: FAIL it built"; exit 1; fi
rm -rf "$bad"
if ! grep -q "only an engine virtual passes one" <<<"$bad_out"; then printf '%s\n' "$bad_out" | head -5; echo "native bad: FAIL wrong error"; exit 1; fi
echo "native bad: PASS"
# leaks NAME TEXT: fails when the engine's shutdown in TEXT reports objects, resources or RIDs
# left alive, which an Odin binding that drops a reference leaves behind.
leaks() {
	if grep -E 'leaked at exit|still in use at exit|in use exist at exit|were leaked' <<<"$2"; then echo "$1: FAIL leaks"; exit 1; fi
}
# unicode NAME TEXT: fails on the errors the engine's String parser printed in TEXT. It prints them
# with print_error, which adds no ERROR: prefix, so the other checks cannot see them.
unicode() {
	if grep -E '^Unicode parsing error' <<<"$2" | head -20 | grep .; then echo "$1: FAIL unicode errors"; exit 1; fi
}
# clean NAME TEXT: fails as leaks does, and on any error or warning the engine printed in TEXT.
clean() {
	leaks "$1" "$2"
	unicode "$1" "$2"
	if grep -E '^(ERROR|WARNING|SCRIPT ERROR|SHADER ERROR):' <<<"$2" | head -20 | grep .; then echo "$1: FAIL errors"; exit 1; fi
}
# render GODOT SCRIPT: runs a render test under the renderer $method, with its output in $run. One
# that exits with a status other than 0 stops the run, whatever it printed before. It runs with
# tools/nosbrk.c preloaded, which keeps the engine's bundled SDL from sharing the brk heap with
# glibc malloc: see that file for the engine bug.
render() {
	status=0
	run=$(LD_PRELOAD="$nosbrk${LD_PRELOAD:+:$LD_PRELOAD}" "$1" --path project --rendering-method "$method" -s "$2" 2>&1) || status=$?
	[ "$status" -eq 0 ] || no_verdict "$method ${2%.gd}" "died"
}
# no_verdict NAME [WHY]: stops the run on a test that printed no verdict, or that WHY says failed. A
# test that dies or is cut short says nothing of why in its verdict line, so this keeps all it
# printed and how it ended in tmp/, and shows its FAIL lines and the end of it.
no_verdict() {
	mkdir -p ../tmp
	local keep="../tmp/no-verdict-${1// /-}.log"
	{ echo "exit status $status"; printf '%s\n' "$run"; } >"$keep"
	grep '^FAIL' <<<"$run" | head -20 || true
	echo "$1: FAIL ${2:-no verdict}, exit status $status; all it printed is in tmp/${keep##*/}, ending:"
	tail -n 20 <<<"$run"
	exit 1
}
# errors NAME TEXT: compares where the errors and warnings in TEXT came from, each kind, function
# and file with how many came from it, with golden/errors-NAME-MAJOR.MINOR.txt for this engine. For
# runs whose checks raise errors on purpose: one more, or one from somewhere new, fails. Lines are
# left out, so that an engine edit above a check does not move it. The String parser's errors carry
# no source: each counts under its message with the byte and codepoint values left out, as
# UNICODE-REPLACED when the parser put U+FFFD in place of bad input, and as UNICODE-FAILED when it
# returned an error instead.
errors() {
	awk -v root="$(cd .. && pwd)/" '
		function flush() { if (kind != "") n[kind " (no source)"]++; kind = "" }
		/^Unicode parsing error/ {
			flush(); m = $0; tag = (m ~ /replaced with/) ? "UNICODE-REPLACED" : "UNICODE-FAILED"
			gsub(/ \([^)]*\)/, "", m); sub(/^Unicode parsing error[^:]*: /, "", m)
			gsub(/Missing( [0-9a-f]+)+ UTF/, "Missing UTF", m); sub(/^Byte [0-9a-f]+ is/, "Byte is", m)
			sub(/ after( [0-9a-f]+)+ *$/, " after", m); sub(/ +$/, "", m)
			n[tag " " m]++; next
		}
		/^(ERROR|WARNING|SCRIPT ERROR|SHADER ERROR):/ { flush(); kind = $0; sub(/:.*/, "", kind); next }
		kind != "" && /^ +at: / {
			src = $0; sub(/^ +at: /, "", src); sub(/:[0-9]+\)$/, ")", src)
			i = index(src, root); if (i) src = substr(src, 1, i - 1) substr(src, i + length(root))
			n[kind " " src]++; kind = ""
		}
		END { flush(); for (k in n) printf "%7d %s\n", n[k], k }
	' <<<"$2" | LC_ALL=C sort -k2 >"$scratch/errors-$1.txt"
	golden "errors-$1-$engine" "$scratch/errors-$1.txt"
}
if [ $# -gt 0 ]; then
	# Where an installed export template is, before the engine's data folder moves.
	templates=${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates
	# user:// is a folder of this run, so no file stays behind and two runs share none.
	export XDG_DATA_HOME="$scratch/data"
	mkdir -p "$XDG_DATA_HOME"
	# From here on "$1" is a script that runs the engine and stops it after ten minutes, with a line
	# that says so. No run takes a tenth of that. In the foreground, so that Ctrl-C reaches it.
	godot=$(realpath "$(command -v "$1")")
	limit=(timeout --foreground --verbose --kill-after=10 600)
	printf '#!/usr/bin/env bash\nexec %s %q "$@"\n' "${limit[*]}" "$godot" >"$scratch/godot"
	chmod +x "$scratch/godot"
	set -- "$scratch/godot"
	version=$("$1" --version)
	engine=$(cut -d. -f1,2 <<<"$version")
	nosbrk="$scratch/libnosbrk.so"
	cc -O2 -shared -fPIC -Wall -Werror -o "$nosbrk" ../tools/nosbrk.c
	# The report of a game the editor ran. The next editor to open the project shows it as an error, so
	# one left by an earlier run of this script that stopped halfway goes before any engine starts.
	report=project/.godot/odin_crash.libexample.linux.x86_64.so.log
	rm -f project/.godot/odin_crash.*
	status=0
	out=$(../tools/import_project.sh "$1" project 2>&1) || status=$?
	if [ "$status" -ne 0 ]; then printf '%s\n' "$out" >&2; echo "import: FAIL exit $status"; exit 1; fi
	clean import "$out"
	# godot.main_loop's shutdown proc prints its verdict as the engine quits.
	# Printed through this shell's own stderr, which shares its offset with stdout when both go to
	# one file: tee /dev/stderr would reopen the file at its start and write over the lines before.
	# A run that dies still prints what it wrote, and says how it ended, before the script stops.
	status=0
	out=$("$1" --headless --path project -s test.gd 2>&1) || status=$?
	printf '%s\n' "$out" >&2
	if [ "$status" -ne 0 ]; then echo "test.gd: FAIL exit $status"; exit 1; fi
	if ! grep -q '^main loop: PASS' <<<"$out"; then echo "main loop: FAIL"; exit 1; fi
	leaks "main loop" "$out"
	errors main "$out"
	# A thread that called the library and ended leaves nothing behind.
	status=0
	run=$("$1" --headless --path project -s thread_end_test.gd 2>&1) || status=$?
	clean "thread end" "$run"
	grep '^thread end:' <<<"$run" || no_verdict "thread end"
	grep -qx 'thread end: PASS' <<<"$run" || exit 1
	# A worker task that starts a coroutine, which only the main thread may do, stops the process with
	# the library's own message, logged as an engine error, so the editor's Output shows it.
	guard=$("$1" --headless --path project -s task_guard_test.gd 2>&1 || true)
	errors guard "$guard"
	if ! grep -q '^ERROR: odin: a coroutine started off the main thread' <<<"$guard"; then echo "task guard: FAIL"; exit 1; fi
	echo "task guard: PASS"
	# The trap that stops it reaches the fatal-signal report, which prints the task's Odin frame with
	# its file and line, then hands the signal to the engine's handler.
	if ! grep -q '^0x[0-9a-f]*: example::start_from_task at .*/extras.odin:[0-9]' <<<"$guard"; then echo "crash report: FAIL"; exit 1; fi
	if ! grep -q 'handle_crash: Program crashed with signal 4' <<<"$guard"; then echo "crash report: FAIL no engine report"; exit 1; fi
	echo "crash report: PASS"
	# A failed bounds check in a proc with a context goes through the library's assertion proc, which
	# logs its index, range, file and line as an engine error before the trap. A game no editor runs
	# keeps the report in user:// and names the file.
	bounds=$("$1" --headless --path project -s bounds_test.gd 2>&1 || true)
	leaks bounds "$bounds"
	errors bounds "$bounds"
	if ! grep -q '^ERROR: Bounds check failed: 7 is out of range 0..<3' <<<"$bounds" ||
		! grep -q '^ *at: .*/extras.odin:[0-9]' <<<"$bounds" ||
		! grep -q '^0x[0-9a-f]*: example::bag_misuse_bounds at .*/extras.odin:[0-9]' <<<"$bounds"; then
		echo "bounds report: FAIL"; exit 1
	fi
	kept=$(sed -n 's/^odin: this report is also in //p' <<<"$bounds")
	if [ -z "$kept" ] || ! grep -q '^0x[0-9a-f]*: example::bag_misuse_bounds at' "$kept"; then echo "bounds report file: FAIL"; exit 1; fi
	rm -f "$kept"
	echo "bounds report: PASS"
	# In a "contextless" proc the check prints its index to stderr only, and its report says what
	# stopped it.
	bounds=$("$1" --headless --path project -s bounds_test.gd -- contextless 2>&1 || true)
	clean "contextless bounds" "$bounds"
	if ! grep -q 'extras.odin([0-9]*:[0-9]*) Index 7 is out of range 0..<3' <<<"$bounds" ||
		! grep -q '^odin: a failed bounds check' <<<"$bounds" ||
		! grep -q '^0x[0-9a-f]*: example::element_contextless at .*/extras.odin:[0-9]' <<<"$bounds"; then
		echo "contextless bounds report: FAIL"; exit 1
	fi
	kept=$(sed -n 's/^odin: this report is also in //p' <<<"$bounds")
	[ -n "$kept" ] && rm -f "$kept"
	echo "contextless bounds report: PASS"
	# Save and load: every refusal the check counts logs one engine error, from the call it refused.
	saveload=$("$1" --headless --path project -s saveload_test.gd 2>&1) || { printf '%s\n' "$saveload"; echo "saveload: FAIL exit"; exit 1; }
	leaks saveload "$saveload"
	errors saveload "$saveload"
	grep '^saveload:' <<<"$saveload"
	grep -q '^saveload: PASS' <<<"$saveload" || exit 1
	# What a caller can pass: every refusal the check counts logs one engine error, from the call.
	args=$("$1" --headless --path project -s args_test.gd 2>&1) || { printf '%s\n' "$args"; echo "args: FAIL exit"; exit 1; }
	leaks args "$args"
	errors args "$args"
	grep '^args:' <<<"$args"
	grep -q '^args: PASS' <<<"$args" || exit 1
	# What a field's tags register, against GDScript's exports, and a scene saved with such fields.
	tags=$("$1" --headless --path project -s tags_test.gd 2>&1) || { printf '%s\n' "$tags"; echo "tags: FAIL exit"; exit 1; }
	grep '^tags:' <<<"$tags"
	clean tags "$tags"
	grep -q '^tags: PASS' <<<"$tags" || exit 1
	# A loop body that changes what variant_next walks sees what GDScript's own `for` sees. Two engine
	# errors: a walk that cannot be stepped, and one that cannot be read.
	walk=$("$1" --headless --path project -s walk_test.gd 2>&1) || { printf '%s\n' "$walk"; echo "walk: FAIL exit"; exit 1; }
	leaks walk "$walk"
	errors walk "$walk"
	grep '^walk:' <<<"$walk"
	grep -q '^walk: PASS' <<<"$walk" || exit 1
	# Every constant and default argument of the bindings against the engine's own, and a call that
	# leaves an argument out for each kind of default.
	api=$("$1" --headless --path project -s api_test.gd 2>&1) || { printf '%s\n' "$api"; echo "api: FAIL exit"; exit 1; }
	grep '^api:' <<<"$api"
	clean api "$api"
	grep -q '^api: PASS' <<<"$api" || exit 1
	# Netsync over wire: the Ring link with loss, duplication and reordering, the fuzz, and UDP over
	# 127.0.0.1 encrypted and plaintext. No engine errors.
	netsync=$("$1" --headless --path project -s netsync_test.gd 2>&1) || { printf '%s\n' "$netsync"; echo "netsync: FAIL exit"; exit 1; }
	leaks netsync "$netsync"
	errors netsync "$netsync"
	grep '^netsync:' <<<"$netsync"
	grep -q '^netsync: PASS' <<<"$netsync" || exit 1
	# It left a recording of its server: the report program reads it, and names the kinds and fields.
	odin build ../wire/netreport -out:"$scratch/netreport" -vet
	bandwidth=$("$scratch/netreport" project/bin/netsync_server.wirecap) || { printf '%s\n' "$bandwidth"; echo "netreport: FAIL exit"; exit 1; }
	for want in Net_Unit pos Net_Buy delta; do
		grep -qw "$want" <<<"$bandwidth" || { printf '%s\n' "$bandwidth"; echo "netreport: FAIL no $want"; exit 1; }
	done
	rm project/bin/netsync_server.wirecap
	echo "netreport: PASS"
	# An Odin class whose parent is an extension class is refused: one engine error names both, for a
	# parent of this library and one of example/peer, built here and loaded by the test. A parent
	# not registered yet the engine refuses. The engine never learns the classes; nothing leaks.
	mkdir -p peer/bin
	# The peer is built twice, so three Odin libraries share the process: none takes static TLS. The
	# crash rows below load both again.
	odin build peer/src -build-mode:shared -debug -out:peer/bin/libpeer.linux.x86_64.so
	odin build peer/src -build-mode:shared -debug -define:PEER=2 -out:peer/bin/libpeer2.linux.x86_64.so
	for lib in project/bin/libexample.linux.x86_64.so peer/bin/libpeer.linux.x86_64.so peer/bin/libpeer2.linux.x86_64.so; do
		if readelf -rW "$lib" | grep -q R_X86_64_TPOFF; then echo "static TLS: FAIL $lib has initial-exec relocations"; exit 1; fi
	done
	parent=$("$1" --headless --path project -s parent_test.gd 2>&1) || { printf '%s\n' "$parent"; echo "odin parent: FAIL exit"; exit 1; }
	leaks "odin parent" "$parent"
	errors parent "$parent"
	grep -q '^ERROR: godot_odin: class OdinChild refused: its parent Bag is an Odin class of this library, and an Odin class cannot extend another extension class' <<<"$parent" || { echo "odin parent: FAIL message"; exit 1; }
	grep -q '^ERROR: godot_odin: class OdinPeerChild refused: its parent PeerParent is an extension class of another library, and' <<<"$parent" || { echo "odin parent: FAIL peer message"; exit 1; }
	grep -q "^ERROR: Attempt to register an extension class 'OdinOrphan' using non-existing parent class 'OdinLater'" <<<"$parent" || { echo "odin parent: FAIL orphan message"; exit 1; }
	grep -q '^ERROR: godot_odin: class OdinSecond refused: its struct Odin_Child is already the class OdinFirst, and' <<<"$parent" || { echo "odin parent: FAIL same struct message"; exit 1; }
	grep '^parent:' <<<"$parent"
	grep -q '^parent: PASS' <<<"$parent" || exit 1
	# Field tags that do not fit the field stop registration, each with a message that names the field.
	# One process a case, four at once, and no core kept. `fits` has a range on every type that takes
	# one, and registers.
	mkdir -p refused/bin
	odin build refused/src -build-mode:shared -debug -out:refused/bin/librefused.linux.x86_64.so
	unfit='field f: a range does not fit a value of type'
	names='field f: a range on an enum or a bit_set, whose hint is its names'
	no_elements='field f: a range or hint tag beside a dict tag; only an Array'"'"'s elements take one'
	one='field f: a range tag beside a hint tag; a property has one hint'
	no_array='field f: an array tag on a field that is not an Array'
	no_dict='field f: a dict tag on a field that is not a Dictionary'
	unknown='field f: its tag names Later, which is no registered class\. Call godot\.class for every class before godot\.fields for any; a script'"'"'s class_name does not count'
	no_instance='this \^Later is no instance the engine knows; make one with make_instance'
	declare -A refused=(
		[range_string]="$unfit STRING" [range_color]="$unfit COLOR" [range_bool]="$unfit BOOL"
		[range_packed]="$unfit STRING" [range_plain_array]="$unfit ARRAY" [range_object]="$unfit OBJECT"
		[range_enum]="$names" [range_flags]="$names" [range_array]="$unfit STRING" [range_dict]="$no_elements"
		[range_hint]="$one" [custom_range]="$one" [hint_dict]="$no_elements"
		[hint_array]='field f: hint dir does not fit a value of type INT'
		[button_array]='field f: a tool button is a field of its own, not an element'
		[custom_unknown]='field f: no property hint LINK'
		[usage_unknown]='field f: no property usage STORAGE'
		[usage_storage]='field f: a usage tag beside a godot tag that sets the usage'
		[group_comma]='group "Salt, pepper": what follows the last comma is the fields'"'"' prefix, a part of their names; end a name that has a comma with one more'
		[array_packed]="$no_array" [array_object]="$no_array"
		[array_dict]="$no_dict" [dict_packed]="$no_dict" [dict_object]="$no_dict"
		[weak_counted]='field f: a Weak of a RefCounted class, which nothing would keep alive; use a plain Curve field, or tag it godot:"-"'
		[class_unknown]="$unknown" [array_unknown]="$unknown" [array_late]="$unknown"
		[dict_key_unknown]="$unknown" [dict_value_unknown]="$unknown"
		[override_class]='class Refused cannot override Node\._process: it does not extend Node'
		[override_twice]='class Refused overrides Node\._process twice'
		[variant_new]="$no_instance" [variant_unregistered]="$no_instance"
	)
	for case in "${!refused[@]}" fits singletons allocator; do
		while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n || true; done
		(ulimit -c 0; REFUSED=$case "$1" --headless --path project -s refused_test.gd >"$scratch/refused-$case.txt" 2>&1 || echo "exit status $?" >>"$scratch/refused-$case.txt") 2>/dev/null &
	done
	wait
	for case in "${!refused[@]}"; do
		run=$(<"$scratch/refused-$case.txt")
		if grep -q '^refused:' <<<"$run" || ! grep -qE "^ERROR: (panic|runtime assertion): godot_odin: ${refused[$case]}\$" <<<"$run"; then
			printf '%s\n' "$run"; echo "refused tags: FAIL $case"; exit 1
		fi
	done
	for case in fits allocator; do
		run=$(<"$scratch/refused-$case.txt")
		clean "refused $case" "$run"
		grep -qx "refused: PASS $case" <<<"$run" && ! grep -q '^exit status' <<<"$run" || { printf '%s\n' "$run"; echo "refused $case: FAIL"; exit 1; }
	done
	# A singleton name the engine refuses stays with whoever has it when the library goes: two errors,
	# both from the registering.
	run=$(<"$scratch/refused-singletons.txt")
	if ! grep -qx 'refused: PASS singletons' <<<"$run" || grep -q '^exit status' <<<"$run" || [ "$(grep -cE '^(SCRIPT |USER )?(ERROR|WARNING)' <<<"$run")" -ne 2 ] ||
		! grep -q "^ERROR: Singleton already registered: 'ExampleTally'" <<<"$run" || ! grep -q "^ERROR: Singleton name is not a valid identifier: 'no name'" <<<"$run"; then
		printf '%s\n' "$run"; echo "refused singletons: FAIL"; exit 1
	fi
	echo "refused tags: PASS ${#refused[@]} cases"
	# A game that holds this repo, as a git submodule say, imports without an error: the .gdignore at
	# the root keeps the engine from opening the test extensions, which a checkout has no library for.
	mkdir -p "$scratch/holder/repo"
	echo 'config_version=5' >"$scratch/holder/project.godot"
	(cd .. && find . -path ./tmp -prune -o -type f \( -name .gdignore -o -name '*.gdextension' -o -name project.godot \) \
		-exec cp --parents -t "$scratch/holder/repo" {} +)
	run=$(../tools/import_project.sh "$1" "$scratch/holder" 2>&1) || { printf '%s\n' "$run"; echo "repo in a game: FAIL exit"; exit 1; }
	clean "repo in a game" "$run"
	echo "repo in a game: PASS"
	# Real-time audio: a tone mixes and a gain effect processes off main on the Dummy driver, a ring
	# carries a worker's sequence in order, and what the mix may not do is refused and counted. The
	# report then logs one engine error per count that grew.
	audio=$("$1" --headless --audio-driver Dummy --path project -s audio_test.gd 2>&1) || { printf '%s\n' "$audio"; echo "audio: FAIL exit"; exit 1; }
	leaks audio "$audio"
	errors audio "$audio"
	grep '^audio:' <<<"$audio"
	grep -q '^audio: PASS' <<<"$audio" || exit 1
	# A panic, a write through a null pointer and a stack overflow in an Odin method each reach the
	# fatal-signal report, with the method's file and line. The panic is logged as an engine error
	# first. The overflow's report runs on the handler's own stack and folds the recursion into one
	# line; the engine's handler, which has no stack of its own, prints nothing after it.
	crash=$("$1" --headless --path project -s crash_test.gd -- panic 2>&1 || true)
	errors panic "$crash"
	if ! grep -q '^ERROR: panic: crash_test panic' <<<"$crash" ||
		! grep -q '^ *at: bag_misuse_panic (.*/extras.odin:[0-9]' <<<"$crash" ||
		! grep -q '^0x[0-9a-f]*: example::bag_misuse_panic at .*/extras.odin:[0-9]' <<<"$crash" ||
		! grep -q 'handle_crash: Program crashed with signal 4' <<<"$crash"; then
		echo "panic report: FAIL"; exit 1
	fi
	echo "panic report: PASS"
	# The same panic inside a real-time `_mix` on the audio thread: the scope refuses log lines, but
	# the panic is logged before the process stops. The engine's crash handler then notifies the root
	# from the audio thread, which logs one engine error of its own.
	crash=$("$1" --headless --audio-driver Dummy --path project -s crash_test.gd -- mix_panic 2>&1 || true)
	errors mix_panic "$crash"
	if ! grep -q '^ERROR: panic: deliberate panic inside a mix' <<<"$crash" ||
		! grep -q '^ *at: tone_mix (.*/audio.odin:[0-9]' <<<"$crash" ||
		! grep -q '^0x[0-9a-f]*: example::tone_mix at .*/audio.odin:[0-9]' <<<"$crash" ||
		! grep -q 'handle_crash: Program crashed with signal 4' <<<"$crash"; then
		echo "mix panic report: FAIL"; exit 1
	fi
	kept=$(sed -n 's/^odin: this report is also in //p' <<<"$crash")
	[ -n "$kept" ] && rm -f "$kept"
	echo "mix panic report: PASS"
	crash=$("$1" --headless --path project -s crash_test.gd -- null 2>&1 || true)
	clean "null crash" "$crash"
	if ! grep -q '^odin: fatal signal SIGSEGV,' <<<"$crash" ||
		! grep -q '^0x[0-9a-f]*: example::bag_misuse_null at .*/extras.odin:[0-9]' <<<"$crash" ||
		! grep -q 'handle_crash: Program crashed with signal 11' <<<"$crash"; then
		echo "null report: FAIL"; exit 1
	fi
	echo "null report: PASS"
	crash=$("$1" --headless --path project -s crash_test.gd -- overflow 2>&1 || true)
	clean "overflow crash" "$crash"
	if ! grep -q '^odin: fatal signal SIGSEGV,' <<<"$crash" ||
		! grep -q '^0x[0-9a-f]*: example::\[extras.odin\]::overflow_frame at .*/extras.odin:[0-9]' <<<"$crash" ||
		! grep -q '^odin: the frame above repeats [0-9]* more times$' <<<"$crash" ||
		[ "$(grep -c 'overflow_frame at' <<<"$crash")" -gt 2 ]; then
		echo "overflow report: FAIL"; exit 1
	fi
	kept=$(sed -n 's/^odin: this report is also in //p' <<<"$crash")
	[ -n "$kept" ] && rm -f "$kept"
	echo "overflow report: PASS"
	# The same on a coroutine's stack, which faults on the guard page below it.
	crash=$("$1" --headless --path project -s crash_test.gd -- co_overflow 2>&1 || true)
	clean "coroutine overflow crash" "$crash"
	if ! grep -q '^odin: fatal signal SIGSEGV,' <<<"$crash" ||
		! grep -q '^0x[0-9a-f]*: example::\[extras.odin\]::overflow_frame at .*/extras.odin:[0-9]' <<<"$crash" ||
		! grep -q "^odin: a coroutine's stack is full" <<<"$crash" ||
		! grep -q '^odin: the frame above repeats [0-9]* more times$' <<<"$crash"; then
		echo "coroutine overflow report: FAIL"; exit 1
	fi
	kept=$(sed -n 's/^odin: this report is also in //p' <<<"$crash")
	[ -n "$kept" ] && rm -f "$kept"
	echo "coroutine overflow report: PASS"
	# The same where thousands of the engine's frames lie over the coroutine's own, and where each
	# frame of the recursion leaves most of itself untouched, which a narrow guard would miss.
	while read -r mode at; do
		crash=$("$1" --headless --path project -s crash_test.gd -- "$mode" 2>&1 || true)
		clean "$mode crash" "$crash"
		if ! grep -q "^odin: a coroutine's stack is full" <<<"$crash" ||
			! grep -q "^0x[0-9a-f]*: $at" <<<"$crash"; then
			printf '%s\n' "$crash" | tail -30; echo "$mode report: FAIL"; exit 1
		fi
		kept=$(sed -n 's/^odin: this report is also in //p' <<<"$crash")
		[ -n "$kept" ] && rm -f "$kept"
		echo "$mode report: PASS"
	done <<<'co_script example::co_call
co_stride example::\[extras.odin\]::stride_frame at .*/extras.odin:[0-9]'
	# The same on a pool thread and on a script's Thread. Each gets its alternate signal stack at its
	# first call into the library.
	for mode in pool_overflow thread_overflow; do
		crash=$(timeout 60 "$1" --headless --path project -s crash_test.gd -- "$mode" 2>&1 || true)
		clean "$mode crash" "$crash"
		if [ "$(grep -c '^odin: fatal signal SIGSEGV,' <<<"$crash")" -ne 1 ] ||
			! grep -q '^0x[0-9a-f]*: example::\[extras.odin\]::overflow_frame at .*/extras.odin:[0-9]' <<<"$crash" ||
			! grep -q '^odin: the frame above repeats [0-9]* more times$' <<<"$crash"; then
			printf '%s\n' "$crash" | tail -30; echo "$mode report: FAIL"; exit 1
		fi
		kept=$(sed -n 's/^odin: this report is also in //p' <<<"$crash")
		[ -n "$kept" ] && rm -f "$kept"
		echo "$mode report: PASS"
	done
	# The engine's own handler hides two failures an exported game has, which runs without one, so these
	# leave it out. Every call of a worker group writes through a null pointer, on many threads at once:
	# the first one's report is whole, and there is no second. That is a race, so it runs three times. A
	# write past a heap block ends in glibc's abort. A heap broken on a pool thread faults inside malloc,
	# with the heap's lock held. A group on no threads stops at an assert, which is also an engine error,
	# where the engine would wait for good.
	for row in "group 139 SIGSEGV null" "group 139 SIGSEGV null" "group 139 SIGSEGV null" "overrun 134 SIGABRT overrun" "heap 139 SIGSEGV heap" "tasks 132 SIGILL tasks"; do
		read -r mode code signal proc <<<"$row"
		status=0
		crash=$(timeout 60 "$1" --disable-crash-handler --headless --path project -s crash_test.gd -- "$mode" 2>&1) || status=$?
		if [ "$mode" = tasks ]; then errors tasks "$crash"; else clean "$mode crash" "$crash"; fi
		if [ "$status" -ne "$code" ] ||
			[ "$(grep -c '^odin: fatal signal' <<<"$crash")" -ne 1 ] ||
			! grep -q "^odin: fatal signal $signal," <<<"$crash" ||
			! grep -q "^0x[0-9a-f]*: example::bag_misuse_$proc at .*/extras.odin:[0-9]" <<<"$crash"; then
			printf '%s\n' "$crash" | tail -30; echo "$mode report: FAIL exit $status"; exit 1
		fi
		kept=$(sed -n 's/^odin: this report is also in //p' <<<"$crash")
		[ -n "$kept" ] && rm -f "$kept"
		echo "$mode report: PASS"
	done
	# Three Odin libraries in the process, one of which unloads before another stops it. The handler
	# of the one that stops still reports, once, and the engine's still runs last: none jumps into code
	# that is gone. Under a handler of another kind the library stays loaded and refuses
	# to load again.
	for row in "under peer::peer_misuse_null peer2" "both example::bag_misuse_null example" "reload peer::peer_misuse_null peer" "foreign peer::peer_misuse_null peer"; do
		read -r mode proc lib <<<"$row"
		crash=$(timeout 60 "$1" --headless --path project -s crash_test.gd -- "peer_$mode" 2>&1 || true)
		if [ "$mode" = foreign ]; then errors peer_foreign "$crash"; else clean "peer_$mode crash" "$crash"; fi
		if [ "$(grep -c '^odin: fatal signal' <<<"$crash")" -ne 1 ] ||
			! grep -q "^odin: fatal signal SIGSEGV,.*/lib$lib.linux" <<<"$crash" ||
			! grep -q "^0x[0-9a-f]*: $proc at .*\.odin:[0-9]" <<<"$crash" ||
			! grep -q 'handle_crash: Program crashed with signal 11' <<<"$crash" ||
			grep -q '^crash.*FAIL' <<<"$crash"; then
			printf '%s\n' "$crash" | tail -30; echo "peer_$mode report: FAIL"; exit 1
		fi
		kept=$(sed -n 's/^odin: this report is also in //p' <<<"$crash")
		[ -n "$kept" ] && rm -f "$kept"
		echo "peer_$mode report: PASS"
	done
	# A .NET build, told by the class CSharpScript, which peer stands in for. The editor's process has
	# no report: peer2 reloads under a handler of another kind, shows the report a game left, and its
	# fault reaches the engine's handler alone. A game's fault still reports.
	run=$(PEER_CSHARP=1 timeout 60 "$1" --headless --editor --path project -s csharp_editor_test.gd 2>&1 || true)
	errors csharp_editor "$run"
	if ! grep -qx 'csharp: fault' <<<"$run" || grep -q '^csharp: FAIL\|^odin: fatal signal' <<<"$run" ||
		! grep -q '^ERROR: a game this editor ran stopped on a fatal signal.*csharp_editor_test report' <<<"$run" ||
		! grep -q 'handle_crash: Program crashed with signal 11' <<<"$run"; then
		printf '%s\n' "$run" | tail -30; echo "csharp editor: FAIL"; exit 1
	fi
	echo "csharp editor: PASS"
	run=$(PEER_CSHARP=1 timeout 60 "$1" --headless --path project -s csharp_editor_test.gd 2>&1 || true)
	clean "csharp game" "$run"
	if grep -q '^csharp: FAIL' <<<"$run" || [ "$(grep -c '^odin: fatal signal SIGSEGV,.*/libpeer2.linux' <<<"$run")" -ne 1 ]; then
		printf '%s\n' "$run" | tail -30; echo "csharp game: FAIL"; exit 1
	fi
	kept=$(sed -n 's/^odin: this report is also in //p' <<<"$run")
	[ -n "$kept" ] && rm -f "$kept"
	echo "csharp game: PASS"
	# peer loads beside threads that allocate without a pause: the layout checks count only their own.
	status=0
	run=$(timeout 60 "$1" --headless --path project -s busy_load_test.gd 2>&1) || status=$?
	[ "$status" -eq 0 ] || no_verdict "busy load" "died"
	clean "busy load" "$run"
	if ! grep -qx 'busy load: PASS' <<<"$run"; then
		printf '%s\n' "$run" | tail -30; echo "busy load: FAIL"; exit 1
	fi
	echo "busy load: PASS"
	# The same broken heap with the engine's handler in place, which waits for the heap's lock for good.
	# The report's SIGALRM ends the process after two minutes, so this runs beside the steps below, and
	# the end of this script looks at it. The library that breaks it is peer, so the alarm its handler
	# sets must outlast the handler of this one, which runs next.
	timeout 240 "$1" --headless --path project -s crash_test.gd -- peer_heap >"$scratch/hang.txt" 2>&1 &
	hang_pid=$!
	for _ in {1..200}; do
		if grep -q '^odin: this report is also in .*\.log$' "$scratch/hang.txt"; then break; fi
		sleep 0.1
	done
	kept=$(sed -n 's/^odin: this report is also in //p' "$scratch/hang.txt")
	[ -n "$kept" ] && rm -f "$kept"
	# A game the editor runs, under its debugger, also writes the report to a file, which the editor
	# run below shows in its Output. A listener that drops what it reads stands in for the debugger.
	coproc listener { python3 -c '
import socket
s = socket.socket()
s.settimeout(120)
s.bind(("127.0.0.1", 0))
s.listen(1)
print(s.getsockname()[1], flush=True)
c, _ = s.accept()
while c.recv(65536): pass
'; }
	listener_pid=$listener_PID
	read -r port <&"${listener[0]}"
	guard=$("$1" --headless --path project --remote-debug "tcp://127.0.0.1:$port" -s task_guard_test.gd 2>&1 || true)
	wait "$listener_pid" || true
	errors guard "$guard"
	if ! grep -q '^0x[0-9a-f]*: example::start_from_task at .*/extras.odin:[0-9]' "$report"; then echo "crash report file: FAIL"; exit 1; fi
	echo "crash report file: PASS"
	# tools/godot_pretty.py reads the engine's storage directly, so an engine whose layout moved
	# shows here first: gdb prints the values pretty_test.gd hands the Bag methods.
	if command -v gdb >/dev/null; then
		run=$(PRETTY_OUT="$scratch/pretty.txt" "${limit[@]}" gdb -q -batch -nx -x pretty_gdb.py --args "$godot" --headless --path project -s pretty_test.gd 2>&1) || { echo "pretty golden: FAIL run"; exit 1; }
		# gdb's own lines (source listings, thread notes) never start with an engine error prefix.
		clean pretty "$run"
		golden pretty "$scratch/pretty.txt"
	else
		echo "pretty golden: SKIP no gdb"
	fi
	# The MultiMesh batch against the engine's per-instance setters, the canvas items against where
	# they drew, a bare server skeleton's bones, bare 3D and canvas lights of each kind against what
	# they lit, and bare canvas occluders against the shadows they cast, need a real renderer, so a
	# window. Run this script under tools/hidden_display.sh to keep those windows off the desktop.
	if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
		for method in forward_plus mobile gl_compatibility; do
			render "$1" multimesh_render_test.gd
			clean "$method multimesh render" "$run"
			verdict=$(grep '^multimesh render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method multimesh render"
			echo "$method $verdict"
			grep -qx 'multimesh render: PASS' <<<"$verdict" || exit 1
			render "$1" multimesh_interp_test.gd
			clean "$method multimesh interpolation" "$run"
			verdict=$(grep '^multimesh interpolation:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method multimesh interpolation"
			echo "$method $verdict"
			grep -qx 'multimesh interpolation: PASS' <<<"$verdict" || exit 1
			render "$1" canvas_render_test.gd
			clean "$method canvas render" "$run"
			verdict=$(grep '^canvas render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method canvas render"
			echo "$method $verdict"
			grep -qx 'canvas render: PASS' <<<"$verdict" || exit 1
			render "$1" skeleton_render_test.gd
			clean "$method skeleton render" "$run"
			verdict=$(grep '^skeleton render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method skeleton render"
			echo "$method $verdict"
			grep -qx 'skeleton render: PASS' <<<"$verdict" || exit 1
			# The compute round trip leaks one buffer on purpose, which unload reports: the errors
			# golden holds that report. Compatibility has no RenderingDevice, so no leak and no errors.
			render "$1" compute_render_test.gd
			verdict=$(grep '^compute render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method compute render"
			echo "$method $verdict"
			if [ "$method" = gl_compatibility ]; then
				clean "$method compute render" "$run"
				grep -qx 'compute render: SKIP no RenderingDevice (gl_compatibility)' <<<"$verdict" || exit 1
			else
				leaks "$method compute render" "$run"
				unicode "$method compute render" "$run"
				errors compute "$run"
				grep '^compute data alignment:' <<<"$run" | sed "s/^/$method /"
				grep -qx 'compute render: PASS' <<<"$verdict" || exit 1
			fi
			render "$1" light_render_test.gd
			clean "$method light render" "$run"
			verdict=$(grep '^light render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method light render"
			echo "$method $verdict"
			grep -qx 'light render: PASS' <<<"$verdict" || exit 1
			render "$1" canvas_light_render_test.gd
			clean "$method canvas light render" "$run"
			verdict=$(grep '^canvas light render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method canvas light render"
			echo "$method $verdict"
			grep -qx 'canvas light render: PASS' <<<"$verdict" || exit 1
			render "$1" canvas_occluder_render_test.gd
			clean "$method canvas occluder render" "$run"
			verdict=$(grep '^canvas occluder render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method canvas occluder render"
			echo "$method $verdict"
			grep -qx 'canvas occluder render: PASS' <<<"$verdict" || exit 1
			render "$1" light_kinds_render_test.gd
			clean "$method light kinds render" "$run"
			verdict=$(grep '^light kinds render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method light kinds render"
			echo "$method $verdict"
			grep -qx 'light kinds render: PASS' <<<"$verdict" || exit 1
			render "$1" area_light_render_test.gd
			clean "$method area light render" "$run"
			verdict=$(grep '^area light render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method area light render"
			echo "$method $verdict"
			grep -qx 'area light render: PASS' <<<"$verdict" || exit 1
			render "$1" light_looks_render_test.gd
			clean "$method light looks render" "$run"
			verdict=$(grep '^light looks render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method light looks render"
			echo "$method $verdict"
			grep -qx 'light looks render: PASS' <<<"$verdict" || exit 1
			render "$1" light_shadows_render_test.gd
			clean "$method light shadows render" "$run"
			verdict=$(grep '^light shadows render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method light shadows render"
			echo "$method $verdict"
			grep -qx 'light shadows render: PASS' <<<"$verdict" || exit 1
			render "$1" light_gi_render_test.gd
			clean "$method light gi render" "$run"
			verdict=$(grep '^light gi render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method light gi render"
			echo "$method $verdict"
			grep -qx 'light gi render: PASS\|light gi render: SKIP no sdfgi' <<<"$verdict" || exit 1
			render "$1" lightmap_render_test.gd
			clean "$method lightmap render" "$run"
			verdict=$(grep '^lightmap render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method lightmap render"
			echo "$method $verdict"
			grep -qx 'lightmap render: PASS' <<<"$verdict" || exit 1
			render "$1" lightmap_probe_render_test.gd
			clean "$method lightmap probe render" "$run"
			verdict=$(grep '^lightmap probe render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method lightmap probe render"
			echo "$method $verdict"
			grep -qx 'lightmap probe render: PASS' <<<"$verdict" || exit 1
			render "$1" visibility_notifier_render_test.gd
			clean "$method visibility notifier render" "$run"
			verdict=$(grep '^visibility notifier render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method visibility notifier render"
			echo "$method $verdict"
			grep -qx 'visibility notifier render: PASS' <<<"$verdict" || exit 1
			render "$1" canvas_notifier_render_test.gd
			clean "$method canvas notifier render" "$run"
			verdict=$(grep '^canvas notifier render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method canvas notifier render"
			echo "$method $verdict"
			grep -qx 'canvas notifier render: PASS' <<<"$verdict" || exit 1
			render "$1" camera_render_test.gd
			clean "$method camera render" "$run"
			verdict=$(grep '^camera render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method camera render"
			echo "$method $verdict"
			grep -qx 'camera render: PASS' <<<"$verdict" || exit 1
			render "$1" decal_render_test.gd
			clean "$method decal render" "$run"
			verdict=$(grep '^decal render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method decal render"
			echo "$method $verdict"
			# Only the Compatibility renderer may draw no decals, as before 4.8.
			ok='decal render: PASS'
			[ "$method" = gl_compatibility ] && ok="$ok\|decal render: SKIP no decals"
			grep -qx "$ok" <<<"$verdict" || exit 1
			render "$1" reflection_probe_render_test.gd
			# 4.7-stable leaks 7 Texture RIDs per reflection atlas at exit, one atlas per view that
			# draws reflection probes (engine issue #122461, fixed after it); the test has three.
			if "$1" --version | grep -q '^4\.7\.stable\.'; then
				run=$(grep -vx 'WARNING: 21 RIDs of type "Texture" were leaked\.' <<<"$run" || true)
			fi
			clean "$method reflection probe render" "$run"
			verdict=$(grep '^reflection probe render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method reflection probe render"
			echo "$method $verdict"
			# Only the Compatibility renderer may reflect nothing: a probe in a SubViewport is black there.
			ok='reflection probe render: PASS'
			[ "$method" = gl_compatibility ] && ok="$ok\|reflection probe render: SKIP no probes"
			grep -qx "$ok" <<<"$verdict" || exit 1
			render "$1" fog_volume_render_test.gd
			clean "$method fog volume render" "$run"
			verdict=$(grep '^fog volume render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method fog volume render"
			echo "$method $verdict"
			# Only Forward+ has volumetric fog, which fog volumes draw in.
			ok='fog volume render: PASS'
			[ "$method" = forward_plus ] || ok='fog volume render: SKIP no fog'
			grep -qx "$ok" <<<"$verdict" || exit 1
			render "$1" occluder_render_test.gd
			clean "$method occluder render" "$run"
			verdict=$(grep '^occluder render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method occluder render"
			echo "$method $verdict"
			# Occlusion culling runs on the CPU, the same under every renderer, so none may SKIP.
			grep -qx 'occluder render: PASS' <<<"$verdict" || exit 1
			render "$1" voxel_gi_render_test.gd
			clean "$method voxel gi render" "$run"
			verdict=$(grep '^voxel gi render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method voxel gi render"
			echo "$method $verdict"
			# Only Forward+ draws voxel GI.
			ok='voxel gi render: PASS'
			[ "$method" = forward_plus ] || ok='voxel gi render: SKIP no voxel gi'
			grep -qx "$ok" <<<"$verdict" || exit 1
			render "$1" particles_render_test.gd
			clean "$method particles render" "$run"
			verdict=$(grep '^particles render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particles render"
			echo "$method $verdict"
			grep -qx 'particles render: PASS' <<<"$verdict" || exit 1
			render "$1" canvas_particles_render_test.gd
			clean "$method canvas particles render" "$run"
			verdict=$(grep '^canvas particles render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method canvas particles render"
			echo "$method $verdict"
			grep -qx 'canvas particles render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_colliders_render_test.gd
			clean "$method particle colliders render" "$run"
			verdict=$(grep '^particle colliders render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle colliders render"
			echo "$method $verdict"
			grep -qx 'particle colliders render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_height_fields_render_test.gd
			clean "$method particle height fields render" "$run"
			verdict=$(grep '^particle height fields render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle height fields render"
			echo "$method $verdict"
			grep -qx 'particle height fields render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_fields_render_test.gd
			clean "$method particle fields render" "$run"
			verdict=$(grep '^particle fields render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle fields render"
			echo "$method $verdict"
			grep -qx 'particle fields render: PASS\|particle fields render: SKIP no SDF colliders or vector fields on the Compatibility renderer' <<<"$verdict" || exit 1
			render "$1" particle_cycles_render_test.gd
			clean "$method particle cycles render" "$run"
			verdict=$(grep '^particle cycles render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle cycles render"
			echo "$method $verdict"
			grep -qx 'particle cycles render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_steps_render_test.gd
			clean "$method particle steps render" "$run"
			verdict=$(grep '^particle steps render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle steps render"
			echo "$method $verdict"
			grep -qx 'particle steps render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_orders_render_test.gd
			clean "$method particle orders render" "$run"
			verdict=$(grep '^particle orders render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle orders render"
			echo "$method $verdict"
			grep -qx 'particle orders render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_queries_render_test.gd
			clean "$method particle queries render" "$run"
			verdict=$(grep '^particle queries render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle queries render"
			echo "$method $verdict"
			grep -qx 'particle queries render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_attractors_render_test.gd
			clean "$method particle attractors render" "$run"
			verdict=$(grep '^particle attractors render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle attractors render"
			echo "$method $verdict"
			grep -qx 'particle attractors render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_timing_render_test.gd
			clean "$method particle timing render" "$run"
			verdict=$(grep '^particle timing render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle timing render"
			echo "$method $verdict"
			grep -qx 'particle timing render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_emission_render_test.gd
			clean "$method particle emission render" "$run"
			verdict=$(grep '^particle emission render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle emission render"
			echo "$method $verdict"
			grep -qx 'particle emission render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_draw_render_test.gd
			clean "$method particle draw render" "$run"
			verdict=$(grep '^particle draw render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle draw render"
			echo "$method $verdict"
			grep -qx 'particle draw render: PASS' <<<"$verdict" || exit 1
			render "$1" particle_subemit_render_test.gd
			clean "$method particle subemit render" "$run"
			verdict=$(grep '^particle subemit render:\|^FAIL' <<<"$run" || true)
			[ -n "$verdict" ] || no_verdict "$method particle subemit render"
			echo "$method $verdict"
			grep -qx 'particle subemit render: PASS\|particle subemit render: SKIP no sub-emitters or emitting on the Compatibility renderer' <<<"$verdict" || exit 1
		done
	else
		echo "render tests: SKIP no DISPLAY or WAYLAND_DISPLAY"
	fi
	mkdir -p golden
	run=$("$1" --headless --path project -s golden_classdb.gd -- "$scratch/classdb.txt" 2>&1) || { echo "classdb golden: FAIL run"; exit 1; }
	clean "classdb golden" "$run"
	golden classdb "$scratch/classdb.txt"
	# The calls log expected engine errors (bad offsets, a missing file): only the results count.
	run=$("$1" --headless --path project -s golden_trace.gd -- "$scratch/trace.txt" 2>&1) || { echo "trace golden: FAIL run"; exit 1; }
	leaks "trace golden" "$run"
	errors trace "$run"
	golden trace "$scratch/trace.txt"
	# The same calls in a game exported in release, with the library as a game ships it: optimized,
	# without -debug. The golden holds only the lines that differ from golden/trace.txt: the engine's
	# release template has no editor classes and leaves out its MATH_CHECKS, as the bindings then do.
	# The template is the one built beside the engine, or the one installed for its version.
	template=${godot/editor/template_release}
	[ "$template" != "$godot" ] && [ -x "$template" ] || template=$templates/$(sed 's/\.\(custom_build\|official\).*//' <<<"$version")/linux_release.x86_64
	if [ -f "$template" ]; then
		cp -r project "$scratch/release"
		cp release/* "$scratch/release"
		sed -i "s|TEMPLATE|$template|" "$scratch/release/export_presets.cfg"
		sed -i '/^config\/name=/a run/main_loop_type="ReleaseLoop"\nrun/main_scene="res://release_main.tscn"' "$scratch/release/project.godot"
		odin build src -build-mode:shared -o:speed "${collections[@]}" -out:"$scratch/release/bin/libexample.linux.x86_64.so"
		mkdir "$scratch/game"
		run=$("$1" --headless --path "$scratch/release" --export-release Linux "$scratch/game/game" 2>&1) || { printf '%s\n' "$run"; echo "release export: FAIL export"; exit 1; }
		clean "release export" "$run"
		run=$("${limit[@]}" "$scratch/game/game" --headless -- "$scratch/release.txt" 2>&1) || { tail -40 <<<"$run"; echo "release export: FAIL run"; exit 1; }
		leaks "release export" "$run"
		errors release "$run"
		diff "$scratch/trace.txt" "$scratch/release.txt" >"$scratch/release-trace.txt" || true
		golden release-trace "$scratch/release-trace.txt"
		# The checks of test.gd against the engine's own builtins, in the same game, in parts at once.
		printf '[application]\nrun/main_loop_type="ReleaseChecks"\n' >"$scratch/game/override.cfg"
		parts=8
		pids=()
		for ((i = 0; i < parts; i++)); do
			"${limit[@]}" "$scratch/game/game" --headless -- "$i" "$parts" >"$scratch/checks-$i.txt" 2>&1 &
			pids+=($!)
		done
		bad=0
		for i in "${!pids[@]}"; do
			wait "${pids[$i]}" && grep -q "^release checks $i of $parts: PASS" "$scratch/checks-$i.txt" && continue
			grep -E '^(FAIL|release check)' "$scratch/checks-$i.txt" | cut -c1-600 | tail -20
			bad=1
		done
		[ "$bad" -eq 0 ] || { echo "release checks: FAIL"; exit 1; }
		run=$(cat "$scratch"/checks-*.txt)
		leaks "release checks" "$run"
		errors release_checks "$run"
		echo "release checks: PASS"
	else
		echo "release export: SKIP no template for $version"
	fi
	# The same calls, pass after pass: a leak that grows each call fails, though exit frees it.
	run=$("$1" --headless --path project -s golden_trace.gd -- --growth 2>&1) || { echo "growth: FAIL run"; grep '^growth' <<<"$run"; exit 1; }
	leaks growth "$run"
	errors growth "$run"
	verdict=$(grep '^growth: ' <<<"$run" || true)
	echo "${verdict:-growth: FAIL no verdict}"
	grep -q '^growth: PASS' <<<"$verdict" || exit 1
	# The editor takes ExamplePlugin, which logs a line from its _enter_tree, and loads the help XML.
	# It shows the crash report the game above left, as its one error, and renames the file.
	status=0
	editor=$("$1" --headless -e --path project --quit-after 300 2>&1) || status=$?
	if [ "$status" -ne 0 ]; then tail -40 <<<"$editor"; echo "editor: FAIL exit $status"; exit 1; fi
	if ! grep -qx 'ExamplePlugin: in the editor' <<<"$editor"; then echo "editor: FAIL no plugin"; tail -40 <<<"$editor"; exit 1; fi
	leaks editor "$editor"
	shown='^ERROR: a game this editor ran stopped on a fatal signal'
	if ! grep -q "$shown" <<<"$editor" || [ -e "$report" ]; then echo "editor: FAIL no crash report"; tail -40 <<<"$editor"; exit 1; fi
	if grep -E '^(ERROR|WARNING|SCRIPT ERROR|SHADER ERROR):' <<<"$editor" | grep -v "$shown"; then echo "editor: FAIL errors"; tail -40 <<<"$editor"; exit 1; fi
	unicode editor "$editor"
	echo "editor: PASS"
	# The reload_test addon, run without --reload-test, reads AbstractShape's [icons] icon back.
	icon=$(grep '^icon: ' <<<"$editor" || true)
	echo "${icon:-icon: FAIL no verdict}"
	grep -qx 'icon: PASS\|icon: SKIP no EditorInterface.get_class_icon' <<<"$icon" || exit 1
	# Hot reload runs only in the editor: the reload_test addon runs it when given --reload-test.
	status=0
	run=$("$1" --headless -e --path project --quit-after 300 -- --reload-test 2>&1) || status=$?
	[ "$status" -eq 0 ] || no_verdict reload "died"
	clean reload "$run"
	verdict=$(grep '^reload:' <<<"$run" || true)
	echo "${verdict:-reload: FAIL no verdict}"
	[ "$verdict" = "reload: PASS" ]
	# An optimized -debug build inlines the bounds trap and the method into their callers: the report
	# still names the stop, from the inlined procs .debug_info records, and prints each call the
	# inlined code stands in for. The debug build goes back after.
	odin build src -build-mode:shared -o:speed -debug "${collections[@]}" -out:project/bin/libexample.linux.x86_64.so
	bounds=$("$1" --headless --path project -s bounds_test.gd -- contextless 2>&1 || true)
	odin build src -build-mode:shared -debug "${collections[@]}" -out:project/bin/libexample.linux.x86_64.so
	clean "optimized bounds" "$bounds"
	if ! grep -q '^odin: a failed bounds check' <<<"$bounds" ||
		! grep -q '^0x[0-9a-f]*: runtime::bounds_trap at .*/error_checks.odin:[0-9]' <<<"$bounds" ||
		! grep -q '^ (inlined by) example::element_contextless at .*/extras.odin:[0-9]' <<<"$bounds"; then
		echo "optimized bounds report: FAIL"; exit 1
	fi
	kept=$(sed -n 's/^odin: this report is also in //p' <<<"$bounds")
	[ -n "$kept" ] && rm -f "$kept"
	echo "optimized bounds report: PASS"
	# The hang started above: the report is there, and SIGALRM (128 + 14) ended the process.
	status=0
	wait "$hang_pid" || status=$?
	if [ "$status" -ne 142 ] || ! grep -q '^0x[0-9a-f]*: peer::peer_misuse_heap at .*/peer.odin:[0-9]' "$scratch/hang.txt"; then
		tail -30 "$scratch/hang.txt"; echo "hang after the report: FAIL exit $status"; exit 1
	fi
	echo "hang after the report: PASS"
fi
