extends GdUnitTestSuite

## A relay host's claimed win, then the opponent's return, then a rematch
## press, driven through the real ReconnectController and EndGameController
## on a stub board (unit tests never run GameBoard._ready) with a real
## MatchHost (hunterdurbin/godzilla-sim-issue-tracker#275 PR 3): the claim
## ends the match in the engine; while the opponent is away Rematch is
## hidden and a press does nothing; once the reconnect re-shows it, a press
## goes to the client and to MatchHost's negotiation. The returning client's
## resync re-sends it the result (hunterdurbin/godzilla-sim-issue-tracker#297);
## the replay's way to it: test_replay_handover.gd.


const SessionTree := preload("res://tests/fixtures/session_tree.gd")


## Records what would go on the wire instead of sending it. Seat -1 = every
## peer; what goes to one peer (send_to_peer) is in `sent_to_peer`.
class RecordingSync extends MultiplayerSync:
	var sent: Array = []
	var sent_to_peer: Array = []

	func send_to_seat(seat: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append([seat, String(rpc_method.get_method())] + args)

	func send_to_peers(rpc_method: Callable, args: Array = []) -> void:
		sent.append([-1, String(rpc_method.get_method())] + args)

	func send_to_peer(peer_id: int, rpc_method: Callable, args: Array = []) -> void:
		sent_to_peer.append([peer_id, String(rpc_method.get_method())] + args)

	func methods() -> Array:
		return sent.map(func(row: Array) -> String: return row[1])


## The rematch deck pick, as the end panel drives it.
class StubDeckSelect extends VBoxContainer:
	func set_disabled(_disabled: bool) -> void:
		pass

	func set_filter(_filter: Callable) -> void:
		pass

	func refresh() -> void:
		pass

	func select_deck(_deck_name: String) -> void:
		pass


## The LogChat calls the modules make (`_board.log_chat`).
class StubLogChat extends RefCounted:
	var logged: Array[Dictionary] = []
	## Those that also go to the opponent's log.
	var broadcast: Array[Dictionary] = []

	func append_message(token: Dictionary) -> void:
		logged.append(token)
		broadcast.append(token)

	func append_local_entry(token: Dictionary) -> void:
		logged.append(token)


## The ActionOffers methods the modules call.
class StubActionOffers extends RefCounted:
	var locked: int = 0
	func disable_action_buttons() -> void:
		locked += 1


## The BoardAsks query ReconnectController makes.
class StubAsks extends RefCounted:
	var prompt_open: bool = false
	func is_prompt_open() -> bool:
		return prompt_open


## The CardPreviews method the modules call.
class StubPreviews extends RefCounted:
	var cleared: int = 0
	func clear() -> void:
		cleared += 1


## The real EndGameController, counting the deck pick's offers (the real
## one reads the player's decklists).
class CountingEndGame extends EndGameController:
	var deck_select_refreshes: int = 0

	func populate_rematch_deck_select() -> void:
		deck_select_refreshes += 1


## The GameBoard fields and calls the two modules use.
class StubBoard extends Node:
	var end_game_panel: Control
	var btn_rematch: Button
	var action_pending: bool = false
	var end_game: EndGameController
	var reconnect: ReconnectController
	var log_chat := StubLogChat.new()
	var action_offers := StubActionOffers.new()
	var asks := StubAsks.new()
	var card_previews := StubPreviews.new()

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

	func clear_action_pending() -> void:
		action_pending = false


var _tree: SessionTree
var _board: StubBoard
var _session: GameSession
var _sync: RecordingSync
var _host: MatchHost
var _end_game: CountingEndGame
var _reconnect: ReconnectController
var _asked: Array = []
var _saved_mode: NetworkManager.Mode
var _saved_connected: bool
var _saves_disabled_before: bool


func before_test() -> void:
	_saves_disabled_before = GameSettings.saves_disabled
	GameSettings.saves_disabled = true
	GameSettings.clear_reconnect_session()
	_saved_mode = NetworkManager.mode
	_saved_connected = NetworkManager.opponent_connected
	_sync = RecordingSync.new()
	_tree = SessionTree.new(self, false, StubBoard, _sync)
	_board = _tree.board
	_session = _tree.session
	_host = _session.host_match(LocalSeats.new(), func(_seat: int) -> bool: return false)
	_asked = []
	_host.rematch_asked.connect(func(seat: int, deck_changed: bool) -> void: _asked.append([seat, deck_changed]))
	_session.table.bind([TableView.Fill.new(TableView.SeatKind.LOCAL),
			TableView.Fill.new(TableView.SeatKind.REMOTE)] as Array[TableView.Fill], 0)
	_end_game = CountingEndGame.new()
	_board.add_child(_end_game)
	_board.end_game = _end_game
	_end_game.rematch_deck_select = StubDeckSelect.new()
	_board.add_child(_end_game.rematch_deck_select)
	_host.match_ended.connect(_end_game.on_match_ended)
	_reconnect = ReconnectController.new()
	_board.add_child(_reconnect)
	_board.reconnect = _reconnect
	_reconnect.overlay = ColorRect.new()
	_board.add_child(_reconnect.overlay)
	_host.start(SessionConfig.new())
	# A relay host whose opponent dropped (set after the sync's _ready, so
	# it doesn't broadcast).
	NetworkManager.mode = NetworkManager.Mode.ONLINE_HOST
	NetworkManager.opponent_connected = false


func after_test() -> void:
	NetworkManager.mode = _saved_mode
	NetworkManager.opponent_connected = _saved_connected
	NetworkManager._match_started = false
	NetworkManager._client_board_is_ready = false
	NetworkManager._room_code = ""
	GameSettings.clear_reconnect_session()
	GameSettings.saves_disabled = _saves_disabled_before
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


## The claim cleared waiting_for_reconnect; the reconnect re-shows Rematch
## because the match is over (hunterdurbin/godzilla-sim-issue-tracker#297).
func test_after_the_reconnect_re_show_a_press_reaches_match_host() -> void:
	var agreed: Array[int] = [0]
	_host.rematch_agreed.connect(func() -> void: agreed[0] += 1)
	_claim()
	NetworkManager.opponent_connected = true

	_reconnect._on_opponent_reconnected()

	assert_bool(_board.btn_rematch.visible).is_true()
	assert_int(_end_game.deck_select_refreshes).is_equal(1)

	_sync.sent.clear()
	_end_game.on_rematch_pressed()

	assert_array(_sync.methods()).is_equal(["_rpc_rematch_requested"])
	assert_array(_asked).is_equal([[0, false]])
	assert_int(agreed[0]).is_equal(0)

	_host.rematch_requested(1) # the client's press, through the host port

	assert_int(agreed[0]).is_equal(1)


## The host pressed Rematch after the re-show; the opponent drops (which
## hides the button) and comes back. MatchHost still counts the press, so
## the button comes back at "Waiting", not as a fresh Rematch.
func test_a_pressed_rematch_keeps_waiting_across_a_drop_and_return() -> void:
	_claim()
	NetworkManager.opponent_connected = true
	_reconnect._on_opponent_reconnected()
	_end_game.on_rematch_pressed()

	NetworkManager.opponent_connected = false
	_reconnect._on_opponent_disconnected(2)
	NetworkManager.opponent_connected = true
	_reconnect._on_opponent_reconnected()

	assert_bool(_board.btn_rematch.visible).is_true()
	assert_bool(_board.btn_rematch.disabled).is_true()
	assert_str(_board.btn_rematch.text).is_equal(tr("STR_GB_WAITING"))
	assert_int(_end_game.deck_select_refreshes).is_equal(1)


## A reconnect while Rematch still shows (it was not hidden and the match
## did not end on a disconnect) leaves the button as it is.
func test_a_reconnect_leaves_a_showing_rematch_alone() -> void:
	_claim()
	NetworkManager.opponent_connected = true
	_reconnect._on_opponent_reconnected()
	_board.btn_rematch.disabled = true
	_board.btn_rematch.text = "kept"

	_reconnect._on_opponent_reconnected()

	assert_bool(_board.btn_rematch.disabled).is_true()
	assert_str(_board.btn_rematch.text).is_equal("kept")
	assert_int(_end_game.deck_select_refreshes).is_equal(1)


## The opponent left the end screen for the menu: the end panel says so, in
## the UI's language (hunterdurbin/godzilla-sim-issue-tracker#386).
func test_a_declined_rematch_is_told_in_the_uis_language() -> void:
	var saved := TranslationServer.get_locale()
	NetworkManager.opponent_connected = true
	_end_game.rpc_receive_game_ended(1, "STR_LOG_REASON_INVASION_VICTORY")
	TranslationServer.set_locale("ja")

	_end_game.show_rematch_declined()
	TranslationServer.set_locale(saved)

	assert_str((_board.end_game_panel.get_node("VBox/WinLabel") as Label).text) \
			.ends_with("\n対戦相手がメインメニューに戻りました。")


## Client side: a second delivery of the result the end panel already shows
## (a resync after game over re-sends it) changes nothing: the panel text
## and a pressed Rematch stay.
func test_a_repeat_game_end_on_the_client_is_ignored() -> void:
	NetworkManager.opponent_connected = true
	_end_game.rpc_receive_game_ended(1, "STR_LOG_REASON_INVASION_VICTORY")
	var label := _board.end_game_panel.get_node("VBox/WinLabel") as Label
	label.text = "kept"
	_end_game.rematch_requested = true
	_board.btn_rematch.disabled = true
	_board.btn_rematch.text = tr("STR_GB_WAITING")

	_end_game.rpc_receive_game_ended(1, "STR_LOG_REASON_INVASION_VICTORY")

	assert_str(label.text).is_equal("kept")
	assert_bool(_end_game.rematch_requested).is_true()
	assert_bool(_board.btn_rematch.disabled).is_true()
	assert_str(_board.btn_rematch.text).is_equal(tr("STR_GB_WAITING"))


func test_the_claim_sends_the_result_to_every_peer() -> void:
	_claim()

	assert_array(_sync.sent).contains([[-1, "_rpc_receive_game_ended", 0, TurnManager.REASON_OPPONENT_DISCONNECTED]])


## The returning client's resync after the claim: that peer, and only that
## peer, gets the result as it first went out, and no turn prompt.
func test_a_resync_after_game_over_re_sends_the_result_to_that_peer() -> void:
	_claim()
	_sync.sent.clear()

	_sync.resync_client(2)

	assert_array(_sync.sent_to_peer).is_equal([
			[2, "_rpc_receive_game_ended", 0, TurnManager.REASON_OPPONENT_DISCONNECTED]])
	assert_array(_sync.sent).is_empty()


func test_a_resync_while_the_match_is_live_sends_no_result() -> void:
	_sync.resync_client(2)

	var methods := _sync.sent_to_peer.map(func(row: Array) -> String: return row[1])
	assert_array(methods).not_contains(["_rpc_receive_game_ended", "_rpc_rematch_declined"])


## A rematch's reset forgets the finished match's end: a resync of the next
## match never re-sends it.
func test_the_recorded_end_is_forgotten_at_the_match_reset() -> void:
	_claim()
	_sync.reset_for_rematch()

	_sync.resync_client(2)

	assert_array(_sync.sent_to_peer).is_empty()


## A LAN game (Mode.HOST) whose opponent drops mid-match cannot reconnect:
## the match ends on the disconnect with Rematch and its deck pick both
## hidden, even where they were showing (EndGameController.end_by_disconnect).
func test_a_lan_final_disconnect_hides_rematch_and_the_deck_pick() -> void:
	NetworkManager.mode = NetworkManager.Mode.HOST
	_board.btn_rematch.visible = true
	_end_game.rematch_deck_select.visible = true

	_reconnect._on_opponent_disconnected(2)

	assert_bool(_board.end_game_panel.visible).is_true()
	assert_str((_board.end_game_panel.get_node("VBox/WinLabel") as Label).text).is_equal(tr("STR_GB_OPPONENT_DISCONNECTED"))
	assert_bool(_end_game.game_ended_by_disconnect).is_true()
	assert_bool(_board.btn_rematch.visible).is_false()
	assert_bool(_end_game.rematch_deck_select.visible).is_false()


## A LAN opponent who left while this board loaded: their drop was signalled
## before the board listened (hunterdurbin/godzilla-sim-issue-tracker#397).
func test_a_drop_while_the_board_loaded_is_caught_up() -> void:
	NetworkManager.mode = NetworkManager.Mode.HOST
	NetworkManager.opponent_connected = false
	_reconnect.catch_up()
	assert_bool(_board.end_game_panel.visible).is_false() # no match was started

	NetworkManager._match_started = true
	_reconnect.catch_up()
	NetworkManager._match_started = false

	assert_bool(_board.end_game_panel.visible).is_true()
	assert_bool(_end_game.game_ended_by_disconnect).is_true()


## An engine prompt open here is still to be answered once the opponent is back:
## its Confirm stays (hunterdurbin/godzilla-sim-issue-tracker#412). Not when the
## drop ends the match, as on LAN.
func test_a_drop_locks_the_buttons_unless_a_prompt_outlives_it() -> void:
	_opponent_drops()
	assert_int(_board.action_offers.locked).is_equal(1)

	_board.asks.prompt_open = true
	_opponent_drops()
	assert_int(_board.action_offers.locked).is_equal(1)

	NetworkManager.mode = NetworkManager.Mode.HOST
	_reconnect._on_opponent_disconnected(2)
	assert_int(_board.action_offers.locked).is_equal(2)


func _overlay_shows() -> bool:
	return _reconnect.is_overlay_active()


## The opponent's drop as a relay host's board hears it, with the overlay's
## parts that setup() builds.
func _opponent_drops() -> void:
	if _reconnect._label == null:
		_reconnect._label = auto_free(Label.new())
		_reconnect._timer_label = auto_free(Label.new())
		_reconnect._claim_btn = auto_free(Button.new())
	NetworkManager.opponent_connected = false
	_reconnect._on_opponent_disconnected(2)


## The host waits, with Claim Win at hand, until the returning opponent's
## board is ready, not just their connection: they may be in the lobby or
## still loading (hunterdurbin/godzilla-sim-issue-tracker#397).
func test_the_overlay_stays_until_the_opponents_board_is_ready() -> void:
	_reconnect._listen_for_the_opponent()
	_opponent_drops()
	NetworkManager.opponent_connected = true
	NetworkManager.player_connected.emit(2)
	assert_bool(_overlay_shows()).is_true()

	NetworkManager.client_board_ready.emit()
	assert_bool(_overlay_shows()).is_false()
	assert_bool(_board.end_game_panel.visible).is_false()


## A started relay match's opponent drops, and a peer connects that has no
## board: someone else in a public room's lobby, or the opponent, whose board
## is still loading. The host claims the win meanwhile.
func _claim_with_a_boardless_peer() -> void:
	NetworkManager._match_started = true
	_reconnect._listen_for_the_opponent()
	_opponent_drops()
	NetworkManager.opponent_connected = true
	_claim()


func test_a_peer_with_no_board_is_offered_no_rematch() -> void:
	_claim_with_a_boardless_peer()
	assert_bool(_board.end_game_panel.visible).is_true()
	assert_bool(_board.btn_rematch.visible).is_false()

	_sync.sent.clear()
	_end_game.on_rematch_pressed()
	assert_array(_asked).is_empty()
	assert_array(_sync.sent).is_empty()
	assert_bool(_end_game.start_handover()).is_false()


func test_rematch_comes_back_once_the_opponents_board_is_ready() -> void:
	_claim_with_a_boardless_peer()
	assert_bool(_board.btn_rematch.visible).is_false()

	NetworkManager._client_board_is_ready = true
	NetworkManager.client_board_ready.emit()
	assert_bool(_board.btn_rematch.visible).is_true()
	assert_bool(_board.btn_rematch.disabled).is_false()

	_end_game.on_rematch_pressed()
	assert_array(_asked).is_equal([[0, false]])


## Someone who joined and left again without a board changes nothing: the
## claim's countdown goes on.
func test_a_drop_while_waiting_does_not_restart_the_countdown() -> void:
	_opponent_drops()
	_reconnect._claim_btn.visible = true
	_reconnect._current_start_ms = -5000

	_opponent_drops()

	assert_bool(_reconnect._claim_btn.visible).is_true()
	assert_int(_reconnect._current_start_ms).is_equal(-5000)


## The first ready message of a match is no return.
func test_a_first_board_ready_logs_no_return() -> void:
	_session.turn_manager.concede(0)
	var logged := _board.log_chat.logged.size()

	_reconnect._on_client_board_ready()

	assert_int(_board.log_chat.logged.size()).is_equal(logged)


## Connection lines are told from this screen's side: they stay in its own log
## (hunterdurbin/godzilla-sim-issue-tracker#448).
func test_a_hosts_connection_lines_stay_on_its_own_screen() -> void:
	_opponent_drops()
	NetworkManager.opponent_connected = true
	_reconnect._on_opponent_reconnected()
	_opponent_drops()
	_reconnect._on_claim_win()
	_reconnect._on_opponent_reconnected()

	var types := _board.log_chat.logged.map(func(token: Dictionary) -> String: return token["type"])
	assert_array(types).is_equal(["opponent_disconnected_waiting", "opponent_reconnected",
			"opponent_disconnected_waiting", "claimed_win_disconnect", "opponent_reconnected"])
	assert_array(_board.log_chat.broadcast).is_empty()


## A match that ends while the reconnect overlay shows (the engine's own
## game over, here a concession) takes the overlay down and stops waiting.
func test_a_game_end_takes_down_a_showing_reconnect_overlay() -> void:
	_reconnect.waiting_for_reconnect = true
	_reconnect.overlay.visible = true

	_session.turn_manager.concede(1)

	assert_bool(_board.end_game_panel.visible).is_true()
	assert_bool(_reconnect.waiting_for_reconnect).is_false()
	assert_bool(_reconnect.overlay.visible).is_false()


## A game end takes the last prompt's mini previews and the sticky
## pending-effect slot off the board (at an All Together table they would
## keep the log short beside the rematch pick;
## hunterdurbin/godzilla-sim-issue-tracker#332): on the client's delivery.
func test_a_game_end_clears_the_prompt_previews() -> void:
	NetworkManager.opponent_connected = true
	_end_game.rpc_receive_game_ended(1, "STR_LOG_REASON_INVASION_VICTORY")
	assert_int(_board.card_previews.cleared).is_equal(1)


# --- The session a restarted app comes back with ---

func _reconnect_is_offered() -> bool:
	return GameSettings.has_valid_reconnect_session()


## A relay client's board, its reconnect session saved. The table's seats stay
## this suite's: the session reads only the network mode.
func _client_board_opens() -> void:
	NetworkManager.mode = NetworkManager.Mode.ONLINE_CLIENT
	NetworkManager.opponent_connected = true
	NetworkManager._room_code = "ROOM"
	_reconnect._keep_session()


## Whatever ended it (played out, a concession, a win the host claimed while
## this player was away): an app closed on the end panel is offered no
## Reconnect (hunterdurbin/godzilla-sim-issue-tracker#419).
@warning_ignore("unused_parameter")
func test_no_reconnect_is_offered_once_the_match_ended(reason: String, test_parameters := [
		["STR_LOG_REASON_INVASION_VICTORY"], [TurnManager.REASON_OPPONENT_DISCONNECTED]]) -> void:
	_client_board_opens()
	assert_bool(_reconnect_is_offered()).is_true()

	_end_game.rpc_receive_game_ended(1, reason)

	assert_bool(_reconnect_is_offered()).is_false()


func test_a_rematch_can_be_reconnected_to() -> void:
	_client_board_opens()
	_end_game.rpc_receive_game_ended(1, "STR_LOG_REASON_INVASION_VICTORY")

	_session.reset_match()

	assert_bool(_reconnect_is_offered()).is_true()
