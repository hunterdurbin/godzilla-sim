extends GdUnitTestSuite

## The ready-made "Starter Deck - ..." decklists DecklistManager seeds on a
## fresh profile: each must pass deck validation with the official 4-card
## monster deck + 50-card main deck. Reads the static seed table only, so
## nothing here touches user://decklists.

const DecklistManagerScript := preload("res://scripts/cards/decklist_manager.gd")

const STARTER_DECKS: Array[String] = [
	"Starter Deck - Godzilla Minus One",
	"Starter Deck - Heisei Series Godzilla",
	"Starter Deck - Godzilla (2026)",
	"Starter Deck - Destoroyah",
	"Starter Deck - King Ghidorah (1991)",
]


func _total(entries: Array) -> int:
	var total := 0
	for entry: Dictionary in entries:
		total += int(entry["quantity"])
	return total


func test_every_starter_deck_is_seeded() -> void:
	var seeds: Dictionary = DecklistManagerScript.default_decklist_texts()
	for deck_name in STARTER_DECKS:
		assert_bool(seeds.has(deck_name)).override_failure_message("missing seed: %s" % deck_name).is_true()


func test_starter_decks_pass_validation_with_expected_totals() -> void:
	var seeds: Dictionary = DecklistManagerScript.default_decklist_texts()
	for deck_name in STARTER_DECKS:
		var deck: Dictionary = DecklistManagerScript.parse_decklist_text(seeds.get(deck_name, ""))
		assert_int(_total(deck["monster"])).override_failure_message("%s monster deck size" % deck_name).is_equal(4)
		assert_int(_total(deck["main"])).override_failure_message("%s main deck size" % deck_name).is_equal(50)
		var errors := DeckValidator.validate(deck["monster"], deck["main"])
		assert_array(errors).override_failure_message("%s: %s" % [deck_name, errors]).is_empty()


## Every starter deck, reprints included, in both Rumble formats and BULKZILLA
## (hunterdurbin/godzilla-sim-issue-tracker#466). Heat Ray is played as EPR-004
## (official errata 2026.11.20, https://en.godzilla-cardgame.com/errata/982/;
## hunterdurbin/godzilla-sim-issue-tracker#195).
func test_starter_decks_are_legal_in_every_format() -> void:
	var seeds: Dictionary = DecklistManagerScript.default_decklist_texts()
	for deck_name in STARTER_DECKS:
		var deck: Dictionary = DecklistManagerScript.parse_decklist_text(seeds.get(deck_name, ""))
		for format_id: String in ["rumble_west", "rumble_east", "bulkzilla", "unrestricted"]:
			var errors := FormatValidator.validate(format_id, deck["monster"], deck["main"])
			assert_array(errors).override_failure_message("%s in %s: %s" % [deck_name, format_id, errors]).is_empty()


## Also the cards of a starter set that its decklist does not play.
func test_starter_sets_are_legal_in_rumble_and_bulkzilla() -> void:
	for id: String in CardData.CARD_TEMPLATES:
		if not id.begins_with("ESD") or FormatValidator.ERRATA_REPLACED_BY.has(id):
			continue
		for format_id: String in ["rumble_west", "rumble_east", "bulkzilla"]:
			assert_bool(FormatValidator.is_card_valid_for_format(id, format_id)) \
				.override_failure_message("%s is not legal in %s" % [id, format_id]).is_true()
