#!/bin/bash
# Concurrency drill: one server process, N full random games running AT THE
# SAME TIME (the sequential harness never exercises multi-room coexistence).
# Reports per-game results, peak server memory, and error/desync counts.
#
# Usage: ./tests/harness/run_concurrency.sh [num_concurrent_games] [godot_binary]
# Port: $PORT if set, else the first free one from 12091 (retried if a
# concurrent run takes it first). Only the processes this run starts are
# killed (tests/harness/lib.sh).

set -u

main() {
	cd "$(dirname "$0")/../.." || exit 1
	source tests/harness/lib.sh
	agent_user_dir_ensure . || exit 1
	GAMES="${1:-4}"
	GODOT="${2:-godot}"
	harness_port || exit 1
	LOGDIR="$(mktemp -d /tmp/godzilla_conc.XXXXXX)"
	FAIL=0
	trap harness_cleanup EXIT

	harness_start_server || exit 1
	echo "server on port $PORT"
	RSS_START=$(ps -o rss= -p $SERVER_PID | tr -d ' ')

	PIDS=""
	for i in $(seq 1 "$GAMES"); do
	  SEED=$((4000 + i))
	  CF="$LOGDIR/code_$i.txt"
	  "$GODOT" --headless --path . tests/harness/HeadlessTestClient.tscn -- --port=$PORT --create --play --seed=$SEED --codefile="$CF" > "$LOGDIR/g${i}_a.log" 2>&1 &
	  PIDS="$PIDS $!"
	  harness_track $!
	  sleep 0.5
	  "$GODOT" --headless --path . tests/harness/HeadlessTestClient.tscn -- --port=$PORT --join --play --seed=$SEED --codefile="$CF" > "$LOGDIR/g${i}_b.log" 2>&1 &
	  PIDS="$PIDS $!"
	  harness_track $!
	done
	echo "=== $GAMES games launched concurrently ($((GAMES * 2)) clients) ==="

	# Sample peak server RSS while the games run
	RSS_PEAK=$RSS_START
	( while kill -0 $SERVER_PID 2>/dev/null; do sleep 2; done ) &
	for pid in $PIDS; do
	  while kill -0 "$pid" 2>/dev/null; do
	    RSS=$(ps -o rss= -p $SERVER_PID 2>/dev/null | tr -d ' ')
	    [ -n "$RSS" ] && [ "$RSS" -gt "$RSS_PEAK" ] && RSS_PEAK=$RSS
	    sleep 2
	  done
	done

	for i in $(seq 1 "$GAMES"); do
	  RESULT=$(grep -hE "Match [0-9]+ ended" "$LOGDIR/g${i}_a.log" | head -1)
	  PASSED=$(grep -c "PASS (full" "$LOGDIR/g${i}_a.log")
	  echo "  game $i: pass=$PASSED | ${RESULT:-NO RESULT}"
	  [ "$PASSED" -eq 1 ] || { FAIL=1; harness_print_closes "$LOGDIR" "$LOGDIR/g${i}_a.log" "$LOGDIR/g${i}_b.log"; }
	done

	ROOMS_PEAK=$(grep -c "Starting match" "$LOGDIR/server.log")
	DESYNCS=$(grep -l "DESYNC" "$LOGDIR"/*.log 2>/dev/null | wc -l | tr -d ' ')
	ERRORS=$(grep -l "SCRIPT ERROR" "$LOGDIR"/*.log 2>/dev/null | wc -l | tr -d ' ')
	echo "=== matches started: $ROOMS_PEAK | server RSS: $((RSS_START/1024))MB -> peak $((RSS_PEAK/1024))MB | desync-files=$DESYNCS error-files=$ERRORS (logs: $LOGDIR) ==="
	if [ "$DESYNCS" != "0" ]; then grep -h "DESYNC" "$LOGDIR"/*.log | head -5; FAIL=1; fi
	if [ "$ERRORS" != "0" ]; then grep -hA3 "SCRIPT ERROR" "$LOGDIR"/*.log | head -20; FAIL=1; fi
	harness_lid_timeout_line "$LOGDIR"
	[ "$FAIL" -eq 0 ] && echo "CONCURRENCY PASS" || echo "CONCURRENCY FAIL"
	exit $FAIL
}
main "$@"; exit $?
