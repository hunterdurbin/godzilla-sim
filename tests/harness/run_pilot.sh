#!/bin/bash
# HEADFUL online pilot: the dedicated server plus two real clients, each a
# real GameBoard driven through its UI (OnlinePilot.tscn). Plays full games
# and rematches, or a drill, then greps every log.
#
# Usage: ./tests/harness/run_pilot.sh [rematches] [godot_binary] [drill]
#   drill: claimwin — the joiner quits mid-game and the creator claims the
#          win (the server runs with an 8 s reconnect grace for it).
#          nodraw — each pilot's first board screenshot never gets a drawn
#          frame (a window not drawing: display off, minimised); both must
#          still PASS, each logging `shot skipped: window not drawing`.
# Port: $PORT if set, else the first free one from 12091. Only the processes
# this run starts are killed (tests/harness/lib.sh).
#
# Pass contract: each pilot that must finish prints `[Pilot <role>] PASS`
# (both for a match run; the creator for claimwin), no log has DESYNC or
# SCRIPT ERROR, and the runner ends with `PILOT PASS`.
# On macOS the run holds `caffeinate -d` (harness_keep_awake).

set -u

main() {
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
  harness_keep_awake

  SERVER_FLAGS=()
  PILOT_FLAGS=(--port="$PORT" --seed="$SEED" --codefile="$LOGDIR/code")
  WAIT_FOR="a b"
  if [ "$DRILL" = "claimwin" ]; then
    SERVER_FLAGS=(--grace=8)
    PILOT_FLAGS+=(--drill=claimwin)
    WAIT_FOR="a" # the joiner quits abruptly by design
  else
    PILOT_FLAGS+=(--rematches="$REMATCHES")
    [ "$DRILL" = "nodraw" ] && PILOT_FLAGS+=(--drill=nodraw)
  fi

  # (bash 3.2 + set -u: an empty array expands only through the + guard)
  harness_start_server "$PORT" ${SERVER_FLAGS[@]+"${SERVER_FLAGS[@]}"} || exit 1
  echo "server on port $PORT (logs: $LOGDIR)"

  "$GODOT" --path . tests/harness/OnlinePilot.tscn -- --create "${PILOT_FLAGS[@]}" --shots="$LOGDIR/shots_creator" > "$LOGDIR/a.log" 2>&1 &
  harness_track $!
  sleep 3
  "$GODOT" --path . tests/harness/OnlinePilot.tscn -- --join "${PILOT_FLAGS[@]}" --shots="$LOGDIR/shots_joiner" > "$LOGDIR/b.log" 2>&1 &
  harness_track $!

  WAIT_LOGS=()
  for side in $WAIT_FOR; do
    WAIT_LOGS+=("$LOGDIR/$side.log")
  done
  harness_wait_verdicts "$TIMEOUT_S" "${WAIT_LOGS[@]}" || FAIL=1

  for side in $WAIT_FOR; do
    LINE=$(grep -hE "$HARNESS_VERDICT_RE" "$LOGDIR/$side.log" | head -1)
    echo "  ${LINE:-[$side] NO VERDICT}"
    echo "$LINE" | grep -q "] PASS" || FAIL=1
  done

  if [ "$DRILL" = "nodraw" ]; then
    for side in $WAIT_FOR; do
      SKIP=$(grep -h "shot skipped: window not drawing" "$LOGDIR/$side.log" | head -1)
      if [ -n "$SKIP" ]; then
        echo "  [$side] ${SKIP#*] }"
      else
        echo "  [$side] no 'shot skipped: window not drawing' line"
        FAIL=1
      fi
    done
  fi

  harness_log_errors "$LOGDIR" "drill=${DRILL:-none} rematches=$REMATCHES" "logs + shots" || FAIL=1
  [ "$FAIL" -eq 0 ] && echo "PILOT PASS" || echo "PILOT FAIL"
  exit $FAIL
}
main "$@"; exit $?
