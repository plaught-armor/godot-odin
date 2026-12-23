#!/usr/bin/env bash
# Imports a Godot project headless, the way a fresh checkout needs before its first run. Exits
# with the engine's status.
#
#   tools/import_project.sh /path/to/godot path/to/project
#
# An engine bug (seen in 4.7-stable through 4.9-dev) crashes the first import of a project whose
# .godot/extension_list.cfg is missing when an extension registers an exposed class. The import
# loads the extension partway through its scan, which starts a documentation rebuild on a thread.
# `--import` quits soon after: EditorHelp::cleanup_doc waits for the thread, which has queued
# EditorHelp::_gen_extensions_docs, then frees the docs, and the queue's last flush in
# Main::cleanup runs that call on the freed docs. With the list written first, the engine loads
# the extensions at startup and the import is clean, so this script writes it when it is missing:
# one res:// path a line for every .gdextension file outside .godot, as the engine writes it. It
# leaves out a folder with a .gdignore, as the engine does.
set -eu
godot=$1
project=$2
list="$project/.godot/extension_list.cfg"
if [ ! -e "$list" ]; then
	mkdir -p "$project/.godot"
	(cd "$project" && find . -path ./.godot -prune -o -type d -exec test -e '{}/.gdignore' \; -prune -o \
		-name '*.gdextension' -print | LC_ALL=C sort |
		sed 's|^\./|res://|') >"$list"
fi
exec "$godot" --headless --path "$project" --import
