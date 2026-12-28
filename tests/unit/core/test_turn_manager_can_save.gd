extends GdUnitTestSuite

## TurnManager.can_save: when a save resumes the match it was taken from
## (hunterdurbin/godzilla-sim-issue-tracker#411). Not while a card effect, or
## the action or phase step around it, is unfinished; again right after.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const ASKING := "test://asks_on_enter"


## An <Enter> that asks its owner `questions` questions, one after another.
class AsksOnEnter:
	extends CardEffect
	var questions: int = 1

	func on_enter(ctx: EffectContext) -> void:
		for i in range(questions):
			await ctx.effect_handler.select_choice(ctx.owner.player_id, ["a", "b"] as Array[String], "?")


## A beginning-of-phase ability that asks its owner once.
class AsksInPhase:
	extends CardEffect

	func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		await ctx.effect_handler.select_choice(ctx.owner.player_id, ["a", "b"] as Array[String], "?")


## An <Enter> that wins its owner the game, then asks.
class WinsThenAsks:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.win_game(ctx.owner.player_id, "TEST")
		await ctx.effect_handler.select_choice(ctx.owner.player_id, ["a", "b"] as Array[String], "?")


## A live input whose prompts stay open until the test answers them; a phase
## confirmation too with `confirms`, else it is answered at once.
func _pin(confirms: bool = false) -> SignalPlayerInput:
	var pin := SignalPlayerInput.new()
	pin.choice_requested.connect(func(_p: int, _o: Array[String], _t: String) -> void: pass)
	pin.monster_rankup_requested.connect(func(_p: int, _m: Array[Dictionary], _v: Array[int], _t: String) -> void: pass)
	pin.opponent_choice_requested.connect(
			func(_p: int, _c: Array[int], _t: String, _k: PlayerInput.OpponentChoice) -> void: pass)
	pin.confirmation_requested.connect(func(seat: int, _t: String, _s: String) -> void:
		if not confirms:
			pin.resolve_confirmation(seat))
	return pin


func _deck() -> Array:
	var deck: Array = []
	for i in range(12):
		deck.append(Cards.battle(1, 0, "DECK-%d" % i))
	return deck


func _state(seats: int = 2) -> GameState:
	var opts := {"turn_number": 0}
	for seat in range(seats):
		opts["p%d" % seat] = {"main_deck": _deck()}
	return States.make_table(seats, opts)


## A match in seat 0's main phase whose first hand card runs `effect` when it
## enters.
func _match_with(effect: CardEffect, pin: SignalPlayerInput, state: GameState) -> TurnManager:
	var tm := States.make_turn_manager(state, pin)
	tm.effect_handler.registry.register_for_test(ASKING, effect, ["on_enter"])
	var card := Cards.battle(1, 0, "ASKER")
	card["effect_script"] = ASKING
	state.players[0].hand.push_front(card)
	tm.start_game(0)
	return tm


func _play_first(tm: TurnManager) -> void:
	tm.submit_action(CardEnums.ActionType.PLAY_BATTLE, {"hand_index": 0, "zone_index": 3})


func test_not_before_the_first_turn_then_while_awaiting_an_action() -> void:
	var tm := States.make_turn_manager(_state(), _pin())
	assert_bool(tm.can_save()).is_false() # who goes first is not decided: a save does not ask it
	tm.start_game(0)
	assert_int(tm.flow_state).is_equal(TurnManager.FlowState.AWAITING_ACTION)
	assert_bool(tm.can_save()).is_true()
	tm.teardown()


func test_not_from_an_effects_first_question_to_its_last(seats: int, _test_parameters := [[2], [3], [4]]) -> void:
	var pin := _pin()
	var effect := AsksOnEnter.new()
	effect.questions = 3
	var tm := _match_with(effect, pin, _state(seats))
	_play_first(tm)
	if seats > 2: # the effect's opponent is asked first
		assert_array(pin.pending_kinds()).is_equal(["opponent_choice"])
		assert_bool(tm.can_save()).is_false()
		pin.resolve_opponent_choice(0, 1)
	for i in range(3):
		assert_array(pin.pending_kinds()).is_equal(["choice"])
		assert_bool(tm.can_save()).is_false()
		pin.resolve_choice(0, 0)
	assert_array(pin.pending_kinds()).is_empty()
	assert_bool(tm.can_save()).is_true()
	tm.teardown()


func test_not_between_two_effects_of_one_pass() -> void:
	var pin := _pin()
	var tm := _match_with(AsksOnEnter.new(), pin, _state())
	tm.effect_handler.dispatcher.trigger_enter(0, tm.game_state.players[0].hand[0])
	_play_first(tm) # both copies wait in one pool
	var asked := 0
	while not pin.pending_kinds().is_empty() and asked < 9:
		asked += 1
		assert_bool(tm.can_save()).is_false()
		pin.resolve_choice(0, 0)
	assert_int(asked).is_greater_equal(2)
	assert_bool(tm.can_save()).is_true()
	tm.teardown()


func test_a_phase_effect_of_either_player_blocks_it(seat: int, _test_parameters := [[0], [1]]) -> void:
	var pin := _pin()
	var state := _state()
	var tm := States.make_turn_manager(state, pin)
	tm.effect_handler.registry.register_for_test(ASKING, AsksInPhase.new(), ["on_phase_start"],
			{"on_phase_start": [{"phase": CardEnums.GamePhase.START}]})
	var card := Cards.battle(1, 0, "WATCHER")
	card["effect_script"] = ASKING
	state.players[seat].push_zone_card(4, card)
	tm.start_game(0)
	assert_int(pin.pending_seat("choice")).is_equal(seat)
	assert_bool(tm.can_save()).is_false()
	pin.resolve_choice(seat, 0)
	assert_int(tm.flow_state).is_equal(TurnManager.FlowState.AWAITING_ACTION)
	assert_bool(tm.can_save()).is_true()
	tm.teardown()


## A load runs the saved sub-phase from its entry: right before its step, but
## a second time at the pause after it.
func test_a_phase_confirmation_can_be_saved_only_before_its_step() -> void:
	var pin := _pin(true)
	var prompts: Array = []
	pin.confirmation_requested.connect(func(_seat: int, text: String, _s: String) -> void: prompts.append(text))
	var tm := States.make_turn_manager(_state(), pin)
	var savable: Dictionary = {}
	tm.start_game(0)
	for i in range(20):
		if tm.game_state.turn_number > 1:
			break
		if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			tm.submit_action(CardEnums.ActionType.PASS)
		assert_array(pin.pending_kinds()).is_equal(["confirmation"])
		savable[prompts[-1]] = tm.can_save()
		pin.resolve_confirmation(0)
	assert_dict(savable).is_equal({
		"Draw 1 card(s)": true, "Discard Strategies": true, "Reset Rage": true, "Main Phase": false,
		"Counter Phase": true, "Counter Check": true, "End Phase": false,
		"Advance": true, "Draw 4 card(s)": true, "Next Turn": false,
	})
	tm.teardown()


## The counter's retreat is done and the counter would run again on load.
func test_not_while_a_countered_monster_ranks_up() -> void:
	var pin := _pin()
	var state := _state()
	state.players[0].push_zone_card(4, Cards.battle(1, 99000, "STRONG"))
	state.players[1].monster_deck.append(Cards.monster(2, 8000))
	var tm := States.make_turn_manager(state, pin)
	tm.start_game(0)
	tm.submit_action(CardEnums.ActionType.PASS)
	assert_array(pin.pending_kinds()).is_equal(["monster_rankup"])
	assert_bool(tm.can_save()).is_false()
	pin.resolve_monster_rankup(1, 0)
	assert_int(tm.flow_state).is_equal(TurnManager.FlowState.AWAITING_ACTION)
	assert_bool(tm.can_save()).is_true()
	tm.teardown()


## The phase is the counter phase but its sub-phase is still the main
## phase's: a load would skip the "beginning of the counter phase" abilities.
func test_not_while_the_counter_opponent_is_chosen() -> void:
	var pin := _pin()
	var state := _state(3)
	var tm := States.make_turn_manager(state, pin)
	tm.start_game(0)
	tm.submit_action(CardEnums.ActionType.PASS)
	assert_array(pin.pending_kinds()).is_equal(["opponent_choice"])
	assert_bool(tm.can_save()).is_false()
	pin.resolve_opponent_choice(0, 1)
	assert_bool(tm.can_save()).is_true()
	tm.teardown()


func test_a_match_that_ended_can_be_saved_once_no_effect_is_open() -> void:
	var tm := States.make_turn_manager(_state(), _pin())
	tm.start_game(0)
	tm.concede(0)
	assert_bool(tm.can_save()).is_true()
	tm.teardown()

	var pin := _pin()
	tm = _match_with(WinsThenAsks.new(), pin, _state())
	_play_first(tm)
	assert_bool(tm.is_game_over).is_true()
	assert_bool(tm.can_save()).is_false()
	pin.resolve_choice(0, 0)
	assert_bool(tm.can_save()).is_true()
	tm.teardown()


## The card the effect took is in no zone, and the effect never finishes.
func test_not_after_conceding_in_the_middle_of_an_effect() -> void:
	var pin := _pin()
	var tm := _match_with(AsksOnEnter.new(), pin, _state())
	_play_first(tm)
	tm.concede(0)
	assert_bool(tm.can_save()).is_false()
	tm.teardown()
	assert_bool(tm.can_save()).is_false() # nothing left to save


func test_a_loaded_save_can_be_saved_and_blocks_again_during_an_effect() -> void:
	var state := _state()
	state.turn_number = 3
	state.current_sub_phase = 1
	state.players[0].current_monster = Real.instance("EBP01-034")
	state.players[0].monster_zone = 4
	state.players[0].discard_pile.append(Real.instance("ESD02-007"))
	var tm := TurnManager.new()
	var pin := _pin()
	pin.zone_target_requested.connect(func(_p: int, _t: int, _v: Array[int], _s: String, _k: bool, _m: int) -> void: pass)
	tm.player_input = pin
	tm.setup_from_save(GameSerializer.serialize_game_state(state, 0, "solo", "", ["", ""] as Array[String]))
	tm.resume_game()
	assert_bool(tm.can_save()).is_true()
	tm.effect_handler.dispatcher.trigger_enter(0, tm.game_state.players[0].current_monster)
	tm.effect_handler.check_timing.resolve()
	assert_array(pin.pending_kinds()).is_equal(["zone_target"])
	assert_array(tm.game_state.players[0].discard_pile).is_empty() # held by the effect alone
	assert_bool(tm.can_save()).is_false()
	pin.resolve_zone_target(0, 2)
	assert_bool(tm.can_save()).is_true()
	tm.teardown()
