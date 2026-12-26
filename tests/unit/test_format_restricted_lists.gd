extends GdUnitTestSuite

## FormatValidator restricted lists: `restricted_0` bans a card outright
## (0 copies), `restricted_1` caps it at a single copy across monster + main.


func _errors(format_id: String, main_entries: Array) -> Array[String]:
	var m := FormatValidator.get_format(format_id)
	return FormatValidator._validate_pool_restrictions(m, [], main_entries)


func _invalid(format_id: String, main_entries: Array) -> Dictionary:
	var m := FormatValidator.get_format(format_id)
	var invalid: Dictionary = {}
	FormatValidator._flag_pool_invalid(m.get("card_pool", {}), format_id, [], main_entries, invalid)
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


# --- Restricted lists key by card NAME (Q664) ---------------------------------
# Q664 "Q: If a version of the same card without the (   ), can I put 2 or more
# copies of it in my deck? A: No, you cannot." -> any printing of Oxygen
# Destroyer counts toward the one-copy limit, including future ones.

const _FAKE_OD := "EBP01-901"
const _FAKE_OTHER := "EBP01-902"


func before_test() -> void:
	CardData.CARD_TEMPLATES[_FAKE_OD] = {"id": _FAKE_OD, "name": "Oxygen Destroyer"}
	CardData.CARD_TEMPLATES[_FAKE_OTHER] = {"id": _FAKE_OTHER, "name": "Not Oxygen Destroyer"}


func after_test() -> void:
	CardData.CARD_TEMPLATES.erase(_FAKE_OD)
	CardData.CARD_TEMPLATES.erase(_FAKE_OTHER)


func test_second_printing_with_same_name_counts_toward_limit() -> void:
	var entries := [
		{"card_number": "EBP01-077", "quantity": 1},
		{"card_number": _FAKE_OD, "quantity": 1},
	]
	assert_array(_errors("rumble_west", entries)).has_size(1)
	var invalid := _invalid("rumble_west", entries)
	assert_dict(invalid).contains_keys(["EBP01-077", _FAKE_OD])


func test_plus_printing_and_new_printing_combine() -> void:
	var entries := [
		{"card_number": "EBP01-077+", "quantity": 1},
		{"card_number": _FAKE_OD, "quantity": 1},
	]
	assert_array(_errors("rumble_east", entries)).has_size(1)


func test_single_copy_of_new_printing_alone_is_fine() -> void:
	var entries := [{"card_number": _FAKE_OD, "quantity": 1}]
	assert_array(_errors("rumble_west", entries)).is_empty()


func test_different_name_does_not_count() -> void:
	var entries := [
		{"card_number": "EBP01-077", "quantity": 1},
		{"card_number": _FAKE_OTHER, "quantity": 1},
	]
	assert_array(_errors("rumble_west", entries)).is_empty()
	assert_dict(_invalid("rumble_west", entries)).is_empty()


func test_unrestricted_format_has_no_name_limit() -> void:
	var entries := [
		{"card_number": "EBP01-077", "quantity": 1},
		{"card_number": _FAKE_OD, "quantity": 1},
	]
	assert_array(_errors("unrestricted", entries)).is_empty()
	assert_dict(_invalid("unrestricted", entries)).is_empty()
