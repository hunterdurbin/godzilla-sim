#!/usr/bin/env bash
# Runs the tests/ui/ scenes, headless, and gives one verdict against the
# committed known-failures list (hunterdurbin/godzilla-sim-issue-tracker#289).
#
#   tests/ui/run_ui_tests.sh [<godot>] [<name-filter>]...
#
# <godot>: default $GODOT_BIN, then `godot` (as tests/run_unit_tests.sh); a
# filter, after it, is a case-insensitive substring of the test name (e.g.
# `PadNav`); with none, every test runs. Every *Test.tscn in tests/ui/ needs
# a row in TESTS below (a scene with no row is a usage error, so a new test
# cannot be skipped).
#
# One Godot per test, with its TESTS args (--quit-after frames, or
# --verbose for the leak checks). Wedge guard (tests/lib/wait_verdict.sh):
# headless Godot can hang at exit, so the log is polled and our own PID
# killed (never pkill: the editor and other Godots may run) once the PASS
# line, a FAIL line, a SCRIPT ERROR or the debugger shows, or after
# $UI_TEST_TIMEOUT seconds (default 240).
# A test PASSes when its log has its PASS line, no "SCRIPT ERROR", no FAIL
# line, no exit status other than 0 when it exited by itself and, for a leak
# check (a row whose args hold --verbose), no "Leaked instance" /
# "ObjectDB instances leaked" line. WARNING / ERROR lines never decide it.
# Lid closed during a test (macOS; tests/lib/lid.sh): a `LID CLOSED:` line
# follows a leak or timeout verdict; a leak of sounds only then says to run it
# again with the lid open. The verdict stays a failure.
# Off here: the optional leak checks of LessonSelectPadNavTest and
# LessonPlaythroughTest (their docs: add --verbose), and LessonPlaythroughTest
# runs its default lesson only (every lesson: run_lesson_playthroughs.sh).
#
# Verdicts: PASS; KNOWN (failed, and listed in tests/ui/known_failures.txt);
# NEW (failed, not listed); STALE (listed, but passed: delete its line).
# Exit 0 = no NEW (STALE is reported, not failed), 1 = a NEW or a changed
# user://settings.cfg ("SETTINGS LEAK", tests/settings_guard.sh), 2 = usage.
# Logs: $UI_TEST_LOG_DIR (default a fresh mktemp -d), printed at the end.
# A stale class-name cache runs tests/import.sh first.
# User data: in an agent tree (a linked worktree, or CLAUDECODE set) the
# runs read and write the tree's own user://, never the real game's
# (tests/agent_user_dir.sh, made sure of before any Godot starts;
# hunterdurbin/godzilla-sim-issue-tracker#306).
set -u

main() {
	cd "$(dirname "$0")/../.." || exit 2
	. tests/lib/wait_verdict.sh # wait_verdict: the wedge guard
	. tests/lib/lid.sh # the closed-lid hint beside a leak or timeout
	# Agent worktrees keep their own user:// (tests/agent_user_dir.sh): the
	# tests write settings, saves and replays.
	source tests/agent_user_dir.sh && agent_user_dir_ensure . || exit 2

	# name | PASS line (fixed string) | godot args before the scene (--verbose = leak check)
	local -a TESTS=(
		"AudioQuitFlushTest|AUDIO QUIT FLUSH: PASS|--verbose"
		"AutoStepsTest|AUTO_STEPS_TEST_PASS|--verbose"
		"BoardIntentTraceTest|BOARD_INTENT_TRACE_PASS|--quit-after 3000"
		"BoardTargetsTest|BOARD_TARGETS_TEST_PASS|--quit-after 6000"
		"BoardTotalsFitTest|BOARD_TOTALS_FIT_PASS|--quit-after 12000"
		"ChoicePanelGeometryTest|CHOICE_GEOM_TEST_PASS|--quit-after 1800"
		"ConfirmLabelTest|CONFIRM_LABEL_TEST_PASS|--quit-after 12000"
		"DeckBuilderPadNavTest|DECK_BUILDER_PAD_NAV_TEST_PASS|--quit-after 3000"
		"DeckBuilderSearchBoxTest|DECK_BUILDER_SEARCH_BOX_TEST_PASS|--quit-after 3000"
		"ExtrasPadNavTest|EXTRAS_PAD_NAV_TEST_PASS|--quit-after 3000"
		"GamepadBoardNavMobileTest|GAMEPAD_NAV_MOBILE_TEST_PASS|--quit-after 3000"
		"GamepadBoardNavTest|GAMEPAD_NAV_TEST_PASS|--quit-after 3000"
		"GamepadOverlayNavTest|GAMEPAD_OVERLAY_NAV_TEST_PASS|--quit-after 3000"
		"HandPickOnlySkipTest|HAND_PICK_ONLY_SKIP_PASS|--quit-after 6000"
		"IntentPolicyBoardTest|INTENT_POLICY_BOARD_PASS|--quit-after 6000"
		"KeptPromptTest|KEPT_PROMPT_TEST_PASS|--quit-after 12000"
		"ReconnectOverlayInputTest|RECONNECT_OVERLAY_INPUT_TEST_PASS|--quit-after 12000"
		"LeaveWaitTest|LEAVE_WAIT_TEST_PASS|--quit-after 6000"
		"LessonHoldTeardownTest|LESSON HOLD TEARDOWN: PASS|--verbose"
		"LessonLayerTest|LESSON LAYER TEST: PASS|--verbose"
		"LessonModeBootTest|LESSON_MODE_BOOT_TEST_PASS|--quit-after 3000"
		"LessonPlaythroughTest|LESSON PLAYTHROUGH TEST: PASS|"
		"LessonRunnerTeardownTest|LESSON RUNNER TEARDOWN: PASS|--verbose"
		"LessonSelectPadNavTest|LESSON_SELECT_PAD_NAV_TEST_PASS|"
		"MobileBotColumnTest|MOBILE_BOT_COLUMN_TEST_PASS|--quit-after 20000"
		"MobileChromeTest|MOBILE_CHROME_TEST_PASS|--quit-after 12000"
		"MobileEdgeMenuTest|MOBILE_EDGE_MENU_TEST_PASS|--quit-after 12000"
		"PadElementKindsTest|PAD_ELEMENT_KINDS_PASS|--quit-after 12000"
		"PlayDragGateTest|PLAY_DRAG_GATE_PASS|--quit-after 6000"
		"RematchPickerPadNavTest|REMATCH_PICKER_PAD_NAV_TEST_PASS|--quit-after 3000"
		"ReplayViewerAtPadNavTest|REPLAY_VIEWER_AT_PAD_NAV_TEST_PASS|--quit-after 3000"
		"ReplayViewerPadNavTest|REPLAY_VIEWER_PAD_NAV_TEST_PASS|--quit-after 3000"
		"SaveDuringEffectTest|SAVE_DURING_EFFECT_TEST_PASS|--quit-after 12000"
		"StoppedAudioQuitTest|STOPPED AUDIO QUIT: PASS|--verbose"
		"StrategyUnderTotalsTest|STRATEGY_UNDER_TOTALS_PASS|--quit-after 60000"
		"StrategyZoneChoiceTest|STRATEGY_ZONE_CHOICE_PASS|--quit-after 3000"
		"TotalBreakdownHoverTest|TOTAL_BREAKDOWN_HOVER_PASS|--quit-after 6000"
		"TurnTrackerQuitTest|TURN TRACKER QUIT: PASS|--verbose"
		"VolumeButtonsTest|VOLUME_BUTTONS_TEST_PASS|--quit-after 6000"
	)
	# A failure line: "<NAME>_FAIL..." or "<NAME> FAIL..." (every test's own form).
	local FAIL_RE='[A-Z]_FAIL|[A-Z] FAIL'
	local STOP_RE="$FAIL_RE|SCRIPT ERROR|Debugger Break|^debug>"
	local LEAK_RE='Leaked instance|ObjectDB instances leaked'
	local KNOWN_FILE="tests/ui/known_failures.txt"

	local arg
	local -a positional=()
	for arg in "$@"; do
		case "$arg" in
			-h|--help) sed -n '2,/^set -u$/{/^set -u$/d;p;}' "$0"; exit 0 ;;
			-*) echo "unknown option: $arg" >&2; exit 2 ;;
			*) positional+=("$arg") ;;
		esac
	done
	local GODOT="${positional[0]:-${GODOT_BIN:-godot}}"
	local -a filters=(${positional[@]+"${positional[@]:1}"})
	local TIMEOUT="${UI_TEST_TIMEOUT:-240}"
	local LOG_DIR="${UI_TEST_LOG_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/ui_tests.XXXXXX")}"
	mkdir -p "$LOG_DIR"

	# Every scene has a row, every row a scene.
	# (bash 3.2 on macOS: no associative arrays, so " A B " strings.)
	local row name scene names=" "
	for row in "${TESTS[@]}"; do
		name="${row%%|*}"
		names="$names$name "
		[ -f "tests/ui/$name.tscn" ] || { echo "TESTS row $name has no tests/ui/$name.tscn" >&2; exit 2; }
	done
	for scene in tests/ui/*Test.tscn; do
		name="$(basename "$scene" .tscn)"
		case "$names" in *" $name "*) ;; *) echo "$scene has no row in TESTS of $0: add one" >&2; exit 2 ;; esac
	done

	# Known failures: "<TestName> | <reason> | <tracker ref>", # comments.
	local known=" " line kname
	if [ -f "$KNOWN_FILE" ]; then
		while IFS= read -r line || [ -n "$line" ]; do
			line="${line%%#*}"
			[ -n "${line//[[:space:]]/}" ] || continue
			kname="$(printf '%s' "${line%%|*}" | tr -d '[:space:]')"
			case "$names" in *" $kname "*) ;; *) echo "$KNOWN_FILE: $kname is not a UI test" >&2; exit 2 ;; esac
			known="$known$kname "
		done < "$KNOWN_FILE"
	fi
	is_known() { case "$known" in *" $1 "*) return 0 ;; esac; return 1; }

	# A stale class-name cache fails every scene to parse: import first
	# (as tests/run_unit_tests.sh does).
	if command -v python3 > /dev/null 2>&1 && ! python3 scripts/tools/check_class_cache.py --quiet; then
		echo "run_ui_tests.sh: importing to refresh the class-name cache"
		./tests/import.sh "$GODOT" > /dev/null || { echo "run_ui_tests.sh: tests/import.sh failed" >&2; exit 2; }
	fi

	# A test that saves a setting it holds in memory (use_mobile_layout for a
	# mobile walk) fails the run (tests/settings_guard.sh,
	# hunterdurbin/godzilla-sim-issue-tracker#308).
	source tests/settings_guard.sh && settings_guard_begin "$GODOT" || exit 2

	local pid=""
	trap '[ -n "$pid" ] && kill -9 "$pid" 2>/dev/null; exit 130' INT TERM

	local n_pass=0 n_known=0 n_new=0 n_stale=0 ran=0 total_start
	local -a report=()
	total_start=$(date +%s)
	local pass_line args leak flt match log start secs reason status lower grace
	for row in "${TESTS[@]}"; do
		IFS='|' read -r name pass_line args <<< "$row"
		case " $args " in *" --verbose "*) leak=1 ;; *) leak=0 ;; esac
		if [ ${#filters[@]} -gt 0 ]; then
			match=0
			lower="$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')"
			for flt in "${filters[@]}"; do
				case "$lower" in *"$(printf '%s' "$flt" | tr '[:upper:]' '[:lower:]')"*) match=1 ;; esac
			done
			[ "$match" = 1 ] || continue
		fi
		ran=$((ran + 1))
		log="$LOG_DIR/$name.log"
		start=$(date +%s)
		reason=""
		LID_LINE=""
		lid_run_begin
		# shellcheck disable=SC2086 # $args is a word list
		"$GODOT" --headless --path . $args "res://tests/ui/$name.tscn" > "$log" 2>&1 &
		pid=$!
		# Grace after the verdict line: a leak check's exit report needs time.
		grace=2; [ "$leak" = 1 ] && grace=10
		wait_verdict "$pid" "$log" "$STOP_RE|$pass_line" "$TIMEOUT" "$grace" # PASS lines hold no ERE metacharacter
		status="$WV_STATUS"
		[ "$WV_TIMED_OUT" = 1 ] && { reason="no verdict in ${TIMEOUT}s"; LID_LINE=$(lid_timeout_line); }
		pid=""
		secs=$(( $(date +%s) - start ))
		if [ -z "$reason" ]; then
			if grep -q "SCRIPT ERROR" "$log"; then
				reason="$(grep -m1 "SCRIPT ERROR" "$log")"
			elif grep -qE "$FAIL_RE" "$log"; then
				reason="$(grep -m1 -E "$FAIL_RE" "$log")"
			elif grep -q "Debugger Break\|^debug>" "$log"; then
				reason="debugger break"
			elif ! grep -qF "$pass_line" "$log"; then
				reason="no PASS line${status:+ (exit status $status)}"
			elif [ -n "$status" ] && [ "$status" -ne 0 ]; then
				reason="exit status $status after PASS"
			elif [ "$leak" = 1 ] && grep -qE "$LEAK_RE" "$log"; then
				reason="leak: $(grep -m1 -E "$LEAK_RE" "$log")"
				lid_leak_check "$log"
				[ "$LID_RERUN" = 1 ] && reason="leak with the lid closed, run it again with the lid open: $(grep -m1 '^Leaked instance:' "$log")"
			fi
		fi
		reason="$(printf '%s' "$reason" | cut -c1-160)"
		if [ -z "$reason" ]; then
			if is_known "$name"; then
				printf 'STALE %-28s %3ss  passed, but listed in %s: delete its line\n' "$name" "$secs" "$KNOWN_FILE"
				report+=("STALE $name: passes now; delete its line from $KNOWN_FILE")
				n_stale=$((n_stale + 1))
			else
				printf 'PASS  %-28s %3ss\n' "$name" "$secs"
				n_pass=$((n_pass + 1))
			fi
		elif is_known "$name"; then
			printf 'KNOWN %-28s %3ss  %s\n' "$name" "$secs" "$reason"
			n_known=$((n_known + 1))
		else
			printf 'NEW   %-28s %3ss  %s (log: %s)\n' "$name" "$secs" "$reason" "$log"
			report+=("NEW   $name: $reason")
			[ -n "${GITHUB_ACTIONS:-}" ] && echo "::error::UI test $name: $reason"
			n_new=$((n_new + 1))
		fi
		[ -z "$LID_LINE" ] || echo "$LID_LINE"
	done
	[ "$ran" -gt 0 ] || { echo "no UI test matches: ${filters[*]}" >&2; exit 2; }

	echo
	for line in ${report[@]+"${report[@]}"}; do echo "$line"; done
	echo "UI tests: $ran run | $n_pass passed | $n_known known failures | $n_new new failures | $n_stale stale known entries | $(( $(date +%s) - total_start ))s (logs: $LOG_DIR)"
	settings_guard_end || return 1
	[ "$n_new" -eq 0 ]
}
main "$@"; exit $?
