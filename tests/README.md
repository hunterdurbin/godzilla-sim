# tests/ — all test & dev-harness code

Three tiers, all runnable headlessly. Godot binary below = your Godot 4.6
binary (e.g. `/Users/hunterdurbin/Downloads/Godot.app/Contents/MacOS/Godot`).

| Tier | Where | What it proves | Run |
|---|---|---|---|
| **Unit** (gdUnit4) | `unit/` + `fixtures/` | Core rules, effects, bot decisions — pure-logic correctness | `./tests/run_unit_tests.sh <godot> [path] [--verbose] [--per-suite]` |
| **Harness** (integration) | `harness/` | Dedicated server + 2 headless clients stay in sync (no DESYNC / SCRIPT ERROR) | `./tests/harness/run_harness.sh 3 <godot>` |
| **Sim** (behavioral) | `sim/` | Bot-vs-bot self-play; seed-matched `[SimResult]` diffs detect behavior drift between branches | `./tests/sim/run_sim_diff.sh <godot> [base_ref] …` |
| **Tooling self-tests** | `sim/test_*.sh`, `test_import_noise.sh` | The sim-diff and import tooling against a fake Godot; CI's `Tooling Self-Tests` workflow runs them on PRs touching that tooling (not a required check) | `./tests/sim/test_sim_verdicts.sh` (and the others) |

Plus `ui/` — board/UI scenes. One command gives the verdict: `tests/ui/run_ui_tests.sh <godot> [<name-filter>]...` (filters: case-insensitive substrings of the test name; none = all) runs each scene in its own headless Godot as its doc comment says, polls the log for its PASS line and kills its own PID (headless Godot can wedge at exit), and prints one line per test plus a summary and its log dir. A test fails on no PASS line, a FAIL line, a `SCRIPT ERROR`, a non-zero exit, no verdict in `$UI_TEST_TIMEOUT` (240 s) or, for the `--verbose` leak checks, a leak line. Failures are judged against the committed `tests/ui/known_failures.txt` (`<TestName> | <reason> | <tracker ref>`): **KNOWN** (listed) passes the run, **NEW** (unlisted) fails it, and **STALE** (listed, but it passed) fails it too, so the list only shrinks: delete the line. A brief or ticket never lists known UI failures; it runs the script. A new scene needs a row in the runner's `TESTS` (it refuses to run without one). The tests share `user://` with the real game: the runner saves `settings.cfg`, `deck_select.cfg`, `deck_list_state.cfg`, `tutorial_progress.cfg` and the `saves/` and `replays/` folders (each keeps only its 50 newest files, so a test autosave pushes out a player's) first, and on exit deletes what the runs wrote and restores the rest (a per-worktree user dir would end this: hunterdurbin/godzilla-sim-issue-tracker#306). Running a UI scene by hand bypasses that protection. The scenes: the controller-nav tests, `ChoicePanelGeometryTest`, `BoardIntentTraceTest` (golden of the BoardIntents real input produces, ADR 0009; offer probes are not recorded), `IntentPolicyBoardTest` (a fixture IntentPolicy allowing one battle card's play into Zone 2: the offers narrow to it, every other drag, click and pad press is refused and signalled, a refused answer keeps its prompt open, looking still works; hunterdurbin/godzilla-sim-issue-tracker#184), and `StrategyZoneChoiceTest` (the strategy-zone pick of a strategy play by mouse and pad, and no pick with one free zone; hunterdurbin/godzilla-sim-issue-tracker#189), plus the tutorial's `BoardTargetsTest`, `LessonModeBootTest`, `LessonHoldTeardownTest`, `LessonRunnerTeardownTest`, `LessonLayerTest`, `LessonSelectPadNavTest` (lesson select with the controller: course, checkmarks, Continue, Exit) and `LessonPlaythroughTest` (a shipped lesson, `LESSON_PATH`, played step by step by mouse, drag or pad; `scenes/tutorial/README.md` § Tests). The board-input refactor tickets run `run_ui_tests.sh` as their standard check; CI runs only the lesson playthroughs: `tests/ui/run_lesson_playthroughs.sh <godot> [--mode mouse|pad|mobile|all]...` plays every shipped lesson (a `lesson_course.gd` row whose file exists), one headless Godot each, polling the log for the PASS line and killing its own PID (headless Godot can wedge at exit); a non-PASS, a `SCRIPT ERROR` or no verdict in `$LESSON_TIMEOUT` (240 s) fails. The `Lesson Playthroughs` job of `tests.yml` runs the mouse mode on every PR (~1.5 min locally, +~1.5-2.5 min of CI in its own job beside Unit Tests); `nightly-sim.yml` runs pad + mobile nightly. A lesson ticket adds nothing: its file appearing in the course is enough. On a flake fix the driver's timing, don't retry. A test that builds a GameBoard sets `FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF` first (or extends `lesson_ui_driver.gd`, which does), so settings.cfg's animation speed cannot hold its presses mid-flight (`scripts/tools/check_ui_test_flight_mode.py`; hunterdurbin/godzilla-sim-issue-tracker#300). A synthetic physical joypad press in these tests needs its release event: GamepadInput injects a rebindable action once per press and drops repeats until the release (#224), so an unreleased A swallows every later A.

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

## Layout

```
tests/
├── run_unit_tests.sh    # headless gdUnit4 runner (also used by CI)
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
│                        # board_reads.gd (a PlayerBoard read back: deck_jostled, rage_faces_shown,
│                        # card_at; and stand_ins, the flying cards on a flight stage),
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
