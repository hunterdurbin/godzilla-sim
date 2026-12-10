class_name ScriptedSeatDriver
extends RefCounted

## Plays a lesson's scripted seat in the main phase (GLOSSARY: Scripted seat;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 4, 26; ADR 0009), where
## BotPlayer would play a bot's. On TurnManager.awaiting_player_action for
## its seat it waits for the LessonPlayerInput.SCRIPTED_ACTION moment (held
## until the lesson releases it), then submits the seat's next script entry
## (LessonPlayerInput.set_seat_script) as a main-phase action. The seat's
## answers to engine choices are LessonPlayerInput's.
##
## A next entry that is not a main-phase action, an action the rules refuse
## now, or a played-out script is a divergence
## (LessonPlayerInput.script_diverged, reported once per entry): nothing
## is submitted and the engine waits.
##
## Each submission is deferred to the next idle time, so it never runs
## inside the TurnManager call that prompted it. The owner calls stop()
## before dropping the match; TurnManager.teardown() alone also stops it (a
## late deferred call finds the match over and does nothing).

## Script entry `index` (a main-phase action) has resolved: the action and
## its check timing ran (for PASS: the main phase ended).
signal action_resolved(index: int, entry: Dictionary)

var seat: int
var _tm: TurnManager
var _input: LessonPlayerInput
## A drive is between its deferral and its submission.
var _driving: bool = false
## Script cursor already reported as diverged: the engine re-prompts
## (awaiting_player_action again after a hand change) without a new report.
var _diverged_at: int = -1


func _init(turn_manager: TurnManager, lesson_input: LessonPlayerInput, scripted_seat: int) -> void:
	_tm = turn_manager
	_input = lesson_input
	seat = scripted_seat


## Start answering awaiting_player_action for the seat.
func start() -> void:
	if not _tm.awaiting_player_action.is_connected(_on_awaiting_action):
		_tm.awaiting_player_action.connect(_on_awaiting_action)


## Stop driving and drop the match references. Idempotent.
func stop() -> void:
	if _tm != null and _tm.awaiting_player_action.is_connected(_on_awaiting_action):
		_tm.awaiting_player_action.disconnect(_on_awaiting_action)
	_tm = null
	_input = null


func _on_awaiting_action(_valid_actions: Array) -> void:
	if _driving or not _seat_to_act():
		return
	_driving = true
	_drive.call_deferred()


func _drive() -> void:
	if not _seat_to_act():
		_driving = false
		return
	await _input.pass_moment(LessonPlayerInput.SCRIPTED_ACTION, seat)
	_driving = false
	# Released, or torn down / stopped while held.
	if not _seat_to_act():
		return
	var at := _input.script_cursor(seat)
	var entry := _input.peek_script_entry(seat)
	if entry.is_empty():
		_diverge(at, "script played out at a main-phase action")
		return
	var action := _action_of(entry)
	if action < 0:
		_diverge(at, "engine awaits a main-phase action, script entry %d is %s" % [at, str(entry)])
		return
	var params := _params_of(entry)
	if not _tm.rules_engine.validate_action(_tm.game_state, action as CardEnums.ActionType, params):
		_diverge(at, "the rules refuse script entry %d %s (params %s)" % [at, str(entry), str(params)])
		return
	_input.take_script_entry(seat)
	await _tm.submit_action(action as CardEnums.ActionType, params)
	action_resolved.emit(at, entry)


func _diverge(at: int, reason: String) -> void:
	if _diverged_at == at:
		return
	_diverged_at = at
	_input.diverge(seat, reason)


func _seat_to_act() -> bool:
	return _tm != null and _input != null and not _tm.is_game_over \
			and _tm.flow_state == TurnManager.FlowState.AWAITING_ACTION \
			and _tm.game_state.current_player_id == seat


## The entry's ActionType (by value or name), or -1.
func _action_of(entry: Dictionary) -> int:
	var raw: Variant = entry.get("action", null)
	if raw is int and raw in CardEnums.ActionType.values():
		return raw
	if raw is String or raw is StringName:
		return CardEnums.ActionType.get(str(raw), -1)
	return -1


## submit_action params: the entry's "params", plus the hand_index of its
## "card" (first hand card with that base id).
func _params_of(entry: Dictionary) -> Dictionary:
	var params: Dictionary = entry.get("params", {}).duplicate()
	if entry.has("card"):
		for i in _input.hand_indices_by_id(seat, [entry["card"]]):
			params["hand_index"] = i
	return params
