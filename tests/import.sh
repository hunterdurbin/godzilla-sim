#!/bin/bash
# Headless project import (regenerates .uid files and the class-name cache).
# Run after adding, moving or renaming scripts/scenes outside the editor.
#
# Usage: ./tests/import.sh [godot_binary] [project_dir]
#   godot_binary  default: $GODOT_BIN, then `godot`
#   project_dir   default: this repo (tests/sim/run_sim_diff.sh passes its
#                 snapshot and base worktrees)
#
# Prints a digest (SCRIPT/Parse errors and ERROR lines) and the full log path.
# Exit status: 0 = import finished; 1 = missing binary, crash, timeout, or a
# SCRIPT/Parse error in the log. The import doesn't compile every script, so
# a syntax error can pass here — the unit run (run_unit_tests.sh) catches it.
#
# Wedge guard: headless Godot can hang at exit after the import is done, so
# the run is killed once the import's final step ("[ DONE ]
# loading_editor_layout") prints, or after $IMPORT_TIMEOUT seconds
# (default 300). Pure shell polling — macOS has no `timeout`.
#
# Expected noise on a fresh checkout: NotoSans/default_theme "non-existent
# resource" ERROR lines (the startup theme loads before its font is
# imported). They are printed but don't fail the run.
set -u

GODOT="${1:-${GODOT_BIN:-godot}}"
TIMEOUT="${IMPORT_TIMEOUT:-300}"
# A relative binary path names a file from the caller's dir, not the project's.
case "$GODOT" in
	/*) ;;
	*/*) GODOT="$(pwd)/$GODOT" ;;
esac
# This script's own tests/agent_user_dir.sh (resolved before the cd).
AGENT_USER_DIR_LIB="$(cd "$(dirname "$0")" && pwd -P)/agent_user_dir.sh"
# The closed-lid hint after a timeout, resolved the same way.
LID_LIB="$(cd "$(dirname "$0")" && pwd -P)/lib/lid.sh"
if [ -f "$LID_LIB" ]; then
	source "$LID_LIB"
	lid_run_begin
else
	lid_timeout_line() { :; }
fi
cd "${2:-$(dirname "$0")/..}" || { echo "import.sh: no project dir: ${2:-$(dirname "$0")/..}" >&2; exit 1; }
# Agent trees keep their own user:// (hunterdurbin/godzilla-sim-issue-tracker#306):
# the project dir gets its override.cfg before Godot runs (run_sim_diff.sh's
# snapshot and base trees included).
if [ -f "$AGENT_USER_DIR_LIB" ]; then
	source "$AGENT_USER_DIR_LIB" && agent_user_dir_ensure . || exit 1
fi

if ! command -v "$GODOT" > /dev/null 2>&1 && [ ! -x "$GODOT" ]; then
	echo "import.sh: Godot binary not found: $GODOT (pass it as \$1 or set GODOT_BIN)"
	exit 1
fi

LOG="$(mktemp "${TMPDIR:-/tmp}/godot_import_raw.XXXXXX")"
PLAIN="$(mktemp "${TMPDIR:-/tmp}/godot_import_log.XXXXXX")"

# The absolute path, so the command line names the tree (a caller's
# `pkill -f <tree>` cleanup finds this Godot).
"$GODOT" --headless --path "$(pwd -P)" --import > "$LOG" 2>&1 &
PID=$!

strip() { sed $'s/\x1b\\[[0-9;]*m//g' "$LOG" > "$PLAIN"; }

STATUS=""
ELAPSED=0
while :; do
	sleep 1
	ELAPSED=$((ELAPSED + 1))
	if ! kill -0 "$PID" 2>/dev/null; then
		wait "$PID"; STATUS=$?
		# A crash at exit after the import's final step is not a failed import.
		strip
		grep -q "\[ DONE \] loading_editor_layout" "$PLAIN" && STATUS=0
		break
	fi
	strip
	if grep -q "\[ DONE \] loading_editor_layout" "$PLAIN"; then
		sleep 2  # let the exit happen on its own if it will
		STATUS=0; break
	fi
	if [ "$ELAPSED" -ge "$TIMEOUT" ]; then
		echo "TIMEOUT after ${TIMEOUT}s"
		lid_timeout_line
		STATUS=1; break
	fi
done
kill -9 "$PID" 2>/dev/null
# Never `wait` on it: a Godot wedged at exit can ignore even SIGKILL for a
# while. Give it a few seconds to go, then move on without it.
# (Unreaped, a killed child is a zombie: gone, though `kill -0` still sees it.)
for _ in 1 2 3 4 5; do
	case "$(ps -o stat= -p "$PID" 2>/dev/null)" in ''|Z*) break ;; esac
	sleep 1
done
strip

grep -E "SCRIPT ERROR|Parse Error|^ERROR" -A1 "$PLAIN"
# The fresh-checkout theme noise above includes a "Parse Error" line for
# default_theme.tres (its font isn't imported yet when the theme loads):
# printed, not a failure — provided the import did produce that font. A
# missing or unimported font still fails.
NOISE='default_theme\.tres:[0-9]+ - Parse Error: \[ext_resource\] referenced non-existent resource at: res://assets/ui/fonts/'
if grep -E "SCRIPT ERROR|Parse Error" "$PLAIN" | grep -qvE "$NOISE"; then
	STATUS=1
fi
# A noise line whose font path can't be read (a reworded message) fails too:
# otherwise it would pass with its font never checked.
while IFS= read -r line; do
	font="$(printf '%s\n' "$line" | sed -n 's|.*at: res://\(.*\)\.$|\1|p')"
	if [ -z "$font" ]; then
		echo "import.sh: no font path in: $line"
		STATUS=1
	elif ! ls ".godot/imported/$(basename "$font")"-*.fontdata > /dev/null 2>&1; then
		echo "import.sh: $font was not imported"
		STATUS=1
	fi
done < <(grep -E "$NOISE" "$PLAIN" | sort -u)
if [ "$STATUS" = 0 ]; then
	echo "IMPORT OK (${ELAPSED}s)"
else
	echo "IMPORT FAILED (status $STATUS)"
fi
echo "Full log: $PLAIN"
rm -f "$LOG"
exit "$STATUS"
