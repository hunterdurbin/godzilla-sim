#!/bin/bash
# Self-test of run_sim_diff.sh's base-run cache (tests/sim/README.md
# § Base cache) and of its failed-import handling, against a fake Godot
# that prints runner-shaped logs in milliseconds — no real import, no real
# games. Takes about three minutes (each run_sim_diff.sh call polls its
# sims every 5 s).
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
# decklists.py searches Godot's user decklists dir before $SIM_DECKLIST_DIR:
# point it into $T so the developer's real decks never feed a key.
export XDG_DATA_HOME="$T/xdg" GIT_CONFIG_GLOBAL="${GIT_CONFIG_GLOBAL:-$HOME/.gitconfig}" HOME="$T/home"
mkdir -p "$HOME"
mkdir -p "$SIM_DECKLIST_DIR"
printf 'monster deck A\n' > "$T/deckA.deck"
printf 'monster deck B\n' > "$T/deckB.deck"
printf 'named deck\n' > "$SIM_DECKLIST_DIR/Named.deck"
# "Rush: X" is stored sanitized ("Rush- X.deck", DecklistManager.sanitize_filename)
# in a folder, where DecklistManager finds it by name.
mkdir -p "$SIM_DECKLIST_DIR/Iterations"
printf 'folder deck\n' > "$SIM_DECKLIST_DIR/Iterations/Rush- X.deck"

# Fake Godot: --import exits at once; a sim run logs its worktree to
# $FAKE_GODOT_CALLS and prints [SimTurn]/[SimResult] lines that depend on
# the seed, the matchup and the deck files' contents (so a changed deck
# changes the output), the snapshot path of each deck (real logs can carry
# it), then the closing [SimEvents]/[SimPassives]/[SimEffects] lines.
# FAKE_GODOT_SHORT=1 stops one game short (a run that died mid-way);
# FAKE_GODOT_SCRIPT_ERROR=1 adds a SCRIPT ERROR line.
# FAKE_GODOT_IMPORT_FAIL=base|head fails that worktree's --import (a SCRIPT
# ERROR line, exit 1; tests/import.sh runs it from inside the tree);
# FAKE_GODOT_SPLIT=1 shifts the head's games, so every game splits.
# Like the runner, it prints a [SimDeck] line per deck, or a [SimFatal] line
# and exit 1 for a named deck it cannot find (no game);
# FAKE_GODOT_WEDGE=1 then hangs instead of exiting (Godot can wedge at exit).
cat > "$T/godot" <<'FAKE'
#!/bin/bash
dir=""; prev=""; games=0; seed=0; p1=""; p2=""; d1=""; d2=""; only=""
for a in "$@"; do
	[ "$prev" = "--path" ] && dir="$a"
	prev="$a"
	case "$a" in
		--import)
			case "$(pwd -P)" in
				*/"${FAKE_GODOT_IMPORT_FAIL:-none}") echo "SCRIPT ERROR: fake import failure"; exit 1 ;;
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
deck_path() {
	case "$1" in
		@/*) [ -f "${1#@}" ] && printf '%s' "${1#@}" ;;
		*) find "$SIM_DECKLIST_DIR" -name "$(printf '%s' "$1" | sed 's/:/-/g').deck" | head -1 ;;
	esac
}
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
	echo "[SimDeck] p$n $(deck_path "$d")"
done
deck_sum() { cksum < "$(deck_path "$1")" | cut -d' ' -f1; }
h=$(( ($(deck_sum "$d1") + $(deck_sum "$d2") + ${#p1} * 7 + ${#p2}) % 97 ))
case "$dir" in */head) [ "${FAKE_GODOT_SPLIT:-0}" = 1 ] && h=$((h + 1)) ;; esac
[ "${FAKE_GODOT_SHORT:-0}" = 1 ] && games=$((games - 1))
[ "${FAKE_GODOT_SCRIPT_ERROR:-0}" = 1 ] && echo "SCRIPT ERROR: fake"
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
	WORK="$(sed -n 's|^Logs: \(.*\)/<P1>-<P2>/.*|\1|p; s|^FAIL: .*Import log: \(.*\)/import_.*|\1|p' "$OUT")"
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
run folder 3 HARD HARD --pair "Rush: X|@$T/deckB.deck"
[ "$(base_calls)" -eq 1 ] || fail "folder deck cold: base ran $(base_calls) times, want 1"
run folder_warm 3 HARD HARD --pair "Rush: X|@$T/deckB.deck"
[ "$(base_calls)" -eq 0 ] || fail "folder deck warm: base ran $(base_calls) times, want 0"
printf 'folder deck, edited\n' > "$SIM_DECKLIST_DIR/Iterations/Rush- X.deck"
run folder2 3 HARD HARD --pair "Rush: X|@$T/deckB.deck"
[ "$(base_calls)" -eq 1 ] || fail "sanitized folder deck edited: base ran $(base_calls) times, want 1"

# 5. A base run that came up short is not stored.
before="$(entries)"
FAKE_GODOT_SHORT=1 run short 3 HARD HARD "x" "y" 99 --pair "$PAIR"
[ "$(entries)" -eq "$before" ] || fail "short run: stored an incomplete base log"
# ... nor one with a SCRIPT ERROR (a wedged import, say: a rerun may heal it).
FAKE_GODOT_SCRIPT_ERROR=1 run script_error 3 HARD HARD "x" "y" 98 --pair "$PAIR"
[ "$(entries)" -eq "$before" ] || fail "SCRIPT ERROR run: stored its base log"

# 6. Seed 0 is a random seed: never cached.
run seed0 3 HARD HARD "x" "y" 0 --pair "$PAIR"
[ "$(entries)" -eq "$before" ] || fail "seed 0: stored a base log"
grep -q '^Base cache: off' "$OUT" || fail "seed 0: no 'Base cache: off' line"

# 7. A store prunes entries unused for 30 days and temp files a killed
#    store left behind a day ago; a replay keeps an entry fresh.
for f in "$CACHE"/.tmp.*; do [ -e "$f" ] && fail "leftover temp file $f"; done
key_log="$(find "$CACHE" -name '*.log' | head -1)"
old_log="$CACHE/$(printf '0%.0s' $(seq 64)).log"
printf 'stale' > "$old_log"
printf 'half' > "$CACHE/.tmp.killed"
touch -t 202001010000 "$old_log" "$CACHE/.tmp.killed"
printf 'half' > "$CACHE/.tmp.fresh"

# 8. Parallel --bots matchups: both stored on the cold run, both hit warm.
run par_cold 3 --bots HARD,KAIJU:HARD --pair "$PAIR"
[ "$(base_calls)" -eq 1 ] || fail "--bots cold: base ran $(base_calls) times, want 1 (HARD v HARD is cached)"
run par_warm 3 --bots HARD,KAIJU:HARD --pair "$PAIR"
[ "$(base_calls)" -eq 0 ] || fail "--bots warm: base ran $(base_calls) times, want 0"
grep -q '^Base cache: 2 hit' "$OUT" || fail "--bots warm: $(grep '^Base cache' "$OUT")"
[ -n "$key_log" ] && [ -s "$key_log" ] || fail "cache entry emptied"
[ -e "$old_log" ] && fail "a store kept an entry unused for 30 days"
[ -e "$CACHE/.tmp.killed" ] && fail "a store kept a day-old temp file"
[ -e "$CACHE/.tmp.fresh" ] || fail "a store removed a temp file another run may be writing"

# 9. A failed import fails the run loudly, before any game: the base's
#    (imported up front: --no-cache) and the head's.
FAKE_GODOT_IMPORT_FAIL=base run import_base 3 HARD HARD --pair "$PAIR" --no-cache
[ "$(wc -l < "$CALLS" | tr -d ' ')" -eq 0 ] || fail "base import failed: $(wc -l < "$CALLS" | tr -d ' ') games ran, want 0"
grep -q '^FAIL: .*import.*base' "$OUT" || fail "base import failed: no FAIL line"$'\n'"$(cat "$OUT")"
[ "$(tail -1 "$OUT" | cut -c1-9)" = "STATUS: 1" ] || fail "base import failed: last line '$(tail -1 "$OUT")', want STATUS: 1"
FAKE_GODOT_IMPORT_FAIL=head run import_head 3 HARD HARD --pair "$PAIR"
[ "$(wc -l < "$CALLS" | tr -d ' ')" -eq 0 ] || fail "head import failed: $(wc -l < "$CALLS" | tr -d ' ') games ran, want 0"
grep -q '^FAIL: .*import.*head\|^FAIL: .*working tree' "$OUT" || fail "head import failed: no FAIL line"$'\n'"$(cat "$OUT")"
[ "$(tail -1 "$OUT" | cut -c1-9)" = "STATUS: 1" ] || fail "head import failed: last line '$(tail -1 "$OUT")', want STATUS: 1"

# 10. A base imported late (every main base run cached, a trace replay
#     misses) whose import fails: both parallel matchups report the FAIL —
#     the one that imported it and the one waiting on it (base.failed).
run lazy_cold 3 HARD HARD "x" "y" 77 --bots HARD,KAIJU --pair "$PAIR"
FAKE_GODOT_IMPORT_FAIL=base FAKE_GODOT_SPLIT=1 SIM_TRACE_MAX=1 run lazy 3 HARD HARD "x" "y" 77 --bots HARD,KAIJU --pair "$PAIR"
[ "$(base_calls)" -eq 0 ] || fail "lazy base import failed: base games ran $(base_calls) times, want 0"
for m in HARD-HARD KAIJU-KAIJU; do
	grep -q 'FAIL: .*import.*base' "$WORK/$m.out" || fail "lazy base import failed: $m report has no FAIL line"$'\n'"$(cat "$WORK/$m.out")"
	# ... in place of the trace comparison, not above a bogus one.
	grep -q 'TRACE game=' "$WORK/$m.out" && fail "lazy base import failed: $m compared a trace against the failed base"
done
[ "$(tail -1 "$OUT" | cut -c1-9)" = "STATUS: 1" ] || fail "lazy base import failed: last line '$(tail -1 "$OUT")', want STATUS: 1"

# 11. A deck that names no file: the runner prints [SimFatal] before any
#     game. The pair fails loudly (FATAL line, STATUS 1) without waiting out
#     SIM_TIMEOUT on a Godot wedged at exit, and the base log is not stored.
before="$(entries)"
FAKE_GODOT_WEDGE=1 SIM_TIMEOUT=30 run missing_deck 3 HARD HARD "x" "y" 55 --pair "No Such Deck|@$T/deckB.deck"
grep -q '^  FATAL (head): deck1 "No Such Deck" names no .deck file' "$OUT" \
	|| fail "unknown deck: no FATAL (head) line"$'\n'"$(cat "$OUT")"
grep -q '^  FATAL (base): ' "$OUT" || fail "unknown deck: no FATAL (base) line"
grep -q '^  RESULT: ' "$OUT" && fail "unknown deck: compared results of runs that played no game"
grep -q '^TIMEOUT' "$WORK"/HARD-HARD/*.log && fail "unknown deck: waited out SIM_TIMEOUT on a wedged runner"
[ "$(entries)" -eq "$before" ] || fail "unknown deck: stored the failed base log"
[ "$(tail -1 "$OUT" | cut -c1-9)" = "STATUS: 1" ] || fail "unknown deck: last line '$(tail -1 "$OUT")', want STATUS: 1"
# A missing @file fails the same way.
run missing_file 3 HARD HARD "x" "y" 56 --pair "@$T/deckA.deck|@$T/no_such.deck"
grep -q '^  FATAL (head): deck2 ' "$OUT" || fail "missing @file: no FATAL (head) line"$'\n'"$(cat "$OUT")"
[ "$(tail -1 "$OUT" | cut -c1-9)" = "STATUS: 1" ] || fail "missing @file: last line '$(tail -1 "$OUT")', want STATUS: 1"
# ... and the cache refuses a log carrying [SimFatal] even if it had every game.
fatal_log="$T/fatal.log"
{ grep -v '^\[SimFatal\]' "$key_log"; echo "[SimFatal] deck1 \"X\" failed to load"; } > "$fatal_log"
python3 "$REPO/tests/sim/base_cache.py" store --cache "$CACHE" --key "$(printf 'f%.0s' $(seq 64))" \
	--work "$T" --log "$fatal_log" --want 3 && fail "base_cache.py stored a log with a [SimFatal] line"

rm -rf "$T" "${WORKS[@]}"
if [ "$FAILS" -gt 0 ]; then
	echo "test_base_cache: $FAILS failure(s)"
	exit 1
fi
echo "test_base_cache: all cases pass"
