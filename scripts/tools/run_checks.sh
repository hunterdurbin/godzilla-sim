#!/bin/bash
# Run every mechanical check in scripts/tools/ — the one list that
# githooks/pre-commit and .github/workflows/tests.yml both call, so a new
# check is wired in one place (add a row to CHECKS below).
#
# Usage: scripts/tools/run_checks.sh [--staged] [--skip <check>]... [<godot>]
#   --staged  only the checks whose path filter matches a staged file
#             (pre-commit); default: every check.
#   --skip    don't run <check> (a CHECKS script name, e.g.
#             check_gdscript_warnings.py); repeatable.
#   <godot>   Godot binary for check_gdscript_warnings.py and
#             check_ability_declarations.py's validation (or set GODOT_BIN;
#             `godot` on PATH is the fallback). Skipped when none is found.
# Runs every selected check, then exits 1 if any failed, naming them.
# Under GitHub Actions (GITHUB_ACTIONS=true) each check's output is a
# collapsed ::group:: and each failure an ::error annotation naming the
# check, so the run summary shows which one failed
# (hunterdurbin/godzilla-sim-issue-tracker#46); there a missing Godot binary
# fails check_gdscript_warnings.py instead of skipping it — CI passes
# --skip for it, as its Unit Tests job runs it with Godot.
set -u
cd "$(dirname "$0")/../.." || exit 2

STAGED=0
GD_BIN="${GODOT_BIN:-}"
SKIP=()
while [ "$#" -gt 0 ]; do
	case "$1" in
		--staged) STAGED=1 ;;
		--skip)
			[ "$#" -ge 2 ] || { echo "run_checks: --skip needs a check name" >&2; exit 2; }
			SKIP+=("$2")
			shift
			;;
		-h|--help) sed -n '2,/^set -u$/{/^set -u$/d;p;}' "$0"; exit 0 ;;
		*) GD_BIN="$1" ;;
	esac
	shift
done
[ -n "$GD_BIN" ] || GD_BIN="$(command -v godot || true)"
GHA=0
[ "${GITHUB_ACTIONS:-}" = "true" ] && GHA=1

# <staged-path regex>|<check script> [args]. The regex is the set of files
# that can change the check's verdict; a full run ignores it.
CHECKS=(
	'\.gd$|engine_private_calls_allowlist\.txt$|check_engine_private_calls.py'
	'\.gd$|effect_handler_card_api_allowlist\.txt$|check_effect_handler_card_api.py'
	'^scripts/effects/.*\.gd$|card_monster_zone_checks_allowlist\.txt$|check_card_monster_zone_checks.py'
	'^scripts/effects/.*\.gd$|card_duplicate_helpers_allowlist\.txt$|check_card_duplicate_helpers.py'
	'^scripts/(core|effects)/.*\.gd$|engine_player_state_writes_allowlist\.txt$|check_card_mutations.py'
	'^scripts/effects/[^/]+\.gd$|check_effect_resolution_notes.py'
	'^scripts/(effects/[^/]+|core/.*)\.gd$|check_effect_controller_scope.py'
	'^scripts/effects/.*\.gd$|check_card_unawaited_coroutines.py'
	'\.gd$|check_typed_array_dynamic_calls.py'
	'\.gd$|check_player_input_contract.py'
	'^scripts/.*\.gd$|check_standby_entry_builders.py'
	'^(scripts|scenes)/.*\.gd$|check_monster_zone_writers.py'
	'^scripts/(core|effects)/.*\.gd$|check_zone_write_crush.py'
	'^(scripts|scenes)/.*\.gd$|check_clear_zone_owner.py'
	'^scripts/(core|effects)/.*\.gd$|check_engine_awaits.py'
	'^(tests/sim/test_.*\.sh|tests/test_import_noise\.sh|\.github/workflows/self-tests\.yml)$|check_self_test_paths.py'
	'^(scripts|scenes)/.*\.gd$|check_rage_writers.py'
	'^(scripts|scenes)/.*\.gd$|check_hand_discard_owner.py'
	'^(scenes|scripts/session|scripts/server)/.*\.gd$|check_board_intents.py'
	'^scripts/(effects/.*|cards/sets/card_set_.*)\.gd$|check_card_then_rule.py'
	'^scripts/(effects/.*|cards/sets/card_set_.*)\.gd$|check_card_condition_keyword_gate.py'
	'^scripts/(effects/.*|cards/sets/card_set_.*)\.gd$|^translations/cards\.csv$|check_card_mandatory_prompts.py'
	'^scripts/effects/.*\.gd$|check_card_turn_phase_reads.py'
	'^scripts/effects/.*\.gd$|check_card_base_source.py'
	'^scripts/effects/trigger_(gate|event|filters)\.gd$|check_trigger_gate_reads.py'
	'^scripts/.*\.gd$|check_ability_declarations.py'
	'^scripts/(core|effects)/.*\.gd$|check_docstring_signals.py'
	'^(scripts|scenes|tests|githooks)/|check_tracker_refs.py'
	'^(docs/tutorial/.*\.md|assets/tutorial/lessons/.*\.json|translations/strings\.csv)$|check_tutorial_step_keys.py'
	'^(scripts|scenes)/.*\.gd$|rank_up_rule_allowlist\.txt$|check_rank_up_rule_owner.py'
	'^(scripts|scenes)/.*\.gd$|check_log_message_tokens.py'
	'^scripts/replay/game_log\.gd$|check_log_kinds.py'
	'^scripts/effects/.*\.gd$|check_card_log_emits.py'
	'^scripts/effects/.*\.gd$|check_card_lasting_state.py'
	'\.gd$|\.gd\.uid$|check_gd_uid_pairs.py'
	'\.gd$|gdscript_warnings_allowlist\.txt$|check_gdscript_warnings.py'
	'^tests/sim/card_coverage\.py$|check_sim_card_coverage.py'
	'^(tests/sim/(run_sim_diff|test_base_cache|test_sim_verdicts|test_sim_plan)|tests/harness/run_harness|tests/run_unit_tests|scripts/tools/merge_ticket)\.sh$|check_shell_main_wrapper.py'
	'^scripts/tools/merge_ticket\.sh$|^tests/import\.sh$|check_merge_ticket.py'
	'^scripts/tools/run_checks\.sh$|check_run_checks.py'
	'^\.github/(scripts/nightly_accept_check\.py|workflows/nightly-sim\.yml)$|check_nightly_accept.py'
	'^tests/sim/(decklists|base_cache|card_coverage)\.py$|^tests/sim/(decks_with_cards|run_sim_diff)\.sh$|^tests/sim/(decks/.*\.deck|pairs/.*\.txt)$|^scripts/cards/decklist_manager\.gd$|check_sim_decklists.py'
)

# contains <needle> <item>...: is <needle> one of the items?
contains() {
	local needle="$1" item
	shift
	for item in "$@"; do
		[ "$item" = "$needle" ] && return 0
	done
	return 1
}

NAMES=()
for row in "${CHECKS[@]}"; do
	NAMES+=("${row##*|}")
done
for skip in "${SKIP[@]+"${SKIP[@]}"}"; do
	if ! contains "$skip" "${NAMES[@]}"; then
		echo "run_checks: --skip $skip: no such check in CHECKS" >&2
		exit 2
	fi
done

FILES=""
[ "$STAGED" -eq 1 ] && FILES="$(git diff --cached --name-only)"

# fail <check> <message>: record a failure; under GitHub Actions also
# annotate it (outside the check's group, so the log shows it unfolded).
FAILED=()
fail() {
	FAILED+=("$1")
	[ "$GHA" -eq 1 ] && echo "::error title=$1::$2"
	return 0
}

for row in "${CHECKS[@]}"; do
	check="${row##*|}"
	regex="${row%|*}"
	contains "$check" "${SKIP[@]+"${SKIP[@]}"}" && continue
	# A check script edited or added counts as touching its own check, and
	# their shared library (gd_ratchet.py) as touching every check.
	if [ "$STAGED" -eq 1 ] && ! printf '%s\n' "$FILES" \
			| grep -qE "$regex|^scripts/tools/${check//./\\.}$|^scripts/tools/gd_ratchet\.py$"; then
		continue
	fi
	args=()
	if [ "$check" = "check_gdscript_warnings.py" ]; then
		if [ -z "$GD_BIN" ]; then
			if [ "$GHA" -eq 1 ]; then
				fail "$check" "no Godot binary: pass one or --skip $check"
			else
				echo "run_checks: no Godot binary (pass one or set GODOT_BIN), skipping $check (CI runs it)"
			fi
			continue
		fi
		args=("$GD_BIN")
	elif [ "$check" = "check_ability_declarations.py" ] && [ -n "$GD_BIN" ]; then
		# Its headless validation part needs Godot; without one it still
		# runs the text parts.
		args=("$GD_BIN")
	fi
	[ "$GHA" -eq 1 ] && echo "::group::$check"
	python3 "scripts/tools/$check" "${args[@]+"${args[@]}"}"
	rc=$?
	[ "$GHA" -eq 1 ] && echo "::endgroup::"
	[ "$rc" -eq 0 ] || fail "$check" "$check failed"
done

if [ "${#FAILED[@]}" -gt 0 ]; then
	echo "run_checks: FAILED: ${FAILED[*]}"
	exit 1
fi
