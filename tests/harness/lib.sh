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

# Print a TCP port with no listener: $PORT if set (fails if it is taken),
# else the first free port from $1 (default 12091) upward.
harness_port() {
  local start="${1:-12091}"
  if [ -n "${PORT:-}" ]; then
    if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
      echo "FAIL: PORT=$PORT is already in use" >&2
      return 1
    fi
    echo "$PORT"
    return 0
  fi
  local p="$start"
  while lsof -nP -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1; do
    p=$((p + 1))
  done
  echo "$p"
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
