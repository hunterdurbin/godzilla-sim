#!/bin/bash
# Self-test of run_sim_diff.sh's --tier smoke|auto / --pairs auto and
# sim_plan.py, which picks them from the diff (tests/sim/README.md § Smoke tier, auto tier and pairs):
# the planner's rules directly on edited scratch worktrees of HEAD, then a few
# runs of run_sim_diff.sh against the fake Godot (tests/sim/fake_godot.sh).
# Takes about a minute (each run_sim_diff.sh call polls its sims every 5 s).
#
# Usage: ./tests/sim/test_sim_plan.sh
# Exit 0 when every case passes; prints FAIL lines and exits 1 otherwise.
set -u

main() {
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
	plan() { python3 "$WT/tests/sim/sim_plan.py" "$@" --repo "$WT" --base "$BASE"; }

	CARD=scripts/effects/esd01/esd01_002.gd      # ESD01-002, played by esd01_starter.deck
	# A card script no committed deck plays, picked at run time from the same
	# deck scan as the UNCOVERED note (a hard-coded one goes stale when a deck
	# starts playing it, hunterdurbin/godzilla-sim-issue-tracker#203).
	UNCOVERED_ALL="$(python3 "$WT/tests/sim/sim_plan.py" uncovered --repo "$WT")" \
		|| { echo "FAIL: sim_plan.py uncovered failed (see the error above)"; exit 1; }
	# One card id, so the UNCOVERED note names exactly it.
	NODECK_LINE="$(printf '%s\n' "$UNCOVERED_ALL" | awk -F'\t' 'NF == 2 {print; exit}')"
	NODECK="$(printf '%s' "$NODECK_LINE" | cut -f1)"
	NODECK_ID="$(printf '%s' "$NODECK_LINE" | cut -f2)"
	if [ -z "$NODECK" ] || [ -z "$NODECK_ID" ]; then
		echo "FAIL: every card script is played by a committed deck; the UNCOVERED cases need one that is not"
		exit 1
	fi
	# A single-card script a committed deck plays but no control.txt deck does
	# (control's decks already cover theirs, so a --cover id adds no pair),
	# and a card king_ghidorah.deck plays but neither starter does (the default
	# pair leaves it out). Picked at run time like NODECK.
	OFFCTRL_LINE="$(python3 - "$WT" <<-'EOF'
		import os, sys
		repo = sys.argv[1]
		sys.path.insert(0, os.path.join(repo, "tests/sim"))
		import card_coverage, sim_plan
		ctrl = set()
		for pair in sim_plan.read_pairs_file(repo, sim_plan.CONTROL):
		    for spec in pair.split("|"):
		        ctrl |= card_coverage.deck_ids(spec, repo)
		committed = sim_plan.played_ids([d for d in sim_plan.candidate_decks(repo) if d[1]])
		for path, ids in sorted(card_coverage.card_ids_by_script(repo).items()):
		    if len(ids) == 1 and ids[0] in committed and ids[0] not in ctrl:
		        print("%s\t%s" % (path, ids[0]))
		        break
		EOF
	)"
	OFFCTRL="$(printf '%s' "$OFFCTRL_LINE" | cut -f1)"
	OFFCTRL_ID="$(printf '%s' "$OFFCTRL_LINE" | cut -f2)"
	STARTERS=(@tests/sim/decks/esd01_starter.deck @tests/sim/decks/esd02_starter.deck)
	KG_ID="$(cd "$WT/tests/sim/decks" && awk '$1 ~ /^[0-9]+$/ && $1 > 0 {
		if (FILENAME == "king_ghidorah.deck") { if (!($2 in s)) { print $2; exit } } else s[$2] = 1
	}' esd01_starter.deck esd02_starter.deck king_ghidorah.deck)"
	if [ -z "$OFFCTRL_ID" ] || [ -z "$KG_ID" ]; then
		echo "FAIL: no card outside the control decks (got '$OFFCTRL_ID') or only in king_ghidorah (got '$KG_ID')"
		exit 1
	fi

	# <label> <want KAIJU reach: full|fast>. `--tier auto` is always smoke; the
	# reason names the planner when the diff reaches it.
	planner_reach_is() {
		local line
		line="$(plan tier)"
		[ "$(printf '%s' "$line" | cut -f2)" = smoke ] || fail "$1: tier not smoke: $line"
		case "$2" in
			full) printf '%s' "$line" | grep -q "the KAIJU planner reads" || fail "$1: no planner note: $line" ;;
			*) printf '%s' "$line" | grep -q "the KAIJU planner reads" && fail "$1: unexpected planner note: $line" ;;
		esac
	}

	reset
	planner_reach_is "no change" fast
	[ -z "$(plan pairs)" ] || fail "no change: pairs not empty: $(plan pairs)"

	printf '\nconst _T := 0\n' >> "$WT/$CARD"
	planner_reach_is "card-only diff" fast
	plan pairs | grep -q "^pair	@tests/sim/decks/.*|@tests/sim/decks/esd0[12]_starter.deck	plays ESD01-002$" \
		|| fail "card-only: no pair for ESD01-002: $(plan pairs)"
	[ "$(plan pairs | grep -c '^pair')" -eq 1 ] || fail "card-only: want exactly the card's pair: $(plan pairs)"
	# Smoke: a changed card keeps its own most-copies pair though control.txt's
	# esd01_starter plays ESD01-002 (a 1-copy control deck may never play it;
	# only --cover ids skip, hunterdurbin/godzilla-sim-issue-tracker#212) ...
	S="$(plan pairs --smoke)"
	[ "$(printf '%s\n' "$S" | grep -c '^pair')" -eq 3 ] || fail "card-only smoke, card in control: want card pair + 2 control pairs: $S"
	printf '%s\n' "$S" | grep -q "plays ESD01-002$" || fail "card-only smoke, card in control: no card pair: $S"
	printf '%s\n' "$S" | grep -q "^played" && fail "card-only smoke, card in control: changed card skipped: $S"
	# ... and so it does when an explicit pair's deck plays it.
	P="$(plan pairs --given "@tests/sim/decks/esd01_starter.deck|@tests/sim/decks/king_ghidorah.deck")"
	[ "$(printf '%s\n' "$P" | grep -c '^pair')" -eq 1 ] || fail "card-only, card in a given pair: want the card's pair: $P"
	printf '%s\n' "$P" | grep -q "plays ESD01-002$" || fail "card-only, card in a given pair: no card pair: $P"
	reset
	# A card outside the control decks: its pair plus control.txt, nothing else.
	printf '\nconst _T := 0\n' >> "$WT/$OFFCTRL"
	S="$(plan pairs --smoke)"
	[ "$(printf '%s\n' "$S" | grep -c '^pair')" -eq 3 ] || fail "card-only smoke: want card pair + 2 control pairs: $S"
	printf '%s\n' "$S" | grep -q "plays $OFFCTRL_ID$" || fail "card-only smoke: no card pair: $S"
	[ "$(printf '%s\n' "$S" | grep -c 'control.txt$')" -eq 2 ] || fail "card-only smoke: control pairs missing: $S"
	reset

	printf '\nfunc bot_hint(_o) -> bool:\n\treturn true\n' >> "$WT/$CARD"
	planner_reach_is "card script gaining a bot_ hook" full
	reset
	printf '\nfunc get_bot_tags() -> Array[String]:\n\treturn []\n' >> "$WT/$CARD"
	planner_reach_is "card script gaining a get_bot_ hook" full
	reset
	for f in scripts/bot/bot_combo.gd scripts/effects/effect_queries.gd scripts/core/rules_engine.gd; do
		printf '\n# t\n' >> "$WT/$f"
		planner_reach_is "$f" full
		reset
	done
	mkdir -p "$WT/scripts/bot/kaiju" && printf 'extends RefCounted\n' > "$WT/scripts/bot/kaiju/new_file.gd"
	planner_reach_is "untracked file under scripts/bot/kaiju/" full
	reset
	printf '\n# t\n' >> "$WT/scripts/effects/trigger_map.gd"
	planner_reach_is "generated trigger_map.gd alone" fast
	[ -z "$(plan pairs)" ] || fail "trigger_map.gd alone: pairs not empty"
	reset

	# A shared engine file: control plus every set, no card pair.
	printf '\n# t\n' >> "$WT/scripts/core/game_state.gd"
	planner_reach_is "scripts/core/game_state.gd" fast
	P="$(plan pairs)"
	for f in control ebp05 awakening coverage_followup; do
		first="$(sed -n 's/#.*//; s/[[:space:]]*$//; /|/{p;q;}' "$WT/tests/sim/pairs/$f.txt")"
		printf '%s\n' "$P" | grep -q "^pair	$first	$f.txt$" || fail "engine: pairs/$f.txt not selected"
	done
	reset
	printf '\n# t\n' >> "$WT/scripts/effects/effect_handler.gd"
	plan pairs | grep -q "	control.txt$" || fail "scripts/effects/ engine file: control not selected"
	reset

	# Smoke on an engine change: control only, never the sets (the nightly sweep runs them).
	printf '\n# t\n' >> "$WT/scripts/core/game_state.gd"
	P="$(plan pairs --smoke)"
	printf '%s\n' "$P" | grep -q "	control.txt$" || fail "smoke engine: control not selected"
	printf '%s\n' "$P" | grep -q "ebp05.txt" && fail "smoke engine: coverage sets selected"
	printf '%s\n' "$P" | grep -q "^note	shared engine / bot change" || fail "smoke engine: no note: $P"
	reset
	# Smoke with no change still runs control.
	[ "$(plan pairs --smoke | grep -c '^pair')" -eq 2 ] || fail "smoke, no change: want the 2 control pairs"

	# A bot change: control only.
	printf '\n# t\n' >> "$WT/scripts/bot/bot_combo.gd"
	P="$(plan pairs)"
	printf '%s\n' "$P" | grep -q "	control.txt$" || fail "bot change: control not selected"
	printf '%s\n' "$P" | grep -q "ebp05.txt" && fail "bot change: coverage sets selected too"
	reset

	# A changed card no deck plays is named before anything runs.
	printf '\nconst _T := 0\n' >> "$WT/$NODECK"
	plan pairs | grep -q "^note	UNCOVERED: no deck plays $NODECK_ID;" || fail "uncovered card not named: $(plan pairs)"
	reset

	# --cover: a named, unchanged card gets a pair like a changed one.
	P="$(plan pairs --cover ESD01-002)"
	printf '%s\n' "$P" | grep -q "^pair	@tests/sim/decks/.*|@tests/sim/decks/esd0[12]_starter.deck	covers ESD01-002$" \
		|| fail "cover: no pair for ESD01-002: $P"
	[ "$(printf '%s\n' "$P" | grep -c '^pair')" -eq 1 ] || fail "cover: want exactly the covered card's pair: $P"
	# ... none when a deck already chosen for a changed card plays it.
	printf '\nconst _T := 0\n' >> "$WT/$CARD"
	P="$(plan pairs --cover ESD01-002)"
	[ "$(printf '%s\n' "$P" | grep -c '^pair')" -eq 1 ] || fail "cover + changed: want one pair: $P"
	printf '%s\n' "$P" | grep -q "covers ESD01-002" && fail "cover + changed: chosen deck's id added a pair: $P"
	reset
	# ... nor when a control.txt deck (smoke) or a given pair's deck plays it.
	P="$(plan pairs --smoke --cover ESD01-002)"
	printf '%s\n' "$P" | grep -q "covers ESD01-002" && fail "cover in control: added a pair: $P"
	[ "$(printf '%s\n' "$P" | grep -c '^pair')" -eq 2 ] || fail "cover in control: want the 2 control pairs: $P"
	P="$(plan pairs --cover ESD01-002 --given "@tests/sim/decks/esd01_starter.deck|@tests/sim/decks/king_ghidorah.deck")"
	[ "$(printf '%s\n' "$P" | grep -c '^pair')" -eq 0 ] || fail "cover in a given pair: want no pair: $P"
	printf '%s\n' "$P" | grep -q "^played	ESD01-002	@tests/sim/decks/esd01_starter.deck$" \
		|| fail "cover in a given pair: no played line: $P"
	# ... and an id no deck plays goes into the UNCOVERED note.
	P="$(plan pairs --cover "$NODECK_ID")"
	printf '%s\n' "$P" | grep -q "^note	UNCOVERED: no deck plays $NODECK_ID;" || fail "cover: uncovered id not named: $P"
	[ "$(printf '%s\n' "$P" | grep -c '^pair')" -eq 0 ] || fail "cover: uncovered id added a pair: $P"
	# sim_plan.py cover: unknown ids for the shell to refuse, UNCOVERED notes.
	C="$(python3 "$WT/tests/sim/sim_plan.py" cover --repo "$WT" --cover ESD01-002 BOGUS-999 "$NODECK_ID")"
	[ "$(printf '%s\n' "$C" | grep -c '^unknown')" -eq 1 ] && printf '%s\n' "$C" | grep -q "^unknown	BOGUS-999$" \
		|| fail "cover: unknown id not reported alone: $C"
	printf '%s\n' "$C" | grep -q "^note	UNCOVERED: no deck plays $NODECK_ID;" || fail "cover: no UNCOVERED note: $C"
	# cover --decks (explicit / default pairs): checked against those decks; an
	# id another deck plays gets its own note (add a --pair), one none plays the
	# cov_*.deck one.
	C="$(python3 "$WT/tests/sim/sim_plan.py" cover --repo "$WT" --cover ESD01-002 "$KG_ID" "$NODECK_ID" \
		--decks "${STARTERS[@]}")"
	printf '%s\n' "$C" | grep -q "^note	UNCOVERED: no deck of this run's pairs plays $KG_ID;" \
		|| fail "cover --decks: id outside the pairs' decks not named: $C"
	printf '%s\n' "$C" | grep -q "^note	UNCOVERED: no deck plays $NODECK_ID;" || fail "cover --decks: no-deck id not named: $C"
	printf '%s\n' "$C" | grep -q "ESD01-002" && fail "cover --decks: an id the pairs play named: $C"
	C="$(python3 "$WT/tests/sim/sim_plan.py" cover --repo "$WT" --cover "$KG_ID" \
		--decks @tests/sim/decks/esd01_starter.deck @tests/sim/decks/king_ghidorah.deck)"
	[ -z "$C" ] || fail "cover --decks: id a pair's deck plays named: $C"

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

	# A card-only diff: --tier auto = smoke (HARD only, 5 games), the card's pair
	# plus control, and the card (unplayed by the fake) UNEXERCISED -> 2. The games
	# slot is left to the tier (run() passes 3 games, so call the script directly).
	printf '\nconst _T := 0\n' >> "$WT/$OFFCTRL"
	smoke_run() {
		local label="$1" want="$2" code
		shift 2
		OUT="$T/$label.out"
		"$WT/tests/sim/run_sim_diff.sh" "$FAKE_GODOT" "$BASE" "$@" > "$OUT" 2>&1
		code=$?
		WORKS+=("$(sed -n 's|^Logs: \(.*\)/<P1>-<P2>/.*|\1|p' "$OUT")")
		[ "$code" -eq "$want" ] || fail "$label: exit $code, want $want"$'\n'"$(cat "$OUT")"
	}
	smoke_run auto_card 2 --tier auto --no-cache
	has auto_card '^Tier: auto -> smoke (5 games HARD v HARD;'
	has auto_card "^Pairs: + @tests/sim/decks/.*(plays $OFFCTRL_ID)"
	has auto_card '^Pairs: + .*(control.txt)'
	has auto_card 'Sim diff: .* | 5 games, seed'
	[ "$(grep -c 'Sim diff:' "$OUT")" -eq 3 ] || fail "auto_card: want 3 pairs (card + 2 control)"$'\n'"$(cat "$OUT")"
	lacks auto_card '^=== '
	has auto_card "^UNEXERCISED on this tree: $OFFCTRL_ID"
	# An explicit games count wins over the smoke default.
	smoke_run smoke_games 2 7 --tier smoke --no-cache
	has smoke_games 'Sim diff: .* | 7 games, seed'
	# An explicit pair stays, ahead of the auto ones.
	run auto_explicit 2 --tier auto --pairs auto --no-cache --pair "@tests/sim/decks/esd01_starter.deck|@tests/sim/decks/king_ghidorah.deck"
	[ "$(grep -n -m 1 'Sim diff' "$OUT" | grep -c 'king_ghidorah')" -eq 1 ] || fail "auto_explicit: explicit pair not first"$'\n'"$(cat "$OUT")"
	# --bots wins over --tier.
	run auto_bots 2 --tier auto --pairs auto --no-cache --bots KAIJU
	has auto_bots '^Tier: --bots KAIJU given; --tier auto ignored'
	has auto_bots 'KAIJU (@'
	reset

	# A card no deck plays is named before the first pair runs.
	printf '\nconst _T := 0\n' >> "$WT/$NODECK"
	run auto_uncovered 2 --pairs auto --no-cache
	has auto_uncovered "^Pairs: UNCOVERED: no deck plays $NODECK_ID;"
	[ "$(grep -n -m 1 'UNCOVERED: no deck' "$OUT" | cut -d: -f1)" -lt "$(grep -n -m 1 'Sim diff' "$OUT" | cut -d: -f1)" ] \
		|| fail "auto_uncovered: not reported before the run"
	# ... and "auto added none" does not claim no card script changed.
	has auto_uncovered '^Pairs: auto added none (no deck plays the changed cards)$'
	lacks auto_uncovered 'no card script or engine file changed'
	reset

	# A bot change: auto stays smoke (HARD only) and says the planner is reached;
	# the control pairs run.
	printf '\n# t\n' >> "$WT/scripts/bot/bot_combo.gd"
	smoke_run auto_bot 0 --tier auto --no-cache
	has auto_bot '^Tier: auto -> smoke (5 games HARD v HARD;.*the KAIJU planner reads scripts/bot/bot_combo.gd'
	lacks auto_bot '^=== '
	has auto_bot '^Pairs: + .*(control.txt)'
	reset

	# An engine change in smoke: control only, none of the pairs/*.txt sets.
	printf '\n# t\n' >> "$WT/scripts/core/game_state.gd"
	smoke_run auto_engine 0 --tier auto --no-cache
	has auto_engine '^Tier: auto -> smoke (5 games HARD v HARD;'
	has auto_engine '^Pairs: + .*(control.txt)'
	lacks auto_engine 'ebp05.txt'
	has auto_engine '^Pairs: shared engine / bot change'
	[ "$(grep -c 'Sim diff:' "$OUT")" -eq 2 ] || fail "auto_engine: want only the 2 control pairs"$'\n'"$(cat "$OUT")"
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

	# --cover with no change: an id a deck plays adds its pair, which shows a
	# head game count > 0 and keeps the normal status ...
	smoke_run cover_played 0 --tier smoke --cover "$OFFCTRL_ID" --no-cache
	has cover_played "^Pairs: + @tests/sim/decks/.*(covers $OFFCTRL_ID)"
	[ "$(grep -c 'Sim diff:' "$OUT")" -eq 3 ] || fail "cover_played: want 3 pairs (covered + 2 control)"$'\n'"$(cat "$OUT")"
	has cover_played "^  $OFFCTRL_ID .*  [1-9][0-9]*$"
	lacks cover_played '^UNEXERCISED'
	# ... none when a control.txt deck already plays it: the control pair's
	# head games count (hunterdurbin/godzilla-sim-issue-tracker#212 item 2).
	smoke_run cover_in_control 0 --tier smoke --cover ESD01-002 --no-cache
	lacks cover_in_control '(covers ESD01-002)'
	[ "$(grep -c 'Sim diff:' "$OUT")" -eq 2 ] || fail "cover_in_control: want the 2 control pairs"$'\n'"$(cat "$OUT")"
	has cover_in_control '^  ESD01-002 .*  [1-9][0-9]*$'
	# ... and the skip is named even though auto added the control pairs.
	has cover_in_control '^Pairs: ESD01-002 played by @tests/sim/decks/esd01_starter.deck$'
	# ... nor when an explicit pair's deck plays it; "auto added none" says so.
	run cover_in_given 0 --pairs auto --cover ESD01-002 --no-cache \
		--pair "@tests/sim/decks/esd01_starter.deck|@tests/sim/decks/esd02_starter.deck"
	lacks cover_in_given '^Pairs: +'
	has cover_in_given '^Pairs: auto added none (a deck already in the run plays ESD01-002)$'
	has cover_in_given '^Pairs: ESD01-002 played by @tests/sim/decks/esd01_starter.deck$'
	# "auto added none" when every pair it planned was given already (hunterdurbin/godzilla-sim-issue-tracker#212 item 4).
	run auto_all_given 0 --tier smoke --no-cache \
		--pair "@tests/sim/decks/esd01_starter.deck|@tests/sim/decks/esd02_starter.deck" \
		--pair "@tests/sim/decks/cov_counter_rules.deck|@tests/sim/decks/king_ghidorah.deck"
	has auto_all_given '^Pairs: auto added none (its 2 planned pairs were already given by --pair / --pairs-file)$'
	lacks auto_all_given 'no card script or engine file changed'
	# ... and one no deck plays is named before the first game, then ends 2.
	smoke_run cover_uncovered 2 --tier smoke --cover "ESD01-002,$NODECK_ID" --no-cache
	has cover_uncovered "^Pairs: UNCOVERED: no deck plays $NODECK_ID;"
	[ "$(grep -n -m 1 'UNCOVERED: no deck' "$OUT" | cut -d: -f1)" -lt "$(grep -n -m 1 'Sim diff' "$OUT" | cut -d: -f1)" ] \
		|| fail "cover_uncovered: not reported before the run"
	has cover_uncovered "^UNEXERCISED on this tree: $NODECK_ID "
	# Without --pairs auto the note still comes first (the explicit pairs run).
	run cover_explicit 2 --cover "$NODECK_ID" --no-cache
	has cover_explicit "^Pairs: UNCOVERED: no deck plays $NODECK_ID;"
	lacks cover_explicit '^Pairs: +'
	# ... checked against the pairs that run (hunterdurbin/godzilla-sim-issue-tracker#212 item 1): an id only
	# king_ghidorah.deck plays is named before the default starters' games.
	run cover_default_pair 2 --cover "$KG_ID" --no-cache
	has cover_default_pair "^Pairs: UNCOVERED: no deck of this run's pairs plays $KG_ID;"
	[ "$(grep -n -m1 'UNCOVERED: no deck' "$OUT" | cut -d: -f1)" -lt "$(grep -n -m1 'Sim diff' "$OUT" | cut -d: -f1)" ] \
		|| fail "cover_default_pair: not reported before the run"
	has cover_default_pair "^UNEXERCISED on this tree: $KG_ID "
	run cover_given_pair 0 --cover "$KG_ID" --no-cache \
		--pair "@tests/sim/decks/esd01_starter.deck|@tests/sim/decks/king_ghidorah.deck"
	lacks cover_given_pair 'UNCOVERED'
	# An uncovered id and no change: "auto added none" names --cover.
	run cover_auto_none 2 --pairs auto --cover "$NODECK_ID" --no-cache
	has cover_auto_none '^Pairs: auto added none (.*--cover'

	# Bad values are bad arguments.
	run tier_bad 4 --tier bogus
	run pairs_bad 4 --pairs everything
	run cover_empty 4 --cover ""
	has cover_empty '--cover needs'
	run cover_trailing_comma 4 --cover "ESD01-002,"
	has cover_trailing_comma '--cover needs'
	run cover_double_comma 4 --cover "ESD01-002,,ESD01-003"
	run cover_unknown 4 --cover "ESD01-002,BOGUS-999"
	has cover_unknown 'unknown card id.*BOGUS-999'

	if [ "$FAILS" -gt 0 ]; then
		echo "test_sim_plan: $FAILS failure(s)"
		exit 1
	fi
	echo "test_sim_plan: all cases pass"
}
main "$@"; exit $?
