# scripts/tutorial/ — the lesson engine

The engine side of the **tutorial** (GLOSSARY § Learning;
hunterdurbin/godzilla-sim-issue-tracker#152, ADR 0009). `RefCounted`,
UI-free. A lesson is a `NetworkManager.Mode.LESSON` match: one human seat,
one **scripted seat** (`SessionConfig.scripted_seats`).

| File | Role |
|---|---|
| `scripted_seat_driver.gd` | `ScriptedSeatDriver` — plays the scripted seat's main phase, shaped like `BotPlayer`: on `awaiting_player_action` for its seat it waits for the `scripted_action` moment, then submits the seat's next script entry |
| `lesson.gd` | `Lesson` — reads a lesson file (below), reporting one error line per mistake |
| `lesson_step.gd` | `LessonStep` — one step's data, plus the matching rules for its game action and fixed answers |
| `lesson_wait.gd` | `LessonWait` — what an explain step waits for and how it holds the engine: the one place the wait mechanism lives |
| `lesson_runner.gd` | `LessonRunner` — the step engine: plays a `Lesson` on a LESSON match, Next / Back / Restart / Exit, completion |
| `lesson_course.gd` | `LessonCourse` — **the lesson registry**: the course in recommended order (below) |
| `lesson_progress.gd` | `LessonProgress` — the saved completion checkmarks, `user://tutorial_progress.cfg` (hunterdurbin/godzilla-sim-issue-tracker#152 rows 9, 23) |
| `lesson_policy.gd` | `LessonPolicy` — the board's IntentPolicy during a lesson: a BoardIntent translated into `allows_main_action` / `allows_answer` (hunterdurbin/godzilla-sim-issue-tracker#190; the board half is `scenes/tutorial/`) |

The scripted seat's script, its answers to engine choices and the engine
holds live on `LessonPlayerInput` (`scripts/core/input/lesson_player_input.gd`),
the match's PlayerInput. `GameSession.start_host_session` installs it for a
LESSON config; a headless runner sets it on its TurnManager before
`MatchFactory.setup` / `setup_from_save` and calls `bind_match(tm)` after.

## Driving a lesson (API)

```gdscript
var tm := TurnManager.new()
var input := LessonPlayerInput.new()
tm.player_input = input
tm.setup_from_save(snapshot)            # or setup(CardData, cfg)
tm.session_config = cfg                 # is_lesson, scripted_seats = [1]
input.bind_match(tm)                    # scripted seats, game state, game over
input.set_seat_script(1, [
	{"action": "PLAY_BATTLE", "card": "ESD01-012", "params": {"zone_index": 7}},
	{"choice": "choose_hand_discards", "cards": ["ESD02-015"]},
	{"action": "PASS"},
])
var driver := ScriptedSeatDriver.new(tm, input, 1)
driver.start()
input.hold(LessonPlayerInput.END_PHASE_ADVANCE, 0)   # arm, one per occurrence
input.hold(LessonPlayerInput.SCRIPTED_ACTION, 1)
tm.resume_game()
# input.moment_reached(moment, seat, held) / held_moment() say where it waits;
# input.release(moment, seat) lets it go (or disarms a hold not reached yet);
# input.scripted_action_taken(seat, index, entry) reports each script entry
#   as it starts; driver.action_resolved(index, entry) once a main-phase one
#   has resolved;
# input.script_diverged(seat, reason) says the script no longer fits the game.
driver.stop()
tm.teardown()                           # also releases every hold
```

**Moments** (`LessonPlayerInput.MOMENTS`) and how each is detected:

| Moment | Seat | Detected at |
|---|---|---|
| `start_draw` | turn player | `confirm_step` "auto_draw" while the phase is START (the end-phase refill's "auto_draw" is not: it is `end_refill`) |
| `start_discard` | turn player | `confirm_step` "auto_discard_strategies" |
| `start_reset_rage` | turn player | `confirm_step` "auto_reset_rage" |
| `counter_check` | turn player | `confirm_step` "auto_counter_check" |
| `end_phase_advance` | turn player | `confirm_step` "auto_advance" |
| `end_refill` | turn player | `step_reached` `PlayerInput.STEP_END_REFILL`: after the end-phase advance, before the hand refill (7.5.4); reached every end phase, even when a full hand draws nothing (so not the refill's "auto_draw" confirmation, which only a drawing refill asks) |
| `scripted_action` | scripted seat | ScriptedSeatDriver, before each main-phase action it submits (a hold there keeps the engine right after the previous scripted game action) |
| `game_over` | winner | `TurnManager.game_ended` (nothing runs after it; a hold only keeps it pending) |

Script entry shapes (one per game action, answers by card id) are in the
`LessonPlayerInput` class doc. A lesson never emits `confirmation_requested`:
phase confirmations that no hold catches pass at once, whatever the
auto-confirm settings (the human's own included). Answers to the
scripted seat's engine choices are never held (they happen inside another
action's resolution, which teardown could not resume without running effect
code on a torn-down match; a suspended one would leak); a step narrating one
waits on `scripted_action_taken`. A hold after the turn's last scripted
action (its PASS) is the next phase moment's (counter check, …).

**Teardown.** `TurnManager.teardown()` calls `LessonPlayerInput.teardown()`,
which drops every hold and resumes a held engine into the torn-down match,
where TurnManager's `is_game_over` guards stop it: no coroutine stays
suspended (a suspended one leaks a `GDScriptFunctionState` at exit). Leak
check (no "Leaked instance" line):
`tests/ui/run_ui_tests.sh <godot> LessonHoldTeardownTest`. Unit tests:
`tests/unit/tutorial/test_lesson_player_input.gd`.

## The course (lesson registry)

`LessonCourse.LESSONS` (`lesson_course.gd`) lists the 16 lessons of
docs/tutorial/README.md in order, one row each; the row's position is
"Lesson N of M":

```gdscript
{"id": "05_battle_card", "title": "STR_TUTORIAL_L05_TITLE", "path": "res://assets/tutorial/lessons/05_battle_card.json"},
```

- `id`: the saved checkmark's key (`LessonProgress`). Never rename a
  shipped one.
- `title`: the translation key shown on lesson select; all 16 are in
  `translations/strings.csv` (en + ja).
- `path`: the lesson file. Every row is there already: **a lesson ticket
  adds its file at that path** (`res://assets/tutorial/lessons/NN_<slug>.json`), or edits
  the path in its own row. Until the file exists the row shows "Coming soon" (disabled)
  and Continue skips it. Lesson files and their snapshots must not live
  under `tests/`: the export excludes it.

`LessonProgress` keeps one flag per completed id in its own ConfigFile
(`[completed]`, not `settings.cfg`), saved the moment the runner completes;
Exit and Restart never complete, so nothing else is ever written.

## Lesson file

A lesson is a hand-editable JSON file
(hunterdurbin/godzilla-sim-issue-tracker#152 row 25), not GDScript; the
shipped ones are `assets/tutorial/lessons/NN_<name>.json` (boards in
`assets/tutorial/boards/`). Its
preset board is **referenced, not embedded**: `snapshot` is the path of the
F4 editor's **Save lesson…** file (a GameSerializer snapshot, mode
`lesson`, fixed `game_seed`; row 24), relative to the lesson file or a full
`res://` path. Rebuilding the board in the editor then replaces one file
and leaves the steps alone, and two lessons can share a board.

```json
{
	"format": 1,
	"snapshot": "../boards/lesson_05_battle_card.json",
	"script": [
		{"action": "PLAY_MONSTER", "card": "ESD01-005"},
		{"choice": "select_zone", "value": 1},
		{"action": "PASS"}
	],
	"steps": [
		{"kind": "explain", "text": "STR_TUTORIAL_L05_STEP_01",
			"spotlight": ["P2.Zone6"], "dialog": "bottom"},
		{"kind": "explain", "text": "STR_TUTORIAL_L05_STEP_02", "dialog": "top",
			"card": {"card": "ESD02-009", "at": "Player1Hand", "callouts": ["rank", "counter_power"]}},
		{"kind": "action", "text": "STR_TUTORIAL_L05_STEP_03",
			"spotlight": ["ActionPanel/Row1/PlayBattle"], "dialog": "top",
			"action": {"action": "PLAY_BATTLE", "card": "ESD02-009", "params": {"zone_index": 1}}},
		{"kind": "explain", "text": "STR_TUTORIAL_L05_STEP_04", "dialog": "centre",
			"wait": {"moment": "counter_check", "seat": "P1"}},
		{"kind": "explain", "text": "STR_TUTORIAL_L05_STEP_05",
			"spotlight": ["Player2Hand"], "spotlight_after": ["P2.Zone5"],
			"wait": {"scripted_action": 1}}
	]
}
```

| Key | Meaning |
|---|---|
| `format` | `1` |
| `snapshot` | the preset board's snapshot file (above) |
| `script` | the scripted seat's (P2's) game actions in order, in the `LessonPlayerInput` script-entry shape: a main-phase action `{"action": "<CardEnums.ActionType name>", "card": "<id>", "params": {...}}` or an answer to an engine choice `{"choice": "<PlayerInput method>", "value" / "card" / "cards" / "keep"+"discard" / "skip": ...}`, a deck search's "don't evolve" `{"choice": "search_cards", "decline": true}` (cards by id; `params` are `TurnManager.submit_action`'s, so `zone_index` counts zones from 0) |
| `steps[].kind` | `explain` (passes on Next) or `action` (passes when its game action resolves; no Next) |
| `steps[].text` | translation key of the step's text (row 15: keys only, strings in `translations/strings.csv`) |
| `steps[].spotlight` | board element names lit together (`docs/tutorial/README.md` § Conventions; resolved by BoardTargets) |
| `steps[].spotlight_after` | explain steps that wait: names lit instead once the wait is met (the scripts' `A → B`) |
| `steps[].card` | the one card shown enlarged: `{"card", "at", "callouts"}` |
| `steps[].dialog` | `top`, `centre` (default) or `bottom`: a preference (hunterdurbin/godzilla-sim-issue-tracker#190 moves it off a spotlight) |
| `steps[].action` | action steps: the one game action, same shape as a script entry (the player's), e.g. `{"action": "PASS"}` or `{"choice": "choose_hand_discards", "cards": ["ESD01-016"]}`. A `PLAY_BATTLE` must fix `params.zone_index` and a `PLAY_STRATEGY` `params.strategy_index` (a board commit always carries it, so a step without it could never pass: a load error) |
| `steps[].answers` | action steps: fixed answers to the engine choices the action opens (row 27), `{"choice": ...}` entries. An answer the step's action and answers do not name is refused: on an Evolve's search, Skip and "Don't evolve" alike unless named (`"skip": true` / `"decline": true`) |
| `steps[].wait` | explain steps: `{"moment": "<LessonPlayerInput moment>", "seat": "P1" \| "P2"}` (seat optional: either) or `{"scripted_action": N}` (N counts `script` entries **from 1**, as the lesson scripts number opponent moves) |

The **last step is the goal**: an explain step (the recap); reaching it
completes the lesson. Unknown keys, kinds, moments, actions and choices are
errors, so a typo fails loudly. Fixture covering every step kind:
`tests/fixtures/lessons/every_step_kind.json`.

## Waits

A step that waits is shown **after** its event (the lesson scripts narrate
"Your monster advances to zone 7" after it happened). From the moment a
wait is armed until its step is reached, the engine is held there
(`LessonWait`), so the game never runs past what a later step narrates;
reaching the step lets it go. Waits are armed one at a time in step order
(the next as soon as the armed one is met), so they must be listed in game
order. To narrate a moment *before* it happens (Lesson 03: "you draw 1"),
put the wait on the following step.

- **Engine moment:** met when the engine reaches it; the hold is that
  moment's.
- **Scripted game action N:** met when the scripted seat takes entry N
  (`scripted_action_taken`), shown once the engine settles after it (its
  next main-phase prompt, an engine moment, the game's end, or an engine
  choice put to the player, which the action step after it answers). The
  hold is `scripted_action`, before the seat's next main-phase action.
  **Answers to engine choices are not held** (maintainer decision
  2026-12-10, hunterdurbin/godzilla-sim-issue-tracker#152 row 26 amendment): they are given inside another
  action's resolution, so the step narrating one shows as that resolution
  finishes.

After the last wait the game runs on unheld while the remaining steps are
read; once the script is played out, the scripted seat is held before its
next main-phase action (it has nothing left to play), and after the goal
the engine stops at its next moment.

How the draft scripts' notes map: an `A → B` spotlight on a step with no
wait (Lesson 07's rank-up step, file step 10, read before the pick it
narrates) lists both names in `spotlight`; "fixed prompt answers" on an
explain step become an action step of that answer, after it
(hunterdurbin/godzilla-sim-issue-tracker#152 row 18 amendment; Lesson 07's
rank-up pick, file step 11; the board parks the prompt until then,
`scenes/tutorial/README.md`); "Confirm" on a phase confirmation needs nothing (a lesson
never asks one); an event that is not a moment (Lesson 12's end-phase Burst
discard, before the advance) waits on the next moment after it
(`end_phase_advance`).

## Step engine (API for the board half, hunterdurbin/godzilla-sim-issue-tracker#190)

```gdscript
var lesson := Lesson.load_file("res://assets/tutorial/lessons/05_battle_card.json")   # lesson.errors
var runner := LessonRunner.new(lesson)
runner.match_builder = func(l: Lesson) -> TurnManager: …  # optional; default
	# LessonRunner.build_local_match (seeds the RNG with l.game_seed,
	# setup_from_save, LESSON config, bound LessonPlayerInput). Return a set-up,
	# not resumed match: the runner scripts the seat, starts the
	# ScriptedSeatDriver, arms the first wait and calls resume_game().
runner.start()
runner.step_changed.connect(…)   # (index, step): show the dialog / spotlights
runner.step_ready.connect(…)     # (index, step): its wait is met; Next enabled
runner.completed.connect(…)      # goal step reached: Lesson complete
runner.script_diverged.connect(…)  # the script no longer fits (lesson bug)
runner.current_step()            # LessonStep: kind, text, spotlight, spotlight_after,
                                 # card, dialog, action, answers, wait
runner.current_index(); runner.step_count(); runner.is_waiting(); runner.is_complete()
runner.can_next(); runner.next(); runner.can_back(); runner.back()   # row 19
runner.allows_main_action(CardEnums.ActionType.PLAY_BATTLE, "ESD02-009", {"zone_index": 1})
runner.allows_answer({"choice": "select_zone", "value": 1})          # row 27
runner.restart()                 # same snapshot and seed, step 1
runner.exit()                    # tears the match down (required)
```

`allows_main_action` treats a param it is not given as not yet chosen (a
board probing a staging gesture); `allows_answer` takes the answer in the
script-entry shape, as `LessonPlayerInput.choice_answered` reports it.
Both are false on every step but the current action step at the frontier
(after Back nothing is allowed). An action step passes on
`GameEvents.action_resolved` (main-phase action) or, for an answer, once
the engine settles after it (so the fixed answers of the choices it opens
still apply). After completion the engine is frozen at its next moment.

Tests: `tests/unit/tutorial/test_lesson_runner.gd`,
`tests/unit/tutorial/test_lesson_file.gd`. Leak check (Exit, Exit while
held, Restart, completion):
`tests/ui/run_ui_tests.sh <godot> LessonRunnerTeardownTest`
(no "Leaked instance" line).
