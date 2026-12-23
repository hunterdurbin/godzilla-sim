#!/bin/bash
# Merge a ticket branch into the checked-out feat/* branch — only after the
# FULL unit suite passes on the merged result (hunterdurbin/godzilla-sim-issue-tracker#83).
#
# Usage: scripts/tools/merge_ticket.sh <ticket-branch> [godot_binary]
#   Run it in the tree where the feat/* branch is checked out.
#   godot_binary  default: $GODOT_BIN, then `godot`
#
# Steps:
#   1. Refuse unless HEAD is a feat/* branch and no tracked file is modified
#      or staged (untracked files are ignored: they are not part of what gets
#      tested or merged, and git itself refuses to overwrite one).
#   2. In a temporary detached worktree at the feat tip, `git merge --no-ff`
#      the ticket branch (message "Merge branch '<ticket>' into <feat>").
#      A conflict refuses: resolve it on the ticket branch and rerun — except
#      when the only conflicted paths are translations/*.translation (files
#      Godot generates from the translations/*.csv, which then merged
#      cleanly): those are regenerated from the merged CSV by the worktree's
#      tests/import.sh, staged, and the merge is concluded
#      (hunterdurbin/godzilla-sim-issue-tracker#138).
#   3. Import that worktree (tests/import.sh), run the full unit suite there
#      (tests/run_unit_tests.sh), then scripts/tools/run_checks.sh (the same
#      mechanical checks + GDScript-warning ratchet CI runs). A failure
#      refuses; the log path is printed and the feat branch is untouched.
#   4. Fast-forward the feat branch to that tested merge commit
#      (`git merge --ff-only`), so what lands is byte-for-byte what passed,
#      still a --no-ff merge commit with the ticket as its second parent.
#
# The worktree's creation, guards and removal are
# scripts/tools/lib/temp_worktree.sh (shared with check_each_commit.sh): its
# path is checked to be a fresh directory under $TMPDIR, never this tree,
# before anything is written there or removed.
#
# Why a temporary worktree: Godot never runs against the target tree, which
# may have the editor open (a headless run there fights the editor over
# .godot/ and the imported files), and a failed suite leaves nothing to undo
# — the target tree is only touched by the final fast-forward. The worktree
# lives under $TMPDIR, outside the project, so the editor never scans it.
# The suite still shares user:// (settings.cfg, decks) with the editor, as
# every headless run of this project does: don't play from the editor
# meanwhile.
#
# Exit status: 0 = merged (or the ticket was already merged); 1 = refused.
# $MERGE_TICKET_KEEP=1 keeps the temporary worktree for inspection.
set -u

main() {
	# Trap signals first. bash runs a trap only after the running child returns,
	# and a child that then exits 0 would let the script carry on to the
	# fast-forward: remember the signal and refuse before touching the branch.
	INTERRUPTED=""
	trap 'INTERRUPTED=1' INT TERM HUP

	# This script's own repo's tests/agent_user_dir.sh, never the merged
	# branch's (resolved before any cd: $0 may be relative).
	AGENT_USER_DIR_LIB="$(cd "$(dirname "$0")/../.." && pwd -P)/tests/agent_user_dir.sh"
	TICKET="${1:-}"
	GODOT="${2:-${GODOT_BIN:-godot}}"

	refuse() { echo "merge_ticket.sh: REFUSED: $*" >&2; exit 1; }

	# Read whole on source, like main itself.
	source "$(dirname "$0")/lib/temp_worktree.sh" || refuse "cannot read scripts/tools/lib/temp_worktree.sh"

	[ -n "$TICKET" ] || refuse "usage: scripts/tools/merge_ticket.sh <ticket-branch> [godot_binary]"
	# Absolutised: a relative path would resolve against the test worktree
	# once the child scripts cd there.
	GODOT_ARG="$GODOT"
	GODOT="$(tw_godot "$GODOT")" || refuse "Godot binary not found: $GODOT_ARG (pass it as \$2 or set GODOT_BIN)"

	REPO="$(git rev-parse --show-toplevel 2>/dev/null)" || refuse "not inside a git work tree"
	cd "$REPO" || exit 1

	TARGET="$(git symbolic-ref --quiet --short HEAD)" || refuse "HEAD is detached; check out a feat/* branch"
	case "$TARGET" in
		feat/*) ;;
		*) refuse "current branch is '$TARGET'; merge_ticket.sh merges only into a feat/* branch" ;;
	esac
	[ "$TICKET" != "$TARGET" ] || refuse "cannot merge '$TARGET' into itself"
	TICKET_SHA="$(git rev-parse --verify --quiet "$TICKET^{commit}")" || refuse "no such branch or commit: $TICKET"
	[ -z "$(git status --porcelain --untracked-files=no)" ] \
		|| refuse "'$TARGET' has modified or staged files; commit or discard them first"

	START_SHA="$(git rev-parse HEAD)"
	if git merge-base --is-ancestor "$TICKET_SHA" "$START_SHA"; then
		echo "merge_ticket.sh: '$TICKET' is already merged into '$TARGET'; nothing to do"
		exit 0
	fi

	tw_make "$REPO" merge_ticket || refuse "cannot create a temporary directory under ${TMPDIR:-/tmp}"
	WORK="$TW_WORK"
	WT="$TW_WT"
	# The child scripts start Godot from inside $WT, and an interrupted run
	# orphans it (a background job ignores SIGINT): tw_kill_godot finds our
	# Godot by its arguments or its working directory.
	cleanup() {
		if [ "${MERGE_TICKET_KEEP:-0}" = 1 ]; then
			tw_kill_godot
			echo "merge_ticket.sh: kept the test worktree at $WT (git worktree remove --force $WT)"
		else
			# Our Godot first, then the tree's own user dir (agent_user_dir_ensure
			# below; named in its override.cfg), then the tree.
			tw_kill_godot
			declare -F agent_user_dir_remove > /dev/null && agent_user_dir_remove "$WT"
			tw_remove
		fi
	}
	trap cleanup EXIT

	tw_add "$START_SHA" 2> /dev/null || refuse "cannot create a test worktree at $WT"
	if git show-ref --verify --quiet "refs/heads/$TICKET"; then
		MSG="Merge branch '$TICKET' into $TARGET"
	else
		MSG="Merge commit '$TICKET' into $TARGET"
	fi
	# translations/*.translation are binary files Godot's CSV importer generates
	# from the translations/*.csv beside them, so two branches that both edit a
	# CSV conflict on them even when the CSV merges cleanly. When those are the
	# ONLY conflicts (so no CSV conflicted), regenerate them from the merged CSV
	# with the merged tree's own import and conclude the merge. Returns 1 when
	# the conflicts don't qualify, 2 when the regeneration fails.
	regenerate_translations() {
		local path
		[ -n "$CONFLICTS" ] || return 1
		while IFS= read -r path; do
			case "$path" in
				translations/*/*) return 1 ;;
				translations/*.translation) ;;
				*) return 1 ;;
			esac
		done <<< "$CONFLICTS"
		echo "merge_ticket.sh: only generated translations conflict; regenerating them from the merged CSV:"
		printf '%s\n' "$CONFLICTS" | sed 's/^/  /'
		# A conflicted binary file holds our side: delete it, so the import must
		# write it (and one it does not write fails below).
		while IFS= read -r path; do rm -f "$WT/$path"; done <<< "$CONFLICTS"
		"$WT/tests/import.sh" "$GODOT" > "$WORK/regen.log" 2>&1 || {
			cat "$WORK/regen.log" >&2
			echo "merge_ticket.sh: the import that regenerates the translations failed" >&2
			return 2
		}
		while IFS= read -r path; do
			if [ ! -f "$WT/$path" ]; then
				echo "merge_ticket.sh: the import did not regenerate $path" >&2
				return 2
			fi
			git -C "$WT" add -- "$path" || return 2
		done <<< "$CONFLICTS"
		[ -z "$(git -C "$WT" diff --name-only --diff-filter=U)" ] || return 2
		# --no-verify: the hooks are the target repo's pre-commit (run_checks.sh
		# runs on this tree below anyway), and a clean `git merge` runs none.
		git -C "$WT" commit --no-verify -q -m "$MSG" > "$WORK/commit.log" 2>&1 || {
			cat "$WORK/commit.log" >&2
			return 2
		}
	}

	tw_check || refuse "$WT is not the test worktree; '$TARGET' is untouched"
	if ! git -C "$WT" merge --no-ff --no-edit -m "$MSG" "$TICKET_SHA" > "$WORK/merge.log" 2>&1; then
		CONFLICTS="$(git -C "$WT" diff --name-only --diff-filter=U)"
		regenerate_translations
		REGEN=$?
		if [ "$REGEN" != 0 ]; then
			cat "$WORK/merge.log" >&2
			git -C "$WT" merge --abort 2>/dev/null
			[ -n "$CONFLICTS" ] || refuse "git merge failed in the test worktree (see above)"
			[ "$REGEN" = 1 ] || refuse "regenerating the conflicted translations failed (see above); '$TARGET' is untouched"
			refuse "'$TICKET' does not merge cleanly into '$TARGET'; resolve on the ticket branch and rerun"
		fi
	fi
	MERGE_SHA="$(git -C "$WT" rev-parse HEAD)"
	# Its Godot runs get their own user://, never the user's real game data
	# (hunterdurbin/godzilla-sim-issue-tracker#306; cleanup deletes the dir).
	if [ -f "$AGENT_USER_DIR_LIB" ]; then
		source "$AGENT_USER_DIR_LIB" && AGENT_USER_DIR=1 agent_user_dir_ensure "$WT" \
			|| refuse "cannot give the test worktree its own user dir ($AGENT_USER_DIR_LIB)"
	fi
	echo "merge_ticket.sh: testing $MSG (${MERGE_SHA:0:10}) in $WT"

	"$WT/tests/import.sh" "$GODOT" > "$WORK/import.log" 2>&1 || {
		cat "$WORK/import.log" >&2
		refuse "headless import of the merged tree failed"
	}

	# The runner prints its digest and the full log path; keep it on screen.
	if ! "$WT/tests/run_unit_tests.sh" "$GODOT"; then
		refuse "the unit suite fails on '$TICKET' merged into '$TARGET'; '$TARGET' is untouched"
	fi
	if ! "$WT/scripts/tools/run_checks.sh" "$GODOT"; then
		refuse "scripts/tools/run_checks.sh fails on '$TICKET' merged into '$TARGET'; '$TARGET' is untouched"
	fi

	[ -z "$INTERRUPTED" ] || refuse "interrupted; '$TARGET' is untouched"
	# The suite took minutes: make sure nobody moved the branch or dirtied the
	# tree meanwhile, or the fast-forward would land something untested.
	[ "$(git symbolic-ref --quiet --short HEAD)" = "$TARGET" ] \
		&& [ "$(git rev-parse HEAD)" = "$START_SHA" ] \
		|| refuse "'$TARGET' moved while the suite ran; rerun to test the new tip"
	[ -z "$(git status --porcelain --untracked-files=no)" ] \
		|| refuse "'$TARGET' gained modified files while the suite ran; commit or discard them and rerun"

	git merge --ff-only "$MERGE_SHA" || refuse "fast-forward of '$TARGET' to the tested merge failed"
	echo "merge_ticket.sh: MERGED '$TICKET' (${TICKET_SHA:0:10}) into '$TARGET' ($(git rev-parse --short HEAD)) — unit suite and checks passed"
	if [ "$(git rev-parse --verify --quiet "$TICKET^{commit}")" != "$TICKET_SHA" ]; then
		echo "merge_ticket.sh: WARNING: '$TICKET' moved while the suite ran; its newer commits are NOT merged — rerun" >&2
	fi
}
main "$@"; exit $?
