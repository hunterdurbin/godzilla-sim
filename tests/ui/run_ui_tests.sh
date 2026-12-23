#!/usr/bin/env bash
# Runs the tests/ui/ scenes, headless, and gives one verdict against the
# committed known-failures list (hunterdurbin/godzilla-sim-issue-tracker#289).
#
#   tests/ui/run_ui_tests.sh [<godot>] [<name-filter>]...
#
# <godot> may also come from $GODOT (an argument that is an executable file
# is the binary; every other argument is a filter). A filter is a
# case-insensitive substring of the test name (e.g. `PadNav`); with none,
# every test runs. Every *Test.tscn in tests/ui/ needs a row in TESTS below
# (a scene with no row is a usage error, so a new test cannot be skipped).
#
# One Godot per test, run as its doc comment says (--quit-after frames, or
# --verbose for the leak checks). Wedge guard: headless Godot can hang at
# exit, so the log is polled and our own PID killed (never pkill: the editor
# and other Godots may run) once the PASS line, a FAIL line, a SCRIPT ERROR or
# the debugger shows, or after $UI_TEST_TIMEOUT seconds (default 240).
# A test PASSes when its log has its PASS line, no "SCRIPT ERROR", no FAIL
# line, no exit status other than 0 when it exited by itself and, for a leak
# check, no "Leaked instance" / "ObjectDB instances leaked" line.
#
# Verdicts: PASS; KNOWN (failed, and listed in tests/ui/known_failures.txt);
# NEW (failed, not listed); STALE (listed, but passed: delete its line).
# Exit 0 = no NEW and no STALE, 1 = a NEW or STALE, 2 = usage.
# Logs: $UI_TEST_LOG_DIR (default a fresh mktemp -d), printed at the end.
# A stale class-name cache runs tests/import.sh first.
#
# The tests share user:// with the real game: the runner saves the cfg files
# in USER_CFGS and the USER_DIRS folders (saves/, replays/: 50 newest kept)
# first and puts them back on exit: what a run wrote is deleted, what its
# rotation pushed out restored. (A per-worktree user dir would end this:
# hunterdurbin/godzilla-sim-issue-tracker#306.)
set -u

main() {
	cd "$(dirname "$0")/../.." || exit 2

	# name | PASS line (fixed string) | godot args before the scene | leak check
	local -a TESTS=(
		"BoardIntentTraceTest|BOARD_INTENT_TRACE_PASS|--quit-after 3000|0"
		"BoardTargetsTest|BOARD_TARGETS_TEST_PASS|--quit-after 6000|0"
		"ChoicePanelGeometryTest|CHOICE_GEOM_TEST_PASS|--quit-after 1800|0"
		"DeckBuilderPadNavTest|DECK_BUILDER_PAD_NAV_TEST_PASS|--quit-after 3000|0"
		"ExtrasPadNavTest|EXTRAS_PAD_NAV_TEST_PASS|--quit-after 3000|0"
		"GamepadBoardNavMobileTest|GAMEPAD_NAV_MOBILE_TEST_PASS|--quit-after 3000|0"
		"GamepadBoardNavTest|GAMEPAD_NAV_TEST_PASS|--quit-after 3000|0"
		"GamepadOverlayNavTest|GAMEPAD_OVERLAY_NAV_TEST_PASS|--quit-after 3000|0"
		"IntentPolicyBoardTest|INTENT_POLICY_BOARD_PASS|--quit-after 6000|0"
		"LessonHoldTeardownTest|LESSON HOLD TEARDOWN: PASS|--verbose|1"
		"LessonLayerTest|LESSON LAYER TEST: PASS|--verbose|1"
		"LessonModeBootTest|LESSON_MODE_BOOT_TEST_PASS|--quit-after 3000|0"
		"LessonPlaythroughTest|LESSON PLAYTHROUGH TEST: PASS||0"
		"LessonRunnerTeardownTest|LESSON RUNNER TEARDOWN: PASS|--verbose|1"
		"LessonSelectPadNavTest|LESSON_SELECT_PAD_NAV_TEST_PASS||0"
		"ReplayViewerPadNavTest|REPLAY_VIEWER_PAD_NAV_TEST_PASS|--quit-after 3000|0"
		"StrategyZoneChoiceTest|STRATEGY_ZONE_CHOICE_PASS|--quit-after 3000|0"
	)
	# A failure line: "<NAME>_FAIL..." or "<NAME> FAIL..." (every test's own form).
	local FAIL_RE='[A-Z]_FAIL|[A-Z] FAIL'
	local STOP_RE="$FAIL_RE|SCRIPT ERROR|Debugger Break|^debug>"
	local LEAK_RE='Leaked instance|ObjectDB instances leaked'
	local KNOWN_FILE="tests/ui/known_failures.txt"
	# Not local: the EXIT trap runs after main returns. (pid too, for INT.)
	USER_CFGS=(settings.cfg deck_select.cfg deck_list_state.cfg tutorial_progress.cfg)
	USER_DIRS=(saves replays)

	local GODOT="${GODOT:-}" arg
	local -a filters=()
	for arg in "$@"; do
		case "$arg" in
			-h|--help) sed -n '2,/^set -u$/{/^set -u$/d;p;}' "$0"; exit 0 ;;
			-*) echo "unknown option: $arg" >&2; exit 2 ;;
		esac
		if [ -f "$arg" ] && [ -x "$arg" ]; then GODOT="$arg"; else filters+=("$arg"); fi
	done
	[ -n "$GODOT" ] || { echo "usage: $0 <godot> [<name-filter>]... (or set \$GODOT)" >&2; exit 2; }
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

	# user:// of this project (project.godot config/name).
	local project_name
	project_name="$(sed -n 's/^config\/name="\(.*\)"$/\1/p' project.godot)"
	if [ "$(uname)" = Darwin ]; then
		user_dir="$HOME/Library/Application Support/Godot/app_userdata/$project_name"
	else
		user_dir="${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/$project_name"
	fi
	[ -n "$project_name" ] || { echo "no config/name in project.godot" >&2; exit 2; }
	SAVED="$LOG_DIR/user_data"
	mkdir -p "$SAVED"
	local f d
	for f in "${USER_CFGS[@]}"; do
		[ -f "$user_dir/$f" ] && cp -p "$user_dir/$f" "$SAVED/$f"
	done
	# A test game autosaves (user://saves/<version>/recent/) and records
	# replays, and each keeps only the newest 50: every run would push one of
	# the player's out. Snapshot both as hard links (instant, no space; a
	# plain copy across file systems).
	for d in "${USER_DIRS[@]}"; do
		mkdir -p "$SAVED/$d"
		[ -d "$user_dir/$d" ] || continue
		cp -Rlp "$user_dir/$d/." "$SAVED/$d/" 2>/dev/null || cp -Rp "$user_dir/$d/." "$SAVED/$d/"
	done
	restore_user_data() {
		local f d n_back n_gone
		for f in "${USER_CFGS[@]}"; do
			if [ -f "$SAVED/$f" ]; then
				cmp -s "$SAVED/$f" "$user_dir/$f" || { cp -p "$SAVED/$f" "$user_dir/$f"; echo "restored user://$f"; }
			elif [ -f "$user_dir/$f" ]; then
				rm -f "${user_dir:?}/$f"; echo "removed user://$f (a test run created it)"
			fi
		done
		for d in "${USER_DIRS[@]}"; do
			n_back=0; n_gone=0
			while IFS= read -r f; do
				[ -f "$user_dir/$d/$f" ] && continue
				mkdir -p "$(dirname "$user_dir/$d/$f")"
				cp -p "$SAVED/$d/$f" "$user_dir/$d/$f" && n_back=$((n_back + 1))
			done < <(cd "$SAVED/$d" && find . -type f)
			if [ -d "$user_dir/$d" ]; then
				while IFS= read -r f; do
					[ -f "$SAVED/$d/$f" ] || { rm -f "${user_dir:?}/$d/$f" && n_gone=$((n_gone + 1)); }
				done < <(cd "$user_dir/$d" && find . -type f)
			fi
			[ $((n_back + n_gone)) -eq 0 ] || echo "user://$d: $n_back rotated-out file(s) put back, $n_gone file(s) the runs wrote removed"
		done
	}
	trap 'restore_user_data' EXIT
	trap '[ -n "$pid" ] && kill -9 "$pid" 2>/dev/null; exit 130' INT TERM

	local n_pass=0 n_known=0 n_new=0 n_stale=0 ran=0 total_start
	local -a report=()
	total_start=$(date +%s)
	local pass_line args leak flt match log start secs reason status lower
	for row in "${TESTS[@]}"; do
		IFS='|' read -r name pass_line args leak <<< "$row"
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
		status=""
		# shellcheck disable=SC2086 # $args is a word list
		"$GODOT" --headless --path . $args "res://tests/ui/$name.tscn" > "$log" 2>&1 &
		pid=$!
		while kill -0 "$pid" 2>/dev/null; do
			if grep -qF "$pass_line" "$log" || grep -qE "$STOP_RE" "$log"; then
				# Let a clean exit (and a leak check's exit report) land, then
				# stop a wedged one.
				local grace=0
				while kill -0 "$pid" 2>/dev/null && [ "$grace" -lt $(( leak == 1 ? 20 : 4 )) ]; do
					sleep 0.5; grace=$((grace + 1))
				done
				break
			fi
			if [ $(( $(date +%s) - start )) -ge "$TIMEOUT" ]; then reason="no verdict in ${TIMEOUT}s"; break; fi
			sleep 0.5
		done
		if kill -0 "$pid" 2>/dev/null; then # still running: wedged or timed out, ours to stop
			kill -9 "$pid" 2>/dev/null
			{ wait "$pid"; } 2>/dev/null # the braces hush the shell's "Killed"
		else
			wait "$pid"; status=$?
		fi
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
	done
	[ "$ran" -gt 0 ] || { echo "no UI test matches: ${filters[*]}" >&2; exit 2; }

	echo
	for line in ${report[@]+"${report[@]}"}; do echo "$line"; done
	echo "UI tests: $ran run | $n_pass passed | $n_known known failures | $n_new new failures | $n_stale stale known entries | $(( $(date +%s) - total_start ))s (logs: $LOG_DIR)"
	[ $((n_new + n_stale)) -eq 0 ]
}
main "$@"; exit $?
