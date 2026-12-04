extends GdUnitTestSuite

## The committed sim coverage decks (tests/sim/decks/cov_ebp05_*.deck,
## hunterdurbin/godzilla-sim-issue-tracker#58) are legal decks: DeckValidator
## finds no errors and no warnings. An illegal deck would still load in the
## sim runner, so its coverage would prove rules on games no player can play.

const DecklistManagerScript := preload("res://scripts/cards/decklist_manager.gd")
const DECK_DIR := "res://tests/sim/decks/"
const PREFIX := "cov_ebp05_"


func _coverage_decks() -> Array[String]:
	var paths: Array[String] = []
	for file in DirAccess.get_files_at(DECK_DIR):
		if file.begins_with(PREFIX) and file.ends_with(".deck"):
			paths.append(DECK_DIR + file)
	return paths


func _parse(path: String) -> Dictionary:
	return DecklistManagerScript.parse_decklist_text(FileAccess.get_file_as_string(path))


func test_the_ebp05_coverage_decks_exist() -> void:
	# red (Overlord), red rank 4, blue Heisei, blue Destoroyah, green
	assert_int(_coverage_decks().size()).is_equal(5)


func test_every_ebp05_coverage_deck_is_legal() -> void:
	for path in _coverage_decks():
		var deck := _parse(path)
		assert_array(DeckValidator.validate(deck["monster"], deck["main"])) \
				.override_failure_message("%s: %s" % [path,
					DeckValidator.validate(deck["monster"], deck["main"])]) \
				.is_empty()


func test_no_ebp05_coverage_deck_has_a_validator_warning() -> void:
	for path in _coverage_decks():
		var deck := _parse(path)
		assert_array(DeckValidator.warnings(deck["monster"], deck["main"])) \
				.override_failure_message("%s: %s" % [path,
					DeckValidator.warnings(deck["monster"], deck["main"])]) \
				.is_empty()
