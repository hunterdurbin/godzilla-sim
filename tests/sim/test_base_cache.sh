#!/bin/bash
# Self-test of run_sim_diff.sh's base-run cache (tests/sim/README.md
# § Base cache), against a fake Godot that prints runner-shaped logs in
# milliseconds — no import, no real games. Takes about a minute (each
# run_sim_diff.sh call polls its sims every 5 s).
#
# Usage: ./tests/sim/test_base_cache.sh
# Exit 0 when every case passes; prints FAIL lines and exits 1 otherwise.
set -u

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/simcache_test.XXXXXX")"
CACHE="$T/cache"
CALLS="$T/calls"
FAILS=0
WORKS=()
export SIM_CACHE_DIR="$CACHE" SIM_TRACE_MAX=0 FAKE_GODOT_CALLS="$CALLS"
export SIM_DECKLIST_DIR="$T/decklists"
mkdir -p "$SIM_DECKLIST_DIR"
printf 'monster deck A\n' > "$T/deckA.deck"
printf 'monster deck B\n' > "$T/deckB.deck"
printf 'named deck\n' > "$SIM_DECKLIST_DIR/Named.deck"

# Fake Godot: --import exits at once; a sim run logs its worktree to
# $FAKE_GODOT_CALLS and prints [SimTurn]/[SimResult] lines that depend on
# the seed, the matchup and the deck files' contents (so a changed deck
# changes the output), the snapshot path of each deck (real logs can carry
# it), then the closing [SimEvents]/[SimPassives]/[SimEffects] lines.
# FAKE_GODOT_SHORT=1 stops one game short (a run that died mid-way).
cat > "$T/godot" <<'FAKE'
#!/bin/bash
dir=""; prev=""; games=0; seed=0; p1=""; p2=""; d1=""; d2=""; only=""
for a in "$@"; do
	[ "$prev" = "--path" ] && dir="$a"
	prev="$a"
	case "$a" in
		--import) exit 0 ;;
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
deck_sum() {
	case "$1" in
		@/*) cksum < "${1#@}" | cut -d' ' -f1 ;;
		*) cksum < "$SIM_DECKLIST_DIR/$1.deck" | cut -d' ' -f1 ;;
	esac
}
h=$(( ($(deck_sum "$d1") + $(deck_sum "$d2") + ${#p1} * 7 + ${#p2}) % 97 ))
echo "=== Bot Simulation Starting ($games games, seed=$seed) ==="
echo "P1: $p1 ($d1)  |  P2: $p2 ($d2)"
[ "${FAKE_GODOT_SHORT:-0}" = 1 ] && games=$((games - 1))
first=1
[ -n "$only" ] && { first="$only"; games="$only"; }
for g in $(seq "$first" "$games"); do
	echo "[SimTurn] game=$g t=1 active=p1 | h=$h"
	echo "[SimResult] game=$g winner=$(( (seed + g + h) % 2 )) turns=$(( (seed + h) % 9 + 3 )) p1z=1 p2z=2 reason=invade"
done
echo "[SimEvents] monster_countered=$h"
echo "[SimPassives] "
echo "[SimEffects] "
FAKE
chmod +x "$T/godot"

fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }
base_calls() { grep -c '/base$' "$CALLS" 2>/dev/null || true; }
entries() { find "$CACHE" -name '*.log' 2>/dev/null | wc -l | tr -d ' '; }
# <label> [run_sim_diff args after <godot>...]: runs it, sets OUT / WORK.
run() {
	local label="$1"
	shift
	: > "$CALLS"
	OUT="$T/$label.out"
	"$REPO/tests/sim/run_sim_diff.sh" "$T/godot" HEAD "$@" > "$OUT" 2>&1
	WORK="$(sed -n 's|^Logs: \(.*\)/<P1>-<P2>/.*|\1|p' "$OUT")"
	WORKS+=("$WORK")
	[ -n "$WORK" ] || fail "$label: no Logs: line"$'\n'"$(cat "$OUT")"
}
# A base log with its run's $WORK path masked, to compare across runs.
masked() { sed "s|$2|WORK|g" "$1"; }

PAIR="@$T/deckA.deck|@$T/deckB.deck"
# A repo-relative deck resolves into the run's snapshot ($WORK/head), so its
# path in the log differs per run: the cache must mask and restore it.
REL_PAIR="@tests/sim/decks/cov_biollante_discard_return.deck|@$T/deckB.deck"

# 1. Cold cache: base runs once and is stored.
run cold 3 HARD HARD --pair "$REL_PAIR"
COLD_WORK="$WORK"
[ "$(base_calls)" -eq 1 ] || fail "cold: base ran $(base_calls) times, want 1"
[ "$(entries)" -eq 1 ] || fail "cold: $(entries) cache entries, want 1"
grep -q '^STATUS: 0' "$OUT" || fail "cold: not STATUS 0: $(tail -1 "$OUT")"

# 2. Warm: the same args replay no base game and import no base tree;
#    the restored log is byte-identical to the cold one (its own $WORK).
run warm 3 HARD HARD --pair "$REL_PAIR"
[ "$(base_calls)" -eq 0 ] || fail "warm: base ran $(base_calls) times, want 0"
[ -d "$WORK/base" ] && fail "warm: base worktree was created"
grep -q '^Base cache: 1 hit' "$OUT" || fail "warm: no 'Base cache: 1 hit' line: $(grep '^Base cache' "$OUT")"
grep -q 'base .*(cached)' "$OUT" || fail "warm: base summary not marked (cached)"
cmp -s <(masked "$COLD_WORK/HARD-HARD/base1.log" "$COLD_WORK") <(masked "$WORK/HARD-HARD/base1.log" "$WORK") \
	|| fail "warm: restored base log differs from the cold one"
grep -q "$WORK/head" "$WORK/HARD-HARD/base1.log" || fail "warm: restored log does not carry this run's snapshot path"
grep -q '^STATUS: 0' "$OUT" || fail "warm: not STATUS 0"

# 3. --no-cache replays the base, byte-identical, and leaves the cache alone.
run nocache 3 HARD HARD --pair "$REL_PAIR" --no-cache
[ "$(base_calls)" -eq 1 ] || fail "--no-cache: base ran $(base_calls) times, want 1"
cmp -s <(masked "$COLD_WORK/HARD-HARD/base1.log" "$COLD_WORK") <(masked "$WORK/HARD-HARD/base1.log" "$WORK") \
	|| fail "--no-cache: base log differs from the cached one"
cmp -s "$COLD_WORK/HARD-HARD/base1.res" "$WORK/HARD-HARD/base1.res" || fail "--no-cache: [SimResult] lines differ"
grep -q '^Base cache: off' "$OUT" || fail "--no-cache: no 'Base cache: off' line"
[ "$(entries)" -eq 1 ] || fail "--no-cache: wrote to the cache"

# 4. Every key input misses: games, seed, matchup, deck contents
#    (a deck file and a named deck): each run differs from the stored
#    "stored" run in one input only.
run stored 3 HARD HARD --pair "$PAIR"
[ "$(base_calls)" -eq 1 ] || fail "stored: base ran $(base_calls) times, want 1"
run games 4 HARD HARD --pair "$PAIR"
[ "$(base_calls)" -eq 1 ] || fail "games changed: base ran $(base_calls) times, want 1"
run seed 3 HARD HARD "x" "y" 7 --pair "$PAIR"
[ "$(base_calls)" -eq 1 ] || fail "seed changed: base ran $(base_calls) times, want 1"
run bots 3 HARD KAIJU --pair "$PAIR"
[ "$(base_calls)" -eq 1 ] || fail "matchup changed: base ran $(base_calls) times, want 1"
printf 'monster deck A, edited\n' > "$T/deckA.deck"
run deck 3 HARD HARD --pair "$PAIR"
[ "$(base_calls)" -eq 1 ] || fail "deck contents changed: base ran $(base_calls) times, want 1"
run named 3 HARD HARD --pair "Named|@$T/deckB.deck"
[ "$(base_calls)" -eq 1 ] || fail "named deck cold: base ran $(base_calls) times, want 1"
printf 'named deck, edited\n' > "$SIM_DECKLIST_DIR/Named.deck"
run named2 3 HARD HARD --pair "Named|@$T/deckB.deck"
[ "$(base_calls)" -eq 1 ] || fail "named deck edited: base ran $(base_calls) times, want 1"

# 5. A base run that came up short is not stored.
before="$(entries)"
FAKE_GODOT_SHORT=1 run short 3 HARD HARD "x" "y" 99 --pair "$PAIR"
[ "$(entries)" -eq "$before" ] || fail "short run: stored an incomplete base log"

# 6. Seed 0 is a random seed: never cached.
run seed0 3 HARD HARD "x" "y" 0 --pair "$PAIR"
[ "$(entries)" -eq "$before" ] || fail "seed 0: stored a base log"
grep -q '^Base cache: off' "$OUT" || fail "seed 0: no 'Base cache: off' line"

# 7. Leftover temp files (a store killed mid-write) never read as entries.
for f in "$CACHE"/.tmp.*; do [ -e "$f" ] && fail "leftover temp file $f"; done
key_log="$(find "$CACHE" -name '*.log' | head -1)"
printf 'half' > "$CACHE/.tmp.killed"

# 8. Parallel --bots matchups: both stored on the cold run, both hit warm.
run par_cold 3 --bots HARD,KAIJU:HARD --pair "$PAIR"
[ "$(base_calls)" -eq 1 ] || fail "--bots cold: base ran $(base_calls) times, want 1 (HARD v HARD is cached)"
run par_warm 3 --bots HARD,KAIJU:HARD --pair "$PAIR"
[ "$(base_calls)" -eq 0 ] || fail "--bots warm: base ran $(base_calls) times, want 0"
grep -q '^Base cache: 2 hit' "$OUT" || fail "--bots warm: $(grep '^Base cache' "$OUT")"
[ -n "$key_log" ] && [ -s "$key_log" ] || fail "cache entry emptied"

rm -rf "$T" "${WORKS[@]}"
if [ "$FAILS" -gt 0 ]; then
	echo "test_base_cache: $FAILS failure(s)"
	exit 1
fi
echo "test_base_cache: all cases pass"
