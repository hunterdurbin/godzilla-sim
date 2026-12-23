#!/bin/bash
# Shared helpers for the harness runners (source it; not executable alone).
#
# Each runner owns only the processes it starts: track every background PID
# with harness_track, and the EXIT trap kills exactly those. A server the
# user runs from the editor (or another runner's) is never touched.

HARNESS_PIDS=""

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

# Keep the display awake while this runner lives (macOS `caffeinate -d`):
# Godot stops drawing while the display is off, which parks a headful
# pilot's screenshots (hunterdurbin/godzilla-sim-issue-tracker#296). It
# runs beside the Godot processes, not as their parent, so a tracked Godot
# PID is still Godot's own. caffeinate is tracked too: the EXIT trap kills
# it, and `-w $$` ends it when the runner dies without the trap (SIGKILL).
# No caffeinate (Linux): nothing to do.
harness_keep_awake() {
  command -v caffeinate >/dev/null 2>&1 || return 0
  caffeinate -d -w $$ &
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

# The PORT the runner was started with (lib.sh is sourced before the runner
# sets PORT itself): pinned = harness_start_server never moves off it.
HARNESS_PORT_PINNED="${PORT:-}"

# Print a free port: $PORT if set (fails if it or PORT+1 is taken), else the
# first free one from $1 (default 12091) upward, stepping by 2. A port counts
# as free only with PORT+1 free too: the dedicated server also listens on
# PORT+1 for HTTP (scripts/server/server_main.gd), and stepping by 2 keeps
# two unpinned runs' pairs from overlapping. $2 = udp checks UDP instead of
# TCP (harness_port_busy). Free now is no reservation: two runs started
# together can both pick the same port, which harness_start_server retries.
harness_port() {
  local start="${1:-12091}"
  local proto="${2:-tcp}"
  if [ -n "${PORT:-}" ]; then
    if harness_port_busy "$PORT" "$proto" || harness_port_busy $((PORT + 1)) "$proto"; then
      echo "FAIL: PORT=$PORT (or PORT+1) is already in use" >&2
      return 1
    fi
    echo "$PORT"
    return 0
  fi
  local p="$start"
  while harness_port_busy "$p" "$proto" || harness_port_busy $((p + 1)) "$proto"; do
    p=$((p + 2))
  done
  echo "$p"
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

# Start the dedicated server on $PORT with extra flags $@, logging to
# $LOGDIR/server.log, and wait until it is ready (both its WebSocket and
# its HTTP PORT+1 listener bound). Sets SERVER_PID. If it cannot bind and
# PORT was not pinned by the caller's environment, another run took the port
# between harness_port and the bind (two unpinned runs started together):
# kill it, pick the next free port from PORT+2 and retry, up to 5 tries, so
# PORT may change; read it only after this returns. Pinned: no retry.
harness_start_server() {
  local try=1
  while :; do
    "$GODOT" --headless --path . scenes/server/ServerMain.tscn -- --port="$PORT" --no-stats "$@" > "$LOGDIR/server.log" 2>&1 &
    SERVER_PID=$!
    harness_track "$SERVER_PID"
    harness_server_ready "$SERVER_PID" && return 0
    kill -9 "$SERVER_PID" 2>/dev/null
    if [ -n "$HARNESS_PORT_PINNED" ] || [ "$try" -ge 5 ]; then
      echo "FAIL: server did not start on port $PORT"
      cat "$LOGDIR/server.log"
      return 1
    fi
    mv "$LOGDIR/server.log" "$LOGDIR/server_try$try.log"
    echo "server could not bind port $PORT (another run took it); retrying"
    local next=$((PORT + 2))
    PORT="$(unset PORT; harness_port "$next")" || return 1
    try=$((try + 1))
  done
}

# Poll $LOGDIR/server.log (server PID $1) for up to 20 s: 0 once the server
# is ready with both listeners bound; 1 if it failed to bind (it quits, or
# logs the HTTP failure) or never got ready.
harness_server_ready() {
  local waited=0
  while [ "$waited" -lt 20 ]; do
    grep -q "HTTP listener failed" "$LOGDIR/server.log" && return 1
    grep -q "dedicated server v.* ready" "$LOGDIR/server.log" && return 0
    kill -0 "$1" 2>/dev/null || return 1
    sleep 1
    waited=$((waited + 1))
  done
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
      echo "FAIL: no verdict after ${timeout_s}s"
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
  return $status
}
