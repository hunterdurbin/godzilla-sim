#!/bin/bash
# HEADFUL listen-server leg: no dedicated server. A real GameBoard is the
# host (OnlinePilot --create --listen: LanLobby host, Mode.HOST, the engine
# runs in its GameBoard) and a real client GameBoard joins it directly
# (OnlinePilot --join --listen, Mode.CLIENT). Both are driven through the
# UI; they play full games and the rematches, then the runner greps every
# log.
#
# Usage: ./tests/harness/run_listen.sh [rematches] [godot_binary]
#   rematches  default 2 — the fewest that reach both host rematch starts
#              (the client asks first, then the host; and the reverse) and
#              both rematch-with-deck directions.
# Port: $PORT if set (a UDP port: ENet), else the first free one from 12091.
# Logs: $LOGDIR if set, else a fresh /tmp/godzilla_listen.XXXXXX. Only the
# processes this run starts are killed (tests/harness/lib.sh).
#
# Pass contract: both pilots print `[Pilot <role>] PASS (matches=R+1 ...)`
# before $TIMEOUT_S (default 900), each side logs R `rematch executing`
# lines, the coin flips add up (one first-player choice per match, by
# whichever side won it), no log has DESYNC or SCRIPT ERROR, and the runner
# ends with `LISTEN PASS` (else `LISTEN FAIL`).

set -u

main() {
	cd "$(dirname "$0")/../.." || exit 1
	source tests/harness/lib.sh
	REMATCHES="${1:-2}"
	GODOT="${2:-godot}"
	SEED="${SEED:-11}"
	TIMEOUT_S="${TIMEOUT_S:-900}"
	PORT="$(harness_port 12091 udp)" || exit 1
	LOGDIR="${LOGDIR:-$(mktemp -d /tmp/godzilla_listen.XXXXXX)}"
	mkdir -p "$LOGDIR" || exit 1
	FAIL=0
	GAMES=$((REMATCHES + 1))
	trap harness_cleanup EXIT

	PILOT_FLAGS=(--listen --port="$PORT" --seed="$SEED" --rematches="$REMATCHES")
	echo "listen host on port $PORT, $GAMES games (logs: $LOGDIR)"

	"$GODOT" --path . tests/harness/OnlinePilot.tscn -- --create "${PILOT_FLAGS[@]}" --shots="$LOGDIR/shots_host" > "$LOGDIR/host.log" 2>&1 &
	harness_track $!

	# The joiner's ENet connect gives up if nobody listens yet: wait for the host.
	VERDICT_RE='^\[Pilot [a-z]+\] (PASS|FAIL)'
	local waited=0
	while ! grep -q "lobby: hosting on port" "$LOGDIR/host.log"; do
		if grep -qE "$VERDICT_RE" "$LOGDIR/host.log" || [ "$waited" -ge 60 ]; then
			echo "FAIL: the host never started hosting"
			tail -20 "$LOGDIR/host.log"
			echo "LISTEN FAIL"
			exit 1
		fi
		sleep 1
		waited=$((waited + 1))
	done

	"$GODOT" --path . tests/harness/OnlinePilot.tscn -- --join "${PILOT_FLAGS[@]}" --shots="$LOGDIR/shots_client" > "$LOGDIR/client.log" 2>&1 &
	harness_track $!

	DEADLINE=$(( $(date +%s) + TIMEOUT_S ))
	while :; do
		DONE=1
		for side in host client; do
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

	CHOICES=0
	for side in host client; do
		LINE=$(grep -m 1 -hE "$VERDICT_RE" "$LOGDIR/$side.log")
		echo "  $side: ${LINE:-NO VERDICT}"
		if ! echo "$LINE" | grep -q "] PASS (matches=$GAMES "; then
			FAIL=1
			continue
		fi
		REMATCHED=$(grep -c "rematch executing" "$LOGDIR/$side.log")
		if [ "$REMATCHED" -ne "$REMATCHES" ]; then
			echo "  $side: $REMATCHED rematches executed, want $REMATCHES"
			FAIL=1
		fi
		N=$(echo "$LINE" | sed -n 's/.*first_player_choices=\([0-9]*\).*/\1/p')
		CHOICES=$((CHOICES + ${N:-0}))
	done
	if [ "$FAIL" -eq 0 ] && [ "$CHOICES" -ne "$GAMES" ]; then
		echo "  coin flips: $CHOICES first-player choices for $GAMES games"
		FAIL=1
	fi

	DESYNCS=$(grep -l "DESYNC" "$LOGDIR"/*.log 2>/dev/null | wc -l | tr -d ' ')
	ERRORS=$(grep -l "SCRIPT ERROR" "$LOGDIR"/*.log 2>/dev/null | wc -l | tr -d ' ')
	echo "=== Summary: listen host, $GAMES games, files-with-desyncs=$DESYNCS, files-with-script-errors=$ERRORS (logs + shots: $LOGDIR) ==="
	if [ "$DESYNCS" != "0" ]; then grep -m 5 -h "DESYNC" "$LOGDIR"/*.log; FAIL=1; fi
	if [ "$ERRORS" != "0" ]; then grep -m 3 -hA3 "SCRIPT ERROR" "$LOGDIR"/*.log; FAIL=1; fi
	[ "$FAIL" -eq 0 ] && echo "LISTEN PASS" || echo "LISTEN FAIL"
	exit $FAIL
}
main "$@"; exit $?
