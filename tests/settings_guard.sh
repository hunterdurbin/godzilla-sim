#!/bin/bash
# settings.cfg leak guard (hunterdurbin/godzilla-sim-issue-tracker#308).
#
# A test that changes a GameSettings value in memory and lets any
# GameSettings.save() run before it restores the value persists it into
# user://settings.cfg, and every later Godot run in that user dir (a
# developer's game, a UI test reading use_mobile_layout) inherits it.
# The runners snapshot settings.cfg before Godot starts and compare it by
# value afterwards (tests/settings_guard.py ignores Godot's rewrapping); any
# difference fails the run and prints the keys and a restore command.
#
# Use, after agent_user_dir_ensure (tests/agent_user_dir.sh) has run:
#   source tests/settings_guard.sh
#   settings_guard_begin <godot> || exit 1
#   ... the Godot runs ...
#   settings_guard_end || status=1
# A user dir with no settings.cfg first gets the one GameSettings writes at
# startup (tests/settings_guard_seed.gd, one short headless Godot), so a
# fresh dir (CI, a new worktree) is checked too.
# Without python3 the compare falls back to a byte compare.

SETTINGS_GUARD_FILE=""
SETTINGS_GUARD_SNAPSHOT=""

# settings_guard_begin <godot>: snapshot the user dir's settings.cfg.
settings_guard_begin() {
	local godot="$1" dir log pid i
	if [ -n "${AGENT_USER_DIR_PATH:-}" ]; then
		dir="$AGENT_USER_DIR_PATH"
	else
		dir="$(agent_user_dir_real "$(pwd -P)")"
	fi
	SETTINGS_GUARD_FILE="$dir/settings.cfg"
	if [ ! -f "$SETTINGS_GUARD_FILE" ]; then
		log="$(mktemp "${TMPDIR:-/tmp}/settings_guard_seed.XXXXXX")"
		"$godot" --headless --path . -s tests/settings_guard_seed.gd > "$log" 2>&1 &
		pid=$!
		# Headless Godot can wedge at exit: poll for the verdict, kill our PID.
		for i in $(seq 1 60); do
			sleep 1
			grep -q "^SETTINGS_SEED" "$log" && { sleep 1; break; }
			kill -0 "$pid" 2>/dev/null || break
		done
		kill -9 "$pid" 2>/dev/null
		wait "$pid" 2>/dev/null
		if ! grep -q "^SETTINGS_SEED: " "$log" || [ ! -f "$SETTINGS_GUARD_FILE" ]; then
			echo "settings_guard: could not seed $SETTINGS_GUARD_FILE (log: $log)"
			return 1
		fi
		rm -f "$log"
	fi
	SETTINGS_GUARD_SNAPSHOT="$(mktemp "${TMPDIR:-/tmp}/settings_guard.XXXXXX")"
	cp "$SETTINGS_GUARD_FILE" "$SETTINGS_GUARD_SNAPSHOT"
}

# settings_guard_end: 0 when settings.cfg holds the snapshot's values.
settings_guard_end() {
	local diffs
	[ -n "$SETTINGS_GUARD_SNAPSHOT" ] || return 0
	if [ ! -f "$SETTINGS_GUARD_FILE" ]; then
		diffs="  (settings.cfg was deleted)"
	elif command -v python3 > /dev/null 2>&1; then
		diffs="$(python3 tests/settings_guard.py "$SETTINGS_GUARD_SNAPSHOT" "$SETTINGS_GUARD_FILE")" && diffs=""
	else
		cmp -s "$SETTINGS_GUARD_SNAPSHOT" "$SETTINGS_GUARD_FILE" || diffs="  (bytes differ; no python3 for a by-value compare)"
	fi
	if [ -z "$diffs" ]; then
		rm -f "$SETTINGS_GUARD_SNAPSHOT"
		return 0
	fi
	echo "SETTINGS LEAK: the run changed $SETTINGS_GUARD_FILE (hunterdurbin/godzilla-sim-issue-tracker#308):"
	echo "$diffs"
	echo "A test saved a GameSettings value it did not restore first (tests/README.md § settings.cfg guard)."
	echo "Restore: cp '$SETTINGS_GUARD_SNAPSHOT' '$SETTINGS_GUARD_FILE'"
	return 1
}
