extends GdUnitTestSuite

## AutoSteps (hunterdurbin/godzilla-sim-issue-tracker#432): a step its auto
## setting confirms waits for the board's card flights, once and for the step
## that asked, and is let go when that step is over. On a stub GameBoard with
## the real BoardInputRouter; the real board's wiring is
## tests/ui/AutoStepsTest.

const SETTING := "auto_draw"
const PROMPT := "STR_STEP_NEXT_TURN"


class FakeQueue extends FlightQueue:
	var busy: bool = false
	var caught_up: int = 0

	func _ready() -> void:
		set_process(false)

	func is_busy() -> bool:
		return busy

	func catch_up() -> void:
		caught_up += 1


## Counts the confirmations sent; `on_confirm` is the engine asking on.
class StepCommands extends MatchCommands:
	var confirmed: Array[int] = []
	var on_confirm: Callable

	func resolve_confirmation(seat: int) -> void:
		confirmed.append(seat)
		if on_confirm.is_valid():
			on_confirm.call()


class RefusesConfirms extends IntentPolicy:
	func allows(intent: BoardIntent) -> bool:
		return intent.kind != BoardIntent.Kind.CONFIRM_ADVANCE


class FakeTracker extends RefCounted:
	var player_settings: Array[Dictionary] = [{SETTING: true}, {SETTING: true}]


class FakeBoard extends Node:
	var session := GameSession.new()
	var commands := StepCommands.new()
	var turn_tracker := FakeTracker.new()
	var flight_queue := FakeQueue.new()
	var input_router := BoardInputRouter.new()
	var auto_steps := AutoSteps.new()
	## [prompt, seat] of each step shown on Confirm.
	var shown: Array[Array] = []

	func _init() -> void:
		name = "GameBoard"
		session.name = "GameSession"
		session.commands = commands
		var sync := MultiplayerSync.new()
		sync.name = "MultiplayerSync"
		session.add_child(sync)
		for child: Node in [session, flight_queue, input_router, auto_steps]:
			add_child(child)

	func show_advance_confirmation(prompt: String, seat: int) -> void:
		shown.append([prompt, seat])

	func close_advance_confirmation() -> void:
		auto_steps.drop()


var _board: FakeBoard
var _steps: AutoSteps


func before_test() -> void:
	_board = auto_free(FakeBoard.new())
	add_child(_board)
	_steps = _board.auto_steps


func _confirmed() -> Array[int]:
	return _board.commands.confirmed


func _wait_for_flights(seat: int = 0) -> void:
	_board.flight_queue.busy = true
	_steps.request(seat, PROMPT, SETTING)


func _frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func test_a_quiet_board_confirms_an_automatic_step_at_once() -> void:
	_steps.request(1, PROMPT, SETTING)

	assert_array(_confirmed()).is_equal([1])
	assert_bool(_steps.is_waiting()).is_false()


func test_a_step_whose_setting_is_off_is_shown_whatever_flies() -> void:
	_board.turn_tracker.player_settings[0][SETTING] = false
	_wait_for_flights()

	assert_array(_board.shown).is_equal([[PROMPT, 0]])
	assert_bool(_steps.is_waiting()).is_false()


func test_a_step_the_policy_refuses_is_shown() -> void:
	_board.input_router.policy = RefusesConfirms.new()
	_steps.request(0, PROMPT, SETTING)

	assert_array(_board.shown).is_equal([[PROMPT, 0]])
	assert_array(_confirmed()).is_empty()


func test_an_automatic_step_waits_for_the_flights_and_shows_nothing() -> void:
	_wait_for_flights()
	await _frames(5)
	assert_array(_confirmed()).is_empty()
	assert_bool(_steps.is_waiting()).is_true()

	_board.flight_queue.busy = false
	await _frames(3)
	assert_array(_confirmed()).is_equal([0])
	assert_array(_board.shown).is_empty()
	assert_int(_board.flight_queue.caught_up).is_equal(0)
	assert_int(_steps.ceiling_hits).is_equal(0)


func test_it_goes_on_at_the_ceiling_with_a_warning() -> void:
	_steps.ceiling = 0.05
	_wait_for_flights()
	await await_millis(200)

	assert_array(_confirmed()).is_equal([0])
	assert_int(_steps.ceiling_hits).is_equal(1)


func test_the_ceiling_is_the_bots() -> void:
	assert_float(_steps.ceiling).is_equal(BotPlayer.new().quiet_board_ceiling)


func test_a_person_confirming_during_the_wait_confirms_once() -> void:
	_wait_for_flights()
	_board.input_router.submit(BoardIntent.confirm_advance(0, &"confirm_button"))
	assert_array(_confirmed()).is_equal([0])
	assert_int(_board.flight_queue.caught_up).is_equal(1)

	_board.flight_queue.busy = false
	await _frames(3)
	assert_array(_confirmed()).is_equal([0])


func test_the_next_step_waits_for_its_own_flights() -> void:
	_wait_for_flights()
	_board.commands.on_confirm = func() -> void:
		_board.commands.on_confirm = Callable()
		_wait_for_flights(1)
	_board.flight_queue.busy = false
	await _frames(5)
	assert_array(_confirmed()).is_equal([0])
	assert_bool(_steps.is_waiting()).is_true()

	_board.flight_queue.busy = false
	await _frames(3)
	assert_array(_confirmed()).is_equal([0, 1])


func test_a_step_asked_again_is_confirmed_once() -> void:
	_wait_for_flights()
	_wait_for_flights()
	_board.flight_queue.busy = false
	await _frames(5)

	assert_array(_confirmed()).is_equal([0])


func test_a_manual_step_replaces_the_waiting_one() -> void:
	_wait_for_flights()
	_steps.request(0, "STR_PHASE_MAIN", "auto_phase_advance")
	_board.flight_queue.busy = false
	await _frames(3)

	assert_array(_board.shown).is_equal([["STR_PHASE_MAIN", 0]])
	assert_array(_confirmed()).is_empty()


func test_the_setting_turned_off_during_the_wait_shows_the_step() -> void:
	_wait_for_flights()
	_board.turn_tracker.player_settings[0][SETTING] = false
	await _frames(3)
	assert_array(_board.shown).is_equal([[PROMPT, 0]])

	_board.turn_tracker.player_settings[0][SETTING] = true
	_board.flight_queue.busy = false
	await _frames(3)
	assert_array(_confirmed()).is_empty()


func test_a_rematch_lets_the_waiting_step_go() -> void:
	_wait_for_flights()
	_board.session.reset_match()
	_board.flight_queue.busy = false
	await _frames(3)

	assert_array(_confirmed()).is_empty()
	assert_array(_board.shown).is_empty()


func test_a_board_freed_during_the_wait_logs_no_error() -> void:
	@warning_ignore("redundant_await")
	await assert_error(func() -> void:
		_wait_for_flights()
		_board.free()
		await get_tree().create_timer(0.1).timeout).is_success()
