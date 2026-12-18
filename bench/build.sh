#!/usr/bin/env bash
# Build the benchmark extension with release optimisation into bench/project/bin, then run it with
# the given engine. Prints nanoseconds per call for each path the bindings own.
#
#   bench/build.sh /path/to/godot
#   bench/build.sh /path/to/godot WORD...   # only the rows whose label contains one of the words
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p project/bin
odin build src -build-mode:shared -o:speed -out:project/bin/libbench.linux.x86_64.so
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
	trap 'rm -f "$log"' EXIT
	../tools/import_project.sh "$1" project >"$log" 2>&1 || { cat "$log"; echo "import: FAIL"; exit 1; }
	clean import "$log"
	godot=$1
	shift
	"$godot" --headless --path project -s bench.gd -- "$@" 2>&1 | tee "$log"
	clean bench.gd "$log"
fi
