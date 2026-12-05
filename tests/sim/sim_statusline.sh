#!/bin/bash
# Claude Code status line: a progress bar per running run_sim_diff.sh.
#
# run_sim_diff.sh writes .godot/sim_progress/<pid> (key=value: label, games,
# pairs, pair, phase, work) and removes it on exit; this reads each file
# whose pid is alive and counts the [SimResult] lines already in the
# current pair's base/head logs. Prints nothing when no sim diff runs.
# Wired in .claude/settings.local.json ("statusLine").
#
# Example: sim KAIJU v KAIJU ▓▓▓▓░░░░░░ 38% · pair 3/8 · games 27/40

cat > /dev/null # the status-line JSON on stdin is not needed
DIR="$(cd "$(dirname "$0")/../.." && pwd)/.godot/sim_progress"
[ -d "$DIR" ] || exit 0

segs=()
for f in "$DIR"/*; do
	[ -f "$f" ] || continue
	pid="${f##*/}"
	case "$pid" in *[!0-9]*) continue ;; esac
	kill -0 "$pid" 2>/dev/null || { rm -f "$f"; continue; }
	label="" games=0 pairs=0 pair=0 phase="" work=""
	while IFS='=' read -r k v; do
		case "$k" in
			label) label="$v" ;;
			games) games="$v" ;;
			pairs) pairs="$v" ;;
			pair) pair="$v" ;;
			phase) phase="$v" ;;
			work) work="$v" ;;
		esac
	done < "$f"
	[ "$games" -gt 0 ] && [ "$pairs" -gt 0 ] || continue
	per_pair=$((2 * games))
	done_now=0
	if [ "$pair" -gt 0 ]; then
		for side in base head; do
			n=$(grep -c '\[SimResult\]' "$work/$side$pair.log" 2>/dev/null)
			n=${n:-0}
			[ "$n" -gt "$games" ] && n=$games
			done_now=$((done_now + n))
		done
		finished=$(((pair - 1) * per_pair + done_now))
	else
		finished=0
	fi
	total=$((pairs * per_pair))
	pct=$((finished * 100 / total))
	filled=$((pct / 10))
	bar=""
	for ((b = 0; b < 10; b++)); do
		if [ "$b" -lt "$filled" ]; then bar+="▓"; else bar+="░"; fi
	done
	case "$phase" in
		import) detail="importing" ;;
		trace) detail="pair $pair/$pairs · tracing splits" ;;
		report) detail="pair $pair/$pairs · reporting" ;;
		*) detail="pair $pair/$pairs · games $done_now/$per_pair" ;;
	esac
	segs+=("sim $label $bar $pct% · $detail")
done

out=""
for s in "${segs[@]+"${segs[@]}"}"; do
	[ -n "$out" ] && out+="  |  "
	out+="$s"
done
printf '%s' "$out"
