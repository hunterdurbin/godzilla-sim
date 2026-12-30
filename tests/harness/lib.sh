#!/bin/bash
# Shared helpers for the harness runners (source it; not executable alone).
#
# Each runner owns only the processes it starts: track every background PID
# with harness_track, and the EXIT trap kills exactly those. A server the
# user runs from the editor (or another runner's) is never touched.

HARNESS_PIDS=""

# Agent worktrees keep their own user:// (hunterdurbin/godzilla-sim-issue-tracker#306):
# each runner calls agent_user_dir_ensure before its first Godot.
source "$(dirname "${BASH_SOURCE[0]}")/../agent_user_dir.sh"

# The run starts here: a leak or timeout verdict says when the Mac's lid was
# closed during it (tests/lib/lid.sh).
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lid.sh"
lid_run_begin
HARNESS_TIMED_OUT=0
# A test client's or pilot's own FAIL line for a wait that ran out.
HARNESS_TIMEOUT_RE='FAIL: (timeout \(|global timeout|blocked in |stalled [0-9]|no room code file)'

# Print the lid hint when this run timed out: a wait of the runner's own ran
# out, or a log in dir $1 says a client's did.
harness_lid_timeout_line() {
  [ "$HARNESS_TIMED_OUT" = 1 ] || grep -qE "$HARNESS_TIMEOUT_RE" "$1"/*.log 2>/dev/null || return 0
  lid_timeout_line
}

# Remember a background process this runner started.
harness_track() {
  HARNESS_PIDS="$HARNESS_PIDS $1"
}

# Kill every tracked process (-9: headless Godot can wedge at exit).
harness_cleanup() {
  for pid in $HARNESS_PIDS; do
    kill -9 "$pid" 2>/dev/null
  done
}

# Keep the machine awake while this runner lives (macOS `caffeinate -dimsu`):
# Godot stops drawing while the display is off, which parks a headful
# pilot's screenshots (hunterdurbin/godzilla-sim-issue-tracker#296), and
# the audio mixer stops while the machine idles or sleeps, so every sound
# still playing leaks at exit (hunterdurbin/godzilla-sim-issue-tracker#313:
# the whole 4-player SFX pool). It
# runs beside the Godot processes, not as their parent, so a tracked Godot
# PID is still Godot's own. caffeinate is tracked too: the EXIT trap kills
# it, and `-w $$` ends it when the runner dies without the trap (SIGKILL).
# No caffeinate (Linux): nothing to do.
harness_keep_awake() {
  command -v caffeinate >/dev/null 2>&1 || return 0
  caffeinate -dimsu -w $$ &
  harness_track $!
}

# Whether port $1 is taken: a TCP listener, or with $2 = udp any bound UDP
# socket (ENet, the listen-server host's transport, is UDP).
harness_port_busy() {
  if [ "${2:-tcp}" = "udp" ]; then
    lsof -nP -iUDP:"$1" >/dev/null 2>&1
  else
    lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1
  fi
}

# Whether port $1's pair is taken, $2 = tcp (default) or udp. tcp: $1 or
# $1+1 (the dedicated server also listens on PORT+1 for HTTP,
# scripts/server/server_main.gd). udp (run_listen.sh's ENet host): $1 only.
harness_port_pair_busy() {
  local proto="${2:-tcp}"
  harness_port_busy "$1" "$proto" && return 0
  [ "$proto" = "tcp" ] && harness_port_busy $(($1 + 1)) "$proto"
}

# Print the first free port from $1 upward ($2 = proto, harness_port_pair_busy):
# tcp steps by 2, so two unpinned runs' PORT/PORT+1 pairs never overlap.
harness_free_port() {
  local p="$1" proto="${2:-tcp}" step=1
  [ "$proto" = "tcp" ] && step=2
  while harness_port_pair_busy "$p" "$proto"; do
    p=$((p + step))
  done
  echo "$p"
}

# Choose the run's port; sets PORT and HARNESS_PORT_PINNED. Contract: call
# it once, in the runner's own shell (never in $(...): it sets globals),
# before harness_start_server, which reads HARNESS_PORT_PINNED.
# - PORT set on entry: pinned (HARNESS_PORT_PINNED=1). Fails if its pair is
#   taken; harness_start_server never moves it.
# - PORT unset: the first free port from $1 (default 12091), $2 = tcp|udp
#   (harness_free_port); HARNESS_PORT_PINNED=0. Free now is no reservation:
#   two runs started together can both pick it, so harness_start_server
#   retries the next one when its bind fails.
harness_port() {
  local start="${1:-12091}"
  local proto="${2:-tcp}"
  if [ -n "${PORT:-}" ]; then
    HARNESS_PORT_PINNED=1
    if harness_port_pair_busy "$PORT" "$proto"; then
      if [ "$proto" = "tcp" ]; then
        echo "FAIL: PORT=$PORT (or PORT+1, the server's HTTP port) is already in use" >&2
      else
        echo "FAIL: PORT=$PORT is already in use" >&2
      fi
      return 1
    fi
    return 0
  fi
  HARNESS_PORT_PINNED=0
  PORT="$(harness_free_port "$start" "$proto")"
}

# Forget a tracked PID (it has been killed and reaped).
harness_untrack() {
  local pid kept=""
  for pid in $HARNESS_PIDS; do
    [ "$pid" = "$1" ] || kept="$kept $pid"
  done
  HARNESS_PIDS="$kept"
}

# Wait up to $2 seconds for process $1 to exit; return 1 if it hasn't.
harness_wait_exit() {
  local waited=0
  while kill -0 "$1" 2>/dev/null; do
    [ "$waited" -ge "$2" ] && return 1
    sleep 1
    waited=$((waited + 1))
  done
}

# Wait for a game's two clients (PIDs $1 and $2) and set EA and EB to their
# exit codes. When one fails, the other is killed (exit 137): it would only
# wait out the server's grace for the missing player.
harness_wait_pair() {
  while kill -0 "$1" 2>/dev/null && kill -0 "$2" 2>/dev/null; do
    sleep 0.5
  done
  if ! kill -0 "$1" 2>/dev/null; then
    wait "$1"; EA=$?
    [ "$EA" -eq 0 ] || kill -9 "$2" 2>/dev/null
    wait "$2"; EB=$?
  else
    wait "$2"; EB=$?
    [ "$EB" -eq 0 ] || kill -9 "$1" 2>/dev/null
    wait "$1"; EA=$?
  fi
}

# Print why connections closed: each client log's ($2...) own line, and the
# reasons in $1/server.log (every game's so far: the server knows no games).
harness_print_closes() {
  local dir="$1"
  shift
  grep -h "FAIL: connection closed" "$@" | sed 's/^/  /'
  grep -h "^WARNING: \[ConnMgr\].* closing\|^\[ConnMgr\].* closing" "$dir/server.log" | sed 's/^/  server: /'
}

# The leak report a `godot --verbose` run prints at exit, one
# `Leaked instance: <Class>:<id>` line per object still alive. Count the
# report in log $1 into two globals: LEAKED, every line but a
# GDScriptFunctionState (an engine object or a node: a match not torn down,
# scripts/core/README.md § Contracts), and COROUTINES, the
# GDScriptFunctionState ones (suspended coroutines: their number varies 1-16
# between clean runs, so callers report it and gate on LEAKED only). Read the
# log only once the process has exited (harness_wait_exit): the report is its
# last output. Callers: run_listen.sh, .claude/skills/verify/leak_check.sh.
harness_count_leaks() {
  LEAKED=$(grep "^Leaked instance:" "$1" | grep -vc "^Leaked instance: GDScriptFunctionState:")
  COROUTINES=$(grep -c "^Leaked instance: GDScriptFunctionState:" "$1")
}

# Print the instances in log $1 that harness_count_leaks counts as LEAKED,
# indented: a tally by class (`by class: 199 RefCounted, 45 GDScript`), then
# the first $2 (default 10) lines.
harness_print_leaks() {
  local leaks
  leaks=$(grep -h "^Leaked instance:" "$1" | grep -v "^Leaked instance: GDScriptFunctionState:")
  echo "    by class: $(echo "$leaks" | sed -E 's/^Leaked instance: ([^:]+):.*/\1/' | sort | uniq -c | sort -rn \
    | awk '{printf "%s%s %s", (NR > 1 ? ", " : ""), $1, $2}')"
  echo "$leaks" | head -"${2:-10}" | sed 's/^/    /'
}

# Start the dedicated server on $PORT (chosen by harness_port) with extra
# flags $@, logging to $LOGDIR/server.log, and wait until it is ready (both
# its WebSocket and its HTTP PORT+1 listener bound). Sets SERVER_PID. If it
# cannot bind and PORT is unpinned, another run took the port between
# harness_port and the bind (two unpinned runs started together): kill it,
# pick the next free port from PORT+2 and retry, up to
# $HARNESS_SERVER_TRIES tries (default 5), so PORT may change; read it only
# after this returns. Pinned: no retry.
harness_start_server() {
  local max_tries="${HARNESS_SERVER_TRIES:-5}"
  local try=1
  while :; do
    "$GODOT" --headless --path . scenes/server/ServerMain.tscn -- --port="$PORT" --no-stats "$@" > "$LOGDIR/server.log" 2>&1 &
    SERVER_PID=$!
    harness_track "$SERVER_PID"
    harness_server_ready "$SERVER_PID" && return 0
    kill -9 "$SERVER_PID" 2>/dev/null
    wait "$SERVER_PID" 2>/dev/null
    harness_untrack "$SERVER_PID"
    if [ "${HARNESS_PORT_PINNED:-1}" = "1" ] || [ "$try" -ge "$max_tries" ]; then
      echo "FAIL: server did not start on port $PORT" >&2
      cat "$LOGDIR/server.log" >&2
      # Still running and not ready: the wait ran out.
      [ "${HARNESS_SERVER_WAITED_OUT:-0}" = 1 ] && lid_timeout_line
      return 1
    fi
    mv "$LOGDIR/server.log" "$LOGDIR/server_try$try.log"
    echo "server could not bind port $PORT (another run took it); retrying" >&2
    PORT="$(harness_free_port $((PORT + 2)) tcp)"
    try=$((try + 1))
  done
}

# Poll $LOGDIR/server.log (server PID $1) for up to $HARNESS_SERVER_TIMEOUT
# seconds (default 20): 0 once the server prints `[Server] READY` (both
# listeners bound; scripts/server/server_main.gd prints it); 1 at once on a
# bind failure (headless Godot can hang at exit instead of quitting) or if
# the server exits, else 1 at the timeout.
harness_server_ready() {
  local timeout_s="${HARNESS_SERVER_TIMEOUT:-20}"
  local log="$LOGDIR/server.log"
  local waited=0
  HARNESS_SERVER_WAITED_OUT=0
  while [ "$waited" -lt "$timeout_s" ]; do
    grep -q "^\[Server\] READY$" "$log" && return 0
    grep -qE "Failed to listen on port|HTTP listener failed" "$log" && return 1
    kill -0 "$1" 2>/dev/null || return 1
    sleep 1
    waited=$((waited + 1))
  done
  HARNESS_SERVER_WAITED_OUT=1
  return 1
}

# The two sides' match logs ($1 and $2, tests/harness/match_log_file.gd) must
# be the same: print their length, or the first differences and return 1.
harness_compare_match_logs() {
  local lines
  if [ ! -s "$1" ] || [ ! -s "$2" ]; then
    echo "  match log: missing or empty: $1 or $2"
    return 1
  fi
  lines=$(wc -l < "$1" | tr -d ' ')
  if cmp -s "$1" "$2"; then
    echo "  match log: the same $lines entries on both sides"
    return 0
  fi
  echo "  match log: the sides differ ($lines and $(wc -l < "$2" | tr -d ' ') entries): $1 $2"
  diff "$1" "$2" | cut -c1-200 | head -10 | sed 's/^/    /'
  return 1
}

# An OnlinePilot's verdict line: `[Pilot creator] PASS (...)` / `... FAIL ...`.
HARNESS_VERDICT_RE='^\[Pilot [a-z]+\] (PASS|FAIL)'

# Wait until every log $2... holds a pilot verdict line, polling every 3 s.
# After $1 seconds without them, print the FAIL line and return 1.
harness_wait_verdicts() {
  local timeout_s="$1"
  shift
  local deadline=$(( $(date +%s) + timeout_s ))
  local log all
  while :; do
    all=1
    for log in "$@"; do
      grep -qE "$HARNESS_VERDICT_RE" "$log" || all=0
    done
    [ "$all" -eq 1 ] && return 0
    if [ "$(date +%s)" -ge "$deadline" ]; then
      echo "FAIL: no verdict after ${timeout_s}s" >&2
      HARNESS_TIMED_OUT=1
      return 1
    fi
    sleep 3
  done
}

# Grep every log in dir $1 for DESYNC and SCRIPT ERROR, print
# `=== Summary: $2, files-with-desyncs=N, files-with-script-errors=M ($3: $1) ===`
# and the first hits; return 1 if any log has either.
harness_log_errors() {
  local dir="$1" label="$2" what="$3"
  local desyncs errors status=0
  desyncs=$(grep -l "DESYNC" "$dir"/*.log 2>/dev/null | wc -l | tr -d ' ')
  errors=$(grep -l "SCRIPT ERROR" "$dir"/*.log 2>/dev/null | wc -l | tr -d ' ')
  echo "=== Summary: $label, files-with-desyncs=$desyncs, files-with-script-errors=$errors ($what: $dir) ==="
  if [ "$desyncs" != "0" ]; then grep -h "DESYNC" "$dir"/*.log | head -5; status=1; fi
  if [ "$errors" != "0" ]; then grep -hA3 "SCRIPT ERROR" "$dir"/*.log | head -20; status=1; fi
  harness_lid_timeout_line "$dir"
  return $status
}
