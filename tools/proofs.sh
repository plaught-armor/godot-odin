#!/usr/bin/env bash
# usage: tools/proofs.sh [DIR] — checks the Lean proofs in DIR (tools/proofs if not given), then runs DIR/check.sh,
# which tests the real Odin procs against what the proofs are about. tools/proofs/README.md has the rules.
# Lean: $LEAN, or lean on PATH, or the main checkout's tmp/lean/tc/bin/lean. Exit 77: no Lean here.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
dir=$(cd "${1:-$here/proofs}" && pwd)
VERSION=4.37.1
main=$(dirname "$(git -C "$here" rev-parse --path-format=absolute --git-common-dir)")
LEAN=${LEAN:-$(command -v lean || echo "$main/tmp/lean/tc/bin/lean")}
if [ ! -x "$LEAN" ]; then
	echo "proofs: SKIP no Lean. Get leanprover/lean4 v$VERSION (3.3 GB) from its releases and set LEAN to its bin/lean"
	exit 77
fi
"$LEAN" --version | grep -q "version $VERSION," || { echo "proofs: FAIL needs Lean $VERSION, $LEAN is $("$LEAN" --version | head -1)"; exit 1; }
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
export LEAN OUT LEAN_PATH=$OUT

# Compiles NAME.lean of DIR after the files of DIR it imports.
build() {
	local dep
	if [ -e "$OUT/$1.olean" ]; then return; fi
	for dep in $(sed -nE 's/^(public )?import +([A-Za-z0-9_]+) *$/\2/p' "$dir/$1.lean"); do
		if [ -e "$dir/$dep.lean" ]; then build "$dep"; fi
	done
	(cd "$dir" && "$LEAN" -o "$OUT/$1.olean" "$1.lean") || { echo "proofs: FAIL $1.lean"; exit 1; }
}
modules=()
for f in "$dir"/*.lean; do
	[ -e "$f" ] || { echo "proofs: FAIL no .lean file in $dir"; exit 1; }
	name=$(basename "$f" .lean)
	build "$name"
	modules+=("$name")
done

{ echo "import Lean"; printf 'import %s\n' "${modules[@]}"; cat "$here/proofs_axioms.lean.in"; } >"$OUT/Axioms.lean"
trust=/dev/null
if [ -e "$dir/compiler_trust.txt" ]; then trust=$dir/compiler_trust.txt; fi
TRUST=$trust MODULES="${modules[*]}" "$LEAN" "$OUT/Axioms.lean" || { echo "proofs: FAIL $dir"; exit 1; }

[ -x "$dir/check.sh" ] || { echo "proofs: FAIL $dir has no executable check.sh, so nothing ties its proofs to the Odin code"; exit 1; }
"$dir/check.sh" || { echo "proofs: FAIL $dir/check.sh"; exit 1; }
echo "proofs: PASS the code agrees"
