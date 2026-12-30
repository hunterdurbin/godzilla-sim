extends GdUnitTestSuite

## FormatValidator "unrestricted" (formerly "no_rules"): every implemented
## card is legal (spoiled sets land here before any Rumble pool) except the
## FormatValidator.ERRATA_REPLACED_BY ones, no other ban/restricted lists
## apply, and standard deck-building rules still do.


func test_legacy_no_rules_id_maps_to_unrestricted() -> void:
	assert_str(FormatValidator.normalize_format_id("no_rules")).is_equal("unrestricted")
	assert_str(FormatValidator.get_format("no_rules").get("id", "")).is_equal("unrestricted")


## EXX01 stands for a newly spoiled set: no Rumble format names it yet.
func test_spoiled_sets_are_unrestricted_only() -> void:
	for card in ["EXX01-005", "EXX01-007"]:
		assert_bool(FormatValidator.is_card_valid_for_format(card, "unrestricted")).is_true()
		assert_bool(FormatValidator.is_card_valid_for_format(card, "rumble_west")).is_false()
		assert_bool(FormatValidator.is_card_valid_for_format(card, "rumble_east")).is_false()
		assert_bool(FormatValidator.is_card_valid_for_format(card, "bulkzilla")).is_false()


func test_banned_cards_are_legal_in_unrestricted() -> void:
	# restricted_0 in every Rumble format; no lists in unrestricted.
	var entries := [{"card_number": "EBP01-079", "quantity": 1}]
	assert_dict(FormatValidator.get_invalid_cards("unrestricted", [], entries)).is_empty()
	assert_dict(FormatValidator.get_invalid_cards("rumble_west", [], entries)).contains_keys(["EBP01-079"])


func test_unrestricted_enforces_copy_limit_and_deck_rules() -> void:
	var entries := [{"card_number": "EBP01-018", "quantity": 5}]
	assert_dict(FormatValidator.get_invalid_cards("unrestricted", [], entries)).contains_keys(["EBP01-018"])
	# Not a legal deck either (no monsters, 5-card main deck).
	assert_array(FormatValidator.validate("unrestricted", [], entries)).is_not_empty()


func test_spoiled_sets_lists_sets_outside_every_rumble_pool() -> void:
	var ids := ["EBP01-001", "ESD02-004", "EXX01-005", "EXX01-007", "EXX03-002", "RAGE-001"]
	assert_array(FormatValidator.get_spoiled_sets(ids)).contains_exactly(["EXX01", "EXX03"])
