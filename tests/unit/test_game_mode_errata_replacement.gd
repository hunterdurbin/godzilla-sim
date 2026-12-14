extends GdUnitTestSuite

## Official errata 2026.11.20 (https://en.godzilla-cardgame.com/errata/982/):
## ESD01-016 / ESD01-016+ are recognized as EPR-004 / EPR-004+ for deck
## construction. Both Rumble formats ban ESD01-016 and a deck containing it is
## told to use EPR-004 instead (`card_pool.replaced_by`); Unrestricted still
## allows ESD01-016, and BULKZILLA adds EPR-004 to its pool beside it.

const RUMBLE := ["rumble_west", "rumble_east"]


func _errors(mode: String, main_entries: Array) -> Array[String]:
	return GameModeValidator._validate_pool_restrictions(
		GameModeValidator.get_mode(mode), [], main_entries)


func test_esd01_016_is_banned_in_both_rumble_formats() -> void:
	for mode in RUMBLE:
		assert_bool(GameModeValidator.is_card_valid_for_mode("ESD01-016", mode)).is_false()
		assert_bool(GameModeValidator.is_card_valid_for_mode("ESD01-016+", mode)).is_false()


func test_epr_004_is_legal_in_both_rumble_formats() -> void:
	for mode in RUMBLE:
		assert_bool(GameModeValidator.is_card_valid_for_mode("EPR-004", mode)).is_true()
		assert_bool(GameModeValidator.is_card_valid_for_mode("EPR-004+", mode)).is_true()


func test_unrestricted_still_allows_esd01_016() -> void:
	assert_bool(GameModeValidator.is_card_valid_for_mode("ESD01-016", "unrestricted")).is_true()


func test_ban_message_names_the_replacement() -> void:
	for mode in RUMBLE:
		var errors := _errors(mode, [{"card_number": "ESD01-016", "quantity": 2}])
		assert_array(errors).has_size(1)
		assert_str(errors[0]).contains("ESD01-016")
		assert_str(errors[0]).contains("EPR-004")


func test_reprint_suffix_gets_the_same_message() -> void:
	var errors := _errors("rumble_west", [{"card_number": "ESD01-016+", "quantity": 1}])
	assert_array(errors).has_size(1)
	assert_str(errors[0]).contains("EPR-004")


func test_banned_card_without_replacement_keeps_the_plain_message() -> void:
	# EPR-014 is banned in Rumble West with no errata replacement.
	var errors := _errors("rumble_west", [{"card_number": "EPR-014", "quantity": 1}])
	assert_array(errors).has_size(1)
	assert_str(errors[0]).not_contains("instead")


func test_epr_004_alone_is_a_clean_deck_in_both_formats() -> void:
	for mode in RUMBLE:
		assert_array(_errors(mode, [{"card_number": "EPR-004", "quantity": 4}])).is_empty()


func test_replacements_point_at_cards_legal_in_the_same_format() -> void:
	for m in GameModeValidator.MODES:
		var pool: Dictionary = m.get("card_pool", {})
		for banned in pool.get("replaced_by", {}):
			var repl: String = pool["replaced_by"][banned]
			assert_bool(GameModeValidator.is_card_valid_for_mode(banned, m.id)).is_false()
			assert_bool(GameModeValidator.is_card_valid_for_mode(repl, m.id)).is_true()
