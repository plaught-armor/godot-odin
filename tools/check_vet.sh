#!/usr/bin/env bash
# Checks the example, bench, demos and wire's bench with -vet, which vets every package they import
# and its test files, wire's among them. CI and example/build.sh both run it.
#
#     tools/check_vet.sh
#
# Needs odin on PATH; no engine.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
for dir in example/src bench/src demos/src wire/bench; do
	odin check "$repo/$dir" -no-entry-point -vet -collection:wire="$repo/wire" -collection:res="$repo/example/project" || { echo "check_vet: FAIL $dir"; exit 1; }
done
echo "check_vet: PASS"
