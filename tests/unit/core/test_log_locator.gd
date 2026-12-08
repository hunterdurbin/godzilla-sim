extends GdUnitTestSuite

## LogLocator (hunterdurbin/godzilla-sim-issue-tracker#131): what a log
## hover outlines, against the PlayerStates shown (rows H1, H2, H4, H5, H8).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func _resolve(role: String, loc: Dictionary, id: String, players: Array) -> String:
	return str(LogLocator.resolve(LogLocator.target(role, loc, id), players)["mode"])


func _zone(side: int, i: int) -> Dictionary:
	return LogPlace.location(side, LogPlace.AREA_ZONE, i)


# --- Row H1: still visible → the card; gone → the zone or area --------------

func test_a_card_still_on_top_of_its_zone_is_outlined_itself() -> void:
	var state := States.make_state({"p1": {"zone_cards": {3: Cards.battle(1, 5000, "K_0_1")}}})
	assert_str(_resolve(LogLocator.ROLE_DEST, _zone(1, 3), "K_0_1", state.players)).is_equal(LogLocator.MODE_CARD)


func test_a_card_that_left_its_zone_outlines_the_zone_even_when_another_card_is_there() -> void:
	# Row H9: the origin of a past entry still shows on an unrelated zone.
	var state := States.make_state({"p1": {"zone_cards": {3: Cards.battle(1, 5000, "LATER_0_9")}}})
	assert_str(_resolve(LogLocator.ROLE_ORIGIN, _zone(1, 3), "K_0_1", state.players)).is_equal(LogLocator.MODE_AREA)


func test_the_top_of_the_discard_pile_is_outlined_itself() -> void:
	var state := States.make_state()
	state.players[0].add_to_discard(Cards.battle(1, 5000, "OLD_0_1"))
	state.players[0].add_to_discard(Cards.battle(1, 5000, "TOP_0_2"))
	var pile := LogPlace.location(0, LogPlace.AREA_DISCARD)
	assert_str(_resolve(LogLocator.ROLE_DEST, pile, "TOP_0_2", state.players)).is_equal(LogLocator.MODE_CARD)


func test_the_monster_standing_in_a_zone_is_the_card_there() -> void:
	var monster := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "MON_0_1")
	var state := States.make_state({"p0": {"current_monster": monster, "monster_zone": 4}})
	assert_str(_resolve(LogLocator.ROLE_AT, _zone(0, 3), "MON_0_1", state.players)).is_equal(LogLocator.MODE_CARD)
	assert_str(_resolve(LogLocator.ROLE_AT, LogPlace.location(0, LogPlace.AREA_MONSTER), "MON_0_1",
			state.players)).is_equal(LogLocator.MODE_CARD)


func test_a_target_without_a_card_outlines_the_location() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "B_0_1")}}})
	assert_str(_resolve(LogLocator.ROLE_DEST, _zone(0, 3), "", state.players)).is_equal(LogLocator.MODE_AREA)


# --- Row H2: still there but buried → the area only, no badge ---------------
# (hunterdurbin/godzilla-sim-issue-tracker#123 row 29)

func test_a_card_buried_in_the_discard_pile_outlines_the_pile() -> void:
	var state := States.make_state()
	state.players[1].add_to_discard(Cards.battle(1, 5000, "KUMONGA_1_3"))
	state.players[1].add_to_discard(Cards.battle(1, 5000, "HEDORAH_1_4"))
	var pile := LogPlace.location(1, LogPlace.AREA_DISCARD)
	assert_str(_resolve(LogLocator.ROLE_DEST, pile, "KUMONGA_1_3", state.players)).is_equal(LogLocator.MODE_AREA)


func test_a_card_under_the_monster_outlines_the_monster_area() -> void:
	var state := States.make_state()
	state.players[1].push_under_monster(Cards.battle(1, 5000, "KAMACURAS_1_2"))
	var monster_area := LogPlace.location(1, LogPlace.AREA_MONSTER)
	assert_str(_resolve(LogLocator.ROLE_DEST, monster_area, "KAMACURAS_1_2", state.players)) \
			.is_equal(LogLocator.MODE_AREA)


func test_a_card_under_a_zone_card_outlines_the_zone() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "UNDER_0_1")}}})
	state.players[0].push_zone_card(3, Cards.battle(1, 5000, "TOP_0_2"))
	assert_str(_resolve(LogLocator.ROLE_DEST, _zone(0, 3), "UNDER_0_1", state.players)).is_equal(LogLocator.MODE_AREA)


func test_a_card_under_a_strategy_card_outlines_the_strategy_zone() -> void:
	var strategy := Cards.strategy(1, "S_0_1")
	var state := States.make_state({"p0": {"strategy_zones": [strategy]}})
	state.players[0].strategy_zone_stacks[0].append(Cards.battle(1, 5000, "HELD_0_2"))
	var loc := LogPlace.location(0, LogPlace.AREA_STRATEGY, 0)
	assert_str(_resolve(LogLocator.ROLE_DEST, loc, "HELD_0_2", state.players)).is_equal(LogLocator.MODE_AREA)
	assert_str(_resolve(LogLocator.ROLE_AT, loc, "S_0_1", state.players)).is_equal(LogLocator.MODE_CARD)


# --- Row H5: hidden areas → the area widget, for either seat -----------------

func test_a_hidden_area_is_outlined_as_an_area_even_for_your_own_hand() -> void:
	var card := Cards.battle(1, 5000, "IN_HAND_0_1")
	var state := States.make_state({"p0": {"hand": [card], "main_deck": [Cards.battle(1, 5000, "D_0_2")]}})
	assert_str(_resolve(LogLocator.ROLE_DEST, LogPlace.location(0, LogPlace.AREA_HAND), "IN_HAND_0_1",
			state.players)).is_equal(LogLocator.MODE_AREA)
	assert_str(_resolve(LogLocator.ROLE_ORIGIN, LogPlace.location(0, LogPlace.AREA_DECK), "D_0_2",
			state.players)).is_equal(LogLocator.MODE_AREA)
	assert_str(_resolve(LogLocator.ROLE_ORIGIN, LogPlace.location(1, LogPlace.AREA_MONSTER_DECK), "",
			state.players)).is_equal(LogLocator.MODE_AREA)


# --- Row H8: a location the replay snapshot lacks → the area -----------------

func test_a_location_missing_from_the_snapshot_falls_back_to_the_area() -> void:
	var state := States.make_state()
	var third_strategy := LogPlace.location(0, LogPlace.AREA_STRATEGY, 2) # only 2 strategy zones
	assert_str(_resolve(LogLocator.ROLE_DEST, third_strategy, "S_0_1", state.players)).is_equal(LogLocator.MODE_AREA)
	# A snapshot with only one side.
	assert_str(_resolve(LogLocator.ROLE_DEST, _zone(1, 3), "K_1_1", [state.players[0]])) \
			.is_equal(LogLocator.MODE_AREA)
	# No snapshot at all.
	assert_str(_resolve(LogLocator.ROLE_DEST, _zone(1, 3), "K_1_1", [])).is_equal(LogLocator.MODE_AREA)


# --- Row H4: a row outlines the entry, a chip narrows to its card -----------

func _destroy_token() -> Dictionary:
	var token := GameLog.effect_destroyed_card(0, "SRC_0_1", 1, 2, "K_1_5")
	token[LogPlace.KEY_PLACES] = {"destroyed_id": {
		LogPlace.KEY_ORIGIN: _zone(1, 2),
		LogPlace.KEY_DEST: LogPlace.location(1, LogPlace.AREA_DISCARD),
	}}
	return token


func test_a_chip_names_its_card_origin_and_destination() -> void:
	var targets := LogLocator.chip_targets(_destroy_token(), "K_1_5")
	assert_int(targets.size()).is_equal(2)
	assert_dict(targets[0]).is_equal(LogLocator.target(LogLocator.ROLE_ORIGIN, _zone(1, 2), "K_1_5"))
	assert_dict(targets[1]).is_equal(LogLocator.target(LogLocator.ROLE_DEST,
			LogPlace.location(1, LogPlace.AREA_DISCARD), "K_1_5"))
	# The source card is not a chip of this line: no targets.
	assert_int(LogLocator.chip_targets(_destroy_token(), "SRC_0_1").size()).is_equal(0)


func test_a_multi_card_row_lists_every_card_and_a_chip_only_its_own() -> void:
	var token := GameLog.effect_milled_cards(0, "", [{"id": "A_0_1"}, {"id": "B_0_2"}] as Array[Dictionary])
	var deck_to_discard := {LogPlace.KEY_ORIGIN: LogPlace.location(0, LogPlace.AREA_DECK),
			LogPlace.KEY_DEST: LogPlace.location(0, LogPlace.AREA_DISCARD)}
	token[LogPlace.KEY_PLACES] = {"milled_ids": [deck_to_discard, deck_to_discard]}
	assert_int(LogLocator.row_targets(token).size()).is_equal(4)
	var chip := LogLocator.chip_targets(token, "B_0_2")
	assert_int(chip.size()).is_equal(2)
	assert_str(str(chip[1]["id"])).is_equal("B_0_2")


func test_an_ability_resolution_row_outlines_its_source_card_where_it_resolved() -> void:
	var token := GameLog.ability_resolved(0, "RODAN_0_3", "on_enter")
	token[LogPlace.KEY_PLACES] = {"card_id": {LogPlace.KEY_AT: _zone(0, 2)}}
	var row := LogLocator.row_targets(token)
	assert_int(row.size()).is_equal(1)
	assert_dict(row[0]).is_equal(LogLocator.target(LogLocator.ROLE_AT, _zone(0, 2), "RODAN_0_3"))


func test_a_counted_draw_outlines_the_deck_and_the_hand() -> void:
	var row := LogLocator.row_targets(GameLog.cards_drawn(1, 2))
	assert_int(row.size()).is_equal(2)
	assert_dict(row[0]).is_equal(LogLocator.target(LogLocator.ROLE_ORIGIN, LogPlace.location(1, LogPlace.AREA_DECK)))
	assert_dict(row[1]).is_equal(LogLocator.target(LogLocator.ROLE_DEST, LogPlace.location(1, LogPlace.AREA_HAND)))


func test_a_hidden_card_on_the_live_wire_is_outlined_by_its_areas_only() -> void:
	var token := GameLog.effect_added_card_to_hand(0, "", "SECRET_0_7", true)
	token[LogPlace.KEY_PLACES] = {"card_id": {LogPlace.KEY_ORIGIN: LogPlace.location(0, LogPlace.AREA_DECK),
			LogPlace.KEY_DEST: LogPlace.location(0, LogPlace.AREA_HAND)}}
	var row := LogLocator.row_targets(GameLog.for_broadcast(token))
	assert_int(row.size()).is_equal(2)
	for t: Dictionary in row:
		assert_str(str(t["id"])).is_empty()
		assert_bool(LogPlace.is_hidden_area(t["loc"])).is_true()


func test_a_monster_move_outlines_both_zones() -> void:
	var row := LogLocator.row_targets(GameLog.monster_moved(1, 3, 9))
	assert_int(row.size()).is_equal(2)
	assert_dict(row[0]["loc"]).is_equal(_zone(1, 2))
	assert_dict(row[1]["loc"]).is_equal(_zone(1, 7)) # past zone 8 is drawn at zone 8


func test_places_read_back_from_json_still_match() -> void:
	# Replays and the wire may turn ints into floats.
	var loc := JSON.parse_string(JSON.stringify(_zone(1, 3))) as Dictionary
	assert_bool(LogPlace.same(loc, _zone(1, 3))).is_true()
	var state := States.make_state({"p1": {"zone_cards": {3: Cards.battle(1, 5000, "K_1_1")}}})
	assert_str(_resolve(LogLocator.ROLE_DEST, loc, "K_1_1", state.players)).is_equal(LogLocator.MODE_CARD)
