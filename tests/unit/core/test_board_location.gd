extends GdUnitTestSuite

## BoardLocation: the one place-on-the-board value — ModifierBreakdown's
## `src_loc` and a Total breakdown Share's location
## (hunterdurbin/godzilla-sim-issue-tracker#238).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


func test_of_card_names_the_strategy_slot_and_seat() -> void:
	var first := Cards.strategy(1, "S-A")
	var second := Cards.strategy(1, "S-B")
	var state := States.make_state({"p1": {"strategy_zones": [first, second]}})
	assert_dict(BoardLocation.of_card(state, 1, second)).is_equal(BoardLocation.strategy(1, 1))
	assert_dict(BoardLocation.of_card(state, 1, first)).is_equal(BoardLocation.strategy(1, 0))


func test_of_card_names_zones_and_the_monster() -> void:
	var battle := Cards.battle(1, 1000, "B")
	var state := States.make_state({"p0": {"zone_cards": {4: battle}}})
	assert_dict(BoardLocation.of_card(state, 0, battle)).is_equal(BoardLocation.zone(0, 4))
	assert_dict(BoardLocation.of_card(state, 0, state.players[0].current_monster)) \
			.is_equal(BoardLocation.monster(0))


func test_a_card_off_the_board_has_no_location() -> void:
	var state := States.make_state({})
	var loc := BoardLocation.of_card(state, 0, Cards.battle(1, 1000, "HAND"))
	assert_bool(BoardLocation.is_on_board(loc)).is_false()


func test_read_restores_ints_and_drops_old_strings() -> void:
	var from_json: Variant = JSON.parse_string(JSON.stringify(BoardLocation.zone(1, 6)))
	assert_dict(BoardLocation.read(from_json)).is_equal(BoardLocation.zone(1, 6))
	assert_bool(BoardLocation.is_on_board(BoardLocation.read("z3"))).is_false()
	assert_bool(BoardLocation.is_on_board(BoardLocation.read(null))).is_false()


func test_same_compares_seat_area_and_index() -> void:
	assert_bool(BoardLocation.same(BoardLocation.strategy(0, 1), BoardLocation.strategy(0, 1))).is_true()
	assert_bool(BoardLocation.same(BoardLocation.strategy(0, 1), BoardLocation.strategy(1, 1))).is_false()
	assert_bool(BoardLocation.same(BoardLocation.NONE, BoardLocation.NONE)).is_false()


func test_a_strategy_field_source_names_its_slot() -> void:
	# EBP04-082 in strategy slot 2 (index 1): its +3000 entry names that slot.
	var buffed := Cards.battle(2, 4000, "PLAIN-1")
	var state := States.make_state({"p0": {
		"zone_cards": {1: buffed},
		"strategy_zones": [{}, Real.instance("EBP04-082")],
	}})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	var entry: Dictionary = handler.queries.get_zone_cp_breakdown(0)[1][0]
	assert_dict(entry["src_loc"]).is_equal(BoardLocation.strategy(0, 1))
