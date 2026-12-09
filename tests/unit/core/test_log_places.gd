extends GdUnitTestSuite

## Log token places (hunterdurbin/godzilla-sim-issue-tracker#131): every
## token that names a card carries that copy's instance id, its origin and
## its destination (LogPlaces, stamped by the cause scope), and every
## ability resolution entry its Source card's location. One test per
## card-moving token, driven through the primitive that logs it.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const PATH_REVENGE := "test://log_places_revenge"
const PATH_REPLACE := "test://log_places_replace"


## "<Revenge> (does nothing)".
class QuietRevenge:
	extends CardEffect

	func on_revenge(_ctx: EffectContext) -> void:
		pass


## "<Destroy> replacement: to the deck bottom instead."
class ReplaceDestroy:
	extends CardEffect

	func on_would_be_destroyed(_ctx: EffectContext) -> bool:
		return true


var _tokens: Array[Dictionary] = []


func _session(state: GameState, input: ScriptedPlayerInput = null) -> Dictionary:
	var session := States.make_session(state, input)
	_tokens = []
	(session["effect_handler"] as EffectHandler).log_message.connect(
			func(t: Dictionary) -> void: _tokens.append(t))
	return session


func _deck(n: int, prefix: String = "DECK") -> Array:
	var deck: Array = []
	for i in range(n):
		deck.append(Cards.battle(1, 5000, "%s-%d" % [prefix, i]))
	return deck


## The places of the first `type` token's `field` ({} / [] when none).
func _places(type: String, field: String) -> Variant:
	for t: Dictionary in _tokens:
		if t.get("type") == type:
			return (t.get(LogPlace.KEY_PLACES, {}) as Dictionary).get(field, {})
	fail("no %s token" % type)
	return {}


func _moved(side_from: int, area_from: String, index_from: int, side_to: int, area_to: String,
		index_to: int = -1) -> Dictionary:
	return {
		LogPlace.KEY_ORIGIN: LogPlace.location(side_from, area_from, index_from),
		LogPlace.KEY_DEST: LogPlace.location(side_to, area_to, index_to),
	}


# --- Destroys and rule actions -----------------------------------------------

func test_a_crushed_card_goes_from_its_zone_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Cards.battle(1, 5000, "V")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.destruction.destroy(state.players[0], 2, DestructionEngine.Cause.CRUSH)
	assert_dict(_places("battle_card_crushed", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_ZONE, 2, 0, LogPlace.AREA_DISCARD))


func test_an_effect_destroy_goes_from_the_opponent_zone_to_their_discard_pile() -> void:
	var state := States.make_state({"p1": {"zone_cards": {4: Cards.battle(1, 5000, "K")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	await handler.check_timing.run_effect(0, {"id": "SRC"}, func() -> void:
		await handler.destroy_zones(state.players[1], [4] as Array[int]))
	assert_dict(_places("effect_destroyed_card", "destroyed_id")).is_equal(
			_moved(1, LogPlace.AREA_ZONE, 4, 1, LogPlace.AREA_DISCARD))


func test_a_replaced_destroy_goes_to_the_deck_after_the_cards_under_it_are_logged() -> void:
	var card := Cards.battle(1, 5000, "R")
	card["effect_script"] = PATH_REPLACE
	var state := States.make_state({"p1": {"zone_cards": {2: Cards.battle(1, 5000, "UNDER")}}})
	state.players[1].push_zone_card(2, card)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.registry.register_for_test(PATH_REPLACE, ReplaceDestroy.new(), ["on_would_be_destroyed"])
	await handler.check_timing.run_effect(0, {"id": "SRC"}, func() -> void:
		await handler.destroy_zones(state.players[1], [2] as Array[int]))
	assert_dict(_places("would_be_destroyed", "card_id")).is_equal(
			{LogPlace.KEY_AT: LogPlace.location(1, LogPlace.AREA_ZONE, 2)})
	assert_dict(_places("destroy_replacement", "card_id")).is_equal(
			_moved(1, LogPlace.AREA_ZONE, 2, 1, LogPlace.AREA_DECK))
	assert_dict(_places("destroy_replacement", "replacer_id")).is_equal(
			_moved(1, LogPlace.AREA_ZONE, 2, 1, LogPlace.AREA_DECK))
	assert_array(_places("effect_discarded_cards", "card_ids")).is_equal(
			[_moved(1, LogPlace.AREA_ZONE, 2, 1, LogPlace.AREA_DISCARD)])


func test_an_overloaded_card_goes_to_the_discard_pile_and_the_play_comes_from_the_deck() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "OLD")},
			"main_deck": [Cards.battle(1, 5000, "NEW")]}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	# The caller takes a deck card out (play_battle_card_from_deck); the
	# play's line is written before the Overload, the card in flight
	# (hunterdurbin/godzilla-sim-issue-tracker#136).
	var new_card: Dictionary = state.players[0].main_deck.pop_front()
	handler.mover.play_battle_card_from_deck(0, new_card, 3)
	assert_dict(_places("battle_card_overloaded", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_ZONE, 3, 0, LogPlace.AREA_DISCARD))
	assert_dict(_places("effect_played_card", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_DECK, -1, 0, LogPlace.AREA_ZONE, 3))


func test_an_illegal_card_goes_from_its_zone_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.strategy(1, "S1")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.check_timing.perform_rule_actions()
	assert_dict(_places("illegal_card_discarded", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_ZONE, 3, 0, LogPlace.AREA_DISCARD))


# --- Player actions ----------------------------------------------------------

func test_a_played_battle_card_goes_from_the_hand_to_its_zone() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 5000, "B")]}})
	var session := _session(state)
	await (session["action_handler"] as ActionHandler).execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 3}, state)
	assert_dict(_places("played_battle", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_HAND, -1, 0, LogPlace.AREA_ZONE, 3))


func test_a_played_strategy_card_goes_from_the_hand_to_its_strategy_zone() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.strategy(1, "S")]}})
	var session := _session(state)
	(session["action_handler"] as ActionHandler).execute(CardEnums.ActionType.PLAY_STRATEGY,
			{"hand_index": 0}, state)
	assert_dict(_places("played_strategy", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_HAND, -1, 0, LogPlace.AREA_STRATEGY, 0))


func test_the_gain_rage_card_goes_from_the_hand_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 5000, "R")]}})
	var session := _session(state)
	(session["action_handler"] as ActionHandler).execute(CardEnums.ActionType.GAIN_RAGE,
			{"hand_index": 0}, state)
	assert_dict(_places("gained_rage", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_HAND, -1, 0, LogPlace.AREA_DISCARD))


func test_the_invasion_cost_goes_from_the_hand_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 5000, "COST", [], 1)],
			"main_deck": _deck(2)}})
	var session := _session(state)
	await (session["action_handler"] as ActionHandler).execute(CardEnums.ActionType.INVADE,
			{"hand_index": 0}, state)
	assert_dict(_places("invaded", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_HAND, -1, 0, LogPlace.AREA_DISCARD))


# --- Monster -----------------------------------------------------------------

func test_a_monster_deck_play_goes_to_the_invading_monster_zone() -> void:
	var next := Cards.monster(2, 6000, [CardEnums.CardTrait.GODZILLA], "MON-2")
	var state := States.make_state({"p0": {"monster_deck": [next]}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.enter_zone.play_monster(0, next, EnterZone.MonsterSource.MONSTER_DECK)
	assert_dict(_places("monster_deck_played", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_MONSTER_DECK, -1, 0, LogPlace.AREA_MONSTER))


func test_cards_placed_under_the_monster_keep_their_own_origins() -> void:
	var from_discard := Cards.battle(1, 5000, "FROM-DISCARD")
	var from_monster_deck := Cards.monster(2, 6000, [CardEnums.CardTrait.GODZILLA], "FROM-MDECK")
	var state := States.make_state({"p0": {"monster_deck": [from_monster_deck]}})
	state.players[0].add_to_discard(from_discard)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.mover.place_cards_under_monster(0, [from_discard, from_monster_deck] as Array[Dictionary])
	assert_array(_places("effect_placed_under_monster", "card_ids")).is_equal([
		_moved(0, LogPlace.AREA_DISCARD, -1, 0, LogPlace.AREA_MONSTER),
		_moved(0, LogPlace.AREA_MONSTER_DECK, -1, 0, LogPlace.AREA_MONSTER),
	])


func test_the_end_phase_burst_discard_goes_from_the_monster_to_the_discard_pile() -> void:
	var under := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "UNDER")
	var burst := Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "BURST")
	var state := States.make_state({"p0": {"current_monster": burst}})
	var action_handler: ActionHandler = _session(state)["action_handler"]
	var player := state.players[0]
	player.push_under_monster(under)
	player.burst_monster = burst
	player.pre_burst_monster = under
	await action_handler.execute_end_phase_burst_discard(state)
	assert_dict(_places("burst_discarded", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_MONSTER, -1, 0, LogPlace.AREA_DISCARD))


# --- Strategy cards ----------------------------------------------------------

func test_a_strategy_card_leaves_for_the_discard_pile_or_under_a_zone_card() -> void:
	var state := States.make_state({"turn_number": 3, "p0": {"strategy_zones": [Cards.strategy(1, "S1")]}})
	var action_handler: ActionHandler = _session(state)["action_handler"]
	state.players[0].strategy_zone_turn_placed[0] = 1
	await action_handler.execute_start_phase_discard(state)
	assert_dict(_places("strategy_left", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_STRATEGY, 0, 0, LogPlace.AREA_DISCARD))

	var under_state := States.make_state({"p0": {"strategy_zones": [Cards.strategy(1, "S2")],
			"zone_cards": {3: Cards.battle(1, 5000, "B")}}})
	var handler: EffectHandler = _session(under_state)["effect_handler"]
	handler.mover.move_strategy_card_under_zone(under_state.players[0], 0, 3)
	assert_dict(_places("strategy_left", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_STRATEGY, 0, 0, LogPlace.AREA_ZONE, 3))


# --- Zone cards --------------------------------------------------------------

func test_zone_moves_go_from_zone_to_zone() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Cards.battle(1, 5000, "A")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.mover.move_zone_stack(state.players[0], 2, 5)
	assert_dict(_places("zone_card_moved", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_ZONE, 2, 0, LogPlace.AREA_ZONE, 5))


func test_a_loaded_save_knows_where_its_cards_were() -> void:
	# setup_from_save swaps in the saved PlayerStates after EffectHandler.setup
	# indexed the empty ones: the first move after a load still has its origin.
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("ESD01-008")}}})
	var save := GameSerializer.serialize_game_state(state, 0, "solo", "", [] as Array[String])
	var tm := TurnManager.new()
	tm.player_input = ScriptedPlayerInput.new()
	tm.setup_from_save(JSON.parse_string(JSON.stringify(save)))
	_tokens = []
	tm.effect_handler.log_message.connect(func(t: Dictionary) -> void: _tokens.append(t))
	tm.effect_handler.mover.move_zone_stack(tm.game_state.players[0], 2, 5)
	assert_dict(_places("zone_card_moved", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_ZONE, 2, 0, LogPlace.AREA_ZONE, 5))
	tm.teardown()


func test_a_card_placed_under_a_zone_card_comes_from_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "B")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	var under := Cards.battle(1, 5000, "U")
	state.players[0].add_to_discard(under)
	handler.log_places.setup(state) # the discard happened before the match "started"
	handler.mover.place_card_under_zone(state.players[0], under, 3)
	assert_dict(_places("placed_under_zone", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_DISCARD, -1, 0, LogPlace.AREA_ZONE, 3))


func test_a_zone_card_sent_to_the_deck_bottom_and_the_cards_under_it_discarded() -> void:
	var top := Cards.battle(1, 5000, "TOP")
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "UNDER")}}})
	state.players[0].push_zone_card(3, top)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.log_places.setup(state)
	handler.mover.move_zone_card_to_deck_bottom(state.players[0], top)
	assert_dict(_places("effect_put_card_on_bottom_of_deck", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_ZONE, 3, 0, LogPlace.AREA_DECK))
	assert_array(_places("effect_discarded_cards", "card_ids")).is_equal(
			[_moved(0, LogPlace.AREA_ZONE, 3, 0, LogPlace.AREA_DISCARD)])


func test_an_effect_play_from_the_discard_pile() -> void:
	var state := States.make_state()
	var card := Cards.battle(1, 5000, "FROM-DISCARD")
	state.players[0].add_to_discard(card)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.log_places.setup(state)
	handler.mover.play_from_discard(0, card, 4)
	assert_dict(_places("effect_played_card", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_DISCARD, -1, 0, LogPlace.AREA_ZONE, 4))


# --- Hand, deck and discard pile ---------------------------------------------

func test_a_discard_return_to_hand_and_a_hidden_add_name_their_areas() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(3)}})
	var back := Cards.battle(1, 5000, "BACK")
	state.players[0].add_to_discard(back)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.log_places.setup(state)
	handler.mover.return_discard_to_hand(0, back)
	assert_dict(_places("effect_returned_card_to_hand", "returned_id")).is_equal(
			_moved(0, LogPlace.AREA_DISCARD, -1, 0, LogPlace.AREA_HAND))
	# A deck search's unrevealed card: deck → hand, named by area only.
	var found: Dictionary = state.players[0].remove_deck_card_at(0)
	handler.mover.add_card_to_hand(0, found)
	var token: Dictionary = _tokens.filter(func(t: Dictionary) -> bool:
			return t.get("type") == "effect_added_card_to_hand")[0]
	assert_bool(bool(token.get(GameLog.KEY_HIDDEN, false))).is_true()
	assert_dict(_places("effect_added_card_to_hand", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_DECK, -1, 0, LogPlace.AREA_HAND))
	# The broadcast copy blanks the id and keeps the areas (row H5).
	var wire := GameLog.for_broadcast(token)
	assert_str(str(wire["card_id"])).is_empty()
	assert_dict(wire[LogPlace.KEY_PLACES]["card_id"]).is_equal(
			_moved(0, LogPlace.AREA_DECK, -1, 0, LogPlace.AREA_HAND))


func test_milled_cards_go_from_the_deck_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(3)}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	var source := Cards.battle(1, 5000, "MILLER")
	var ctx := EffectContext.create(state, 0, source, handler)
	ctx.mill(2, false)
	assert_array(_places("effect_milled_cards", "milled_ids")).is_equal([
		_moved(0, LogPlace.AREA_DECK, -1, 0, LogPlace.AREA_DISCARD),
		_moved(0, LogPlace.AREA_DECK, -1, 0, LogPlace.AREA_DISCARD),
	])


func test_cards_shuffled_into_the_deck_from_the_discard_pile() -> void:
	var state := States.make_state()
	var card := Cards.battle(1, 5000, "BACK-IN")
	state.players[0].add_to_discard(card)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.log_places.setup(state)
	state.players[0].remove_from_discard(card)
	handler.mover.reveal([card] as Array[Dictionary]) # it left a public area: named
	handler.mover.shuffle_cards_into_deck(0, [card] as Array[Dictionary])
	assert_array(_places("effect_shuffled_cards_into_deck", "card_ids")).is_equal(
			[_moved(0, LogPlace.AREA_DISCARD, -1, 0, LogPlace.AREA_DECK)])


# --- Cards that did not move -------------------------------------------------

func test_an_ability_resolution_entry_carries_its_source_card_location() -> void:
	# <Revenge> resolves from the discard pile its destroy sent it to.
	var victim := Cards.battle(1, 5000, "V")
	victim["effect_script"] = PATH_REVENGE
	var state := States.make_state({"p1": {"zone_cards": {2: victim}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.registry.register_for_test(PATH_REVENGE, QuietRevenge.new(), ["on_revenge"])
	handler.destruction.destroy(state.players[1], 2, DestructionEngine.Cause.CRUSH)
	await handler.check_timing.resolve()
	assert_dict(_places("ability_resolved", "card_id")).is_equal(
			{LogPlace.KEY_AT: LogPlace.location(1, LogPlace.AREA_DISCARD)})


func test_a_counter_power_increase_names_where_the_card_is() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 4000, "B")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.value_change.double_counter_power_for_turn(0, [3] as Array[int], {"id": "SRC"}, 0)
	assert_dict(_places("counter_power_increased", "card_id")).is_equal(
			{LogPlace.KEY_AT: LogPlace.location(0, LogPlace.AREA_ZONE, 3)})


func test_a_token_without_cards_has_no_places() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(3)}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.draw_cards(0, 2)
	var drawn: Dictionary = _tokens.filter(func(t: Dictionary) -> bool: return t.get("type") == "cards_drawn")[0]
	assert_bool(drawn.has(LogPlace.KEY_PLACES)).is_false()


func test_an_evolution_plays_from_the_deck_onto_the_card_that_stays() -> void:
	var base := Cards.battle(2, 2000, "BASE")
	base["evolution_rank"] = 5
	base["evolution_trait"] = CardEnums.CardTrait.GODZILLA
	var evolved := Cards.battle(3, 3000, "EVOLVED", [CardEnums.CardTrait.GODZILLA])
	var state := States.make_state({"p0": {"zone_cards": {3: base}, "main_deck": [evolved]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [evolved]}
	var handler: EffectHandler = _session(state, input)["effect_handler"]
	assert_bool(await handler.perform_evolution(0, 3)).is_true()
	assert_dict(_places("evolution", "from_id")).is_equal({LogPlace.KEY_AT: LogPlace.location(0, LogPlace.AREA_ZONE, 3)})
	assert_dict(_places("evolution", "to_id")).is_equal(
			_moved(0, LogPlace.AREA_DECK, -1, 0, LogPlace.AREA_ZONE, 3))


func test_a_discard_card_put_on_top_of_the_deck() -> void:
	var state := States.make_state()
	var card := Cards.battle(1, 5000, "TOPPED")
	state.players[0].add_to_discard(card)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.log_places.setup(state)
	handler.mover.put_card_on_top_of_deck(0, card)
	assert_dict(_places("effect_put_card_on_top_of_deck", "card_id")).is_equal(
			_moved(0, LogPlace.AREA_DISCARD, -1, 0, LogPlace.AREA_DECK))


func test_cards_under_a_zone_card_returned_to_the_hand() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "UNDER")}}})
	state.players[0].push_zone_card(3, Cards.battle(1, 5000, "TOP"))
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.log_places.setup(state)
	handler.return_cards_under_top_to_hand(state.players[0], 3)
	var token: Dictionary = _tokens.filter(func(t: Dictionary) -> bool:
			return str(t.get("type", "")).begins_with("effect_added_card"))[0]
	var field := "card_id" if token.has("card_id") else "card_ids"
	var place: Variant = (token[LogPlace.KEY_PLACES] as Dictionary)[field]
	if typeof(place) == TYPE_ARRAY:
		place = (place as Array)[0]
	assert_dict(place).is_equal(_moved(0, LogPlace.AREA_ZONE, 3, 0, LogPlace.AREA_HAND))
