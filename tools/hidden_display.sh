#!/usr/bin/env bash
# Runs a command with its windows on a hidden display: a nested kwin_wayland on its virtual
# backend, with its own Xwayland, which renders on the real GPU but shows nothing on the desktop.
# The command runs as kwin's session, with DISPLAY and WAYLAND_DISPLAY set to the nested ones, and
# kwin exits when it does. The display's lock and power settings do not apply, so the render tests
# need no DPMS wake. Exits with the command's status.
#
#   tools/hidden_display.sh example/build.sh /path/to/godot
set -u
dir=$(mktemp -d -p "${XDG_RUNTIME_DIR:?}" hidden-display.XXXXXX)
trap 'rm -rf "$dir"' EXIT
{
	echo '#!/usr/bin/env bash'
	# kwin's own output goes to its log; the command writes to this script's stdout and stderr.
	# Opened to append: each open of /proc/PID/fd/N is a new file description, so with plain `>`
	# and a file behind both, stdout and stderr would each start at offset 0 and overwrite each other.
	printf 'exec >>/proc/%d/fd/1 2>>/proc/%d/fd/2\n' "$$" "$$"
	printf 'cd %q || exit 1\n' "$PWD"
	printf '%q ' "$@"
	printf '\necho $? > %q\n' "$dir/status"
} >"$dir/session"
chmod +x "$dir/session"
kwin_wayland --virtual --xwayland --socket "wayland-hidden-$$" --width 1280 --height 720 \
	--exit-with-session "$dir/session" >"$dir/kwin.log" 2>&1
if [ ! -s "$dir/status" ]; then
	echo "hidden_display: the command did not finish; kwin_wayland said:" >&2
	cat "$dir/kwin.log" >&2
	exit 1
fi
exit "$(cat "$dir/status")"
