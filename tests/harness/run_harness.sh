#!/bin/bash
# Dedicated-server integration harness: boots the headless server, then plays
# N full random games (two headless clients per game) and checks every log
# for desync warnings and script errors.
#
# Usage: ./tests/harness/run_harness.sh [num_games] [godot_binary]
# Port: $PORT if set, else the first free one from 12091 (retried if a
# concurrent run takes it first). Only the processes this run starts are
# killed (tests/harness/lib.sh).
# A client that fails ends its game at once: the other one is stopped, and the
# server's reason is printed if it closed a connection.
# MALICIOUS=1: every joiner runs --malicious (extra and malformed messages to
# the server and, through its relay, to the creator, paced below the server's
# message limit; the sets sent and the busiest second are printed); each creator must log that it refused
# a forged execute rematch (MultiplayerSync) and a forged format
# (NetworkManager) from the joiner's peer id
# (hunterdurbin/godzilla-sim-issue-tracker#204).

set -u

main() {
	cd "$(dirname "$0")/../.." || exit 1
	source tests/harness/lib.sh
	agent_user_dir_ensure . || exit 1
	GAMES="${1:-3}"
	GODOT="${2:-godot}"
	harness_port || exit 1
	LOGDIR="$(mktemp -d /tmp/godzilla_harness.XXXXXX)"
	FAIL=0
	trap harness_cleanup EXIT

	harness_start_server || exit 1
	echo "server on port $PORT"

	for i in $(seq 1 "$GAMES"); do
	  SEED=$((1000 + i))
	  echo "=== Game $i (seed $SEED) ==="
	  "$GODOT" --headless --path . tests/harness/HeadlessTestClient.tscn -- --port=$PORT --create --play --seed=$SEED --codefile="$LOGDIR/code_$i" > "$LOGDIR/g${i}_a.log" 2>&1 &
	  CA=$!
	  harness_track $CA
	  sleep 2
	  JOIN_FLAGS=()
	  [ "${MALICIOUS:-0}" = "1" ] && JOIN_FLAGS=(--malicious)
	  "$GODOT" --headless --path . tests/harness/HeadlessTestClient.tscn -- --port=$PORT --join --play --seed=$SEED --codefile="$LOGDIR/code_$i" "${JOIN_FLAGS[@]+"${JOIN_FLAGS[@]}"}" > "$LOGDIR/g${i}_b.log" 2>&1 &
	  CB=$!
	  harness_track $CB
	  harness_wait_pair $CA $CB
	  RESULT=$(grep -hE "Match [0-9]+ ended" "$LOGDIR/g${i}_a.log" | head -1)
	  echo "  exits: creator=$EA joiner=$EB | $RESULT"
	  if [ "$EA" -ne 0 ] || [ "$EB" -ne 0 ]; then
	    FAIL=1
	    echo "  --- creator tail ---"; tail -6 "$LOGDIR/g${i}_a.log"
	    echo "  --- joiner tail ---"; tail -6 "$LOGDIR/g${i}_b.log"
	    harness_print_closes "$LOGDIR" "$LOGDIR/g${i}_a.log" "$LOGDIR/g${i}_b.log"
	  fi
	  if [ "${MALICIOUS:-0}" = "1" ]; then
	    grep -h "Extras sent" "$LOGDIR/g${i}_b.log" | sed 's/^/  /'
	    for RPC in _rpc_execute_rematch _rpc_assign_format; do
	      REFUSED=$(grep -m1 -o "Rejected RPC $RPC from peer [0-9]*" "$LOGDIR/g${i}_a.log")
	      if [ -n "$REFUSED" ]; then
	        echo "  creator: $REFUSED"
	      else
	        FAIL=1
	        echo "  creator never refused the joiner's forged $RPC"
	      fi
	    done
	  fi
	done

	harness_log_errors "$LOGDIR" "$GAMES games" "logs" || FAIL=1
	[ "$FAIL" -eq 0 ] && echo "HARNESS PASS" || echo "HARNESS FAIL"
	exit $FAIL
}
main "$@"; exit $?
