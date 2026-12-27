extends GdUnitTestSuite

## DeckCheck: the check of a deck before a match starts
## (hunterdurbin/godzilla-sim-issue-tracker#383): its shape, then the format's
## rules, for the lobbies, the server's rooms and a rematch alike.

const Decks := preload("res://tests/fixtures/deck_payloads.gd")
const DecklistManagerScript := preload("res://scripts/cards/decklist_manager.gd")
const FORMATS: Array[String] = ["", "unrestricted"]
## THIRDS entries of THIRD cards each are exactly MAX_QUANTITY cards.
const THIRDS := 3
const THIRD := 333


func test_a_legal_deck_passes_with_its_entries() -> void:
	for format_id in FORMATS:
		var check := DeckCheck.check(format_id, Decks.legal("Mine"))

		assert_int(check.state).is_equal(DeckCheck.State.LEGAL)
		assert_array(check.errors).is_empty()
		assert_str(check.deck_name).is_equal("Mine")
		assert_array(check.monster).is_equal(Decks.legal()["monster"])
		assert_array(check.main).is_equal(Decks.legal()["main"])


## JSON turns 4 into 4.0; the entries kept are whole numbers again.
func test_whole_number_floats_pass_as_ints() -> void:
	var check := DeckCheck.check("", Decks.over_the_wire(Decks.legal()))

	assert_int(check.state).is_equal(DeckCheck.State.LEGAL)
	for entry: Dictionary in check.monster + check.main:
		assert_int(typeof(entry["quantity"])).is_equal(TYPE_INT)


func test_a_deck_of_the_wrong_size_is_not_legal_and_says_why() -> void:
	var check := DeckCheck.check("", Decks.too_small())

	assert_int(check.state).is_equal(DeckCheck.State.NOT_LEGAL)
	assert_array(check.errors).is_not_empty()


func test_zero_and_negative_counts_are_not_legal() -> void:
	for quantity: Variant in [0, -1, -4.0, 0.0]:
		var check := DeckCheck.check("", Decks.with_quantity(quantity))

		assert_int(check.state).override_failure_message(str(quantity)).is_equal(DeckCheck.State.NOT_LEGAL)
		var id := str(Decks.legal()["main"][0]["card_number"])
		assert_str(check.errors[0]).is_equal(Loc.t(DeckValidator.ERR_BAD_QUANTITY) % [id, int(quantity)])


func test_the_monster_deck_takes_no_bad_count_either() -> void:
	for quantity: int in [0, -1]:
		var payload := Decks.legal()
		var extra := {"card_number": payload["monster"][0]["card_number"], "quantity": quantity}
		(payload["monster"] as Array).append(extra)

		var check := DeckCheck.check("", payload)

		assert_array(check.errors).contains_exactly(
				[Loc.t(DeckValidator.ERR_BAD_QUANTITY) % [extra["card_number"], quantity]])


## Two entries of one card that sum to an allowed count are still refused.
func test_a_negative_entry_does_not_offset_another() -> void:
	var check := DeckCheck.check("", Decks.split(10, -6))

	assert_int(check.state).is_equal(DeckCheck.State.NOT_LEGAL)


func test_an_unknown_card_is_not_legal() -> void:
	var payload := Decks.legal()
	payload["main"][0]["card_number"] = "NOPE-001"

	assert_int(DeckCheck.check("", payload).state).is_equal(DeckCheck.State.NOT_LEGAL)


func test_a_count_that_is_no_whole_number_is_unreadable() -> void:
	for quantity: Variant in [1.5, "4", null, true, [], {}, INF, NAN, 1.0e30, -1.0e30, DeckCheck.MAX_QUANTITY + 1]:
		var check := DeckCheck.check("", Decks.with_quantity(quantity))

		assert_int(check.state).override_failure_message(str(quantity)).is_equal(DeckCheck.State.UNREADABLE)
		assert_array(check.main).is_empty()


## A deck has at most MAX_ENTRIES entries and MAX_QUANTITY cards per section
## to be read.
func test_a_section_is_read_up_to_its_limits() -> void:
	assert_int(THIRDS * THIRD).is_equal(DeckCheck.MAX_QUANTITY)
	for section: String in ["monster", "main"]:
		for size: Array in [[DeckCheck.MAX_ENTRIES, 1], [1, DeckCheck.MAX_QUANTITY], [DeckCheck.MAX_ENTRIES, 0],
				[THIRDS, THIRD], [THIRDS, -THIRD]]:
			var check := DeckCheck.check("", Decks.with_entries(section, size[0], size[1]))

			assert_int(check.state).override_failure_message("%s %s" % [section, size]) \
					.is_equal(DeckCheck.State.NOT_LEGAL)
			assert_array(check.errors).is_not_empty()


func test_a_section_past_its_limits_is_unreadable() -> void:
	for section: String in ["monster", "main"]:
		for size: Array in [[DeckCheck.MAX_ENTRIES + 1, 1], [DeckCheck.MAX_ENTRIES + 1, 0],
				[THIRDS, THIRD + 1], [THIRDS, -THIRD - 1]]:
			var check := DeckCheck.check("", Decks.with_entries(section, size[0], size[1]))

			assert_int(check.state).override_failure_message("%s %s" % [section, size]) \
					.is_equal(DeckCheck.State.UNREADABLE)
			assert_array(check.monster + check.main + check.errors).is_empty()


## The signs of the counts don't offset each other in the total.
func test_the_total_counts_every_entry_whatever_its_sign() -> void:
	assert_int(DeckCheck.check("", Decks.split(DeckCheck.MAX_QUANTITY, -1)).state).is_equal(DeckCheck.State.UNREADABLE)


## A saved deck still being built says what is wrong with it, up to one entry
## per card.
func test_an_unfinished_or_oversized_deck_keeps_its_exact_reason() -> void:
	for size: int in [0, 1, 49, 51, 60, 120]:
		var check := DeckCheck.check("", Decks.with_entries("main", size, 1))

		assert_int(check.state).is_equal(DeckCheck.State.NOT_LEGAL)
		assert_array(check.errors).contains([Loc.t(DeckValidator.ERR_MAIN_COUNT) % size])


func test_malformed_decks_are_unreadable() -> void:
	var legal := Decks.legal()
	for payload: Variant in [null, 3, "deck", [], {}, {"monster": legal["monster"]}, {"main": legal["main"]},
			{"monster": {}, "main": legal["main"]}, {"monster": legal["monster"], "main": "x"},
			{"monster": legal["monster"], "main": ["EBP01-001"]},
			{"monster": legal["monster"], "main": [{}]},
			{"monster": legal["monster"], "main": [{"card_number": 7, "quantity": 4}]},
			{"monster": legal["monster"], "main": [{"card_number": "EBP01-001"}]}]:
		assert_int(DeckCheck.check("", payload).state) \
				.override_failure_message(str(payload)).is_equal(DeckCheck.State.UNREADABLE)


func test_a_deck_name_that_is_no_text_reads_as_empty() -> void:
	var payload := Decks.legal()
	payload["deck_name"] = ["x"]

	var check := DeckCheck.check("", payload)

	assert_int(check.state).is_equal(DeckCheck.State.LEGAL)
	assert_str(check.deck_name).is_empty()


func test_from_json_reads_a_deck_and_refuses_other_text() -> void:
	assert_int(DeckCheck.from_json("", JSON.stringify(Decks.legal())).state).is_equal(DeckCheck.State.LEGAL)
	for text: String in ["", "not json", "null", "[]", "3", "{}", "{\"monster\":"]:
		assert_int(DeckCheck.from_json("", text).state) \
				.override_failure_message(text).is_equal(DeckCheck.State.UNREADABLE)


## With no format (LAN, a private room) only the deck-building rules apply; a
## format adds its card pool and restricted lists.
func test_the_formats_lists_apply_only_in_that_format() -> void:
	var payload := Decks.legal()
	var id := ""
	for entry: Dictionary in payload["main"]:
		if not FormatValidator.is_card_valid_for_format(entry["card_number"], "bulkzilla"):
			id = entry["card_number"]
	assert_str(id).override_failure_message("the fixture needs a card outside BULKZILLA").is_not_empty()

	assert_int(DeckCheck.check("", payload).state).is_equal(DeckCheck.State.LEGAL)
	assert_int(DeckCheck.check("bulkzilla", payload).state).is_equal(DeckCheck.State.NOT_LEGAL)


## What another player is told: whether the deck is legal, not what is wrong.
func test_the_state_others_see_names_no_kind_of_problem() -> void:
	assert_int(DeckCheck.shown_to_others(DeckCheck.State.NONE)).is_equal(DeckCheck.State.NONE)
	assert_int(DeckCheck.shown_to_others(DeckCheck.State.LEGAL)).is_equal(DeckCheck.State.LEGAL)
	assert_int(DeckCheck.shown_to_others(DeckCheck.State.NOT_LEGAL)).is_equal(DeckCheck.State.NOT_LEGAL)
	assert_int(DeckCheck.shown_to_others(DeckCheck.State.UNREADABLE)).is_equal(DeckCheck.State.NOT_LEGAL)


func test_the_validator_flags_the_card_with_a_bad_count() -> void:
	var payload := Decks.with_quantity(-1)
	var id := str(payload["main"][0]["card_number"])

	assert_bool(DeckValidator.get_invalid_cards(payload["monster"], payload["main"]).has(id)).is_true()


## The deck builder's and starter decks' files load as they did, and pass the
## same check as before a match.
func test_saved_starter_decks_pass() -> void:
	var texts: Dictionary = DecklistManagerScript.default_decklist_texts()
	for deck_name: String in texts:
		var data: Dictionary = DecklistManagerScript.parse_decklist_text(texts[deck_name])
		assert_int(DeckCheck.check("", data).state).override_failure_message(deck_name) \
				.is_equal(DeckCheck.State.LEGAL)
