#!/bin/bash
# Claude Code status line: a progress bar per running run_sim_diff.sh.
#
# run_sim_diff.sh writes <tree>/.godot/sim_progress/<pid> (key=value: label,
# games, pairs, pair, phase, work) and removes it on exit; this reads each
# such file in EVERY worktree of the repo (agents run sims from ticket
# worktrees) whose pid is alive, and counts the [SimResult] lines already in
# the current pair's base/head logs. It also shows a stage per ticket
# worktree (ticket/<n>-… branches): edit / unit suite / sim / committed.
# Prints nothing when nothing runs. Wired in .claude/settings.local.json
# ("statusLine").
#
# Example: sim KAIJU v KAIJU ▓▓▓▓░░░░░░ 38% · pair 3/8 · games 27/40

cat > /dev/null # the status-line JSON on stdin is not needed
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
TREES=()
while IFS= read -r line; do
	case "$line" in worktree\ *) TREES+=("${line#worktree }") ;; esac
done < <(git -C "$REPO" worktree list --porcelain 2>/dev/null)
[ "${#TREES[@]}" -gt 0 ] || TREES=("$REPO")

segs=()
for tree in "${TREES[@]}"; do
DIR="$tree/.godot/sim_progress"
[ -d "$DIR" ] || continue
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
done

# Ticket worktrees: one stage per ticket/<n>-… branch.
procs="$(ps -eo args 2>/dev/null)"
base="$(git -C "$REPO" rev-parse -q --verify main 2>/dev/null)"
for tree in "${TREES[@]}"; do
	[ "$tree" = "$REPO" ] && continue
	br="$(git -C "$tree" symbolic-ref -q --short HEAD 2>/dev/null)"
	case "$br" in ticket/*) ;; *) continue ;; esac
	n="${br#ticket/}"; n="#${n%%-*}"
	changed=$(git -C "$tree" status --short 2>/dev/null | wc -l | tr -d ' ')
	commits=0
	[ -n "$base" ] && commits=$(git -C "$tree" rev-list --count "$base..HEAD" 2>/dev/null || echo 0)
	if printf '%s\n' "$procs" | grep -F "$tree" | grep -q "BotSimulationRunner\|run_sim_diff"; then st="▶ sim"
	elif printf '%s\n' "$procs" | grep -F "$tree" | grep -q "gdunit\|run_unit_tests"; then st="▶ unit suite"
	elif [ "$commits" -gt 0 ] && [ "$changed" -eq 0 ]; then st="✔ committed"
	elif [ "$changed" -gt 0 ]; then st="✎ editing ($changed)"
	else st="… planning"; fi
	segs+=("$n $st")
done

out=""
for s in "${segs[@]+"${segs[@]}"}"; do
	[ -n "$out" ] && out+="  |  "
	out+="$s"
done
printf '%s' "$out"
