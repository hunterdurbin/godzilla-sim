#!/bin/bash
# Self-test of run_sim_diff.sh's verdicts (tests/sim/README.md § Acceptance):
# identical (0), differs (1), unexercised (2) and log-only (3), each checked
# on the exit code and on the last `STATUS: <n>` line, against the fake Godot
# (tests/sim/fake_godot.sh) — no real import, no real games. Takes about four
# minutes (each run_sim_diff.sh call polls its sims every 5 s).
#
# Usage: ./tests/sim/test_sim_verdicts.sh
# Exit 0 when every case passes; prints FAIL lines and exits 1 otherwise.
set -u

main() {
	REPO="$(cd "$(dirname "$0")/../.." && pwd)"
	T="$(mktemp -d "${TMPDIR:-/tmp}/simverdict_test.XXXXXX")"
	FAKE_GODOT="$REPO/tests/sim/fake_godot.sh"
	FAILS=0
	WORKS=()
	export SIM_CACHE_DIR="$T/cache" SIM_TRACE_MAX=0 FAKE_GODOT_CALLS="$T/calls"
	export SIM_DECKLIST_DIR="$T/decklists"
	# decklists.py searches Godot's user decklists dir: point it into $T.
	export XDG_DATA_HOME="$T/xdg" GIT_CONFIG_GLOBAL="${GIT_CONFIG_GLOBAL:-$HOME/.gitconfig}" HOME="$T/home"
	mkdir -p "$HOME" "$SIM_DECKLIST_DIR"
	printf '1 ESD01-002\n' > "$T/deckA.deck"
	printf '1 ESD02-002\n' > "$T/deckB.deck"
	printf '[monster deck]\n1 ESD01-003\n' > "$T/deckC.deck"
	PAIR="@$T/deckA.deck|@$T/deckB.deck"

	WT=""
	# Also on an interrupted run: never leave the scratch worktree registered.
	cleanup() {
		[ -n "$WT" ] && git -C "$REPO" worktree remove --force "$WT" > /dev/null 2>&1
		rm -rf "$T" ${WORKS[@]+"${WORKS[@]}"}
	}
	trap cleanup EXIT
	fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }
	# <label> <want status> <repo> [env assignments...] -- [run_sim_diff args]:
	# runs it with base_ref HEAD and checks the exit code and the STATUS line.
	expect() {
		local label="$1" want="$2" repo="$3" envs=() code
		shift 3
		while [ "$1" != "--" ]; do envs+=("$1"); shift; done
		shift
		OUT="$T/$label.out"
		env ${envs[@]+"${envs[@]}"} "$repo/tests/sim/run_sim_diff.sh" "$FAKE_GODOT" HEAD 3 HARD HARD "$@" > "$OUT" 2>&1
		code=$?
		WORKS+=("$(sed -n 's|^Logs: \(.*\)/<P1>-<P2>/.*|\1|p' "$OUT")")
		[ "$code" -eq "$want" ] || fail "$label: exit $code, want $want"$'\n'"$(cat "$OUT")"
		[ "$(tail -1 "$OUT" | cut -c1-9)" = "STATUS: $want" ] \
			|| fail "$label: last line '$(tail -1 "$OUT")', want STATUS: $want"
	}

	# <label> <want status> <repo> [env assignments...] -- [run_sim_diff args]:
	# the same diff at --jobs 1 and --jobs 3 (--no-cache: no hit/run tallies to
	# differ): same verdict, and reports that match byte for byte once the work
	# dir and the timing are masked (parallel pairs must not change the report).
	expect_jobs() {
		local label="$1" want="$2" repo="$3" envs=() work1 work3
		shift 3
		while [ "$1" != "--" ]; do envs+=("$1"); shift; done
		shift
		expect "${label}_j1" "$want" "$repo" ${envs[@]+"${envs[@]}"} -- --jobs 1 --no-cache "$@"
		work1="$(sed -n 's|^Logs: \(.*\)/<P1>-<P2>/.*|\1|p' "$OUT")"
		norm "$OUT" "$work1" > "$T/${label}_j1.norm"
		expect "${label}_j3" "$want" "$repo" ${envs[@]+"${envs[@]}"} -- --jobs 3 --no-cache "$@"
		work3="$(sed -n 's|^Logs: \(.*\)/<P1>-<P2>/.*|\1|p' "$OUT")"
		norm "$OUT" "$work3" > "$T/${label}_j3.norm"
		cmp -s "$T/${label}_j1.norm" "$T/${label}_j3.norm" \
			|| fail "$label: --jobs 3 report differs from --jobs 1"$'\n'"$(diff "$T/${label}_j1.norm" "$T/${label}_j3.norm")"
		[ "$(grep -c '^\[[0-9]*\] Sim diff' "$T/${label}_j3.norm")" -ge 3 ] || fail "$label: expected a multi-pair report"
	}
	norm() { sed "s|$2|WORK|g; s|; [0-9]*s total|; Ns total|" "$1"; }
	PAIRS3=(--pair "$PAIR" --pair "@$T/deckB.deck|@$T/deckA.deck" --pair "@$T/deckA.deck|@$T/deckA.deck")

	# 1. Same games, same counts: identical.
	expect identical 0 "$REPO" -- --pair "$PAIR"

	# 2. Same games, only log:* counts moved: log-only, listing each moved type
	#    with its delta.
	expect log_only 3 "$REPO" FAKE_GODOT_HEAD_EVENTS="log:card_played=7 log:burst_played=0 passive_kind:cannot_move=0" \
		-- --pair "$PAIR"
	grep -q '^    log:card_played 5 -> 7 (+2)$' "$OUT" || fail "log_only: moved type and delta not listed"$'\n'"$(cat "$OUT")"
	grep -q 'STATUS: 3 (log-only' "$OUT" || fail "log_only: verdict not named log-only"
	grep -q '^  head  .* kaiju_diverged=0' "$OUT" || fail "log_only: head kaiju_diverged not 0"$'\n'"$(cat "$OUT")"
	# ... and a base older than the [SimKaiju] count shows "?" for it, without
	#     changing the verdict.
	expect log_only_base_no_kaiju 3 "$REPO" FAKE_GODOT_BASE_NO_KAIJU=1 \
		FAKE_GODOT_HEAD_EVENTS="log:card_played=7 passive_kind:cannot_move=0" -- --pair "$PAIR" --no-cache
	grep -q '^  base  .* kaiju_diverged=?' "$OUT" || fail "log_only_base_no_kaiju: base not ?"$'\n'"$(cat "$OUT")"
	# ... over several pairs and --bots matchups too.
	expect log_only_multi 3 "$REPO" FAKE_GODOT_HEAD_EVENTS="log:card_played=4 passive_kind:cannot_move=0" \
		-- --bots HARD,KAIJU --pair "$PAIR" --pair "@$T/deckB.deck|@$T/deckA.deck"

	# 3. Anything but a log:* count moving still differs: a card's ability count,
	#    a passive kind, a GameEvents signal (beside a log:* move), and a log-only
	#    move on a run with a KAIJU plan divergence (counted by [SimKaiju] alone,
	#    no KAIJU_DEBUG line).
	expect ability_moved 1 "$REPO" FAKE_GODOT_HEAD_EFFECTS="ESD01-002=1" -- --pair "$PAIR"
	expect passive_kind_moved 1 "$REPO" FAKE_GODOT_HEAD_EVENTS="log:card_played=5 passive_kind:cannot_move=2" \
		-- --pair "$PAIR"
	expect signal_and_log_moved 1 "$REPO" FAKE_GODOT_HEAD_EVENTS="log:card_played=6 passive_kind:cannot_move=0 monster_countered=999" \
		-- --pair "$PAIR"
	expect log_only_kaiju 1 "$REPO" FAKE_GODOT_HEAD_EVENTS="log:card_played=6 passive_kind:cannot_move=0" \
		FAKE_GODOT_HEAD_KAIJU=1 -- --pair "$PAIR"
	grep -q '^NOT LOG-ONLY: KAIJU plan DIVERGED' "$OUT" || fail "log_only_kaiju: divergence not named"
	grep -q '^  head  .* kaiju_diverged=1' "$OUT" || fail "log_only_kaiju: head count not 1"$'\n'"$(cat "$OUT")"
	# ... and so does one only a KAIJU_DEBUG line shows (a log without [SimKaiju]).
	expect log_only_kaiju_debug 1 "$REPO" FAKE_GODOT_HEAD_EVENTS="log:card_played=6 passive_kind:cannot_move=0" \
		FAKE_GODOT_HEAD_KAIJU_DEBUG=1 -- --pair "$PAIR" --no-cache
	grep -q '^NOT LOG-ONLY: KAIJU plan DIVERGED' "$OUT" || fail "log_only_kaiju_debug: divergence not named"
	# ... the divergence in another matchup, whose counts are identical, too.
	expect log_only_kaiju_elsewhere 1 "$REPO" FAKE_GODOT_HEAD_EVENTS="log:card_played=6 passive_kind:cannot_move=0" \
		FAKE_GODOT_HEAD_P1=HARD FAKE_GODOT_HEAD_KAIJU=KAIJU -- --bots HARD,KAIJU --pair "$PAIR"
	grep -q '^NOT LOG-ONLY: KAIJU plan DIVERGED' "$OUT" || fail "log_only_kaiju_elsewhere: divergence not named"
	# ... and so do differing games whose only moved count is a log:* type.
	expect split_and_log 1 "$REPO" FAKE_GODOT_SPLIT=1 \
		FAKE_GODOT_HEAD_EVENTS="log:card_played=6 passive_kind:cannot_move=0" -- --pair "$PAIR"

	# 3b. --cover judges presence in the decks the head runs loaded, not
	#     resolutions: an id in either deck keeps the verdict (0 resolutions
	#     here), one in neither deck ends 2, a log-only run too, while a
	#     STATUS 1 cause still wins.
	expect cover_present 0 "$REPO" -- --pair "$PAIR" --cover ESD01-002 --cover ESD02-002
	grep -q '^  ESD02-002 .*  3$' "$OUT" || fail "cover_present: ESD02-002 count not 3"$'\n'"$(cat "$OUT")"
	grep -q '^UNEXERCISED' "$OUT" && fail "cover_present: flagged"$'\n'"$(cat "$OUT")"
	expect cover_absent 2 "$REPO" -- --pair "$PAIR" --cover ESD01-002,ESD01-003
	grep -q '^UNEXERCISED on this tree: ESD01-003 ' "$OUT" || fail "cover_absent: ESD01-003 not named"$'\n'"$(cat "$OUT")"
	expect cover_absent_log_only 2 "$REPO" FAKE_GODOT_HEAD_EVENTS="log:card_played=7 passive_kind:cannot_move=0" \
		-- --pair "$PAIR" --cover ESD01-003
	expect cover_absent_split 1 "$REPO" FAKE_GODOT_SPLIT=1 -- --pair "$PAIR" --cover ESD01-003
	# ... summed over pairs: absent from one pair, present in another.
	expect cover_other_pair 0 "$REPO" -- --pair "$PAIR" --pair "@$T/deckC.deck|@$T/deckB.deck" --cover ESD01-003
	# ... and head logs without [SimDeck] lines fall back to the pair's --decks
	#     specs, as the hint-only check does (hunterdurbin/godzilla-sim-issue-tracker#212 item 5).
	expect cover_no_simdeck 0 "$REPO" FAKE_GODOT_NO_SIMDECK=1 -- --pair "$PAIR" --cover ESD02-002 --no-cache
	grep -q '^  ESD02-002 .*  3$' "$OUT" || fail "cover_no_simdeck: ESD02-002 count not 3"$'\n'"$(cat "$OUT")"
	expect cover_no_simdeck_absent 2 "$REPO" FAKE_GODOT_NO_SIMDECK=1 -- --pair "$PAIR" --cover ESD01-003 --no-cache

	# 3c. --stream (the nightly): each pair's report prints when that pair
	#     finishes, while a later one still runs; a pair whose sim hangs is
	#     stopped at SIM_TIMEOUT and named. Same verdict as without --stream.
	OUT="$T/stream.out"
	env SIM_TIMEOUT=30 SIM_TRACE_MAX=3 FAKE_GODOT_HANG=head FAKE_GODOT_HANG_CARD=ESD01-003 "$REPO/tests/sim/run_sim_diff.sh" \
		"$FAKE_GODOT" HEAD 3 HARD HARD --jobs 1 --no-cache --stream --evidence "$T/evidence.json" \
		--pair "$PAIR" --pair "@$T/deckC.deck|@$T/deckB.deck" > "$OUT" 2>&1 &
	stream_pid=$!
	early=0
	while kill -0 "$stream_pid" 2>/dev/null; do
		if grep -q '^  RESULT: identical' "$OUT" && grep -q '^STARTED HARD v HARD, pair 2/2: .*deckC' "$OUT" \
			&& ! grep -q '^STATUS:' "$OUT"; then early=1; break; fi
		sleep 1
	done
	wait "$stream_pid"
	code=$?
	WORKS+=("$(sed -n 's|^Logs: \(.*\)/<P1>-<P2>/.*|\1|p' "$OUT")")
	[ "$early" -eq 1 ] || fail "stream: pair 1's report did not print while pair 2 ran"$'\n'"$(cat "$OUT")"
	[ "$code" -eq 1 ] && [ "$(tail -1 "$OUT" | cut -c1-9)" = "STATUS: 1" ] \
		|| fail "stream: exit $code, want 1"$'\n'"$(cat "$OUT")"
	grep -q '^  STUCK: pair 2 head (.*deckC.*, HARD v HARD): stopped after 30s at 2/3 games' "$OUT" \
		|| fail "stream: the stuck pair is not named"$'\n'"$(cat "$OUT")"
	[ "$(grep -c '^\[[0-9]*\] Sim diff' "$OUT")" -eq 2 ] || fail "stream: want each pair's report once"$'\n'"$(cat "$OUT")"
	# The game the stopped run never finished is not replayed (it would hang again) ...
	grep -q '^  TRACE game=3 skipped: ' "$OUT" || fail "stream: the hung game's replay is not skipped"$'\n'"$(cat "$OUT")"
	ls "$(sed -n 's|^Logs: \(.*\)/<P1>-<P2>/.*|\1|p' "$OUT")"/HARD-HARD/trace2_* > /dev/null 2>&1 \
		&& fail "stream: the hung game was replayed"
	# ... and a pair whose head run did not finish has no result in the evidence.
	grep -q '"cards": \[\]' "$T/evidence.json" && grep -q 'deckA.deck|[^"]*": ' "$T/evidence.json" \
		&& ! grep -q 'deckC.deck' "$T/evidence.json" \
		|| fail "stream: evidence: $(cat "$T/evidence.json" 2>&1)"
	# A base that hangs where this tree finishes is a result (red, but the run
	# can still be accepted, which moves the base past it).
	expect base_stuck 1 "$REPO" SIM_TIMEOUT=15 FAKE_GODOT_HANG=base FAKE_GODOT_HANG_CARD=ESD01-003 -- --no-cache \
		--pair "@$T/deckC.deck|@$T/deckB.deck" --evidence "$T/base_stuck.json"
	grep -q '^  STUCK: pair 1 base ' "$OUT" && grep -q 'deckC.deck|' "$T/base_stuck.json" \
		|| fail "base_stuck: $(cat "$T/base_stuck.json" 2>&1)"$'\n'"$(cat "$OUT")"
	# SIM_BUDGET: a pair that could not end inside it is not started, is listed
	# as not compared, fails the run, and is left out of the evidence.
	expect budget 1 "$REPO" SIM_TIMEOUT=60 SIM_BUDGET=110 FAKE_GODOT_HANG=head FAKE_GODOT_HANG_CARD=ESD01-003 -- \
		--jobs 1 --no-cache --stream --evidence "$T/budget.json" \
		--pair "@$T/deckC.deck|@$T/deckB.deck" --pair "@$T/deckC.deck|@$T/deckA.deck"
	grep -q '^  NOT COMPARED: pair 2 (.*deckA.*, HARD v HARD): ' "$OUT" || fail "budget: pair 2 not listed"$'\n'"$(cat "$OUT")"
	grep -q '^STARTED HARD v HARD, pair 2/2' "$OUT" && fail "budget: pair 2 started"
	grep -q '"exercised": {}' "$T/budget.json" || fail "budget: evidence: $(cat "$T/budget.json" 2>&1)"

	# ... and without --stream no STARTED lines: a local report is as it was.
	grep -q '^STARTED' "$T/identical.out" && fail "identical: STARTED lines without --stream"

	# ... a trace replay that hangs gets only what is left of the budget, and
	# once that is gone the rest are skipped, so the run still ends with its
	# report and evidence.
	expect replay_budget 1 "$REPO" SIM_TIMEOUT=60 SIM_BUDGET=110 SIM_TRACE_MAX=3 FAKE_GODOT_SPLIT=1 \
		FAKE_GODOT_HANG_REPLAY=head -- --no-cache --pair "$PAIR" --evidence "$T/replay_budget.json"
	grep -q '^  TRACE game=1 stopped after 60s: ' "$OUT" || fail "replay_budget: hung replay not named"$'\n'"$(cat "$OUT")"
	grep -q '^  TRACE game=2 stopped after [0-5]\?[0-9]s: ' "$OUT" || fail "replay_budget: replay 2 not capped"$'\n'"$(cat "$OUT")"
	grep -q '^  TRACE game=3 skipped: .*SIM_BUDGET' "$OUT" || fail "replay_budget: replay 3 not skipped"$'\n'"$(cat "$OUT")"
	grep -q 'deckA.deck|' "$T/replay_budget.json" || fail "replay_budget: evidence: $(cat "$T/replay_budget.json" 2>&1)"
	# ... and with a budget the base is imported before any pair starts, not by
	# a replay after the cache served every base run.
	expect budget_warm 0 "$REPO" -- --pair "$PAIR"
	expect budget_import 1 "$REPO" SIM_BUDGET=3600 SIM_TIMEOUT=60 FAKE_GODOT_IMPORT_FAIL=base -- --pair "$PAIR"
	grep -q '^FAIL: import of the base worktree' "$OUT" || fail "budget_import: base not imported up front"$'\n'"$(cat "$OUT")"

	# ... a pair whose subshell died under one matchup has no result, though the
	# other matchup compared it.
	expect killed_pair 1 "$REPO" FAKE_GODOT_KILL_PAIR=KAIJU FAKE_GODOT_HANG_CARD=ESD01-003 -- --bots HARD,KAIJU \
		--no-cache --pair "$PAIR" --pair "@$T/deckC.deck|@$T/deckB.deck" --evidence "$T/killed.json"
	grep -q '^  FAIL: pair 2 ended without a verdict' "$OUT" || fail "killed_pair: not named"$'\n'"$(cat "$OUT")"
	grep -q 'deckA.deck|' "$T/killed.json" && ! grep -q 'deckC.deck' "$T/killed.json" \
		|| fail "killed_pair: evidence: $(cat "$T/killed.json" 2>&1)"

	# 4. A changed card script no ability or passive of the head reached:
	#    unexercised, and it outranks log-only. Runs from a scratch worktree of
	#    HEAD carrying this tree's sim tooling plus a card edit.
	if git -C "$REPO" worktree add --detach "$T/repo" HEAD > /dev/null 2>&1; then
		WT="$T/repo"
		(cd "$REPO" && git ls-files --cached --others --exclude-standard tests/sim scripts/tools) | while read -r f; do
			[ -f "$REPO/$f" ] && mkdir -p "$WT/$(dirname "$f")" && cp -p "$REPO/$f" "$WT/$f"
		done
		printf '\nconst _VERDICT_TEST := 0\n' >> "$WT/scripts/effects/esd01/esd01_002.gd"
		expect unexercised 2 "$WT" -- --pair "$PAIR" --evidence "$T/unexercised.json"
		grep -q '^UNEXERCISED on this tree: ESD01-002' "$OUT" || fail "unexercised: ESD01-002 not flagged"$'\n'"$(cat "$OUT")"
		grep -q '"cards": \["ESD01-002"\]' "$T/unexercised.json" && ! grep -q '\["ESD01-002"\]}' "$T/unexercised.json" \
			|| fail "unexercised: evidence: $(cat "$T/unexercised.json" 2>&1)"
		expect exercised_evidence 0 "$WT" FAKE_GODOT_EFFECTS="ESD01-002=2" -- --pair "$PAIR" \
			--evidence "$T/exercised.json" --no-cache
		grep -q '|[^"]*": \["ESD01-002"\]}' "$T/exercised.json" \
			|| fail "exercised_evidence: ESD01-002 not under its pair: $(cat "$T/exercised.json" 2>&1)"
		# A card both changed and --cover'ed is listed once (hunterdurbin/godzilla-sim-issue-tracker#212 item 3).
		expect unexercised_and_covered 2 "$WT" -- --pair "@$T/deckB.deck|@$T/deckB.deck" --cover ESD01-002
		grep -q '^UNEXERCISED on this tree: ESD01-002 (identical' "$OUT" \
			|| fail "unexercised_and_covered: not listed exactly once"$'\n'"$(cat "$OUT")"
		expect unexercised_log_only 2 "$WT" FAKE_GODOT_HEAD_EVENTS="log:card_played=7 passive_kind:cannot_move=0" \
			-- --pair "$PAIR"
		# ... while one it reached is not, and the log-only verdict stands.
		expect exercised_log_only 3 "$WT" FAKE_GODOT_HEAD_EVENTS="log:card_played=7 passive_kind:cannot_move=0" \
			FAKE_GODOT_EFFECTS="ESD01-002=2" -- --pair "$PAIR" --no-cache
		# An intent-to-add entry cannot be snapshotted: the run stops before any
		# game and names it instead of diffing HEAD vs HEAD.
		printf 'x\n' > "$WT/ita_verdict_test.txt"
		git -C "$WT" add -N ita_verdict_test.txt
		expect intent_to_add 1 "$WT" -- --pair "$PAIR"
		git -C "$WT" reset -q ita_verdict_test.txt
		rm -f "$WT/ita_verdict_test.txt"
		grep -q '^FAIL: intent-to-add entries cannot be snapshotted: ita_verdict_test.txt' "$OUT" \
			|| fail "intent_to_add: cause not named"$'\n'"$(cat "$OUT")"
		grep -q 'failed before any game' "$OUT" || fail "intent_to_add: ran games"$'\n'"$(cat "$OUT")"
	else
		fail "could not make a scratch worktree; unexercised cases skipped"
	fi

	# 5. --jobs N does not change the report: identical, log-only, split (two
	#    matchups), and (in the scratch worktree) unexercised.
	expect_jobs jobs_identical 0 "$REPO" -- "${PAIRS3[@]}"
	expect_jobs jobs_log_only 3 "$REPO" FAKE_GODOT_HEAD_EVENTS="log:card_played=7 passive_kind:cannot_move=0" \
		-- "${PAIRS3[@]}"
	expect_jobs jobs_split 1 "$REPO" FAKE_GODOT_SPLIT=1 -- --bots HARD,KAIJU "${PAIRS3[@]}"
	[ -n "$WT" ] && expect_jobs jobs_unexercised 2 "$WT" -- "${PAIRS3[@]}"

	# 6. A changed card script whose path has a space is judged whole, not
	#    split into words (hunterdurbin/godzilla-sim-issue-tracker#212 item 6): an untracked copy of ESD01-002's
	#    script that the set file now names, which no ability reached.
	if [ -n "$WT" ]; then
		git -C "$WT" checkout -q -- scripts/effects/esd01/esd01_002.gd
		cp "$WT/scripts/effects/esd01/esd01_002.gd" "$WT/scripts/effects/esd01/esd01_002 copy.gd"
		sed -i.bak 's|res://scripts/effects/esd01/esd01_002.gd|res://scripts/effects/esd01/esd01_002 copy.gd|' \
			"$WT/scripts/cards/sets/card_set_esd01.gd" && rm -f "$WT/scripts/cards/sets/card_set_esd01.gd.bak"
		expect space_in_path 2 "$WT" -- --pair "$PAIR"
		grep -q '^UNEXERCISED on this tree: ESD01-002 (identical' "$OUT" \
			|| fail "space_in_path: ESD01-002 not flagged"$'\n'"$(cat "$OUT")"
		# Restore the set file and drop the copy, so no case added below runs on them.
		git -C "$WT" checkout -q -- scripts/cards/sets/card_set_esd01.gd
		rm -f "$WT/scripts/effects/esd01/esd01_002 copy.gd"
		[ -z "$(git -C "$WT" status --porcelain -- scripts/cards scripts/effects)" ] \
			|| fail "space_in_path: scratch set file / script copy left behind"
	fi
	# A bad --jobs is a bad argument.
	expect jobs_bad 4 "$REPO" -- --jobs 0 --pair "$PAIR"

	if [ "$FAILS" -gt 0 ]; then
		echo "test_sim_verdicts: $FAILS failure(s)"
		exit 1
	fi
	echo "test_sim_verdicts: all cases pass"
}
main "$@"; exit $?
