#!/bin/bash
# Self-test of the All Together sim tooling (tests/sim/README.md
# § All Together): run_all_together_sim.sh and all_together_report.py against
# a fake Godot that prints canned runner logs — clean, with errors, a hang,
# a fatal, a wedge after [SimATDone]. No import, no games; takes seconds.
#
# Usage: ./tests/sim/test_all_together_sim.sh
# Exit 0 when every case passes; prints FAIL lines and exits 1 otherwise.
set -u

main() {
	REPO="$(cd "$(dirname "$0")/../.." && pwd)"
	T="$(mktemp -d "${TMPDIR:-/tmp}/at_sim_test.XXXXXX")"
	trap 'rm -rf "$T"' EXIT
	FAILS=0
	fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }

	# The fake Godot prints $T/canned (what a case wrote) and, unless the
	# case sets WEDGE=1, exits; it records its arguments in $T/args.
	cat > "$T/godot" <<EOF
#!/bin/bash
echo "\$@" > "$T/args"
cat "$T/canned"
[ "\${WEDGE:-0}" = 1 ] && sleep 600
exit 0
EOF
	chmod +x "$T/godot"

	# run <label> <want exit> <want text> [wrapper args...]: canned log in $T/canned.
	run() {
		local label="$1" want="$2" text="$3" out code
		shift 3
		out="$(SIM_AT_LOG="$T/log" SIM_AT_TIMEOUT="${TIMEOUT:-20}" bash "$REPO/tests/sim/run_all_together_sim.sh" "$T/godot" "$@" 2>&1)"
		code=$?
		[ "$code" -eq "$want" ] || fail "$label: exit $code, want $want"$'\n'"$out"
		echo "$out" | grep -q -e "$text" || fail "$label: no \"$text\""$'\n'"$out"
	}

	cat > "$T/canned" <<'EOF'
[SimDeck] p1 /x/a.deck
[SimATGame] game=1 seed=5 seats=4 first=p3
[SimATResult] game=1 winner=p2 win_type=invasion turns=20 first=p3 zones=3,8,2,1 reason=STR_LOG_REASON_INVASION_VICTORY
[SimATGame] game=2 seed=6 seats=4 first=p1
[SimATResult] game=2 winner=p4 win_type=counter-point turns=31 first=p1 zones=3,8,2,1 reason=STR_LOG_REASON_COUNTER_POINT_VICTORY
[SimATSummary] games=2 seats=4 wins: p1=0 p2=1 p3=0 p4=1 | win types: counter-point=1 invasion=1 | avg turns: 25.5
[SimATDone]
EOF
	run clean 0 "games finished: 2 | winners: {'p2': 1, 'p4': 1}" --seats 4 --games 2
	grep -q -e '--table=all-together --seats=4 --games=2' "$T/args" || fail "clean: runner args: $(cat "$T/args")"

	run passthrough 0 "3 seats, 2 games" --seats 3 --games 2 --decks=a,b --seed=7
	grep -q -e '--seats=3 --games=2 --decks=a,b --seed=7' "$T/args" || fail "passthrough: runner args: $(cat "$T/args")"

	# Errors in a game: counted per game, sourced from the at: / backtrace lines.
	cat > "$T/canned" <<'EOF'
[SimATGame] game=1 seed=5 seats=4 first=p3
ERROR: GameState.get_opponent: no single opponent
   at: push_error (core/variant/variant_utility.cpp:1024)
   GDScript backtrace (most recent call first):
       [0] get_opponent (res://scripts/core/game_state.gd:95)
       [1] caller_a (res://lib/x.gd:3)
       [2] caller_b (res://lib/y.gd:4)
SCRIPT ERROR: Invalid access
          at: Foo.bar (res://lib/foo.gd:7)
[SimATResult] game=1 winner=p2 win_type=invasion turns=20 first=p3 zones=3,8,2,1 reason=STR_LOG_REASON_INVASION_VICTORY
[SimATDone]
EOF
	run errors 1 "1 x GameState.get_opponent" --games 1
	run errors_total 1 "errors: 2" --games 1
	run errors_source 1 "get_opponent (game_state.gd:95) < caller_a (x.gd:3) < caller_b (y.gd:4)" --games 1

	# A game that started and never finished: hang; a wedged run is killed.
	cat > "$T/canned" <<'EOF'
[SimATGame] game=1 seed=5 seats=4 first=p3
EOF
	TIMEOUT=4 WEDGE=1 run hang 1 "hang" --games 1
	TIMEOUT=4 WEDGE=1 run timeout 1 "TIMEOUT after 4s" --games 1

	# The runner's own guards: both end the game and are reported.
	cat > "$T/canned" <<'EOF'
[SimATGame] game=1 seed=5 seats=4 first=p3
[SimATResult] game=1 winner=none win_type=hang turns=9 first=p3 zones=1,1,1,1 reason=wall-clock-timeout
[SimATDone]
EOF
	run runner_hang 1 "hang" --games 1

	# Fewer games than asked is incomplete; a fatal is shown.
	cat > "$T/canned" <<'EOF'
[SimATGame] game=1 seed=5 seats=4 first=p3
[SimATResult] game=1 winner=p1 win_type=invasion turns=9 first=p3 zones=1,1,1,1 reason=r
[SimATDone]
EOF
	run incomplete 1 "INCOMPLETE: 1 of 3" --games 3
	printf '[SimFatal] deck1 "x" names no .deck file\n' > "$T/canned"
	run fatal 1 "FATAL: deck1" --games 1

	if [ "$FAILS" -gt 0 ]; then
		echo "test_all_together_sim: $FAILS failure(s)"
		exit 1
	fi
	echo "test_all_together_sim: all cases pass"
}
main "$@"; exit $?
