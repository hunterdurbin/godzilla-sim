extends GdUnitTestSuite

## FormatValidator restricted lists: `restricted_0` bans a card outright
## (0 copies), `restricted_1` caps it at a single copy across monster + main.


func _errors(format_id: String, main_entries: Array) -> Array[String]:
	var m := FormatValidator.get_format(format_id)
	return FormatValidator._validate_pool_restrictions(m, [], main_entries)


func _invalid(format_id: String, main_entries: Array) -> Dictionary:
	var m := FormatValidator.get_format(format_id)
	var invalid: Dictionary = {}
	FormatValidator._flag_pool_invalid(m["card_pool"], format_id, [], main_entries, invalid)
	return invalid


func test_restricted_0_cards_listed_in_all_three_formats() -> void:
	for format_id in ["rumble_west", "rumble_east", "bulkzilla"]:
		var pool: Dictionary = FormatValidator.get_format(format_id)["card_pool"]
		assert_array(pool["restricted_0"]).contains(["EBP01-079", "EBP03-016"])
		assert_array(pool["restricted_1"]).not_contains(["EBP01-079", "EBP03-016"])


func test_restricted_0_single_copy_is_an_error() -> void:
	var entries := [{"card_number": "EBP01-079", "quantity": 1}]
	assert_array(_errors("rumble_west", entries)).has_size(1)
	assert_dict(_invalid("rumble_west", entries)).contains_keys(["EBP01-079"])


func test_restricted_1_single_copy_is_fine() -> void:
	var entries := [{"card_number": "EBP01-077", "quantity": 1}]
	assert_array(_errors("rumble_west", entries)).is_empty()
	assert_dict(_invalid("rumble_west", entries)).is_empty()


func test_restricted_1_two_copies_is_an_error() -> void:
	var entries := [{"card_number": "EBP01-077", "quantity": 2}]
	assert_array(_errors("rumble_east", entries)).has_size(1)
	assert_dict(_invalid("rumble_east", entries)).contains_keys(["EBP01-077"])


func test_bulkzilla_bans_restricted_0_cards() -> void:
	var entries := [{"card_number": "EBP03-016", "quantity": 1}]
	assert_array(_errors("bulkzilla", entries)).has_size(1)


func test_every_listed_id_exists() -> void:
	for f in FormatValidator.FORMATS:
		var pool: Dictionary = f.get("card_pool", {})
		var ids: Array = []
		ids.append_array(pool.get("restricted_0", []))
		ids.append_array(pool.get("restricted_1", []))
		for pair in pool.get("choice_restricted", []):
			ids.append_array(pair)
		for id in ids:
			assert_bool(CardData.CARD_TEMPLATES.has(id)).override_failure_message("%s: unknown id %s" % [f["id"], id]).is_true()


func test_same_named_different_cards_stay_legal() -> void:
	# Names aren't unique: these share a name with restricted cards but are not them.
	for id in ["EBP03-017", "EBP04-015", "EPR-020", "EPR-019"]:
		var entries := [{"card_number": id, "quantity": 1}]
		for format_id in ["rumble_east", "rumble_west"]:
			if FormatValidator.is_card_valid_for_format(id, format_id):
				assert_array(_errors(format_id, entries)).is_empty()
				assert_dict(_invalid(format_id, entries)).is_empty()
