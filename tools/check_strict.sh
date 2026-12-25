#!/usr/bin/env bash
# Checks that a project built with Odin's strictest style flags can use the bindings.
#
#     tools/check_strict.sh
#
# Three checks, all with -strict-style -vet -vet-style -vet-semicolon -warnings-as-errors:
#
#   1. The example, its refused library and plain server, bench and demos, vetting only their own package. The compiler vets a generic
#      proc's `where` clause in the package that calls it, so a clause the style rules reject
#      breaks a user's build even when the user vets only their own code. -strict-style always
#      applies to every file, ours included.
#   2. Every package of ours (gdextension, godot and each class package), vetted in full, for a
#      user who vets every package they import.
#   3. The programs in wire/ (the bench, the meet server, the NAT test's peer) and every package they
#      import, vetted in full.
#
# Needs odin on PATH; no engine.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
flags=(-no-entry-point -strict-style -vet -vet-style -vet-semicolon -warnings-as-errors)

for dir in example example/refused example/plain bench demos; do
	pkg=$(grep -h -m1 '^package ' "$repo/$dir"/src/*.odin | head -1 | awk '{print $2}')
	odin check "$repo/$dir/src" "${flags[@]}" -vet-packages:"$pkg" -collection:wire="$repo/wire" -collection:res="$repo/example/project"
done

work=$repo/tmp/check-strict
rm -rf "$work"
mkdir -p "$work/all"
trap 'rm -rf "$work"' EXIT

# One package that imports every package of ours. It is left out of -vet-packages, as it uses none
# of its imports.
dirs=(gdextension godot $(cd "$repo" && find godot -mindepth 2 -name '*.odin' -printf '%h\n' | sort -u))
names=()
{
	echo "package all"
	for i in "${!dirs[@]}"; do
		echo "import p$i \"repo:${dirs[$i]}\""
		names+=("$(grep -h -m1 '^package ' "$repo/${dirs[$i]}"/*.odin | head -1 | awk '{print $2}')")
	done
} > "$work/all/all.odin"
list=$(printf '%s\n' "${names[@]}" | sort -u | paste -sd,)
odin check "$work/all" "${flags[@]}" -vet-packages:"$list" -collection:repo="$repo" -collection:wire="$repo/wire"

for dir in bench meetd netreport meet/nat; do
	odin check "$repo/wire/$dir" "${flags[@]}"
done

echo "check_strict: ${#dirs[@]} packages, the example, refused, plain, bench, demos and wire's programs pass"
