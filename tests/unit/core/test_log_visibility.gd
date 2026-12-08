extends GdUnitTestSuite

## Log visibility (GLOSSARY "Log entry"; hunterdurbin/godzilla-sim-issue-tracker#123
## rows 16–18, #126): an entry names a card that left or entered a public
## area, or that an effect revealed. A card moving from one hidden area to
## another unrevealed is only counted, for both seats including its owner.
## The emitting primitive decides; card scripts only express "reveal".

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const LogTokens := preload("res://tests/fixtures/log_tokens.gd")


var _logs: Array[Dictionary] = []


func _session(state: GameState, input: ScriptedPlayerInput = null) -> EffectHandler:
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
	_logs = []
	handler.log_message.connect(func(token: Dictionary) -> void: _logs.append(token))
	return handler


func _entries() -> Array:
	return LogTokens.entries(_logs)


func _only(type: String) -> Dictionary:
	var hits := _entries().filter(func(t: Dictionary) -> bool: return t.get("type") == type)
	assert_int(hits.size()).is_equal(1)
	return hits[0] if not hits.is_empty() else {}


func _any_card(_card: Dictionary) -> bool:
	return true


func _one_card() -> String:
	return String(TranslationServer.translate("STR_LOG_HIDDEN_CARD_ONE"))


# --- Deck → hand ----------------------------------------------------------


func test_deck_search_added_to_hand_is_counted_for_both_seats() -> void:
	var found := Cards.battle(3, 3000, "EBP04-072")
	var state := States.make_state({"p0": {"main_deck": [found, Cards.battle(1, 1000, "X")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [found]}
	var handler := _session(state, input)

	var card: Dictionary = await handler.search_deck(0, _any_card, "")
	handler.add_card_to_hand(0, card)

	var token := _only("effect_added_card_to_hand")
	assert_bool(token.get("hidden", false)).is_true()
	# Both seats read the same count; neither names the card.
	for seat in [0, 1]:
		var text := GameLog.render(token, seat)
		assert_str(text).contains(_one_card())
		assert_str(text).not_contains("EBP04-072")


func test_deck_search_revealed_then_added_to_hand_is_named() -> void:
	var found := Cards.battle(3, 3000, "EBP03-070")
	var state := States.make_state({"p0": {"main_deck": [found, Cards.battle(1, 1000, "X")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [found]}
	var handler := _session(state, input)

	var card: Dictionary = await handler.search_deck(0, _any_card, "")
	handler.reveal([card])
	handler.add_card_to_hand(0, card)

	var token := _only("effect_added_card_to_hand")
	assert_bool(token.has(GameLog.KEY_HIDDEN)).is_false()
	assert_str(GameLog.render(token, 1)).contains("[url=EBP03-070]")


func test_revealed_deck_top_added_to_hand_is_named() -> void:
	var state := States.make_state({"p0": {"main_deck": [Cards.battle(1, 1000, "A"), Cards.battle(1, 1000, "B")]}})
	var handler := _session(state)

	var revealed := handler.take_deck_top(0, 2)
	handler.add_cards_to_hand(0, revealed)

	var token := _only("effect_added_cards_to_hand")
	assert_array(token.get("card_ids")).is_equal(["A", "B"])
	assert_bool(token.has(GameLog.KEY_HIDDEN_IDS)).is_false()


func test_cards_under_a_zone_card_returned_to_hand_are_named() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 1000, "UNDER")}}})
	var p0 := state.players[0]
	p0.push_zone_card(3, Cards.battle(5, 5000, "TOP"))
	var handler := _session(state)

	handler.return_cards_under_top_to_hand(p0, 3)

	var token := _only("effect_added_cards_to_hand")
	assert_array(token.get("card_ids")).is_equal(["UNDER"])
	assert_bool(token.has(GameLog.KEY_HIDDEN_IDS)).is_false()


func test_some_unrevealed_cards_in_one_add_are_counted_together() -> void:
	var a := Cards.battle(1, 1000, "A")
	var b := Cards.battle(1, 1000, "B")
	var c := Cards.battle(1, 1000, "C")
	var state := States.make_state()
	var handler := _session(state)

	handler.reveal([a])
	handler.add_cards_to_hand(0, [a, b, c] as Array[Dictionary])

	var token := _only("effect_added_cards_to_hand")
	assert_array(token.get("card_ids")).is_equal(["A"])
	assert_array(token.get(GameLog.KEY_HIDDEN_IDS)).is_equal(["B", "C"])
	var text := GameLog.render_plain(token, 0)
	assert_str(text).contains("2 cards")
	assert_str(text).not_contains("❰B❱")


# --- Hand → deck ------------------------------------------------------------


func test_hand_card_put_on_top_of_deck_is_counted() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "SECRET")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [0]}
	var handler := _session(state, input)

	var card: Dictionary = await handler.take_hand_card(0, _any_card, "")
	handler.put_card_on_top_of_deck(0, card)

	var token := _only("effect_put_card_on_top_of_deck")
	assert_bool(token.get(GameLog.KEY_HIDDEN, false)).is_true()
	assert_str(GameLog.render_plain(token, 0)).contains("1 card")


func test_discard_card_put_on_top_of_deck_is_named() -> void:
	var gone := Cards.battle(1, 1000, "GONE")
	var state := States.make_state()
	state.players[0].add_cards_to_discard([gone])
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [gone]}
	var handler := _session(state, input)

	var card: Dictionary = await handler.search_discard(0, _any_card, "")
	handler.put_card_on_top_of_deck(0, card)

	assert_bool(_only("effect_put_card_on_top_of_deck").has(GameLog.KEY_HIDDEN)).is_false()


func test_hand_card_put_on_bottom_of_deck_is_counted_unless_revealed() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "H1"), Cards.battle(1, 1000, "H2")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [0, 0]}
	var handler := _session(state, input)

	var quiet: Dictionary = await handler.take_hand_card(0, _any_card, "")
	handler.put_card_on_bottom_of_deck(0, quiet)
	var shown: Dictionary = await handler.take_hand_card(0, _any_card, "")
	handler.reveal([shown])
	handler.put_card_on_bottom_of_deck(0, shown)

	var tokens := _entries().filter(func(t: Dictionary) -> bool: return t.get("type") == "effect_put_card_on_bottom_of_deck")
	assert_bool(tokens[0].get(GameLog.KEY_HIDDEN, false)).is_true()
	assert_bool(tokens[1].has(GameLog.KEY_HIDDEN)).is_false()
	assert_str(GameLog.render(tokens[1], 1)).contains("[url=H2]")


func test_hand_shuffled_into_deck_is_counted() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "H1"), Cards.battle(1, 1000, "H2")]}})
	var handler := _session(state)

	handler.shuffle_hand_into_deck(0)

	var token := _only("effect_shuffled_hand_into_deck")
	assert_int(int(token.get("count"))).is_equal(2)
	assert_str(str(token)).not_contains("H1")


# --- Public areas -------------------------------------------------------------


func test_hand_card_discarded_is_named() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "TOSSED")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [0]}
	var handler := _session(state, input)
	var source := Cards.battle(2, 2000, "SRC")

	# An effect's discard is logged inside its resolution.
	await handler.check_timing.run_effect(0, source, func() -> void:
		await handler.select_hand_card(0, _any_card, ""))

	var token := _only("effect_discarded_cards")
	assert_array(token.get("card_ids")).is_equal(["TOSSED"])
	assert_str(GameLog.render(token, 1)).contains("[url=TOSSED]")


func test_monster_deck_card_placed_under_the_monster_is_named() -> void:
	# Under the monster card is the invading monster zone, a public area.
	var rank3 := Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "MD-3")
	var state := States.make_state({"p0": {"monster_deck": [rank3]}})
	var handler := _session(state)

	handler.place_cards_under_monster(0, [rank3] as Array[Dictionary])

	var token := _only("effect_placed_under_monster")
	assert_array(token.get("card_ids")).is_equal(["MD-3"])
	assert_bool(token.has(GameLog.KEY_HIDDEN)).is_false()


# --- How long a reveal lasts (5.10.1.1) ------------------------------------------


func test_a_revealed_card_that_moved_on_is_counted_next_time() -> void:
	var card := Cards.battle(1, 1000, "SEEN")
	var state := States.make_state({"p0": {"main_deck": [card]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [0]}
	var handler := _session(state, input)

	handler.add_cards_to_hand(0, handler.take_deck_top(0, 1))
	var back: Dictionary = await handler.take_hand_card(0, _any_card, "")
	handler.put_card_on_top_of_deck(0, back)

	assert_bool(_only("effect_put_card_on_top_of_deck").get(GameLog.KEY_HIDDEN, false)).is_true()


func test_a_reveal_ends_with_the_resolution_that_made_it() -> void:
	var card := Cards.battle(1, 1000, "SEEN")
	var state := States.make_state()
	var handler := _session(state)
	var source := Cards.battle(2, 2000, "SRC")

	var eid := handler.check_timing.open_ability_entry(0, source, "on_enter")
	handler.reveal([card])
	handler.check_timing.close_ability_entry(eid)
	handler.add_card_to_hand(0, card)

	assert_bool(_only("effect_added_card_to_hand").get(GameLog.KEY_HIDDEN, false)).is_true()


# --- Replays and the wire (rows 17–18) ------------------------------------------


func test_a_replay_names_a_hidden_card_as_a_hidden_chip() -> void:
	var token := GameLog.effect_added_card_to_hand(1, "SRC", "EBP04-072_1_2", true)

	var replay_text := GameLog.render(token, GameLog.NO_VIEWER, true)

	assert_str(replay_text).contains("[url=%sEBP04-072_1_2]" % GameLog.HIDDEN_META_PREFIX)
	assert_str(GameLog.render(token, GameLog.NO_VIEWER)).not_contains("EBP04-072")


func test_broadcast_copy_blanks_hidden_ids_and_keeps_the_count() -> void:
	var single := GameLog.effect_added_card_to_hand(1, "SRC", "EBP04-072_1_2", true)
	var multi := GameLog.effect_added_cards_to_hand(1, "SRC", [Cards.battle(1, 1000, "SHOWN")] as Array[Dictionary],
			[Cards.battle(1, 1000, "Q1"), Cards.battle(1, 1000, "Q2")] as Array[Dictionary])
	var public := GameLog.effect_returned_card_to_hand(1, "SRC", "BACK")

	assert_str(str(GameLog.for_broadcast(single).get("card_id"))).is_empty()
	assert_array(GameLog.for_broadcast(multi).get(GameLog.KEY_HIDDEN_IDS)).is_equal(["", ""])
	assert_array(GameLog.for_broadcast(multi).get("card_ids")).is_equal(["SHOWN"])
	assert_dict(GameLog.for_broadcast(public)).is_equal(public)
	# The originals (the host's log and replay recorder) keep the ids.
	assert_str(str(single.get("card_id"))).is_equal("EBP04-072_1_2")
	assert_array(multi.get(GameLog.KEY_HIDDEN_IDS)).is_equal(["Q1", "Q2"])
	# A stripped hidden card still renders as a count, even in a replay.
	assert_str(GameLog.render_plain(GameLog.for_broadcast(multi), 0, true)).contains("2 cards")
