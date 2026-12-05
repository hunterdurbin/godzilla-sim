extends GdUnitTestSuite

## The committed sim coverage decks (tests/sim/decks/cov_*.deck; the
## cov_ebp05_* set is hunterdurbin/godzilla-sim-issue-tracker#58 and #70), bar
## NOT_LEGAL, are legal decks: DeckValidator finds no errors and no
## warnings. An illegal deck would still load in the sim runner, so its
## coverage would prove rules on games no player can play.

const DecklistManagerScript := preload("res://scripts/cards/decklist_manager.gd")
const DECK_DIR := "res://tests/sim/decks/"
## Coverage decks committed before this check that are not legal decks
## (copy limit, colour, main-deck size or Step-2 limit errors). New ones
## must be legal: fix one of these and drop it from the list.
const NOT_LEGAL: Array[String] = [
	"cov_deck_top.deck",
	"cov_godzilla_1993.deck",
	"cov_godzilla_counter.deck",
	"cov_sanda_fest.deck",
]


func _coverage_decks() -> Array[String]:
	var paths: Array[String] = []
	for file: String in DirAccess.get_files_at(DECK_DIR):
		if file.begins_with("cov_") and file.ends_with(".deck") and file not in NOT_LEGAL:
			paths.append(DECK_DIR + file)
	return paths


func _parse(path: String) -> Dictionary:
	return DecklistManagerScript.parse_decklist_text(FileAccess.get_file_as_string(path))


func test_the_ebp05_coverage_decks_are_found() -> void:
	# red (Overlord), red rank 4, blue Heisei, blue Destoroyah, green, mover;
	# batch 2 (#70): red MINUS ZERO, blue Maser, green MINUS ZERO
	var ebp05: Array[String] = _coverage_decks().filter(
			func(path: String) -> bool: return path.get_file().begins_with("cov_ebp05_"))
	assert_int(ebp05.size()).is_greater_equal(9)


func test_every_ebp05_card_runs_in_a_coverage_deck() -> void:
	# tests/sim/pairs/ebp05.txt pairs the cov_ebp05_* decks: a card none of
	# them runs is never exercised by the EBP05 sim diff (#70).
	var in_decks: Dictionary = {}
	for path: String in _coverage_decks():
		if not path.get_file().begins_with("cov_ebp05_"):
			continue
		var deck := _parse(path)
		for entry: Dictionary in deck["monster"] + deck["main"]:
			if int(entry["quantity"]) > 0:
				in_decks[String(entry["card_number"]).trim_suffix("+")] = true
	var missing: Array[String] = []
	for card_id: String in CardData.CARD_TEMPLATES:
		var base: String = card_id.trim_suffix("+")
		if base.begins_with("EBP05-") and not in_decks.has(base) and base not in missing:
			missing.append(base)
	assert_array(missing).override_failure_message(
			"EBP05 cards in no cov_ebp05_* deck: %s" % [missing]).is_empty()


func test_every_coverage_deck_is_legal() -> void:
	for path: String in _coverage_decks():
		var deck := _parse(path)
		var errors := DeckValidator.validate(deck["monster"], deck["main"])
		assert_array(errors).override_failure_message("%s: %s" % [path, errors]).is_empty()


func test_no_coverage_deck_has_a_validator_warning() -> void:
	for path: String in _coverage_decks():
		var deck := _parse(path)
		var warnings := DeckValidator.warnings(deck["monster"], deck["main"])
		assert_array(warnings).override_failure_message("%s: %s" % [path, warnings]).is_empty()
