extends GdUnitTestSuite

## Log coverage (hunterdurbin/godzilla-sim-issue-tracker#127; hunterdurbin/godzilla-sim-issue-tracker#123 row 20):
## every game event writes its line at the engine level — the primitive,
## resolver or TurnManager step that does it — never in a card script. One
## test per line, driven through the primitive that owns it; tokens are read
## off EffectHandler / TurnManager log_message as every listener sees them.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const LogTokens := preload("res://tests/fixtures/log_tokens.gd")

const PATH_COST := "test://log_coverage_cost"
const PATH_REVENGE := "test://log_coverage_revenge"
const PATH_INVADE_MILL := "test://log_coverage_invade_mill"


## A battle card whose optional play cost is always declined (its rank
## decides whether the play still goes ahead).
class DeclinedCost:
	extends CardEffect

	func apply_play_cost(_ctx: EffectContext, _zone_index: int) -> bool:
		return false


## "<Revenge> (does nothing)": its resolution has no line of its own.
class QuietRevenge:
	extends CardEffect

	func on_revenge(_ctx: EffectContext) -> void:
		pass


## A monster whose invasion cost may be paid by milling 1 (EBP03-004).
class MillInvasionCost:
	extends CardEffect

	func can_replace_invasion_cost(_ctx: EffectContext) -> bool:
		return true


var _tokens: Array[Dictionary] = []


func _session(state: GameState, input: ScriptedPlayerInput = null) -> Dictionary:
	var session := States.make_session(state, input)
	_tokens = []
	(session["effect_handler"] as EffectHandler).log_message.connect(
			func(t: Dictionary) -> void: _tokens.append(t))
	return session


func _turn_manager(state: GameState, input: ScriptedPlayerInput = null) -> TurnManager:
	var tm := States.make_turn_manager(state, input if input else ScriptedPlayerInput.new())
	_tokens = []
	tm.log_message.connect(func(t: Dictionary) -> void: _tokens.append(t))
	tm.effect_handler.log_message.connect(func(t: Dictionary) -> void: _tokens.append(t))
	return tm


func _of(type: String) -> Array:
	return LogTokens.entries(_tokens).filter(func(t: Dictionary) -> bool: return t.get("type") == type)


func _deck(n: int, prefix: String = "DECK") -> Array:
	var deck: Array = []
	for i in range(n):
		deck.append(Cards.battle(1, 5000, "%s-%d" % [prefix, i]))
	return deck


func _with_script(card: Dictionary, path: String) -> Dictionary:
	card["effect_script"] = path
	return card


# --- Moved into the engine (were built from GameEvents by the board) -------

func test_a_crush_is_logged_by_the_destroy_operation() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Cards.battle(1, 5000, "V")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.destruction.destroy(state.players[0], 2, DestructionEngine.Cause.CRUSH)
	assert_array(_of("battle_card_crushed")).contains_exactly([GameLog.battle_card_crushed("V", 0, 2)])


func test_the_counter_writes_its_own_line() -> void:
	# No battle cards against a threat: the counter fails.
	var state := States.make_state({"current_player_id": 0, "p1": {"current_monster": Cards.monster(1, 9000)}})
	var session := _session(state)
	await (session["action_handler"] as ActionHandler).resolve_counter(state)
	assert_array(_of("counter_failed")).contains_exactly([GameLog.counter_failed(0, 0, 9000)])


func test_a_reshuffle_is_logged_with_its_cards() -> void:
	# Drawing from an empty deck reshuffles the discard pile first.
	var state := States.make_state()
	var handler: EffectHandler = _session(state)["effect_handler"]
	state.players[0].add_to_discard(Cards.battle(1, 5000, "D1"))
	handler.draw_cards(0, 1)
	assert_array(_of("effect_shuffled_discard_into_deck")).contains_exactly(
			[GameLog.effect_shuffled_discard_into_deck(0, ["D1"])])


func test_a_restored_match_still_logs_reshuffles() -> void:
	# setup_from_save replaces the PlayerStates EffectHandler.setup watched.
	var state := States.make_state()
	var handler: EffectHandler = _session(state)["effect_handler"]
	state.players[0] = PlayerState.new(0)
	handler.mover.watch_players()
	state.players[0].add_to_discard(Cards.battle(1, 5000, "D1"))
	handler.draw_cards(0, 1)
	assert_int(_of("effect_shuffled_discard_into_deck").size()).is_equal(1)


# --- Draws -----------------------------------------------------------------

func test_an_effect_draw_is_logged_as_a_count() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(3)}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.draw_cards(0, 2)
	assert_array(_of("cards_drawn")).contains_exactly([GameLog.cards_drawn(0, 2)])


func test_the_start_and_end_phase_draws_are_logged() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(8)}})
	var action_handler: ActionHandler = _session(state)["action_handler"]
	action_handler.execute_start_phase_draw(state)
	action_handler.execute_end_phase_draw(state)
	assert_array(_of("cards_drawn")).contains_exactly([GameLog.cards_drawn(0, 1), GameLog.cards_drawn(0, 4)])


# --- Monster and Rage --------------------------------------------------------

func test_a_three_step_advance_is_one_entry_that_keeps_its_steps() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#123 row 24: one entry per move,
	# every step kept in the token.
	var state := States.make_state()
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.monster_mover.advance(0, 3, false)
	handler.monster_mover.teleport(0, 7)
	handler.monster_mover.retreat_to_zone(0, 5)
	assert_array(_of("monster_moved")).contains_exactly([
			GameLog.monster_moved(0, 1, 4, [[1, 2], [2, 3], [3, 4]]),
			GameLog.monster_moved(0, 4, 7),
			GameLog.monster_moved(0, 7, 5, [[7, 6], [6, 5]])])
	assert_str(GameLog.render_plain(_of("monster_moved")[0], 0)).is_equal(
			"You: monster moved from Zone 1 to Zone 4 (3 steps)")


func test_two_moves_by_one_ability_stay_two_entries() -> void:
	var state := States.make_state()
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.monster_mover.advance(0, 1, false)
	handler.monster_mover.advance(0, 1, false)
	assert_array(_of("monster_moved")).contains_exactly([GameLog.monster_moved(0, 1, 2),
			GameLog.monster_moved(0, 2, 3)])


func test_a_crush_between_steps_splits_the_move_in_log_order() -> void:
	# The crush at zone 2 is an interrupt rule action (11.1.2.1): it is logged
	# when it happens, so the steps either side of it are not consecutive.
	var state := States.make_state({"p0": {"zone_cards": {1: Cards.battle(1, 5000, "V")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.monster_mover.advance(0, 3, false)
	var types: Array = LogTokens.entries(_tokens).map(func(t: Dictionary) -> String: return str(t["type"]))
	assert_array(types).contains_exactly(["monster_moved", "battle_card_crushed", "monster_moved"])
	assert_array(_of("monster_moved")).contains_exactly([GameLog.monster_moved(0, 1, 2),
			GameLog.monster_moved(0, 2, 4, [[2, 3], [3, 4]])])
	var eids: Array = _tokens.map(func(t: Dictionary) -> int: return int(t[CauseScope.KEY_EID]))
	var sorted := eids.duplicate()
	sorted.sort()
	assert_array(eids).is_equal(sorted)


func test_a_rage_decrease_is_logged_reset_included() -> void:
	var state := States.make_state({"p0": {"rage": 5}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.rage_mover.decrease(0, 2)
	await handler.rage_mover.reset(0)
	assert_array(_of("rage_reduced")).contains_exactly([GameLog.rage_reduced(0, 2, 3), GameLog.rage_reduced(0, 3, 0)])


func test_a_monster_deck_play_is_logged() -> void:
	var next := Cards.monster(2, 6000, [CardEnums.CardTrait.GODZILLA], "MON-2")
	var state := States.make_state({"p0": {"monster_deck": [next]}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.enter_zone.play_monster(0, next, EnterZone.MonsterSource.MONSTER_DECK)
	assert_array(_of("monster_deck_played")).contains_exactly([GameLog.monster_deck_played(0, "MON-2")])


# --- Strategy cards ----------------------------------------------------------

func test_the_start_phase_strategy_discard_is_logged() -> void:
	var state := States.make_state({"turn_number": 3, "p0": {"strategy_zones": [Cards.strategy(1, "S1")]}})
	var action_handler: ActionHandler = _session(state)["action_handler"]
	state.players[0].strategy_zone_turn_placed[0] = 1
	await action_handler.execute_start_phase_discard(state)
	assert_array(_of("strategy_left")).contains_exactly([GameLog.strategy_left(0, "S1")])


func test_a_strategy_moved_under_a_zone_card_is_logged() -> void:
	var state := States.make_state({"p0": {"strategy_zones": [Cards.strategy(1, "S1")],
			"zone_cards": {3: Cards.battle(1, 5000, "B")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.mover.move_strategy_card_under_zone(state.players[0], 0, 3)
	assert_array(_of("strategy_left")).contains_exactly([GameLog.strategy_left(0, "S1", 3)])


# --- Zone cards --------------------------------------------------------------

func test_zone_moves_are_logged() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Cards.battle(1, 5000, "A"),
			4: Cards.battle(1, 5000, "B"), 6: Cards.battle(1, 5000, "C")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	var player := state.players[0]
	handler.mover.move_zone_stack(player, 2, 3)
	handler.mover.swap_zones(player, 3, 4)
	handler.mover.move_zone_card_under_zone(player, 6, 3)
	assert_array(_of("zone_card_moved")).contains_exactly([
		GameLog.zone_card_moved(0, "A", 2, 3),
		GameLog.zone_card_moved(0, "A", 3, 4),
		GameLog.zone_card_moved(0, "B", 4, 3),
		GameLog.zone_card_moved(0, "C", 6, 3, true),
	])


func test_a_card_placed_under_a_zone_card_is_logged() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "B")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	var under := Cards.battle(1, 5000, "U")
	state.players[0].add_to_discard(under)
	handler.mover.place_card_under_zone(state.players[0], under, 3)
	assert_array(_of("placed_under_zone")).contains_exactly([GameLog.placed_under_zone(0, "U", 3)])


func test_a_zone_card_sent_to_the_deck_bottom_is_named() -> void:
	var card := Cards.battle(1, 5000, "B")
	var state := States.make_state({"p0": {"zone_cards": {3: card}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.mover.move_zone_card_to_deck_bottom(state.players[0], card)
	assert_array(_of("effect_put_card_on_bottom_of_deck")).contains_exactly(
			[GameLog.effect_put_card_on_bottom_of_deck(0, "", "B")])


func test_an_illegal_card_on_a_zone_is_logged() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.strategy(1, "S1")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.check_timing.perform_rule_actions()
	assert_array(_of("illegal_card_discarded")).contains_exactly([GameLog.illegal_card_discarded(0, "S1", 3)])


func test_effect_plays_from_the_deck_and_discard_are_logged() -> void:
	var state := States.make_state()
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.mover.play_battle_card_from_deck(0, Cards.battle(1, 5000, "FROM-DECK"), 3)
	var from_discard := Cards.battle(1, 5000, "FROM-DISCARD")
	state.players[0].add_to_discard(from_discard)
	handler.mover.play_from_discard(0, from_discard, 4)
	assert_array(_of("effect_played_card")).contains_exactly([
		GameLog.effect_played_card(0, "", "FROM-DECK", 3),
		GameLog.effect_played_card(0, "", "FROM-DISCARD", 4),
	])


# --- Deck --------------------------------------------------------------------

func test_cards_shuffled_into_the_deck_are_counted_unless_revealed() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(4)}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	var revealed := handler.mover.take_deck_top(0, 1)
	var hidden: Array[Dictionary] = [state.players[0].remove_deck_card_at(0)]
	handler.mover.shuffle_cards_into_deck(0, revealed + hidden)
	assert_array(_of("effect_shuffled_cards_into_deck")).contains_exactly(
			[GameLog.effect_shuffled_cards_into_deck(0, "", revealed, hidden)])
	# No cards, only the shuffle's line.
	handler.mover.shuffle_cards_into_deck(0, [] as Array[Dictionary])
	assert_int(_of("effect_shuffled_cards_into_deck").size()).is_equal(1)
	assert_array(_of("deck_shuffled")).contains_exactly([GameLog.deck_shuffled(0), GameLog.deck_shuffled(0)])


# --- Actions and turn flow ---------------------------------------------------

func test_a_cancelled_play_is_logged() -> void:
	# Rank 3 against the opponent's zone 1: declined, the play cannot go
	# ahead without the cost (hunterdurbin/godzilla-sim-issue-tracker#333).
	var card := _with_script(Cards.battle(3, 5000, "COST"), PATH_COST)
	var state := States.make_state({"p0": {"hand": [card]}})
	var session := _session(state)
	(session["effect_handler"] as EffectHandler).registry.register_for_test(PATH_COST, DeclinedCost.new(),
			["apply_play_cost"])
	await (session["action_handler"] as ActionHandler).execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 3}, state)
	assert_array(_of("play_cancelled")).contains_exactly([GameLog.play_cancelled(0)])
	assert_int(_of("played_battle").size()).is_equal(0)


func test_an_invasion_cost_milled_names_the_milled_card_not_the_hand_card() -> void:
	var monster := _with_script(Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "MILLER"), PATH_INVADE_MILL)
	var state := States.make_state({"p0": {"current_monster": monster, "hand": [Cards.battle(1, 5000, "HAND", [], 1)],
			"main_deck": _deck(2, "TOP")}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0]} # mill instead of discarding
	var session := _session(state, input)
	(session["effect_handler"] as EffectHandler).registry.register_for_test(PATH_INVADE_MILL, MillInvasionCost.new(),
			["can_replace_invasion_cost"])
	await (session["action_handler"] as ActionHandler).execute(CardEnums.ActionType.INVADE, {"hand_index": 0}, state)
	assert_array(_of("invaded")).contains_exactly([GameLog.invaded(0, "TOP-0", false, true)])


func test_the_end_of_a_turn_is_logged_at_turn_level() -> void:
	var state := States.make_state({"current_player_id": 0, "turn_number": 0, "p0": {"main_deck": _deck(8)},
			"p1": {"main_deck": _deck(8, "P1")}})
	var tm := _turn_manager(state)
	tm.start_game(0)
	await tm.submit_action(CardEnums.ActionType.PASS)
	var ends := _tokens.filter(func(t: Dictionary) -> bool: return t.get("type") == "turn_end")
	assert_int(ends.size()).is_equal(1)
	assert_bool((ends[0] as Dictionary).has(CauseScope.KEY_CAUSE)).is_false()
	assert_int(int(ends[0]["turn"])).is_equal(1)
	assert_int(int(ends[0]["player_id"])).is_equal(0)
	# It closes turn 1, before turn 2 starts.
	var types: Array = _tokens.map(func(t: Dictionary) -> String: return str(t.get("type", "")))
	assert_int(types.find("turn_end")).is_less(types.rfind("turn_start"))
	tm.teardown()


# --- Duplicates removed ------------------------------------------------------

func test_revenge_writes_no_line_besides_its_resolution_entry() -> void:
	# The <Revenge> label is on the ability resolution entry; an empty one
	# reads "no effect" (hunterdurbin/godzilla-sim-issue-tracker#123 row 4).
	var victim := _with_script(Cards.battle(1, 5000, "V"), PATH_REVENGE)
	var state := States.make_state({"p1": {"zone_cards": {2: victim}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.registry.register_for_test(PATH_REVENGE, QuietRevenge.new(), ["on_revenge"])
	handler.destruction.destroy(state.players[1], 2, DestructionEngine.Cause.CRUSH)
	await handler.check_timing.resolve()
	var types: Array = _tokens.map(func(t: Dictionary) -> String: return str(t.get("type", "")))
	assert_bool(types.has("revenge_triggered")).is_false()
	var entry: Dictionary = _tokens.filter(func(t: Dictionary) -> bool: return t.get("type") == "ability_resolved")[0]
	assert_str(str(entry["ability"])).is_equal("on_revenge")
	assert_str(str(entry.get(CauseScope.KEY_RESULT, ""))).is_equal(CauseScope.RESULT_NO_EFFECT)


# --- Rule actions and value changes ------------------------------------------

func test_an_effect_play_is_logged_before_its_overload() -> void:
	# The play's line first, the Overload under it (hunterdurbin/godzilla-sim-issue-tracker#136).
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "OLD")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.mover.play_battle_card_from_deck(0, Cards.battle(1, 5000, "NEW"), 3)
	var types: Array = LogTokens.entries(_tokens).map(func(t: Dictionary) -> String: return str(t["type"]))
	assert_array(_of("battle_card_overloaded")).contains_exactly([GameLog.battle_card_overloaded("OLD", 0, 3)])
	assert_int(types.find("effect_played_card")).is_less(types.find("battle_card_overloaded"))


func test_the_end_phase_burst_discard_is_logged() -> void:
	var under := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "UNDER")
	var burst := Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "BURST")
	var state := States.make_state({"p0": {"current_monster": burst}})
	var action_handler: ActionHandler = _session(state)["action_handler"]
	var player := state.players[0]
	player.push_under_monster(under)
	player.burst_monster = burst
	player.pre_burst_monster = under
	await action_handler.execute_end_phase_burst_discard(state)
	assert_array(_of("burst_discarded")).contains_exactly([GameLog.burst_discarded(0, "BURST")])


func test_a_doubled_counter_power_is_logged_per_card() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 4000, "B")}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.value_change.double_counter_power_for_turn(0, [3, 4] as Array[int], {"id": "SRC"}, 0)
	assert_array(_of("counter_power_increased")).contains_exactly([GameLog.counter_power_increased(0, "B", 3, 4000)])


## "<Destroy> replacement: to the deck bottom instead."
class ReplaceDestroy:
	extends CardEffect

	func on_would_be_destroyed(_ctx: EffectContext) -> bool:
		return true


func test_a_replaced_destroy_says_so_and_is_not_a_destroy() -> void:
	var card := _with_script(Cards.battle(1, 5000, "R"), "test://log_coverage_replace")
	var state := States.make_state({"p1": {"zone_cards": {2: card}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.registry.register_for_test("test://log_coverage_replace", ReplaceDestroy.new(), ["on_would_be_destroyed"])
	await handler.check_timing.run_effect(0, {"id": "SRC"}, func() -> void:
		await handler.destroy_zones(state.players[1], [2] as Array[int]))
	# hunterdurbin/godzilla-sim-issue-tracker#123 row 28: "would be destroyed",
	# then the replacement naming the card whose effect applied.
	var would: Array = _of("would_be_destroyed")
	assert_int(would.size()).is_equal(1)
	assert_str(GameLog.render_plain(would[0], 0)).is_equal("‹R› in Player 2's Zone 3 would be destroyed")
	var replaced: Array = _of("destroy_replacement")
	assert_int(replaced.size()).is_equal(1)
	assert_str(str(replaced[0]["replacer_id"])).is_equal("R")
	var raw := _tokens.filter(func(t: Dictionary) -> bool:
			return str(t.get("type", "")) in ["would_be_destroyed", "destroy_replacement"])
	assert_int(raw.size()).is_equal(2)
	if raw.size() != 2:
		return
	assert_int(int(raw[1].get("cause", -1))).is_equal(int(raw[0].get("eid", -2)))
	assert_int(_of("effect_destroyed_card").size()).is_equal(0)


func test_the_cards_under_a_card_sent_to_the_deck_are_named_as_discarded() -> void:
	var top := Cards.battle(1, 5000, "TOP")
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "UNDER")}}})
	state.players[0].push_zone_card(3, top)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.mover.move_zone_card_to_deck_bottom(state.players[0], top)
	var discarded := _of("effect_discarded_cards")
	assert_int(discarded.size()).is_equal(1)
	assert_array(discarded[0]["card_ids"]).contains_exactly(["UNDER"])


func test_cards_under_a_card_sent_to_the_deck_leave_banished_tokens_out() -> void:
	# A token under it is banished (9.1.4.2), not sent to the discard pile.
	var token := Cards.battle(1, 1000, "TOKEN", [CardEnums.CardTrait.TOKEN])
	var state := States.make_state({"p0": {"zone_cards": {3: token}}})
	state.players[0].push_zone_card(3, Cards.battle(1, 5000, "UNDER"))
	var top := Cards.battle(1, 5000, "TOP")
	state.players[0].push_zone_card(3, top)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.mover.move_zone_card_to_deck_bottom(state.players[0], top)
	var discarded := _of("effect_discarded_cards")
	assert_int(discarded.size()).is_equal(1)
	assert_array(discarded[0]["card_ids"]).contains_exactly(["UNDER"])


func test_only_a_banished_token_under_a_card_writes_no_discard_line() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 1000, "TOKEN",
			[CardEnums.CardTrait.TOKEN])}}})
	var top := Cards.battle(1, 5000, "TOP")
	state.players[0].push_zone_card(3, top)
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.mover.move_zone_card_to_deck_bottom(state.players[0], top)
	assert_int(_of("effect_discarded_cards").size()).is_equal(0)


## A Burst monster with no ability of its own at the end-phase discard.
class PlainBurst:
	extends CardEffect

	func get_burst_rank() -> int:
		return 3


func test_a_burst_discard_without_an_ability_writes_no_ability_entry() -> void:
	var under := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "UNDER")
	var burst := _with_script(Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "BURST"), "test://log_plain_burst")
	var state := States.make_state({"p0": {"current_monster": burst}})
	var session := _session(state)
	(session["effect_handler"] as EffectHandler).registry.register_for_test("test://log_plain_burst",
			PlainBurst.new(), ["get_burst_rank"])
	var player := state.players[0]
	player.push_under_monster(under)
	player.burst_monster = burst
	player.pre_burst_monster = under
	await (session["action_handler"] as ActionHandler).execute_end_phase_burst_discard(state)
	assert_int(_tokens.filter(func(t: Dictionary) -> bool: return t.get("type") == "ability_resolved").size()) \
			.is_equal(0)


## "When your Rage would be set to 0, if <condition>, …": the condition
## is not met, so nothing replaces the reset.
class UnmetRageReset:
	extends CardEffect

	func on_rage_reset(_ctx: EffectContext) -> int:
		return 0


func test_a_rage_reset_replacement_that_does_not_apply_writes_no_ability_entry() -> void:
	var card := _with_script(Cards.battle(1, 5000, "KEEPER"), "test://log_unmet_rage_reset")
	var state := States.make_state({"p0": {"zone_cards": {2: card}}})
	var handler: EffectHandler = _session(state)["effect_handler"]
	handler.registry.register_for_test("test://log_unmet_rage_reset", UnmetRageReset.new(), ["on_rage_reset"])
	assert_int(await handler.dispatcher.apply_rage_reset(0)).is_equal(0)
	assert_int(_tokens.filter(func(t: Dictionary) -> bool: return t.get("type") == "ability_resolved").size()) \
			.is_equal(0)


func test_a_step_2_invasion_paid_by_milling_keeps_its_step_2_icon() -> void:
	var line := GameLog.render(GameLog.invaded(0, "X", true, true), 0)
	assert_str(line).contains("Step2.png")
	assert_str(GameLog.render_plain(GameLog.invaded(0, "X", true, true), 0)).contains("milled")


func test_a_strategy_an_effect_plays_does_not_open_the_armed_action() -> void:
	# An effect's strategy play before the action's own line (a cost) is
	# not the action: the action's line still opens its scope.
	var scope := CauseScope.new()
	scope.begin_action()
	var by_effect := GameLog.played_strategy(0, "S", false, true)
	scope.on_entry(by_effect)
	var play := GameLog.played_battle(0, "B", 2)
	scope.on_entry(play)
	assert_int(scope.current_cause()).is_equal(int(play[CauseScope.KEY_EID]))
	assert_int(GameLog.kind_of(by_effect)).is_equal(GameLog.Kind.MOVE)
	assert_int(GameLog.kind_of(GameLog.played_strategy(0, "S"))).is_equal(GameLog.Kind.ACTION)
