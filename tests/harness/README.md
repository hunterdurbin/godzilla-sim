# tests/harness/ — multiplayer integration harness

Spins up the dedicated server (`scenes/server/ServerMain.tscn`) plus paired
headless clients that play full bot-driven matches against each other, then
greps every log for desyncs and script errors.

## Runners

```bash
# N sequential games (server + creator + joiner per game):
./tests/harness/run_harness.sh 3 <godot>

# N concurrent games against one server (room-code isolation):
./tests/harness/run_concurrency.sh 5 <godot>

# HEADFUL: two real GameBoard clients driven through the UI, N rematches
# (or the claim-win drill):
./tests/harness/run_pilot.sh 1 <godot>
./tests/harness/run_pilot.sh 0 <godot> claimwin
```

Each runner takes `$PORT` if set, else the first free port from 12091, and
kills only the processes it started (`lib.sh`) — a dev server you run from
the editor is left alone. Logs land in a `mktemp -d` dir printed in the
summary line (`/tmp/godzilla_harness.XXXXXX`: `server.log`, `g<i>_a.log`,
`g<i>_b.log`; the pilot's dir also holds `shots_creator/`, `shots_joiner/`).

**Pass contract:** the runner greps all logs for `DESYNC` and
`SCRIPT ERROR` and prints
`=== Summary: N games, files-with-desyncs=0, files-with-script-errors=0 ===`
followed by `HARNESS PASS`. Any non-zero count = failure; read the named
log dir. (The trailing `Terminated: 15` line is the runner killing the
server — normal.)

## Pieces

| File | Role |
|---|---|
| `HeadlessTestClient.tscn` / `headless_test_client.gd` | Headless client; flags: `--port=N --create\|--join [--play] [--seed=N] [--codefile=F] [--rematch[=N]]` (`--rematch=N` plays N rematches — N+1 full games; both clients must pass it) |
| `OnlinePilot.tscn` / `online_pilot_boot.gd` + `online_pilot.gd` | HEADFUL smoke pilot: real client + real GameBoard driven through the actual UI (buttons/overlay cards/slots), screenshots every modal kind, plays full games + rematches (one with a deck change), leave-dialog and claim-win drills. Flags: `--create\|--join --port=N [--seed=N] [--rematches=N] [--codefile=F] [--drill=claimwin] [--shots=DIR]` (or `SMOKE_SHOT_DIR`). Verdict line: `[Pilot creator] PASS (...)` / `[Pilot joiner] FAIL ...`. Run it with `run_pilot.sh` (ends `PILOT PASS` / `PILOT FAIL`) |
| `stub_client_board.gd` | Headless stand-in for GameBoard — its inner `Port` is the harness's `ClientBoard` adapter (prompts and lifecycle events become signals for the driver). **Port changes must be mirrored here** (with `scenes/board/` and `scripts/server/headless_board.gd`). |
| `RealClientSmoke.tscn` / `real_client_smoke.gd` | Smoke test driving the real client scene flow |
| `BranchRpcSpike.tscn` / `branch_rpc_spike.gd` + `spike_sync.gd` | RPC branching spike (historical repro scene) |

Unit tests can't catch RPC/board-contract breakage (they don't run the
session layer against all three boards) — this harness is the gate for that.
