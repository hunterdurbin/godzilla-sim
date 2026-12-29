# Shared by scripts/tools/merge_ticket.sh and check_each_commit.sh (sourced,
# from inside their main): a temporary detached worktree under $TMPDIR that
# can never be the caller's tree (hunterdurbin/godzilla-sim-issue-tracker#290).
#
# The guard exists because `WORK="$(cd "$(mktemp -d …)" && pwd -P)"` with a
# failing mktemp is `cd ""`, which succeeds and leaves WORK = the caller's
# directory — and cleanup's `rm -rf "$WORK"` would then delete it. Here every
# path is checked (tw_safe) before any use, checkout, clean or removal.
#
#   tw_godot <godot>     print <godot> absolutised (a relative path would
#                        resolve against the worktree); return 1 when it is
#                        neither on PATH nor an executable file.
#   tw_make <repo> <prefix>
#                        create $TMPDIR/<prefix>.XXXXXX; set TW_WORK (it,
#                        resolved) and TW_WT ($TW_WORK/tree). Return 1 on any
#                        failure, leaving both empty.
#   tw_add <commit>      `git worktree add --detach "$TW_WT" <commit>` (output
#                        to stderr on failure), then tw_check. Return 1 on
#                        failure.
#   tw_check             return 1 unless TW_WORK is safe and $TW_WT is the
#                        top level of its own git worktree: run before every
#                        command that writes there (checkout, clean, merge).
#   tw_remove            kill our Godot (tw_kill_godot), remove the worktree
#                        and $TW_WORK, prune. A no-op on an unsafe TW_WORK.
#   tw_kill_godot        kill -9 each Godot process whose arguments name $TW_WT
#                        (one argument equal to it or under it) or whose cwd
#                        is inside it.
# The caller keeps its own process-group kill for its own children.

TW_REPO=""
TW_TMP=""
TW_PREFIX=""
TW_WORK=""
TW_WT=""

tw_godot() {
	local g="$1"
	[ -n "$g" ] || return 1
	if ! command -v "$g" > /dev/null 2>&1 && [ ! -x "$g" ]; then
		return 1
	fi
	case "$g" in
		/*) ;;
		*/*) g="$(cd "$(dirname "$g")" && pwd)/$(basename "$g")" || return 1 ;;
	esac
	printf '%s\n' "$g"
}

# tw_safe <dir>: is <dir> exactly $TW_TMP/$TW_PREFIX.XXXXXX, an existing
# directory, and neither the repo nor above it?
tw_safe() {
	local dir="$1"
	[ -n "$dir" ] && [ -n "$TW_TMP" ] && [ -n "$TW_PREFIX" ] && [ -n "$TW_REPO" ] || return 1
	[ "$dir" != "$TW_REPO" ] || return 1
	case "$dir" in
		"$TW_TMP/$TW_PREFIX".??????) ;;
		*) return 1 ;;
	esac
	case "${dir#"$TW_TMP/$TW_PREFIX".}" in
		*/*) return 1 ;;
	esac
	case "$TW_REPO/" in
		"$dir"/*) return 1 ;;
	esac
	[ -d "$dir" ] && [ ! -L "$dir" ]
}

tw_make() {
	local repo="$1" prefix="$2" tmp dir
	TW_WORK=""
	TW_WT=""
	TW_PREFIX="$prefix"
	TW_REPO="$(cd "$repo" 2>/dev/null && pwd -P)" || return 1
	[ -n "$TW_REPO" ] || return 1
	tmp="${TMPDIR:-/tmp}"
	TW_TMP="$(cd "$tmp" 2>/dev/null && pwd -P)" || return 1
	[ -n "$TW_TMP" ] || return 1
	dir="$(mktemp -d "$TW_TMP/$prefix.XXXXXX" 2>/dev/null)" || return 1
	[ -n "$dir" ] || return 1
	dir="$(cd "$dir" 2>/dev/null && pwd -P)" || return 1
	tw_safe "$dir" || return 1
	TW_WORK="$dir"
	TW_WT="$dir/tree"
}

tw_check() {
	tw_safe "$TW_WORK" || return 1
	[ "$TW_WT" = "$TW_WORK/tree" ] || return 1
	[ "$(git -C "$TW_WT" rev-parse --show-toplevel 2>/dev/null)" = "$TW_WT" ]
}

tw_add() {
	local out
	tw_safe "$TW_WORK" || return 1
	if ! out="$(git -C "$TW_REPO" worktree add --detach "$TW_WT" "$1" 2>&1)"; then
		printf '%s\n' "$out" >&2
		return 1
	fi
	tw_check
}

tw_kill_godot() {
	[ -n "$TW_WT" ] || return 0
	local pid comm args cwd
	while read -r pid comm; do
		[ -n "$pid" ] || continue
		case "$(printf '%s' "${comm##*/}" | tr '[:upper:]' '[:lower:]')" in
			godot*) ;;
			*) continue ;;
		esac
		args="$(ps -o args= -p "$pid" 2>/dev/null)"
		case " $args " in
			*" $TW_WT "*|*" $TW_WT/"*) kill -9 "$pid" 2>/dev/null; continue ;;
		esac
		cwd="$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')"
		[ -n "$cwd" ] || cwd="$(readlink "/proc/$pid/cwd" 2>/dev/null)"
		case "$cwd" in "$TW_WT"|"$TW_WT"/*) kill -9 "$pid" 2>/dev/null ;; esac
	done < <(ps -axo pid=,comm= 2>/dev/null)
}

tw_remove() {
	tw_safe "$TW_WORK" || return 0
	tw_kill_godot
	git -C "$TW_REPO" worktree remove --force "$TW_WT" 2>/dev/null
	tw_safe "$TW_WORK" && rm -rf "$TW_WORK"
	git -C "$TW_REPO" worktree prune 2>/dev/null
	return 0
}
