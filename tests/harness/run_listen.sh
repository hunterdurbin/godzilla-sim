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
# Leaks: the host runs with --verbose, and more than $LEAK_MAX (default 0)
# `Leaked instance:` lines at its exit that are not a GDScriptFunctionState
# (an engine object, a node: a match not torn down) fail the run. Suspended
# coroutines (GDScriptFunctionState) are counted but not gated: their
# number varies run to run.
#
# Pass contract: both pilots print `[Pilot <role>] PASS (matches=R+1 ...)`
# before $TIMEOUT_S (default 900), each side logs R `rematch executing`
# lines, the coin flips add up (one first-player choice per match, by
# whichever side won it) and with 2+ games both sides chose (the host seeds
# each flip), every changed rematch deck is the deck its seat starts the
# next match with on the host, the host exits leaking at most $LEAK_MAX
# instances besides suspended coroutines, no log has DESYNC or SCRIPT ERROR, and the runner ends with
# `LISTEN PASS` (else `LISTEN FAIL`).
# On macOS the run holds `caffeinate -d` (harness_keep_awake).

set -u

main() {
	cd "$(dirname "$0")/../.." || exit 1
	source tests/harness/lib.sh
	agent_user_dir_ensure . || exit 1
	REMATCHES="${1:-2}"
	GODOT="${2:-godot}"
	SEED="${SEED:-11}"
	TIMEOUT_S="${TIMEOUT_S:-900}"
	LEAK_MAX="${LEAK_MAX:-0}"
	PORT="$(harness_port 12091 udp)" || exit 1
	LOGDIR="${LOGDIR:-$(mktemp -d /tmp/godzilla_listen.XXXXXX)}"
	mkdir -p "$LOGDIR" || exit 1
	FAIL=0
	GAMES=$((REMATCHES + 1))
	trap harness_cleanup EXIT
	harness_keep_awake

	PILOT_FLAGS=(--listen --port="$PORT" --seed="$SEED" --rematches="$REMATCHES")
	echo "listen host on port $PORT, $GAMES games (logs: $LOGDIR)"

	"$GODOT" --verbose --path . tests/harness/OnlinePilot.tscn -- --create "${PILOT_FLAGS[@]}" --shots="$LOGDIR/shots_host" > "$LOGDIR/host.log" 2>&1 &
	HOST_PID=$!
	harness_track "$HOST_PID"

	# The joiner's ENet connect gives up if nobody listens yet: wait for the host.
	local waited=0
	while ! grep -q "lobby: hosting on port" "$LOGDIR/host.log"; do
		if grep -qE "$HARNESS_VERDICT_RE" "$LOGDIR/host.log" || [ "$waited" -ge 60 ]; then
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

	harness_wait_verdicts "$TIMEOUT_S" "$LOGDIR/host.log" "$LOGDIR/client.log" || FAIL=1

	# The leak report is the host's last output, at exit.
	if harness_wait_exit "$HOST_PID" 30; then
		LEAKED=$(grep "^Leaked instance:" "$LOGDIR/host.log" | grep -vc "^Leaked instance: GDScriptFunctionState:")
		COROUTINES=$(grep -c "^Leaked instance: GDScriptFunctionState:" "$LOGDIR/host.log")
	else
		LEAKED="?"
		COROUTINES="?"
	fi

	HOST_CHOICES=0
	CLIENT_CHOICES=0
	for side in host client; do
		LINE=$(grep -m 1 -hE "$HARNESS_VERDICT_RE" "$LOGDIR/$side.log")
		if [ "$side" = "host" ]; then
			echo "  $side: ${LINE:-NO VERDICT} leaked=$LEAKED (LEAK_MAX=$LEAK_MAX) coroutines=$COROUTINES"
		else
			echo "  $side: ${LINE:-NO VERDICT}"
		fi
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
		if [ "$side" = "host" ]; then HOST_CHOICES=${N:-0}; else CLIENT_CHOICES=${N:-0}; fi
	done
	if [ "$FAIL" -eq 0 ]; then
		if [ $((HOST_CHOICES + CLIENT_CHOICES)) -ne "$GAMES" ]; then
			echo "  coin flips: $((HOST_CHOICES + CLIENT_CHOICES)) first-player choices for $GAMES games"
			FAIL=1
		elif [ "$GAMES" -ge 2 ] && { [ "$HOST_CHOICES" -eq 0 ] || [ "$CLIENT_CHOICES" -eq 0 ]; }; then
			echo "  coin flips: the host chose $HOST_CHOICES, the client $CLIENT_CHOICES — one branch never ran"
			FAIL=1
		fi
	fi

	# Each changed rematch deck (`rematch deck: seat S match M 'name' cards=T`)
	# must be the deck the host starts seat S with in match M
	# (`match M seat S starts with 'name' cards=T`).
	local want_changes=0 changes=0 line seat match deck
	[ "$REMATCHES" -ge 1 ] && want_changes=$((want_changes + 1)) # the client's, rematch 1
	[ "$REMATCHES" -ge 2 ] && want_changes=$((want_changes + 1)) # the host's, rematch 2
	while IFS= read -r line; do
		changes=$((changes + 1))
		seat=$(echo "$line" | sed -n 's/.*rematch deck: seat \([0-9]*\) match .*/\1/p')
		match=$(echo "$line" | sed -n 's/.*rematch deck: seat [0-9]* match \([0-9]*\) .*/\1/p')
		deck=${line#*rematch deck: seat $seat match $match }
		if grep -qF "match $match seat $seat starts with $deck" "$LOGDIR/host.log"; then
			echo "  deck change: seat $seat starts match $match with $deck"
		else
			echo "  deck change: seat $seat changed to $deck, but the host starts match $match with:"
			grep -h "match $match seat $seat starts with" "$LOGDIR/host.log" | sed 's/^/    /'
			FAIL=1
		fi
	done < <(grep -h "rematch deck: seat" "$LOGDIR/host.log" "$LOGDIR/client.log")
	if [ "$changes" -ne "$want_changes" ]; then
		echo "  deck change: $changes rematch decks changed, want $want_changes"
		FAIL=1
	fi

	if [ "$LEAKED" = "?" ]; then
		echo "  leaks: the host had not exited 30s after its verdict"
		FAIL=1
	elif [ "$LEAKED" -gt "$LEAK_MAX" ]; then
		echo "  leaks: the host leaked $LEAKED instances besides suspended coroutines at exit (a match not torn down?), LEAK_MAX=$LEAK_MAX"
		grep -h "^Leaked instance:" "$LOGDIR/host.log" | grep -v "GDScriptFunctionState:" | head -10 | sed 's/^/    /'
		FAIL=1
	fi

	harness_log_errors "$LOGDIR" "listen host, $GAMES games" "logs + shots" || FAIL=1
	[ "$FAIL" -eq 0 ] && echo "LISTEN PASS" || echo "LISTEN FAIL"
	exit $FAIL
}
main "$@"; exit $?
