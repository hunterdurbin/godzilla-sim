extends GdUnitTestSuite

## The `win_condition` StatsUploader sends to /game-results, for every win
## reason the game can end with (hunterdurbin/godzilla-sim-issue-tracker#348).

const UploaderScript := preload("res://scripts/services/stats_uploader.gd")
const REASON_PREFIX := "STR_LOG_REASON_"

## Win reason -> wire value. A reason without a short name is sent as its key.
const EXPECTED := {
	"STR_LOG_REASON_INVASION_VICTORY": "invasion",
	"STR_LOG_REASON_COUNTER_VICTORY": "counter",
	"STR_LOG_REASON_COUNTER_POINT_VICTORY": "counter_point",
	"STR_LOG_REASON_CONCEDED_FMT": "concede",
	# The API rejects these two raw keys; the fix is tracked in
	# hunterdurbin/godzilla-sim-issue-tracker#355.
	"STR_LOG_REASON_NO_STRATEGIES": "STR_LOG_REASON_NO_STRATEGIES",
	"STR_LOG_REASON_INHERITED_LIFE": "STR_LOG_REASON_INHERITED_LIFE",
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
