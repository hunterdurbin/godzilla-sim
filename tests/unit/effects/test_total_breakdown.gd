extends GdUnitTestSuite

## TotalBreakdown (hunterdurbin/godzilla-sim-issue-tracker#238): a seat's
## counter power / threat total as ordered Shares. Through the module's
## interface only: the Shares' order and places, and sum(Shares) == the
## total RulesEngine.counter_numbers resolves the counter with.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const MONSTER_CP := "test://total_breakdown_monster_cp"
const STRATEGY_CP := "test://total_breakdown_strategy_cp"
const ZONE_THREAT := "test://total_breakdown_zone_threat"


## A monster card adding +2,000 counter power (EFC01-001's kind).
class MonsterCp:
	extends CardEffect

	func get_counter_power_modifier(_ctx: EffectContext) -> int:
		return 2000


## A strategy card adding +3,000 counter power to the total (EBP02-017's).
class StrategyCp:
	extends CardEffect

	func get_total_cp_modifier(_ctx: EffectContext) -> int:
		return 3000


## A battle card giving its master's threat level +1,000 (a Crystal token's).
class ZoneThreat:
	extends CardEffect

	func get_threat_level_modifier(_ctx: EffectContext) -> int:
		return 1000


func _handler(state: GameState) -> EffectHandler:
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	handler.registry.register_for_test(MONSTER_CP, MonsterCp.new(), ["get_counter_power_modifier"])
	handler.registry.register_for_test(STRATEGY_CP, StrategyCp.new(), ["get_total_cp_modifier"])
	handler.registry.register_for_test(ZONE_THREAT, ZoneThreat.new(), ["get_threat_level_modifier"])
	return handler


static func _scripted(card: Dictionary, path: String) -> Dictionary:
	card["effect_script"] = path
	return card


## `seat`'s counter power Shares as of its own counter (counter_numbers' view).
static func _cp(handler: EffectHandler, seat: int) -> Array:
	return handler.queries.in_counter_view(seat, func() -> Array: return handler.totals.cp(seat))


## `seat`'s threat Shares as the next seat's counter faces them.
static func _threat(handler: EffectHandler, seat: int) -> Array:
	var counterer := handler.game_state.next_player(seat)
	return handler.queries.in_counter_view(counterer, func() -> Array: return handler.totals.threat(seat))


static func _counter(handler: EffectHandler, counterer: int) -> Dictionary:
	var state := handler.game_state
	return RulesEngine.counter_numbers(handler.queries, state.players[counterer],
			state.players[state.next_player(counterer)])


static func _places(shares: Array) -> Array:
	var out: Array = []
	for share: Dictionary in shares:
		out.append([share["kind"], share["loc"]])
	return out


static func _amounts(shares: Array) -> Array:
	var out: Array = []
	for share: Dictionary in shares:
		out.append(TotalBreakdown.amount(share))
	return out


# --- Counter power ---


func test_cp_shares_run_monster_zones_then_strategy_slots_and_sum_to_the_total() -> void:
	var state := States.make_state({"p0": {
		"current_monster": _scripted(Cards.monster(1, 5000), MONSTER_CP),
		"monster_zone": 4,
		"zone_cards": {6: Cards.battle(1, 4000, "B7"), 0: Cards.battle(1, 1000, "B1")},
		"strategy_zones": [{}, _scripted(Cards.strategy(1, "S2"), STRATEGY_CP)],
	}})
	var handler := _handler(state)
	var shares := _cp(handler, 0)
	assert_array(_places(shares)).is_equal([
		[TotalBreakdown.KIND_CP_TOTAL, BoardLocation.monster(0)],
		[TotalBreakdown.KIND_CP, BoardLocation.zone(0, 0)],
		[TotalBreakdown.KIND_CP, BoardLocation.zone(0, 6)],
		[TotalBreakdown.KIND_CP_TOTAL, BoardLocation.strategy(0, 1)],
	])
	assert_array(_amounts(shares)).is_equal([2000, 1000, 4000, 3000])
	assert_int(TotalBreakdown.sum(shares)).is_equal(10000)
	assert_int(int(_counter(handler, 0)["total_cp"])).is_equal(10000)


func test_an_empty_board_has_no_cp_shares() -> void:
	var handler := _handler(States.make_state({}))
	assert_array(_cp(handler, 0)).is_empty()
	assert_int(int(_counter(handler, 0)["total_cp"])).is_equal(0)


func test_a_card_that_cannot_engage_has_a_zero_share() -> void:
	# 5.16.1: EBP01-014 (P1 monster, Awakening4, 2+ battle cards) keeps P0's
	# rank <=5 battle cards from engaging in P0's counter phase: EBP02-033
	# keeps its counter power (printed + Awakening4 +3,000), its Share adds 0.
	var little := Real.instance("EBP02-033")
	var state := States.make_state({
		"p0": {"zone_cards": {0: little, 5: Cards.battle(6, 6000, "BIG")}, "monster_zone": 4},
		"p1": {
			"current_monster": Real.instance("EBP01-014"),
			"monster_zone": 4,
			"zone_cards": {0: Cards.battle(2, 1000, "F-1"), 1: Cards.battle(2, 1000, "F-2")},
		},
	})
	var handler := _handler(state)
	var shares := _cp(handler, 0)
	var left_out: Dictionary = shares[0]
	assert_bool(left_out["engages"]).is_false()
	assert_int(int(left_out["printed"]) + int(left_out["modifier"])) \
			.is_equal(int(little["counter_power"]) + 3000)
	assert_array(_amounts(shares)).is_equal([0, 6000])
	assert_int(TotalBreakdown.sum(shares)).is_equal(int(_counter(handler, 0)["total_cp"]))
	assert_array(TotalBreakdown.non_engaging_zones(shares)) \
			.is_equal([true, false, false, false, false, false, false, false])
	assert_array(TotalBreakdown.zone_cps(shares)).is_equal([0, 0, 0, 0, 0, 6000, 0, 0])


func test_add_to_your_total_is_its_own_share_after_the_card() -> void:
	# EBP05-022 (0 counter power) adds +4,000 to the total, not to its own
	# counter power, with a strategy card with a trait in play.
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-022")},
		"strategy_zones": [Real.instance("EBP05-066")]}})
	var handler := _handler(state)
	var shares := _cp(handler, 0)
	assert_array(_places(shares).slice(0, 2)).is_equal([
		[TotalBreakdown.KIND_CP, BoardLocation.zone(0, 2)],
		[TotalBreakdown.KIND_CP_TOTAL, BoardLocation.zone(0, 2)],
	])
	assert_int(TotalBreakdown.amount(shares[1])).is_equal(4000)
	assert_array(TotalBreakdown.zone_bonuses(shares)).is_equal([0, 0, 4000, 0, 0, 0, 0, 0])
	assert_array(TotalBreakdown.zone_cp_mods(shares)).is_equal([0, 0, 0, 0, 0, 0, 0, 0])
	assert_int(TotalBreakdown.sum(shares)).is_equal(int(_counter(handler, 0)["total_cp"]))


func test_a_variable_base_is_in_the_share() -> void:
	# EBP04-047: counter power X = 3,000 x distinct colors among the other
	# battle cards (here 2 -> 6,000); the card dict prints 0.
	var red := Cards.battle(2, 2000, "C-R")
	red["colors"] = [CardEnums.CardColor.RED]
	var green := Cards.battle(2, 2000, "C-G")
	green["colors"] = [CardEnums.CardColor.GREEN]
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP04-047"), 1: red, 3: green}}})
	var handler := _handler(state)
	var shares := _cp(handler, 0)
	assert_int(TotalBreakdown.amount(shares[1])).is_equal(6000)
	assert_int(TotalBreakdown.variable_base(shares, BoardLocation.zone(0, 2), "cp_var_base")).is_equal(6000)
	assert_int(TotalBreakdown.variable_base(shares, BoardLocation.zone(0, 1), "cp_var_base")).is_equal(-1)
	assert_int(TotalBreakdown.sum(shares)).is_equal(10000)
	assert_int(int(_counter(handler, 0)["total_cp"])).is_equal(10000)


func test_a_doubled_card_shares_its_increase() -> void:
	# 5.19.1: double = an increase fixed at first application (+5,000 on a
	# 5,000 card), in the card's own Share.
	var state := States.make_state({"p0": {"monster_zone": 2, "zone_cards": {0: Cards.battle(2, 5000, "COL"),
		3: Cards.battle(2, 4000, "OTHER")}}})
	var handler := _handler(state)
	var zones: Array[int] = [0]
	handler.value_change.double_counter_power_for_turn(0, zones, state.players[1].current_monster, 1)
	var shares := _cp(handler, 0)
	assert_array(_amounts(shares)).is_equal([10000, 4000])
	assert_int(TotalBreakdown.sum(shares)).is_equal(int(_counter(handler, 0)["total_cp"]))


func test_strategy_slot_helpers_read_the_slot() -> void:
	var state := States.make_state({"p0": {
		"strategy_zones": [{}, _scripted(Cards.strategy(1, "S2"), STRATEGY_CP)]}})
	var shares := _cp(_handler(state), 0)
	assert_array(TotalBreakdown.strategy_cp_mods(shares, 2)).is_equal([0, 3000])


# --- Threat level ---


func test_threat_shares_run_monster_rage_zones_then_strategy_and_sum_to_the_threat() -> void:
	var state := States.make_state({"p1": {
		"current_monster": Cards.monster(2, 7000),
		"rage": 2,
		"zone_cards": {4: _scripted(Cards.battle(1, 1000, "CRYSTAL"), ZONE_THREAT)},
	}})
	var handler := _handler(state)
	var shares := _threat(handler, 1)
	assert_array(_places(shares)).is_equal([
		[TotalBreakdown.KIND_THREAT, BoardLocation.monster(1)],
		[TotalBreakdown.KIND_RAGE, BoardLocation.rage(1)],
		[TotalBreakdown.KIND_THREAT, BoardLocation.zone(1, 4)],
	])
	assert_array(_amounts(shares)).is_equal([7000, 10000, 1000])
	assert_int(TotalBreakdown.sum(shares)).is_equal(18000)
	assert_int(int(_counter(handler, 0)["threat"])).is_equal(18000)
	assert_int(TotalBreakdown.printed_threat(shares)).is_equal(17000)


func test_no_rage_no_rage_share() -> void:
	var state := States.make_state({"p1": {"current_monster": Cards.monster(1, 5000)}})
	var shares := _threat(_handler(state), 1)
	assert_array(_places(shares)).is_equal([[TotalBreakdown.KIND_THREAT, BoardLocation.monster(1)]])


func test_a_variable_threat_level_is_in_the_monster_share() -> void:
	# EBP04-031: threat level X = 3,000 x distinct colors among own battle
	# cards (2 -> 6,000), plus its printed threat level and 1 Rage.
	var red := Cards.battle(2, 2000, "C-R")
	red["colors"] = [CardEnums.CardColor.RED]
	var blue := Cards.battle(2, 2000, "C-B")
	blue["colors"] = [CardEnums.CardColor.BLUE]
	var monster := Real.instance("EBP04-031")
	var state := States.make_state({"p0": {"current_monster": monster, "monster_zone": 3, "rage": 1,
		"zone_cards": {0: red, 1: blue}}})
	var handler := _handler(state)
	var shares := _threat(handler, 0)
	assert_int(TotalBreakdown.amount(shares[0])).is_equal(int(monster.get("threat_level", 0)) + 6000)
	assert_int(TotalBreakdown.variable_base(shares, BoardLocation.monster(0), "threat_var_base")).is_equal(6000)
	assert_int(TotalBreakdown.sum(shares)).is_equal(int(_counter(handler, 1)["threat"]))
	assert_int(TotalBreakdown.sum(shares)).is_equal(handler.get_effective_threat_level(0))


# --- Shares off the engine ---


func test_printed_shares_sum_to_the_printed_totals() -> void:
	var state := States.make_state({"p0": {"rage": 1, "current_monster": Cards.monster(1, 5000),
		"zone_cards": {1: Cards.battle(1, 3000, "A"), 4: Cards.battle(1, 2000, "B")}}})
	var player := state.players[0]
	assert_int(TotalBreakdown.sum(TotalBreakdown.printed_cp_shares(player))) \
			.is_equal(player.get_total_counter_power())
	assert_int(TotalBreakdown.sum(TotalBreakdown.printed_threat_shares(player))) \
			.is_equal(player.get_threat_level())


func test_normalize_restores_shares_after_json() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-022")},
		"strategy_zones": [Real.instance("EBP05-066")]}})
	var shares := _cp(_handler(state), 0)
	var back := TotalBreakdown.normalize(JSON.parse_string(JSON.stringify(shares)))
	assert_array(back).is_equal(shares)
