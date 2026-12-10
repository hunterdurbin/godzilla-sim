extends GdUnitTestSuite

## The helpers per-card scripts share instead of private copies
## (hunterdurbin/godzilla-sim-issue-tracker#91): CardUtils predicates, the
## PlayerState strategy scan, CardEffect.is_in_opponent_monster_column and
## the EffectHandler lowest-field-rank query.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const RealCards := preload("res://tests/fixtures/real_cards.gd")


## A monster that changes the opponent's battle cards' field rank by `delta`.
class FieldRankShifter:
	extends CardEffect
	var delta: int = 0

	func get_opponent_field_rank_modifier(_ctx: EffectContext) -> int:
		return delta


func _base(id: String = "T-BASE") -> Dictionary:
	var card := Cards.strategy(2, id)
	card["is_base"] = true
	return card


func _ctx(state: GameState, owner_id: int, card: Dictionary) -> EffectContext:
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	return EffectContext.create(state, owner_id, card, handler)


# --- CardUtils.is_base ---


func test_is_base_reads_the_template_flag() -> void:
	assert_bool(CardUtils.is_base(_base())).is_true()
	assert_bool(CardUtils.is_base(Cards.strategy(2))).is_false()
	var flag_off := Cards.strategy(2)
	flag_off["is_base"] = false
	assert_bool(CardUtils.is_base(flag_off)).is_false()
	assert_bool(CardUtils.is_base({})).is_false()


# --- CardEffect.is_base_strategy: one source of truth for <Base> ---


func test_base_strategy_default_reads_the_template_flag() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#103: the CardEffect default is
	# the card's `is_base` flag, so a script needs no override.
	var effect := CardEffect.new()
	assert_bool(effect.is_base_strategy(_base())).is_true()
	assert_bool(effect.is_base_strategy(Cards.strategy(2))).is_false()


func test_every_strategy_card_reports_base_from_its_template_flag() -> void:
	# The engine query (7.2.3 / 12.9.2) agrees with the template flag the card
	# scripts and the bot read, for every real strategy card.
	var handler: EffectHandler = States.make_session(States.make_state({}))["effect_handler"]
	var bases: Array[String] = []
	for id in RealCards.ids_with_effects():
		var card := RealCards.instance(id)
		if not CardUtils.is_strategy(card):
			continue
		var flagged: bool = card.get("is_base", false)
		assert_bool(handler.queries.is_base_strategy(card)) \
			.override_failure_message("%s: is_base_strategy != template is_base (%s)" % [id, flagged]) \
			.is_equal(flagged)
		if flagged:
			bases.append(id)
	assert_array(bases).contains_exactly_in_any_order(["EBP03-070", "EBP03-075",
		"EBP03-076", "EBP03-080", "EBP04-076", "EBP04-082", "EBP04-086"])


# --- CardUtils.rank_is (printed rank) ---


func test_rank_is_matches_the_printed_rank_only() -> void:
	assert_bool(CardUtils.rank_is(Cards.strategy(1), 1)).is_true()
	assert_bool(CardUtils.rank_is(Cards.strategy(2), 1)).is_false()
	assert_bool(CardUtils.rank_is(Cards.battle(1, 5000), 1)).is_true()
	assert_bool(CardUtils.rank_is({}, 1)).is_false()
	var player := PlayerState.new(0)
	player.strategy_zones[0] = Cards.strategy(3, "PLAIN")
	assert_bool(player.has_strategy_in_play_matching(CardUtils.rank_is.bind(1))).is_false()
	player.strategy_zones[1] = Cards.strategy(1, "R1")
	assert_bool(player.has_strategy_in_play_matching(CardUtils.rank_is.bind(1))).is_true()


func test_is_strategy_of_rank_needs_both_type_and_rank() -> void:
	assert_bool(CardUtils.is_strategy_of_rank(Cards.strategy(1), 1)).is_true()
	assert_bool(CardUtils.is_strategy_of_rank(Cards.strategy(2), 1)).is_false()
	assert_bool(CardUtils.is_strategy_of_rank(Cards.battle(1, 5000), 1)).is_false()
	var pile := [Cards.strategy(1, "A"), Cards.battle(1, 5000), Cards.strategy(1, "B"), Cards.strategy(3, "C")]
	assert_int(CardUtils.count(pile, CardUtils.is_strategy_of_rank.bind(1))).is_equal(2)


# --- CardUtils.is_minus_zero ---


func test_is_minus_zero_is_the_trait_whatever_the_card_type() -> void:
	var minus_zero := [CardEnums.CardTrait.MINUS_ZERO]
	assert_bool(CardUtils.is_minus_zero(Cards.battle(1, 5000, "B", minus_zero))).is_true()
	assert_bool(CardUtils.is_minus_zero(Cards.monster(4, 9000, minus_zero))).is_true()
	# No invasion icon: still MINUS ZERO, but no invasion cost.
	var no_icon := Cards.battle(1, 5000, "B0", minus_zero, 0)
	assert_bool(CardUtils.is_minus_zero(no_icon)).is_true()
	assert_bool(CardUtils.is_minus_zero_cost(no_icon)).is_false()
	assert_bool(CardUtils.is_minus_zero(Cards.battle())).is_false()
	assert_bool(CardUtils.is_minus_zero({})).is_false()


# --- CardUtils.count_distinct_colors over battle cards (EBP04-033/-034/-035) ---


func test_count_distinct_battle_colors_ignores_other_card_types_and_colorless() -> void:
	var red := Cards.battle(1, 5000, "R")
	var also_red := Cards.battle(2, 5000, "R2")
	var two_color := Cards.battle(1, 5000, "GW")
	two_color["colors"] = [CardEnums.CardColor.GREEN, CardEnums.CardColor.WHITE]
	var colorless := Cards.battle(1, 5000, "X")
	colorless.erase("colors")
	var blue_strategy := Cards.strategy()  # BLUE, not a battle card
	var pile := [red, also_red, two_color, colorless, blue_strategy]
	assert_int(CardUtils.count_distinct_colors(pile, CardUtils.is_battle)).is_equal(3)
	assert_int(CardUtils.count_distinct_colors([], CardUtils.is_battle)).is_equal(0)


# --- PlayerState.has_strategy_in_play_matching ---


func test_has_strategy_in_play_matching_skips_empty_zones() -> void:
	var player := PlayerState.new(0)
	var asked: Array = []
	var filter := func(card: Dictionary) -> bool:
		asked.append(card)
		return false
	assert_bool(player.has_strategy_in_play_matching(filter)).is_false()
	assert_array(asked).is_empty()


func test_has_strategy_in_play_matching_finds_any_zone() -> void:
	var player := PlayerState.new(0)
	player.strategy_zones[0] = Cards.strategy(3, "PLAIN")
	assert_bool(player.has_strategy_in_play_matching(CardUtils.is_base)).is_false()
	player.strategy_zones[1] = _base()
	assert_bool(player.has_strategy_in_play_matching(CardUtils.is_base)).is_true()
	assert_bool(player.has_strategy_in_play_matching(
		func(c: Dictionary) -> bool: return c.get("rank", 99) == 3)).is_true()
	assert_bool(player.has_strategy_in_play_matching(
		func(c: Dictionary) -> bool: return c.get("rank", 99) == 1)).is_false()


# --- CardEffect.is_in_opponent_monster_column (4.4.5.4) ---


func test_in_opponent_monster_column_follows_the_cross_board_mapping() -> void:
	# get_opponent_column_zones: own zone index -> facing opponent indices.
	var facing := {0: [4, 5], 1: [3, 6], 2: [2, 7], 3: [1], 4: [0], 5: [0], 6: [1], 7: [2, 7]}
	var effect := CardEffect.new()
	for own_idx: int in facing:
		for opp_zone in range(1, 9):
			var card := Cards.battle(1, 5000, "COL")
			var state := States.make_state({
				"p0": {"monster_zone": 1 if own_idx != 0 else 2, "zone_cards": {own_idx: card}},
				"p1": {"monster_zone": opp_zone},
			})
			var expected: bool = (opp_zone - 1) in facing[own_idx]
			assert_bool(effect.is_in_opponent_monster_column(_ctx(state, 0, card))) \
				.override_failure_message("own zone %d, opponent monster zone %d" % [own_idx + 1, opp_zone]) \
				.is_equal(expected)


func test_in_opponent_monster_column_false_off_the_board() -> void:
	var effect := CardEffect.new()
	# The card is not in a zone (in hand, discarded).
	var state := States.make_state({"p1": {"monster_zone": 5}})
	assert_bool(effect.is_in_opponent_monster_column(_ctx(state, 0, Cards.battle(1, 5000, "HAND")))).is_false()
	# The opponent has no monster on the board (monster_zone 0): no column.
	var card := Cards.battle(1, 5000, "COL")
	var no_monster := States.make_state({"p0": {"monster_zone": 2, "zone_cards": {0: card}}, "p1": {"monster_zone": 0}})
	assert_bool(effect.is_in_opponent_monster_column(_ctx(no_monster, 0, card))).is_false()


# --- EffectHandler.get_lowest_field_rank ---


func test_lowest_field_rank_is_minus_one_without_battle_cards() -> void:
	var state := States.make_state()
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	assert_int(handler.get_lowest_field_rank(1)).is_equal(-1)


func test_lowest_field_rank_is_the_minimum_over_zone_tops() -> void:
	var state := States.make_state({"p1": {"monster_zone": 1, "zone_cards": {
		1: Cards.battle(6, 5000, "SIX"),
		4: Cards.battle(3, 5000, "THREE"),
		7: Cards.battle(9, 5000, "NINE"),
	}}})
	# A rank 1 card under a top card does not count: only the top is in play.
	state.players[1].get_zone_stack(7).append(Cards.battle(1, 5000, "UNDER"))
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	assert_int(handler.get_lowest_field_rank(1)).is_equal(3)


func test_lowest_field_rank_applies_field_rank_modifiers() -> void:
	# The opponent's monster lowers this player's field ranks; clamped at 0.
	var monster := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "SHIFTER")
	monster["effect_script"] = "test://field_rank_shifter"
	var state := States.make_state({
		"p0": {"current_monster": monster},
		"p1": {"monster_zone": 1, "zone_cards": {2: Cards.battle(4, 5000, "FOUR"), 5: Cards.battle(2, 5000, "TWO")}},
	})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	var shifter := FieldRankShifter.new()
	handler.registry.register_for_test("test://field_rank_shifter", shifter, [])
	shifter.delta = -1
	assert_int(handler.get_lowest_field_rank(1)).is_equal(1)
	shifter.delta = -5
	assert_int(handler.get_lowest_field_rank(1)).is_equal(0)


# --- CardEffect.get_opponent_column_zones_with_cards ---


func test_opponent_column_zones_with_cards_counts_zones_topped_by_a_battle_card() -> void:
	# Own zone 3 faces opponent zones 3 and 8 (4.4.5.4). Only the top card is
	# in the zone — Q163: "Cards stacked underneath are not considered to be
	# in the zone." Zone 3: a battle card on a strategy card (counted); zone
	# 8: a lone strategy card, no battle card (an illegal card, 11.4.1).
	var state := States.make_state({
		"p1": {"zone_cards": {2: Cards.strategy(1, "UNDER"), 7: Cards.strategy(1, "LONE")}},
	})
	var opponent := state.players[1]
	opponent.push_zone_card(2, Cards.battle(3, 5000, "TOP"))

	assert_array(CardEffect.get_opponent_column_zones_with_cards(opponent, 2)).contains_exactly([2])
