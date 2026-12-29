extends GdUnitTestSuite

## A battle card's optional play cost (CardEffect.apply_play_cost) reports
## only paid / declined; PlayActions decides what a decline means: the play
## goes ahead when the card's rank fits without its own reduction, against
## the battle rank limit RulesEngine offered the play with (8.2.1; at All
## Together the most advanced opponent's zone, AT-5.3.2.1), else it is
## cancelled (hunterdurbin/godzilla-sim-issue-tracker#333). The hooks used to
## re-check the rank against ctx.opponent — the previous seat at All
## Together — so a play offered against a more advanced opponent cancelled
## itself and was offered again, forever.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const ZONE_3 := 2
const PATH_MINUS_1 := "test://play_cost_decline_minus_1"


## An active strategy card: "Battle cards in your hand are rank -1."
class MinusOne:
	extends CardEffect

	func get_play_rank_modifier_for_card(_ctx: EffectContext, target_card: Dictionary) -> int:
		return -1 if CardUtils.is_battle(target_card) else 0


func _blue_battle(id: String) -> Dictionary:
	var card := Cards.battle(2, 2000, id)
	card["colors"] = [CardEnums.CardColor.BLUE]
	return card


func _godzilla_battle(id: String) -> Dictionary:
	return Cards.battle(2, 2000, id, [CardEnums.CardTrait.GODZILLA])


func _minus_one_strategy() -> Dictionary:
	var card := Cards.strategy(1, "MINUS-1")
	card["effect_script"] = PATH_MINUS_1
	return card


func _play(state: GameState, answers: Dictionary = {}) -> Dictionary:
	## Offer-check then play hand card 0 into zone 3 as the current player.
	## Returns the session plus "cancelled" (GameEvents.play_cancelled count).
	var input := ScriptedPlayerInput.new()
	input.answers = answers
	var s := States.make_session(state, input)
	(s["effect_handler"] as EffectHandler).registry.register_for_test(PATH_MINUS_1, MinusOne.new())
	var rules: RulesEngine = s["rules"]
	var player := state.get_current_player()
	s["offered"] = rules.get_playable_battle_cards(player, RulesEngine.any_opponent(state, player)).has(0) \
			and rules.get_valid_zones_for_card(player.hand[0], player, RulesEngine.any_opponent(state, player)).has(ZONE_3)
	var cancels: Array[int] = []
	(s["events"] as GameEvents).play_cancelled.connect(func(pid: int) -> void: cancels.append(pid))
	await (s["action_handler"] as ActionHandler).execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": ZONE_3}, state)
	s["cancelled"] = cancels.size()
	return s


func _assert_played(state: GameState, s: Dictionary, card_id: String) -> void:
	assert_bool(bool(s["offered"])).is_true()
	assert_int(int(s["cancelled"])).is_equal(0)
	assert_str(CardUtils.base_id(state.players[0].get_zone_top_card(ZONE_3))).is_equal(card_id)


func _assert_cancelled(state: GameState, s: Dictionary, card_id: String) -> void:
	assert_int(int(s["cancelled"])).is_equal(1)
	assert_bool(state.players[0].get_zone_top_card(ZONE_3).is_empty()).is_true()
	assert_str(CardUtils.base_id(state.players[0].hand[0])).is_equal(card_id)


# --- EBP04-045 Manda(2004): rank 3, may discard a non-blue battle card for -2 ---

func test_manda_with_no_cost_to_pay_plays_against_the_most_advanced_of_4_seats() -> void:
	# Seat 0's previous seat (3) is in zone 1; the most advanced opponent
	# (seat 2) in zone 4: rank 3 fits without the reduction.
	var state := States.make_table(4, {
		"p0": {"hand": [Real.instance("EBP04-045"), _blue_battle("BLUE-ONLY")], "monster_zone": 2},
		"p1": {"monster_zone": 2}, "p2": {"monster_zone": 4}, "p3": {"monster_zone": 1}})
	var s := await _play(state)
	_assert_played(state, s, "EBP04-045")


func test_manda_with_no_cost_to_pay_plays_against_the_most_advanced_of_3_seats() -> void:
	# Seat 0's previous seat (2) is in zone 1; seat 1 in zone 3.
	var state := States.make_table(3, {
		"p0": {"hand": [Real.instance("EBP04-045"), _blue_battle("BLUE-ONLY")], "monster_zone": 2},
		"p1": {"monster_zone": 3}, "p2": {"monster_zone": 1}})
	var s := await _play(state)
	_assert_played(state, s, "EBP04-045")


func test_manda_declining_the_discard_still_plays_when_rank_fits_at_4_seats() -> void:
	var state := States.make_table(4, {
		"p0": {"hand": [Real.instance("EBP04-045"), Cards.battle(2, 2000, "RED-COST")], "monster_zone": 2},
		"p1": {"monster_zone": 2}, "p2": {"monster_zone": 4}, "p3": {"monster_zone": 1}})
	var s := await _play(state, {"select_hand_card": [-1]})
	_assert_played(state, s, "EBP04-045")
	assert_str(str(state.players[0].hand[0].get("id"))).is_equal("RED-COST")


func test_manda_declining_the_discard_cancels_when_no_opponent_lets_rank_3_in_at_4_seats() -> void:
	# Offered only through the reduction (rank 1); declined, rank 3 > zone 2.
	var state := States.make_table(4, {
		"p0": {"hand": [Real.instance("EBP04-045"), Cards.battle(2, 2000, "RED-COST")], "monster_zone": 2},
		"p1": {"monster_zone": 2}, "p2": {"monster_zone": 1}, "p3": {"monster_zone": 1}})
	var s := await _play(state, {"select_hand_card": [-1]})
	assert_bool(bool(s["offered"])).is_true()
	_assert_cancelled(state, s, "EBP04-045")


func test_manda_paying_the_discard_plays_at_3_seats() -> void:
	var state := States.make_table(3, {
		"p0": {"hand": [Real.instance("EBP04-045"), Cards.battle(2, 2000, "RED-COST")], "monster_zone": 2},
		"p1": {"monster_zone": 1}, "p2": {"monster_zone": 1}})
	var s := await _play(state, {"select_hand_card": [0]})
	_assert_played(state, s, "EBP04-045")
	assert_str(str(state.players[0].discard_pile[0].get("id"))).is_equal("RED-COST")


func test_manda_head_to_head_declined_plays_when_rank_fits_and_cancels_when_not() -> void:
	var fits := States.make_state({
		"p0": {"hand": [Real.instance("EBP04-045"), Cards.battle(2, 2000, "RED-COST")], "monster_zone": 2},
		"p1": {"monster_zone": 3}})
	var s := await _play(fits, {"select_hand_card": [-1]})
	_assert_played(fits, s, "EBP04-045")

	var short := States.make_state({
		"p0": {"hand": [Real.instance("EBP04-045"), Cards.battle(2, 2000, "RED-COST")], "monster_zone": 2},
		"p1": {"monster_zone": 1}})
	var s2 := await _play(short, {"select_hand_card": [-1]})
	assert_bool(bool(s2["offered"])).is_true()
	_assert_cancelled(short, s2, "EBP04-045")


func test_manda_with_no_cost_to_pay_is_not_offered_when_only_its_reduced_rank_fits() -> void:
	# Only blue cards in hand: no discard, so no -2 (the CardEffect.apply_play_cost
	# contract); every opponent's monster in zone 2 or less, rank 3 is not offered.
	var state := States.make_table(4, {
		"p0": {"hand": [Real.instance("EBP04-045"), _blue_battle("BLUE-ONLY")], "monster_zone": 3},
		"p1": {"monster_zone": 2}, "p2": {"monster_zone": 1}, "p3": {"monster_zone": 2}})
	var s := States.make_session(state, ScriptedPlayerInput.new())
	var rules: RulesEngine = s["rules"]
	var p0 := state.players[0]
	assert_array(rules.get_playable_battle_cards(p0, state.players[3])).not_contains([0])
	assert_array(rules.get_valid_zones_for_card(p0.hand[0], p0, state.players[3])).is_empty()


func test_manda_head_to_head_plays_with_another_cards_reduction_and_no_cost_to_pay() -> void:
	# Rank 3, a strategy's -1, the opponent in zone 2: offered at rank 2. No
	# non-blue battle card to discard: the cost is declined and the play must
	# go ahead — the hook's old re-check (3 <= zone 2, ignoring the -1)
	# cancelled it and the same play was offered again, forever.
	var state := States.make_state({
		"p0": {"hand": [Real.instance("EBP04-045"), _blue_battle("BLUE-ONLY")], "monster_zone": 1,
				"strategy_zones": [_minus_one_strategy()]},
		"p1": {"monster_zone": 2}})
	var s := await _play(state)
	_assert_played(state, s, "EBP04-045")


# --- ESC01-001 Godzilla(1954): rank 8, may discard a <Godzilla> card for -4 ---

func test_godzilla_1954_declining_the_discard_plays_against_the_most_advanced_of_4_seats() -> void:
	var state := States.make_table(4, {
		"p0": {"hand": [Real.instance("ESC01-001"), _godzilla_battle("GOJI-COST")], "monster_zone": 2},
		"p1": {"monster_zone": 8}, "p2": {"monster_zone": 3}, "p3": {"monster_zone": 2}})
	var s := await _play(state, {"select_hand_card": [-1]})
	_assert_played(state, s, "ESC01-001")


func test_godzilla_1954_declining_the_discard_cancels_when_rank_8_does_not_fit_at_3_seats() -> void:
	var state := States.make_table(3, {
		"p0": {"hand": [Real.instance("ESC01-001"), _godzilla_battle("GOJI-COST")], "monster_zone": 2},
		"p1": {"monster_zone": 5}, "p2": {"monster_zone": 4}})
	var s := await _play(state, {"select_hand_card": [-1]})
	assert_bool(bool(s["offered"])).is_true()
	_assert_cancelled(state, s, "ESC01-001")


func test_godzilla_1954_paying_the_discard_plays_at_3_seats() -> void:
	var state := States.make_table(3, {
		"p0": {"hand": [Real.instance("ESC01-001"), _godzilla_battle("GOJI-COST")], "monster_zone": 2},
		"p1": {"monster_zone": 5}, "p2": {"monster_zone": 4}})
	var s := await _play(state, {"select_hand_card": [0]})
	_assert_played(state, s, "ESC01-001")
	assert_str(str(state.players[0].discard_pile[0].get("id"))).is_equal("GOJI-COST")
