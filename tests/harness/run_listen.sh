#!/bin/bash
# HEADFUL listen-server leg: no dedicated server. A real GameBoard is the
# host (OnlinePilot --create --listen: LanLobby host, Mode.HOST, the engine
# runs in its GameBoard) and a real client GameBoard joins it directly
# (OnlinePilot --join --listen, Mode.CLIENT). Both are driven through the
# UI; they play full games and the rematches, then the runner greps every
# log.
#
# Usage: ./tests/harness/run_listen.sh [rematches] [godot_binary] [drill]
#   rematches  default 2 — the fewest that reach both host rematch starts
#              (the client asks first, then the host; and the reverse) and
#              both rematch-with-deck directions.
#   drill      drop — one match, in which the client's process dies (with
#              LEAVER=host the host's). The side left must read the
#              disconnect's end panel with no Rematch; a host left alone must
#              have saved one replay, which plays to its end in the replay
#              viewer with the host as winner; a client left alone saves none
#              (hunterdurbin/godzilla-sim-issue-tracker#396). `rematches` is
#              ignored, and the contract below is replaced by these checks,
#              the host's leak count (when it is the side left) and the log
#              greps. LAN only.
#              load-drop — one match, in which the client's process dies in
#              place of loading its board (needs FREEZE_CLIENT_S). The host
#              must get to the end panel with no first player chosen: by
#              itself on LAN, where no replay is saved, and by claiming the
#              win over a relay.
#              load-return — the client's link drops while its board loads
#              (needs FREEZE_CLIENT_S and RELAY_DIR); it reconnects and the
#              games are played.
#              load-rejoin — as load-drop over a relay (needs FREEZE_CLIENT_S
#              and RELAY_DIR), then a new client process joins by the room
#              code and the games are played. The lost process logs to
#              client_lost.log.
#              link-return — mid-match, twice: right after an action the
#              client's process stands still for 3 s, then its link closes
#              with all the host sent meanwhile unread; its board reconnects
#              and the games are played (needs RELAY_DIR;
#              hunterdurbin/godzilla-sim-issue-tracker#448).
#              rejoin — as load-rejoin, with the client's process dying after its
#              first action (needs RELAY_DIR). The host chooses first, so that
#              the choice is counted.
#              choice-rejoin — the same, with the client's process dying while
#              the first player is chosen: its own choice, or with
#              FIRST_CHOOSER=host the host's, made once the client is back.
#              The new process must get the choice, or the wait
#              (hunterdurbin/godzilla-sim-issue-tracker#420).
# LEAVER=host: the host presses Main Menu first after the last match
#   (default: the client). Either way the client must end with every match's
#   replay, saved after the last rematch, and the leaver must not have left
#   because nothing came for 2 s.
# PILOT_LANGS=<host>,<client> (each en or ja): the pilots play in these
#   languages, a client that rejoins in the client's, and one FAILs when a
#   prompt it was shown reads in another, or (without a drill) when it read none
#   (hunterdurbin/godzilla-sim-issue-tracker#403).
# FREEZE_CLIENT_S=S: the client's main thread stops for S seconds right after
#   it sent its deck, so the host opens its board long before the client's
#   loads; the host must wait for it
#   (hunterdurbin/godzilla-sim-issue-tracker#397).
# FIRST_CHOOSER=host: the host wins match 1's coin flip (default: the client);
#   the matches after it alternate.
# RELAY_DIR=<dir>: over a WebSocket relay instead of LAN, a private room
#   through OnlineLobby. <dir> is a checkout of the relay server (its own
#   repo): `node <dir>/server.js` runs on $PORT (TCP) for this run.
# PUBLIC_ROOM=1: with RELAY_DIR, a public room through PublicLobby; the client
#   joins it from the room list, and one that rejoins does it by RETURN_BY=menu.
# RETURN_BY=menu: the client of a *rejoin drill keeps its settings in
#   $LOGDIR/client_settings.cfg, and the new process presses the main menu's
#   Reconnect (default: it joins by the room code). load-rejoin's client then
#   dies once it has read the start, while its board loads
#   (hunterdurbin/godzilla-sim-issue-tracker#419).
# Port: $PORT if set (a UDP port: ENet), else the first free one from 12091.
# Logs: $LOGDIR if set, else a fresh /tmp/godzilla_listen.XXXXXX. Only the
# processes this run starts are killed (tests/harness/lib.sh).
# Leaks: the host runs with --verbose; LEAKED above $LEAK_MAX (default 0)
# fails the run, COROUTINES is reported only (what each counts:
# harness_count_leaks in lib.sh, shared with .claude/skills/verify/leak_check.sh).
#
# Pass contract: both pilots print `[Pilot <role>] PASS (matches=R+1 ...)`
# before $TIMEOUT_S (default 900), each side logs R `rematch executing`
# lines, the coin flips add up (one first-player choice per match, by
# whichever side won it) and with 2+ games both sides chose (the host seeds
# each flip), every changed rematch deck is the deck its seat starts the
# next match with on the host, both sides end with the same log of the last
# match, the host exits leaking at most $LEAK_MAX
# instances besides suspended coroutines, no log has DESYNC or SCRIPT ERROR, and the runner ends with
# `LISTEN PASS` (else `LISTEN FAIL`).
# On macOS the run holds `caffeinate -dimsu` (why: harness_keep_awake in tests/harness/lib.sh).

set -u

main() {
	# The host leaked more than LEAK_MAX: say so, with the instances.
	listen_host_leaked() {
		lid_leak_check "$LOGDIR/host.log" '^Leaked instance: GDScriptFunctionState:'
		if [ "$LID_RERUN" = 1 ]; then
			echo "  leaks: the host leaked $LEAKED sound objects with the lid closed: run it again with the lid open, LEAK_MAX=$LEAK_MAX"
		else
			echo "  leaks: the host leaked $LEAKED instances besides suspended coroutines at exit (a match not torn down?), LEAK_MAX=$LEAK_MAX"
		fi
		[ -z "$LID_LINE" ] || echo "$LID_LINE"
		harness_print_leaks "$LOGDIR/host.log"
		FAIL=1
	}

	# The drop drill's checks, in place of a full run's; ends the run.
	drop_verdict() {
		local side line left=host saves
		[ "${LEAVER:-client}" = "host" ] && left=client
		for side in host client; do
			line=$(grep -m 1 -hE "$HARNESS_VERDICT_RE" "$LOGDIR/$side.log")
			echo "  $side: ${line:-NO VERDICT}"
			echo "$line" | grep -q "] PASS" || FAIL=1
		done
		grep -h "drill: \(end panel\|replay stepped\)" "$LOGDIR/$left.log" | sed 's/^/  /'
		grep -q "drill: end panel reads" "$LOGDIR/$left.log" || { echo "  the $left never showed its end panel"; FAIL=1; }
		saves=$(cat "$LOGDIR/host.log" "$LOGDIR/client.log" | grep -cE "\[Replay\] (Saved to|Client saved)")
		echo "  replays saved: $saves"
		if [ "$left" = "host" ]; then
			[ "$saves" -eq 1 ] || FAIL=1
			if harness_wait_exit "$HOST_PID" 30; then
				harness_count_leaks "$LOGDIR/host.log"
				echo "  leaked=$LEAKED (LEAK_MAX=$LEAK_MAX) coroutines=$COROUTINES"
				[ "$LEAKED" -le "$LEAK_MAX" ] || listen_host_leaked
			else
				echo "  leaks: the host had not exited 30s after its verdict"
				HARNESS_TIMED_OUT=1
				FAIL=1
			fi
		else
			[ "$saves" -eq 0 ] || FAIL=1
		fi
		harness_log_errors "$LOGDIR" "listen host, drill=drop" "logs + shots" || FAIL=1
		[ "$FAIL" -eq 0 ] && echo "LISTEN PASS" || echo "LISTEN FAIL"
		exit $FAIL
	}

	cd "$(dirname "$0")/../.." || exit 1
	source tests/harness/lib.sh
	agent_user_dir_ensure . || exit 1
	REMATCHES="${1:-2}"
	GODOT="${2:-godot}"
	DRILL="${3:-}"
	SEED="${SEED:-11}"
	TIMEOUT_S="${TIMEOUT_S:-900}"
	LEAK_MAX="${LEAK_MAX:-0}"
	FREEZE_CLIENT_S="${FREEZE_CLIENT_S:-}"
	RELAY_DIR="${RELAY_DIR:-}"
	RETURN_BY="${RETURN_BY:-}"
	if [ -n "${PUBLIC_ROOM:-}" ]; then
		[ -n "$RELAY_DIR" ] || { echo "FAIL: PUBLIC_ROOM needs RELAY_DIR" >&2; exit 1; }
		RETURN_BY=menu
	fi
	case "$DRILL" in
		"") ;;
		drop)
			REMATCHES=0
			[ -z "$RELAY_DIR" ] || { echo "FAIL: the drop drill is LAN only: unset RELAY_DIR" >&2; exit 1; }
			;;
		load-drop) REMATCHES=0 ;;
		load-return|load-rejoin|link-return|rejoin|choice-rejoin)
			[ -n "$RELAY_DIR" ] || { echo "FAIL: the $DRILL drill needs RELAY_DIR" >&2; exit 1; }
			[ "$DRILL" = "rejoin" ] && FIRST_CHOOSER=host
			;;
		*) echo "FAIL: unknown drill: $DRILL" >&2; exit 1 ;;
	esac
	if [[ "$DRILL" == load-* ]] && [ -z "$FREEZE_CLIENT_S" ]; then
		echo "FAIL: the $DRILL drill needs FREEZE_CLIENT_S" >&2
		exit 1
	fi
	if [ -n "$RELAY_DIR" ]; then harness_port 12091 tcp || exit 1; else harness_port 12091 udp || exit 1; fi
	LOGDIR="${LOGDIR:-$(mktemp -d /tmp/godzilla_listen.XXXXXX)}"
	mkdir -p "$LOGDIR" || exit 1
	FAIL=0
	GAMES=$((REMATCHES + 1))
	trap harness_cleanup EXIT
	harness_keep_awake

	PILOT_FLAGS=(--listen --port="$PORT" --seed="$SEED" --rematches="$REMATCHES")
	[ "${LEAVER:-client}" = "host" ] && PILOT_FLAGS+=(--creator-leaves)
	# RELAY_DIR's relay server on $PORT, logging to $LOGDIR/relay.log.
	listen_start_relay() {
		RELAY_PORT="$PORT" node "$RELAY_DIR/server.js" > "$LOGDIR/relay.log" 2>&1 &
		harness_track $!
		local waited=0
		while ! grep -q "listening on port" "$LOGDIR/relay.log"; do
			if [ "$waited" -ge 50 ]; then
				echo "FAIL: the relay did not start" >&2
				cat "$LOGDIR/relay.log" >&2
				return 1
			fi
			sleep 0.2
			waited=$((waited + 1))
		done
	}

	[ -n "$FREEZE_CLIENT_S" ] && PILOT_FLAGS+=(--freeze="$FREEZE_CLIENT_S")
	[ -n "${FIRST_CHOOSER:-}" ] && PILOT_FLAGS+=(--first-chooser="$FIRST_CHOOSER")
	[ -n "$DRILL" ] && PILOT_FLAGS+=(--drill="$DRILL")
	[ -n "${PUBLIC_ROOM:-}" ] && PILOT_FLAGS+=(--public-room)
	local client_flags=() back_by=()
	if [ "$RETURN_BY" = "menu" ] && [[ "$DRILL" == *rejoin ]]; then
		client_flags=(--settings="$LOGDIR/client_settings.cfg")
		back_by=(--reconnect)
	fi
	if [ -n "$RELAY_DIR" ]; then
		PILOT_FLAGS+=(--relay-port="$PORT" --codefile="$LOGDIR/code")
		listen_start_relay || exit 1
	fi
	echo "listen host on port $PORT, $GAMES games (logs: $LOGDIR)${RELAY_DIR:+, over a relay}${PUBLIC_ROOM:+, public room}${FREEZE_CLIENT_S:+, client frozen ${FREEZE_CLIENT_S}s}${FIRST_CHOOSER:+, $FIRST_CHOOSER chooses first}${DRILL:+, drill $DRILL}"

	# Both pilots give the focus back to the app in front now (tests/headful_launch.sh).
	export HEADFUL_RESTORE_APP="$(tests/headful_launch.sh --frontmost)"
	tests/headful_launch.sh "$GODOT" --verbose --path . tests/harness/OnlinePilot.tscn -- --create "${PILOT_FLAGS[@]}" ${PILOT_LANGS:+--lang="${PILOT_LANGS%,*}"} --shots="$LOGDIR/shots_host" > "$LOGDIR/host.log" 2>&1 &
	HOST_PID=$!
	harness_track "$HOST_PID"

	# The joiner's ENet connect gives up if nobody listens yet: wait for the host.
	local waited=0
	while ! grep -q "lobby: hosting on" "$LOGDIR/host.log"; do
		if grep -qE "$HARNESS_VERDICT_RE" "$LOGDIR/host.log" || [ "$waited" -ge 60 ]; then
			echo "FAIL: the host never started hosting" >&2
			tail -20 "$LOGDIR/host.log"
			[ "$waited" -ge 60 ] && lid_timeout_line
			echo "LISTEN FAIL"
			exit 1
		fi
		sleep 1
		waited=$((waited + 1))
	done

	tests/headful_launch.sh "$GODOT" --path . tests/harness/OnlinePilot.tscn -- --join "${PILOT_FLAGS[@]}" ${client_flags[@]+"${client_flags[@]}"} ${PILOT_LANGS:+--lang="${PILOT_LANGS#*,}"} --shots="$LOGDIR/shots_client" > "$LOGDIR/client.log" 2>&1 &
	harness_track $!

	# The client's process dies: a new one comes back by the room code, or by
	# the main menu's Reconnect.
	if [[ "$DRILL" == *rejoin ]]; then
		harness_wait_verdicts 120 "$LOGDIR/client.log" || FAIL=1
		mv "$LOGDIR/client.log" "$LOGDIR/client_lost.log"
		grep -h "drill: " "$LOGDIR/client_lost.log" | sed 's/^/  lost: /'
		# It never got to die: no new client, and nothing left to wait for.
		if ! grep -q "] PASS (drill: " "$LOGDIR/client_lost.log"; then
			echo "  drill: the client to be lost did not die as planned"
			grep -m 1 -hE "$HARNESS_VERDICT_RE" "$LOGDIR/host.log" | sed 's/^/  host: /'
			harness_log_errors "$LOGDIR" "listen host, $DRILL" "logs + shots"
			echo "LISTEN FAIL"
			exit 1
		fi
		local flag back_flags=()
		for flag in "${PILOT_FLAGS[@]}"; do
			case "$flag" in --drill=*|--freeze=*) ;; *) back_flags+=("$flag") ;; esac
		done
		tests/headful_launch.sh "$GODOT" --path . tests/harness/OnlinePilot.tscn -- --join "${back_flags[@]}" ${client_flags[@]+"${client_flags[@]}"} ${back_by[@]+"${back_by[@]}"} ${PILOT_LANGS:+--lang="${PILOT_LANGS#*,}"} --shots="$LOGDIR/shots_client" > "$LOGDIR/client.log" 2>&1 &
		harness_track $!
	fi

	harness_wait_verdicts "$TIMEOUT_S" "$LOGDIR/host.log" "$LOGDIR/client.log" || FAIL=1

	[ "$DRILL" = "drop" ] && drop_verdict
	[ -n "$DRILL" ] && { grep -h "drill: " "$LOGDIR/client.log" | sed 's/^/  /'; }
	if [ -n "$FREEZE_CLIENT_S" ] && ! cat "$LOGDIR"/client*.log | grep -q "lobby: frozen"; then
		echo "  freeze: the client never froze"
		FAIL=1
	fi
	if [ "$DRILL" = "load-return" ] && ! grep -q "drill: dropping the link" "$LOGDIR/client.log"; then
		echo "  drill: the client's link never dropped"
		FAIL=1
	fi

	if [ "$DRILL" = "choice-rejoin" ]; then
		local pending=chooses
		[ "${FIRST_CHOOSER:-}" = "host" ] && pending=waits
		if ! grep -q "first player: this board $pending" "$LOGDIR/client.log"; then
			echo "  drill: the returning client's board never showed that it $pending"
			FAIL=1
		fi
	fi

	if [ "$DRILL" = "load-drop" ]; then
		LINE=$(grep -m 1 -hE "$HARNESS_VERDICT_RE" "$LOGDIR/host.log")
		echo "  host: ${LINE:-NO VERDICT}"
		echo "$LINE" | grep -q "] PASS (matches=1 actions=0 .*first_player_choices=0 " || FAIL=1
		if [ -z "$RELAY_DIR" ]; then
			grep -h "drill: end panel reads" "$LOGDIR/host.log" | sed 's/^/  /'
			SAVES=$(grep -cE "\[Replay\] Saved to" "$LOGDIR/host.log")
			echo "  replays saved: $SAVES"
			[ "$SAVES" -eq 0 ] || FAIL=1
			grep -q "drill: end panel reads" "$LOGDIR/host.log" || { echo "  the host never showed its end panel"; FAIL=1; }
		fi
		harness_log_errors "$LOGDIR" "listen host, $DRILL" "logs + shots" || FAIL=1
		[ "$FAIL" -eq 0 ] && echo "LISTEN PASS" || echo "LISTEN FAIL"
		exit $FAIL
	fi

	# The leak report is the host's last output, at exit.
	if harness_wait_exit "$HOST_PID" 30; then
		harness_count_leaks "$LOGDIR/host.log"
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

	# The replays: none before the last rematch, one per match after it.
	local early saved waited_ms
	saved=$(grep -c "Client saved replay" "$LOGDIR/client.log")
	early=$(awk '/rematch executing/ { n += seen; seen = 0 } /Client saved replay/ { seen++ } END { print n + 0 }' "$LOGDIR/client.log")
	waited_ms=$(sed -n 's/.*Left after waiting \([0-9]*\) ms.*/\1/p' "$LOGDIR/${LEAVER:-client}.log")
	echo "  replays: the client saved $saved, $early of them before the last rematch; the ${LEAVER:-client} left after ${waited_ms:-?} ms"
	if [ "$saved" -ne "$GAMES" ] || [ "$early" -ne 0 ]; then
		echo "  replays: want $GAMES, none before the last rematch"
		FAIL=1
	fi
	if [ -z "$waited_ms" ] || [ "$waited_ms" -ge 1900 ]; then
		echo "  replays: the ${LEAVER:-client}'s wait was not ended by the handover"
		FAIL=1
	fi

	if [ "$LEAKED" = "?" ]; then
		echo "  leaks: the host had not exited 30s after its verdict"
		HARNESS_TIMED_OUT=1
		FAIL=1
	elif [ "$LEAKED" -gt "$LEAK_MAX" ]; then
		listen_host_leaked
	fi

	harness_compare_match_logs "$LOGDIR/shots_host/match_log.txt" "$LOGDIR/shots_client/match_log.txt" || FAIL=1
	if [ "$DRILL" = "link-return" ] && [ "$(grep -c "drill: the link drops" "$LOGDIR/client.log")" -ne 2 ]; then
		echo "  drill: the client's link did not drop twice"
		FAIL=1
	fi

	harness_log_errors "$LOGDIR" "listen host, $GAMES games" "logs + shots" || FAIL=1
	[ "$FAIL" -eq 0 ] && echo "LISTEN PASS" || echo "LISTEN FAIL"
	exit $FAIL
}
main "$@"; exit $?
