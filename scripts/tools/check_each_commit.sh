#!/bin/bash
# Run scripts/tools/run_checks.sh at EVERY commit of a range, not only its tip
# (hunterdurbin/godzilla-sim-issue-tracker#290). Rebases, restacks and
# `--no-verify` amends never run the pre-commit hook, so each branch of a
# stack can fail CI while the tip is green.
#
# Usage: scripts/tools/check_each_commit.sh [--stop-on-fail] <base>..<tip> [<godot>]
#   <base>..<tip>   the commits to check (`git rev-list` range: <tip>'s
#                   commits not in <base>), oldest first; merge commits and
#                   the commits a merge brings in count too.
#   <godot>         run the Godot-backed checks too: each commit is imported
#                   first (tests/import.sh; a fresh checkout has no class
#                   cache). Without it the checks run with no Godot at all
#                   ($GODOT_BIN and a `godot` on PATH are hidden), so only the
#                   fast text checks run.
#   --stop-on-fail  stop at the first failing commit.
#
# Each commit is checked out in ONE temporary detached worktree under $TMPDIR
# (reused across commits, removed on exit, interrupt included), so the
# caller's tree, index and branches are never touched. Prints PASS/FAIL per
# commit with the failing checks' output, then, per failing check, the first
# commit that fails it. Full per-commit logs stay in a directory it names
# when a finished run failed (an interrupt removes them too).
#
# Ctrl-C works from a terminal; a script launched as a background job of a
# non-interactive shell inherits SIGINT ignored (bash cannot trap it then),
# so stop that one with SIGTERM.
#
# Exit status: 0 = every commit passed; 1 = some commit failed; 2 = usage
# error or the worktree could not be set up.
set -u

main() {
	usage() {
		echo "check_each_commit: $*" >&2
		echo "usage: scripts/tools/check_each_commit.sh [--stop-on-fail] <base>..<tip> [<godot>]" >&2
		exit 2
	}

	# PATH minus every directory holding an executable `godot`.
	path_without_godot() {
		local out="" dir
		local IFS=:
		for dir in $PATH; do
			[ -x "$dir/godot" ] && continue
			out="${out:+$out:}$dir"
		done
		printf '%s' "$out"
	}

	# run_child <log> <cmd>...: run <cmd> in the background (its own process
	# group, see `set -m`), appending its output to <log>; return its status.
	# `wait` returns as soon as a signal arrives, so an interrupt is handled at
	# once instead of after the child finishes.
	run_child() {
		local log="$1"
		shift
		if [ -n "$GODOT" ]; then
			(cd "$WT" && exec "$@") >> "$log" 2>&1 < /dev/null &
		else
			(cd "$WT" && GODOT_BIN="" PATH="$NO_GODOT_PATH" exec "$@") >> "$log" 2>&1 < /dev/null &
		fi
		CHILD=$!
		wait "$CHILD"
		local rc=$?
		CHILD=""
		return "$rc"
	}

	# check_commit <log>: run the checked-out commit's run_checks.sh; set
	# FAILED_CHECKS to the failing check names ("" = pass). A run_checks.sh that
	# knows GitHub Actions mode (hunterdurbin/godzilla-sim-issue-tracker#46) runs
	# in it, so each check's output is a ::group:: report_failure can cut out.
	check_commit() {
		local log="$1" rc args=()
		local rc_script="$WT/scripts/tools/run_checks.sh"
		GHA=0
		if grep -q '::group::' "$rc_script" && grep -q -- '--skip)' "$rc_script"; then
			GHA=1
			# Under GitHub Actions a missing Godot fails the warnings check.
			[ -n "$GODOT" ] || args=(--skip check_gdscript_warnings.py)
		fi
		[ -z "$GODOT" ] || args+=("$GODOT")
		if [ "$GHA" -eq 1 ]; then
			GITHUB_ACTIONS=true run_child "$log" "$rc_script" "${args[@]+"${args[@]}"}"
		else
			run_child "$log" "$rc_script" "${args[@]+"${args[@]}"}"
		fi
		rc=$?
		FAILED_CHECKS=""
		[ "$rc" -eq 0 ] && return 0
		FAILED_CHECKS="$(sed -n 's/^run_checks: FAILED: //p' "$log" | tail -n 1)"
		[ -n "$FAILED_CHECKS" ] || FAILED_CHECKS="(run_checks.sh exit $rc)"
	}

	# report_failure <log> <failed>: print the failing checks' output, indented
	# (each check's ::group:: under GitHub Actions mode; else the whole log).
	report_failure() {
		local log="$1" failed="$2"
		if [ "${GHA:-0}" -eq 1 ] && [ "${failed#(}" = "$failed" ]; then
			awk -v want=" $failed " '
				/^::group::/ { name = substr($0, 10); keep = index(want, " " name " ") > 0; if (keep) print "  --- " name; next }
				/^::endgroup::/ { keep = 0; next }
				keep { print "    " $0 }
			' "$log"
		else
			sed 's/^/    /' "$log"
		fi
	}

	# has_first <check>: does FIRST_FAIL already name <check>?
	has_first() {
		local row
		for row in "${FIRST_FAIL[@]+"${FIRST_FAIL[@]}"}"; do
			[ "${row%%	*}" = "$1" ] && return 0
		done
		return 1
	}

	cleanup() {
		trap '' INT TERM HUP
		# The child's whole process group: run_checks.sh, its checks, any Godot.
		# (Braced, so job control's "Killed: 9" report goes nowhere.)
	if [ -n "${CHILD:-}" ]; then
		{ kill -9 -- "-$CHILD"; wait "$CHILD"; } 2>/dev/null
	fi
	# The logs outlive the run only when it finished with a failure to read.
	[ "${KEEP_LOGS:-0}" = 1 ] || rm -rf "$LOGS"
		kill_tree_godot
		git -C "$REPO" worktree remove --force "$WT" 2>/dev/null
		rm -rf "$WORK"
		git -C "$REPO" worktree prune 2>/dev/null
	}

	# A Godot that left our process group (or outlived its parent) still names
	# the worktree on its command line or runs inside it.
	kill_tree_godot() {
		local pid cwd
		for pid in $(pgrep -f -- "--headless" 2>/dev/null); do
			if ps -o command= -p "$pid" 2>/dev/null | grep -qF -- "$WT"; then
				kill -9 "$pid" 2>/dev/null
				continue
			fi
			cwd="$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')"
			case "$cwd" in "$WT"|"$WT"/*) kill -9 "$pid" 2>/dev/null ;; esac
		done
	}

	STOP=0
	RANGE=""
	GODOT=""
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--stop-on-fail) STOP=1 ;;
			-h|--help) sed -n '2,/^set -u$/{/^set -u$/d;p;}' "$0"; exit 0 ;;
			-*) usage "unknown option $1" ;;
			*)
				if [ -z "$RANGE" ]; then RANGE="$1"
				elif [ -z "$GODOT" ]; then GODOT="$1"
				else usage "too many arguments"
				fi
				;;
		esac
		shift
	done
	[ -n "$RANGE" ] || usage "no range given"
	case "$RANGE" in
		*..*) ;;
		*) usage "'$RANGE' is not a <base>..<tip> range" ;;
	esac
	if [ -n "$GODOT" ]; then
		if ! command -v "$GODOT" > /dev/null 2>&1 && [ ! -x "$GODOT" ]; then
			usage "Godot binary not found: $GODOT"
		fi
		# A relative path would resolve against the temporary worktree.
		case "$GODOT" in
			/*) ;;
			*/*) GODOT="$(cd "$(dirname "$GODOT")" && pwd)/$(basename "$GODOT")" ;;
		esac
	fi

	REPO="$(git rev-parse --show-toplevel 2>/dev/null)" || usage "not inside a git work tree"
	# A hook's GIT_DIR / GIT_INDEX_FILE would point the worktree's git at the
	# caller's repo state.
	unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
	cd "$REPO" || exit 2
	git rev-list --quiet "$RANGE" -- > /dev/null 2>&1 || usage "bad range: $RANGE"
	COMMITS=()
	while IFS= read -r sha; do
		COMMITS+=("$sha")
	done < <(git rev-list --reverse --topo-order "$RANGE" --)
	[ "${#COMMITS[@]}" -gt 0 ] || usage "the range $RANGE has no commits"

	local tmp="${TMPDIR:-/tmp}"
	tmp="${tmp%/}"
	WORK="$(cd "$(mktemp -d "$tmp/check_each_commit.XXXXXX")" && pwd -P)"
	WT="$WORK/tree"
	LOGS="$(mktemp -d "$tmp/check_each_commit_logs.XXXXXX")"
	CHILD=""
	KEEP_LOGS=0
	trap cleanup EXIT
	trap 'echo "check_each_commit: interrupted" >&2; exit 130' INT TERM HUP
	# Job control: each background child gets its own process group, so an
	# interrupt can kill a child with everything it started (Godot included).
	set -m

	if ! git worktree add --detach "$WT" "${COMMITS[0]}" > "$LOGS/worktree.log" 2>&1; then
		cat "$LOGS/worktree.log" >&2
		echo "check_each_commit: cannot create a temporary worktree at $WT" >&2
		exit 2
	fi

	# Without Godot, hide every way run_checks.sh and its checks find one:
	# an unimported tree would fail the Godot-backed checks.
	NO_GODOT_PATH="$(path_without_godot)"

	N="${#COMMITS[@]}"
	echo "check_each_commit: $N commit(s) in $RANGE$([ -n "$GODOT" ] && echo ", with Godot" || echo ", no Godot")"
	FAILED_COMMITS=0
	FIRST_FAIL=()   # "<check>\t<short sha> <subject>", first failing commit per check
	i=0
	for sha in "${COMMITS[@]}"; do
		i=$((i + 1))
		label="$(git log -1 --format='%h %s' "$sha")"
		log="$LOGS/$i-${sha:0:10}.log"
		failed=""
		if ! git -C "$WT" checkout -q -f --detach "$sha" > "$log" 2>&1 \
				|| ! git -C "$WT" clean -q -fd >> "$log" 2>&1; then
			failed="(checkout)"
		elif [ -n "$GODOT" ] && ! run_child "$log" "$WT/tests/import.sh" "$GODOT"; then
			failed="(tests/import.sh)"
		else
			check_commit "$log"
			failed="$FAILED_CHECKS"
		fi
		if [ -z "$failed" ]; then
			echo "[$i/$N] PASS $label"
			continue
		fi
		FAILED_COMMITS=$((FAILED_COMMITS + 1))
		echo "[$i/$N] FAIL $label: $failed"
		report_failure "$log" "$failed"
		for check in $failed; do
			has_first "$check" || FIRST_FAIL+=("$check	$label")
		done
		if [ "$STOP" -eq 1 ]; then
			[ "$i" -lt "$N" ] && echo "check_each_commit: --stop-on-fail: $((N - i)) later commit(s) not checked"
			break
		fi
	done

	if [ "$FAILED_COMMITS" -eq 0 ]; then
		echo "check_each_commit: all $N commit(s) pass"
		return 0
	fi
	echo "check_each_commit: FAILED: $FAILED_COMMITS of $N commit(s). First failing commit per check:"
	local row
	for row in "${FIRST_FAIL[@]}"; do
		printf '  %s: %s\n' "${row%%	*}" "${row#*	}"
	done
	echo "check_each_commit: full per-commit logs: $LOGS"
	KEEP_LOGS=1
	return 1
}
main "$@"; exit $?
