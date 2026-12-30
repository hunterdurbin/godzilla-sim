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
	for format_id: String in ["rumble_west", "rumble_east", "bulkzilla"]:
		assert_array(_errors(format_id, entries)).override_failure_message(format_id).has_size(1)
		assert_dict(_invalid(format_id, entries)).contains_keys(["EBP01-077"])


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

## The restricted-list, choice and copy-limit errors validate() raises about
## `card_id` for a main deck holding `held` plus `quantity` copies of it.
func _limit_errors(format_id: String, card_id: String, quantity: int, held: Array) -> Array[String]:
	var entries := held.duplicate()
	if quantity > 0:
		entries.append({"card_number": card_id, "quantity": quantity})
	var found: Array[String] = []
	for error: String in FormatValidator.validate(format_id, [], entries):
		for key in [FormatValidator.ERR_RESTRICTED, FormatValidator.ERR_CHOICE_RESTRICTED,
				DeckValidator.ERR_COPY_LIMIT]:
			var prefix: String = Loc.t(key).get_slice("%", 0)
			var about_copies: bool = key == DeckValidator.ERR_COPY_LIMIT \
					and error.begins_with(prefix) and card_id in error
			var about_list: bool = key != DeckValidator.ERR_COPY_LIMIT \
					and card_id in error and Loc.t(key).get_slice("%s", 1).get_slice("%", 0) in error
			if about_copies or about_list:
				found.append(error)
				break
	return found


func _assert_parity(format_id: String, card_id: String, held: Array = []) -> void:
	var limit: int = _limit(format_id, card_id, held)["limit"]
	assert_array(_limit_errors(format_id, card_id, limit, held)).override_failure_message(
			"%s %s: validate() rejects %d copies" % [format_id, card_id, limit]).is_empty()
	assert_array(_limit_errors(format_id, card_id, limit + 1, held)).override_failure_message(
			"%s %s: validate() accepts %d copies" % [format_id, card_id, limit + 1]).is_not_empty()


func test_every_listed_card_limit_matches_validate() -> void:
	var checked := 0
	for f in FormatValidator.FORMATS:
		var pool: Dictionary = f.get("card_pool", {})
		for id: String in pool.get("restricted_0", []) + pool.get("restricted_1", []):
			if not FormatValidator.is_card_valid_for_format(id, f["id"]):
				continue
			_assert_parity(f["id"], id)
			checked += 1
		for pair: Array in pool.get("choice_restricted", []):
			for i in 2:
				if not FormatValidator.is_card_valid_for_format(pair[i], f["id"]):
					continue
				_assert_parity(f["id"], pair[i])
				_assert_parity(f["id"], pair[i], [{"card_number": pair[1 - i], "quantity": 1}])
				checked += 1
	assert_int(checked).is_greater(0)


func test_out_of_format_card_has_limit_zero() -> void:
	assert_bool(FormatValidator.is_card_valid_for_format("EBP01-004", "bulkzilla")).is_false()
	assert_dict(_limit("bulkzilla", "EBP01-004")).is_equal({"limit": 0, "partner": ""})
	# Errata-replaced numbers are banned in every format.
	assert_int(_limit("unrestricted", "ESD01-016")["limit"]).is_equal(0)


func test_unlimited_copies_card_is_capped_in_validation() -> void:
	var id := _unlimited_card_id()
	_assert_parity("unrestricted", id)
	var over := [{"card_number": id, "quantity": DeckValidator.UNLIMITED_COPIES + 1}]
	assert_dict(DeckValidator.get_invalid_cards([], over)).contains_keys([id])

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


func _unlimited_card_id() -> String:
	for cid: String in CardData.CARD_TEMPLATES:
		if CardData.CARD_TEMPLATES[cid].get("unlimited_copies", false):
			return cid
	return ""


func test_unlimited_copies_card_keeps_its_high_limit() -> void:
	var id := _unlimited_card_id()
	assert_str(id).is_not_empty()
	assert_int(_limit("unrestricted", id)["limit"]).is_equal(DeckValidator.UNLIMITED_COPIES)
