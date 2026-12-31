extends GdUnitTestSuite

## The `win_condition` StatsUploader sends to /game-results, for every win
## reason the game can end with (hunterdurbin/godzilla-sim-issue-tracker#348).

const UploaderScript := preload("res://scripts/services/stats_uploader.gd")
const States := preload("res://tests/fixtures/states.gd")
const BuildKind := preload("res://tests/fixtures/build_kind.gd")
const REASON_PREFIX := "STR_LOG_REASON_"

## Win reason -> wire value. A reason without a short name is sent as its key.
const EXPECTED := {
	"STR_LOG_REASON_INVASION_VICTORY": "invasion",
	"STR_LOG_REASON_COUNTER_VICTORY": "counter",
	"STR_LOG_REASON_COUNTER_POINT_VICTORY": "counter_point",
	"STR_LOG_REASON_CONCEDED_FMT": "concede",
	"STR_LOG_REASON_NO_STRATEGIES": "no_strategies",
	"STR_LOG_REASON_INHERITED_LIFE": "inherited_life",
	"STR_LOG_REASON_OPPONENT_DISCONNECTED": "STR_LOG_REASON_OPPONENT_DISCONNECTED",
}


func test_every_win_reason_maps_to_its_wire_value() -> void:
	for reason: String in EXPECTED:
		assert_str(UploaderScript._normalize_win_condition(reason, false)) \
				.override_failure_message("wrong win_condition for %s" % reason) \
				.is_equal(EXPECTED[reason])


func test_concede_reason_with_its_player_argument() -> void:
	assert_str(UploaderScript._normalize_win_condition(
			"STR_LOG_REASON_CONCEDED_FMT|player=1", false)).is_equal("concede")


func test_a_disconnect_wins_over_the_reason() -> void:
	for reason: String in EXPECTED:
		assert_str(UploaderScript._normalize_win_condition(reason, true)).is_equal("disconnect")


func test_the_table_lists_every_reason_in_the_strings_file() -> void:
	var found: Array[String] = []
	var csv := FileAccess.open("res://translations/strings.csv", FileAccess.READ)
	while not csv.eof_reached():
		var key: String = csv.get_csv_line()[0]
		if key.begins_with(REASON_PREFIX):
			found.append(key)
	assert_array(found) \
			.override_failure_message("every STR_LOG_REASON_* in strings.csv needs a row in EXPECTED (its /game-results win_condition)") \
			.contains_exactly_in_any_order(EXPECTED.keys())


## The payload takes the format, the visibility, the reporter and the decks
## from the report's details alone.
func test_the_payload_reads_its_details() -> void:
	var state := States.make_table(2)
	var uploader: Node = auto_free(UploaderScript.new())
	var monster := {"id": "EBP01-001_0_0", "card_number": "EBP01-001"}
	var payload: Dictionary = uploader._build_payload(state, 1, "STR_LOG_REASON_INVASION_VICTORY", 0,
			[10, 20] as Array[int], 30, false, {
				"format": "", "is_public": true, "reporter": "host", "deck_names": ["One", "Two"],
				"decklists": [{"main_entries": [{"card_number": "EBP01-044", "quantity": 4}],
						"monster_deck": [monster, monster]}, null]})

	assert_str(payload["game_mode"]).is_equal(FormatValidator.normalize_format_id("rumble_west"))
	assert_bool(payload["is_public"]).is_true()
	assert_str(payload["reporter"]).is_equal("host")
	assert_str(payload["players"][1]["deck_name"]).is_equal("Two")
	assert_dict(payload["players"][0]["decklist_json"]).is_equal({
			"monster": [{"quantity": 2, "card_number": "EBP01-001"}],
			"main": [{"card_number": "EBP01-044", "quantity": 4}]})
	assert_dict(payload["players"][1]["decklist_json"]).is_equal({"monster": [], "main": []})


## Counts the uploads instead of sending them.
class CountingUploader extends UploaderScript:
	var posts := 0

	func _post(_json_body: String, _is_retry: bool = false) -> void:
		posts += 1


## A Preview build's matches are tests of a change, not results
## (hunterdurbin/godzilla-sim-issue-tracker#482 row 9).
func test_a_preview_build_uploads_nothing() -> void:
	var uploads := {}
	for kind: String in [BuildKind.PREVIEW, BuildKind.UNSTABLE, BuildKind.STABLE]:
		var uploader: CountingUploader = auto_free(CountingUploader.new())
		var build := BuildKind.enter(kind)
		uploader.upload_game_result(States.make_table(2), 1, "STR_LOG_REASON_INVASION_VICTORY", 0,
				[10, 20] as Array[int], 30, false, {"format": "", "is_public": true, "reporter": "host",
				"deck_names": ["One", "Two"], "decklists": [null, null]})
		BuildKind.restore(build)
		uploads[kind] = uploader.posts
	assert_dict(uploads).is_equal({BuildKind.PREVIEW: 0, BuildKind.UNSTABLE: 1, BuildKind.STABLE: 1})
