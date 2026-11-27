#!/usr/bin/env bash
# Starts the engine under gdb or lldb with tools/godot_pretty.py loaded, so String, StringName,
# NodePath, Variant, Array, Dictionary and Packed*Array values show as their contents.
#
#   tools/debug.sh gdb /path/to/godot --path my_project
#   tools/debug.sh lldb /path/to/godot --path my_project
#
# Build the extension with -debug. Break on a body line, not a proc's first line: on the first
# line Odin has not yet stored the arguments, so they show what the stack held before.
set -euo pipefail
if [ $# -lt 2 ]; then
	echo "usage: $0 gdb|lldb /path/to/godot [engine args...]" >&2
	exit 2
fi
debugger=$1
shift
printers="$(cd "$(dirname "$0")" && pwd)/godot_pretty.py"
case "$debugger" in
gdb) exec gdb -q -ex "set breakpoint pending on" -ex "source $printers" --args "$@" ;;
lldb) exec lldb -o "command script import $printers" -- "$@" ;;
*)
	echo "$0: the debugger is gdb or lldb, not $debugger" >&2
	exit 2
	;;
esac
