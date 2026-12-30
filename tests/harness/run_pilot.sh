#!/bin/bash
# HEADFUL online pilot: the dedicated server plus two real clients, each a
# real GameBoard driven through its UI (OnlinePilot.tscn). Plays full games
# and rematches, or a drill, then greps every log.
#
# Usage: ./tests/harness/run_pilot.sh [rematches] [godot_binary] [drill]
#   drill: claimwin — the joiner quits mid-game and the creator claims the
#          win (the server runs with an 8 s reconnect grace for it). In both
#          claim drills the joiner goes after its first action, and a match
#          that ends before that fails the run at once.
#          claimwin-return — the joiner drops its link mid-game and holds
#          off; the creator claims the win (8 s grace) and waits; the joiner
#          reconnects and must see the end panel with the result
#          (hunterdurbin/godzilla-sim-issue-tracker#297).
#          nodraw — simulates a window that stops drawing: each pilot's
#          first board screenshot has its drawn-frame signal withheld; both must
#          still PASS, each logging `shot skipped: window not drawing`.
# PILOT_LANGS=<creator>,<joiner> (each en or ja): the pilots play in these
#   languages, and one FAILs when a prompt it was shown reads in another
#   (hunterdurbin/godzilla-sim-issue-tracker#403).
# Port: $PORT if set, else the first free one from 12091 (retried if a
# concurrent run takes it first). Only the processes this run starts are
# killed (tests/harness/lib.sh).
#
# Both sides must end with the same match log (not claimwin).
# Pass contract: each pilot that must finish prints `[Pilot <role>] PASS`
# (both for a match run and claimwin-return; the creator for claimwin), the
# joiner of claimwin-return logs `drill: end panel after reconnect`, no log
# has DESYNC or SCRIPT ERROR, and the runner ends with `PILOT PASS`.
# On macOS the run holds `caffeinate -dimsu` (why: harness_keep_awake in tests/harness/lib.sh).

set -u

main() {
  cd "$(dirname "$0")/../.." || exit 1
  source tests/harness/lib.sh
  agent_user_dir_ensure . || exit 1
  REMATCHES="${1:-1}"
  GODOT="${2:-godot}"
  DRILL="${3:-}"
  SEED="${SEED:-11}"
  TIMEOUT_S="${TIMEOUT_S:-900}"
  harness_port || exit 1
  LOGDIR="$(mktemp -d /tmp/godzilla_pilot.XXXXXX)"
  FAIL=0
  trap harness_cleanup EXIT
  harness_keep_awake

  SERVER_FLAGS=()
  PILOT_FLAGS=(--seed="$SEED" --codefile="$LOGDIR/code")
  WAIT_FOR="a b"
  if [ "$DRILL" = "claimwin" ]; then
    SERVER_FLAGS=(--grace=8)
    PILOT_FLAGS+=(--drill=claimwin)
    WAIT_FOR="a" # the joiner quits abruptly by design
  elif [ "$DRILL" = "claimwin-return" ]; then
    SERVER_FLAGS=(--grace=8)
    PILOT_FLAGS+=(--drill=claimwin-return)
  else
    PILOT_FLAGS+=(--rematches="$REMATCHES")
    [ "$DRILL" = "nodraw" ] && PILOT_FLAGS+=(--drill=nodraw)
  fi

  # (bash 3.2 + set -u: an empty array expands only through the + guard)
  harness_start_server ${SERVER_FLAGS[@]+"${SERVER_FLAGS[@]}"} || exit 1
  PILOT_FLAGS+=(--port="$PORT") # after the start: a retry can move PORT
  echo "server on port $PORT (logs: $LOGDIR)"

  # Both pilots give the focus back to the app in front now (tests/headful_launch.sh).
  export HEADFUL_RESTORE_APP="$(tests/headful_launch.sh --frontmost)"
  tests/headful_launch.sh "$GODOT" --path . tests/harness/OnlinePilot.tscn -- --create "${PILOT_FLAGS[@]}" ${PILOT_LANGS:+--lang="${PILOT_LANGS%,*}"} --shots="$LOGDIR/shots_creator" > "$LOGDIR/a.log" 2>&1 &
  harness_track $!
  sleep 3
  tests/headful_launch.sh "$GODOT" --path . tests/harness/OnlinePilot.tscn -- --join "${PILOT_FLAGS[@]}" ${PILOT_LANGS:+--lang="${PILOT_LANGS#*,}"} --shots="$LOGDIR/shots_joiner" > "$LOGDIR/b.log" 2>&1 &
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
      SKIP=$(grep -m 1 -h "shot skipped: window not drawing" "$LOGDIR/$side.log")
      if [ -n "$SKIP" ]; then
        echo "  [$side] ${SKIP#*] }"
      else
        echo "  [$side] no 'shot skipped: window not drawing' line"
        FAIL=1
      fi
    done
  fi

  if [ "$DRILL" = "claimwin-return" ]; then
    PANEL=$(grep -m 1 -h "drill: end panel after reconnect" "$LOGDIR/b.log")
    if [ -n "$PANEL" ]; then
      echo "  [b] ${PANEL#*] }"
    else
      echo "  [b] no 'drill: end panel after reconnect' line"
      FAIL=1
    fi
  fi

  # (claimwin's joiner is gone before the end.)
  if [ "$DRILL" != "claimwin" ]; then
    harness_compare_match_logs "$LOGDIR/shots_creator/match_log.txt" "$LOGDIR/shots_joiner/match_log.txt" || FAIL=1
  fi

  harness_log_errors "$LOGDIR" "drill=${DRILL:-none} rematches=$REMATCHES" "logs + shots" || FAIL=1
  [ "$FAIL" -eq 0 ] && echo "PILOT PASS" || echo "PILOT FAIL"
  exit $FAIL
}
main "$@"; exit $?
