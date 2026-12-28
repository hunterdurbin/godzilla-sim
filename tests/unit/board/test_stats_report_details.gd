extends GdUnitTestSuite

## What a GameBoard host tells the stats report
## (hunterdurbin/godzilla-sim-issue-tracker#365): only a relay host's match is
## reported.

var _saved_mode: NetworkManager.Mode
var _saved_public: bool


func before_test() -> void:
	_saved_mode = NetworkManager.mode
	_saved_public = NetworkManager.is_public_room


func after_test() -> void:
	NetworkManager.mode = _saved_mode
	NetworkManager.is_public_room = _saved_public


func test_a_relay_host_reports_its_room() -> void:
	NetworkManager.mode = NetworkManager.Mode.ONLINE_HOST
	for is_public: bool in [true, false]:
		NetworkManager.is_public_room = is_public

		assert_dict(GameBoard.stats_report_details()).is_equal({"is_public": is_public, "reporter": "host"})


func test_no_other_board_reports() -> void:
	for mode: NetworkManager.Mode in NetworkManager.Mode.values():
		if mode == NetworkManager.Mode.ONLINE_HOST:
			continue
		NetworkManager.mode = mode

		assert_dict(GameBoard.stats_report_details()).is_empty()
