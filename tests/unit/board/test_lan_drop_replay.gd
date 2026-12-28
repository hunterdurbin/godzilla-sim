extends GdUnitTestSuite

## A LAN host whose opponent drops mid-match keeps the match's replay, ending
## on the disconnect with this screen's player as the winner, while the end
## panel stays the disconnect's own (hunterdurbin/godzilla-sim-issue-tracker#396):
## the real ReconnectController, EndGameController and MatchHost on a stub
## board. The same between two real game windows: `run_listen.sh 0 <godot> drop`.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const ClaimWin := preload("res://tests/unit/board/test_claim_win_rematch.gd")
const HOST_SEAT := 0
const CLIENT_PEER := 2


## Counts its saves and keeps no file.
class CountingRecorder extends ReplayRecorder:
	var saved: Array[ReplayData] = []

	func save() -> String:
		saved.append(_replay)
		return ""


var _board: ClaimWin.StubBoard
var _session: GameSession
var _sync: ClaimWin.RecordingSync
var _host: MatchHost
var _end_game: ClaimWin.CountingEndGame
var _reconnect: ReconnectController
var _recorder: CountingRecorder
var _reports: int = 0
var _ends_shown: int = 0
var _saved_mode: NetworkManager.Mode
var _saved_connected: bool


func before_test() -> void:
	_saved_mode = NetworkManager.mode
	_saved_connected = NetworkManager.opponent_connected
	_reports = 0
	_ends_shown = 0
	_sync = ClaimWin.RecordingSync.new()
	var tree := SessionTree.new(self, false, ClaimWin.StubBoard, _sync)
	_board = tree.board
	_session = tree.session
	_host = _session.host_match(LocalSeats.new(), func(_seat: int) -> bool: return false,
			GameBoard.stats_report_details)
	_host.upload_stats = func(_state: GameState, _winner: int, _reason: String, _first: int, _elapsed: Array[int],
			_total: int, _disconnect: bool, _details: Dictionary) -> void: _reports += 1
	_session.table.bind([TableView.Fill.new(TableView.SeatKind.LOCAL),
			TableView.Fill.new(TableView.SeatKind.REMOTE)] as Array[TableView.Fill], HOST_SEAT)
	_end_game = ClaimWin.CountingEndGame.new()
	_board.add_child(_end_game)
	_board.end_game = _end_game
	_end_game.rematch_deck_select = ClaimWin.StubDeckSelect.new()
	_board.add_child(_end_game.rematch_deck_select)
	_end_game.end_shown.connect(func() -> void: _ends_shown += 1)
	_reconnect = ReconnectController.new()
	_board.add_child(_reconnect)
	_board.reconnect = _reconnect
	_reconnect.overlay = ColorRect.new()
	_board.add_child(_reconnect.overlay)
	_host.match_ended.connect(_end_game.on_match_ended)
	_host.start(SessionConfig.new())
	_recorder = CountingRecorder.new()
	_session.replay_recorder = _recorder
	_session.setup_replay_recorder()
	NetworkManager.mode = NetworkManager.Mode.HOST
	NetworkManager.opponent_connected = true


func after_test() -> void:
	NetworkManager.mode = _saved_mode
	NetworkManager.opponent_connected = _saved_connected
	_session.discard_match()
	_board.free()


func _begin_first_turn() -> void:
	_host.first_player_chosen(_host.chooser(), 1)


func _drop() -> void:
	NetworkManager.opponent_connected = false
	_reconnect._on_opponent_disconnected(CLIENT_PEER)


## The first replay saved; an empty one (no winner) when none was, since an
## index out of bounds would abort the whole run.
func _first_saved() -> ReplayData:
	return ReplayData.new() if _recorder.saved.is_empty() else _recorder.saved[0]


## The types of the log entries on `replay`'s last snapshot.
func _last_log_types(replay: ReplayData) -> Array:
	if replay.snapshots.is_empty():
		return []
	return replay.snapshots.back()["log_lines"].map(func(token: Dictionary) -> String: return token["type"])


func _panel_text() -> String:
	return (_board.end_game_panel.get_node("VBox/WinLabel") as Label).text


func _assert_disconnect_panel() -> void:
	assert_bool(_board.end_game_panel.visible).is_true()
	assert_str(_panel_text()).is_equal(tr("STR_GB_OPPONENT_DISCONNECTED"))
	assert_bool(_board.btn_rematch.visible).is_false()


func test_a_drop_mid_match_saves_the_replay_once_with_this_player_as_winner() -> void:
	_begin_first_turn()

	_drop()

	assert_array(_recorder.saved).has_size(1)
	var replay := _first_saved()
	assert_int(replay.winner_id).is_equal(HOST_SEAT)
	assert_str(replay.win_reason).is_equal(TurnManager.REASON_OPPONENT_DISCONNECTED)
	assert_int(replay.first_player_id).is_equal(1)
	assert_array(_last_log_types(replay)).contains(["game_over"])
	assert_bool(_session.is_match_over()).is_true()


func test_the_end_panel_is_the_disconnects_own() -> void:
	_begin_first_turn()
	_board.btn_rematch.visible = true

	_drop()

	_assert_disconnect_panel()
	assert_int(_ends_shown).is_equal(1)
	assert_int(_end_game.deck_select_refreshes).is_equal(0)


func test_a_drop_is_not_reported_to_the_stats() -> void:
	_begin_first_turn()

	_drop()

	assert_int(_reports).is_equal(0)


func test_a_drop_before_the_first_player_is_chosen_saves_nothing() -> void:
	_drop()

	_end_game.concede(HOST_SEAT) # the button is still there beside the panel

	assert_array(_recorder.saved).is_empty()
	_assert_disconnect_panel()


func test_a_drop_after_the_end_saves_nothing_more_and_keeps_the_result() -> void:
	_begin_first_turn()
	_session.turn_manager.concede(HOST_SEAT)
	var shown := _panel_text()

	_drop()

	assert_array(_recorder.saved).has_size(1)
	assert_int(_first_saved().winner_id).is_equal(1)
	assert_str(_panel_text()).is_equal(shown)


## The link closes after the leaving message, so one drop can be told twice;
## and a concession pressed under the panel comes too late.
func test_nothing_after_the_drop_ends_the_match_again() -> void:
	_begin_first_turn()
	_drop()

	_reconnect._on_opponent_disconnected(CLIENT_PEER)
	_end_game.concede(HOST_SEAT)

	assert_array(_recorder.saved).has_size(1)
	assert_int(_first_saved().winner_id).is_equal(HOST_SEAT)
	_assert_disconnect_panel()


## Whoever connects to the LAN host afterwards is in its lobby, not in this
## match: no Rematch comes back, and leaving owes them no replay.
func test_a_peer_that_connects_after_the_drop_changes_nothing() -> void:
	_begin_first_turn()
	_drop()
	var logged := _board.log_chat.logged.size()

	NetworkManager.opponent_connected = true
	await _reconnect._on_opponent_reconnected(3)

	_assert_disconnect_panel()
	assert_int(_board.log_chat.logged.size()).is_equal(logged)
	assert_bool(_end_game.start_handover()).is_false()


## A LAN client whose host drops runs no engine and has no replay.
func test_a_client_whose_host_drops_sees_the_same_panel() -> void:
	NetworkManager.mode = NetworkManager.Mode.CLIENT
	_session.match_host = null

	_drop()

	_assert_disconnect_panel()
	assert_array(_recorder.saved).is_empty()
