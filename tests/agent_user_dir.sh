#!/bin/bash
# Agent runs keep their own user:// (hunterdurbin/godzilla-sim-issue-tracker#306).
#
# Godot reads an `override.cfg` beside project.godot. In a tree that is
# isolated (below), agent_user_dir_ensure writes an untracked, git-ignored one
# that turns on application/config/use_custom_user_dir with a per-tree
# custom_user_dir_name, so that tree's Godot runs read and write
#   macOS: ~/Library/Application Support/godzilla-sim-agent-<dir>-<hash>/
#   Linux: ${XDG_DATA_HOME:-~/.local/share}/godzilla-sim-agent-<dir>-<hash>/
# instead of the real game's user data. The real game's folder holds the
# user's settings, decklists, saves and replays, and the game prunes saves and
# replays to the 50 newest: an agent run there destroys real data.
#
# Isolated: a linked git worktree (its `.git` is a file: every agent worktree
# under .claude/worktrees/, merge_ticket.sh's test tree, the sim's trees), or
# any tree when CLAUDECODE is set (Claude Code sets it in its shells; the
# user's terminal and editor do not). AGENT_USER_DIR=1 forces it;
# AGENT_USER_DIR=0 turns it off and removes this script's override.cfg (never
# one it did not write). Agents always work from a worktree: an override.cfg
# in the main checkout would move the user's own editor runs too.
# A new agent dir is seeded once with copies (APFS clones where possible) of
# the real dir's CardContent/ (card art), custom/ and decklists/ (a symlinked
# one is skipped with a warning); nothing else, so settings.cfg starts at the
# defaults. The real dir is only read.
#
# Use: `source tests/agent_user_dir.sh` and call `agent_user_dir_ensure
# [project_dir]` before starting Godot; it prints `agent user dir: <path>`
# when it isolates. Run it:
#   tests/agent_user_dir.sh [project_dir]   make sure of it, print the user dir
#   tests/agent_user_dir.sh --prune         delete agent dirs whose tree is gone
# Callers: the verify skill's wrappers, tests/import.sh (so the sim's trees),
# tests/run_unit_tests.sh, tests/ui/run_lesson_playthroughs.sh,
# tests/ui/run_ui_tests.sh,
# tests/harness/run_*.sh, tests/sim/run_all_together_sim.sh,
# scripts/tools/run_checks.sh, scripts/tools/merge_ticket.sh, and
# githooks/post-checkout on `git worktree add` (an extra layer when installed;
# the callers are the guarantee).
#
# Merge safety: override.cfg is git-ignored and no export filter includes
# it; never export from an agent worktree. Godot writes the values it loaded
# from override.cfg into project.godot whenever it saves the project settings
# (the editor does on a settings change): scripts/tools/check_project_user_dir.py
# fails a project.godot that sets either key, which would move every
# player's data.

AGENT_USER_DIR_PREFIX="godzilla-sim-agent-"
AGENT_USER_DIR_MARK="; Written by tests/agent_user_dir.sh (hunterdurbin/godzilla-sim-issue-tracker#306): agent runs keep their own user://."
# In each agent dir: the mark, then the owning tree's path.
AGENT_USER_DIR_OWNER=".agent_user_dir_owner"

# agent_user_dir_isolated <project_dir>: should this tree get its own dir?
agent_user_dir_isolated() {
	case "${AGENT_USER_DIR:-}" in
		0) return 1 ;;
		1) return 0 ;;
	esac
	[ -n "${CLAUDECODE:-}" ] && return 0
	# A linked worktree's .git is a file; the main checkout's is a directory.
	[ -f "$1/.git" ]
}

# agent_user_dir_name <project_dir>: the custom_user_dir_name for that tree.
agent_user_dir_name() {
	local base hash
	base="$(basename "$1" | tr -c 'A-Za-z0-9._\n-' '_')"
	hash="$(printf '%s' "$1" | cksum | cut -d' ' -f1)"
	echo "${AGENT_USER_DIR_PREFIX}${base}-${hash}"
}

# agent_user_dir_root: where Godot puts a custom user dir (OS::get_data_path).
agent_user_dir_root() {
	if [ "$(uname -s)" = Darwin ]; then
		echo "$HOME/Library/Application Support"
	else
		echo "${XDG_DATA_HOME:-$HOME/.local/share}"
	fi
}

# agent_user_dir_real <project_dir>: the real game's user dir (read only).
agent_user_dir_real() {
	local name
	name="$(sed -n 's/^config\/name="\(.*\)"$/\1/p' "$1/project.godot" | head -1)"
	if [ "$(uname -s)" = Darwin ]; then
		echo "$(agent_user_dir_root)/Godot/app_userdata/$name"
	else
		echo "$(agent_user_dir_root)/godot/app_userdata/$name"
	fi
}

# agent_user_dir_seed <real_dir> <new_dir>: copy what a fresh agent dir needs
# to look like the user's game (card art, custom assets, decklists).
agent_user_dir_seed() {
	local sub
	for sub in CardContent custom decklists; do
		if [ -L "$1/$sub" ]; then
			# Copied, it would stay a link into wherever it points: writes there.
			echo "agent_user_dir: $1/$sub is a symlink; not seeding it" >&2
			continue
		fi
		[ -d "$1/$sub" ] || continue
		# Each fallback starts clean: a failed attempt can leave a partial copy.
		cp -cRp "$1/$sub" "$2/" 2>/dev/null \
			|| { rm -rf "${2:?}/$sub"; cp -Rp --reflink=auto "$1/$sub" "$2/" 2>/dev/null; } \
			|| { rm -rf "${2:?}/$sub"; cp -Rp "$1/$sub" "$2/"; } \
			|| { echo "agent_user_dir: could not copy $1/$sub" >&2; return 1; }
	done
}

# agent_user_dir_ensure [project_dir]: in a tree that is isolated, write its
# override.cfg (unless it is already ours and current), make and seed its user
# dir, set AGENT_USER_DIR_PATH and print it. Elsewhere set it empty, print
# nothing. Fails on an override.cfg this script did not write.
agent_user_dir_ensure() {
	local proj name file want tmp seed
	AGENT_USER_DIR_PATH=""
	proj="$(cd "${1:-.}" && pwd -P)" || return 1
	if [ "${AGENT_USER_DIR:-}" = 0 ]; then
		agent_user_dir_unset "$proj"
		return 0
	fi
	agent_user_dir_isolated "$proj" || return 0
	name="$(agent_user_dir_name "$proj")"
	file="$proj/override.cfg"
	if [ -f "$file" ] && ! grep -qF "$AGENT_USER_DIR_MARK" "$file"; then
		echo "agent_user_dir: $file was not written by tests/agent_user_dir.sh; move it away (or AGENT_USER_DIR=0 to use it as it is)" >&2
		return 1
	fi
	want="$(printf '%s\n\n[application]\n\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="%s"' "$AGENT_USER_DIR_MARK" "$name")"
	if [ "$(cat "$file" 2>/dev/null)" != "$want" ]; then
		# Through a temp file: a concurrent Godot never reads half of it.
		tmp="$file.tmp.$$"
		printf '%s\n' "$want" > "$tmp" && mv -f "$tmp" "$file" || { rm -f "$tmp"; return 1; }
	fi
	AGENT_USER_DIR_PATH="$(agent_user_dir_root)/$name"
	if [ ! -d "$AGENT_USER_DIR_PATH" ]; then
		# Seeded aside and moved in whole, so a run that races this one sees no
		# half-seeded dir; the loser of the move drops its copy.
		seed="$AGENT_USER_DIR_PATH.seed.$$"
		mkdir -p "$seed" || return 1
		agent_user_dir_seed "$(agent_user_dir_real "$proj")" "$seed" || { rm -rf "$seed"; return 1; }
		mv "$seed" "$AGENT_USER_DIR_PATH" 2>/dev/null || rm -rf "$seed"
	fi
	# Which tree owns the dir: --prune deletes it once that tree is gone.
	[ -f "$AGENT_USER_DIR_PATH/$AGENT_USER_DIR_OWNER" ] \
		|| printf '%s\n%s\n' "$AGENT_USER_DIR_MARK" "$proj" > "$AGENT_USER_DIR_PATH/$AGENT_USER_DIR_OWNER"
	echo "agent user dir: $AGENT_USER_DIR_PATH"
}

# agent_user_dir_sync_decklists <project_dir>: make that tree's agent dir's
# decklists/ a fresh copy of the user's real ones (the sim names decks from
# there; tests/sim/decklists.py reads the real dir). Call after ensure.
agent_user_dir_sync_decklists() {
	local real
	real="$(agent_user_dir_real "$(cd "$1" && pwd -P)")/decklists"
	[ -n "$AGENT_USER_DIR_PATH" ] && [ -d "$real" ] && [ ! -L "$real" ] || return 0
	rm -rf "${AGENT_USER_DIR_PATH:?}/decklists"
	cp -cRp "$real" "$AGENT_USER_DIR_PATH/" 2>/dev/null \
		|| { rm -rf "${AGENT_USER_DIR_PATH:?}/decklists"; cp -Rp "$real" "$AGENT_USER_DIR_PATH/"; }
}

# agent_user_dir_unset <project_dir>: remove that tree's override.cfg if this
# script wrote it (AGENT_USER_DIR=0); a foreign one stays.
agent_user_dir_unset() {
	local file="$1/override.cfg"
	[ -f "$file" ] && grep -qF "$AGENT_USER_DIR_MARK" "$file" || return 0
	rm -f "$file" && echo "agent_user_dir: AGENT_USER_DIR=0: removed $file; Godot uses the real user dir"
}

# agent_user_dir_prune: delete every agent dir (godzilla-sim-agent-*, owner
# file carrying the mark) whose tree no longer has a project.godot.
agent_user_dir_prune() {
	local dir owner tree root
	root="$(agent_user_dir_root)"
	for dir in "$root/$AGENT_USER_DIR_PREFIX"*; do
		owner="$dir/$AGENT_USER_DIR_OWNER"
		[ -d "$dir" ] && [ ! -L "$dir" ] && [ -f "$owner" ] || continue
		[ "$(head -1 "$owner")" = "$AGENT_USER_DIR_MARK" ] || continue
		tree="$(sed -n 2p "$owner")"
		[ -n "$tree" ] && [ -f "$tree/project.godot" ] && continue
		rm -rf "$dir" && echo "pruned $dir (tree gone: $tree)"
	done
}

# agent_user_dir_remove <project_dir>: delete the agent user dir named in that
# tree's override.cfg (one this script wrote), for a throwaway tree.
agent_user_dir_remove() {
	local file="$1/override.cfg" name
	[ -f "$file" ] && grep -qF "$AGENT_USER_DIR_MARK" "$file" || return 0
	name="$(sed -n 's/^config\/custom_user_dir_name="\(.*\)"$/\1/p' "$file")"
	case "$name" in
		"$AGENT_USER_DIR_PREFIX"*/*|"") return 0 ;;
		"$AGENT_USER_DIR_PREFIX"*) rm -rf "$(agent_user_dir_root)/$name" ;;
	esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	if [ "${1:-}" = --prune ]; then
		agent_user_dir_prune
		exit 0
	fi
	agent_user_dir_ensure "${1:-$(dirname "$0")/..}" || exit 1
	[ -n "$AGENT_USER_DIR_PATH" ] || echo "not isolated: Godot uses the real user dir ($(agent_user_dir_real "$(cd "${1:-$(dirname "$0")/..}" && pwd -P)"))"
fi
