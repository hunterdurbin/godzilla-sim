class_name LessonRunner
extends RefCounted

## The lesson step engine (hunterdurbin/godzilla-sim-issue-tracker#158;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 11, 18, 19, 23, 26, 27 as amended; ADR 0009). UI-free: it
## plays a `Lesson` on a `LESSON` match (hunterdurbin/godzilla-sim-issue-tracker#186) through LessonPlayerInput and
## a ScriptedSeatDriver (hunterdurbin/godzilla-sim-issue-tracker#187), and says which step is current, what it
## allows and when the lesson is complete. The board half (hunterdurbin/godzilla-sim-issue-tracker#190) reads the
## current step to build its IntentPolicy (`allows_main_action`,
## `allows_answer`), shows the dialog and spotlights, and calls next / back
## / restart / exit.
##
## Steps: the **current** step is the one shown; the **frontier** is the
## furthest step reached (they differ after Back). An explain step passes
## on Next once its wait (if any) is met; an action step passes by itself
## when its game action resolves: a main-phase action on
## GameEvents.action_resolved, an answer to an engine choice once the engine
## has settled after it (next main-phase prompt, engine moment or game end),
## so the fixed answers of the choices it opens still apply. Back goes only
## through explain steps since the last action step (row 19). The last
## step is the goal: reaching it (its wait met) fires `completed`, and the
## engine is then frozen at its next moment until exit / restart (row 12:
## no free play).
##
## Waits (LessonWait) are armed one at a time, in step order: the first
## waiting step at or after the frontier is armed when the lesson starts
## and the next one as soon as the armed one is met, so the engine never
## runs past an event a later step narrates.
##
## A runner keeps its progress on the Lesson's steps (their LessonWait):
## one runner per Lesson at a time.
##
## Lifecycle: `start()` builds the match (`match_builder`, default a local
## headless one), scripts the seat, arms the first wait and resumes the
## game at the snapshot's phase. `restart()` tears it down and starts again
## from the same snapshot and seed at step 1; `exit()` tears it down and
## drops everything (row 23). An owner must call exit() (a TurnManager
## owner calls teardown(); CLAUDE.md).

## The current step changed (Next, Back, an action step passing, restart).
signal step_changed(index: int, step: LessonStep)
## The frontier step's wait was met: Next is available on it. Emitted for
## every step once it is reached and not waiting (at once for one that
## does not wait).
signal step_ready(index: int, step: LessonStep)
## The goal (last) step was reached and is ready.
signal completed()
## The scripted seat's script no longer fits the game (lesson bug).
signal script_diverged(reason: String)

var lesson: Lesson
## Builds the match a lesson plays on: `func(lesson: Lesson) -> TurnManager`
## returning a set-up, not yet resumed match whose player_input is a bound
## LessonPlayerInput. Default: `build_local_match`. The board passes one
## that goes through GameSession.start_host_session.
var match_builder: Callable

var turn_manager: TurnManager
var input: LessonPlayerInput
var _driver: ScriptedSeatDriver
var _current: int = -1
var _frontier: int = -1
## Index of the last action step passed: Back stops after it.
var _last_action: int = -1
var _frontier_ready: bool = false
var _complete: bool = false
## Index of the step whose wait is armed, or -1.
var _armed: int = -1
## The frontier action step's engine-choice answer was given; it passes
## when the engine settles.
var _answer_given: bool = false


func _init(the_lesson: Lesson) -> void:
	lesson = the_lesson
	match_builder = build_local_match


# --- Lifecycle ---

## Build the match and play from step 1. False (nothing built) when the
## lesson has errors or the builder returns no lesson match.
func start() -> bool:
	if not lesson.is_valid():
		push_error("[LessonRunner] %s has errors" % lesson.path)
		return false
	var tm: TurnManager = match_builder.call(lesson)
	if tm == null or not tm.player_input is LessonPlayerInput:
		push_error("[LessonRunner] the match builder must return a match with a LessonPlayerInput")
		if tm != null:
			tm.teardown()
		return false
	turn_manager = tm
	input = tm.player_input
	input.set_seat_script(Lesson.SCRIPTED_SEAT, lesson.script_entries.duplicate(true))
	_driver = ScriptedSeatDriver.new(tm, input, Lesson.SCRIPTED_SEAT)
	_driver.start()
	_connect()
	for step in lesson.steps:
		if step.wait != null:
			step.wait.met = false
			step.wait.reached = false
			step.wait.settled = false
	_current = -1
	_frontier = -1
	_last_action = -1
	_complete = false
	_armed = -1
	if lesson.script_entries.is_empty():
		_hold_played_out_seat()
	_arm_from(0)
	_enter(0)
	tm.resume_game()
	return true


## Back to the preset board (same snapshot and seed) and step 1 (row 19).
func restart() -> bool:
	_teardown()
	return start()


## Discard the match and the lesson's progress (row 23). Idempotent.
func exit() -> void:
	_teardown()
	_current = -1
	_frontier = -1
	_last_action = -1
	_complete = false


## The default match builder: a local LESSON match from the lesson's
## snapshot, the RNG seeded with its game_seed as GameBoard does on load.
static func build_local_match(the_lesson: Lesson) -> TurnManager:
	var tm := TurnManager.new()
	var lesson_input := LessonPlayerInput.new()
	tm.player_input = lesson_input
	if the_lesson.game_seed > 0:
		seed(the_lesson.game_seed)
	tm.setup_from_save(the_lesson.snapshot.duplicate(true))
	var cfg := SessionConfig.new()
	cfg.is_lesson = true
	cfg.scripted_seats = [Lesson.SCRIPTED_SEAT] as Array[int]
	tm.session_config = cfg
	lesson_input.bind_match(tm)
	return tm


# --- Queries (the board half reads these) ---

func current_index() -> int:
	return _current


## The step shown, or null before start / after exit.
func current_step() -> LessonStep:
	return lesson.steps[_current] if _current >= 0 and _current < lesson.steps.size() else null


func step_count() -> int:
	return lesson.steps.size()


func is_complete() -> bool:
	return _complete


## The current step is the frontier and still waits for its event.
func is_waiting() -> bool:
	return _current >= 0 and _current == _frontier and not _frontier_ready


func can_next() -> bool:
	if _current < 0:
		return false
	if _current < _frontier:
		return true
	return _frontier_ready and lesson.steps[_current].is_explain() and _current < lesson.steps.size() - 1


func can_back() -> bool:
	var to := _current - 1
	return to >= 0 and to > _last_action and lesson.steps[to].is_explain()


## True when the current step allows main-phase action `action_type` with
## the hand card `card_id` (base id) and `params` (LessonStep.
## matches_main_action: a param left out is not yet chosen). Everything
## else is refused (row 21); looking is not a game action and is never asked.
func allows_main_action(action_type: int, card_id: String, params: Dictionary = {}) -> bool:
	var step := current_step()
	return step != null and _current == _frontier and step.matches_main_action(action_type, card_id, params)


## True when the current step allows answering an engine choice with
## `entry` (script-entry shape, e.g. `{"choice": "select_zone", "value": 1}`):
## the step's game action or one of its fixed answers (row 27).
func allows_answer(entry: Dictionary) -> bool:
	var step := current_step()
	return step != null and _current == _frontier and step.allows_answer(entry)


# --- Commands ---

## Pass the current explain step (or step forward again after Back). False
## when Next is not available.
func next() -> bool:
	if not can_next():
		return false
	if _current < _frontier:
		_current += 1
		step_changed.emit(_current, lesson.steps[_current])
		return true
	_enter(_current + 1)
	return true


## Step back through an explain step (row 19). False when refused.
func back() -> bool:
	if not can_back():
		return false
	_current -= 1
	step_changed.emit(_current, lesson.steps[_current])
	return true


# --- Internals ---

## Make step `index` the frontier and current step. Its wait is reached
## last: releasing the engine runs it on inside this call.
func _enter(index: int) -> void:
	_frontier = index
	_current = index
	_frontier_ready = false
	_answer_given = false
	var step := lesson.steps[index]
	step_changed.emit(index, step)
	if step.wait == null:
		_become_ready()
		return
	# Armed in step order, the wait is this step's or already met.
	var already_done := step.wait.is_done()
	step.wait.reach(input)
	if already_done:
		_on_wait_done(index)


func _become_ready() -> void:
	_frontier_ready = true
	var index := _frontier
	step_ready.emit(index, lesson.steps[index])
	if index == lesson.steps.size() - 1 and not _complete:
		_complete = true
		_freeze()
		completed.emit()


## Arm the first wait at or after step `from`.
func _arm_from(from: int) -> void:
	_armed = -1
	for i in range(from, lesson.steps.size()):
		var wait := lesson.steps[i].wait
		if wait == null:
			continue
		wait.arm(input)
		if not wait.met: # met on arming: a scripted entry already taken
			_armed = i
			return


## The wait at step `index` is done (LessonWait.is_done).
func _on_wait_done(index: int) -> void:
	if index == _frontier and lesson.steps[index].wait.reached and not _frontier_ready:
		_become_ready()


## The armed wait was met: arm the next one, so the engine does not run
## past it, and show the step if it is done.
func _wait_met_at_armed() -> void:
	var index := _armed
	_arm_from(index + 1)
	if lesson.steps[index].wait.is_done():
		_on_wait_done(index)


## Once the scripted seat's script is played out, hold it before its next
## main-phase action: with nothing left to play it would only diverge
## (lessons end before the opponent needs another move). Armed once, after
## the last entry is taken, so no wait's SCRIPTED_ACTION hold comes after it.
func _hold_played_out_seat() -> void:
	if input.script_cursor(Lesson.SCRIPTED_SEAT) >= lesson.script_entries.size():
		input.hold(LessonPlayerInput.SCRIPTED_ACTION, Lesson.SCRIPTED_SEAT)


## After the goal: hold the engine at its next moment, whatever it is, so
## nothing more is played until exit / restart tears the match down.
func _freeze() -> void:
	for moment: StringName in LessonPlayerInput.MOMENTS:
		input.hold(moment, LessonPlayerInput.ANY_SEAT)


func _pass_action_step() -> void:
	_last_action = _frontier
	if _frontier + 1 < lesson.steps.size():
		_enter(_frontier + 1)


func _frontier_action() -> LessonStep:
	if _complete or _frontier < 0:
		return null
	var step := lesson.steps[_frontier]
	return step if step.is_action() else null


func _on_moment_reached(moment: StringName, seat: int, _held: bool) -> void:
	if _armed >= 0:
		var wait := lesson.steps[_armed].wait
		if wait.on_moment(moment, seat):
			_wait_met_at_armed()
	_engine_settled()


func _on_scripted_action_taken(seat: int, index: int, _entry: Dictionary) -> void:
	_hold_played_out_seat()
	if _armed >= 0:
		var wait := lesson.steps[_armed].wait
		if wait.on_scripted_action(input, seat, index):
			_wait_met_at_armed()


func _on_action_resolved(player_id: int, action: int, card: Dictionary, params: Dictionary) -> void:
	var step := _frontier_action()
	if step == null or player_id != Lesson.HUMAN_SEAT:
		return
	var card_id := CardUtils.base_id(card) if not card.is_empty() else ""
	if step.matches_main_action(action, card_id, params):
		_pass_action_step()


func _on_choice_answered(seat: int, entry: Dictionary) -> void:
	var step := _frontier_action()
	if step != null and seat == Lesson.HUMAN_SEAT and step.matches_choice_action(entry):
		_answer_given = true


## The engine settled: a main-phase prompt (either seat), an engine moment
## or the game's end. Finishes a met scripted-action wait and an action step
## whose engine-choice answer was given (a further choice that answer opens
## is not settled: the step's fixed answers still apply to it).
## Connected to awaiting_player_action (1 arg) and game_ended (2 args), and
## called by _on_moment_reached: the arguments are unused.
func _engine_settled(_a: Variant = null, _b: Variant = null) -> void:
	_settle_waits()
	if _answer_given and _frontier_action() != null:
		_answer_given = false
		_pass_action_step()


## The engine waits on the player's choice: a scripted game action that
## opened it is as far as it goes until the player answers (an action step
## after the step that narrates it), so its wait is done.
func _on_choice_opened(_seat: int, _kind: String) -> void:
	_settle_waits()


func _settle_waits() -> void:
	for i in range(maxi(_frontier, 0), lesson.steps.size()):
		var wait := lesson.steps[i].wait
		if wait != null and wait.settle():
			_on_wait_done(i)


func _on_script_diverged(_seat: int, reason: String) -> void:
	script_diverged.emit(reason)


func _connect() -> void:
	input.moment_reached.connect(_on_moment_reached)
	input.scripted_action_taken.connect(_on_scripted_action_taken)
	input.choice_answered.connect(_on_choice_answered)
	input.choice_opened.connect(_on_choice_opened)
	input.script_diverged.connect(_on_script_diverged)
	turn_manager.events.action_resolved.connect(_on_action_resolved)
	turn_manager.awaiting_player_action.connect(_engine_settled)
	turn_manager.game_ended.connect(_engine_settled)


func _teardown() -> void:
	if turn_manager == null:
		return
	# Disconnect first: teardown resumes a held engine, which must not call
	# back into a lesson that is going away.
	for pair: Array in [
		[input.moment_reached, _on_moment_reached],
		[input.scripted_action_taken, _on_scripted_action_taken],
		[input.choice_answered, _on_choice_answered],
		[input.choice_opened, _on_choice_opened],
		[input.script_diverged, _on_script_diverged],
		[turn_manager.awaiting_player_action, _engine_settled],
		[turn_manager.game_ended, _engine_settled],
	]:
		var sig: Signal = pair[0]
		if sig.is_connected(pair[1]):
			sig.disconnect(pair[1])
	if turn_manager.events != null and turn_manager.events.action_resolved.is_connected(_on_action_resolved):
		turn_manager.events.action_resolved.disconnect(_on_action_resolved)
	_driver.stop()
	turn_manager.teardown()
	_driver = null
	turn_manager = null
	input = null
	_armed = -1
	_frontier_ready = false
