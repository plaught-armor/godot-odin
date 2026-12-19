#!/usr/bin/env bash
# Build the demos extension into demos/project/bin. Given an engine, also run check.gd: every demo's
# Odin and GDScript backends from one seed, compared output for output, with their timings. With a
# display, also run the compute demo's check under each rendering method: headless has no
# RenderingDevice. Run this script under tools/hidden_display.sh to keep those windows hidden.
#
#   demos/build.sh [/path/to/godot]
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p project/bin
# The std430 checks and GLSL struct regenerated from the demos' // std430 structs match the committed ones.
gpugen=$(mktemp -d)
trap 'rm -rf "$gpugen"' EXIT
python3 ../tools/odin_gpugen.py --package demos --import ../../godot --glsl "$gpugen/particles.glslinc" src "$gpugen"
for f in src/gen_gpu.odin project/compute/particles.glslinc; do
	if ! diff -u "$f" "$gpugen/${f##*/}"; then echo "gpu golden: FAIL ${f##*/}"; exit 1; fi
done
# The save checks regenerated from the demos' // pod structs match the committed gen_pod.odin.
python3 ../tools/odin_podgen.py --package demos --import ../../godot src "$gpugen"
if ! diff -u src/gen_pod.odin "$gpugen/gen_pod.odin"; then echo "pod golden: FAIL"; exit 1; fi
# The netsync codec regenerated from Netsync_Ent matches the committed gen_codec.odin. A fixed
# seed, so the file is the same at every commit (a release build would take codecgen's default).
odin build ../tools/codecgen -out:"$gpugen/codecgen"
"$gpugen/codecgen" src --out "$gpugen/gen_codec.odin" --package demos --prefix netsync_ --state Netsync_Ent --message Netsync_Purchase --message Netsync_Chat --seed 0xde30
if ! diff -u src/gen_codec.odin "$gpugen/gen_codec.odin"; then echo "codec golden: FAIL rerun tools/codecgen"; exit 1; fi
# godot/Netsync imports package wire through the wire collection.
odin build src -build-mode:shared -o:aggressive -collection:wire="$(realpath ../wire)" -out:project/bin/libdemos.linux.x86_64.so
# clean NAME FILE: fails on any leak the engine reported, and on any error or warning it printed,
# as example/build.sh does. The script's own Logger gate cannot see what the engine prints after
# the script quits, nor the import.
clean() {
	if grep -E 'leaked at exit|still in use at exit|in use exist at exit|were leaked' "$2"; then echo "$1: FAIL leaks"; exit 1; fi
	if grep -E '^(ERROR|WARNING|SCRIPT ERROR):' "$2" | head -20 | grep .; then echo "$1: FAIL errors"; exit 1; fi
	# The engine's String parser prints its errors with no ERROR: prefix.
	if grep -E '^Unicode parsing error' "$2" | head -20 | grep .; then echo "$1: FAIL unicode errors"; exit 1; fi
}
if [ $# -gt 0 ]; then
	log=$(mktemp)
	trap 'rm -rf "$gpugen" "$log"' EXIT
	../tools/import_project.sh "$1" project >"$log" 2>&1 || { cat "$log"; echo "import: FAIL"; exit 1; }
	clean import "$log"
	"$1" --headless --path project -s check.gd 2>&1 | tee "$log"
	clean check.gd "$log"
	# The synth demo live through the AudioServer. The Dummy driver mixes on its own thread.
	"$1" --headless --audio-driver Dummy --path project -s audio/audio_live.gd 2>&1 | tee "$log"
	clean "audio live" "$log"
	grep -qx 'audio live: PASS' "$log" || { echo "audio live: FAIL no PASS"; exit 1; }
	if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
		# tools/nosbrk.c keeps the engine's bundled SDL off the brk heap glibc malloc uses: see it.
		cc -O2 -shared -fPIC -Wall -Werror -o "$gpugen/libnosbrk.so" ../tools/nosbrk.c
		for method in forward_plus mobile gl_compatibility; do
			LD_PRELOAD="$gpugen/libnosbrk.so${LD_PRELOAD:+:$LD_PRELOAD}" "$1" --path project --rendering-method "$method" -s compute/compute_render.gd >"$log" 2>&1 || { cat "$log"; echo "$method compute: FAIL"; exit 1; }
			clean "$method compute" "$log"
			grep '^compute:' "$log" | sed "s/^/$method /"
			if [ "$method" = gl_compatibility ]; then want='compute: SKIP no RenderingDevice (gl_compatibility)'; else want='compute: PASS'; fi
			grep -qx "$want" "$log" || { echo "$method compute: FAIL no $want"; exit 1; }
		done
	fi
fi
