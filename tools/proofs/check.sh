#!/usr/bin/env bash
# The model against wire/codec: the Odin procs give what LaneModel.lean gives. tools/proofs.sh runs this
# with $LEAN, and $OUT, a scratch directory with the compiled proofs.
set -euo pipefail
cd "$(dirname "$0")/../.."
cp -r wire "$OUT/"
find "$OUT/wire" -name '*_test.odin' -delete
cp tools/proofs/lane_oracle_test.odin "$OUT/wire/codec/"
"$LEAN" --run tools/proofs/Oracle.lean "$OUT/wire/codec/vectors.bin"
odin test "$OUT/wire/codec" -out:"$OUT/oracle" -define:ODIN_TEST_LOG_LEVEL=warning >"$OUT/oracle.log" 2>&1 ||
	{ tail -30 "$OUT/oracle.log"; echo "If a proc of wire/codec changed, change tools/proofs/LaneModel.lean and its proofs with it"; exit 1; }
