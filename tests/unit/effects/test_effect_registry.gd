extends GdUnitTestSuite

## EffectRegistry: loading, caching, trigger map lookup, test injection.

const Cards := preload("res://tests/fixtures/cards.gd")


func test_no_effect_script_returns_null() -> void:
	var registry := EffectRegistry.new()
	assert_object(registry.get_effect(Cards.battle(1))).is_null()
	assert_bool(registry.has_trigger(Cards.battle(1), "on_enter")).is_false()
	assert_array(registry.get_abilities(Cards.battle(1), "on_enter")).is_equal([{}])


func test_real_effect_script_loads_and_caches() -> void:
	var registry := EffectRegistry.new()
	var card := Cards.monster(2)
	card["effect_script"] = "res://scripts/effects/esd01/esd01_002.gd"
	var effect := registry.get_effect(card)
	assert_object(effect).is_not_null()
	# Same instance on repeat lookups (cache hit).
	assert_bool(is_same(registry.get_effect(card), effect)).is_true()


func test_has_trigger_uses_trigger_map() -> void:
	var registry := EffectRegistry.new()
	var card := Cards.monster(2)
	card["effect_script"] = "res://scripts/effects/esd01/esd01_002.gd"
	# ESD01-002 searches the deck when invading.
	assert_bool(registry.has_trigger(card, "on_when_invading")).is_true()
	assert_bool(registry.has_trigger(card, "on_revenge")).is_false()


func test_register_for_test_injects_synthetic_effect() -> void:
	var registry := EffectRegistry.new()
	var fake := CardEffect.new()
	registry.register_for_test("test://fake_effect", fake,
		["on_enter"], {"on_enter": [{"played_from_hand": true}]})
	var card := Cards.battle(1)
	card["effect_script"] = "test://fake_effect"
	assert_bool(is_same(registry.get_effect(card), fake)).is_true()
	assert_bool(registry.has_trigger(card, "on_enter")).is_true()
	assert_bool(registry.has_trigger(card, "on_crush")).is_false()
	assert_array(registry.get_abilities(card, "on_enter")).is_equal([{"played_from_hand": true}])


func test_an_abilities_const_is_the_methods_declaration_list() -> void:
	var registry := EffectRegistry.new()
	var card := Cards.battle(1)
	card["effect_script"] = "res://scripts/effects/ebp01/ebp01_019.gd"
	assert_array(registry.get_abilities(card, "on_enter")).is_equal([{"played_from_hand": true, "awakening": 6}])
	# No const: one unfiltered ability.
	assert_array(registry.get_abilities(card, "on_crush")).is_equal([{}])


func test_two_printed_abilities_on_one_method_are_two_entries() -> void:
	# EBP03-002: <Awakening 4> on your opponent's counter phase, <Awakening 8>
	# on yours, in printed order (hunterdurbin/godzilla-sim-issue-tracker#112
	# row 11: no per-turn dict).
	var registry := EffectRegistry.new()
	var card := Cards.monster(3)
	card["effect_script"] = "res://scripts/effects/ebp03/ebp03_002.gd"
	assert_array(registry.get_abilities(card, "on_phase_start")).is_equal([
		{"phase": CardEnums.GamePhase.COUNTER, "own_turn": false, "awakening": 4},
		{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true, "awakening": 8},
	])


func test_declared_abilities_reads_every_abilities_const() -> void:
	var script: Script = load("res://scripts/effects/ebp03/ebp03_052.gd")
	var declarations := EffectRegistry.declared_abilities(script)
	assert_array(declarations.keys()).contains_exactly_in_any_order(["on_would_be_destroyed", "on_enter"])
	assert_array(EffectRegistry.validate_declarations(script.resource_path, declarations)).is_empty()


func test_validate_declarations_reads_the_trigger_map_for_overrides() -> void:
	# ESD01-002 overrides on_when_invading only.
	var path := "res://scripts/effects/esd01/esd01_002.gd"
	assert_array(EffectRegistry.validate_declarations(path, {"on_when_invading": [{}]})).is_empty()
	assert_int(EffectRegistry.validate_declarations(path, {"on_enter": [{}]}).size()).is_equal(1)
