# tests/harness/ — multiplayer integration harness

Spins up the dedicated server (`scenes/server/ServerMain.tscn`) plus paired
headless clients that play full bot-driven matches against each other, then
greps every log for desyncs and script errors. One leg has no server: a real
GameBoard hosts a listen-server match (`run_listen.sh`).

## Runners

```bash
# N sequential games (server + creator + joiner per game):
./tests/harness/run_harness.sh 3 <godot>

# The same with every joiner --malicious: with its actions it sends a set of
# extra messages to the server and, through its relay, host -> client RPCs
# (MultiplayerSync's and NetworkManager's) to the creator, which must refuse
# them (each creator's refusal lines are printed; a missing one fails). Ahead
# of its answer to a prompt it sends an action and malformed answers of that
# kind: the prompt must stay open for the real one. The extras are paced
# (§ Extra messages and the message limit):
MALICIOUS=1 ./tests/harness/run_harness.sh 1 <godot>

# The same with dropped links: each client's connection closes just after two
# of its actions, and it reconnects 2 s later. Each side must have come back at
# least once to log entries it had missed:
DROP_MID=2 ./tests/harness/run_harness.sh 3 <godot>

# N concurrent games against one server (room-code isolation):
./tests/harness/run_concurrency.sh 5 <godot>

# HEADFUL: two real GameBoard clients driven through the UI, N rematches
# (or the claim-win drill, the claim-win-then-return drill, or the
# not-drawing drill):
./tests/harness/run_pilot.sh 1 <godot>
./tests/harness/run_pilot.sh 0 <godot> claimwin
./tests/harness/run_pilot.sh 0 <godot> claimwin-return
./tests/harness/run_pilot.sh 1 <godot> nodraw

# HEADFUL listen server, no dedicated server: a real GameBoard HOSTS
# (Mode.HOST) and a real client GameBoard joins it, R rematches (default 2):
./tests/harness/run_listen.sh 2 <godot>

# Two languages, either headful runner (creator / host first): each pilot
# FAILs when a prompt it was shown is not in its own language, and logs every
# prompt text it read ("prompt reads", "prompt NOT IN ja"):
PILOT_LANGS=en,ja ./tests/harness/run_listen.sh 0 <godot>
PILOT_LANGS=ja,en ./tests/harness/run_pilot.sh 0 <godot>

# One match in which the client's process dies (LEAVER=host: the host's):
./tests/harness/run_listen.sh 0 <godot> drop
# A client whose board loads late, or a match over a relay
# (§ A client that loads slowly, and the relay):
FREEZE_CLIENT_S=4 FIRST_CHOOSER=host ./tests/harness/run_listen.sh 2 <godot>
RELAY_DIR=<relay-server checkout> ./tests/harness/run_listen.sh 2 <godot>
```

Each runner takes `$PORT` if set, else the first free port from 12091, and
kills only the processes it started (`lib.sh`) — a dev server you run from
the editor is left alone. For the dedicated server a port is free only if
PORT+1 is too (the server serves HTTP there), and the search steps by 2;
`run_listen.sh`'s port is a UDP one (ENet, no HTTP port), checked alone.

**Concurrent runs are safe** (hunterdurbin/godzilla-sim-issue-tracker#288):
every runner hands its clients a room-code file in its own log dir
(`--codefile`), and the dedicated-server runners (`run_harness.sh`,
`run_concurrency.sh`, `run_pilot.sh`) without `$PORT` retry the next free
port when their server cannot bind — two runs started together can both
pick 12091 before either listens (`harness_start_server`; it waits for the
server's `[Server] READY` line, and the loser's first log is kept as
`server_try1.log`). So leave `$PORT` unset when running several at once.
An explicit `$PORT` is never moved, so it fails if PORT or PORT+1 is
taken. `run_listen.sh` has no retry: start two unpinned listen runs a few
seconds apart, or pin them.

Logs land in a `mktemp -d` dir printed in the summary line
(`/tmp/godzilla_harness.XXXXXX`: `server.log`, `g<i>_a.log`, `g<i>_b.log`;
the pilot's dir also holds `shots_creator/`, `shots_joiner/`).
`run_listen.sh`'s dir (`/tmp/godzilla_listen.XXXXXX`, or `$LOGDIR`) holds
`host.log`, `client.log`, `shots_host/`, `shots_client/`.
In an agent worktree (or any Claude Code shell: `CLAUDECODE`) every runner
first gives the tree its own user://
(`tests/agent_user_dir.sh`, hunterdurbin/godzilla-sim-issue-tracker#306):
the server and every client of that run share it, never the real game's
folder. It prints `agent user dir: <path>`; `tests/README.md` § User data.

**Which to run.** After touching the session/server/board RPC surface
(`scripts/session/`, `scripts/server/`, the ports and their adapters):
`run_harness.sh 3` and `run_pilot.sh 1`; when the change reaches the
listen-server host — GameBoard's host branch (`_ready`,
`execute_rematch`), `GameBoardHostPort`, `GameBoardLocalSeats`, or MatchHost
(hunterdurbin/godzilla-sim-issue-tracker#275), which runs its start and
routes its seats' events — also `run_listen.sh 2`.
Nothing else drives that path: the dedicated-server runners never run a
GameBoard as host. No runner here is in CI (`.github/workflows/`); the
headful ones (`run_pilot.sh`, `run_listen.sh`) open game windows, so they
are local-only.

**Pass contract:** the runner greps all logs for `DESYNC` and
`SCRIPT ERROR` and prints
`=== Summary: N games, files-with-desyncs=0, files-with-script-errors=0 ===`
followed by `HARNESS PASS`. Any non-zero count = failure; read the named
log dir. (The trailing `Terminated: 15` line is the runner killing the
server — normal.) `run_pilot.sh` ends `PILOT PASS`, `run_listen.sh`
`LISTEN PASS` (contracts in each script's header).

**The match log.** Both sides of a game must end with the same game log of the
last match (hunterdurbin/godzilla-sim-issue-tracker#448). Each writes the
entries the host sends, one JSON line each and without its own screen's lines
(`match_log_file.gd`), and the runner prints `match log: the same N entries on
both sides` or the first differences, which fail the run. `run_concurrency.sh`
and the drills that leave one side alone (`claimwin`, `drop`, `load-drop`) don't
compare. A pilot also FAILs when a player-hosted match's log holds the other
screen's connection lines.

### Extra messages and the message limit

The server closes a connection that sends more than 300 frames in a second
(`KICK_FRAMES_PER_S`, `scripts/server/connection_manager.gd`; close code
4008). A `--malicious` joiner sends about 20 frames with an action and up to 9
with a prompt, and a headless match runs many of both in one second, so it
paces itself (hunterdurbin/godzilla-sim-issue-tracker#400): a set of extras
goes out only while the client has sent at most `EXTRAS_MAX_FRAMES_PER_S`
(100) frames in the last second, its own play included. The first set for
actions and for each prompt kind that comes up always goes out, so every run
sends every kind at least once. Normal play is never held back. The runner
prints what was sent: `Extras sent (sets/chances): action 14/36,
confirmation 40/107, ... | peak N frames/s`.

A headless client whose connection closes when it did not close it itself
fails at once: `FAIL: connection closed, not by this client: code 4008 'Rate
limit' ...`. `run_harness.sh` then stops the other client and prints the
server's own `closing` line. The limit itself is covered by
`tests/unit/server/test_connection_frame_limit.gd`.

### Headful windows that stop drawing (`nodraw`)

Godot stops drawing a window macOS isn't showing — display off (the Mac
idled), or the window hidden (minimised, screen locked) — and a pilot screenshot
waits for a drawn frame (`RenderingServer.frame_post_draw`). Unbounded, that
wait parked the pilot's ladder for as long as the display was off, and the
*other* pilot's stall watchdog failed the run
(hunterdurbin/godzilla-sim-issue-tracker#296). So:

- `_shot` races the draw against a `SHOT_DRAW_TIMEOUT_S` (10 s) timer; on
  a timeout it logs `shot skipped: window not drawing (<kind>, 10s)` and
  plays on. A run can PASS with skipped shots: the screenshot dir is then
  short of those kinds. (2 s was too tight: with the display on, frames
  right after heavy ones — end panel, rematch — missed it.)
- `_tick` checks a parked ladder whatever `_busy` says: an await held past
  `STALL_TIMEOUT_S` (90 s) fails that pilot itself with
  `FAIL: blocked in <step> Ns`, timed from that step's own start. The step
  is `shot <kind>` while a screenshot waits, else the ladder step being
  awaited (`handle_end_game`, `take_action`, `drive_card_select`, ...;
  `ladder` between them).
- `run_pilot.sh`, `run_listen.sh` and `.claude/skills/verify/leak_check.sh`
  hold `caffeinate -dimsu -w <runner pid>` on macOS (`lib.sh`'s
  `harness_keep_awake`, which says why; no-op where `caffeinate` is
  missing). caffeinate is tracked
  like the Godot processes: the EXIT trap kills it, and `-w` ends it if
  the runner is SIGKILLed before the trap can run.

The drill, `run_pilot.sh 1 <godot> nodraw`, passes `--drill=nodraw`. It
simulates a window that stops drawing; it does not hide a real window:
each pilot's first screenshot on the board has its `frame_post_draw`
withheld (never connected), so only the timer can end the wait. Both must
still print `[Pilot <role>] PASS`, the runner prints each side's
`shot skipped: window not drawing` line (a side without one fails), and it
ends `PILOT PASS`.

### A closed lid (`LID CLOSED:`)

With the lid closed a Mac sleeps and its audio mixer stops: runs time out,
and `run_listen.sh` and `leak_check.sh` report sounds still playing as leaked
at exit (hunterdurbin/godzilla-sim-issue-tracker#423). So when the lid was
closed at the start of a run or during it, a runner prints one `LID CLOSED:`
line beside a leak or timeout verdict (`tests/lib/lid.sh`). The verdict stays
a failure. A leak of nothing but sound streams and playbacks then reads "run
it again with the lid open"; any other leaked object still reads as a leak.
The unit, UI and lesson runners, these runners, the verify skill's
`smoke.sh`, `scenario.sh` and `leak_check.sh`, and `tests/import.sh` say it;
the sim runners do not. The state is `ioreg`'s and the times are
`pmset -g log`'s; on Linux, on a Mac without a lid, or when either tool is
missing or fails, nothing is printed. A lid closed and opened again while the
Mac stayed awake (an external display) is not seen. Self-test:
`tests/test_lid_hint.sh` (stubbed tools: no run needs the lid closed).

The leak counts keep the real audio driver rather than
`--audio-driver Dummy`: the headless UI leak checks already run on Dummy, so
`run_listen.sh` and `leak_check.sh` are the only ones that test the sound
playbacks against the mixer players run.

### The drills that drop a side mid-match

`claimwin`, `claimwin-return`, `drop` and `rejoin` drop a side after its
first action (`DRILL_DROP_ACTIONS`,
hunterdurbin/godzilla-sim-issue-tracker#405). The server's shuffles and coin
flip are not seeded, so `SEED` cannot keep a match from ending before a later
drop; no match ends before the joiner's first action, which comes by turn 2.
Should one, the pilots FAIL at once with
`drill: the match ended before the mid-match drop` (a `drop` drill's side left
FAILs on its end panel's words), and `rejoin` starts no second client.
`claimwin`'s creator also FAILs on an end panel its claim did not bring.

### A claimed win, then the loser returns (`claimwin-return`)

`run_pilot.sh 0 <godot> claimwin-return` passes `--drill=claimwin-return`
and runs the server with an 8 s grace
(hunterdurbin/godzilla-sim-issue-tracker#297). After its first action the
joiner closes its socket to the server, as a lost connection does, with the board's
reconnect loop held off; the creator's grace runs out and it presses Claim
Win. Once its end panel shows, the creator writes `<codefile>.claimed`; on
that file the joiner runs the board's own reconnect loop (token re-seat,
then resync), and its resync after game over must re-send it the result
(`MultiplayerSync.resync_client`). The joiner logs
`drill: end panel after reconnect reads '...'` and fails unless the panel
names the creator and the disconnect reason; the creator waits for the
joiner's return (`PEER_PRESENT`), stays 5 s, and leaves. Both must print
`[Pilot <role>] PASS`; the runner prints the joiner's end-panel line (none
fails) and ends `PILOT PASS`. Rematch after a claimed win on the dedicated
server is TODO(M2), so neither side offers it. The relay host has no
harness leg for this drill; check it by hand.

The drill reaches past the board's API in two places, both harness-only
exceptions with no public seam on purpose: the drop is
`NetworkManager.server_peer._ws.close()` (a lost connection, which no
public call fakes), and the return calls ReconnectController's private
`_attempt_server_reconnect()` (the reconnect loop the drop would have
started on its own, held off until the claim is in).

### The listen-server leg (`run_listen.sh`)

Two OnlinePilots with `--listen`. The host drives the real LanLobby (Host
on `$PORT`, sends its deck, presses Start once the lobby offers it); the
client joins `127.0.0.1:$PORT` and sends its deck — so a deck goes through
the lobby's own deck RPC, and `start_lan_game` changes both into
GameBoard. Then both play through the UI, as in the dedicated-server pilot.
What it exercises on the host: the engine in GameBoard, MatchHost's coin
flip and both first-player branches (the RPC to the client chooser, or the
local choice through `GameBoardLocalSeats` plus `first_player_waiting`). The flip is an unseeded
`randi() % 2`, so the host pilot seeds the global RNG just before each
match's (before pressing Start, and before its rematch press): from
`($SEED + match) * 1000` it tries seeds, replaying MatchFactory's two
main-deck shuffles and the flip, until the client wins match 1, the host
match 2, the client match 3 — the runner checks one choice per match and,
with 2+ games, that both sides chose. Then the action-context and
confirmation sends (both pilots turn auto-draw off, so the client answers
draw confirmations), game end, the
replay send (at the first match end the client's rematch deck pick must
show the deck it sent from the lobby, which LanLobby records for its own
seat, else the client FAILs; hunterdurbin/godzilla-sim-issue-tracker#356),
and `execute_rematch` twice: rematch 1 the host asks first and
the client then asks with a changed deck (the host starts it from
`rpc_rematch_with_deck`), rematch 2 the client asks first and the host
then asks with a changed deck (the host starts it from its own press). The
changer logs `rematch deck: seat S match M '<deck>' cards=<token>` (the
token hashes the decklist's monster and main card ids) and the host, once
per match, `match M seat S starts with '<deck>' cards=<token>` from each
seat's PlayerState; the runner requires the host line for every change, so
a rematch that kept the old deck fails. The client leaves after the last
game; the host takes the decline or the disconnect and leaves.

It cannot force a play-cancel: the client sees one only when the engine
cancels its play (a declined optional cost, a blocked Invade 1), which
random play reaches only sometimes — the PASS lines report
`play_cancels=` (the host's sends, the client's receives) but the runner
doesn't require it. That route is covered by MatchHost's unit test
instead: `tests/unit/session/test_match_host.gd`
(`test_a_cancelled_play_is_restored_on_the_acting_seats_screen`, the
seat routing of `play_cancelled` — the RPC to a remote seat, the board
for a local one). `TableView.rematch()` is NEGOTIATED for any table with
a remote seat, so the IMMEDIATE path (solo, bot) is not this leg's; the
lobby's version-mismatch and disconnect paths aren't driven either.

Pass contract: both pilots print `[Pilot <role>] PASS (matches=R+1 ...)`
within `$TIMEOUT_S` (900), each logs R `rematch executing` lines, the
first-player choices add up to R+1 with both sides choosing (2+ games),
every changed rematch deck is what its seat starts the next match with on
the host, the client saved every match's replay after the last rematch and
the side that left first (the client, or the host with `LEAVER=host`) did not
leave because nothing came for 2 s (hunterdurbin/godzilla-sim-issue-tracker#378), the host leaks at most `$LEAK_MAX` instances besides suspended
coroutines at exit, no log has `DESYNC` (the client's
state-hash check against every host broadcast) or `SCRIPT ERROR`, and the
runner ends `LISTEN PASS`; anything else is `LISTEN FAIL`. Like every
runner it polls the logs for the verdict (`lib.sh`'s
`harness_wait_verdicts`, shared with `run_pilot.sh`) and `kill -9`s only
its own PIDs.

**A side drops out (`drop`).** `run_listen.sh 0 <godot> drop`
(hunterdurbin/godzilla-sim-issue-tracker#396) plays one match and kills the
client's process after its first action (`LEAVER=host`: the host's), so
nothing is said and the other side hears it from ENet's timeout. The side
left must show the disconnect's end panel ("Opponent disconnected.") with no
Rematch. A host left alone must have saved exactly one replay, itself the
winner by the disconnect; its pilot then steps that replay in the real
ReplayViewer to the last snapshot, whose title must name the winner. A
client left alone saves none: the host had the record. The runner prints the
panel, the steps and the count of replays saved, keeps the leak and log
checks, and ends `LISTEN PASS` / `LISTEN FAIL`.

#### A client that loads slowly, and the relay

The host begins the match once the client's board is ready
(hunterdurbin/godzilla-sim-issue-tracker#397; `scripts/session/README.md`
§ The host's match flow). These variables and drills (the third argument) of
`run_listen.sh` cover it; run the frozen client with either side choosing first after changing the start of
a LAN or relay match:

| Variable or drill | Effect |
|---|---|
| `FREEZE_CLIENT_S=4` | The client's main thread stops for 4 s right after it sent its deck, as a slow load does; the host's start waits unread and the host's board is up long before the client's. A host that did not wait stalls for 90 s and FAILs. |
| `FIRST_CHOOSER=host` | The host wins match 1's coin flip (default: the client), then they alternate. |
| `RELAY_DIR=<dir>` | A private room through OnlineLobby and a WebSocket relay instead of LAN. The relay server is its own repo; `<dir>` is a checkout with its `node_modules`, and `node <dir>/server.js` runs on `$PORT` for the run (`relay.log`). The host's match report stays in its log. |
| `PUBLIC_ROOM=1` | With `RELAY_DIR`: a public room through PublicLobby; the client joins it from the room list, and the lobbies start the match themselves. Implies `RETURN_BY=menu`. |
| `RETURN_BY=menu` | In a `*rejoin` drill the new client process presses the main menu's Reconnect instead of joining by the room code (hunterdurbin/godzilla-sim-issue-tracker#419). The client keeps its settings, and with them the reconnect session, in `$LOGDIR/client_settings.cfg`, apart from the host's. `load-rejoin`'s client then dies once it has read the start, while its board loads. FAILs when the menu offers no Reconnect, or would still offer it at the end panel. |
| drill `load-drop` | `FREEZE_CLIENT_S=4 ... run_listen.sh 0 <godot> load-drop`: the client's process dies in place of loading its board. The host must reach the end panel with no first player chosen: by itself on LAN (once ENet gives the client up; the panel is the disconnect's own, with no Rematch, and no replay is saved), by Claim Win over a relay. One game. |
| drill `load-return` | With `FREEZE_CLIENT_S` and `RELAY_DIR`: the client's link drops while its board loads; the board reconnects and the games are played. |
| drill `load-rejoin` | With `FREEZE_CLIENT_S` and `RELAY_DIR`: the client's process dies in place of loading its board, a new client process joins by the room code, and the games are played. |
| drill `link-return` | With `RELAY_DIR`: twice, just after an action, the client's process stands still for 3 s and its link closes with the host's messages unread; the board reconnects and the games are played (hunterdurbin/godzilla-sim-issue-tracker#448). |
| drill `rejoin` | With `RELAY_DIR`: as `load-rejoin`, with the process dying after its first action, mid-match. |
| drill `choice-rejoin` | With `RELAY_DIR`: the same with the process dying while the first player is chosen (hunterdurbin/godzilla-sim-issue-tracker#420). The new process must be asked again; with `FIRST_CHOOSER=host` the host chooses once it is back. |

**Leak baseline (`LEAK_MAX`).** The host runs with `--verbose`, so Godot
lists each instance leaked at exit (`Leaked instance: ...`); the runner
waits up to 30 s for the host to exit and prints, on the host's line,
`leaked=N (LEAK_MAX=M) coroutines=K`. `N` counts the leaked instances that
are not `GDScriptFunctionState` — an engine object or node, a match not torn
down — and fails above `$LEAK_MAX`, default 0 (today's count in every run).
`K` counts the suspended coroutines (`GDScriptFunctionState`), reported but
not gated: a 3-game run leaves 1 to 16 of them, varying run to run. Raise
the knob only to land a known leak; a host that hasn't exited in 30 s
fails too (a closed lid: § A closed lid). The counting is `lib.sh`'s `harness_count_leaks`, which the
verify skill's `leak_check.sh` shares (rematches on one board, no network:
`.claude/skills/verify/SKILL.md` § Leak check).

## Pieces

| File | Role |
|---|---|
| `HeadlessTestClient.tscn` / `headless_test_client.gd` | Headless client; flags: `--port=N --create\|--join [--play] [--seed=N] [--codefile=F] [--rematch[=N]] [--drop-mid=N] [--match-log=F]` (`--rematch=N` plays N rematches — N+1 full games; both clients must pass it) |
| `OnlinePilot.tscn` / `online_pilot_boot.gd` + `online_pilot.gd` | HEADFUL smoke pilot: real client + real GameBoard driven through the actual UI (buttons/overlay cards/slots), screenshots every modal kind, plays full games + rematches (one with a deck change), leave-dialog, claim-win, claim-win-return, drop-out and not-drawing drills. Flags: `--create\|--join --port=N [--seed=N] [--rematches=N] [--codefile=F] [--drill=claimwin\|claimwin-return\|drop\|nodraw] [--shots=DIR] [--listen] [--creator-leaves] [--freeze=S] [--first-chooser=host] [--relay-port=N] [--public-room] [--settings=FILE] [--reconnect]`, and with `--listen` also `--drill=load-drop\|load-rejoin\|load-return\|link-return\|rejoin\|choice-rejoin` (`run_listen.sh`) (or `SMOKE_SHOT_DIR`); `--listen` = no server, the creator hosts through LanLobby and the joiner joins it. Verdict line: `[Pilot creator] PASS (...)` / `[Pilot joiner] FAIL ...`. Run it with `run_pilot.sh` (ends `PILOT PASS` / `PILOT FAIL`) or `run_listen.sh` (ends `LISTEN PASS` / `LISTEN FAIL`) |
| `stub_client_board.gd` | Headless stand-in for GameBoard — its inner `Port` is the harness's `ClientBoard` adapter (prompts and lifecycle events become signals for the driver). **Port changes must be mirrored here** (with `scenes/board/` and `scripts/server/headless_board.gd`). |
| `RealClientSmoke.tscn` / `real_client_smoke.gd` | Smoke test driving the real client scene flow |
| `BranchRpcSpike.tscn` / `branch_rpc_spike.gd` + `spike_sync.gd` | RPC branching spike (historical repro scene) |

Unit tests can't catch RPC/board-contract breakage (they don't run the
session layer against all three boards) — this harness is the gate for that.
