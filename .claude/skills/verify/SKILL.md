---
name: verify
description: Drive the real game (GameBoard) headfully and capture screenshots to verify presentation changes end-to-end. Use when a change touches scenes/board/, overlays, or other UI and you need runtime evidence, not just tests; for a one-command smoke run (smoke.sh) after an engine/logic change; to check a specific card/effect on the real board (scenario.sh); or to check rematches leak nothing (leak_check.sh).
---

# Verifying UI changes by driving the real game

Godot binary: use `godot` if it's on PATH; otherwise discover the local
install (e.g. `which godot`, shell aliases, or the platform's app location
such as `<Godot.app>/Contents/MacOS/Godot` on macOS).

## User data: your worktree's own user://

**Work from a worktree, never the main checkout.** `smoke.sh`, `scenario.sh`
(so `animation_smoke.sh`), `leak_check.sh` and the harness runners first write an untracked
`override.cfg` that gives the tree its own user:// and print
`agent user dir: <path>` (`tests/agent_user_dir.sh`,
hunterdurbin/godzilla-sim-issue-tracker#306): saves, replays, game logs,
`settings.cfg` and `deck_select.cfg` land there, never in the user's real
game data, whose 50-newest pruning would delete their real saves and
replays. It applies in a linked worktree or whenever `CLAUDECODE` is set
(any Claude Code shell); `AGENT_USER_DIR=0` turns it off. The dir is
`~/Library/Application Support/godzilla-sim-agent-<dir>-<hash>/`, seeded
with copies of the real card art, custom assets and decklists; settings
start at the defaults. Before a Godot you start yourself (a temporary
driver scene, a `tests/ui/` scene) run `tests/agent_user_dir.sh`: it does
the same and prints the dir. Never export from a worktree. Details:
`tests/README.md` § User data.

## Smoke run: engine/logic changes

When the change is engine or logic only and you just need proof the real
board still runs, run `.claude/skills/verify/smoke.sh <godot> [turns]
[shots_dir]`: a solo game that ends the main phase for N turns (default 4)
with effect overlays auto-closed. Done = `SMOKE PASS` (exit 0); `SMOKE FAIL`
means a SCRIPT/Parse error, a stalled turn (`smoke_stall.png`), or a timeout.
Look at `smoke_end.png` before reporting. For specific behaviour on the
board, write a scenario (next section).

## Scenarios: specific behaviour on the real board

`.claude/skills/verify/scenario.sh <godot> <scenario.gd> [shots_dir]` starts
a real solo game and calls the scenario's `run(v)`. A scenario is a
`extends RefCounted` script compiled at runtime, so a throwaway in the
scratchpad works; copy `scenarios/effect_strategy_and_reveal.gd` to start,
and commit one under `scenarios/` when it is worth re-running. The
`scenarios/build_lesson_NN_snapshot.gd` ones are tutorial board specs for
`lesson_board_builder.gd` (docs/tutorial/README.md § Building a lesson file).
Done = `SCENARIO PASS`; read the `[Scenario]` lines and look at the shots.
`SCENARIO_MOBILE=1` runs it on the mobile layout (set in memory only);
`SCENARIO_BOT=1` makes seat 1 the bot (a Solo v Bot game, in memory).
`SCENARIO_SEED=<n>` seeds the deals (same hands every run: before/after
pixel comparisons), `SCENARIO_RES=<w>x<h>` sets the window size (the
viewport stays 1280x720 — canvas_items stretch, keep aspect — so a 1280x800
capture is the letterboxed 1280x720 content and 1920x1080 is 1.5x), and
`SCENARIO_SEATS=3|4` seats an All Together table, every seat played at this
screen (`GameBoard.session_config_override`; no menu offers the table yet).
`SCENARIO_LOCAL=<seat>` draws that seat at the bottom and
`SCENARIO_LOCALE=en|ja` runs the game in that language, over the one
settings.cfg holds (in memory only); a run that is not in it, before or after
the scenario, prints `[Scenario] FAIL asked for locale ...` and fails.
`scenarios/card_names_locale.gd` (`SCENARIO_LOCALE=ja`, then `en`) checks
that the pending effects, choice buttons, zone prompt and ability banner name
cards in that language (hunterdurbin/godzilla-sim-issue-tracker#320); read
its `RESULT` line.
`scenarios/search_question.gd` (`SCENARIO_LOCALE=en|ja`, `SCENARIO_MOBILE=1`)
asks before an optional deck search, by mouse and by controller: an Evolve,
one in a refused zone (no question, a "blocked" log line) and a "you may
search your deck"
(hunterdurbin/godzilla-sim-issue-tracker#418); read its `RESULT` line.
`scenarios/hand_pick_only_skip.gd` (`SCENARIO_LOCALE=en|ja`,
`SCENARIO_MOBILE=1`) opens an optional hand pick no card fits and clicks its
Skip (hunterdurbin/godzilla-sim-issue-tracker#441); read its `RESULT` line.
`scenarios/at_choose_opponent.gd` (`SCENARIO_SEATS=4`) drives the All
Together choose-opponent prompt: a PICK_ANY pick across three opponents by
mouse and by controller, a SINGLE pick and a counter tie.
`scenarios/at_counter_hud.gd` (`SCENARIO_SEATS=3|4`) shoots the All Together
turn tracker and counter-point standings, a counter tie, the counter phase
with the other opponents greyed out (no abilities) and a counter-point
victory's end panel.
`scenarios/at_chrome_overlaps.gd` (`SCENARIO_SEATS=4`, and without it for
the Head-to-head placement) shoots a prompt's effect-source preview and the
end screen's rematch deck pick: neither may overlap the standings or an
opponent's board (hunterdurbin/godzilla-sim-issue-tracker#327, #332); read
its `RESULT` line.
`scenarios/bot_quiet_board.gd` (`SCENARIO_BOT=1`, and with
`SCENARIO_SEATS=4` for a table of bots) checks that no bot answer starts
while the flight queue is busy (hunterdurbin/godzilla-sim-issue-tracker#256);
read its `RESULT` line.
`scenarios/catch_up_actions.gd` (with `SCENARIO_BOT=1` for its bot part)
checks that the flight queue catches up instead of holding a person's
actions (hunterdurbin/godzilla-sim-issue-tracker#338): Gain Rage three times
0.1 s apart, each taken at once, the rage cards launching in order; then a
battle card played the moment seat 0's turn comes with the bot's flights
still queued; read its `RESULT` line.
`scenarios/auto_steps_wait.gd` (hotseat, `SCENARIO_BOT=1` and
`SCENARIO_SEATS=4`) ends turns with every step automatic and nobody acting,
at Normal, Fast and Off: no step's flights may wait behind another's
(hunterdurbin/godzilla-sim-issue-tracker#432); its lines time each turn end;
read its `RESULT` line.
`scenarios/at_first_player.gd` (`SCENARIO_SEATS=3`, with or without
`SCENARIO_BOT=1`) checks that the drawn first player starts, with no chooser.
`scenarios/at_standins_follow_layout.gd` (`SCENARIO_SEATS=4`) queues an
opponent's flights behind blocking ones and lays the row out for two other
turns: every waiting stand-in must stay in its place (`RESULT ... outside=0
loose=0`; hunterdurbin/godzilla-sim-issue-tracker#335).
`scenarios/at_bot_flights/run.sh <godot> <out_dir> [minutes] [--mode=spectate|h2h]
[--seats=3|4] [--seed=<n>]` is its long form: an all-bot game (seat 0 a bot
too) at Normal speed, checking the waiting stand-ins every half second and
hearing the Quiet board safety net (`FlightQueue.loose_card_freed`), then a
drain; `BOT_RES=<w>x<h>` sets the window. Done = `AT BOT FLIGHTS PASS`.
`scenarios/viewers.gd` (desktop and `SCENARIO_MOBILE=1`) clicks through the
board's looking (LookController): the discard pile, the monster deck, a
zone's stack, the monster's zone with its monster stack, a strategy card
with the stacks under it (EBP05-058), a right-click zoom, and a deck search
parked on the minimize chip while a viewer opens, and the hover preview;
read its `RESULT` line.
`scenarios/replay_looking.gd` does the same in the replay viewer, in a
Head-to-head and an All Together replay: the hover preview over the log,
left clicks that list a place (main deck included), right clicks that zoom
its top card, a zoom over a list and Esc closing them in turn; read its
`RESULT` line.
`scenarios/replay_totals.gd` (desktop, `SCENARIO_MOBILE=1` and
`SCENARIO_SEATS=4`) stages totals that are not the printed ones and
compares the replay viewer's CP and threat labels with the live board's at
each step (Head-to-head: through a counter phase EBP02-029 doubles a card in,
and after the turn change) (hunterdurbin/godzilla-sim-issue-tracker#359); read its
`RESULT` line.
`scenarios/board_layers.gd` (desktop, `SCENARIO_MOBILE=1`, and
`SCENARIO_SEATS=4 SCENARIO_LOCAL=0`) checks the draw layers (BoardZ,
hunterdurbin/godzilla-sim-issue-tracker#255): a Showcase over the
follow-up destroy's stand-ins queued with it, a deck search and a card zoom
over the flights still playing; read its `RESULT` lines. It assumes seat 0
is drawn at the bottom (its destroyed zones 6-8 sit mid-board there, and its
unawaited `search_deck(0, …)` opens on the viewer's board): keep that if you
change the seat setup.
`scenarios/total_breakdown_badges.gd` hovers both seats' CP and threat
labels in both Total breakdown orders, then walks the pad cursor onto them:
the badges' order, running totals (none on the first), the struck badge,
the bonus, the rage band, the pill, the scrim, badges hidden and restored,
an in-place update and the mirrored board's on-screen bottom-right corner
(hunterdurbin/godzilla-sim-issue-tracker#238), and that opening, leaving and
moving between totals each take one drawn frame (`TIMING` lines,
hunterdurbin/godzilla-sim-issue-tracker#401); read its `RESULT` line (the
wrapper's `SCENARIO PASS` does not look at it). Run it with
`HEADFUL_FOCUS=1` when the shots all come out the same: a window that is
covered stops drawing on macOS.
`scenarios/board_draw_cost.gd` (desktop, `SCENARIO_MOBILE=1` and
`SCENARIO_SEATS=4`, with `SCENARIO_SEED` and `SCENARIO_RES` fixed) times
drawing a full board and counts its draw calls and clipped items, with the
board hidden, shown and shown without its deck piles, and shoots it still
and mid-shuffle (hunterdurbin/godzilla-sim-issue-tracker#481): run it before
and after a drawing change with nothing else running, compare the `COST`
lines and diff the PNGs.
`scenarios/play_drag.gd` drags a hand card with real mouse events: a legal
drop, one the rules do not allow, one outside every target, and a drag while
an ask is open (PlayDrag, hunterdurbin/godzilla-sim-issue-tracker#367); run it
with `HEADFUL_FOCUS=1` and read its `RESULT` line.
`scenarios/play_drag_confirmation.gd` (`SCENARIO_BOT=1`, `HEADFUL_FOCUS=1`)
drags a card at the player's own Draw step: it must play nothing and leave
the Draw button usable; read its `RESULT` line.
`scenarios/card_previews.gd` (desktop, `SCENARIO_SEATS=4` and
`SCENARIO_MOBILE=1`) shoots the prompt's mini previews, the pending effect
joining and leaving them, and two choices with a card behind each option
(CardPreviews and ChoicePanel, hunterdurbin/godzilla-sim-issue-tracker#368);
read its `RESULT` line.
`scenarios/board_layout.gd` shoots the board on every seat's turn
(`turn_<seat>`, flights off, solid turn outline): run it before and after a
board layout change at a fixed seed and diff the PNGs.
`scenario.sh` and `smoke.sh` kill Godot themselves on DONE or timeout: run
them bare (macOS has no `timeout`) and redirect to a log before grepping.

- **Stage state with `v.ed` (BoardEditor)**: `mint_card`, `set_strategy`,
  `add_to_hand` / `add_to_deck` / `add_to_discard`, `add_to_zone`,
  `set_rage`, … They mint unique instance ids, register effects for field
  cards and emit the change signals — never assign `strategy_zones[i]` /
  push onto piles by hand in a scenario.
- **Fire the thing under test on `v.h` (EffectHandler) or the board's
  buttons**. An entry point that opens an overlay awaits it: call it without
  `await`, `await v.wait(…)`, `v.shot(…)`, then `v.close_overlays()`.
- Helpers: `v.board v.tm v.gs v.h v.ed`, `await v.wait(sec)`, `v.shot(label)`,
  `v.close_overlays()`, `v.log_tail(n)`, `v.note(msg)` (full list:
  `scenario_driver.gd` header).
- **Real actions and board/state sync**: `await v.act(action, params)`
  submits a player action; `await v.check_sync(pid, label)` compares the
  rendered hand and zones with PlayerState. `scenarios/board_state_sync.gd`
  uses both: run it after any change to PlayerState signal emission or
  board sync timing.

## Animation smoke: every card-flight kind

`.claude/skills/verify/animation_smoke.sh <godot> [out_dir]` runs the
per-ticket flight scenarios (`animation_smoke_plan.json` lists them; draws,
discards, Showcase plays, field flights, field moves, rage cards, deck
flights, plus `scenarios/animation_smoke_extras.gd` for retreat, monster
move and shuffle-in) at Normal speed, each on a fresh board, and writes one
mid-flight screenshot per animation kind (every `CardFlight.CAUSES` entry)
as `<out_dir>/<cause>.png`; each scenario's own shots stay in
`<out_dir>/<scenario>/`. Done = `ANIMATION SMOKE PASS`: every scenario passed
and every cause was emitted at least once (`causes.txt`, which
`scenario_driver.gd` writes for any scenario) and has its capture. It takes a
few minutes; run it bare and redirect to a log. Look at the captures: the
check proves they exist, not that they look right.

Adding a flight cause: add a row to `shots` in the plan (and a scenario
step if none drives it). `tests/unit/board/test_animation_smoke_plan.gd`
fails until every `CardFlight.CAUSES` entry has one, so no headful run is
needed to catch a forgotten step.

## Leak check: rematches and teardown

After a change to how a match is built, restarted or let go (GameSession,
MatchHost, TurnManager ownership, a board module holding engine objects),
run `.claude/skills/verify/leak_check.sh <godot> [--bot] [--seats N]
[--rematches N] [--turns N] [--headless-board]`
(hunterdurbin/godzilla-sim-issue-tracker#292). `leak_check_driver.gd` plays
a match for `--turns` turns (default 2), concedes it and rematches through
the board's buttons `--rematches` times (default 2), then quits with the last
match live (the abandoned-match teardown at scene exit), all under
`--verbose`. `--bot` is a Solo v Bot game, `--seats 3|4` an All Together
table, and `--headless-board` the dedicated server's HeadlessBoard (two
remote seats with no client, so each match is conceded at its first
prompt). Godot runs headful in every mode and quits through the app's
window-close path (why, and the audio-at-exit noise it avoids:
`leak_check_driver.gd`, hunterdurbin/godzilla-sim-issue-tracker#313). Every
prompt on the way is answered (`scenario_driver.gd`'s `answer_prompts_on`,
hand discards and opponent choices included). Done = `LEAK CHECK PASS
(leaked=0 coroutines=K ...)`: Godot exited and `leaked` is at most
`$LEAK_MAX` (default 0); what `leaked` and `coroutines` count:
`harness_count_leaks` in `tests/harness/lib.sh`, which `run_listen.sh`
shares. On `LEAK CHECK FAIL` read the by-class tally, the listed
`Leaked instance:` lines and `godot.log` in the printed log dir: a leaked
TurnManager graph means some owner skipped `teardown()`
(scripts/core/README.md § Contracts). A `LID CLOSED:` line under the verdict
means the Mac's lid was closed during the run: when every leaked object is a
sound, the verdict says to run it again with the lid open
(`tests/harness/README.md` § A closed lid; `smoke.sh` and `scenario.sh` print
the line after a timeout). Run it bare and redirect to a log
(a bot run takes a couple of minutes).

## Recipe: temporary driver scene (other scenes)

For scenes other than a running board (menus, deck builder) write a driver.
`GameBoard.tscn` is directly launchable: with default autoload state
(`NetworkManager.mode == Mode.SOLO`, `NetworkManager.local_player_id -1 → 0`) it starts a
real solo hotseat game immediately (P1 goes first, decks load from
DecklistManager). Wrap it in a throwaway driver scene at the project root
(**delete both files when done**):

```
# __verify_driver.tscn
[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://__verify_driver.gd" id="1"]
[node name="VerifyDriver" type="Node"]
script = ExtResource("1")
```

```gdscript
# __verify_driver.gd
extends Node
var board: Node
func _ready() -> void:
    # For mobile layout: preload("res://tests/ui/settings_override.gd")
    # .enter_memory_only(), then GameSettings.use_mobile_layout = true,
    # before instantiate (scripts/settings/README.md § Memory-only runs)
    board = load("res://scenes/board/GameBoard.tscn").instantiate()
    add_child(board)
    _run()

func _run() -> void:
    await get_tree().create_timer(1.0).timeout
    _shot("01")
    ...

func _shot(n: String) -> void:
    get_viewport().get_texture().get_image().save_png("<scratchpad>/" + n + ".png")
```

Run **headfully** (viewport capture needs rendering), after
`tests/agent_user_dir.sh` (§ User data):
`tests/headful_launch.sh godot --path . res://__verify_driver.tscn` — pass user
args after `--` (e.g. `-- --mobile-check` if the driver reads
`OS.get_cmdline_user_args()`), backgrounded (`... > "$LOG" 2>&1 &`; `$!` is
Godot's PID). Always launch headful runs through
`tests/headful_launch.sh` (what the wrappers do): a bare headful Godot steals
keyboard focus on macOS; the helper `exec`s Godot (same PID for `$!`, log
polling and `kill -9`) and re-activates the app that was frontmost once Godot's
window exists. `HEADFUL_FOCUS=1` keeps the old behaviour, `HEADFUL_SCREEN=N`
opens the window on screen N (`--screen N`).

## Driving the game

- Press real buttons via `btn.pressed.emit()` — this exercises the same
  handlers as a click (including `await btn.pressed` confirmation flows).
- Use the board's **@onready refs** (`board.btn_end_main`, `board.btn_confirm`,
  `board.system_menu.save_game_button`), NOT node paths — the mobile layout reparents
  the action panel, so `ActionPanel/Row2/EndMain` paths break there.
- Read state via `board.session.match.current_seat()`, `board.session.turn_manager.game_state`
  (turn_number/current_phase/current_sub_phase), and the game log tail:
  `board.log_view.plain_lines()` (the GameLogView, one line per shown row).
- **Card-effect overlays stall phase advance**: effects (e.g. mill reveals)
  pop a card-reveal overlay with a Close button and the engine awaits it.
  Poll for any visible enabled Button whose text contains "close"
  (text may be the raw `STR_GB_CLOSE` key) and emit `pressed`.
- Turn flow after End Main: PASS → Counter Phase (auto with default
  settings) → End Phase → next turn. Poll `session.match.current_seat()` for the flip.

## Save/load probe

`board.system_menu.save_game_button.pressed.emit()` writes to
`user://saves/<version>/recent/`: in an agent worktree the tree's own user
dir (§ User data), else the real game's
(`~/Library/Application Support/Godot/app_userdata/Unofficial Godzilla Sim/saves/`).
To reload in-process: `GameSerializer.pending_load =
GameSerializer.load_save_file(path)` then instantiate a fresh GameBoard.
From the main checkout, **delete save files your runs created** (match by timestamp).

## Other scenes

Menu scenes are directly launchable the same way — e.g. instantiate
`res://scenes/menus/Options.tscn` in the driver and emit its buttons
(`options.automation_button.pressed.emit()`). If a driver mutates
GameSettings for a test, snapshot the original values and restore + `save()`
before quitting — from the main checkout `user://settings.cfg` is the
user's real config (an agent worktree's is its own, § User data).

## Multiplayer board UI: online pilot

For a change to what a multiplayer client's GameBoard shows or sends (prompt
overlays, first-player choice, rematch, end game, reconnect), run
`./tests/harness/run_pilot.sh 1 <godot>`: the dedicated server plus two real
GameBoard clients played through their UI, with a rematch. Add `claimwin` as
the third argument (`run_pilot.sh 0 <godot> claimwin`) for the disconnect
win. Done = `PILOT PASS`; look at the shots in the printed log dir. For the
listen-server host (GameBoard as host, no dedicated server), run
`./tests/harness/run_listen.sh 2 <godot>` (done = `LISTEN PASS`). Every
harness runner picks a free port and kills only its own processes, so it is
safe beside the user's dev server.

## Gotchas

- `godot --headless -s script.gd` does NOT register autoloads — every script
  referencing GameSettings/NetworkManager/CardData fails to compile. Scene
  runs (`--path . res://X.tscn`) load autoloads normally.
- Screenshots land at viewport resolution (1280x720). Zoom into details with
  `sips -c <h> <w> --cropOffset <y> <x> f.png` + `sips --resampleWidth 300`.
- Run `./tests/import.sh <godot>` after adding scripts/scenes/csv rows
  (generates .uid files, recompiles .translation).
