extends GdUnitTestSuite

## A relay host's claimed win, then the opponent's return, then a rematch
## press, driven through the real ReconnectController and EndGameController
## on a stub board (unit tests never run GameBoard._ready) with a real
## MatchHost (hunterdurbin/godzilla-sim-issue-tracker#275 PR 3): the claim
## ends the match in the engine; while the opponent is away Rematch is
## hidden and a press does nothing; once the reconnect re-shows it, a press
## goes to the client and to MatchHost's negotiation.


const SessionTree := preload("res://tests/fixtures/session_tree.gd")


## Records what would go on the wire instead of sending it. Seat -1 = every
## peer.
class RecordingSync extends MultiplayerSync:
	var sent: Array = []

	func send_to_seat(seat: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append([seat, String(rpc_method.get_method())] + args)

	func send_to_peers(rpc_method: Callable, args: Array = []) -> void:
		sent.append([-1, String(rpc_method.get_method())] + args)

	func methods() -> Array:
		return sent.map(func(row: Array) -> String: return row[1])


## The rematch deck pick, as the end panel drives it.
class StubDeckSelect extends VBoxContainer:
	func set_disabled(_disabled: bool) -> void:
		pass


## The LogChat calls the modules make (`_board.log_chat`).
class StubLogChat extends RefCounted:
	var logged: Array[Dictionary] = []

	func append_message(token: Dictionary) -> void:
		logged.append(token)


## The SelectionController calls the modules make (`_board.selection`).
class StubSelection extends RefCounted:
	func disable_action_buttons() -> void:
		pass


## The GameBoard fields and calls the two modules use.
class StubBoard extends Node:
	var end_game_panel: Control
	var btn_rematch: Button
	# Written or read by the modules through `_board`, never here.
	@warning_ignore("unused_private_class_variable")
	var _action_pending: bool = false
	@warning_ignore("unused_private_class_variable")
	var _waiting_for_reconnect: bool = false
	@warning_ignore("unused_private_class_variable")
	var _reconnect_overlay: Control = null
	var _end_game: EndGameController
	var _sync: MultiplayerSync
	var log_chat := StubLogChat.new()
	var selection := StubSelection.new()
	var deck_select_refreshes: int = 0

	func _init() -> void:
		end_game_panel = Control.new()
		var vbox := VBoxContainer.new()
		vbox.name = "VBox"
		var label := Label.new()
		label.name = "WinLabel"
		vbox.add_child(label)
		end_game_panel.add_child(vbox)
		end_game_panel.visible = false
		add_child(end_game_panel)
		btn_rematch = Button.new()
		add_child(btn_rematch)

	func hide_ability_banner() -> void:
		pass

	func _populate_rematch_deck_select() -> void:
		deck_select_refreshes += 1


var _tree: SessionTree
var _board: StubBoard
var _session: GameSession
var _sync: RecordingSync
var _host: MatchHost
var _end_game: EndGameController
var _reconnect: ReconnectController
var _asked: Array = []
var _saved_mode: NetworkManager.Mode
var _saved_connected: bool


func before_test() -> void:
	_saved_mode = NetworkManager.mode
	_saved_connected = NetworkManager.opponent_connected
	_sync = RecordingSync.new()
	_tree = SessionTree.new(self, false, StubBoard, _sync)
	_board = _tree.board
	_session = _tree.session
	_board._sync = _sync
	_host = _session.host_match(LocalSeats.new(), func(_seat: int) -> bool: return false)
	_asked = []
	_host.rematch_asked.connect(func(seat: int, deck_changed: bool) -> void: _asked.append([seat, deck_changed]))
	_session.table.bind([TableView.Fill.new(TableView.SeatKind.LOCAL),
			TableView.Fill.new(TableView.SeatKind.REMOTE)] as Array[TableView.Fill], 0)
	_end_game = EndGameController.new()
	_board.add_child(_end_game)
	_board._end_game = _end_game
	_end_game.rematch_deck_select = StubDeckSelect.new()
	_board.add_child(_end_game.rematch_deck_select)
	_end_game.stats_uploaded = true # no upload from a unit test
	_reconnect = ReconnectController.new()
	_board.add_child(_reconnect)
	_reconnect.overlay = ColorRect.new()
	_board.add_child(_reconnect.overlay)
	_host.start(SessionConfig.new())
	_session.replay_recorder = null # no replay file from a unit test
	# A relay host whose opponent dropped (set after the sync's _ready, so
	# it doesn't broadcast).
	NetworkManager.mode = NetworkManager.Mode.ONLINE_HOST
	NetworkManager.opponent_connected = false


func after_test() -> void:
	NetworkManager.mode = _saved_mode
	NetworkManager.opponent_connected = _saved_connected
	_session.discard_match()
	_tree.board.free()


## The host claims the win once the grace ran out (the overlay's button).
func _claim() -> void:
	_reconnect.waiting_for_reconnect = true
	_reconnect._on_claim_win()


func test_a_claimed_win_ends_the_match_and_hides_rematch() -> void:
	_claim()

	assert_bool(_session.turn_manager.is_game_over).is_true()
	assert_bool(_board.end_game_panel.visible).is_true()
	assert_str((_board.end_game_panel.get_node("VBox/WinLabel") as Label).text).is_equal(tr("STR_GB_YOU_WIN_OPP_DISC"))
	assert_bool(_board.btn_rematch.visible).is_false()


func test_a_press_while_the_opponent_is_away_does_nothing() -> void:
	_claim()
	_sync.sent.clear()

	_end_game.on_rematch_pressed()

	assert_array(_asked).is_empty()
	assert_array(_sync.sent).is_empty()


## The reconnect path's re-show (its "game ended while they were gone"
## branch) runs only while waiting_for_reconnect is set, and the claim
## clears it, as it did before this PR: the test sets it again to drive that
## branch (hunterdurbin/godzilla-sim-issue-tracker#275 PR 3 review).
func test_after_the_reconnect_re_show_a_press_reaches_match_host() -> void:
	var agreed: Array[int] = [0]
	_host.rematch_agreed.connect(func() -> void: agreed[0] += 1)
	_claim()
	NetworkManager.opponent_connected = true
	_reconnect.waiting_for_reconnect = true

	await _reconnect._on_opponent_reconnected(2)

	assert_bool(_board.btn_rematch.visible).is_true()
	assert_int(_board.deck_select_refreshes).is_equal(1)

	_sync.sent.clear()
	_end_game.on_rematch_pressed()

	assert_array(_sync.methods()).is_equal(["_rpc_rematch_requested"])
	assert_array(_asked).is_equal([[0, false]])
	assert_int(agreed[0]).is_equal(0)

	_host.rematch_requested(1) # the client's press, through the host port

	assert_int(agreed[0]).is_equal(1)
