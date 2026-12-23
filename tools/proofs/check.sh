#!/usr/bin/env bash
# The models against wire/codec and wire/watch: the Odin procs give what LaneModel.lean and FlagModel.lean
# give. tools/proofs.sh runs this with $LEAN, and $OUT, a scratch directory with the compiled proofs.
set -euo pipefail
cd "$(dirname "$0")/../.."
cp -r wire "$OUT/"
find "$OUT/wire" -name '*_test.odin' -delete
cp tools/proofs/lane_oracle_test.odin "$OUT/wire/codec/"
cp tools/proofs/flag_oracle_test.odin "$OUT/wire/watch/"
"$LEAN" --run tools/proofs/Oracle.lean "$OUT/wire/codec/vectors.bin" "$OUT/wire/watch/vectors.bin"
against() { # against PACKAGE MODEL
	odin test "$OUT/wire/$1" -out:"$OUT/oracle" -define:ODIN_TEST_LOG_LEVEL=warning >"$OUT/oracle.log" 2>&1 ||
		{ tail -30 "$OUT/oracle.log"; echo "If a proc of wire/$1 changed, change tools/proofs/$2.lean and its proofs with it"; exit 1; }
}
against codec LaneModel
against watch FlagModel
