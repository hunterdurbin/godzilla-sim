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


# --- get_card_limit: the deck builder's per-card limit query ---

func _limit(format_id: String, card_id: String, main_entries: Array = [],
		monster_entries: Array = []) -> Dictionary:
	return FormatValidator.get_card_limit(format_id, card_id, monster_entries, main_entries)


func test_limit_is_four_for_an_unlisted_card() -> void:
	assert_dict(_limit("rumble_west", "ESD01-010")).is_equal({"limit": 4, "partner": ""})


func test_limit_of_a_restricted_0_card_is_zero_in_every_printing() -> void:
	for format_id in ["rumble_west", "rumble_east", "bulkzilla"]:
		assert_int(_limit(format_id, "EBP01-079")["limit"]).is_equal(0)
		assert_int(_limit(format_id, "EBP03-016+")["limit"]).is_equal(0)


func test_limit_of_a_restricted_1_card_is_one() -> void:
	assert_int(_limit("rumble_west", "EBP01-077")["limit"]).is_equal(1)
	assert_int(_limit("rumble_east", "EBP01-077+")["limit"]).is_equal(1)
	# Bulkzilla lists nothing as restricted_1.
	assert_int(_limit("bulkzilla", "EBP01-077")["limit"]).is_equal(4)


func test_unrestricted_has_no_format_limits() -> void:
	for id in ["EBP01-079", "EBP03-016", "EBP01-077"]:
		assert_int(_limit("unrestricted", id)["limit"]).is_equal(4)
	var main := [{"card_number": "EBP02-003", "quantity": 1}]
	assert_dict(_limit("unrestricted", "EBP03-035", main)).is_equal({"limit": 4, "partner": ""})


func test_choice_pair_alone_has_the_normal_limit() -> void:
	assert_int(_limit("rumble_west", "EBP02-003")["limit"]).is_equal(4)
	var main := [{"card_number": "EBP02-003", "quantity": 2}]
	assert_int(_limit("rumble_west", "EBP02-003", main)["limit"]).is_equal(4)


func test_choice_partner_in_either_deck_drops_the_limit_to_zero() -> void:
	var held := [{"card_number": "EBP02-003+", "quantity": 1}]
	var blocked := {"limit": 0, "partner": "EBP02-003"}
	assert_dict(_limit("rumble_west", "EBP03-035", held)).is_equal(blocked)
	assert_dict(_limit("rumble_west", "EBP03-035", [], held)).is_equal(blocked)
	var other := [{"card_number": "EBP03-035", "quantity": 1}]
	assert_dict(_limit("rumble_east", "EBP02-003", other)).is_equal(
			{"limit": 0, "partner": "EBP03-035"})


func test_unlimited_copies_card_keeps_its_high_limit() -> void:
	var id := ""
	for cid: String in CardData.CARD_TEMPLATES:
		if CardData.CARD_TEMPLATES[cid].get("unlimited_copies", false):
			id = cid
			break
	assert_str(id).is_not_empty()
	assert_int(_limit("unrestricted", id)["limit"]).is_equal(DeckValidator.UNLIMITED_COPIES)
