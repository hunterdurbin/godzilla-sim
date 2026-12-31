# tests/ — all test & dev-harness code

Three tiers, all runnable headlessly. Godot binary below = your Godot 4.6
binary (e.g. `/Users/hunterdurbin/Downloads/Godot.app/Contents/MacOS/Godot`).

| Tier | Where | What it proves | Run |
|---|---|---|---|
| **Unit** (gdUnit4) | `unit/` + `fixtures/` | Core rules, effects, bot decisions — pure-logic correctness | `./tests/run_unit_tests.sh <godot> [path] [--verbose] [--per-suite]` |
| **Harness** (integration) | `harness/` | Dedicated server + 2 headless clients stay in sync (no DESYNC / SCRIPT ERROR) | `./tests/harness/run_harness.sh 3 <godot>` |
| **Sim** (behavioral) | `sim/` | Bot-vs-bot self-play; seed-matched `[SimResult]` diffs detect behavior drift between branches | `./tests/sim/run_sim_diff.sh <godot> [base_ref] …` |
| **Tooling self-tests** | `sim/test_*.sh`, `test_import_noise.sh`, `test_lid_hint.sh` | The sim-diff, import and closed-lid tooling against a fake Godot; CI's `Tooling Self-Tests` workflow runs them on PRs touching that tooling (not a required check) | `./tests/sim/test_sim_verdicts.sh` (and the others) |

Plus `ui/` — board/UI scenes, run by `tests/ui/run_ui_tests.sh` (§ UI tests): the controller-nav tests, `PadElementKindsTest` (golden of what the pad cursor's A and Y do on each element kind, prompt by prompt), `ChoicePanelGeometryTest`, `ConfirmLabelTest` (every Confirm text in English and Japanese beside the desktop turn tracker, with the mouse and with a controller, and every action button's label clear of its controller glyph on desktop and mobile), `BoardIntentTraceTest` (golden of the BoardIntents real input produces, ADR 0009; offer probes are not recorded), `IntentPolicyBoardTest` (a fixture IntentPolicy allowing one battle card's play into Zone 2: the offers narrow to it, every other drag, click and pad press is refused and signalled, a refused answer keeps its prompt open, looking still works; hunterdurbin/godzilla-sim-issue-tracker#184), `AudioQuitFlushTest` (a `--verbose` leak check: quitting through `AppQuit.quit` while the two longest sounds play leaks no playback; hunterdurbin/godzilla-sim-issue-tracker#313), `TurnTrackerQuitTest` (a `--verbose` leak check: quitting while a phase transition's timer is pending leaks no timer; hunterdurbin/godzilla-sim-issue-tracker#317), `StoppedAudioQuitTest` (a `--verbose` leak check: quitting in the frame a sound and the music are stopped leaks no playback; hunterdurbin/godzilla-sim-issue-tracker#317), `AutoStepsTest` (a `--verbose` leak check at Normal speed: a step the player set to automatic waits for the card flights, on a host's and a client's board, and is let go when the step, the link or the match is over; hunterdurbin/godzilla-sim-issue-tracker#432), `PlayDragGateTest` (a hand card dragged at a phase step's confirmation, with the action buttons locked or after the game ended plays nothing and locks nothing; while the board awaits an action it plays; hunterdurbin/godzilla-sim-issue-tracker#367), `TotalBreakdownHoverTest` (a CP / threat total's breakdown frame by frame under real pointer motion: whole in the next frame, gone in the next frame, swapped with no frame between; hunterdurbin/godzilla-sim-issue-tracker#401), `ReconnectOverlayInputTest` (under the reconnect overlay the board takes no mouse, keyboard or pad input, for a client and a host in both layouts, while the overlay's buttons and the chat work, and what is held as the link drops ends with its release; hunterdurbin/godzilla-sim-issue-tracker#412), `KeptPromptTest` (a prompt the host sends again after a dropped link keeps its picks and the controller cursor, for every prompt kind and in both layouts; answered or another prompt, it opens afresh; hunterdurbin/godzilla-sim-issue-tracker#412), `BoardTotalsFitTest` (every board's counter power and threat total reads in full, live and in a replay, at 2 to 4 seats, on every seat's turn, in both layouts and languages; hunterdurbin/godzilla-sim-issue-tracker#422, and at 3 and 4 seats its isolated banner lies whole inside its playmat; hunterdurbin/godzilla-sim-issue-tracker#439), `LeaveWaitTest` (Main Menu waiting for the replays to reach the client, by pad, Escape and from the mobile menu; hunterdurbin/godzilla-sim-issue-tracker#378), `MobileChromeTest` (the mobile layout's FAB, trays, unread badge, chat field, tree order and late safe-area insets by touch; hunterdurbin/godzilla-sim-issue-tracker#310), `MobileEdgeMenuTest` (the mobile layout's End Main / Confirm / Cancel inside the screen and the safe area, the open "..." menu over everything else, and touch taps and scrolls in the card overlays; hunterdurbin/godzilla-sim-issue-tracker#394), `SaveDuringEffectTest` (Save Game grey, and no save written, from an effect's first question to its last, on desktop and mobile; hunterdurbin/godzilla-sim-issue-tracker#411; enabled at the pauses after a phase's work, whose saves load at them; hunterdurbin/godzilla-sim-issue-tracker#417), `HandPickOnlySkipTest` (an optional hand pick no card fits, on desktop and mobile: no hand card takes a press, and Skip answers by mouse, Escape and pad; hunterdurbin/godzilla-sim-issue-tracker#441), `DeckBuilderSearchBoxTest` (the deck builder's search box holds its whole example text in English and Japanese, at 1280x720 and on a phone-wide 1560x720, with the filter row inside its panel; hunterdurbin/godzilla-sim-issue-tracker#430), `StrategyUnderTotalsTest` (a strategy card on a small All Together board takes hover, clicks and target picks anywhere on it, under the rage and threat text too, and the threat row opens its breakdown wherever no card is; hunterdurbin/godzilla-sim-issue-tracker#438), `VolumeButtonsTest` (the board's Sound and Music buttons step once per press, by the controller's A and by the mouse, on desktop and in the mobile menu; hunterdurbin/godzilla-sim-issue-tracker#471), and `StrategyZoneChoiceTest` (the strategy-zone pick of a strategy play by mouse and pad, and no pick with one free zone; hunterdurbin/godzilla-sim-issue-tracker#189), plus the tutorial's `BoardTargetsTest`, `LessonModeBootTest`, `LessonHoldTeardownTest`, `LessonRunnerTeardownTest`, `LessonLayerTest`, `LessonSelectPadNavTest` (lesson select with the controller: course, checkmarks, Continue, Exit) and `LessonPlaythroughTest` (a shipped lesson, `LESSON_PATH`, played step by step by mouse, drag or pad; `scenes/tutorial/README.md` § Tests). The board-input refactor tickets run `run_ui_tests.sh` as their standard check; CI runs only the lesson playthroughs: `tests/ui/run_lesson_playthroughs.sh <godot> [--mode mouse|pad|mobile|all]...` plays every shipped lesson (a `lesson_course.gd` row whose file exists), one headless Godot each, polling the log for the PASS line and killing its own PID (headless Godot can wedge at exit); a non-PASS, a `SCRIPT ERROR` or no verdict in `$LESSON_TIMEOUT` (240 s) fails. The `Lesson Playthroughs` job of `tests.yml` runs the mouse mode on every PR (~1.5 min locally, +~1.5-2.5 min of CI in its own job beside Unit Tests); `nightly-sim.yml` runs pad + mobile nightly. A lesson ticket adds nothing: its file appearing in the course is enough. On a flake fix the driver's timing, don't retry. A test that builds a GameBoard sets `FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF` first (or extends `lesson_ui_driver.gd`, which does), so the test does not depend on settings.cfg's animation speed: flights hide cards and hold counts until they land, and a test that read them mid-flight would race the queue (`scripts/tools/check_ui_test_flight_mode.py`; hunterdurbin/godzilla-sim-issue-tracker#300). A synthetic physical joypad press in these tests needs its release event: GamepadInput injects a rebindable action once per press and drops repeats until the release (#224), so an unreleased A swallows every later A.

**Animation smoke** (headful, not CI): `.claude/skills/verify/animation_smoke.sh <godot> [out_dir]`
writes one screenshot per card-flight kind (`verify` skill § Animation smoke).
`unit/board/test_animation_smoke_plan.gd` fails a `CardFlight.CAUSES` entry
with no smoke step.

Run the harness after touching the session/server/board RPC surface
(which runners: `harness/README.md` § Which to run — the headful
`run_pilot.sh` and `run_listen.sh`, the listen-server host leg, run real
GameBoards). Unit and the headless harness never run the real GameBoard
`_ready`: verify board UI headfully
with the `verify` skill (`.claude/skills/verify/`). After moving files
outside the editor, run `./tests/import.sh <godot>` (wedge-safe headless
import): a stale class-name cache breaks headless runs. The unit and
sim-diff runners import on their own when it is stale.

CI (`.github/workflows/tests.yml` on every PR and push to main, plus
`release.yml` on tags) runs `tests/run_unit_tests.sh`; do not move or rename
that script. It prints a digest (failure reports, SCRIPT/Parse errors,
summary) and the full-log path; pass a suite file as `[path]` for one suite.
It kills the headless run once gdUnit reports, so it never wedges.

## UI tests

`tests/ui/run_ui_tests.sh [<godot>] [<name-filter>]...` is the one verdict
for `tests/ui/` (`<godot>` as for `run_unit_tests.sh`; filters are
case-insensitive substrings of the test name, none = all). It runs each
scene in its own headless Godot and kills its own PID once the verdict
shows (`tests/lib/wait_verdict.sh`, the wedge guard the unit and lesson
runners share). A test fails on no PASS line, a FAIL line, a `SCRIPT ERROR`,
a non-zero exit, no verdict in `$UI_TEST_TIMEOUT` (240 s) or, for a
`--verbose` leak check, a leak line; warnings never decide the verdict.

Failures are judged against the committed `tests/ui/known_failures.txt`
(`<TestName> | <reason> | <tracker ref>`): a failing test is **KNOWN** when
listed and **NEW** (exit 1) when not; a listed test that passes is
**STALE**, reported but exit 0: delete its line, so the list only shrinks.
A brief or
ticket never lists known UI failures: it runs the script. A new scene needs
a row in the runner's `TESTS`, or the runner refuses to run. It makes
sure of an agent tree's own user:// first (§ User data).

## User data: agent worktrees keep their own user://

Saves, replays, game logs, `settings.cfg` and the deck choice live in
user://; the real game's is
`~/Library/Application Support/Godot/app_userdata/Unofficial Godzilla Sim/`,
and the game keeps only the 50 newest saves and replays there, so a test
run that writes it deletes the user's oldest real ones
(hunterdurbin/godzilla-sim-issue-tracker#306). **Agents always work from a
worktree.** `tests/agent_user_dir.sh` gives a tree its own user://: an
untracked, git-ignored `override.cfg` beside `project.godot` turning on
`application/config/use_custom_user_dir` with a per-tree
`custom_user_dir_name` (Godot honours it headless and headful, `-s` scripts
included). That tree's user:// is then
`~/Library/Application Support/godzilla-sim-agent-<dir>-<hash>/` (Linux:
`$XDG_DATA_HOME`, default `~/.local/share`), seeded once with copies of the
real dir's `CardContent/` (card art), `custom/` and `decklists/` (a
symlinked one is skipped with a warning), settings at their defaults.

- **Which trees:** a linked git worktree (`.git` is a file: every agent
  worktree under `.claude/worktrees/`, `merge_ticket.sh`'s test tree, the
  sim's trees), or any tree when `CLAUDECODE` is set (Claude Code sets it in
  its shells; your terminal and editor do not). `AGENT_USER_DIR=1` forces
  it; `AGENT_USER_DIR=0` turns it off and removes the script's own
  `override.cfg` (never a foreign one, which the script refuses to touch).
- **Who makes sure of it, before Godot starts:** `run_unit_tests.sh`,
  `import.sh`, `ui/run_lesson_playthroughs.sh`, `ui/run_ui_tests.sh`, the harness runners,
  `sim/run_all_together_sim.sh` (which also refreshes the agent dir's
  `decklists/` from the real ones), `sim/run_sim_diff.sh` through `import.sh`
  (each snapshot/base tree is fresh, so its decklists are the real ones as of
  the run; `sim/decklists.py` keeps reading the real dir, and it deletes those
  dirs afterwards), `scripts/tools/run_checks.sh`, `merge_ticket.sh` (its own
  repo's copy of the script; it deletes its tree's dir afterwards) and the
  verify skill's `smoke.sh` / `scenario.sh` (so `animation_smoke.sh`). They
  print `agent user dir: <path>`, except `run_checks.sh` (silent).
  `githooks/post-checkout` does it on `git worktree add` as an extra layer;
  hooks are installed as symlinks in `.git/hooks/` (no `core.hooksPath`):
  `ln -s ../../githooks/post-checkout .git/hooks/post-checkout`.
- **A Godot you start yourself** (a `tests/ui/<Name>.tscn` run, a driver
  scene): run `tests/agent_user_dir.sh` first; it makes sure of it and
  prints the tree's user dir (also how to find it).
  `OS.get_user_data_dir()` says where a run writes.
- **Cleanup:** `tests/agent_user_dir.sh --prune` deletes every
  `godzilla-sim-agent-*` dir (one carrying the script's owner file) whose
  tree no longer exists. Run it after removing worktrees.
- **Never export from an agent worktree:** an export bakes `override.cfg`'s
  values in (`build_ios.sh` refuses while one exists). Godot also writes
  them into `project.godot` whenever it saves the project settings (the
  editor does on a settings change): `scripts/tools/check_project_user_dir.py`
  fails a `project.godot` that sets either key (feature-tagged forms
  included).

## Headful launches: no focus stealing (macOS)

A headful Godot run activates its window and pulls keyboard focus from
whatever you are typing in (hunterdurbin/godzilla-sim-issue-tracker#339).
Every headful launcher (`.claude/skills/verify/{scenario,smoke,leak_check}.sh`
and so `animation_smoke.sh`, `tests/harness/run_pilot.sh`, `run_listen.sh`)
starts Godot as `tests/headful_launch.sh "$GODOT" --path . ... &`. The helper
records the frontmost app, `exec`s Godot (so `$!` is Godot's own PID: the
log polling and `kill -9` of a wedged Godot are unchanged) and a detached
watcher re-activates that app once Godot's window exists (polled for at most
6 s through `osascript`; no-op off macOS or without Accessibility
permission). The window still opens and renders; screenshots are unaffected.
Clicking into a Godot window during those first seconds is undone too.
`HEADFUL_FOCUS=1` keeps Godot's focus and turns all of this off (old behaviour);
`HEADFUL_RESTORE_APP=<name>` names the app to return to (the pilot runners
export it once so both pilots return to the same app, not to the first window); `HEADFUL_SCREEN=N`
passes `--screen N` (a second monitor). `--headless` launches stay direct.
`scripts/tools/check_headful_launch.py` fails a direct headful `"$GODOT"
--path` launch in a shell script.

## settings.cfg guard

`GameSettings.save()` writes every setting from memory. A test that sets a
value in memory (`use_mobile_layout = true` for a mobile walk) and lets any
save run before it restores the value persists it, and every later Godot in
that user dir boots with it: the desktop pad-nav UI tests then fail on the
mobile layout (hunterdurbin/godzilla-sim-issue-tracker#308). So a test
restores what it changes before anything saves, or keeps the change in
memory with saves off (`tests/ui/` and the verify drivers do the latter:
`scripts/settings/README.md` § Memory-only runs).

`run_unit_tests.sh` (both modes), `ui/run_ui_tests.sh`,
`ui/run_lesson_playthroughs.sh` and the verify skill's `scenario.sh` enforce
it with `tests/settings_guard.sh`. Before Godot starts, one short headless
Godot (`tests/settings_guard_seed.gd`) loads the user dir's `settings.cfg`
and saves it back, so the snapshot taken next holds what an unchanged save
writes (keys an older file lacks, values GameSettings repairs on load, never
a false `<absent> -> default`). After the run the file is compared by value
(`tests/settings_guard.py`, which ignores Godot rewrapping a Dictionary).
Any changed value fails the run with `SETTINGS LEAK:`, the keys
(`section/key: old -> new`) and a `cp` command that restores the snapshot.
A missing `settings.cfg` (CI, a fresh worktree, and the main checkout's real
user dir before the game was ever launched) is written the way a first
launch writes it, so it is checked too. A run beside another Godot that
saves settings in the same user dir (the editor's game in the main
checkout) trips it as well.

## Layout

```
tests/
├── run_unit_tests.sh    # headless gdUnit4 runner (also used by CI)
├── headful_launch.sh    # headful Godot launcher: macOS focus restored after the window opens (HEADFUL_FOCUS=1 off, HEADFUL_SCREEN=N) — § Headful launches
├── settings_guard.sh    # settings.cfg leak guard (+ .py compare, _seed.gd) — § settings.cfg guard
├── lib/                 # sourced by the runners: wait_verdict.sh (wedge guard), lid.sh (closed-lid hint)
├── unit/                # suites: core/, effects/ (+ effects/cards/), input/, …
├── fixtures/            # cards.gd (hand-built dicts), real_cards.gd, states, log_tokens.gd,
│                        # change_finish_spy.gd (a ChangeFinish tracing settle / settled /
│                        # close_fold; its ReportSpy traces every change report: when invading,
│                        # monster advance, enter, battle_card_played, monster_played,
│                        # zone_changed, leave, destroy, strategy, hand discard, return from
│                        # the discard pile, draw, Rage; its CrushSpy traces the crush stage),
│                        # lesson_play.gd (a shipped lesson played headless),
│                        # session_tree.gd (a GameSession under a stub board),
│                        # fake_flight_place.gd (a FlightPlace logging what FlightQueue asks),
│                        # board_reads.gd (a PlayerBoard read back: deck_jostled, pile_card_backs,
│                        # rage_faces_shown, card_at; and stand_ins, the flying cards on a flight stage),
│                        # flight_track.gd (a flight stand-in's path and landing pose,
│                        # recorded as it is put, not sampled per frame),
│                        # lessons/ (lesson files, e.g. every_step_kind.json)
├── harness/             # multiplayer integration harness — see harness/README.md
├── sim/                 # bot self-play simulation — see sim/README.md
└── ui/                  # headful/headless board scenes: ChoicePanelGeometryTest, the pad-nav
                         # tests, BoardIntentTrace, IntentPolicyBoard,
                         # BoardTargetsTest (every lesson spotlight name resolves)
                         # LessonHoldTeardownTest (lesson torn down mid-hold: --verbose leak check)
                         # LessonRunnerTeardownTest (step engine Exit/Restart/completion leak check)
                         # LessonPlaythroughTest (a shipped lesson step by step, mouse, drag or pad)
                         # run_lesson_playthroughs.sh (every shipped lesson, headless; CI)
                         # run_ui_tests.sh (every UI scene, headless) + known_failures.txt
```

## Fixture policy

- **Core/rules tests** build card Dictionaries by hand via
  `fixtures/cards.gd` — no CardData dependency, so pure-logic suites run
  without the card database.
- **Save/load (GameSerializer) suites** may use real cards
  (`Real.instance(id)`): the serializer rebuilds cards by id through CardData,
  so a hand-built card does not survive a round trip.
- **Per-card effect tests** use `fixtures/real_cards.gd`
  (`Real.instance(id)`) — real card dicts, never raw CardData templates.
  Cluster/bespoke membership ledger: `unit/effects/cards/classification.md`.
- **Bot suites** split the same way: heuristic `test_bot_*` suites use
  hand-built `fixtures/cards.gd` dicts; KAIJU `test_kaiju_*` suites run
  real rollouts whose effect scripts key off real card data, so they use
  `CardData.get_card_by_id(id).duplicate(true)` (or `Real.instance(id)`),
  duplicated before any mutation.
- Lesson tests play on the **shipped** preset boards
  (`assets/tutorial/boards/`, GameSerializer snapshots saved by the F4
  editor), never a copy: `lesson_05_battle_card.json` is Lesson 05's,
  rebuilt by `.claude/skills/verify/scenarios/build_lesson_05_snapshot.gd`
  (a board spec for `.claude/skills/verify/lesson_board_builder.gd`).
  `fixtures/lessons/every_step_kind.json` is a fixture lesson on it; each
  shipped lesson (`assets/tutorial/lessons/`) has its own suite in
  `unit/tutorial/` that plays it to completion on `fixtures/lesson_play.gd`
  (`LessonPlay`: the file check, the exhaustive per-step action and answer
  probes, the goal and the Back rules; the suite adds the lesson's own
  board checks).
- Session suites that need a GameSession in the board's tree (a stub
  GameBoard holding it, with its MultiplayerSync and optionally its
  EffectUIRouter) build it with `fixtures/session_tree.gd`
  (`SessionTree.new(self, with_router, board_script, sync)`; `board_script`,
  a board-module suite's own stub board in place of the bare one; `sync`, a
  MultiplayerSync subclass, to record the wire instead of sending it, as
  `test_match_host.gd` does); the suite frees `.board`.
- `fixtures/file_server.gd` serves one file over HTTP on this machine and
  counts the downloads, for a suite that downloads for real
  (`unit/services/test_android_update.gd`).
- `fixtures/states.gd` `States.make_table(n, opts)` builds an n-seat state
  (3+ seats: an All Together table) with options `p0` … `p<n-1>`;
  `make_state` is its two-seat Head-to-head form.
- `fixtures/states.gd` `States.make_state` puts both monsters in zone 1
  unless `"monster_zone"` says otherwise, so zone index 0 is the monster's
  zone: plays there are refused (5.11.1.1) and battle cards there get
  crushed. Place test cards from index 1 up, or set `"monster_zone"`.
  `make_state` fails the test when a card shares a zone with its player's
  monster; pass `"allow_illegal": true` only to test the crush itself.
- **A hook with no ability resolving**: dispatch + `check_timing.resolve()`
  runs every hook inside `CheckTiming.run_effect`. To test a passive or
  engine-path call outside it, call the hook directly:
  `handler.get_effect(card).on_enter(EffectContext.create(state, pid, card, handler))`.
  Who caused a destroy, a discard from the hand, a monster move, a Rage
  reduction or a discard-pile return (EBP05-020) is the effect controller
  scope's, and the effect log lines name it: a direct hook call opens none (a
  rule). To
  test card code an engine site runs outside `run_effect`, open it around
  the call: `States.as_card_code_of(handler, pid, body)`
  (`check_timing.open_controller` / `close_controller`; e.g.
  `test_ebp03_004_stops_an_opponent_card_script_outside_run_effect`,
  `unit/effects/test_cause_attribution.gd`).
- Synthetic effects (no script file on disk):
  `handler.registry.register_for_test("test://name", effect, ["on_enter", …])`
  — see `unit/effects/test_check_timing.gd`.
- Log tokens carry the cause scope's stamp (`eid` / `cause` / `from` /
  `result`, ADR 0007) and every ability resolution logs an `ability_resolved`
  entry. To compare logged tokens with `GameLog` constructors, pass them
  through `fixtures/log_tokens.gd` (`LogTokens.entries(tokens)`: stamps
  dropped, ability resolution and phase entries left out).
- Player decisions in tests are scripted with `ScriptedPlayerInput`
  (`scripts/core/input/`) — queue answers, resolve synchronously. Assert on
  decisions via `input.calls_of(kind)` (size first, then contents): indexing
  `input.calls[i]` out of range aborts the whole gdUnit run. After an
  abort, `run_unit_tests.sh <godot> [path] --per-suite` (parallel with
  `GDUNIT_JOBS=4`) runs each suite in its own process and lists every
  failing or aborted suite in one pass.
- New/changed card effects require updated tests; the smoke suite fails if
  `scripts/effects/trigger_map.gd` is stale.

Each test run writes an HTML report to git-ignored `reports/report_N/`.
