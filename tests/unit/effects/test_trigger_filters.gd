extends GdUnitTestSuite

## Table-driven tests over TriggerFilters, the pure clauses of the
## trigger-filter keys TriggerGate evaluates (test_trigger_gate.gd covers the
## keys end to end).

const Cards := preload("res://tests/fixtures/cards.gd")


func test_cause_matches_names_whose_effect_caused_it() -> void:
	# Master is player 0.
	assert_bool(TriggerFilters.cause_matches(true, 1, 0)).is_true()    # opponent's effect
	assert_bool(TriggerFilters.cause_matches(true, 0, 0)).is_false()   # own effect
	assert_bool(TriggerFilters.cause_matches(true, -1, 0)).is_false()  # a rule: matches neither
	assert_bool(TriggerFilters.cause_matches(false, 0, 0)).is_true()
	assert_bool(TriggerFilters.cause_matches(false, 1, 0)).is_false()
	assert_bool(TriggerFilters.cause_matches(false, -1, 0)).is_false()


func test_direction_matches() -> void:
	assert_bool(TriggerFilters.direction_matches("increase", 1, 2)).is_true()
	assert_bool(TriggerFilters.direction_matches("increase", 2, 1)).is_false()
	assert_bool(TriggerFilters.direction_matches("increase", 2, 2)).is_false()
	assert_bool(TriggerFilters.direction_matches("decrease", 2, 1)).is_true()
	assert_bool(TriggerFilters.direction_matches("decrease", 1, 2)).is_false()
	# "both" (and anything else) passes.
	assert_bool(TriggerFilters.direction_matches("both", 2, 1)).is_true()


func test_card_is_type() -> void:
	var battle := Cards.battle(1)
	var strategy := Cards.strategy(1)
	var monster := Cards.monster(1)
	assert_bool(TriggerFilters.card_is_type(battle, "battle")).is_true()
	assert_bool(TriggerFilters.card_is_type(strategy, "battle")).is_false()
	assert_bool(TriggerFilters.card_is_type(strategy, "strategy")).is_true()
	assert_bool(TriggerFilters.card_is_type(monster, "monster")).is_true()
	assert_bool(TriggerFilters.card_is_type(monster, "token")).is_false()


func test_in_monster_column() -> void:
	# Watcher monster at zone 3 (anchor index 2).
	var same_side: Array[int] = CardEffect.get_column_zones(2)
	var cross: Array[int] = CardEffect.get_opponent_column_zones(2)
	for zi in range(8):
		assert_bool(TriggerFilters.in_monster_column(3, zi, false)).is_equal(zi in same_side)
		assert_bool(TriggerFilters.in_monster_column(3, zi, true)).is_equal(zi in cross)
	# No anchor (monster_zone <= 0) -> fail.
	assert_bool(TriggerFilters.in_monster_column(0, 2, false)).is_false()


func test_dominate() -> void:
	# <Dominate> (12.10.2): your invading monster's zone number >= the opponent's.
	assert_bool(TriggerFilters.is_dominate(3, 3)).is_true()
	assert_bool(TriggerFilters.is_dominate(5, 2)).is_true()
	assert_bool(TriggerFilters.is_dominate(2, 3)).is_false()
