extends GdUnitTestSuite

## Deck builder: <Overlord> cards in the monster-deck list get a gold
## outline and a tooltip (hunterdurbin/godzilla-sim-issue-tracker#54,
## decision hunterdurbin/godzilla-sim-issue-tracker#52 row 8).

var _builder: Control


func before_test() -> void:
	_builder = auto_free(load("res://scenes/deck_builder/DeckBuilder.tscn").instantiate())
	add_child(_builder)
	_builder._game_mode = "unrestricted"
	_builder._monster_entries = [
		{"card_number": "EBP05-001", "quantity": 1},
		{"card_number": "EBP05-002", "quantity": 1},
		{"card_number": "EBP05-003", "quantity": 1},
		{"card_number": "EBP05-005", "quantity": 1},
	]
	_builder._showing_monster_tab = true
	_builder._refresh_deck_display()


func _wrapper_for(card_id: String) -> Control:
	for wrapper: Control in _builder.deck_grid.get_children():
		if wrapper.is_queued_for_deletion():
			continue
		for child in wrapper.get_children():
			if "card_data" in child and child.card_data.get("id", "") == card_id:
				return wrapper
	return null


func test_an_overlord_in_the_monster_deck_has_a_gold_outline_and_tooltip() -> void:
	var wrapper := _wrapper_for("EBP05-005")
	assert_object(wrapper).is_not_null()
	assert_object(wrapper.get_node_or_null("OverlordOutline")).is_not_null()
	assert_str(wrapper.tooltip_text).is_equal(tr("STR_DB_OVERLORD_TOOLTIP"))
	assert_str(wrapper.tooltip_text).contains("Overlord")


func test_other_monsters_have_no_overlord_outline() -> void:
	var wrapper := _wrapper_for("EBP05-003")
	assert_object(wrapper).is_not_null()
	assert_object(wrapper.get_node_or_null("OverlordOutline")).is_null()
	assert_str(wrapper.tooltip_text).is_empty()


func test_an_invalid_overlord_keeps_its_tooltip() -> void:
	# A second rank-4 card is a duplicate-rank error: both get the red border.
	_builder._monster_entries.append({"card_number": "EBP05-019", "quantity": 1})
	_builder._refresh_deck_display()
	var wrapper := _wrapper_for("EBP05-019")
	assert_object(wrapper).is_not_null()
	assert_str(wrapper.tooltip_text).is_equal(tr("STR_DB_OVERLORD_TOOLTIP"))
