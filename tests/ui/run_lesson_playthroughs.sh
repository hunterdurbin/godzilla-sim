#!/usr/bin/env bash
# Plays every shipped lesson on the real board, headless, through
# tests/ui/LessonPlaythroughTest.tscn (hunterdurbin/godzilla-sim-issue-tracker#199).
#
#   tests/ui/run_lesson_playthroughs.sh <godot> [--mode mouse|pad|mobile|all]...
#
# <godot> may also come from $GODOT. Default mode: mouse (what PR CI runs).
# pad = LESSON_TEST_INPUT=pad, mobile = LESSON_TEST_MOBILE=1 (the nightly runs
# both; `all` = mouse + pad + mobile).
#
# "Shipped" = a row of scripts/tutorial/lesson_course.gd whose file exists.
# One lesson per Godot process (LESSON_PATH); a run passes only when its log
# has "LESSON PLAYTHROUGH TEST: PASS" and no "SCRIPT ERROR". Headless Godot
# can wedge at exit, so the log is polled and our own PID killed (never
# pkill: other Godots may run). A run with no verdict in $LESSON_TIMEOUT
# seconds (default 240) fails. Logs: $LESSON_LOG_DIR (default a temp dir).
# A Godot that exits by itself after PASS must exit 0 (a crash fails); one still
# running after a 2 s grace is the known wedge and stays a PASS.
# Exit 0 = every run passed, 1 = a failure or a changed user://settings.cfg
# ("SETTINGS LEAK", tests/settings_guard.sh), 2 = usage.
set -u
cd "$(dirname "$0")/../.."
# Agent worktrees keep their own user:// (tests/agent_user_dir.sh).
source tests/agent_user_dir.sh && agent_user_dir_ensure . || exit 1

GODOT="${GODOT:-}"
GODOT_FROM_ARG=0
modes=()
while [ $# -gt 0 ]; do
	case "$1" in
		--mode)
			shift
			[ $# -gt 0 ] || { echo "--mode needs a value" >&2; exit 2; }
			case "$1" in
				mouse|pad|mobile) modes+=("$1") ;;
				all) modes+=(mouse pad mobile) ;;
				*) echo "unknown mode: $1" >&2; exit 2 ;;
			esac ;;
		-h|--help) sed -n '2,20p' "$0"; exit 0 ;;
		-*) echo "unknown option: $1" >&2; exit 2 ;;
		*) [ -z "$GODOT" ] || [ "$GODOT_FROM_ARG" = 0 ] || { echo "more than one <godot>: $GODOT, $1" >&2; exit 2; }
		   GODOT="$1"; GODOT_FROM_ARG=1 ;;
	esac
	shift
done
[ -n "$GODOT" ] || { echo "usage: $0 <godot> [--mode mouse|pad|mobile|all]..." >&2; exit 2; }
[ ${#modes[@]} -gt 0 ] || modes=(mouse)
TIMEOUT="${LESSON_TIMEOUT:-240}"
LOG_DIR="${LESSON_LOG_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/lesson_playthroughs.XXXXXX")}"
mkdir -p "$LOG_DIR"

lessons=()
paths="$(grep -o 'res://[^"]*\.json' scripts/tutorial/lesson_course.gd)"
rows="$(grep -c '"id":' scripts/tutorial/lesson_course.gd)"
n_paths="$(printf '%s\n' "$paths" | grep -c .)"
if [ "$rows" != "$n_paths" ]; then
	echo "lesson_course.gd has $rows rows but $n_paths lesson paths parsed: update the parsing in $0" >&2
	exit 2
fi
while IFS= read -r p; do
	[ -f "${p#res://}" ] && lessons+=("$p")
done <<< "$paths"
[ ${#lessons[@]} -gt 0 ] || { echo "no shipped lessons found in scripts/tutorial/lesson_course.gd" >&2; exit 1; }
# Mobile mode sets use_mobile_layout in memory: a save mid-lesson would
# persist it (tests/settings_guard.sh, hunterdurbin/godzilla-sim-issue-tracker#308).
source tests/settings_guard.sh && settings_guard_begin "$GODOT" || exit 1

failed=0
run_one() { # <mode> <lesson res path>
	local mode="$1" lesson="$2" name log pid start verdict="" secs
	name="$(basename "$lesson" .json)"
	log="$LOG_DIR/${name}_${mode}.log"
	local -a envs=("LESSON_PATH=$lesson")
	[ "$mode" = pad ] && envs+=("LESSON_TEST_INPUT=pad")
	[ "$mode" = mobile ] && envs+=("LESSON_TEST_MOBILE=1")
	start=$(date +%s)
	env "${envs[@]}" "$GODOT" --headless --path . res://tests/ui/LessonPlaythroughTest.tscn > "$log" 2>&1 &
	pid=$!
	local status=""
	while kill -0 "$pid" 2>/dev/null; do
		if grep -q "LESSON PLAYTHROUGH TEST: PASS\|LESSON PLAYTHROUGH TEST FAIL" "$log"; then
			sleep 2 # let a clean exit land, then stop a wedged one
			break
		fi
		if [ $(( $(date +%s) - start )) -ge "$TIMEOUT" ]; then verdict="no verdict in ${TIMEOUT}s"; break; fi
		sleep 0.5
	done
	if kill -0 "$pid" 2>/dev/null; then # still running: wedged or timed out, ours to stop
		kill "$pid" 2>/dev/null; sleep 0.2; kill -9 "$pid" 2>/dev/null
		{ wait "$pid"; } 2>/dev/null # the braces also hush the shell's "Terminated"
	else
		wait "$pid"; status=$? # it exited by itself: its own status
	fi
	secs=$(( $(date +%s) - start ))
	if [ -z "$verdict" ]; then
		if grep -q "SCRIPT ERROR" "$log"; then verdict="SCRIPT ERROR"
		elif ! grep -q "LESSON PLAYTHROUGH TEST: PASS" "$log"; then
			verdict="$(grep -m1 "LESSON PLAYTHROUGH TEST FAIL" "$log" || echo "no PASS line")"
		elif [ -n "$status" ] && [ "$status" -ne 0 ]; then verdict="exit status $status after PASS"
		fi
	fi
	if [ -z "$verdict" ]; then
		printf 'PASS  %-6s %-40s %3ss\n' "$mode" "$name" "$secs"
	else
		printf 'FAIL  %-6s %-40s %3ss  %s (log: %s)\n' "$mode" "$name" "$secs" "$verdict" "$log"
		[ -n "${GITHUB_ACTIONS:-}" ] && echo "::error::lesson playthrough $name ($mode): $verdict"
		failed=$((failed + 1))
	fi
}

total_start=$(date +%s)
for mode in "${modes[@]}"; do
	for lesson in "${lessons[@]}"; do
		run_one "$mode" "$lesson"
	done
done
echo "Lesson playthroughs: ${#lessons[@]} lessons x ${#modes[@]} modes, $failed failed, $(( $(date +%s) - total_start ))s (logs: $LOG_DIR)"
settings_guard_end || exit 1
[ "$failed" -eq 0 ]
