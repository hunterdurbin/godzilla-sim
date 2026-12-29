extends GdUnitTestSuite

## TurnManager.teardown(): breaks the match's internal RefCounted reference
## cycles (EffectHandler <-> modules, ActionHandler <-> resolvers, cross-hub)
## so the engine graph is actually freed — leak regression for the
## "ObjectDB instances leaked at exit" shutdown noise.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func test_teardown_clears_hub_references() -> void:
	var state := States.make_state({})
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var eh: EffectHandler = tm.effect_handler
	var ah: ActionHandler = tm.action_handler

	tm.teardown()

	assert_object(tm.effect_handler).is_null()
	assert_object(tm.action_handler).is_null()
	assert_object(tm.player_input).is_null()
	assert_bool(tm.is_game_over).is_true()
	assert_int(tm.flow_state).is_equal(TurnManager.FlowState.GAME_OVER)
	# Hub back-references are broken
	assert_object(eh.action_handler).is_null()
	assert_object(eh.dispatcher).is_null()
	assert_object(ah.effect_handler).is_null()
	assert_object(ah.plays).is_null()


func test_teardown_frees_engine_graph() -> void:
	var state := States.make_state({})
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var eh_ref: WeakRef = weakref(tm.effect_handler)
	var ah_ref: WeakRef = weakref(tm.action_handler)
	var mover_ref: WeakRef = weakref(tm.effect_handler.mover)

	tm.teardown()

	# With the cycles broken, dropping the hub references frees the graph.
	assert_object(eh_ref.get_ref()).is_null()
	assert_object(ah_ref.get_ref()).is_null()
	assert_object(mover_ref.get_ref()).is_null()


func test_teardown_is_idempotent() -> void:
	var state := States.make_state({})
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())

	tm.teardown()
	tm.teardown()

	assert_object(tm.effect_handler).is_null()


func test_signal_player_input_ignores_late_resolves_after_teardown() -> void:
	var pin := SignalPlayerInput.new()
	pin.teardown()
	# Must not push warnings or resume anything — just a silent no-op.
	pin.resolve_confirmation(0)
	pin.resolve_choice(0, 0)
	assert_array(pin.pending_kinds()).is_empty()


# --- Abandoned match (hunterdurbin/godzilla-sim-issue-tracker#192) ---

## An effect body suspended on a decision, as a card script is: once answered
## it goes on and changes the match, which emits on every engine signal.
class SuspendedEffect extends RefCounted:
	var tm: TurnManager
	var answered: bool = false

	func _init(p_tm: TurnManager) -> void:
		tm = p_tm

	func run() -> void:
		var eh: EffectHandler = tm.effect_handler
		var events: GameEvents = tm.events
		var state: GameState = tm.game_state
		var tm_input: PlayerInput = tm.player_input
		var options: Array[String] = ["a", "b"]
		await eh.select_choice(0, options, "p")
		answered = true
		events.cards_drawn.emit(0, 1)
		eh.log_message.emit({})
		tm.log_message.emit({})
		state.players[0].hand_changed.emit()
		(tm_input as SignalPlayerInput).confirmation_requested.emit(0, "p", "s")


var _heard: Array[String] = []


func before_test() -> void:
	_heard.clear()


func _leave_choice_open(_pid: int, _options: Array[String], _prompt: String) -> void:
	pass


func _hear(what: String) -> void:
	_heard.append(what)


func test_abandoned_match_finishes_its_open_decision_unheard() -> void:
	var state := States.make_state({})
	var input := SignalPlayerInput.new()
	input.choice_requested.connect(_leave_choice_open)
	var tm := States.make_turn_manager(state, input)
	tm.events.cards_drawn.connect(_hear.bind("cards_drawn").unbind(2))
	tm.effect_handler.log_message.connect(_hear.bind("effect log").unbind(1))
	tm.log_message.connect(_hear.bind("turn log").unbind(1))
	state.players[0].hand_changed.connect(_hear.bind("hand_changed"))
	input.confirmation_requested.connect(_hear.bind("input signal").unbind(3))
	var effect := SuspendedEffect.new(tm)
	@warning_ignore("redundant_await", "return_value_discarded")
	effect.run()
	assert_bool(effect.answered).is_false()

	tm.teardown()

	assert_bool(effect.answered).is_true() # resumed, so nothing stays suspended
	assert_array(_heard).is_empty() # and nothing it did reached a listener


func test_a_decision_asked_after_teardown_opens_no_prompt() -> void:
	var input := SignalPlayerInput.new()
	input.choice_requested.connect(_hear.bind("prompt").unbind(3))
	input.teardown()

	var options: Array[String] = ["a", "b"]
	assert_int(await input.choose_option(0, options, "p")).is_equal(0)
	assert_array(_heard).is_empty()
	assert_array(input.pending_kinds()).is_empty()
