#!/bin/bash
# Fake Godot for the sim tooling's self-tests (test_base_cache.sh,
# test_sim_verdicts.sh): run_sim_diff.sh drives it in place of the real
# binary and it prints runner-shaped logs in milliseconds — no import, no
# games.
#
# --import exits at once; a sim run logs its worktree to
# $FAKE_GODOT_CALLS and prints [SimTurn]/[SimResult] lines that depend on
# the seed, the matchup and the deck files' contents (so a changed deck
# changes the output), the snapshot path of each deck (real logs can carry
# it), then the closing [SimEvents]/[SimPassives]/[SimEffects] lines.
# FAKE_GODOT_SHORT=1 stops one game short (a run that died mid-way);
# FAKE_GODOT_SCRIPT_ERROR=1 adds a SCRIPT ERROR line.
# FAKE_GODOT_IMPORT_FAIL=base|head fails that worktree's --import (a SCRIPT
# ERROR line, exit 1; tests/import.sh runs it from inside the tree);
# FAKE_GODOT_IMPORT_SLOW=base|head makes that worktree's --import take 4 s;
# FAKE_GODOT_SPLIT=1 shifts the head's games, so every game splits.
# Like the runner, it prints a [SimDeck] line per deck, or a [SimFatal] line
# and exit 1 for a named deck it cannot find (no game);
# FAKE_GODOT_WEDGE=1 then hangs instead of exiting (Godot can wedge at exit).
# FAKE_GODOT_NO_SIMDECK=1 leaves the [SimDeck] lines out (a runner older
# than them; pass --no-cache).
# FAKE_GODOT_HANG=base|head: a run on that side whose deck1 holds
# FAKE_GODOT_HANG_CARD prints no result for its last game and hangs.
# FAKE_GODOT_HANG_REPLAY=base|head: every --only-game run on that side hangs.
# FAKE_GODOT_KILL_PAIR=<bot>: a head run whose P1 is that bot and whose deck1
# holds FAKE_GODOT_HANG_CARD kills the pair's subshell (as an out-of-memory
# kill would) and prints nothing.
# FAKE_GODOT_EFFECTS fills both sides' [SimEffects] (default empty: no
# ability resolved; the base cache key does not see it: pass --no-cache).
# Head-only counts: FAKE_GODOT_HEAD_EVENTS replaces the default
# "log:card_played=5 passive_kind:cannot_move=0" tail of [SimEvents];
# FAKE_GODOT_HEAD_EFFECTS replaces [SimEffects]; FAKE_GODOT_HEAD_P1=<bot>
# limits those two to head runs whose P1 is that bot (one --bots matchup);
# Every run closes with `[SimKaiju] diverged=0`; FAKE_GODOT_HEAD_KAIJU=1
# makes it diverged=1 on head runs (=<bot>: only head runs whose P1 is that
# bot), with no KAIJU_DEBUG line. FAKE_GODOT_BASE_NO_KAIJU=1 drops the base
# runs' [SimKaiju] line (a base older than the count; pass --no-cache);
# FAKE_GODOT_HEAD_KAIJU_DEBUG=1 drops the head runs' [SimKaiju] line and
# prints a KAIJU_DEBUG `[Kaiju] … plan DIVERGED` line instead.
dir=""; prev=""; games=0; seed=0; p1=""; p2=""; d1=""; d2=""; only=""
for a in "$@"; do
	[ "$prev" = "--path" ] && dir="$a"
	prev="$a"
	case "$a" in
		--import)
			case "$(pwd -P)" in
				*/"${FAKE_GODOT_IMPORT_FAIL:-none}") echo "SCRIPT ERROR: fake import failure"; exit 1 ;;
			esac
			case "$(pwd -P)" in
				*/"${FAKE_GODOT_IMPORT_SLOW:-none}") sleep 4 ;;
			esac
			exit 0 ;;
		--games=*) games="${a#*=}" ;;
		--seed=*) seed="${a#*=}" ;;
		--p1=*) p1="${a#*=}" ;;
		--p2=*) p2="${a#*=}" ;;
		--deck1=*) d1="${a#*=}" ;;
		--deck2=*) d2="${a#*=}" ;;
		--only-game=*) only="${a#*=}" ;;
	esac
done
echo "$dir" >> "$FAKE_GODOT_CALLS"
if [ -n "$only" ]; then
	case "$dir" in */"${FAKE_GODOT_HANG_REPLAY:-none}") exec sleep 120 ;; esac
fi
deck_path() {
	case "$1" in
		@/*) [ -f "${1#@}" ] && printf '%s' "${1#@}" ;;
		*) find "$SIM_DECKLIST_DIR" -name "$(printf '%s' "$1" | sed 's/:/-/g').deck" -print -quit ;;
	esac
}
case "$dir" in
	*/head)
		if [ "${FAKE_GODOT_KILL_PAIR:-none}" = "$p1" ] && grep -q "${FAKE_GODOT_HANG_CARD:-none}" "${d1#@}"; then
			kill -9 "$(ps -o ppid= -p "$PPID" | tr -d ' ')" # run_sim's parent: run_pair
			exit 1
		fi ;;
esac
echo "=== Bot Simulation Starting ($games games, seed=$seed) ==="
echo "P1: $p1  |  P2: $p2"
n=0
for d in "$d1" "$d2"; do
	n=$((n + 1))
	if [ -z "$(deck_path "$d")" ]; then
		echo "[SimFatal] deck$n \"$d\" names no .deck file"
		[ "${FAKE_GODOT_WEDGE:-0}" = 1 ] && exec sleep 60
		exit 1
	fi
	[ "${FAKE_GODOT_NO_SIMDECK:-0}" = 1 ] || echo "[SimDeck] p$n $(deck_path "$d")"
done
deck_sum() { cksum < "$(deck_path "$1")" | cut -d' ' -f1; }
h=$(( ($(deck_sum "$d1") + $(deck_sum "$d2") + ${#p1} * 7 + ${#p2}) % 97 ))
case "$dir" in */head) [ "${FAKE_GODOT_SPLIT:-0}" = 1 ] && h=$((h + 1)) ;; esac
[ "${FAKE_GODOT_SHORT:-0}" = 1 ] && games=$((games - 1))
[ "${FAKE_GODOT_SCRIPT_ERROR:-0}" = 1 ] && echo "SCRIPT ERROR: fake"
first=1
[ -n "$only" ] && { first="$only"; games="$only"; }
hang=0
case "$dir" in
	*/"${FAKE_GODOT_HANG:-none}")
		grep -q "${FAKE_GODOT_HANG_CARD:-none}" "$(deck_path "$d1")" && hang=1 && games=$((games - 1)) ;;
esac
for g in $(seq "$first" "$games"); do
	echo "[SimTurn] game=$g t=1 active=p1 | h=$h"
	echo "[SimResult] game=$g winner=$(( (seed + g + h) % 2 )) turns=$(( (seed + h) % 9 + 3 )) p1z=1 p2z=2 reason=invade"
done
[ "$hang" -eq 1 ] && exec sleep 120
events="log:card_played=5 passive_kind:cannot_move=0"
effects="${FAKE_GODOT_EFFECTS:-}"
kaiju="[SimKaiju] diverged=0"
case "$dir" in
	*/head)
		if [ -z "${FAKE_GODOT_HEAD_P1:-}" ] || [ "$FAKE_GODOT_HEAD_P1" = "$p1" ]; then
			events="${FAKE_GODOT_HEAD_EVENTS:-$events}"
			effects="${FAKE_GODOT_HEAD_EFFECTS:-$effects}"
		fi
		case "${FAKE_GODOT_HEAD_KAIJU:-0}" in
			1|"$p1") kaiju="[SimKaiju] diverged=1" ;;
		esac
		if [ "${FAKE_GODOT_HEAD_KAIJU_DEBUG:-0}" = 1 ]; then
			echo "[Kaiju] t3 plan DIVERGED (hash/card mismatch), replanning"
			kaiju=""
		fi ;;
	*) # An older base: no count, only KAIJU's always-on deck-profile line.
		if [ "${FAKE_GODOT_BASE_NO_KAIJU:-0}" = 1 ]; then
			echo "[Kaiju] Deck profile — viability 0.77"
			kaiju=""
		fi ;;
esac
echo "[SimEvents] monster_countered=$h $events"
echo "[SimPassives] "
[ -n "$kaiju" ] && echo "$kaiju"
echo "[SimEffects] $effects"
