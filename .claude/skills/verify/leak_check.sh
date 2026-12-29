#!/bin/bash
# Rematch leak check (hunterdurbin/godzilla-sim-issue-tracker#292): a real
# GameBoard (or the dedicated server's HeadlessBoard) plays a match,
# rematches N times and quits with the last match live, under --verbose;
# the `Leaked instance:` lines Godot prints at exit are counted. Every
# TurnManager owner must call teardown() (scripts/core/README.md § Contracts):
# a match some path forgets leaks its whole engine graph.
#
# Usage: .claude/skills/verify/leak_check.sh [godot_binary] [--bot] [--seats N]
#          [--rematches N] [--turns N] [--headless-board]
#   godot_binary      default: $GODOT_BIN, then `godot`
#   --bot             seat 1 is the bot (a Solo v Bot game)
#   --seats N         3 or 4: an All Together table, every seat at this screen
#   --rematches N     default 2
#   --turns N         turns played per match before it ends, default 2
#   --headless-board  the dedicated server's HeadlessBoard: every seat remote
#                     with no client, each match conceded at its first prompt
#                     (no --bot, no --seats: the server seats neither)
# Godot runs headful either way (leak_check_driver.gd: a GameBoard's Concede,
# then Rematch, through its buttons) and quits through the app's own
# quit path, AppQuit.quit: why, in leak_check_driver.gd's _run.
#
# Verdict: `LEAK CHECK PASS (leaked=N coroutines=K, ...)` (exit 0) when the
# driver finished every match, Godot exited and LEAKED is at most $LEAK_MAX
# (default 0); else `LEAK CHECK FAIL (...)` (exit 1) with a by-class tally
# and the first leaked instances. LEAKED / COROUTINES: harness_count_leaks
# in tests/harness/lib.sh. A SCRIPT ERROR, a Parse Error or the plain engine
# `ERROR: Parameter "obj" is null` fails it too.
# Lid closed during the run (macOS; tests/lib/lid.sh): a `LID CLOSED:` line
# follows a leak or timeout verdict. A leak of sounds only then reads "run it
# again with the lid open" and still fails.
# Logs: $LOGDIR if set, else a fresh mktemp dir (printed); godot.log in it.
# Wedge guard: tests/lib/wait_verdict.sh, killed after $LEAK_TIMEOUT
# seconds (default 300) without the driver's DONE, or 30 s after it without
# an exit; only the processes this run starts are killed.
set -u

main() {
	cd "$(dirname "$0")/../../.." || exit 1
	source tests/harness/lib.sh
	source tests/lib/wait_verdict.sh
	# Agent worktrees keep their own user:// (tests/agent_user_dir.sh).
	agent_user_dir_ensure . || exit 1

	GODOT="${GODOT_BIN:-godot}"
	if [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; then
		GODOT="$1"
		shift
	fi
	local bot=0 seats=2 rematches=2 turns=2 headless=0
	while [ $# -gt 0 ]; do
		case "$1" in
			--bot) bot=1 ;;
			--seats) seats="${2:?--seats needs a number}"; shift ;;
			--rematches) rematches="${2:?--rematches needs a number}"; shift ;;
			--turns) turns="${2:?--turns needs a number}"; shift ;;
			--headless-board) headless=1 ;;
			*) echo "leak_check.sh: unknown argument: $1"; exit 1 ;;
		esac
		shift
	done
	if [ "$headless" = 1 ] && { [ "$bot" = 1 ] || [ "$seats" != 2 ]; }; then
		echo "leak_check.sh: --headless-board seats two remote players: no --bot, no --seats"
		exit 1
	fi
	if ! command -v "$GODOT" > /dev/null 2>&1 && [ ! -x "$GODOT" ]; then
		echo "leak_check.sh: Godot binary not found: $GODOT (pass it as \$1 or set GODOT_BIN)"
		exit 1
	fi
	LEAK_MAX="${LEAK_MAX:-0}"
	local timeout_s="${LEAK_TIMEOUT:-300}"
	LOGDIR="${LOGDIR:-$(mktemp -d "${TMPDIR:-/tmp}/leak_check.XXXXXX")}"
	mkdir -p "$LOGDIR" || exit 1
	local log="$LOGDIR/godot.log"
	trap harness_cleanup EXIT

	local godot_flags=(--verbose --path .)
	local driver_args=(--rematches="$rematches" --turns="$turns" --seats="$seats")
	[ "$bot" = 1 ] && driver_args+=(--bot)
	if [ "$headless" = 1 ]; then
		driver_args+=(--headless-board)
	fi
	harness_keep_awake # display on and audio mixer running: why, in tests/harness/lib.sh
	tests/headful_launch.sh "$GODOT" "${godot_flags[@]}" res://.claude/skills/verify/leak_check_driver.tscn \
		-- "${driver_args[@]}" > "$log" 2>&1 &
	local pid=$!
	harness_track "$pid"

	local status=0 why="" started
	started=$(date +%s)
	# The leak report is Godot's last output, at exit: a 30 s grace for it.
	wait_verdict "$pid" "$log" "^\[LeakCheck\] (DONE|FAIL)|Debugger Break" "$timeout_s" 30
	local elapsed=$(( $(date +%s) - started ))
	LEAKED="?"
	COROUTINES="?"
	local timed_out=0
	if grep -q "Debugger Break" "$log"; then
		why="debugger break"
	elif [ "$WV_TIMED_OUT" = 1 ]; then
		why="timeout after ${timeout_s}s"
		timed_out=1
	elif ! grep -qE "^\[LeakCheck\] (DONE|FAIL)" "$log"; then
		why="Godot exited before the driver finished"
	elif [ -z "$WV_STATUS" ]; then
		why="Godot had not exited 30s after the driver finished"
		timed_out=1
	else
		harness_count_leaks "$log"
	fi
	[ -n "$why" ] && status=1

	grep "^\[LeakCheck\]" "$log"
	local errors
	errors=$(grep -E "SCRIPT ERROR|Parse Error" -A1 "$log" | grep -v "^--$")
	if [ -n "$errors" ]; then
		echo "$errors"
		why="${why:+$why; }a SCRIPT ERROR or Parse Error"
		status=1
	fi
	local null_obj
	null_obj=$(grep -c 'Parameter "obj" is null' "$log")
	if [ "$null_obj" -gt 0 ]; then
		why="${why:+$why; }$null_obj engine error(s) 'Parameter \"obj\" is null' (a freed object used)"
		status=1
	fi
	if grep -q "^\[LeakCheck\] FAIL" "$log"; then
		why="${why:+$why; }the driver failed"
		timed_out=1 # its own failures are waits that gave up
		status=1
	fi
	if [ "$LEAKED" != "?" ] && [ "$LEAKED" -gt "$LEAK_MAX" ]; then
		lid_leak_check "$log" '^Leaked instance: GDScriptFunctionState:'
		if [ "$LID_RERUN" = 1 ]; then
			why="${why:+$why; }leaked $LEAKED sound objects with the lid closed: run it again with the lid open"
		else
			why="${why:+$why; }leaked $LEAKED instances besides suspended coroutines (a match not torn down?)"
		fi
		harness_print_leaks "$log"
		status=1
	fi
	if [ "$status" = 0 ]; then
		echo "LEAK CHECK PASS (leaked=$LEAKED coroutines=$COROUTINES LEAK_MAX=$LEAK_MAX, ${elapsed}s)"
	else
		echo "LEAK CHECK FAIL (leaked=$LEAKED coroutines=$COROUTINES LEAK_MAX=$LEAK_MAX: $why)"
		[ -z "$LID_LINE" ] && [ "$timed_out" = 1 ] && LID_LINE=$(lid_timeout_line)
		[ -z "$LID_LINE" ] || echo "$LID_LINE"
	fi
	echo "Logs: $LOGDIR"
	return "$status"
}
main "$@"; exit $?
