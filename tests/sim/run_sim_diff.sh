#!/bin/bash
# Seed-matched bot-sim behavioral diff: the working tree vs a base ref.
#
# Usage: ./tests/sim/run_sim_diff.sh <godot> [base_ref] [games] [p1] [p2] [deck1] [deck2] [seed]
#                                    [--pair "deckA|deckB"]... [--pairs-file <file>]...
#                                    [--bots "P1[:P2],..."] [--tier smoke|fast|full|auto]
#                                    [--pairs auto] [--cover <id,...>]... [--jobs N] [--no-cache]
#                                    [--stream] [--evidence <file>]
#   defaults: main 50 HARD HARD @tests/sim/decks/esd01_starter.deck
#             @tests/sim/decks/esd02_starter.deck 424242 (committed copies of
#             the "ESD01 Starter" / "ESD02 Starter" decklists; tests/sim/README.md)
#   p1/p2 are BotConfig.Difficulty names (EASY NORMAL HARD KAIJU).
#   --bots runs every pair once per bot matchup ("KAIJU,HARD" = KAIJU v
#   KAIJU and HARD v HARD; "KAIJU:HARD" = KAIJU v HARD), all matchups in
#   parallel on the same two imported worktrees; p1/p2 are then ignored.
#   Repeated matchups run once. Each matchup's report prints in --bots
#   order once all have finished (progress: tests/sim/sim_statusline.sh);
#   card coverage is judged once, over every matchup and pair.
#   Logs live in $WORK/<P1>-<P2>/ (one dir per matchup, also for one).
#   --pairs-file (repeatable) reads "deckA|deckB" lines (# comments and
#   blank lines skipped), e.g. tests/sim/pairs/ebp05.txt.
#   A deck is a decklist name or @<path> to a .deck file (e.g. a committed
#   @tests/sim/decks/cov_*.deck; relative paths resolve against this repo).
#   --pair (repeatable, anywhere in the args) runs several deck pairs against
#   ONE imported base worktree; when given, deck1/deck2 are ignored.
#   --tier smoke|fast|full|auto picks the bots when --bots is not given (it
#   wins over p1/p2): smoke = HARD, 5 games unless [games] is given, and the
#   pairs of --pairs auto limited to the changed cards' pairs plus
#   control.txt (it implies --pairs auto); fast = HARD; full = KAIJU,HARD;
#   auto = smoke (the report says when the change reaches the KAIJU planner,
#   which the nightly sweep covers). The report opens with a "Tier:" line
#   naming the choice and why (sim_plan.py).
#   --pairs auto adds the pairs the diff needs: per changed card script the
#   deck that plays it (committed decks first) against a starter, control.txt
#   and every pairs/*.txt set for a shared engine change (scripts/core/,
#   scripts/effects/ outside the set dirs), control.txt for a bot change;
#   cards no deck plays are listed up front ("Pairs:" lines). Explicit
#   --pair / --pairs-file still run, ahead of the auto ones. A changed
#   card always gets its own pair; a --cover id a deck of theirs (or of a
#   control / set pair) plays gets none ("Pairs: <id> played by <deck>").
#   --cover <id,...> (repeatable; ids accumulate) names unchanged cards the
#   change depends on: --pairs auto (and smoke / auto) picks a deck for each
#   like a changed card's ("Pairs: + <pair> (covers <id>)"), an id no deck
#   plays is named UNCOVERED before the run, and so is (without --pairs
#   auto) an id no deck of the explicit / default pairs plays; the run is
#   UNEXERCISED (2) when an id is in neither deck of any head
#   game (presence, from the [SimDeck] lines the head runs print, else the
#   pair's deck specs: a passive card resolves nothing). An empty value or a card id no
#   scripts/cards/sets/ file declares is a bad argument (4).
#   --jobs N (env SIM_JOBS) runs up to N pairs at once within each matchup
#   (default: cores / (2 * matchups), at least 1; --jobs 1 runs pairs one
#   after another). Reports, STATUS and exit code do not depend on it; the
#   matchup's pairs print in input order once all have finished.
#   --no-cache replays every base game instead of reading or writing the
#   base cache (below).
#   --stream (the Nightly Sim) prints "STARTED <matchup>, pair i/N: A | B"
#   when a pair starts and the pair's report block, under
#   "=== <matchup>, pair i/N ===", as soon as that pair finishes, instead of
#   each matchup's blocks once all have finished. Verdict unchanged.
#   --evidence <file> writes the pairs compared and, per pair, the changed
#   cards it exercised (card_coverage.py --evidence). A pair is compared when,
#   under every matchup, this tree played every game of it and its comparison
#   ran to the end.
#   A sim still running after SIM_TIMEOUT s (env, default 3600) is stopped;
#   its pair prints a "STUCK:" line naming it and fails, and a game the
#   stopped run never finished is not replayed for its TRACE.
#   SIM_BUDGET s (env, default 0 = none): a pair is not started when
#   SIM_TIMEOUT more seconds would pass it; it prints a "NOT COMPARED:" line
#   and fails. A TRACE replay gets at most what is left of it: one still running
#   then is stopped, and with under 10 s left it is skipped. The base is then
#   imported up front, even when the cache holds every base run.
#
# Base cache: a base run's log is stored under <main repo>/.godot/sim_cache/
# (env SIM_CACHE_DIR overrides), keyed by everything that feeds it (base
# commit, the snapshot's runner script, the Godot binary, games, seed,
# matchup, the decks' contents, --only-game/--trace, KAIJU_DEBUG;
# base_cache.py), and replayed from there on the next run with the same key
# — the base worktree is then not even imported. Only complete runs without
# a SCRIPT ERROR are stored, never a seed-0 (random) run; entries are
# renamed into place, so a killed or concurrent run never leaves a half
# entry, and pruned after 30 days unreplayed.
#
# Builds two detached worktrees, each imported headless once: base_ref, and
# a snapshot of THIS working tree taken at start (HEAD + tracked changes via
# `git stash create`, which leaves the stash stack alone, + untracked files
# that are not ignored). Head runs from the snapshot, and so does every
# helper this script runs or sources, while this file is parsed whole
# before it runs (main, below): editing the tree during a run, this script
# included, is harmless. The base gets the snapshot's
# bot_simulation_runner.gd (so both sides run the same harness and accept
# the same args). Per pair both sims run in parallel; it reports:
#   - [SimResult] lines that differ (empty = no bot-visible behavior change)
#   - SPLIT: per game whose [SimTurn] trace differs, the last shared turn
#     line and the first differing one, base vs head (first_divergence.py),
#     so every divergence traces to the turn and monsters it started from
#   - TRACE: the first SIM_TRACE_MAX (default 3) split games replayed alone
#     on both trees with --only-game=N --trace; trace_divergence.py prints
#     the first differing [SimTrace] line (a log token, an ability resolving,
#     or a turn-start pile snapshot), which names the cause
#   - EVENTS: the rule-event counts ([SimEvents]: GameEvents signals,
#     log token types such as log:burst_played, passive_kind:<kind>) and
#     per-card ability and passive counts ([SimEffects] as ability:<card_id>,
#     [SimPassives] as passive:<card_id>) that moved base -> head
#     (a moved count fails; one that moved only among log:* token types
#     gives the log-only verdict, 3, when nothing else differs; a signal /
#     token type only one tree has is listed as added / removed and does not);
#     the full table, which shows whether a path ran at all, is
#     $WORK/<P1>-<P2>/events<n>.txt (event_counts.py)
#   - per side: games completed, P1 wins, SCRIPT ERROR count, [SimInvariant]
#     count (card conservation breaks; the runner is copied into base, so a
#     break already on base_ref shows on both sides), and
#     KAIJU plan-divergence count (the [SimKaiju] line, the KAIJU
#     replay-parity metric: the planner's cached plan stopped matching the
#     live game; "?" for a base tree older than the count)
# and, per --cover id, the head games that had it in either deck, per
# matchup and pair and in total (card_coverage.py --cover);
# and finally, per changed card script (scripts/effects/<set>/*.gd in the
# snapshot differing from base_ref, incl. untracked): how many times its abilities started
# resolving plus how many times its passive effects were applied and changed
# an outcome, base -> head, per matchup and pair and in total ([SimEffects]
# + [SimPassives] lines; card_coverage.py). A card is UNEXERCISED when its
# head total over every matchup is 0, or, when its script changed only in
# bot hooks (bot_* / get_bot_*) or by gaining trailing func parameters, when
# no pair's deck runs it: the [SimResult] diff says nothing about it — pick
# decks that run it (decks_with_cards.sh). A script whose only change is
# bot_* hooks appending defaulted params (same body) is never UNEXERCISED.
# The split per card is in the EVENTS table (ability:<id> / passive:<id>).
# Exit status (also printed as the final "STATUS: <n> (...)" line):
#   0 = identical results and no script errors or invariant breaks on this tree;
#   1 = results differ / splits / event counts differ / script errors /
#       invariant breaks / missing games (any pair);
#   2 = otherwise clean (or log-only), but some changed card was UNEXERCISED
#       or some --cover id was in no head game's deck;
#   3 = log-only: every [SimResult] identical, no split, no script error,
#       invariant break or KAIJU plan divergence ([SimKaiju])
#       on this tree, and the only
#       counts that moved are log:* token types (listed with their deltas
#       under EVENTS:); an ability:, passive:, passive_kind: or GameEvents
#       signal count that moved still gives 1;
#   4 = bad arguments (games / seed not integers, p1/p2 not a difficulty,
#       a --pair without "|", an empty or unknown --cover id): nothing ran. A deck name passed as a
#       positional arg (e.g. `--pair "A" "B"`) lands here instead of
#       running unmatched seeds.
#   A deck that names no .deck file (an unknown decklist name, a missing
#   @file): the runner prints `[SimFatal] <reason>` before any game (its
#   [SimDeck] lines otherwise name the file each side loaded); that pair
#   prints `FATAL (base|head): <reason>` in place of its comparison and
#   fails (STATUS 1), and its base log is never cached.
#   A worktree that cannot be made or imported (tests/import.sh fails: crash,
#   timeout, SCRIPT/Parse error) prints FAIL and ends the run with STATUS 1
#   before any game; a base imported late (a base run the cache misses after
#   all) prints FAIL in the report of each matchup that needed it, in place
#   of that pair's (or trace replay's) comparison.
set -u

# The whole body is one function, called on the last line together with
# `exit`: bash reads a script lazily, as it runs, so without this an edit to
# this file mid-run would splice the new bytes into the running one.
main() {
	REPO="$(cd "$(dirname "$0")/../.." && pwd)"

	POS=()
	PAIRS=()
	PAIR_FILES=()
	BOTS_ARG=""
	TIER_ARG=""
	PAIRS_ARG=""
	COVER_ARGS=()
	NO_CACHE=0
	STREAM=0
	EVIDENCE=""
	JOBS_ARG="${SIM_JOBS:-}"
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--pair) PAIRS+=("${2:?--pair needs \"deckA|deckB\"}"); shift 2 ;;
			--pair=*) PAIRS+=("${1#--pair=}"); shift ;;
			--pairs-file) PAIR_FILES+=("${2:?--pairs-file needs a file}"); shift 2 ;;
			--pairs-file=*) PAIR_FILES+=("${1#--pairs-file=}"); shift ;;
			--bots) BOTS_ARG="${2:?--bots needs \"P1[:P2],...\"}"; shift 2 ;;
			--bots=*) BOTS_ARG="${1#--bots=}"; shift ;;
			--jobs) JOBS_ARG="${2:?--jobs needs a number}"; shift 2 ;;
			--jobs=*) JOBS_ARG="${1#--jobs=}"; shift ;;
			--tier) TIER_ARG="${2:?--tier needs smoke, fast, full or auto}"; shift 2 ;;
			--tier=*) TIER_ARG="${1#--tier=}"; shift ;;
			--pairs) PAIRS_ARG="${2:?--pairs needs auto}"; shift 2 ;;
			--pairs=*) PAIRS_ARG="${1#--pairs=}"; shift ;;
			# Checked below (bad_args): an empty value is STATUS 4, not ${2:?}'s 1.
			--cover) COVER_ARGS+=("${2-}"); if [ "$#" -ge 2 ]; then shift 2; else shift; fi ;;
			--cover=*) COVER_ARGS+=("${1#--cover=}"); shift ;;
			--no-cache) NO_CACHE=1; shift ;;
			--stream) STREAM=1; shift ;;
			--evidence) EVIDENCE="${2:?--evidence needs a file}"; shift 2 ;;
			--evidence=*) EVIDENCE="${1#--evidence=}"; shift ;;
			*) POS+=("$1"); shift ;;
		esac
	done
	set -- "${POS[@]+"${POS[@]}"}"

	GODOT="${1:?usage: run_sim_diff.sh <godot> [base_ref] [games] [p1] [p2] [deck1] [deck2] [seed] [--pair \"A|B\"]... [--cover ID,...]...}"
	BASE_REF="${2:-main}"
	GAMES="${3:-}"
	P1="${4:-HARD}"
	P2="${5:-HARD}"
	DECK1="${6:-@tests/sim/decks/esd01_starter.deck}"
	DECK2="${7:-@tests/sim/decks/esd02_starter.deck}"
	SEED="${8:-424242}"
	TIMEOUT="${SIM_TIMEOUT:-3600}"
	# Seconds after the script's start by which every started pair must be able
	# to end (env SIM_BUDGET; 0 = no limit).
	BUDGET="${SIM_BUDGET:-0}"
	# Split games replayed with --trace per pair (env SIM_TRACE_MAX; 0 = off).
	TRACE_MAX="${SIM_TRACE_MAX:-3}"

	# Ends the run before any game: FAIL <reason>, then the STATUS verdict line.
	fail_run() {
		echo "FAIL: $1"
		echo "STATUS: 1 (failed before any game)"
		exit 1
	}
	# Reject misplaced args up front: a deck name that slips into a positional
	# slot would otherwise become the seed or game count, run unmatched games
	# and report a bogus behaviour diff.
	bad_args() {
		echo "run_sim_diff.sh: $1" >&2
		echo "usage: run_sim_diff.sh <godot> [base_ref] [games] [p1] [p2] [deck1] [deck2] [seed] [--pair \"A|B\"]... [--cover ID,...]..." >&2
		echo "STATUS: 4 (bad arguments)"
		exit 4
	}
	[ "${#POS[@]}" -le 8 ] || bad_args "too many positional args (${#POS[@]}): quote deck names; a pair is --pair \"A|B\""
	# Games: 5 for the smoke tier (and auto, which is smoke), else 50.
	if [ -z "$GAMES" ]; then
		case "$TIER_ARG" in
			smoke|auto) if [ -z "$BOTS_ARG" ]; then GAMES=5; else GAMES=50; fi ;;
			*) GAMES=50 ;;
		esac
	fi
	[[ "$GAMES" =~ ^[0-9]+$ ]] || bad_args "games must be an integer, got '$GAMES'"
	[[ "$SEED" =~ ^-?[0-9]+$ ]] || bad_args "seed must be an integer, got '$SEED'"
	PAIRS_AUTO=0
	case "$TIER_ARG" in
		""|smoke|fast|full|auto) ;;
		*) bad_args "--tier must be smoke, fast, full or auto, got '$TIER_ARG'" ;;
	esac
	case "$PAIRS_ARG" in
		"") ;;
		auto) PAIRS_AUTO=1 ;;
		*) bad_args "--pairs must be auto (named sets: --pairs-file), got '$PAIRS_ARG'" ;;
	esac
	# An explicit --bots wins over --tier. smoke (and auto, which is smoke)
	# plans its own pairs: the changed cards' plus control.txt.
	PAIRS_SMOKE=0
	TIER_NOTE=""
	if [ -n "$TIER_ARG" ] && [ -n "$BOTS_ARG" ]; then
		TIER_NOTE="Tier: --bots $BOTS_ARG given; --tier $TIER_ARG ignored"
		TIER_ARG=""
	elif [ -n "$TIER_ARG" ]; then
		case "$TIER_ARG" in
			full) BOTS_ARG="KAIJU,HARD" ;;
			*) BOTS_ARG="HARD" ;;
		esac
		case "$TIER_ARG" in smoke|auto) PAIRS_SMOKE=1; PAIRS_AUTO=1 ;; esac
	fi
	# Bot matchups as "P1:P2"; --bots replaces the positional p1/p2.
	BOTS=()
	if [ -n "$BOTS_ARG" ]; then
		IFS=',' read -r -a _bots <<< "$BOTS_ARG"
		for b in "${_bots[@]}"; do
			b="${b// /}"
			[ -n "$b" ] || continue
			case "$b" in *:*) ;; *) b="$b:$b" ;; esac
			# A repeated matchup would share one log dir with itself.
			case " ${BOTS[*]+"${BOTS[*]}"} " in *" $b "*) continue ;; esac
			BOTS+=("$b")
		done
		[ "${#BOTS[@]}" -gt 0 ] || bad_args "--bots needs at least one matchup, got '$BOTS_ARG'"
	else
		BOTS=("$P1:$P2")
	fi
	# Pair runs at once per matchup. Default: the cores divided by the Godot
	# processes one pair run holds (base + head), over the matchups running
	# side by side, so a run does not oversubscribe the machine.
	default_jobs() {
		local cores
		cores="$(getconf _NPROCESSORS_ONLN 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"
		JOBS=$((cores / (2 * ${#BOTS[@]})))
		[ "$JOBS" -ge 1 ] || JOBS=1
	}
	if [ -z "$JOBS_ARG" ]; then
		default_jobs
	else
		[[ "$JOBS_ARG" =~ ^[1-9][0-9]*$ ]] || bad_args "--jobs (SIM_JOBS) must be a positive integer, got '$JOBS_ARG'"
		JOBS="$JOBS_ARG"
	fi
	for m in "${BOTS[@]}"; do
		for side in "${m%%:*}" "${m#*:}"; do
			case "$side" in
				EASY|NORMAL|HARD|KAIJU) ;;
				*) bad_args "p1/p2 (and --bots sides) must be EASY, NORMAL, HARD or KAIJU, got '$side'" ;;
			esac
		done
	done
	for f in "${PAIR_FILES[@]+"${PAIR_FILES[@]}"}"; do
		case "$f" in /*) ;; *) [ -f "$f" ] || f="$REPO/$f" ;; esac
		[ -f "$f" ] || bad_args "--pairs-file: no such file '$f'"
		while IFS= read -r line || [ -n "$line" ]; do
			line="${line%%#*}"
			line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
			[ -n "$line" ] && PAIRS+=("$line")
		done < "$f"
	done
	for pair in "${PAIRS[@]+"${PAIRS[@]}"}"; do
		[[ "$pair" == *"|"* ]] || bad_args "--pair needs \"deckA|deckB\", got '$pair'"
	done
	# --cover ids, comma-separated, repeats accumulating; a repeated id once.
	# Unknown ids are refused once the snapshot exists (sim_plan.py cover).
	COVER=()
	for c in "${COVER_ARGS[@]+"${COVER_ARGS[@]}"}"; do
		# Any empty field (an empty value, a leading or trailing comma, ",,")
		# is refused; `read -a` would silently drop a trailing one.
		case ",${c// /}," in
			*,,*) bad_args "--cover needs card ids (\"ID,ID,...\"), got '$c'" ;;
		esac
		IFS=',' read -r -a _ids <<< "$c"
		for id in "${_ids[@]}"; do
			id="${id// /}"
			case " ${COVER[*]+"${COVER[*]}"} " in *" $id "*) continue ;; esac
			COVER+=("$id")
		done
	done

	# Physical path (no symlinks, no `//`): logs carry it, and the base cache
	# masks it by its exact spelling.
	WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/simdiff.XXXXXX")" && pwd -P)"
	BASE_WT="$WORK/base"
	HEAD_WT="$WORK/head"

	# Progress for the Claude Code status line (tests/sim/sim_statusline.sh):
	# one key=value file per run, written atomically, removed on exit.
	PROG_DIR="$REPO/.godot/sim_progress"
	PROG="$PROG_DIR/$$"
	GW="$WORK" # set per matchup: $WORK/<P1>-<P2>
	mkdir -p "$PROG_DIR" 2>/dev/null
	progress() { # <pair> <phase>
		printf 'label=%s v %s\ngames=%s\npairs=%s\npair=%s\nphase=%s\nwork=%s\n' \
			"$P1" "$P2" "$GAMES" "${#PAIRS[@]}" "$1" "$2" "$GW" > "$PROG.tmp$1" 2>/dev/null \
			&& mv -f "$PROG.tmp$1" "$PROG" 2>/dev/null
	}
	P1="${BOTS[0]%%:*}"; P2="${BOTS[0]#*:}"
	progress 0 import
	GROUP_PIDS=()
	BASE_JOB="" # the up-front ensure_base_wt, until waited for

	cleanup() {
		# Matchup subshells and the up-front base job first, so none starts
		# another Godot or `git worktree add` after the pkill below; then Godot;
		# then the worktrees.
		# Stopped before its children die: a running job would see its git or
		# import fail and still write base.failed.
		if [ -n "$BASE_JOB" ]; then
			kill -STOP "$BASE_JOB" 2>/dev/null
			pkill -9 -P "$BASE_JOB" 2>/dev/null # its git / import
			kill -9 "$BASE_JOB" 2>/dev/null
			# Reaped here: bash would print "Killed: 9" after the STATUS line.
			wait "$BASE_JOB" 2>/dev/null
		fi
		for gp in "${GROUP_PIDS[@]+"${GROUP_PIDS[@]}"}"; do
			pkill -9 -P "$gp" 2>/dev/null # its pair subshells
			kill -9 "$gp" 2>/dev/null
			rm -f "$PROG_DIR/$gp" "$PROG_DIR/$gp".tmp*
		done
		pkill -9 -f "$BASE_WT" 2>/dev/null
		pkill -9 -f "$HEAD_WT" 2>/dev/null
		# Their own user dirs (tests/import.sh gave each one; tests/agent_user_dir.sh).
		if [ -f "$REPO/tests/agent_user_dir.sh" ]; then
			source "$REPO/tests/agent_user_dir.sh"
			agent_user_dir_remove "$BASE_WT"
			agent_user_dir_remove "$HEAD_WT"
		fi
		# -f -f: a `worktree add` killed midway leaves its entry locked.
		git -C "$REPO" worktree remove -f -f "$BASE_WT" 2>/dev/null
		git -C "$REPO" worktree remove -f -f "$HEAD_WT" 2>/dev/null
		rm -f "$PROG" "$PROG".tmp*
	}
	trap cleanup EXIT

	# Snapshot the working tree: a commit object of HEAD + tracked changes
	# (`git stash create` does not touch the stash stack; empty output with
	# exit 0 = no changes), then the untracked, non-ignored files copied on top.
	# An intent-to-add (`git add -N`) entry cannot be snapshotted: `stash
	# create` fails on it (or, on a git that tolerates it, leaves its content
	# out, and the untracked copy below skips it as indexed), so refuse it
	# up front. A failed `stash create` must stop the run too: falling back to
	# HEAD would drop every tracked change and diff the base against itself.
	local intent_to_add snap_err snap_failure
	intent_to_add="$(git -C "$REPO" diff --name-only --diff-filter=A | tr '\n' ' ')"
	[ -z "$intent_to_add" ] || fail_run "intent-to-add entries cannot be snapshotted: ${intent_to_add}- \`git reset <file>\` them or \`git add\` them fully"
	snap_err="$(mktemp "${TMPDIR:-/tmp}/simsnap.XXXXXX")" || fail_run "cannot create a temp file for the snapshot"
	if ! SNAP="$(git -C "$REPO" stash create 2>"$snap_err")"; then
		snap_failure="$(tr '\n' ' ' < "$snap_err")"
		rm -f "$snap_err"
		fail_run "git stash create failed, cannot snapshot the working tree: $snap_failure"
	fi
	rm -f "$snap_err"
	[ -n "$SNAP" ] || SNAP="$(git -C "$REPO" rev-parse HEAD)"
	git -C "$REPO" worktree add --detach "$HEAD_WT" "$SNAP" >/dev/null 2>&1 \
		|| fail_run "cannot create the working-tree snapshot"
	git -C "$REPO" ls-files --others --exclude-standard -z \
		| rsync -a --from0 --files-from=- "$REPO/" "$HEAD_WT/" \
		|| fail_run "cannot copy untracked files into the snapshot"

	# Pin the base to its commit now: a branch name moved mid-run (a merge in
	# this tree) would otherwise make the coverage diff below compare against a
	# different commit than the base games ran on.
	BASE_SHA="$(git -C "$REPO" rev-parse --verify --quiet "$BASE_REF^{commit}")" \
		|| fail_run "no commit for base_ref $BASE_REF"

	# --tier auto / --pairs auto: read what the diff touches (sim_plan.py, from
	# the snapshot). Output: "Tier:" / "Pairs:" lines at the head of the report.
	PLAN_PY="$HEAD_WT/tests/sim/sim_plan.py"
	# --cover: refuse ids no set file declares; keep the UNCOVERED notes for
	# ids no deck plays and, without --pairs auto (which prints its own), for
	# ids no deck of the explicit / default pairs plays.
	COVER_NOTES=""
	if [ "${#COVER[@]}" -gt 0 ]; then
		decks_flag=()
		if [ "$PAIRS_AUTO" -eq 0 ]; then
			decks_flag=(--decks)
			for pair in "${PAIRS[@]-"$DECK1|$DECK2"}"; do decks_flag+=("${pair%%|*}" "${pair#*|}"); done
		fi
		cover_plan="$(python3 "$PLAN_PY" cover --repo "$HEAD_WT" --cover "${COVER[@]}" \
			"${decks_flag[@]+"${decks_flag[@]}"}")" || fail_run "sim_plan.py cover failed"
		unknown="$(printf '%s\n' "$cover_plan" | sed -n 's/^unknown	//p' | tr '\n' ' ')"
		[ -z "$unknown" ] || bad_args "--cover: unknown card id(s) ${unknown% } (no scripts/cards/sets/ file declares them)"
		COVER_NOTES="$(printf '%s\n' "$cover_plan" | sed -n 's/^note	//p')"
	fi
	if [ "$TIER_ARG" = "auto" ]; then
		plan="$(python3 "$PLAN_PY" tier --repo "$HEAD_WT" --base "$BASE_SHA")" || fail_run "sim_plan.py tier failed"
		tier="$(printf '%s' "$plan" | cut -f2)"
		echo "Tier: auto -> $tier ($GAMES games HARD v HARD; $(printf '%s' "$plan" | cut -f3))"
	elif [ "$TIER_ARG" = "smoke" ]; then
		echo "Tier: smoke (HARD v HARD, $GAMES games; the changed cards' pairs plus control.txt)"
	elif [ -n "$TIER_ARG" ]; then
		echo "Tier: $TIER_ARG (--tier $TIER_ARG: bots ${BOTS_ARG//,/ + })"
	elif [ -n "$TIER_NOTE" ]; then
		echo "$TIER_NOTE"
	fi
	if [ "$PAIRS_AUTO" -eq 1 ]; then
		smoke_flag=()
		[ "$PAIRS_SMOKE" -eq 1 ] && smoke_flag=(--smoke)
		cover_flag=()
		[ "${#COVER[@]}" -gt 0 ] && cover_flag=(--cover "${COVER[@]}")
		# The explicit pairs: an id one of their decks plays needs no pair.
		given_flag=()
		[ "${#PAIRS[@]}" -gt 0 ] && given_flag=(--given "${PAIRS[@]}")
		plan="$(python3 "$PLAN_PY" pairs --repo "$HEAD_WT" --base "$BASE_SHA" "${smoke_flag[@]+"${smoke_flag[@]}"}" \
			"${cover_flag[@]+"${cover_flag[@]}"}" "${given_flag[@]+"${given_flag[@]}"}")" \
			|| fail_run "sim_plan.py pairs failed"
		auto_n=0
		given_n=0    # planned pairs an explicit --pair / --pairs-file already runs
		played=""    # --cover ids a deck already in the run plays (no pair planned)
		cards_n=0    # changed card scripts (sim_plan.py's `cards` line)
		while IFS=$'\t' read -r kind a b; do
			case "$kind" in
				pair)
					dup=0
					for existing in "${PAIRS[@]+"${PAIRS[@]}"}"; do [ "$existing" = "$a" ] && dup=1; done
					if [ "$dup" -eq 1 ]; then given_n=$((given_n + 1)); continue; fi
					PAIRS+=("$a")
					auto_n=$((auto_n + 1))
					echo "Pairs: + $a ($b)" ;;
				played)
					played="${played:+$played }$a"
					echo "Pairs: $a played by $b" ;;
				cards) cards_n="$a" ;;
				note) echo "Pairs: $a" ;;
			esac
		done <<< "$plan"
		if [ "$auto_n" -eq 0 ]; then
			why=""
			if [ "$given_n" -eq 1 ]; then
				why="its 1 planned pair was already given by --pair / --pairs-file"
			elif [ "$given_n" -gt 1 ]; then
				why="its $given_n planned pairs were already given by --pair / --pairs-file"
			fi
			[ -n "$played" ] && why="${why:+$why; }a deck already in the run plays $played"
			# Card scripts changed yet none got a pair: every one is
			# UNCOVERED or names no card (the notes above say which).
			changed="no card script or engine file changed"
			[ "$cards_n" -gt 0 ] && changed="no deck plays the changed cards"
			if [ -n "$why" ]; then
				echo "Pairs: auto added none ($why)"
			elif [ "${#COVER[@]}" -gt 0 ]; then
				echo "Pairs: auto added none ($changed; no --cover id a deck plays needed a new pair)"
			else
				echo "Pairs: auto added none ($changed)"
			fi
		fi
	elif [ -n "$COVER_NOTES" ]; then
		printf '%s\n' "$COVER_NOTES" | sed 's/^/Pairs: /'
	fi
	[ "${#PAIRS[@]}" -gt 0 ] || PAIRS=("$DECK1|$DECK2")

	# @relative -> @/abs/path in the snapshot, so the base worktree (which may
	# not have the deck file) reads the same deck.
	resolve_deck() {
		case "$1" in
			@/*|@res://*) printf '%s' "$1" ;;
			@*) printf '@%s/%s' "$HEAD_WT" "${1#@}" ;;
			*) printf '%s' "$1" ;;
		esac
	}

	# Import a tree once (class-name cache) with the snapshot's tests/import.sh:
	# its wedge guard (headless Godot may hang at exit) and its verdict (a crash,
	# timeout or SCRIPT/Parse error fails). Its digest goes to <log>, its full
	# log into $WORK. Returns its status.
	import_tree() { # <dir> <log>
		TMPDIR="$WORK" "$HEAD_WT/tests/import.sh" "$GODOT" "$1" > "$2" 2>&1
	}

	# The base worktree at BASE_SHA with the snapshot's runner, imported; made
	# once, by whichever caller gets here first (a matchup subshell may need it
	# only for a trace replay the cache misses). Returns 1 when it failed, after
	# printing the FAIL line, which base.failed carries to every caller waiting.
	# The lock is an exclusive create (noclobber: O_EXCL), not `mkdir`: on the
	# Ubuntu 26.04 CI runner, `mkdir` reported success to two callers racing
	# for the same directory, and their two `git worktree add`s wrecked each
	# other (hunterdurbin/godzilla-sim-issue-tracker#205).
	ensure_base_wt() {
		[ -f "$WORK/base.ready" ] && return 0
		if (set -o noclobber; : > "$WORK/base.lock") 2>/dev/null; then
			if ! git -C "$REPO" worktree add --detach "$BASE_WT" "$BASE_SHA" > "$WORK/base_wt.err" 2>&1 \
				|| ! cp "$HEAD_WT/tests/sim/bot_simulation_runner.gd" "$BASE_WT/tests/sim/bot_simulation_runner.gd" 2>> "$WORK/base_wt.err"; then
				echo "FAIL: cannot create the base worktree for $BASE_REF: $(tr '\n' ' ' < "$WORK/base_wt.err")" > "$WORK/base.failed.tmp"
			elif ! import_tree "$BASE_WT" "$WORK/import_base.log"; then
				echo "FAIL: import of the base worktree ($BASE_REF) failed; Import log: $WORK/import_base.log" > "$WORK/base.failed.tmp"
			else
				touch "$WORK/base.ready"
				return 0
			fi
			# Renamed into place: a waiter never reads it half written.
			mv -f "$WORK/base.failed.tmp" "$WORK/base.failed"
			cat "$WORK/base.failed"
			return 1
		fi
		while [ ! -f "$WORK/base.ready" ] && [ ! -f "$WORK/base.failed" ]; do sleep 1; done
		[ -f "$WORK/base.ready" ] && return 0
		cat "$WORK/base.failed"
		return 1
	}

	# Base cache (header; base_cache.py). Off for --no-cache and seed 0, which
	# the runner turns into a random seed.
	CACHE_DIR=""
	CACHE_OFF=""
	if [ "$NO_CACHE" -eq 1 ]; then
		CACHE_OFF="--no-cache"
	elif [ "$SEED" -eq 0 ]; then
		CACHE_OFF="seed 0 is random"
	else
		CACHE_DIR="${SIM_CACHE_DIR:-}"
		if [ -z "$CACHE_DIR" ]; then
			# The main checkout's .godot/ (ignored, a disposable cache like the
			# rest of .godot/): every worktree of this repo shares one cache.
			GIT_COMMON="$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
			[ -n "$GIT_COMMON" ] && CACHE_DIR="$(dirname "$GIT_COMMON")/.godot/sim_cache"
		fi
		if [ -z "$CACHE_DIR" ] || ! mkdir -p "$CACHE_DIR" 2>/dev/null; then
			CACHE_OFF="no cache dir${CACHE_DIR:+ ($CACHE_DIR not writable)}"
			CACHE_DIR=""
		fi
	fi
	CACHE_PY="$HEAD_WT/tests/sim/base_cache.py"
	# The key hashes named decks in every dir decklists.py looks them up in:
	# the one Godot reads (user://decklists), then $SIM_DECKLIST_DIR when set.
	DECKLIST_DIRS="$(python3 "$HEAD_WT/tests/sim/decklists.py" dirs)" \
		&& [ -n "$DECKLIST_DIRS" ] || fail_run "tests/sim/decklists.py dirs failed"
	KEY_DECK_DIRS=()
	while IFS= read -r d; do
		KEY_DECK_DIRS+=(--decklist-dir "$d")
	done <<< "$DECKLIST_DIRS"

	# The runner's args after `--` for <deck1> <deck2> [extra...], into SIM_ARGS.
	sim_args() {
		local d1="$1" d2="$2"
		shift 2
		SIM_ARGS=(--games="$GAMES" --seed="$SEED" --p1="$P1" --p2="$P2" --deck1="$d1" --deck2="$d2" "$@")
	}

	# Cache key of the base run for <deck1> <deck2> [extra...] (P1/P2 as set).
	base_key() {
		sim_args "$@"
		python3 "$CACHE_PY" key --base "$BASE_SHA" --runner "$HEAD_WT/tests/sim/bot_simulation_runner.gd" \
			--godot "$GODOT" --work "$WORK" "${KEY_DECK_DIRS[@]}" -- "${SIM_ARGS[@]}"
	}

	# [SimResult] lines a run of [extra...] must print: --only-game=N plays one.
	want_games() {
		case " $* " in *" --only-game="*) echo 1 ;; *) echo "$GAMES" ;; esac
	}

	# Import the base up front, alongside the head, unless the cache holds every
	# main base run (trace replays that miss import it then, ensure_base_wt).
	# The head imports while the keys are checked.
	import_tree "$HEAD_WT" "$WORK/import_head.log" &
	HEAD_IMPORT=$!
	NEED_BASE=1
	if [ -n "$CACHE_DIR" ]; then
		NEED_BASE=0
		for m in "${BOTS[@]}"; do
			P1="${m%%:*}"; P2="${m#*:}"
			for pair in "${PAIRS[@]}"; do
				k="$(base_key "$(resolve_deck "${pair%%|*}")" "$(resolve_deck "${pair#*|}")")"
				python3 "$CACHE_PY" has --cache "$CACHE_DIR" --key "$k" 2>/dev/null || NEED_BASE=1
			done
		done
		P1="${BOTS[0]%%:*}"; P2="${BOTS[0]#*:}"
	fi
	# With a budget, a late import (by a replay the cache misses) would run past
	# every check against it: import now, before the first one.
	[ "$BUDGET" -gt 0 ] && NEED_BASE=1
	# base.failed carries ensure_base_wt's FAIL line.
	if [ "$NEED_BASE" -eq 1 ]; then
		ensure_base_wt > /dev/null 2>&1 &
		BASE_JOB=$!
	fi
	# The head first: its failure need not wait out the base import (cleanup
	# kills that).
	if ! wait "$HEAD_IMPORT"; then
		sed 's/^/  /' "$WORK/import_head.log"
		fail_run "import of the working-tree snapshot (head) failed; Import log: $WORK/import_head.log"
	fi
	wait
	BASE_JOB=""
	if [ -f "$WORK/base.failed" ]; then
		[ -f "$WORK/import_base.log" ] && sed 's/^/  /' "$WORK/import_base.log"
		fail_run "$(sed 's/^FAIL: //' "$WORK/base.failed")"
	fi

	run_sim() { # <dir> <out> <deck1> <deck2> [extra runner args...]
		local dir="$1" out="$2" want
		shift 2
		want="$(want_games "$@")"
		sim_args "$@"
		"$GODOT" --headless --path "$dir" res://tests/sim/BotSimulationRunner.tscn -- \
			"${SIM_ARGS[@]}" > "$out" 2>&1 &
		local pid=$! elapsed=0
		while kill -0 "$pid" 2>/dev/null; do
			sleep 5; elapsed=$((elapsed + 5))
			grep -q '^\[SimEffects\]' "$out" && { sleep 1; break; }
			# Failed before (or instead of) a game: no more lines are coming.
			grep -q '^\[SimFatal\]' "$out" && break
			[ "$(grep -c '\[SimResult\]' "$out")" -ge "$want" ] && { sleep 3; break; }
			[ "$elapsed" -ge "$TIMEOUT" ] && { echo "TIMEOUT: $out" >> "$out"; break; }
		done
		kill -9 "$pid" 2>/dev/null
	}

	# A base run: replayed from the cache when it holds the key, else run on the
	# base worktree (made on first need) and stored when complete. Marks a
	# replayed log with <out>.cached; tallies $WORK/cache_{hits,runs}.
	run_base() { # <out> <deck1> <deck2> [extra runner args...]
		local out="$1" k=""
		shift
		rm -f "$out.cached"
		if [ -n "$CACHE_DIR" ]; then
			k="$(base_key "$@")"
			if [ -n "$k" ] && python3 "$CACHE_PY" restore --cache "$CACHE_DIR" --key "$k" --work "$WORK" --out "$out"; then
				touch "$out.cached"
				echo "$out" >> "$WORK/cache_hits"
				return 0
			fi
		fi
		echo "$out" >> "$WORK/cache_runs"
		ensure_base_wt > "$out" 2>&1 || return 1
		run_sim "$BASE_WT" "$out" "$@"
		[ -n "$k" ] && python3 "$CACHE_PY" store --cache "$CACHE_DIR" --key "$k" --work "$WORK" \
			--log "$out" --want "$(want_games "$@")" && echo "$out" >> "$WORK/cache_stored"
		return 0
	}

	# KAIJU plan divergences in a runner log: its [SimKaiju] count. A log
	# without one (a base tree older than the count, or a cached log from
	# before it) falls back to the KAIJU_DEBUG `plan DIVERGED` lines when it
	# has per-turn debug output at all (`[Kaiju] t<n> …`; the deck-profile
	# `[Kaiju]` lines print without debug), else "?" (unknown, like a count a
	# base predates).
	kaiju_diverged() { # <log>
		local n
		n="$(sed -n '/^\[SimKaiju\] diverged=[0-9][0-9]*$/{s/.*=//p;q;}' "$1")"
		if [ -z "$n" ]; then
			if grep -q '^\[Kaiju\] t[0-9]' "$1"; then n="$(grep -c 'plan DIVERGED' "$1")"; else n="?"; fi
		fi
		printf '%s' "$n"
	}

	summary() { # <label> <log>
		local res wins
		res=$(grep -c '\[SimResult\]' "$2")
		wins=$(grep '\[SimResult\]' "$2" | grep -c 'winner=0')
		printf '  %-5s games=%s/%s p1_wins=%s script_errors=%s invariants=%s kaiju_diverged=%s%s%s\n' "$1" \
			"$res" "$GAMES" "$wins" "$(grep -c 'SCRIPT ERROR' "$2")" "$(grep -c '\[SimInvariant\]' "$2")" \
			"$(kaiju_diverged "$2")" "$(grep -q '^TIMEOUT' "$2" && echo ' TIMEOUT')" \
			"$([ -f "$2.cached" ] && echo ' (cached)')"
	}

	# A base log that holds ensure_base_wt's FAIL line instead of games (a base
	# imported late, for a run the cache misses): print it, fail the matchup,
	# return 0 so the caller skips comparing against it.
	base_failed() { # <log>
		grep -q '^FAIL: ' "$1" || return 1
		sed -n 's/^FAIL: /  FAIL: /p' "$1"
		STATUS=1
	}

	# A runner that stopped on [SimFatal] (a deck that names no file): print
	# each side's reason, fail the matchup, return 0 so the caller skips
	# comparing runs that played no game.
	sim_fatal() { # <base log> <head log>
		local side log found=1
		for side in base head; do
			[ "$side" = base ] && log="$1" || log="$2"
			grep -q '^\[SimFatal\]' "$log" || continue
			sed -n "s/^\[SimFatal\] /  FATAL ($side): /p" "$log"
			found=0
		done
		[ "$found" -eq 0 ] && STATUS=1
		return $found
	}

	# Was one of <logs> stopped at SIM_TIMEOUT with game <g> unfinished?
	unfinished_at_timeout() { # <g> <log>...
		local g="$1" log
		shift
		for log in "$@"; do
			grep -q '^TIMEOUT' "$log" && ! grep -q "\[SimResult\] game=$g " "$log" && return 0
		done
		return 1
	}

	# One pair of one matchup (GW, P1, P2 as run_group set them), run in its
	# own subshell: prints its report block to stdout and leaves STATUS /
	# LOG_ONLY for the caller to save. Every file it writes is numbered by
	# <i>, so pairs running at once never share one.
	run_pair() { # <i> <deckA|deckB>
		local i="$1" pair="$2" d1 d2 g
		d1="${pair%%|*}"; d2="${pair#*|}"
		progress "$i" sim
		echo "[$i] Sim diff: $BASE_REF vs working tree (snapshot) | $GAMES games, seed $SEED, $P1 ($d1) vs $P2 ($d2)"
		run_base "$GW/base$i.log" "$(resolve_deck "$d1")" "$(resolve_deck "$d2")" &
		run_sim "$HEAD_WT" "$GW/head$i.log" "$(resolve_deck "$d1")" "$(resolve_deck "$d2")" &
		wait
		base_failed "$GW/base$i.log" && return 0
		sim_fatal "$GW/base$i.log" "$GW/head$i.log" && return 0
		summary base "$GW/base$i.log"
		summary head "$GW/head$i.log"
		local side
		for side in base head; do
			grep -q '^TIMEOUT' "$GW/$side$i.log" || continue
			echo "  STUCK: pair $i $side ($d1 | $d2, $P1 v $P2): stopped after ${TIMEOUT}s at $(grep -c '\[SimResult\]' "$GW/$side$i.log")/$GAMES games"
		done
		grep '\[SimResult\]' "$GW/base$i.log" > "$GW/base$i.res"
		grep '\[SimResult\]' "$GW/head$i.log" > "$GW/head$i.res"
		if diff "$GW/base$i.res" "$GW/head$i.res" > "$GW/diff$i.txt"; then
			echo "  RESULT: identical [SimResult] lines"
		else
			echo "  RESULT: $(grep -c '^>' "$GW/diff$i.txt") differing games:"
			sed 's/^/    /' "$GW/diff$i.txt"
			STATUS=1
		fi
		# Turn traces catch games that split mid-game, even ones that reconverge
		# on the same [SimResult]; the first differing [SimTurn] is where to look.
		python3 "$HEAD_WT/tests/sim/first_divergence.py" "$GW/base$i.log" "$GW/head$i.log" \
			> "$GW/split$i.txt"
		case $? in
			0) ;;
			1)
				echo "  SPLIT: $(grep -c '^game=' "$GW/split$i.txt") games' turn traces differ (last shared, then first differing [SimTurn]):"
				sed 's/^/    /' "$GW/split$i.txt"
				STATUS=1
				# Replay the first TRACE_MAX split games traced on both trees: the
				# first differing [SimTrace] line (log token, ability, pile
				# snapshot) is the cause, not just the turn it surfaced in.
				progress "$i" trace
				for g in $(awk -v max="$TRACE_MAX" '/^game=/{if (c >= max) exit; sub(/^game=/, ""); print; c++}' "$GW/split$i.txt"); do
					if unfinished_at_timeout "$g" "$GW/base$i.log" "$GW/head$i.log"; then
						echo "  TRACE game=$g skipped: a run of this pair was stopped at SIM_TIMEOUT before it finished the game"
						continue
					fi
					# A replay may take what is left of SIM_BUDGET, no more.
					local cap="$TIMEOUT"
					if [ "$BUDGET" -gt 0 ] && [ $((BUDGET - SECONDS)) -lt "$cap" ]; then
						cap=$((BUDGET - SECONDS))
						if [ "$cap" -lt 10 ]; then
							echo "  TRACE game=$g skipped: no time left in SIM_BUDGET (${BUDGET}s) to replay it"
							continue
						fi
					fi
					TIMEOUT="$cap" run_base "$GW/trace${i}_g${g}_base.log" "$(resolve_deck "$d1")" "$(resolve_deck "$d2")" --only-game="$g" --trace &
					TIMEOUT="$cap" run_sim "$HEAD_WT" "$GW/trace${i}_g${g}_head.log" "$(resolve_deck "$d1")" "$(resolve_deck "$d2")" --only-game="$g" --trace &
					wait
					base_failed "$GW/trace${i}_g${g}_base.log" && continue
					if [ "$BUDGET" -gt 0 ] && grep -q '^TIMEOUT' "$GW/trace${i}_g${g}_base.log" "$GW/trace${i}_g${g}_head.log"; then
						echo "  TRACE game=$g stopped after ${cap}s: a replay was still running (logs $GW/trace${i}_g${g}_{base,head}.log)"
						continue
					fi
					echo "  TRACE game=$g (first differing [SimTrace]; logs $GW/trace${i}_g${g}_{base,head}.log):"
					python3 "$HEAD_WT/tests/sim/trace_divergence.py" \
						"$GW/trace${i}_g${g}_base.log" "$GW/trace${i}_g${g}_head.log" | sed 's/^/    /'
					[ "${PIPESTATUS[0]}" -eq 0 ] && echo "    (traces match: the split needs games before $g; rerun them in order)"
				done ;;
			*) echo "  SPLIT: first_divergence.py failed (see its error above)"; STATUS=1 ;;
		esac
		# Rule events (GameEvents signals, log token types): a count that moved
		# is a divergence to explain; the full table shows which paths ran at all.
		EVENTS_DIFF=$(python3 "$HEAD_WT/tests/sim/event_counts.py" \
			"$GW/base$i.log" "$GW/head$i.log" "$GW/events$i.txt")
		case $? in
			0) if [ -n "$EVENTS_DIFF" ]; then
					echo "  EVENTS: no count moved; names only one tree has (all: $GW/events$i.txt):"
					printf '%s\n' "$EVENTS_DIFF" | sed 's/^/    /'
				else
					echo "  EVENTS: identical counts ($GW/events$i.txt)"
				fi ;;
			1) echo "  EVENTS: counts moved (base -> head; all: $GW/events$i.txt):"
				printf '%s\n' "$EVENTS_DIFF" | sed 's/^/    /'
				STATUS=1 ;;
			3) echo "  EVENTS: only log:* counts moved (base -> head (delta); all: $GW/events$i.txt):"
				printf '%s\n' "$EVENTS_DIFF" | sed 's/^/    /'
				LOG_ONLY=1 ;;
			*) echo "  EVENTS: event_counts.py could not compare (see its error above)"; STATUS=1 ;;
		esac
		[ "$(grep -c 'SCRIPT ERROR' "$GW/head$i.log")" -eq 0 ] || STATUS=1
		if grep -q '\[SimInvariant\]' "$GW/head$i.log"; then
			echo "  INVARIANT: card conservation broke on this tree (first 5):"
			grep -m 5 '\[SimInvariant\]' "$GW/head$i.log" | sed 's/^/    /'
			STATUS=1
		fi
		# The pair has a result only with every game of this tree's run (a base
		# run cut short still leaves one: the next base is past it). Written last,
		# so a pair whose subshell or matchup died earlier has none.
		if [ "$(grep -c '\[SimResult\]' "$GW/head$i.log")" -ge "$GAMES" ]; then
			: > "$GW/pair$i.compared"
		else
			STATUS=1
		fi
	}

	# One bot matchup over every pair, up to JOBS pairs at once; prints its
	# report (pairs in input order), returns its status.
	run_group() { # <P1> <P2> <log dir>
		P1="$1"; P2="$2"; GW="$3"
		mkdir -p "$GW"
		# This subshell's pid (bash 3.2 has no BASHPID): the status line reads
		# one progress file per running matchup and drops it once the pid exits.
		PROG="$PROG_DIR/$(exec sh -c 'echo "$PPID"')"
		local pair_pids=() slot_pids=() live=() p n lo i=0
		# Group exit: its progress files, and any pair subshell still running.
		trap 'rm -f "$PROG" "$PROG".tmp*; for p in ${pair_pids[@]+"${pair_pids[@]}"}; do [ "$p" = "-" ] || kill -9 "$p" 2>/dev/null; done' EXIT
		STATUS=0
		LOG_ONLY=0
		for pair in "${PAIRS[@]}"; do
			i=$((i + 1))
			# Wait for a free slot (bash 3.2 has no `wait -n`: poll the pids).
			while :; do
				live=()
				for p in ${slot_pids[@]+"${slot_pids[@]}"}; do
					kill -0 "$p" 2>/dev/null && live+=("$p")
				done
				slot_pids=(${live[@]+"${live[@]}"})
				[ "${#slot_pids[@]}" -lt "$JOBS" ] && break
				sleep 1
			done
			# No time left to end another pair inside SIM_BUDGET.
			if [ "$BUDGET" -gt 0 ] && [ $((SECONDS + TIMEOUT)) -gt "$BUDGET" ]; then
				: > "$GW/pair$i.skipped"
				echo "  NOT COMPARED: pair $i (${pair%%|*} | ${pair#*|}, $P1 v $P2): not started, ${SECONDS}s of the ${BUDGET}s SIM_BUDGET gone and a sim may take ${TIMEOUT}s" > "$GW/pair$i.out"
				echo "1 0" > "$GW/pair$i.status"
				pair_pids+=("-")
				continue
			fi
			(
				STATUS=0
				LOG_ONLY=0
				run_pair "$i" "$pair"
				echo "$STATUS $LOG_ONLY" > "$GW/pair$i.status"
			) > "$GW/pair$i.out" 2>&1 &
			pair_pids+=("$!")
			slot_pids+=("$!")
		done
		i=0
		for p in ${pair_pids[@]+"${pair_pids[@]}"}; do
			i=$((i + 1))
			[ "$p" = "-" ] || wait "$p"
			[ "$STREAM" -eq 1 ] || cat "$GW/pair$i.out"
			# A pair killed before it wrote its status failed.
			if read -r n lo 2>/dev/null < "$GW/pair$i.status"; then
				[ "$n" -eq 0 ] || STATUS=1
				[ "$lo" -eq 1 ] && LOG_ONLY=1
			else
				echo "  FAIL: pair $i ended without a verdict (see $GW/pair$i.out)"
				STATUS=1
			fi
		done
		pair_pids=()
		[ "$STATUS" -eq 0 ] && [ "$LOG_ONLY" -eq 1 ] && STATUS=3
		return $STATUS
	}

	# --stream: until every matchup has ended, print each pair's start and,
	# once its status file says it finished, its report. The pairs of a
	# matchup that died without one are printed last.
	stream_pairs() {
		local m gd i n="${#PAIRS[@]}" alive=1 gp
		while :; do
			[ "$alive" -eq 1 ] && alive=0
			for gp in "${GROUP_PIDS[@]}"; do
				kill -0 "$gp" 2>/dev/null && alive=1
			done
			for m in "${BOTS[@]}"; do
				gd="$WORK/${m%%:*}-${m#*:}"
				for ((i = 1; i <= n; i++)); do
					[ -s "$gd/pair$i.out" ] || continue
					if [ ! -f "$gd/pair$i.started" ] && [ ! -f "$gd/pair$i.skipped" ]; then
						echo "STARTED ${m%%:*} v ${m#*:}, pair $i/$n: ${PAIRS[$((i - 1))]}"
						: > "$gd/pair$i.started"
					fi
					[ -f "$gd/pair$i.shown" ] && continue
					[ -f "$gd/pair$i.status" ] || [ "$alive" -eq 0 ] || continue
					echo "=== ${m%%:*} v ${m#*:}, pair $i/$n ==="
					cat "$gd/pair$i.out"
					: > "$gd/pair$i.shown"
				done
			done
			[ "$alive" -eq 1 ] || break
			sleep 2
		done
	}

	rm -f "$PROG"
	GROUP_DIRS=()
	for m in "${BOTS[@]}"; do
		GROUP_DIRS+=("$WORK/${m%%:*}-${m#*:}")
		( run_group "${m%%:*}" "${m#*:}" "$WORK/${m%%:*}-${m#*:}" ) > "$WORK/${m%%:*}-${m#*:}.out" 2>&1 &
		GROUP_PIDS+=("$!")
	done
	[ "$STREAM" -eq 1 ] && stream_pairs
	GROUP_STATUS=()
	for gp in "${GROUP_PIDS[@]}"; do
		wait "$gp"
		GROUP_STATUS+=("$?")
	done
	GROUP_PIDS=()
	STATUS=0
	gi=0
	for m in "${BOTS[@]}"; do
		[ "${#BOTS[@]}" -gt 1 ] && echo "=== ${m%%:*} v ${m#*:} ==="
		cat "$WORK/${m%%:*}-${m#*:}.out"
		case "${GROUP_STATUS[$gi]}" in
			0) ;;
			3) [ "$STATUS" -eq 0 ] && STATUS=3 ;;
			*) STATUS=1 ;;
		esac
		gi=$((gi + 1))
	done
	# A KAIJU plan divergence anywhere on this tree (any matchup, any pair;
	# the [SimKaiju] count) is behaviour to trace, not logging.
	if [ "$STATUS" -eq 3 ]; then
		for hl in "$WORK"/*/head[0-9]*.log; do
			[ -f "$hl" ] || continue
			case "$(kaiju_diverged "$hl")" in
				0|"?") ;;
				*) echo "NOT LOG-ONLY: KAIJU plan DIVERGED on this tree"; STATUS=1; break ;;
			esac
		done
	fi

	# Changed card scripts and --cover ids -> coverage over every matchup and
	# pair at once (card_coverage.py: an effect change needs a head count > 0;
	# a bot-hint or added-parameter change needs a pair's deck that runs the
	# card; an inert bot_* defaulted-param change needs nothing; a --cover id
	# needs a head game with it in a deck).
	# NUL-separated into an array: a path with a space or glob character stays
	# one argument.
	CHANGED=()
	while IFS= read -r -d '' f; do CHANGED+=("$f"); done < <(
		{ git -C "$HEAD_WT" diff --name-only -z "$BASE_SHA" -- 'scripts/effects/*/*.gd';
			git -C "$HEAD_WT" ls-files -z --others --exclude-standard -- 'scripts/effects/*/*.gd'; } | sort -u -z)
	if [ "${#CHANGED[@]}" -gt 0 ] || [ "${#COVER[@]}" -gt 0 ] || [ -n "$EVIDENCE" ]; then
		DECKS=()
		for pair in "${PAIRS[@]}"; do
			DECKS+=("$(resolve_deck "${pair%%|*}")" "$(resolve_deck "${pair#*|}")")
		done
		GROUP_ARGS=()
		gi=0
		for m in "${BOTS[@]}"; do
			GROUP_ARGS+=(--group "${m%%:*}-${m#*:}" "${GROUP_DIRS[$gi]}")
			gi=$((gi + 1))
		done
		evidence_flags=()
		local i gd
		if [ -n "$EVIDENCE" ]; then
			NOT_COMPARED=()
			for ((i = 1; i <= ${#PAIRS[@]}; i++)); do
				for gd in "${GROUP_DIRS[@]}"; do
					[ -f "$gd/pair$i.compared" ] && continue
					NOT_COMPARED+=("$i")
					break
				done
			done
			evidence_flags=(--evidence "$EVIDENCE" --pair-names "${PAIRS[@]}"
				--not-compared ${NOT_COMPARED[@]+"${NOT_COMPARED[@]}"})
		fi
		UNEXERCISED=$(python3 "$HEAD_WT/tests/sim/card_coverage.py" --repo "$HEAD_WT" --base-ref "$BASE_SHA" \
			"${GROUP_ARGS[@]}" --pairs "${#PAIRS[@]}" --decks "${DECKS[@]}" --changed ${CHANGED[@]+"${CHANGED[@]}"} \
			--cover ${COVER[@]+"${COVER[@]}"} "${evidence_flags[@]+"${evidence_flags[@]}"}")
		if [ -n "$UNEXERCISED" ]; then
			echo "UNEXERCISED on this tree: $UNEXERCISED (identical results are no evidence for these)"
			{ [ "$STATUS" -eq 0 ] || [ "$STATUS" -eq 3 ]; } && STATUS=2
		fi
	fi
	if [ -n "$CACHE_DIR" ]; then
		count() { [ -f "$1" ] && wc -l < "$1" | tr -d ' ' || echo 0; }
		echo "Base cache: $(count "$WORK/cache_hits") hit(s), $(count "$WORK/cache_runs") base run(s) played ($(count "$WORK/cache_stored") stored) in $CACHE_DIR; ${SECONDS}s total"
	else
		echo "Base cache: off ($CACHE_OFF); ${SECONDS}s total"
	fi
	LOG_GLOB="$WORK/<P1>-<P2>/{base,head}<n>.log"
	echo "Logs: $LOG_GLOB"
	# Last line carries the verdict, so it survives `| grep` / `| tail` filters.
	case "$STATUS" in
		0) echo "STATUS: 0 (identical)" ;;
		2) echo "STATUS: 2 (unexercised)" ;;
		3) echo "STATUS: 3 (log-only: identical results, only log:* counts moved)" ;;
		*) echo "STATUS: $STATUS (differs, splits, event counts, script errors, invariant breaks, missing games or a FATAL deck)" ;;
	esac
	exit $STATUS
}
main "$@"; exit $?
