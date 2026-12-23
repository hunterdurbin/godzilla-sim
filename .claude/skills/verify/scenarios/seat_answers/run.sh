#!/bin/bash
# run.sh <godot> <out_dir> <minutes> [extra user args...]
# A bots-only All Together game on the real board; prints the answer-warning
# counts (hunterdurbin/godzilla-sim-issue-tracker#336). Kills only its own
# Godot (poll, then kill -9: headless/headful Godot can wedge at exit);
# launched through tests/headful_launch.sh, so `$!` is still Godot's PID.
set -u
main() {
	local godot="$1" out="$2" min="$3"
	shift 3
	cd "$(dirname "$0")/../../../../.." || exit 1
	source tests/agent_user_dir.sh && agent_user_dir_ensure . || exit 1
	mkdir -p "$out"
	local log="$out/godot.log"
	tests/headful_launch.sh "$godot" --path . res://.claude/skills/verify/scenarios/seat_answers/at_bots_driver.tscn \
		-- --minutes="$min" "$@" > "$log" 2>&1 &
	local pid=$!
	echo "pid $pid log $log"
	local limit=$(( ${min%.*} * 60 + 120 )) t=0
	while kill -0 "$pid" 2>/dev/null; do
		sleep 2
		t=$((t + 2))
		if grep -q "^\[Seat336.*\] DONE" "$log"; then sleep 3; break; fi
		if [ "$t" -ge "$limit" ]; then echo TIMEOUT; break; fi
	done
	kill -9 "$pid" 2>/dev/null
	grep -E "^\[Seat336" "$log" | grep -E "GAME OVER|DONE" | tail -2
	echo "turns: $(grep -cE '^\[Seat336.*\] TURN' "$log")"
	echo "Unsolicited resolve: $(grep -c 'Unsolicited resolve' "$log")"
	echo "Duplicate resolve: $(grep -c 'Duplicate resolve' "$log")"
	echo "seat-mismatched resolve: $(grep -cE 'Resolve for .* from seat' "$log")"
	echo "closed past prompts: $(grep -c 'the engine moved past' "$log")"
	echo "SCRIPT ERROR: $(grep -c 'SCRIPT ERROR' "$log")"
}
main "$@"
