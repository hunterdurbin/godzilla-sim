#!/bin/bash
# PROTOTYPE (#156): headful run of ProtoVerify with wedge guard.
# Usage: scenes/tutorial_prototype/run_verify.sh <godot> <shots_dir> [--mobile]
GODOT="$1"; SHOTS="$2"; EXTRA="${3:-}"
cd "$(dirname "$0")/../.."
LOG="$SHOTS/run${EXTRA:+_mobile}.log"
mkdir -p "$SHOTS"
"$GODOT" --path . res://scenes/tutorial_prototype/ProtoVerify.tscn -- --shots="$SHOTS" $EXTRA > "$LOG" 2>&1 &
PID=$!
for i in $(seq 1 240); do
	sleep 1
	grep -qE "^\[ProtoVerify\] DONE|Parse Error" "$LOG" && break
	kill -0 $PID 2>/dev/null || break
done
sleep 1
kill -9 $PID 2>/dev/null
grep -E "^\[Proto|SCRIPT ERROR|Parse Error|ERROR: .*tutorial_prototype" -A1 "$LOG" | grep -v "^--$"
