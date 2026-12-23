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

# Print a free port: $PORT if set (fails if it is taken), else the first
# free port from $1 (default 12091) upward. $2 = udp checks UDP instead of
# TCP (harness_port_busy).
harness_port() {
  local start="${1:-12091}"
  local proto="${2:-tcp}"
  if [ -n "${PORT:-}" ]; then
    if harness_port_busy "$PORT" "$proto"; then
      echo "FAIL: PORT=$PORT is already in use" >&2
      return 1
    fi
    echo "$PORT"
    return 0
  fi
  local p="$start"
  while harness_port_busy "$p" "$proto"; do
    p=$((p + 1))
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

# Start the dedicated server on $1 with extra flags $2..., logging to $LOGDIR,
# and wait for it to listen. Sets SERVER_PID.
harness_start_server() {
  local port="$1"
  shift
  "$GODOT" --headless --path . scenes/server/ServerMain.tscn -- --port="$port" --no-stats "$@" > "$LOGDIR/server.log" 2>&1 &
  SERVER_PID=$!
  harness_track "$SERVER_PID"
  sleep 5
  if ! grep -q "Listening on port" "$LOGDIR/server.log"; then
    echo "FAIL: server did not start"
    cat "$LOGDIR/server.log"
    return 1
  fi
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
