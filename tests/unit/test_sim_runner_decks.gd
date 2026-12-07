extends GdUnitTestSuite

## The sim runner's deck resolution (hunterdurbin/godzilla-sim-issue-tracker#100):
## each --deck1= / --deck2= spec must name a .deck file, or the run fails
## before any game. A name that resolves to nothing used to leave the
## player's previous (or no) deck in DecklistManager, so the sim silently
## played another deck and gave a wrong verdict.

const RunnerScript := preload("res://tests/sim/bot_simulation_runner.gd")
const COV_DECK := "tests/sim/decks/cov_deck_top.deck"
const NO_SUCH_NAME := "No Such Deck #100 zz"


func _runner(deck1: String, deck2: String) -> Node:
	var runner: Node = auto_free(RunnerScript.new())
	runner.p1_deck_name = deck1
	runner.p2_deck_name = deck2
	return runner


func test_a_res_deck_resolves_to_its_absolute_file() -> void:
	var path: String = _runner("", "").deck_file("@res://" + COV_DECK)
	assert_str(path).is_equal(ProjectSettings.globalize_path("res://" + COV_DECK))
	assert_bool(FileAccess.file_exists(path)).is_true()


func test_a_repo_relative_deck_resolves_like_its_res_path() -> void:
	assert_str(_runner("", "").deck_file("@" + COV_DECK)) \
			.is_equal(ProjectSettings.globalize_path("res://" + COV_DECK))


func test_an_absolute_deck_resolves_to_itself() -> void:
	var abs_path := ProjectSettings.globalize_path("res://" + COV_DECK)
	assert_str(_runner("", "").deck_file("@" + abs_path)).is_equal(abs_path)


func test_a_missing_deck_file_resolves_to_nothing() -> void:
	assert_str(_runner("", "").deck_file("@tests/sim/decks/no_such_deck.deck")).is_empty()


func test_an_unknown_deck_name_resolves_to_nothing() -> void:
	assert_str(_runner("", "").deck_file(NO_SUCH_NAME)).is_empty()


func test_an_empty_deck_spec_resolves_to_nothing() -> void:
	assert_str(_runner("", "").deck_file("")).is_empty()


func test_resolve_decks_fails_on_an_unknown_deck_name() -> void:
	var runner := _runner("@" + COV_DECK, NO_SUCH_NAME)
	var failure: String = runner.resolve_decks()
	assert_str(failure).contains("deck2").contains(NO_SUCH_NAME)


func test_resolve_decks_fails_on_a_missing_deck_file() -> void:
	var runner := _runner("@tests/sim/decks/no_such_deck.deck", "@" + COV_DECK)
	assert_str(runner.resolve_decks()).contains("deck1").contains("no_such_deck.deck")


func test_resolve_decks_records_both_files() -> void:
	var runner := _runner("@" + COV_DECK, "@res://tests/sim/decks/cov_counter_rules.deck")
	assert_str(runner.resolve_decks()).is_empty()
	assert_array(runner.deck_files).contains_exactly([
		ProjectSettings.globalize_path("res://" + COV_DECK),
		ProjectSettings.globalize_path("res://tests/sim/decks/cov_counter_rules.deck"),
	])


func test_resolve_decks_names_an_empty_deck_spec() -> void:
	assert_str(_runner("@" + COV_DECK, "").resolve_decks()).is_equal(
			"deck2 is empty: pass a decklist name or @<path>")


func test_the_default_decks_are_committed_files() -> void:
	# The defaults must not depend on the user's decklists, or a sim on a
	# fresh machine goes FATAL before any game
	# (hunterdurbin/godzilla-sim-issue-tracker#102).
	var runner: Node = auto_free(RunnerScript.new())
	for spec: String in [runner.p1_deck_name, runner.p2_deck_name]:
		assert_str(spec).starts_with("@tests/sim/decks/")
	assert_str(runner.resolve_decks()).is_empty()
