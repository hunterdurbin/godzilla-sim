#!/bin/bash
# Run every mechanical check in scripts/tools/ — the one list that
# githooks/pre-commit and .github/workflows/tests.yml both call, so a new
# check is wired in one place (add a row to CHECKS below).
#
# Usage: scripts/tools/run_checks.sh [--staged] [--skip <check>]... [<godot>]
#   --staged  pre-commit: every check, except that the Godot-backed parts
#             (check_gdscript_warnings.py, check_ability_declarations.py's
#             headless validation) run only when a staged file can change
#             their verdict (godot_gate below); nothing staged = exit 0.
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
# The Godot-backed checks write user:// logs: an agent worktree's go to its
# own user dir (tests/agent_user_dir.sh, hunterdurbin/godzilla-sim-issue-tracker#306).
if [ -f tests/agent_user_dir.sh ]; then
	source tests/agent_user_dir.sh && agent_user_dir_ensure . > /dev/null || exit 2
fi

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

# Every check, in run order. No path filters: each check is cheap and owns
# its scope, so a second copy of that scope here could only drift
# (hunterdurbin/godzilla-sim-issue-tracker#47).
CHECKS=(
	'check_engine_private_calls.py'
	'check_layering.py'
	'check_effect_handler_card_api.py'
	'check_card_monster_zone_checks.py'
	'check_card_duplicate_helpers.py'
	'check_card_mutations.py'
	'check_effect_resolution_notes.py'
	'check_effect_controller_scope.py'
	'check_card_unawaited_coroutines.py'
	'check_typed_array_dynamic_calls.py'
	'check_ternary_typed_cast.py'
	'check_player_input_contract.py'
	'check_standby_entry_builders.py'
	'check_monster_zone_writers.py'
	'check_zone_write_crush.py'
	'check_change_finish.py'
	'check_clear_zone_owner.py'
	'check_engine_awaits.py'
	'check_self_test_paths.py'
	'check_rage_writers.py'
	'check_bare_quit.py'
	'check_hand_discard_owner.py'
	'check_board_intents.py'
	'check_rpc_sender_guard.py'
	'check_direct_rpc_sends.py'
	'check_card_then_rule.py'
	'check_all_together_ledger.py'
	'check_card_condition_keyword_gate.py'
	'check_card_mandatory_prompts.py'
	'check_card_turn_phase_reads.py'
	'check_bot_hint_rage_reads.py'
	'check_card_base_source.py'
	'check_trigger_gate_reads.py'
	'check_effects_seat_arithmetic.py'
	'check_table_view_reads.py'
	'check_card_flag_reads.py'
	'check_ability_declarations.py'
	'check_docstring_signals.py'
	'check_tracker_refs.py'
	'check_tutorial_step_keys.py'
	'check_ja_terms.py'
	'check_font_glyphs.py'
	'check_card_names.py'
	'check_prompt_texts.py'
	'check_rank_up_rule_owner.py'
	'check_flight_place_methods.py'
	'check_main_menu_load.py'
	'check_ui_test_flight_mode.py'
	'check_settings_override_saves.py'
	'check_game_board_forwarders.py'
	'check_board_private_reads.py'
	'check_pad_cursor_private_reads.py'
	'check_board_member_caps.py'
	'check_board_z.py'
	'check_log_message_tokens.py'
	'check_log_kinds.py'
	'check_sfx_names.py'
	'check_card_log_emits.py'
	'check_card_lasting_state.py'
	'check_when_invading_copy_variant.py'
	'check_gd_uid_pairs.py'
	'check_project_user_dir.py'
	'check_gdscript_warnings.py'
	'check_sim_card_coverage.py'
	'check_shell_main_wrapper.py'
	'check_sim_no_head_pipes.py'
	'check_headful_launch.py'
	'check_merge_ticket.py'
	'check_check_each_commit.py'
	'check_run_checks.py'
	'check_release_check.py'
	'check_android_signing.py'
	'check_preview_build.py'
	'check_nightly_accept.py'
	'check_nightly_plan.py'
	'check_sim_decklists.py'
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

# godot_gate <check>: under --staged, the staged-path regex that lets the
# check's Godot-backed part run; empty for a check with none. Only those are
# gated: they are slow, and they read every .gd file, so `\.gd$` (plus their
# own data file) cannot drift from their scope.
godot_gate() {
	case "$1" in
		# project.godot holds the warning settings and the autoloads.
		check_gdscript_warnings.py) echo '\.gd$|^project\.godot$|^scripts/tools/gdscript_warnings_allowlist\.txt$' ;;
		check_ability_declarations.py) echo '\.gd$' ;;
	esac
}

NAMES=("${CHECKS[@]}")
for skip in "${SKIP[@]+"${SKIP[@]}"}"; do
	if ! contains "$skip" "${NAMES[@]}"; then
		echo "run_checks: --skip $skip: no such check in CHECKS" >&2
		exit 2
	fi
done

FILES=""
if [ "$STAGED" -eq 1 ]; then
	if ! FILES="$(git diff --cached --name-only)"; then
		echo "run_checks: --staged: git diff --cached failed" >&2
		exit 2
	fi
	# Nothing to commit, nothing to check.
	[ -n "$FILES" ] || exit 0
fi

# fail <check> <message>: record a failure; under GitHub Actions also
# annotate it (outside the check's group, so the log shows it unfolded).
FAILED=()
fail() {
	FAILED+=("$1")
	[ "$GHA" -eq 1 ] && echo "::error title=$1::$2"
	return 0
}

for check in "${CHECKS[@]}"; do
	contains "$check" "${SKIP[@]+"${SKIP[@]}"}" && continue
	# The Godot-backed part runs on a full run, or under --staged when a
	# staged file matches its gate (the check script itself and the shared
	# gd_ratchet.py count too).
	gate="$(godot_gate "$check")"
	godot_part=1
	if [ "$STAGED" -eq 1 ] && [ -n "$gate" ] && ! printf '%s\n' "$FILES" \
			| grep -qE "$gate|^scripts/tools/${check//./\\.}$|^scripts/tools/gd_ratchet\.py$"; then
		godot_part=0
	fi
	args=()
	if [ "$check" = "check_gdscript_warnings.py" ]; then
		[ "$godot_part" -eq 1 ] || continue
		if [ -z "$GD_BIN" ]; then
			if [ "$GHA" -eq 1 ]; then
				fail "$check" "no Godot binary: pass one or --skip $check"
			else
				echo "run_checks: no Godot binary (pass one or set GODOT_BIN), skipping $check (CI runs it)"
			fi
			continue
		fi
		args=("$GD_BIN")
	elif [ "$check" = "check_ability_declarations.py" ] && [ -n "$GD_BIN" ] && [ "$godot_part" -eq 1 ]; then
		# Its headless validation part needs Godot; without one it still
		# runs the text parts.
		args=("$GD_BIN")
	fi
	[ "$GHA" -eq 1 ] && echo "::group::$check"
	if [ "$godot_part" -eq 1 ]; then
		python3 "scripts/tools/$check" "${args[@]+"${args[@]}"}"
	else
		# Gated off: the check must not find Godot through $GODOT_BIN either.
		GODOT_BIN="" python3 "scripts/tools/$check" "${args[@]+"${args[@]}"}"
	fi
	rc=$?
	[ "$GHA" -eq 1 ] && echo "::endgroup::"
	[ "$rc" -eq 0 ] || fail "$check" "$check failed"
done

if [ "${#FAILED[@]}" -gt 0 ]; then
	echo "run_checks: FAILED: ${FAILED[*]}"
	exit 1
fi
