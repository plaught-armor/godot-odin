#!/usr/bin/env bash
# usage: tools/proofs.sh — checks the Lean proofs in tools/proofs, then the model they are about against the Odin code.
# Lean: $LEAN, or lean on PATH, or the main checkout's tmp/lean/tc/bin/lean. Exit 77: no Lean here.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=4.37.1
main=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
lean=${LEAN:-$(command -v lean || echo "$main/tmp/lean/tc/bin/lean")}
if [ ! -x "$lean" ]; then
	echo "proofs: SKIP no Lean. Get leanprover/lean4 v$VERSION (3.3 GB) from its releases and set LEAN to its bin/lean"
	exit 77
fi
"$lean" --version | grep -q "version $VERSION," || { echo "proofs: FAIL needs Lean $VERSION, $lean is $("$lean" --version | head -1)"; exit 1; }
out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
cp tools/proofs/*.lean "$out/"
export LEAN_PATH=$out

# warningAsError: a proof with a hole (sorry) is only a warning to Lean.
(cd "$out" && "$lean" -DwarningAsError=true -o LaneModel.olean LaneModel.lean)
(cd "$out" && "$lean" -DwarningAsError=true LaneProofs.lean) >"$out/axioms" || { cat "$out/axioms"; echo "proofs: FAIL"; exit 1; }
# Each theorem named at the end of the file rests on Lean's three standard axioms or fewer.
want=$(grep -c '^#print axioms' tools/proofs/LaneProofs.lean)
got=$(grep -cE "depends on axioms: \[(propext|Classical\.choice|Quot\.sound|, )*\]$|does not depend on any axioms$" "$out/axioms" || true)
[ "$want" -gt 0 ] && [ "$got" = "$want" ] || { cat "$out/axioms"; echo "proofs: FAIL $got of $want theorems rest on the standard axioms alone"; exit 1; }
echo "proofs: PASS $got theorems"

cp -r wire "$out/"
find "$out/wire" -name '*_test.odin' -delete
cp tools/proofs/lane_oracle_test.odin "$out/wire/codec/"
(cd "$out" && "$lean" --run Oracle.lean "$out/wire/codec/vectors.bin")
odin test "$out/wire/codec" -out:"$out/oracle" -define:ODIN_TEST_LOG_LEVEL=warning >"$out/oracle.log" 2>&1 ||
	{ tail -30 "$out/oracle.log"; echo "proofs: FAIL the oracle test. If a proc of wire/codec changed, change tools/proofs/LaneModel.lean and its proofs with it"; exit 1; }
echo "proofs: PASS the model gives what wire/codec gives"
