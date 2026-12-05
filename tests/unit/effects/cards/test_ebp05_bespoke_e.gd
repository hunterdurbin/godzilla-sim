extends GdUnitTestSuite

## Tier C bespoke tests for the EBP05 batch-2 one-shot strategy cards
## scripted by hunterdurbin/godzilla-sim-issue-tracker#68 (classification.md
## § EBP05) and the engine primitives they added: "returns all cards in
## their hand to their deck and shuffles it" (EffectHandler.
## shuffle_hand_into_deck) and rule 5.19.2 "reduce by half" for a card
## (EffectHandler.reduce_rage_by_half).
## No official EBP05 rulings exist yet (qa.txt / qa-ja.txt have none);
## decisions cite hunterdurbin/godzilla-sim-issue-tracker#65.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for c in cards:
		out.append(str(c.get("id", "")))
	return out


func _handler(state: GameState, input: PlayerInput = null) -> EffectHandler:
	return States.make_session(state, input)["effect_handler"]


func _play(handler: EffectHandler, card: Dictionary, pid: int = 0) -> void:
	handler.play_strategy_from_effect(pid, card)
	await handler.check_timing.resolve()


func _occupied(player: PlayerState) -> Array[int]:
	var out: Array[int] = []
	for i in range(8):
		if player.zone_has_cards(i):
			out.append(i)
	return out


func _with_trait(card: Dictionary, trait_id: int) -> Dictionary:
	card["traits"] = [trait_id]
	return card


func _deck(count: int, prefix: String = "D") -> Array:
	var deck: Array = []
	for i in range(count):
		deck.append(Cards.battle(1, 1000, "%s%d" % [prefix, i]))
	return deck


# --- EBP05-062: Gravity Beam — halve the opponent's Rage, rounding up
# --- (rule 5.19.2 "reduce by half", hunterdurbin/godzilla-sim-issue-tracker#65 row 11) ---


func test_ebp05_062_halves_the_opponents_rage_rounding_up() -> void:
	# The card's own examples: 8 becomes 4, and 3 becomes 2.
	for case: Array in [[8, 4], [3, 2], [1, 1], [0, 0]]:
		var beam := Real.instance("EBP05-062")
		var state := States.make_state({"p0": {"hand": [beam]}, "p1": {"rage": case[0]}})
		var handler := _handler(state)

		await _play(handler, beam)

		assert_int(state.players[1].rage) \
			.override_failure_message("%d Rage halved" % case[0]).is_equal(case[1])


func test_ebp05_062_leaves_your_own_rage_alone() -> void:
	var beam := Real.instance("EBP05-062")
	var state := States.make_state({"p0": {"hand": [beam], "rage": 6}, "p1": {"rage": 6}})
	var handler := _handler(state)

	await _play(handler, beam)

	assert_int(state.players[0].rage).is_equal(6)


func test_ebp05_062_stops_at_the_rage_floor() -> void:
	# 5.19.2.1: EBP05-005's <Dominate> Rage floor of 3 (its opponent's turn)
	# stops 4 → 2 at 3.
	var beam := Real.instance("EBP05-062")
	var state := States.make_state({"p0": {"hand": [beam], "monster_zone": 1},
		"p1": {"rage": 4, "monster_zone": 2, "current_monster": Real.instance("EBP05-005")}})
	var handler := _handler(state)

	await _play(handler, beam)

	assert_int(state.players[1].rage).is_equal(3)


# --- EBP05-063: Destruction Beam — destroy 1 of the opponent's lowest-rank
# --- battle cards ---


func test_ebp05_063_offers_only_the_lowest_rank_cards() -> void:
	var beam := Real.instance("EBP05-063")
	var state := States.make_state({"p0": {"hand": [beam]},
		"p1": {"zone_cards": {1: Cards.battle(3, 1000, "LOW_A"), 2: Cards.battle(5, 1000, "HIGH"),
			4: Cards.battle(3, 1000, "LOW_B")}}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [4]}
	var handler := _handler(state, input)

	await _play(handler, beam)

	var picks := input.calls_of("select_zone")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_array(picks[0]["valid"]).is_equal([1, 4])
	assert_array(_occupied(state.players[1])).is_equal([1, 2])


func test_ebp05_063_destroys_nothing_without_opponent_battle_cards() -> void:
	var beam := Real.instance("EBP05-063")
	var state := States.make_state({"p0": {"hand": [beam], "zone_cards": {2: Cards.battle(1, 1000, "MINE")}}})
	var handler := _handler(state)

	await _play(handler, beam)

	assert_array(_occupied(state.players[0])).is_equal([2])


# --- EBP05-066: Heat Ray — destroy all opponent battle cards in your
# --- monster's column; 2 destroyed → +1 Rage ---


func test_ebp05_066_destroys_the_monster_column_and_gains_rage_for_2() -> void:
	# Your zone 1 faces the opponent's zones 5 and 6.
	var ray := Real.instance("EBP05-066")
	var state := States.make_state({"p0": {"hand": [ray], "monster_zone": 1},
		"p1": {"monster_zone": 3, "zone_cards": {4: Cards.battle(1, 1000, "Z5"),
			5: Cards.battle(1, 1000, "Z6"), 6: Cards.battle(1, 1000, "Z7")}}})
	var handler := _handler(state)

	await _play(handler, ray)

	assert_array(_occupied(state.players[1])).is_equal([6])
	assert_int(state.players[0].rage).is_equal(1)


func test_ebp05_066_one_destroyed_gains_no_rage() -> void:
	var ray := Real.instance("EBP05-066")
	var state := States.make_state({"p0": {"hand": [ray], "monster_zone": 1},
		"p1": {"monster_zone": 3, "zone_cards": {4: Cards.battle(1, 1000, "Z5")}}})
	var handler := _handler(state)

	await _play(handler, ray)

	assert_array(_occupied(state.players[1])).is_empty()
	assert_int(state.players[0].rage).is_equal(0)


func test_ebp05_066_a_replaced_destroy_does_not_count() -> void:
	# EBP05-030 goes to the deck bottom instead: only 1 card is destroyed.
	var ray := Real.instance("EBP05-066")
	var state := States.make_state({"p0": {"hand": [ray], "monster_zone": 1},
		"p1": {"monster_zone": 3, "zone_cards": {4: Cards.battle(1, 1000, "Z5"),
			5: Real.instance("EBP05-030")}}})
	var handler := _handler(state)

	await _play(handler, ray)

	assert_array(_occupied(state.players[1])).is_empty()
	assert_int(state.players[0].rage).is_equal(0)


# --- EBP05-055: Decisive Battle — destroy all opponent battle cards in zones
# --- numbered ≤ your monster's zone; <Dominate> rank −2 from hand ---


func test_ebp05_055_destroys_opponent_cards_up_to_your_monsters_zone() -> void:
	var battle := Real.instance("EBP05-055")
	var state := States.make_state({"p0": {"hand": [battle], "monster_zone": 3},
		"p1": {"monster_zone": 1, "zone_cards": {1: Cards.battle(1, 1000, "Z2"),
			2: Cards.battle(1, 1000, "Z3"), 3: Cards.battle(1, 1000, "Z4"), 7: Cards.battle(1, 1000, "Z8")}}})
	var handler := _handler(state)

	await _play(handler, battle)

	assert_array(_occupied(state.players[1])).is_equal([3, 7])


func test_ebp05_055_dominate_reduces_its_rank_by_2() -> void:
	var battle := Real.instance("EBP05-055")
	var state := States.make_state({"p0": {"hand": [battle], "monster_zone": 4},
		"p1": {"monster_zone": 4}})
	var handler := _handler(state)

	assert_int(handler.queries.get_play_rank_modifier(0, battle)).is_equal(-2)
	state.players[1].monster_zone = 5
	assert_int(handler.queries.get_play_rank_modifier(0, battle)).is_equal(0)


# --- EBP05-056: Uranium Heat Ray — choose 1 of your Rodan battle cards,
# --- destroy all opponent battle cards in its column ---


func test_ebp05_056_destroys_the_opponents_cards_in_the_chosen_rodans_column() -> void:
	# Your zone 2 faces the opponent's zones 4 and 7; your zone 4 faces zone 2.
	var ray := Real.instance("EBP05-056")
	var state := States.make_state({"p0": {"hand": [ray], "monster_zone": 1, "zone_cards": {
			1: _with_trait(Cards.battle(1, 1000, "RODAN_A"), CardEnums.CardTrait.RODAN),
			3: _with_trait(Cards.battle(1, 1000, "RODAN_B"), CardEnums.CardTrait.RODAN),
			4: Cards.battle(1, 1000, "PLAIN")}},
		"p1": {"monster_zone": 1, "zone_cards": {1: Cards.battle(1, 1000, "Z2"),
			3: Cards.battle(1, 1000, "Z4"), 6: Cards.battle(1, 1000, "Z7")}}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [1]}
	var handler := _handler(state, input)

	await _play(handler, ray)

	var picks := input.calls_of("select_zone")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_int(picks[0]["target"]).is_equal(0)
	assert_array(picks[0]["valid"]).is_equal([1, 3])
	assert_array(_occupied(state.players[1])).is_equal([1])


func test_ebp05_056_does_nothing_without_a_rodan() -> void:
	var ray := Real.instance("EBP05-056")
	var state := States.make_state({"p0": {"hand": [ray], "monster_zone": 1,
			"zone_cards": {1: Cards.battle(1, 1000, "PLAIN")}},
		"p1": {"monster_zone": 1, "zone_cards": {3: Cards.battle(1, 1000, "Z4")}}})
	var handler := _handler(state)

	await _play(handler, ray)

	assert_array(_occupied(state.players[1])).is_equal([3])


# --- EBP05-057: Operation Freezing Maser! — modal: rank ≤4 in a zone and
# --- its adjacent zones, or 1 Destoroyah battle card ---


func _maser_state(maser: Dictionary) -> GameState:
	return States.make_state({"p0": {"hand": [maser]},
		"p1": {"monster_zone": 1, "zone_cards": {
			2: Cards.battle(4, 1000, "Z3"), 3: Cards.battle(5, 1000, "Z4_R5"),
			6: Cards.battle(2, 1000, "Z7"), 1: Cards.battle(1, 1000, "Z2"),
			7: _with_trait(Cards.battle(7, 1000, "DESTO"), CardEnums.CardTrait.DESTOROYAH)}}})


func test_ebp05_057_zone_mode_destroys_rank_4_or_lower_in_the_zone_and_adjacent() -> void:
	# Zone 4 and its adjacent zones 3, 5, 7: Z3 (rank 4) and Z7 (rank 2) go,
	# Z4 (rank 5) stays; Z2 is not adjacent to zone 4.
	var maser := Real.instance("EBP05-057")
	var state := _maser_state(maser)
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0], "select_zone": [3]}
	var handler := _handler(state, input)

	await _play(handler, maser)

	assert_array(_occupied(state.players[1])).is_equal([1, 3, 7])


func test_ebp05_057_destoroyah_mode_destroys_1_destoroyah_battle_card() -> void:
	var maser := Real.instance("EBP05-057")
	var state := _maser_state(maser)
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]}
	var handler := _handler(state, input)

	await _play(handler, maser)

	assert_array(_occupied(state.players[1])).is_equal([1, 2, 3, 6])


# --- EBP05-051: Find the Anomaly! — mill 1; a battle card of rank ≤ your
# --- monster's zone number is played ---


func test_ebp05_051_plays_a_milled_battle_card_of_rank_up_to_the_zone_number() -> void:
	var anomaly := Real.instance("EBP05-051")
	var hit := Cards.battle(3, 1000, "HIT")
	var state := States.make_state({"p0": {"hand": [anomaly], "monster_zone": 3,
		"main_deck": [hit, Cards.battle(1, 1000, "NEXT")]}})
	var handler := _handler(state)

	await _play(handler, anomaly)

	assert_array(_ids(state.players[0].discard_pile)).not_contains(["HIT"])
	var played := state.players[0].get_battle_cards_matching(
		func(card: Dictionary) -> bool: return card.get("id") == "HIT")
	assert_int(played.size()).is_equal(1)


func test_ebp05_051_a_higher_rank_or_non_battle_card_stays_in_the_discard_pile() -> void:
	for top: Dictionary in [Cards.battle(4, 1000, "TOO_HIGH"), Cards.strategy(1, "STRAT")]:
		var anomaly := Real.instance("EBP05-051")
		var state := States.make_state({"p0": {"hand": [anomaly], "monster_zone": 3,
			"main_deck": [top]}})
		var handler := _handler(state)

		await _play(handler, anomaly)

		assert_array(_ids(state.players[0].discard_pile)).contains([top["id"]])
		assert_array(_occupied(state.players[0])).is_empty()


# --- EBP05-061: King Ghidorah Appears — play 1 King Ghidorah battle card of
# --- rank ≤ your monster's zone number from your discard pile ---


func test_ebp05_061_offers_king_ghidorah_battle_cards_up_to_the_zone_number() -> void:
	var appears := Real.instance("EBP05-061")
	var low := _with_trait(Cards.battle(4, 1000, "KG_4"), CardEnums.CardTrait.KING_GHIDORAH)
	var high := _with_trait(Cards.battle(5, 1000, "KG_5"), CardEnums.CardTrait.KING_GHIDORAH)
	var state := States.make_state({"p0": {"hand": [appears], "monster_zone": 4}})
	state.players[0].add_cards_to_discard([low, high, Cards.battle(1, 1000, "PLAIN")])
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _play(handler, appears)

	var searches := input.calls_of("search_cards")
	assert_int(searches.size()).is_equal(1)
	if searches.size() != 1:
		return
	assert_array(_ids(searches[0]["matching"])).is_equal(["KG_4"])
	assert_array(_ids(state.players[0].discard_pile)).not_contains(["KG_4"])
	assert_int(state.players[0].count_battle_cards_matching(
		func(card: Dictionary) -> bool: return card.get("id") == "KG_4")).is_equal(1)


func test_ebp05_061_does_nothing_without_an_eligible_card() -> void:
	var appears := Real.instance("EBP05-061")
	var high := _with_trait(Cards.battle(5, 1000, "KG_5"), CardEnums.CardTrait.KING_GHIDORAH)
	var state := States.make_state({"p0": {"hand": [appears], "monster_zone": 4}})
	state.players[0].add_cards_to_discard([high])
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _play(handler, appears)

	assert_int(input.calls_of("search_cards").size()).is_equal(0)
	assert_array(_occupied(state.players[0])).is_empty()


# --- EBP05-054: Eye of the King of the Monsters — both hands into the decks;
# --- Then, the opponent draws until 3 ---


func test_ebp05_054_both_hands_go_back_and_the_opponent_draws_to_3() -> void:
	var eye := Real.instance("EBP05-054")
	var state := States.make_state({
		"p0": {"hand": [eye, Cards.battle(1, 1000, "MINE_A"), Cards.battle(1, 1000, "MINE_B")],
			"main_deck": _deck(2, "P")},
		"p1": {"hand": [Cards.battle(1, 1000, "OPP_A"), Cards.battle(1, 1000, "OPP_B"),
			Cards.battle(1, 1000, "OPP_C"), Cards.battle(1, 1000, "OPP_D"), Cards.battle(1, 1000, "OPP_E")],
			"main_deck": _deck(2, "Q")}})
	var handler := _handler(state)

	await _play(handler, eye)

	assert_array(state.players[0].hand).is_empty()
	assert_array(_ids(state.players[0].main_deck)).contains(["MINE_A", "MINE_B", "P0", "P1"])
	assert_int(state.players[0].main_deck.size()).is_equal(4)
	assert_int(state.players[1].hand.size()).is_equal(3)
	assert_int(state.players[1].hand.size() + state.players[1].main_deck.size()).is_equal(7)


func test_shuffle_hand_into_deck_returns_the_hand_and_reports_the_count() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "H0"), Cards.battle(1, 1000, "H1")],
		"main_deck": _deck(1)}})
	var handler := _handler(state)

	var moved: int = handler.shuffle_hand_into_deck(0)

	assert_int(moved).is_equal(2)
	assert_array(state.players[0].hand).is_empty()
	assert_array(_ids(state.players[0].main_deck)).contains_exactly_in_any_order(["H0", "H1", "D0"])


# --- EBP05-053: Beat of Destruction — reveal the monster deck's rank IV card
# --- (Step 2 / Overlord → draw 1); <Opponent's Turn> counter-phase destroy ---


func test_ebp05_053_reveals_the_rank_iv_card_and_draws_for_step_2() -> void:
	var beat := Real.instance("EBP05-053")
	var line := Cards.monster_line()
	line[3]["invasion_icon"] = 2
	var state := States.make_state({"p0": {"hand": [beat], "monster_deck": line, "main_deck": _deck(2)}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _play(handler, beat)

	var reveals := input.calls_of("acknowledge_reveal")
	assert_int(reveals.size()).is_equal(1)
	if reveals.size() != 1:
		return
	assert_array(_ids(reveals[0]["cards"])).is_equal(["T-MON-R4"])
	assert_array(_ids(state.players[0].hand)).is_equal(["D0"])


func test_ebp05_053_draws_for_an_overlord() -> void:
	var beat := Real.instance("EBP05-053")
	var state := States.make_state({"p0": {"hand": [beat], "monster_deck": [Real.instance("EBP05-019")],
		"main_deck": _deck(2)}})
	var handler := _handler(state)

	await _play(handler, beat)

	assert_int(state.players[0].hand.size()).is_equal(1)


func test_ebp05_053_no_draw_without_step_2_or_overlord_or_a_rank_iv_card() -> void:
	for monster_deck: Array in [Cards.monster_line(), Cards.monster_line().slice(0, 3)]:
		var beat := Real.instance("EBP05-053")
		var state := States.make_state({"p0": {"hand": [beat], "monster_deck": monster_deck,
			"main_deck": _deck(2)}})
		var handler := _handler(state)

		await _play(handler, beat)

		assert_array(state.players[0].hand).is_empty()


func _beat_counter_state(monster: Dictionary, rage: int) -> GameState:
	return States.make_state({"current_player_id": 1,
		"p0": {"strategy_zones": [Real.instance("EBP05-053")], "current_monster": monster, "rage": rage},
		"p1": {"zone_cards": {2: Cards.battle(5, 1000, "OPP")}}})


func _minus_zero_monster(rank: int) -> Dictionary:
	return Cards.monster(rank, 30000, [CardEnums.CardTrait.GODZILLA, CardEnums.CardTrait.MINUS_ZERO])


func _counter_start(state: GameState, handler: EffectHandler) -> void:
	state.current_phase = CardEnums.GamePhase.COUNTER
	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER)
	await handler.check_timing.resolve()


func test_ebp05_053_opponents_counter_start_destroys_1_battle_card() -> void:
	var state := _beat_counter_state(_minus_zero_monster(3), 3)
	var handler := _handler(state)

	await _counter_start(state, handler)

	assert_array(_occupied(state.players[1])).is_empty()


func test_ebp05_053_counter_start_needs_rank_iii_minus_zero_and_3_rage() -> void:
	var cases: Array = [
		[_minus_zero_monster(2), 3],
		[Cards.monster(3, 30000), 3],
		[_minus_zero_monster(4), 2],
	]
	for case: Array in cases:
		var state := _beat_counter_state(case[0], case[1])
		var handler := _handler(state)

		await _counter_start(state, handler)

		assert_array(_occupied(state.players[1])).is_equal([2])


func test_ebp05_053_not_on_your_own_counter_phase() -> void:
	var state := _beat_counter_state(_minus_zero_monster(4), 5)
	state.current_player_id = 0
	var handler := _handler(state)

	await _counter_start(state, handler)

	assert_array(_occupied(state.players[1])).is_equal([2])
