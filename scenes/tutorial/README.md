# scenes/tutorial/ — a lesson on the real board

The board half of the tutorial runner
(hunterdurbin/godzilla-sim-issue-tracker#190; GLOSSARY § Learning;
hunterdurbin/godzilla-sim-issue-tracker#152 rows 11, 18, 19, 21, 22, 23, 27
as amended; ADR 0009). The step engine is `scripts/tutorial/` (LessonRunner);
the board's policy seam is `scenes/board/modules/board_input_router.gd`.

| File | Role |
|---|---|
| `LessonSelect.tscn` / `lesson_select.gd` | **The tutorial's screen** (hunterdurbin/godzilla-sim-issue-tracker#159), from the main menu's Tutorial button: every `LessonCourse` lesson in order, all open, each with its saved checkmark (`LessonProgress`); a lesson whose file has not landed shows "Coming soon", disabled. It hosts the lesson it starts as a LessonScene child (below) |
| `LessonScene.tscn` / `lesson_scene.gd` | **One lesson's entry point** (LessonSelect hosts it; anything else may `open` it). `LessonScene.open(lesson_path, number, count)` switches to it; it loads the lesson, builds every match through the runner's `match_builder` (a fresh LESSON GameBoard on the lesson's snapshot, its `input_router.policy` a LessonPolicy) and wires Restart / Exit. Signals `exit_requested`, `lessons_requested`, `continue_requested` (unconnected: back to the main menu) |
| `LessonLayer.tscn` / `lesson_layer.gd` | The CanvasLayer over the board: step dialog, dim + spotlight, card callouts, refusal pulse, Lesson complete, controller A / B / Y |
| `lesson_targets.gd` | `LessonTargets`: the BoardTargets names a step lets the player press (spotlight + the action's button, card, zone, the prompt's controls), and the looking / chrome names that never pulse |
| `lesson_dialog_placement.gd` | `LessonDialogPlacement`: the dialog's rect, the step's preference moved off the spotlights |
| `card_callout_view.gd` | `CardCalloutView`: one card enlarged with labelled callouts; drawn in this order: the card, the lines with their end marks, the labels |
| `card_anatomy.gd` | `CardAnatomy`: callout anchors per card frame (monster, battle, strategy), the bends of a line that must go round another field, and their label keys. A new or moved anchor: its mark sits beside the print, never on it (`test_card_callout_view.gd`) |
| `spotlight_dim.gdshader` | The dim with up to 16 feathered holes |

## Starting a lesson (for the menu, hunterdurbin/godzilla-sim-issue-tracker#159)

```gdscript
LessonScene.open("res://assets/tutorial/lessons/05_battle_card.json", 5, 16)  # "Lesson 5 of 16"
```

A fourth argument `has_next = false` hides Lesson complete's Continue (the
last lesson, hunterdurbin/godzilla-sim-issue-tracker#152 row 12).

`open` stores the path and changes scene. A test or a host scene can
instead instantiate `LessonScene.tscn` (with no pending path it waits) and
call `start(path, number, count)`; `restart()` and `exit_lesson()` are
public. Connect `continue_requested` / `lessons_requested` / `exit_requested`
to route them; each is emitted after the lesson is torn down.

**LessonSelect does the latter.** It instantiates LessonScene under itself
(the list hidden), `start(path, n, LessonCourse size, has_next)`, and
`LessonProgress.track(runner, id)` saves the checkmark on
`LessonRunner.completed` (or at once, for a lesson that completed inside
`start`). Continue → the next *available* lesson (a missing
one is skipped; none → no Continue); Lessons and Exit → back to the list,
focus on that lesson. Exit records nothing (row 23). The old LessonScene is
removed before the next starts (its `_exit_tree` restores the network mode).
Lesson select's B / Esc → main menu; while a lesson is hosted, the board and
layer own the controller.

## How a lesson mounts

1. `NetworkManager.mode = LESSON`; `GameSerializer.pending_load` = the
   lesson's snapshot; GameBoard boots it through `start_host_session`
   (LessonPlayerInput, the snapshot's `game_seed`) through MatchHost. In a
   lesson, `MatchHost.begin` does not resume a loaded match: the runner
   does, once it has scripted the seat and armed the first wait.
2. The board is moved before the layer, so the layer's `_input` sees a
   press first (it only observes: it never consumes a board press).
3. Restart frees the board and mounts a fresh one (`LessonRunner.restart`
   → `match_builder`); the layer re-binds to it. Exit calls
   `LessonRunner.exit()` and frees the board. Every TurnManager is torn down
   (CLAUDE.md).

## Prompts that open on an explain step

An engine choice put to the player can open while an explain step is shown
(Lesson 07: step 9 lets the opponent's counter run, and the counter opens
your rank-up pick). An answer prompt — a gallery the engine waits on for a
game-action answer: the rank-up pick, deck search, deck arrange, card
select — is then **parked** on the board's minimize chip
(`GameBoard.look.park_answer_prompt`), so the step's text and the board it
narrates stay readable, and comes back when the action step that answers
it is reached (`LessonLayer._park_prompt`). A reveal is looking, not an
answer: it is never parked. While a gallery prompt is open on its action
step, the dialog collapses to its header (the prompt's own title says what
to pick), so a lesson explains the choice on an explain step before it.

## The pulse rule

The dialog pulses on (1) `BoardInputRouter.intent_refused` and (2) during
an action step, a pointer press or pad A outside `LessonTargets.step_targets`
(narrowed controls make no intent). Never on the dialog itself, while a
board overlay or modal has the input, or on looking: the log, the tracker,
the piles, a zone or strategy slot holding cards (its stack viewer), the
chrome buttons, a right-click. A press on one of the player's hand cards
(and a refused drag pickup, which still drags to reorder) is decided at the
release: a click or a drop outside the hand pulses; a drag that ends in the
hand reorders it (hand sort: looking) and does not. One pulse per gesture
(`LessonLayer.PULSE_DEDUPE_MSEC`).

## Controller

Explain steps and the Lesson complete screen push a focus context (the
board's cursor sleeps): A = Next, B = Back, Y = minimize (Enter / Esc on
the keyboard). Action steps pop it: the normal board navigation plays the
step. A Restart's fresh board pushes its own context as it mounts, so
`LessonLayer.bind_board` drops the layer's and the restarted step pushes it
back on top. The dialog's buttons never take focus (A's mirrored `ui_accept`
twin would press them again).

## Tests

- `tests/unit/tutorial/test_lesson_policy.gd`, `test_lesson_targets.gd`,
  `test_lesson_dialog_placement.gd`.
- `tests/unit/tutorial/test_card_callout_view.gd`: the callouts of every
  shipped lesson and every callout of each frame: draw order, marks on their
  anchors, lines clear of the printed fields, each other and the labels.
- `tests/unit/tutorial/test_lesson_progress.gd` (completion saved and
  reloaded, an exit partway saves nothing), `test_lesson_course.gd`.
- `tests/ui/LessonSelectPadNavTest.tscn`: lesson select with the controller
  only on a test registry (the fixture lesson twice around a missing one):
  the mesh, Coming soon, play to completion → checkmark saved, Continue
  skipping the missing lesson, the last lesson with no Continue, Exit
  partway saving nothing. `tests/ui/run_ui_tests.sh <godot> LessonSelectPadNavTest`
  (its optional `--verbose` leak check is off in the runner).
- `tests/ui/LessonLayerTest.tscn`: the fixture lesson end to end through
  LessonScene with real pointer and joypad events (pulses, Back / Next,
  completion, Restart, Exit), with its leak check (no "Leaked instance"
  line): `tests/ui/run_ui_tests.sh <godot> LessonLayerTest`. Headful: `VERIFY_SHOT_DIR=<dir>`,
  `LESSON_TEST_MOBILE=1`, `LESSON_TEST_INPUT=pad`.
- `tests/ui/LessonPlaythroughTest.tscn`: a shipped lesson
  (`LESSON_PATH`, default Lesson 05) played step by step on the board:
  every spotlight resolves, every other action button and an off-target
  click pulse on each action step, the step's game action played by mouse,
  drag or pad passes it (`_play_action`: PLAY_BATTLE, PLAY_STRATEGY with its
  strategy-zone pick, GAIN_RAGE, PLAY_MONSTER, PASS; a wrong zone or
  strategy zone is refused on the mouse path; `_answer_choice`: the rank-up
  pick and the deck search pick, another search card refused on the mouse
  path), then Lesson complete. Same env and leak check as above, plus
  `LESSON_TEST_INPUT=drag` (card plays dragged onto their zone, Gain Rage
  onto the rage display); one screenshot per step. Both share the input driver
  `tests/ui/lesson_ui_driver.gd`.
