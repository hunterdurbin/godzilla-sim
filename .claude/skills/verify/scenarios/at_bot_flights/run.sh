#!/bin/bash
# A long bot game on the real board, watched for flight cards hanging off the
# boards (hunterdurbin/godzilla-sim-issue-tracker#335): at_bot_flights_driver.gd.
#
# Usage: run.sh <godot> <out_dir> [minutes] [extra driver args...]
#   e.g. run.sh <godot> /tmp/out 10 --mode=spectate --seats=4 --seed=7
#        run.sh <godot> /tmp/out 4 --mode=h2h
# BOT_RES=<w>x<h> sets the window size (default 1920x1080).
# Shots and godot.log land in <out_dir>. Kills only its own Godot (poll, then
# kill -9: headful Godot can wedge at exit). Run headful under
# `caffeinate -dimsu` for long games.
# Pass: `AT BOT FLIGHTS PASS` — no waiting stand-in outside its place, no loose
# card freed by the Quiet board's safety net, none left after the drain, no
# SCRIPT ERROR.
set -u
GODOT="${1:?usage: run.sh <godot> <out_dir> [minutes] [args...]}"
OUT="${2:?usage: run.sh <godot> <out_dir> [minutes] [args...]}"
MIN="${3:-10}"
shift $(( $# < 3 ? $# : 3 ))
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
cd "$(dirname "$0")/../../../../.."
source tests/agent_user_dir.sh && agent_user_dir_ensure . || exit 1
source tests/settings_guard.sh && settings_guard_begin "$GODOT" || exit 1
mkdir -p "$OUT"
LOG="$OUT/godot.log"
tests/headful_launch.sh "$GODOT" --path . --resolution "${BOT_RES:-1920x1080}" \
	res://.claude/skills/verify/scenarios/at_bot_flights/at_bot_flights_driver.tscn \
	-- --shots="$OUT" --minutes="$MIN" "$@" > "$LOG" 2>&1 &
PID=$!
echo "pid $PID log $LOG"
LIMIT=$(( ${MIN%.*} * 60 + 900 ))
T=0
while kill -0 $PID 2>/dev/null; do
	sleep 2; T=$((T + 2))
	if grep -q "^\[AtBotFlights.*\] DONE" "$LOG"; then sleep 2; break; fi
	if [ $T -ge $LIMIT ]; then echo "TIMEOUT after ${T}s"; break; fi
done
kill -9 $PID 2>/dev/null
wait $PID 2>/dev/null
grep -E "^\[AtBotFlights.*\] (RESULT|DRAIN|GAME OVER|LOOSE|BACKLOG)|QUIET #.* flight_cards_left=[1-9]" "$LOG"
grep -E "OUTSIDE" "$LOG" | head -20
grep -E "SCRIPT ERROR|Parse Error" -A1 "$LOG" | grep -v "^--$" | head -20
STATUS=1
if grep -qE "\] RESULT .* outside=0 loose=0 left=0 .* quiet_left=0$" "$LOG" \
		&& ! grep -qE "SCRIPT ERROR|Parse Error" "$LOG"; then
	STATUS=0
fi
settings_guard_end || STATUS=1
if [ $STATUS = 0 ]; then echo "AT BOT FLIGHTS PASS"; else echo "AT BOT FLIGHTS FAIL"; fi
exit $STATUS
