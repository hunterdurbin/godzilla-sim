# Sourced, not run: the wedge guard of the headless-Godot runners
# (tests/run_unit_tests.sh, tests/ui/run_ui_tests.sh,
# tests/ui/run_lesson_playthroughs.sh). Headless Godot can hang at exit
# after its verdict, so a runner starts Godot in the background with its
# output in a log and calls:
#
#   wait_verdict <pid> <log> <stop_ere> <timeout_s> <grace_s> [<refresh_fn>]
#
# Polls <log> every 0.5 s. Once a line matches the extended regex
# <stop_ere>, waits up to <grace_s> seconds for a clean exit, then stops.
# Past <timeout_s> seconds it stops too. A process still running when it
# stops is ours to kill (TERM, then -9; never pkill: the editor and other
# Godots may run). <refresh_fn>, a function name, runs before each look at
# <log> (e.g. to rewrite it from a raw log).
# Sets WV_STATUS (the process's own exit status; "" when it was killed) and
# WV_TIMED_OUT (1 when <timeout_s> passed with no <stop_ere> line, else 0).
# bash 3.2 safe.

wait_verdict() {
	local pid="$1" log="$2" stop_re="$3" timeout="$4" grace="$5" refresh="${6:-}"
	local start ticks=0
	start=$(date +%s)
	WV_STATUS=""
	WV_TIMED_OUT=0
	while kill -0 "$pid" 2>/dev/null; do
		[ -z "$refresh" ] || "$refresh"
		if grep -qE "$stop_re" "$log" 2>/dev/null; then
			# Let a clean exit land, then stop a wedged one.
			while kill -0 "$pid" 2>/dev/null && [ "$ticks" -lt $((grace * 2)) ]; do
				sleep 0.5; ticks=$((ticks + 1))
			done
			break
		fi
		if [ $(( $(date +%s) - start )) -ge "$timeout" ]; then WV_TIMED_OUT=1; break; fi
		sleep 0.5
	done
	if kill -0 "$pid" 2>/dev/null; then # still running: wedged or timed out
		kill "$pid" 2>/dev/null; sleep 0.2; kill -9 "$pid" 2>/dev/null
		{ wait "$pid"; } 2>/dev/null # the braces hush the shell's "Killed"
	else
		wait "$pid"; WV_STATUS=$?
	fi
	[ -z "$refresh" ] || "$refresh"
	return 0
}
