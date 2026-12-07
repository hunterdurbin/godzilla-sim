extends GdUnitTestSuite

## Crush (11.3) is an interrupt rule action (11.1.2.1): every engine zone
## write that can put a battle card and its master's monster in the same
## zone crushes that card at once — one test per write path, on a bare
## EffectHandler (no ActionHandler: the crush hook needs only CheckTiming).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


## A bare EffectHandler (no ActionHandler) over `state`, with a GameEvents
## bus so crushes are observable. Returns {"handler", "crushed"}; "crushed"
## records each GameEvents.battle_card_crushed as [player, zone, card id].
func _bare(state: GameState) -> Dictionary:
	var handler := EffectHandler.new()
	handler.setup(state, ScriptedPlayerInput.new())
	handler.events = GameEvents.new()
	var crushed: Array = []
	handler.events.battle_card_crushed.connect(func(pid: int, zone: int, card: Dictionary) -> void:
		crushed.append([pid, zone, card.get("id", "")]))
	return {"handler": handler, "crushed": crushed}


func _state(monster_zone: int, zone_cards: Dictionary) -> GameState:
	return States.make_state({"p0": {"monster_zone": monster_zone, "zone_cards": zone_cards}})


func _assert_crushed(state: GameState, s: Dictionary, zone_idx: int, card: Dictionary) -> void:
	assert_bool(state.players[0].zone_has_cards(zone_idx)).is_false()
	assert_array(state.players[0].discard_pile).contains([card])
	assert_array(s["crushed"]).contains_exactly([[0, zone_idx, card["id"]]])


func _teardown(s: Dictionary) -> void:
	var handler: EffectHandler = s["handler"]
	handler.teardown()


# --- Monster moves (MonsterMover) ---


func test_an_advance_crushes_at_once_without_an_action_handler() -> void:
	var crossed := Cards.battle(1, 5000, "CROSSED")
	var state := _state(1, {1: crossed})  # zone 2
	var s := _bare(state)

	s["handler"].monster_mover.advance(0, 2, false)

	assert_int(state.players[0].monster_zone).is_equal(3)
	_assert_crushed(state, s, 1, crossed)
	_teardown(s)


func test_a_retreat_crushes_at_once_without_an_action_handler() -> void:
	var crossed := Cards.battle(1, 5000, "CROSSED")
	var state := _state(5, {3: crossed})  # zone 4
	var s := _bare(state)

	s["handler"].monster_mover.retreat_to_zone(0, 3)

	assert_int(state.players[0].monster_zone).is_equal(3)
	_assert_crushed(state, s, 3, crossed)
	_teardown(s)


func test_a_teleport_crushes_at_once_without_an_action_handler() -> void:
	var landed := Cards.battle(1, 5000, "LANDED")
	var state := _state(3, {7: landed})  # zone 8
	var s := _bare(state)

	s["handler"].monster_mover.teleport(0, 8)

	_assert_crushed(state, s, 7, landed)
	_teardown(s)


func test_a_counter_retreat_crushes_at_once_without_an_action_handler() -> void:
	var landed := Cards.battle(1, 5000, "LANDED")
	var state := _state(8, {2: landed})  # zone 3
	var s := _bare(state)

	assert_bool(s["handler"].monster_mover.counter_retreat(0)).is_true()

	_assert_crushed(state, s, 2, landed)
	_teardown(s)


func test_an_effect_teleport_crushes_at_once_without_an_action_handler() -> void:
	# EffectHandler.teleport_monster (EBP03-068 Godzilla Flies) on a bare handler.
	var landed := Cards.battle(1, 5000, "LANDED")
	var state := _state(3, {7: landed})  # zone 8
	var s := _bare(state)

	assert_bool(s["handler"].teleport_monster(0, 8)).is_true()

	_assert_crushed(state, s, 7, landed)
	_teardown(s)


func test_a_move_as_though_countered_crushes_at_once_without_an_action_handler() -> void:
	# EffectHandler.move_monster_as_countered (EBP01-077 Oxygen Destroyer).
	var landed := Cards.battle(1, 5000, "LANDED")
	var state := _state(8, {2: landed})  # zone 3
	var s := _bare(state)

	s["handler"].move_monster_as_countered(0)

	assert_int(state.players[0].monster_zone).is_equal(3)
	_assert_crushed(state, s, 2, landed)
	_teardown(s)


# --- Battle-card moves ---


func test_a_stack_moved_into_its_monsters_zone_is_crushed_at_once() -> void:
	var moved := Cards.battle(1, 5000, "MOVED")
	var state := _state(4, {1: moved})
	var s := _bare(state)

	assert_bool(s["handler"].enter_zone.move_stack(0, 1, 3)).is_true()

	_assert_crushed(state, s, 3, moved)
	_teardown(s)


func test_a_stack_swapped_into_its_monsters_zone_is_crushed_at_once() -> void:
	var moved := Cards.battle(1, 5000, "MOVED")
	var state := _state(4, {1: moved})
	var s := _bare(state)

	s["handler"].mover.swap_zones(state.players[0], 1, 3)

	assert_bool(state.players[0].zone_has_cards(1)).is_false()
	_assert_crushed(state, s, 3, moved)
	_teardown(s)


func test_a_card_placed_under_its_monsters_empty_zone_is_crushed_at_once() -> void:
	# place_card_under_zone on an empty zone leaves the card alone in it:
	# in the monster's zone, that is a battle card sharing it (11.3.2).
	var placed := Cards.battle(1, 5000, "PLACED")
	var state := _state(4, {})
	var s := _bare(state)

	s["handler"].mover.place_card_under_zone(state.players[0], placed, 3)

	_assert_crushed(state, s, 3, placed)
	_teardown(s)


func test_a_strategy_card_placed_in_its_monsters_empty_zone_is_not_crushed() -> void:
	# Crush destroys a battle card (11.3.3); a lone strategy card there is an
	# illegal card, left for the next rule actions (11.4.1).
	var placed := Cards.strategy(1, "PLACED")
	var state := _state(4, {})
	var s := _bare(state)

	s["handler"].mover.place_card_under_zone(state.players[0], placed, 3)

	assert_array(state.players[0].get_zone_stack(3)).contains_exactly([placed])
	assert_array(s["crushed"]).is_empty()
	_teardown(s)
