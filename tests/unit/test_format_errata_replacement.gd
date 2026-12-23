extends GdUnitTestSuite

## Official errata 2026.11.20 (https://en.godzilla-cardgame.com/errata/982/):
## ESD01-016 / ESD01-016+ are recognized as EPR-004 / EPR-004+ for deck
## construction. ESD01-016 is banned in every format, Unrestricted included, and
## a deck containing it is told to use EPR-004 instead
## (FormatValidator.ERRATA_REPLACED_BY).

const ALL_FORMATS := ["rumble_west", "rumble_east", "unrestricted", "bulkzilla"]


func _errors(format_id: String, main_entries: Array) -> Array[String]:
	return FormatValidator._validate_pool_restrictions(
		FormatValidator.get_format(format_id), [], main_entries)


func test_esd01_016_is_banned_in_every_format() -> void:
	for format_id in ALL_FORMATS:
		assert_bool(FormatValidator.is_card_valid_for_format("ESD01-016", format_id)) \
			.override_failure_message("ESD01-016 legal in %s" % format_id).is_false()
		assert_bool(FormatValidator.is_card_valid_for_format("ESD01-016+", format_id)) \
			.override_failure_message("ESD01-016+ legal in %s" % format_id).is_false()


func test_epr_004_is_legal_in_every_format() -> void:
	for format_id in ALL_FORMATS:
		assert_bool(FormatValidator.is_card_valid_for_format("EPR-004", format_id)) \
			.override_failure_message("EPR-004 illegal in %s" % format_id).is_true()
		assert_bool(FormatValidator.is_card_valid_for_format("EPR-004+", format_id)) \
			.override_failure_message("EPR-004+ illegal in %s" % format_id).is_true()


func test_ban_message_names_the_replacement_in_every_format() -> void:
	for format_id in ALL_FORMATS:
		var errors := _errors(format_id, [{"card_number": "ESD01-016", "quantity": 2}])
		assert_array(errors).override_failure_message("%s: %s" % [format_id, errors]).has_size(1)
		if errors.size() == 1:
			assert_str(errors[0]).contains("ESD01-016")
			assert_str(errors[0]).contains("EPR-004")


func test_full_validate_rejects_esd01_016_in_unrestricted() -> void:
	var errors := FormatValidator.validate("unrestricted", [],
		[{"card_number": "ESD01-016", "quantity": 2}])
	var named := errors.filter(func(e: String) -> bool: return e.contains("EPR-004"))
	assert_array(named).has_size(1)


func test_reprint_suffix_gets_the_same_message() -> void:
	var errors := _errors("unrestricted", [{"card_number": "ESD01-016+", "quantity": 1}])
	assert_array(errors).has_size(1)
	if errors.size() == 1:
		assert_str(errors[0]).contains("EPR-004")


func test_banned_card_without_replacement_keeps_the_plain_message() -> void:
	# EPR-014 is banned in Rumble West with no errata replacement.
	var errors := _errors("rumble_west", [{"card_number": "EPR-014", "quantity": 1}])
	assert_array(errors).has_size(1)
	if errors.size() == 1:
		assert_str(errors[0]).not_contains("instead")


func test_epr_004_alone_is_a_clean_deck_in_every_format() -> void:
	for format_id in ALL_FORMATS:
		assert_array(_errors(format_id, [{"card_number": "EPR-004", "quantity": 4}])) \
			.override_failure_message(format_id).is_empty()


func test_replacements_are_themselves_legal() -> void:
	for banned: String in FormatValidator.ERRATA_REPLACED_BY:
		var repl: String = FormatValidator.ERRATA_REPLACED_BY[banned]
		assert_bool(FormatValidator.ERRATA_REPLACED_BY.has(repl)).is_false()
		for format_id in ALL_FORMATS:
			assert_bool(FormatValidator.is_card_valid_for_format(repl, format_id)).is_true()


func test_deck_builder_flags_esd01_016_in_every_format() -> void:
	# The deck builder marks per-card errors from get_invalid_cards; a format
	# without a card pool (Unrestricted) must flag the errata ban too.
	for format_id in ALL_FORMATS:
		var invalid := FormatValidator.get_invalid_cards(format_id, [],
			[{"card_number": "ESD01-016", "quantity": 2}])
		assert_bool(invalid.has("ESD01-016")).override_failure_message(format_id).is_true()
