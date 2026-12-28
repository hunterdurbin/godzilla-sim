#!/bin/bash
# Headful Godot launcher that does not steal keyboard focus on macOS
# (hunterdurbin/godzilla-sim-issue-tracker#339).
#
# A headful Godot run activates its window when it opens, so every verify
# scenario, smoke, leak check or pilot launched from an agent pulls focus away
# from whatever the user is typing in. This wrapper records the frontmost app,
# starts a detached watcher, then `exec`s Godot: the PID the caller gets from
# `$!` is Godot's own, so the callers' log polling and `kill -9` of a wedged
# Godot are unchanged. The watcher re-activates the recorded app whenever Godot
# takes the focus, until Godot's window exists and has held no focus for ~1 s,
# at most 6 s after the launch (a click into the Godot window in that time is
# undone too: HEADFUL_FOCUS=1 turns this off). The window still opens and
# renders; only the focus goes back.
#
# Use, in place of a direct `"$GODOT" --path . ...`:
#   tests/headful_launch.sh "$GODOT" --path . <scene> -- <args> > "$LOG" 2>&1 &
#   PID=$!
# A script that launches several Godots (a pilot pair) records the app once
# first, so the second launch does not take the first window as "the app":
#   export HEADFUL_RESTORE_APP="$(tests/headful_launch.sh --frontmost)"
# Headless launches (--headless in the arguments) are exec'd untouched.
# Environment:
#   HEADFUL_FOCUS=1    old behaviour: let Godot keep the focus
#   HEADFUL_RESTORE_APP=<name>  the app to give the focus back to (default: the
#                      frontmost one at launch; skipped when that is a Godot)
#   HEADFUL_SCREEN=N   open the window on screen N (--screen N), e.g. a
#                      second monitor
# Elsewhere than macOS (or without osascript / Accessibility permission for
# System Events) the refocus is a no-op. Checked by
# scripts/tools/check_headful_launch.py.

# The app in front now (what a caller exports as HEADFUL_RESTORE_APP).
headful_frontmost() {
	osascript -e 'tell application "System Events" to get name of first process whose frontmost is true' 2>/dev/null
}
if [ "${1:-}" = --frontmost ]; then
	headful_frontmost
	exit 0
fi

if [ "$#" -lt 1 ]; then
	echo "usage: tests/headful_launch.sh <godot> [godot args...]" >&2
	exit 2
fi

# headful_refocus_watch <godot_pid> <app name>: whenever Godot's process is
# the frontmost one, bring the app back to the front. Runs until Godot's
# window exists and has held no focus for ~1 s, at most 6 s (a real deadline).
# Detached by the caller.
headful_refocus_watch() {
	local pid="$1" app="$2" state front wins restored=0 quiet=0
	SECONDS=0
	while [ "$SECONDS" -lt 6 ]; do
		kill -0 "$pid" 2>/dev/null || return 0
		# "<frontmost process's unix id> <Godot's window count>"
		state="$(osascript -e "tell application \"System Events\"
set f to unix id of first process whose frontmost is true
set w to 0
try
set w to count of windows of (first process whose unix id is $pid)
end try
return (f as text) & \" \" & (w as text)
end tell" 2>/dev/null)"
		front="${state%% *}"
		wins="${state##* }"
		if [ "$front" = "$pid" ]; then
			osascript -e "tell application \"System Events\" to set frontmost of first process whose name is \"$app\" to true" >/dev/null 2>&1
			restored=1
			quiet=0
		elif [ "$restored" = 1 ] && [ "${wins:-0}" -gt 0 ] 2>/dev/null; then
			quiet=$((quiet + 1))
			[ "$quiet" -ge 5 ] && return 0
		fi
		sleep 0.2
	done
}

godot="$1"
shift
args=("$@")
headless=0
for a in "${args[@]}"; do
	[ "$a" = "--headless" ] && headless=1
done
screen=()
[ -n "${HEADFUL_SCREEN:-}" ] && screen=(--screen "$HEADFUL_SCREEN")

if [ "$headless" = 0 ] && [ "${HEADFUL_FOCUS:-}" != 1 ] \
	&& [ "$(uname -s)" = Darwin ] && command -v osascript >/dev/null 2>&1; then
	front="${HEADFUL_RESTORE_APP:-$(headful_frontmost)}"
	# A Godot in front (the editor, an earlier pilot window) is not an app to return to.
	case "$front" in ""|[Gg]odot*) front="" ;; esac
	if [ -n "$front" ]; then
		# $$ is the PID this shell keeps after the exec below.
		( headful_refocus_watch "$$" "$front" ) >/dev/null 2>&1 </dev/null &
	fi
fi
exec "$godot" ${screen[@]+"${screen[@]}"} ${args[@]+"${args[@]}"}
