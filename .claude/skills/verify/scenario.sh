#!/bin/bash
# Headful scenario run of the real GameBoard: a solo game, then a scenario
# script's run(v) stages state (BoardEditor), fires engine entry points and
# takes screenshots. See SKILL.md § Scenarios and scenario_driver.gd for what
# `v` offers; scenarios/ holds committed examples to copy.
#
# Usage: .claude/skills/verify/scenario.sh [godot_binary] <scenario.gd> [shots_dir]
#   godot_binary  default: $GODOT_BIN, then `godot`
#   scenario.gd   any path (compiled at runtime; scratchpad throwaways are fine)
#   shots_dir     default: a new temp dir (printed)
#
# Exit status: 0 = PASS (scenario finished, no SCRIPT/Parse error);
#              1 = FAIL (error, scenario failed to load, crash, timeout, or a
#              changed user://settings.cfg: "SETTINGS LEAK", tests/settings_guard.sh).
# Wedge guard: killed once "[Scenario] DONE" prints or after
# $SCENARIO_TIMEOUT seconds (default 180).
# SCENARIO_MOBILE=1 boots the mobile layout (in memory only).
# SCENARIO_BOT=1 makes seat 1 the bot (a Solo v Bot game).
# SCENARIO_SEED=<n> seeds the global RNG before the board starts (deck
#   shuffles), so two runs draw the same hands: before/after screenshots.
# SCENARIO_RES=<w>x<h> opens the window at that size (e.g. 1920x1080).
# SCENARIO_SEATS=<n> (3 or 4) seats an All Together table: every seat at this
#   screen, the fallback deck where none is chosen (verify only: no menu
#   offers the table until hunterdurbin/godzilla-sim-issue-tracker#234).
# SCENARIO_LOCAL=<seat> draws that seat at the bottom (your board).
# SCENARIO_LOCALE=<en|ja> runs the game in that language, whatever language
#   settings.cfg holds (in memory only); a run not in it fails.
set -u

GODOT="${1:-${GODOT_BIN:-godot}}"
SCENARIO="${2:?usage: scenario.sh <godot> <scenario.gd> [shots_dir]}"
SHOTS="${3:-$(mktemp -d "${TMPDIR:-/tmp}/scenario_shots.XXXXXX")}"
TIMEOUT="${SCENARIO_TIMEOUT:-180}"
case "$SCENARIO" in /*) ;; *) SCENARIO="$PWD/$SCENARIO" ;; esac
cd "$(dirname "$0")/../../.."
. tests/lib/lid.sh # the closed-lid hint after a timeout
lid_run_begin
# Agent worktrees keep their own user:// (tests/agent_user_dir.sh).
source tests/agent_user_dir.sh && agent_user_dir_ensure . || exit 1

if ! command -v "$GODOT" > /dev/null 2>&1 && [ ! -x "$GODOT" ]; then
	echo "scenario.sh: Godot binary not found: $GODOT (pass it as \$1 or set GODOT_BIN)"
	exit 1
fi
[ -f "$SCENARIO" ] || { echo "scenario.sh: no such scenario: $SCENARIO"; exit 1; }
# The driver runs with saves off (scripts/settings/README.md § Memory-only
# runs); the settings.cfg guard (tests/settings_guard.sh) is the backstop.
source tests/settings_guard.sh && settings_guard_begin "$GODOT" || exit 1
mkdir -p "$SHOTS"
LOG="$(mktemp "${TMPDIR:-/tmp}/scenario_log.XXXXXX")"

tests/headful_launch.sh "$GODOT" --path . ${SCENARIO_RES:+--resolution "$SCENARIO_RES"} res://.claude/skills/verify/scenario_driver.tscn \
	-- --scenario="$SCENARIO" --shots="$SHOTS" ${SCENARIO_MOBILE:+--mobile} ${SCENARIO_BOT:+--bot} \
	${SCENARIO_SEED:+--seed="$SCENARIO_SEED"} ${SCENARIO_SEATS:+--seats="$SCENARIO_SEATS"} ${SCENARIO_LOCAL:+--local="$SCENARIO_LOCAL"} \
	${SCENARIO_LOCALE:+--locale="$SCENARIO_LOCALE"} > "$LOG" 2>&1 &
PID=$!

STATUS=""
ELAPSED=0
while :; do
	sleep 1
	ELAPSED=$((ELAPSED + 1))
	if grep -qE "^\[Scenario\] (DONE|FAIL)" "$LOG"; then
		sleep 1; STATUS=0; break
	fi
	if grep -q "Debugger Break" "$LOG"; then
		STATUS=1; break
	fi
	if ! kill -0 "$PID" 2>/dev/null; then
		echo "Godot exited before the scenario finished"
		STATUS=1; break
	fi
	if [ "$ELAPSED" -ge "$TIMEOUT" ]; then
		echo "TIMEOUT after ${TIMEOUT}s"
		STATUS=1; break
	fi
done
kill -9 "$PID" 2>/dev/null
wait "$PID" 2>/dev/null

grep "^\[Scenario\]" "$LOG"
grep -E "SCRIPT ERROR|Parse Error" -A1 "$LOG" | grep -v "^--$"
if grep -qE "SCRIPT ERROR|Parse Error|^\[Scenario\] FAIL" "$LOG"; then
	STATUS=1
fi
settings_guard_end || STATUS=1
if [ "$STATUS" = 0 ]; then
	echo "SCENARIO PASS (${ELAPSED}s)"
else
	echo "SCENARIO FAIL"
	[ "$ELAPSED" -ge "$TIMEOUT" ] && lid_timeout_line
fi
echo "Screenshots: $SHOTS"
echo "Full log: $LOG"
exit "$STATUS"
