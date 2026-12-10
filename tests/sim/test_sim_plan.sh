#!/bin/bash
# Self-test of run_sim_diff.sh's --tier auto / --pairs auto and sim_plan.py,
# which picks them from the diff (tests/sim/README.md § Auto tier and pairs):
# the planner's rules directly on edited scratch worktrees of HEAD, then a few
# runs of run_sim_diff.sh against the fake Godot (tests/sim/fake_godot.sh).
# Takes about a minute (each run_sim_diff.sh call polls its sims every 5 s).
#
# Usage: ./tests/sim/test_sim_plan.sh
# Exit 0 when every case passes; prints FAIL lines and exits 1 otherwise.
set -u

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/simplan_test.XXXXXX")"
FAKE_GODOT="$REPO/tests/sim/fake_godot.sh"
FAILS=0
WORKS=()
export SIM_CACHE_DIR="$T/cache" SIM_TRACE_MAX=0 FAKE_GODOT_CALLS="$T/calls"
export SIM_DECKLIST_DIR="$T/decklists"
export XDG_DATA_HOME="$T/xdg" GIT_CONFIG_GLOBAL="${GIT_CONFIG_GLOBAL:-$HOME/.gitconfig}" HOME="$T/home"
mkdir -p "$HOME" "$SIM_DECKLIST_DIR"

WT="$T/repo"
cleanup() {
	git -C "$REPO" worktree remove --force "$WT" > /dev/null 2>&1
	rm -rf "$T" ${WORKS[@]+"${WORKS[@]}"}
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }

git -C "$REPO" worktree add --detach "$WT" HEAD > /dev/null 2>&1 || { echo "FAIL: no scratch worktree"; exit 1; }
BASE="$(git -C "$REPO" rev-parse HEAD)"
# This tree's sim tooling, uncommitted edits and new files included.
(cd "$REPO" && git ls-files --cached --others --exclude-standard tests/sim scripts/tools) | while read -r f; do
	[ -f "$REPO/$f" ] && mkdir -p "$WT/$(dirname "$f")" && cp -p "$REPO/$f" "$WT/$f"
done
# The tooling is the baseline: commit it so the cases below diff only their edit.
git -C "$WT" add -A > /dev/null 2>&1
git -C "$WT" -c user.email=t@t -c user.name=t commit -q -m tooling > /dev/null 2>&1
BASE="$(git -C "$WT" rev-parse HEAD)"
reset() { git -C "$WT" reset -q --hard "$BASE" && git -C "$WT" clean -qfd; }
plan() { python3 "$WT/tests/sim/sim_plan.py" "$1" --repo "$WT" --base "$BASE"; }

CARD=scripts/effects/esd01/esd01_002.gd      # ESD01-002, played by esd01_starter.deck
NODECK=scripts/effects/ebp01/ebp01_004.gd    # EBP01-004, in no committed deck

# <label> <want tier>
tier_is() {
	local got
	got="$(plan tier | cut -f2)"
	[ "$got" = "$2" ] || fail "$1: tier $got, want $2"
}

reset
tier_is "no change" fast
[ -z "$(plan pairs)" ] || fail "no change: pairs not empty: $(plan pairs)"

printf '\nconst _T := 0\n' >> "$WT/$CARD"
tier_is "card-only diff" fast
plan pairs | grep -q "^pair	@tests/sim/decks/.*|@tests/sim/decks/esd0[12]_starter.deck	plays ESD01-002$" \
	|| fail "card-only: no pair for ESD01-002: $(plan pairs)"
[ "$(plan pairs | grep -c '^pair')" -eq 1 ] || fail "card-only: want exactly the card's pair: $(plan pairs)"
reset

printf '\nfunc bot_hint(_o) -> bool:\n\treturn true\n' >> "$WT/$CARD"
tier_is "card script gaining a bot_ hook" full
reset
printf '\nfunc get_bot_tags() -> Array[String]:\n\treturn []\n' >> "$WT/$CARD"
tier_is "card script gaining a get_bot_ hook" full
reset
for f in scripts/bot/bot_combo.gd scripts/effects/effect_queries.gd scripts/core/rules_engine.gd; do
	printf '\n# t\n' >> "$WT/$f"
	tier_is "$f" full
	reset
done
mkdir -p "$WT/scripts/bot/kaiju" && printf 'extends RefCounted\n' > "$WT/scripts/bot/kaiju/new_file.gd"
tier_is "untracked file under scripts/bot/kaiju/" full
reset
printf '\n# t\n' >> "$WT/scripts/effects/trigger_map.gd"
tier_is "generated trigger_map.gd alone" fast
[ -z "$(plan pairs)" ] || fail "trigger_map.gd alone: pairs not empty"
reset

# A shared engine file: control plus every set, no card pair.
printf '\n# t\n' >> "$WT/scripts/core/game_state.gd"
tier_is "scripts/core/game_state.gd" fast
P="$(plan pairs)"
for f in control ebp05 awakening coverage_followup; do
	first="$(sed -n 's/#.*//; s/[[:space:]]*$//; /|/{p;q;}' "$WT/tests/sim/pairs/$f.txt")"
	printf '%s\n' "$P" | grep -q "^pair	$first	$f.txt$" || fail "engine: pairs/$f.txt not selected"
done
reset
printf '\n# t\n' >> "$WT/scripts/effects/effect_handler.gd"
plan pairs | grep -q "	control.txt$" || fail "scripts/effects/ engine file: control not selected"
reset

# A bot change: control only.
printf '\n# t\n' >> "$WT/scripts/bot/bot_combo.gd"
P="$(plan pairs)"
printf '%s\n' "$P" | grep -q "	control.txt$" || fail "bot change: control not selected"
printf '%s\n' "$P" | grep -q "ebp05.txt" && fail "bot change: coverage sets selected too"
reset

# A changed card no deck plays is named before anything runs.
printf '\nconst _T := 0\n' >> "$WT/$NODECK"
plan pairs | grep -q "^note	UNCOVERED: no deck plays EBP01-004;" || fail "uncovered card not named: $(plan pairs)"
reset

# --- run_sim_diff.sh with the fake Godot ---------------------------------
# <label> <want status> [run_sim_diff args]: against base HEAD of the scratch tree.
run() {
	local label="$1" want="$2" code
	shift 2
	OUT="$T/$label.out"
	"$WT/tests/sim/run_sim_diff.sh" "$FAKE_GODOT" "$BASE" 3 HARD HARD "$@" > "$OUT" 2>&1
	code=$?
	WORKS+=("$(sed -n 's|^Logs: \(.*\)/<P1>-<P2>/.*|\1|p' "$OUT")")
	[ "$code" -eq "$want" ] || fail "$label: exit $code, want $want"$'\n'"$(cat "$OUT")"
	[ "$(tail -1 "$OUT" | cut -c1-9)" = "STATUS: $want" ] || fail "$label: last line '$(tail -1 "$OUT")'"
}
has() { grep -q -- "$2" "$OUT" || fail "$1: no line matching '$2'"$'\n'"$(cat "$OUT")"; }
lacks() { grep -q -- "$2" "$OUT" && fail "$1: unexpected line matching '$2'"$'\n'"$(cat "$OUT")"; }

# A card-only diff: tier fast (HARD only), the card's pair, and the card
# (unplayed by the fake) reported UNEXERCISED -> 2.
printf '\nconst _T := 0\n' >> "$WT/$CARD"
run auto_card 2 --tier auto --pairs auto --no-cache
has auto_card '^Tier: auto -> fast'
has auto_card '^Pairs: + @tests/sim/decks/.*(plays ESD01-002)'
lacks auto_card '^=== '
lacks auto_card '^=== KAIJU'
has auto_card '^UNEXERCISED on this tree: ESD01-002'
# An explicit pair stays, ahead of the auto ones.
run auto_explicit 2 --tier auto --pairs auto --no-cache --pair "@tests/sim/decks/esd01_starter.deck|@tests/sim/decks/king_ghidorah.deck"
[ "$(grep -n 'Sim diff' "$OUT" | head -1 | grep -c 'king_ghidorah')" -eq 1 ] || fail "auto_explicit: explicit pair not first"$'\n'"$(cat "$OUT")"
# --bots wins over --tier.
run auto_bots 2 --tier auto --pairs auto --no-cache --bots KAIJU
has auto_bots '^Tier: --bots KAIJU given; --tier auto ignored'
has auto_bots 'KAIJU (@'
reset

# A card no deck plays is named before the first pair runs.
printf '\nconst _T := 0\n' >> "$WT/$NODECK"
run auto_uncovered 2 --pairs auto --no-cache
has auto_uncovered '^Pairs: UNCOVERED: no deck plays EBP01-004'
[ "$(grep -n 'UNCOVERED: no deck' "$OUT" | head -1 | cut -d: -f1)" -lt "$(grep -n 'Sim diff' "$OUT" | head -1 | cut -d: -f1)" ] \
	|| fail "auto_uncovered: not reported before the run"
has auto_uncovered '^Pairs: auto added none'
reset

# A bot change: tier full (both matchups) and the control pairs.
printf '\n# t\n' >> "$WT/scripts/bot/bot_combo.gd"
run auto_bot 0 --tier auto --pairs auto --no-cache
has auto_bot '^Tier: auto -> full (the planner reads scripts/bot/bot_combo.gd)'
has auto_bot '^=== KAIJU v KAIJU ==='
has auto_bot '^=== HARD v HARD ==='
has auto_bot '^Pairs: + .*(control.txt)'
reset

# --tier full / fast name themselves; no flags, no new lines.
run tier_full 0 --tier full --no-cache
has tier_full '^Tier: full'
has tier_full '^=== KAIJU v KAIJU ==='
run tier_fast 0 --tier fast --no-cache
has tier_fast '^Tier: fast'
lacks tier_fast '^=== '
run plain 0 --no-cache
lacks plain '^Tier:'
lacks plain '^Pairs:'

# Bad values are bad arguments.
run tier_bad 4 --tier bogus
run pairs_bad 4 --pairs everything

if [ "$FAILS" -gt 0 ]; then
	echo "test_sim_plan: $FAILS failure(s)"
	exit 1
fi
echo "test_sim_plan: all cases pass"
