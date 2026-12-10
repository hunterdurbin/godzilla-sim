# scripts/tutorial/ — the lesson engine

The engine side of the **tutorial** (GLOSSARY § Learning;
hunterdurbin/godzilla-sim-issue-tracker#152, ADR 0009). `RefCounted`,
UI-free. A lesson is a `NetworkManager.Mode.LESSON` match: one human seat,
one **scripted seat** (`SessionConfig.scripted_seats`).

| File | Role |
|---|---|
| `scripted_seat_driver.gd` | `ScriptedSeatDriver` — plays the scripted seat's main phase, shaped like `BotPlayer`: on `awaiting_player_action` for its seat it waits for the `scripted_action` moment, then submits the seat's next script entry |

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
| `start_draw` | turn player | `confirm_step` "auto_draw" while the phase is START (the end-phase refill also uses "auto_draw" and is not a moment) |
| `start_discard` | turn player | `confirm_step` "auto_discard_strategies" |
| `start_reset_rage` | turn player | `confirm_step` "auto_reset_rage" |
| `counter_check` | turn player | `confirm_step` "auto_counter_check" |
| `end_phase_advance` | turn player | `confirm_step` "auto_advance" |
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
check: `godot --headless --verbose --path . res://tests/ui/LessonHoldTeardownTest.tscn`
(no "Leaked instance" line). Unit tests:
`tests/unit/tutorial/test_lesson_player_input.gd`.
