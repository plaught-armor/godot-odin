#!/usr/bin/env bash
# Tests the drop-in addon the way a user meets it: packs it, unzips it into an empty project with
# the plugin enabled, opens the editor until the plugin has written, built and loaded the starter
# extension, then runs the game and checks the starter class works. Any engine error or warning in
# either run fails the test. Needs `odin` on PATH; works in tmp/addon-test/.
#
# Usage: tools/test_addon.sh /path/to/godot
set -eu

if [ $# -ne 1 ]; then
	echo "usage: $0 /path/to/godot" >&2
	exit 2
fi
godot=$1
repo=$(cd "$(dirname "$0")/.." && pwd)
work="$repo/tmp/addon-test"
project="$work/project"
# Seconds to wait for the editor to write, build and load the starter.
timeout=600

rm -rf "$work"
mkdir -p "$project"
"$repo/tools/package_addon.sh" "$work/addon.zip" >/dev/null
unzip -q "$work/addon.zip" -d "$project"
cat >"$project/project.godot" <<'EOF'
config_version=5

[application]

config/name="addon test"

[editor_plugins]

enabled=PackedStringArray("res://addons/godot_odin/plugin.cfg")
EOF

# The editor never quits on its own: wait for the plugin's verdict, then stop it.
editor_log="$work/editor.log"
"$godot" --headless --editor --path "$project" >"$editor_log" 2>&1 &
editor=$!
verdict=""
for _ in $(seq "$timeout"); do
	if grep -q "^godot_odin: loaded res://extension.gdextension" "$editor_log"; then
		verdict=loaded
		break
	fi
	if grep -q "godot_odin: build failed" "$editor_log" || ! kill -0 "$editor" 2>/dev/null; then
		break
	fi
	sleep 1
done
kill "$editor" 2>/dev/null || true
wait "$editor" 2>/dev/null || true
if [ "$verdict" != loaded ]; then
	cat "$editor_log"
	echo "addon editor: FAIL starter not loaded"
	exit 1
fi

cat >"$project/check.gd" <<'EOF'
extends SceneTree

# Adds the starter's Counter to the tree and checks it counts the frames it processes.
func _initialize() -> void:
	if not ClassDB.class_exists("Counter"):
		print("addon check: FAIL no Counter class")
		quit(1)
		return
	var counter: Node = ClassDB.instantiate("Counter")
	root.add_child(counter)
	for i: int in 5:
		await process_frame
	var frames: int = counter.get("frames")
	counter.free()
	if frames < 3:
		print("addon check: FAIL Counter counted %d frames" % frames)
		quit(1)
		return
	print("addon check: PASS (%d frames)" % frames)
	quit(0)
EOF
game_log="$work/game.log"
status=0
"$godot" --headless --path "$project" -s res://check.gd >"$game_log" 2>&1 || status=$?
if [ "$status" -ne 0 ] || ! grep -q "^addon check: PASS" "$game_log"; then
	cat "$game_log"
	echo "addon game: FAIL exit $status"
	exit 1
fi

for log in "$editor_log" "$game_log"; do
	if grep -E "^(ERROR|WARNING|SCRIPT ERROR|Unicode parsing error)" "$log"; then
		echo "addon: FAIL engine errors in $(basename "$log")"
		exit 1
	fi
done
grep "^addon check: PASS" "$game_log"
echo "addon: PASS"
