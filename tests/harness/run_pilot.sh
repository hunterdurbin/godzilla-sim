#!/bin/bash
# HEADFUL online pilot: the dedicated server plus two real clients, each a
# real GameBoard driven through its UI (OnlinePilot.tscn). Plays full games
# and rematches, or a drill, then greps every log.
#
# Usage: ./tests/harness/run_pilot.sh [rematches] [godot_binary] [drill]
#   drill: claimwin — the joiner quits mid-game and the creator claims the
#          win (the server runs with an 8 s reconnect grace for it).
# Port: $PORT if set, else the first free one from 12091. Only the processes
# this run starts are killed (tests/harness/lib.sh).
#
# Pass contract: each pilot that must finish prints `[Pilot <role>] PASS`
# (both for a match run; the creator for claimwin), no log has DESYNC or
# SCRIPT ERROR, and the runner ends with `PILOT PASS`.

set -u
cd "$(dirname "$0")/../.." || exit 1
source tests/harness/lib.sh
REMATCHES="${1:-1}"
GODOT="${2:-godot}"
DRILL="${3:-}"
SEED="${SEED:-11}"
TIMEOUT_S="${TIMEOUT_S:-900}"
PORT="$(harness_port)" || exit 1
LOGDIR="$(mktemp -d /tmp/godzilla_pilot.XXXXXX)"
FAIL=0
trap harness_cleanup EXIT

SERVER_FLAGS=()
PILOT_FLAGS=(--port="$PORT" --seed="$SEED" --codefile="$LOGDIR/code")
WAIT_FOR="a b"
if [ "$DRILL" = "claimwin" ]; then
  SERVER_FLAGS=(--grace=8)
  PILOT_FLAGS+=(--drill=claimwin)
  WAIT_FOR="a" # the joiner quits abruptly by design
else
  PILOT_FLAGS+=(--rematches="$REMATCHES")
fi

# (bash 3.2 + set -u: an empty array expands only through the + guard)
harness_start_server "$PORT" ${SERVER_FLAGS[@]+"${SERVER_FLAGS[@]}"} || exit 1
echo "server on port $PORT (logs: $LOGDIR)"

"$GODOT" --path . tests/harness/OnlinePilot.tscn -- --create "${PILOT_FLAGS[@]}" --shots="$LOGDIR/shots_creator" > "$LOGDIR/a.log" 2>&1 &
harness_track $!
sleep 3
"$GODOT" --path . tests/harness/OnlinePilot.tscn -- --join "${PILOT_FLAGS[@]}" --shots="$LOGDIR/shots_joiner" > "$LOGDIR/b.log" 2>&1 &
harness_track $!

# A pilot's verdict line is `[Pilot creator] PASS (...)` / `... FAIL ...`.
VERDICT_RE='^\[Pilot [a-z]+\] (PASS|FAIL)'
DEADLINE=$(( $(date +%s) + TIMEOUT_S ))
while :; do
  DONE=1
  for side in $WAIT_FOR; do
    grep -qE "$VERDICT_RE" "$LOGDIR/$side.log" || DONE=0
  done
  [ "$DONE" -eq 1 ] && break
  if [ "$(date +%s)" -ge "$DEADLINE" ]; then
    echo "FAIL: no verdict after ${TIMEOUT_S}s"
    FAIL=1
    break
  fi
  sleep 3
done

for side in $WAIT_FOR; do
  LINE=$(grep -hE "$VERDICT_RE" "$LOGDIR/$side.log" | head -1)
  echo "  ${LINE:-[$side] NO VERDICT}"
  echo "$LINE" | grep -q "] PASS" || FAIL=1
done

DESYNCS=$(grep -l "DESYNC" "$LOGDIR"/*.log 2>/dev/null | wc -l | tr -d ' ')
ERRORS=$(grep -l "SCRIPT ERROR" "$LOGDIR"/*.log 2>/dev/null | wc -l | tr -d ' ')
echo "=== Summary: drill=${DRILL:-none} rematches=$REMATCHES, files-with-desyncs=$DESYNCS, files-with-script-errors=$ERRORS (logs + shots: $LOGDIR) ==="
if [ "$DESYNCS" != "0" ]; then grep -h "DESYNC" "$LOGDIR"/*.log | head -5; FAIL=1; fi
if [ "$ERRORS" != "0" ]; then grep -hA3 "SCRIPT ERROR" "$LOGDIR"/*.log | head -20; FAIL=1; fi
[ "$FAIL" -eq 0 ] && echo "PILOT PASS" || echo "PILOT FAIL"
exit $FAIL
