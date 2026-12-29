#!/bin/bash
# Run scripts/tools/run_checks.sh at EVERY commit of a range, not only its tip
# (hunterdurbin/godzilla-sim-issue-tracker#290). Rebases, restacks and
# `--no-verify` amends never run the pre-commit hook, so each branch of a
# stack can fail CI while the tip is green.
#
# Usage: scripts/tools/check_each_commit.sh [--stop-on-fail] [--all] <base>..<tip> [<godot>]
#   <base>..<tip>   the commits to check (`git rev-list` range: <tip>'s
#                   commits not in <base>), oldest first; merge commits and
#                   the commits a merge brings in count too. For a stack of
#                   ticket branches use the feat tip as <base>
#                   (`feat/maintainability..ticket/290-x`): commits the feat
#                   branch already has were checked when they landed.
#   <godot>         run the Godot-backed checks too: each commit is imported
#                   first (tests/import.sh; a fresh checkout has no class
#                   cache). The temporary tree gets its own user:// first
#                   (tests/agent_user_dir.sh, the commit's own or else this
#                   tree's; deleted on exit): a commit with neither fails
#                   rather than let Godot touch the real user data. Without it the checks run with no Godot at all
#                   ($GODOT_BIN emptied; each PATH directory holding a
#                   `godot` is swapped for a copy of links to everything else
#                   in it), so only the fast text checks run.
#   --stop-on-fail  stop at the first failing commit.
#   --all           also run the tooling self-tests (SELF_TESTS below) at
#                   commits that touch none of their files; by default they
#                   run only where a commit changes scripts/tools/ (or what
#                   they test), as they are slow and test only the tooling.
#
# Cost: about one run_checks.sh per commit (~25 s without Godot, more with
# it, which also imports each commit), so N commits take ~N times that.
#
# Each commit is checked out in ONE temporary detached worktree under $TMPDIR
# (scripts/tools/lib/temp_worktree.sh: reused across commits, removed on
# exit, interrupt included), so the caller's tree, index and branches are
# never touched. Prints PASS/FAIL per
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
	# Read whole on source, like main itself.
	source "$(dirname "$0")/lib/temp_worktree.sh" || exit 2

	# Tooling self-test rows of run_checks.sh, each with the paths whose
	# change makes it worth running at a commit (without --all).
	SELF_TESTS=(
		'check_merge_ticket.py	^scripts/tools/|^tests/import\.sh$'
		'check_check_each_commit.py	^scripts/tools/'
		'check_run_checks.py	^scripts/tools/'
		'check_nightly_accept.py	^scripts/tools/|^\.github/scripts/'
		'check_nightly_plan.py	^scripts/tools/|^\.github/|^tests/sim/'
		'check_sim_decklists.py	^scripts/tools/|^tests/sim/'
	)

	usage() {
		echo "check_each_commit: $*" >&2
		echo "usage: scripts/tools/check_each_commit.sh [--stop-on-fail] [--all] <base>..<tip> [<godot>]" >&2
		exit 2
	}

	# path_without_godot <scratch>: PATH with each directory that holds an
	# executable `godot` replaced by <scratch>/<n>, a directory of links to
	# all of its other entries (python3, git, ... stay reachable). A stub
	# `godot` would not do: run_checks.sh takes any `godot` on PATH and
	# hands it to the checks, which then fail.
	path_without_godot() {
		local scratch="$1" out="" dir n=0 entry
		local IFS=:
		for dir in $PATH; do
			if [ -n "$dir" ] && [ -x "$dir/godot" ] && [ ! -d "$dir/godot" ]; then
				n=$((n + 1))
				mkdir -p "$scratch/$n" || return 1
				for entry in "$dir"/* "$dir"/.[!.]*; do
					[ -e "$entry" ] || [ -L "$entry" ] || continue
					[ "$(basename "$entry")" = godot ] && continue
					ln -s "$entry" "$scratch/$n/" 2>/dev/null
				done
				dir="$scratch/$n"
			fi
			out="${out:+$out:}$dir"
		done
		printf '%s' "$out"
	}

	# isolate_user_dir: give $WT its own user:// before Godot runs there
	# (hunterdurbin/godzilla-sim-issue-tracker#306): the real one holds the
	# user's settings, decks, saves and replays. Rerun after every checkout,
	# as `git clean` may drop the untracked override.cfg.
	isolate_user_dir() {
		local lib="$WT/tests/agent_user_dir.sh"
		[ -f "$lib" ] || lib="$REPO/tests/agent_user_dir.sh"
		[ -f "$lib" ] || return 1
		# shellcheck source=/dev/null
		source "$lib" || return 1
		USER_DIR_SET=1
		AGENT_USER_DIR=1 agent_user_dir_ensure "$WT" > /dev/null
	}

	# touches <sha> <regex>: does <sha> change a path matching <regex>
	# (against its first parent; a root commit touches everything)?
	touches() {
		local files
		if ! git rev-parse --verify --quiet "$1^" > /dev/null; then
			return 0
		fi
		files="$(git diff --name-only "$1^" "$1")" || return 0
		printf '%s\n' "$files" | grep -qE "$2"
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
		local sha="$1" log="$2" rc args=() row name gate
		local rc_script="$WT/scripts/tools/run_checks.sh"
		GHA=0
		SKIPPED=()
		# Grouped output and --skip came together
		# (hunterdurbin/godzilla-sim-issue-tracker#46): ask the script's own
		# --help. Only one that handles --help is asked, as an older one
		# would take `--help` for a Godot binary and run in full.
		if grep -qF -- '--help)' "$rc_script" \
				&& (cd "$WT" && "$rc_script" --help 2>/dev/null) > "$log.help" \
				&& grep -qF -- '--skip' "$log.help" && grep -qF '::group::' "$log.help"; then
			GHA=1
			# Under GitHub Actions a missing Godot fails the warnings check.
			[ -n "$GODOT" ] || args=(--skip check_gdscript_warnings.py)
			if [ "$ALL" -eq 0 ]; then
				for row in "${SELF_TESTS[@]}"; do
					name="${row%%	*}"
					gate="${row#*	}"
					# --skip of a check not in this commit's table exits 2.
					grep -qF "'$name'" "$rc_script" || continue
					touches "$sha" "$gate" && continue
					args+=(--skip "$name")
					SKIPPED+=("$name")
				done
			fi
		fi
		rm -f "$log.help"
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
		if [ "${KEEP_LOGS:-0}" != 1 ] && [ -n "${LOGS:-}" ]; then
			case "$LOGS" in "$TW_TMP"/check_each_commit_logs.??????) rm -rf "$LOGS" ;; esac
		fi
		# A Godot that left our process group, then our user:// (named in the
		# tree's override.cfg), then the tree.
		tw_kill_godot
		if [ "${USER_DIR_SET:-0}" = 1 ] && declare -F agent_user_dir_remove > /dev/null; then
			AGENT_USER_DIR=1 agent_user_dir_remove "$WT"
		fi
		tw_remove
	}

	STOP=0
	ALL=0
	RANGE=""
	GODOT=""
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--stop-on-fail) STOP=1 ;;
			--all) ALL=1 ;;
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
		GODOT="$(tw_godot "$GODOT")" || usage "Godot binary not found: $GODOT"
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

	CHILD=""
	USER_DIR_SET=0
	KEEP_LOGS=0
	LOGS=""
	trap cleanup EXIT
	if ! tw_make "$REPO" check_each_commit; then
		echo "check_each_commit: cannot create a temporary directory under ${TMPDIR:-/tmp}" >&2
		exit 2
	fi
	WT="$TW_WT"
	LOGS="$(mktemp -d "$TW_TMP/check_each_commit_logs.XXXXXX" 2>/dev/null)" \
		|| { LOGS=""; echo "check_each_commit: cannot create a log directory under $TW_TMP" >&2; exit 2; }
	trap 'echo "check_each_commit: interrupted" >&2; exit 130' INT TERM HUP
	# Job control: each background child gets its own process group, so an
	# interrupt can kill a child with everything it started (Godot included).
	set -m

	if ! tw_add "${COMMITS[0]}"; then
		echo "check_each_commit: cannot create a temporary worktree at $WT" >&2
		exit 2
	fi

	# Without Godot, hide every way run_checks.sh and its checks find one:
	# an unimported tree would fail the Godot-backed checks.
	NO_GODOT_PATH="$(path_without_godot "$TW_WORK/path")" \
		|| { echo "check_each_commit: cannot build a PATH without godot" >&2; exit 2; }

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
		SKIPPED=()
		# Never check out or clean anything but our own worktree.
		tw_check || { echo "check_each_commit: $WT is no longer our worktree; stopping" >&2; exit 2; }
		if ! git -C "$WT" checkout -q -f --detach "$sha" > "$log" 2>&1 \
				|| ! git -C "$WT" clean -q -fd >> "$log" 2>&1; then
			failed="(checkout)"
		elif [ -n "$GODOT" ] && ! isolate_user_dir >> "$log" 2>&1; then
			failed="(no user:// isolation: tests/agent_user_dir.sh missing or failed; Godot would use the real user dir)"
		elif [ -n "$GODOT" ] && ! run_child "$log" "$WT/tests/import.sh" "$GODOT"; then
			failed="(tests/import.sh)"
		else
			check_commit "$sha" "$log"
			failed="$FAILED_CHECKS"
		fi
		skipped=""
		[ "${#SKIPPED[@]}" -eq 0 ] || skipped=" (skipped ${#SKIPPED[@]} tooling self-test(s): no scripts/tools/ change; --all runs them)"
		if [ -z "$failed" ]; then
			echo "[$i/$N] PASS $label$skipped"
			continue
		fi
		FAILED_COMMITS=$((FAILED_COMMITS + 1))
		echo "[$i/$N] FAIL $label: $failed$skipped"
		report_failure "$log" "$failed"
		if [ "${failed#(}" != "$failed" ]; then
			has_first "$failed" || FIRST_FAIL+=("$failed	$label")
		else
			for check in $failed; do
				has_first "$check" || FIRST_FAIL+=("$check	$label")
			done
		fi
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
