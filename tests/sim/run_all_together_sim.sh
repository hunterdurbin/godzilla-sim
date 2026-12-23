#!/bin/bash
# Runs the bot sim at an All Together table and prints its report
# (hunterdurbin/godzilla-sim-issue-tracker#218; tests/sim/README.md
# § All Together). Not a diff: there is no baseline yet.
#
# Usage: tests/sim/run_all_together_sim.sh <godot> [--seats 3|4] [--games N] [runner args...]
#   --seats and --games (default 4 and 5) are passed to the runner as
#   --seats=/--games=; every other argument goes to it as is (--seed=S,
#   --decks=a,b, --deck1=..., --p1=..., --max-turns=, --game-timeout=;
#   all_together_sim_runner.gd).
# The log is kept at $SIM_AT_LOG (default: a temp file, printed). The run is
# stopped on [SimATDone] / [SimFatal], or after SIM_AT_TIMEOUT seconds
# (default 120 s per game plus 60 s): headless Godot can wedge at exit or
# in a loop, and a wedged run is reported, not waited on.
# Exit 0 when every game finished with no error line and no hang, else 1.
set -u

main() {
	cd "$(dirname "$0")/../.." || return 2
	# An agent tree's own user:// (tests/agent_user_dir.sh), its decklists
	# refreshed from the user's real ones: decks are named from there.
	source tests/agent_user_dir.sh && agent_user_dir_ensure . || return 2
	[ -z "$AGENT_USER_DIR_PATH" ] || agent_user_dir_sync_decklists . || return 2
	local godot="${1:-}"
	[ -n "$godot" ] || { echo "usage: $0 <godot> [--seats 3|4] [--games N] [runner args...]" >&2; return 2; }
	shift
	local seats=4 games=5 args=()
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--seats) seats="$2"; shift ;;
			--games) games="$2"; shift ;;
			*) args+=("$1") ;;
		esac
		shift
	done
	local log="${SIM_AT_LOG:-$(mktemp "${TMPDIR:-/tmp}/at_sim.XXXXXX")}"
	local limit="${SIM_AT_TIMEOUT:-$((games * 120 + 60))}"
	echo "All Together sim: $seats seats, $games games (log: $log)"
	"$godot" --headless --path . res://tests/sim/BotSimulationRunner.tscn -- \
		--table=all-together "--seats=$seats" "--games=$games" ${args[@]+"${args[@]}"} > "$log" 2>&1 &
	local pid=$! elapsed=0
	while kill -0 "$pid" 2>/dev/null; do
		sleep 2
		elapsed=$((elapsed + 2))
		grep -q -e '^\[SimATDone\]' -e '^\[SimFatal\]' "$log" && { sleep 1; break; }
		if [ "$elapsed" -ge "$limit" ]; then
			echo "TIMEOUT after ${limit}s: run stopped (a game still running is reported as hang)"
			break
		fi
	done
	kill -9 "$pid" 2>/dev/null
	grep -e '^\[SimDeck\]' -e '^\[SimATSummary\]' "$log"
	python3 tests/sim/all_together_report.py "$log" --expected-games "$games"
}
main "$@"; exit $?
