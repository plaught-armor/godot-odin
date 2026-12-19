#!/usr/bin/env bash
# Builds the API docs site into OUT: every declaration of package godot, gdextension and the class
# packages, with search, as static pages that work under any path. CI publishes it to GitHub Pages.
#
#     tools/docsite.sh OUT [SOURCE_URL]
#
# SOURCE_URL prefixes the source links, e.g. https://github.com/OWNER/godot-odin/blob/COMMIT;
# it defaults to the main branch. Needs odin on PATH. OUT is replaced, so it must be absent or a
# site this script wrote.
set -euo pipefail

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
	echo "usage: tools/docsite.sh OUT [SOURCE_URL]" >&2
	exit 2
fi
repo=$(cd "$(dirname "$0")/.." && pwd)
out=$(realpath -m "$1")
source_url=${2:-https://github.com/plaught-armor/godot-odin/blob/main}
if [ -e "$out" ] && [ ! -f "$out/search.txt" ]; then
	echo "docsite: $out exists and is not a docs site; not replacing it" >&2
	exit 1
fi

work=$repo/tmp/docsite-work
rm -rf "$work"
mkdir -p "$work/all"
trap 'rm -rf "$work"' EXIT

# One package that imports every package to document, so one `odin doc` run covers them all.
{
	echo "package all"
	i=0
	for pkg in gdextension godot $(cd "$repo" && find godot -mindepth 2 -name '*.odin' -printf '%h\n' | sort -u); do
		echo "import p$i \"repo:$pkg\""
		i=$((i + 1))
	done
} > "$work/all/all.odin"

(cd "$work" && odin doc all -all-packages -doc-format -target:linux_amd64 -collection:repo="$repo" -collection:wire="$repo/wire" > /dev/null)
odin build "$repo/tools/docsite" -out:"$work/docsite" -vet -strict-style
rm -rf "$out"
"$work/docsite" "$work/all.odin-doc" "$repo" "$out" "$source_url"
