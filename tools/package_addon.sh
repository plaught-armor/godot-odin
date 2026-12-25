#!/usr/bin/env bash
# Packs the drop-in addon: a zip holding addons/godot_odin/ with the editor plugin, the starter
# template, the godot and gdextension packages and the licenses. Unzipped in a Godot project's
# folder and enabled under Project Settings, Plugins, it writes a starter extension and builds it.
#
# Usage: tools/package_addon.sh OUT.zip
set -eu

if [ $# -ne 1 ]; then
	echo "usage: $0 OUT.zip" >&2
	exit 2
fi
out=$(realpath -m "$1")
repo=$(cd "$(dirname "$0")/.." && pwd)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

addon="$stage/addons/godot_odin"
mkdir -p "$addon"
cp "$repo/addons/godot_odin/plugin.cfg" "$repo/addons/godot_odin/plugin.gd" "$repo/LICENSE" \
	"$repo/THIRD_PARTY.md" "$addon/"
cp -r "$repo/addons/godot_odin/template" "$repo/godot" "$repo/gdextension" "$repo/wire" "$addon/"
# The editor has no use for the Odin sources: .gdignore keeps it from scanning them.
touch "$addon/godot/.gdignore" "$addon/gdextension/.gdignore" "$addon/wire/.gdignore"

rm -f "$out"
(cd "$stage" && zip -qr -X "$out" addons)
echo "$out"
