extends GdUnitTestSuite

## The dedicated server's side of the match end
## (hunterdurbin/godzilla-sim-issue-tracker#365): MatchHost runs it with the
## room's stats details, and the room hears of it last.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")


class StubRoom extends Node:
	var code: String = "TEST"
	var is_public: bool = true
	var stats_enabled: bool = true
	var steps: Array[String] = []

	func can_claim_win(_seat: int) -> bool:
		return true

	func on_match_ended(winner_id: int, _reason_key: String) -> void:
		steps.append("room %d" % winner_id)


class StepSync extends MultiplayerSync:
	var room: StubRoom

	func send_to_seat(_seat: int, _rpc_method: Callable, _args: Array = []) -> void:
		pass

	func send_to_peers(rpc_method: Callable, _args: Array = []) -> void:
		if rpc_method.get_method() == &"_rpc_receive_game_ended":
			room.steps.append("result")


var _board: HeadlessBoard
var _room: StubRoom
var _host: MatchHost
var _details: Array[Dictionary] = []


func before_test() -> void:
	_details = []
	_room = auto_free(StubRoom.new())
	var sync := StepSync.new()
	sync.room = _room
	_board = SessionTree.new(self, true, HeadlessBoard, sync).board
	_board.room = _room
	_host = _board.get_node("GameSession").match_host
	_host.upload_stats = _record_report
	_board.start_match(SessionConfig.new())
	_host.first_player_chosen(_host.chooser(), 0)


func after_test() -> void:
	_board.get_node("GameSession").discard_match()
	_board.free()


func _record_report(_state: GameState, _winner: int, _reason: String, _first: int, _elapsed: Array[int],
		_total: int, _is_disconnect: bool, details: Dictionary) -> void:
	_room.steps.append("report")
	_details.append(details)


func test_the_room_is_told_last() -> void:
	_host.concede(0)

	assert_array(_room.steps).is_equal(["result", "report", "room 1"])


func test_the_report_says_the_server_sent_it() -> void:
	_host.concede(0)

	assert_str(_details[0]["reporter"]).is_equal("server")
	assert_bool(_details[0]["is_public"]).is_true()


func test_a_room_without_stats_reports_nothing() -> void:
	_room.stats_enabled = false

	_host.concede(0)

	assert_array(_room.steps).is_equal(["result", "room 1"])
