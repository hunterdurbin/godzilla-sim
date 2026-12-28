extends GdUnitTestSuite

## A player host keeps each finished match's replay until there is no
## rematch, then hands them all to its client, and whoever leaves waits for
## that (hunterdurbin/godzilla-sim-issue-tracker#378): the real
## EndGameController, ReconnectController and MatchHost on a stub board, with
## what goes on the wire recorded.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const ClaimWin := preload("res://tests/unit/board/test_claim_win_rematch.gd")
const REPLAY := "_rpc_receive_replay"
const ALL_SENT := "_rpc_replays_sent"
const SAVED := "_rpc_replay_saved"


## Everything this peer sends, in order, as [method, args...].
class WireSync extends MultiplayerSync:
	var sent: Array = []

	func send_to_seat(_seat: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append([String(rpc_method.get_method())] + args)

	func send_to_peers(rpc_method: Callable, args: Array = []) -> void:
		sent.append([String(rpc_method.get_method())] + args)

	func send_to_peer(_peer_id: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append([String(rpc_method.get_method())] + args)

	func send_to_host(rpc_method: Callable, args: Array = []) -> void:
		sent.append([String(rpc_method.get_method())] + args)

	func names() -> Array:
		return sent.map(func(row: Array) -> String: return row[0])

	func replays() -> Array:
		return sent.filter(func(row: Array) -> bool: return row[0] == REPLAY)


class HandoverBoard extends ClaimWin.StubBoard:
	var rematches: int = 0

	func execute_rematch() -> void:
		rematches += 1


var _board: HandoverBoard
var _session: GameSession
var _sync: WireSync
var _host: MatchHost
var _end_game: EndGameController
var _reconnect: ReconnectController
var _finished: int = 0
var _progressed: int = 0
var _saved_mode: NetworkManager.Mode
var _saved_connected: bool


func before_test() -> void:
	_saved_mode = NetworkManager.mode
	_saved_connected = NetworkManager.opponent_connected
	_finished = 0
	_progressed = 0
	_sync = WireSync.new()
	var tree := SessionTree.new(self, false, HandoverBoard, _sync)
	_board = tree.board
	_session = tree.session
	_host = _session.host_match(LocalSeats.new(), func(_seat: int) -> bool: return false)
	_session.table.bind([TableView.Fill.new(TableView.SeatKind.LOCAL),
			TableView.Fill.new(TableView.SeatKind.REMOTE)] as Array[TableView.Fill], 0)
	_end_game = ClaimWin.CountingEndGame.new()
	_board.add_child(_end_game)
	_board.end_game = _end_game
	_end_game.rematch_deck_select = ClaimWin.StubDeckSelect.new()
	_board.add_child(_end_game.rematch_deck_select)
	_end_game.handover_finished.connect(func() -> void: _finished += 1)
	_end_game.handover_progressed.connect(func() -> void: _progressed += 1)
	_reconnect = ReconnectController.new()
	_board.add_child(_reconnect)
	_board.reconnect = _reconnect
	_reconnect.overlay = ColorRect.new()
	_board.add_child(_reconnect.overlay)
	_host.match_ended.connect(_end_game.on_match_ended)
	_host.rematch_declined_by.connect(_end_game.on_opponent_declined.unbind(1))
	NetworkManager.mode = NetworkManager.Mode.HOST
	NetworkManager.opponent_connected = true
	_host.prepare(SessionConfig.new())


func after_test() -> void:
	NetworkManager.mode = _saved_mode
	NetworkManager.opponent_connected = _saved_connected
	NetworkManager._match_started = false
	NetworkManager._client_board_is_ready = false
	_session.discard_match()
	_board.free()


func _next_match() -> void:
	_host.prepare_restart(SessionConfig.new())


func _end_match() -> void:
	_session.turn_manager.concede(1)


func _parsed(row: Array) -> Dictionary:
	var bytes: PackedByteArray = (row[1] as PackedByteArray).decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	return JSON.parse_string(bytes.get_string_from_utf8())


# --- While a rematch is possible ---

func test_the_match_end_sends_the_result_and_no_replay() -> void:
	_end_match()

	assert_array(_sync.names()).contains(["_rpc_receive_game_ended"])
	assert_array(_sync.names()).not_contains([REPLAY, ALL_SENT])


func test_a_resync_after_the_end_sends_the_result_and_no_replay() -> void:
	_end_match()
	_sync.sent.clear()

	_sync.resync_client(2)

	assert_array(_sync.names()).is_equal(["_rpc_receive_game_ended"])


## A client back after the match ended at the coin flip gets the result, which
## closes its choice, and no new offer.
func test_a_resync_after_an_end_during_the_choice_sends_the_result_alone() -> void:
	_host.begin()
	_end_match()
	_sync.sent.clear()

	_sync.resync_client(2)

	assert_int(_host.chooser()).is_equal(-1)
	assert_array(_sync.names()).is_equal(["_rpc_receive_game_ended"])


func test_a_rematch_sends_no_replay() -> void:
	_end_match()
	_host.rematch_requested(0)
	_host.rematch_requested(1)
	_next_match()
	_sync.resync_client(2)

	assert_array(_sync.names()).not_contains([REPLAY, ALL_SENT])


# --- The client leaves first ---

func test_the_clients_decline_sends_the_replay_then_the_closing_message() -> void:
	_end_match()
	_sync.sent.clear()

	_host.rematch_declined(1)

	assert_array(_sync.names()).is_equal([REPLAY])
	_end_game.on_replay_saved(1)
	assert_array(_sync.names()).is_equal([REPLAY, ALL_SENT])
	assert_bool(_parsed(_sync.sent[0]).has("snapshots")).is_true()


func test_every_match_of_the_run_is_sent_oldest_first() -> void:
	_end_match()
	_next_match()
	_session.turn_manager.concede(0)
	_sync.sent.clear()

	_host.rematch_declined(1)
	_end_game.on_replay_saved(1)
	_end_game.on_replay_saved(1)

	assert_array(_sync.names()).is_equal([REPLAY, REPLAY, ALL_SENT])
	assert_int(int(_parsed(_sync.sent[0])["winner_id"])).is_equal(0)
	assert_int(int(_parsed(_sync.sent[1])["winner_id"])).is_equal(1)


func test_a_mid_match_leave_ends_as_a_concession_and_gets_the_replay() -> void:
	_host.concede(1)
	_host.rematch_declined(1)
	_end_game.on_replay_saved(1)

	assert_array(_sync.names().slice(-3)).is_equal(["_rpc_receive_game_ended", REPLAY, ALL_SENT])
	assert_str(str(_sync.sent[-3][2])).is_equal(GameLog.concede_reason_key(1))


## What the client saves from the host's bytes opens as a replay.
func test_the_clients_saved_copy_loads() -> void:
	_end_match()
	_host.rematch_declined(1)
	var bytes: PackedByteArray = _sync.replays()[0][1]
	var stamp := ReplayData.local_datetime_string_from_unix(float(_parsed(_sync.replays()[0])["timestamp_unix"]))
	var path := ReplayData.get_version_recent_dir(ReplayData._get_game_version()) \
			+ "replay_%s.json" % stamp.replace(" ", "_").replace(":", "").replace("-", "")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())

	_end_game.rpc_receive_replay(bytes)
	_end_game._process(0.0)

	var saved := ReplayData.load_from_file(path)
	DirAccess.remove_absolute(path)
	assert_object(saved).is_not_null()
	assert_int(saved.winner_id).is_equal(0)
	assert_array(saved.snapshots).is_not_empty()


# --- The host leaves first ---

func test_the_leaving_host_waits_until_the_client_has_the_replays() -> void:
	_end_match()
	_end_game.lock_for_leaving()

	assert_bool(_end_game.start_handover()).is_true()
	assert_int(_sync.replays().size()).is_equal(1)
	assert_int(_finished).is_equal(0)

	_end_game.on_replay_saved(1)

	assert_int(_finished).is_equal(1)
	assert_bool(_end_game.start_handover()).is_false()


## Each confirmation says the client is still there; the last one ends the
## wait, and one too many does nothing.
func test_the_leaving_host_waits_for_every_replay() -> void:
	_end_match()
	_next_match()
	_end_match()
	_end_game.start_handover()

	_end_game.on_replay_saved(1)
	assert_int(_progressed).is_equal(1)
	assert_int(_finished).is_equal(0)

	_end_game.on_replay_saved(1)
	_end_game.on_replay_saved(1)
	assert_int(_progressed).is_equal(2)
	assert_int(_finished).is_equal(1)


func test_the_client_dropping_ends_the_hosts_wait() -> void:
	_end_match()
	_end_game.start_handover()

	NetworkManager.player_disconnected.emit(2)

	assert_int(_finished).is_equal(1)
	assert_int(_sync.replays_owed()).is_equal(0)


## Both press at once: the replays go out once, the crossing decline is
## answered, and the host still waits for the one receipt.
func test_both_leaving_at_once_sends_each_replay_once() -> void:
	_end_match()
	_end_game.start_handover()
	_host.rematch_declined(1)

	assert_int(_sync.replays().size()).is_equal(1)
	assert_array(_sync.names()).not_contains([ALL_SENT])
	assert_int(_sync.replays_owed()).is_equal(1)

	_end_game.on_replay_saved(1)
	assert_int(_sync.names().count(ALL_SENT)).is_equal(1)


func test_a_host_that_owes_nothing_leaves_at_once() -> void:
	assert_bool(_end_game.start_handover()).is_false()

	_end_match()
	NetworkManager.opponent_connected = false
	assert_bool(_end_game.start_handover()).is_false()
	assert_array(_sync.names()).not_contains([REPLAY, ALL_SENT])


## After the end the client is gone, and whoever is connected has no board.
func test_the_host_does_not_wait_for_a_peer_with_no_board() -> void:
	NetworkManager.mode = NetworkManager.Mode.ONLINE_HOST
	NetworkManager._match_started = true
	_end_match()

	assert_bool(_end_game.start_handover()).is_false()
	assert_int(_end_game._replays_owed_at_quit()).is_equal(0)
	assert_array(_sync.names()).not_contains([REPLAY, ALL_SENT])

	NetworkManager._client_board_is_ready = true
	assert_bool(_end_game.start_handover()).is_true()
	assert_int(_sync.replays().size()).is_equal(1)


func test_the_host_leaves_at_once_when_the_client_already_has_them() -> void:
	_end_match()
	_host.rematch_declined(1)
	_end_game.on_replay_saved(1)

	assert_bool(_end_game.start_handover()).is_false()


## AppQuit asks this every frame before it quits: the first ask sends.
func test_a_closing_host_sends_once_and_stays_until_the_receipt() -> void:
	_end_match()
	_next_match()
	_end_match()
	_sync.sent.clear()

	assert_int(_end_game._replays_owed_at_quit()).is_equal(2)
	assert_int(_end_game._replays_owed_at_quit()).is_equal(2)
	assert_array(_sync.names()).is_equal([REPLAY])

	_end_game.on_replay_saved(1)
	assert_int(_end_game._replays_owed_at_quit()).is_equal(1)
	_end_game.on_replay_saved(1)
	assert_int(_end_game._replays_owed_at_quit()).is_equal(0)
	assert_array(_sync.names()).is_equal([REPLAY, REPLAY, ALL_SENT])


func test_a_window_that_owes_nothing_closes_at_once() -> void:
	assert_int(_end_game._replays_owed_at_quit()).is_equal(0)

	_end_match()
	NetworkManager.mode = NetworkManager.Mode.CLIENT
	assert_int(_end_game._replays_owed_at_quit()).is_equal(0)


# --- One at a time ---

## Holds one byte array per size, as finished matches'.
func _hold(sizes: Array[int]) -> void:
	for i in sizes.size():
		var bytes := PackedByteArray()
		bytes.resize(sizes[i])
		bytes[0] = i
		_sync.hold_replay(bytes)


## Which replay each send so far carried (_hold's numbering).
func _sent_order() -> Array:
	return _sync.replays().map(func(row: Array) -> int: return row[1][0])


## Over 1 MB in all, more than the relay connection buffers: each goes out
## once the one before is confirmed, and is held until its own receipt.
func test_replays_go_out_one_at_a_time_oldest_first() -> void:
	_hold([300_000, 300_000, 300_000, 300_000, 300_000])

	_sync.hand_over_replays()

	for i in range(5):
		assert_array(_sent_order()).is_equal(range(i + 1))
		assert_array(_sync.names()).not_contains([ALL_SENT])
		assert_int(_sync.replays_owed()).is_equal(5 - i)
		assert_bool(_sync.has_held_replays()).is_true()
		assert_bool(_sync.confirm_replay()).is_true()
	assert_array(_sync.names().slice(-2)).is_equal([REPLAY, ALL_SENT])
	assert_bool(_sync.has_held_replays()).is_false()


func test_a_handover_under_way_is_not_started_again() -> void:
	_hold([10, 10])

	_sync.hand_over_replays()
	_sync.hand_over_replays()

	assert_array(_sync.names()).is_equal([REPLAY])


func test_with_nothing_held_the_closing_message_goes_at_once() -> void:
	_sync.hand_over_replays()

	assert_array(_sync.names()).is_equal([ALL_SENT])
	assert_int(_sync.replays_owed()).is_equal(0)


## Before a handover, after its last receipt, and from the host's own seat.
func test_a_stray_receipt_does_nothing() -> void:
	_hold([10, 10])
	_end_game.on_replay_saved(1)
	assert_array(_sync.names()).is_empty()
	assert_bool(_sync.has_held_replays()).is_true()

	_sync.hand_over_replays()
	_end_game.on_replay_saved(0)
	assert_array(_sync.names()).is_equal([REPLAY])

	for i in range(4):
		_end_game.on_replay_saved(1)
	assert_array(_sync.names()).is_equal([REPLAY, REPLAY, ALL_SENT])
	assert_int(_progressed).is_equal(2)
	assert_int(_finished).is_equal(1)


## Nothing waits for a client that dropped in the middle; what it has not
## confirmed stays held, and goes to it if it comes back and leaves then.
func test_a_drop_in_the_middle_ends_the_wait_and_keeps_the_rest() -> void:
	_end_match()
	_hold([10, 10])
	_host.rematch_declined(1)
	_end_game.on_replay_saved(1)

	NetworkManager.opponent_connected = false
	NetworkManager.player_disconnected.emit(2)
	assert_int(_finished).is_equal(1)
	assert_int(_sync.replays_owed()).is_equal(0)
	assert_bool(_end_game.start_handover()).is_false()
	assert_int(_end_game._replays_owed_at_quit()).is_equal(0)
	assert_bool(_host.is_rematch_closed()).is_true()

	NetworkManager.opponent_connected = true
	_sync.sent.clear()
	_host.rematch_declined(1)
	assert_array(_sent_order()).is_equal([0])
	_end_game.on_replay_saved(1)
	_end_game.on_replay_saved(1)
	assert_array(_sync.names()).is_equal([REPLAY, REPLAY, ALL_SENT])


# --- After the replays went out ---

func test_no_rematch_can_be_agreed_after_the_handover() -> void:
	var agreed: Array[int] = [0]
	_host.rematch_agreed.connect(func() -> void: agreed[0] += 1)
	_end_match()
	_host.rematch_requested(0)
	_host.rematch_declined(1)

	_host.rematch_requested(1)
	_host.rematch_requested(0)

	assert_int(agreed[0]).is_equal(0)


func test_a_returning_opponent_brings_no_rematch_back_after_the_handover() -> void:
	NetworkManager.mode = NetworkManager.Mode.ONLINE_HOST
	_end_match()
	_host.rematch_declined(1)

	_reconnect._on_opponent_reconnected()

	assert_bool(_board.btn_rematch.visible).is_false()


## Its fresh end panel would offer a rematch nobody can accept.
func test_a_resync_after_the_handover_says_there_is_no_rematch() -> void:
	_end_match()
	_host.rematch_declined(1)
	_sync.sent.clear()

	_sync.resync_client(2)

	assert_array(_sync.names()).is_equal(["_rpc_receive_game_ended", "_rpc_rematch_declined"])


func test_a_drop_while_this_player_leaves_changes_nothing_on_the_board() -> void:
	_reconnect.stand_down()

	_reconnect._on_opponent_disconnected(2)

	assert_bool(_board.end_game_panel.visible).is_false()
	assert_bool(_reconnect.is_overlay_active()).is_false()


# --- The client's side ---

func _as_client(mode: NetworkManager.Mode) -> void:
	NetworkManager.mode = mode
	_sync.sent.clear()


func test_a_leaving_client_waits_for_the_closing_message() -> void:
	for mode: NetworkManager.Mode in [NetworkManager.Mode.CLIENT, NetworkManager.Mode.ONLINE_CLIENT]:
		_as_client(mode)
		_finished = 0
		_end_game._on_match_reset()

		assert_bool(_end_game.start_handover()).is_true()
		_end_game.rpc_replays_sent()

		assert_int(_finished).is_equal(1)
		assert_bool(_end_game.start_handover()).is_false()


## The client's saves, counted instead of written.
class SavingEndGame extends ClaimWin.CountingEndGame:
	var saved: Array[PackedByteArray] = []

	func _save_replay(compressed: PackedByteArray) -> void:
		saved.append(compressed)


## A leaving client's module with two replays and the closing message in.
func _receive_two() -> SavingEndGame:
	_as_client(NetworkManager.Mode.CLIENT)
	var client := SavingEndGame.new()
	_board.add_child(client)
	client.set_process(false) # each frame is driven here
	client.handover_finished.connect(func() -> void: _finished += 1)
	client.handover_progressed.connect(func() -> void: _progressed += 1)
	client.rpc_receive_replay(PackedByteArray([1]))
	client.rpc_receive_replay(PackedByteArray([2]))
	client.rpc_replays_sent()
	return client


## One save a frame, each confirmed as it is done, so the host hears between
## two saves; the wait ends with the last.
func test_the_client_saves_one_replay_a_frame_and_confirms_each() -> void:
	var client := _receive_two()
	assert_int(_progressed).is_equal(2)
	assert_bool(client.start_handover()).is_true()

	client._process(0.0)
	assert_array(client.saved).is_equal([PackedByteArray([1])])
	assert_array(_sync.names()).is_equal([SAVED])
	assert_int(_finished).is_equal(0)

	client._process(0.0)
	assert_array(client.saved).is_equal([PackedByteArray([1]), PackedByteArray([2])])
	assert_array(_sync.names()).is_equal([SAVED, SAVED])
	assert_int(_finished).is_equal(1)
	assert_bool(client.start_handover()).is_false()


func test_what_arrived_is_saved_when_the_host_is_gone() -> void:
	var client := _receive_two()
	NetworkManager.opponent_connected = false

	NetworkManager.player_disconnected.emit(1)

	assert_int(client.saved.size()).is_equal(2)
	assert_array(_sync.names()).is_empty()


func test_what_arrived_is_saved_when_the_board_goes() -> void:
	var client := _receive_two()

	_board.remove_child(client)

	assert_int(client.saved.size()).is_equal(2)
	client.free()


func test_a_dedicated_servers_client_leaves_at_once() -> void:
	_as_client(NetworkManager.Mode.ONLINE)

	assert_bool(_end_game.start_handover()).is_false()


func test_a_leaving_client_is_offered_no_rematch() -> void:
	_as_client(NetworkManager.Mode.CLIENT)
	_end_game.lock_for_leaving()

	_end_game.rpc_receive_game_ended(0, GameLog.concede_reason_key(1))

	assert_bool(_board.btn_rematch.visible).is_false()


## The rematch was agreed as the client left: it leaves the new match too.
func test_a_rematch_that_starts_while_the_client_leaves_is_conceded() -> void:
	_as_client(NetworkManager.Mode.CLIENT)
	_board.end_game_panel.visible = true
	_end_game.lock_for_leaving()

	_end_game.rpc_execute_rematch()

	assert_int(_board.rematches).is_equal(1)
	assert_array(_sync.names()).is_equal(["_rpc_concede", "_rpc_rematch_declined"])


# --- What Main Menu tells the other side ---

## The real SystemMenuController's sends on a client that leaves mid-match.
func _mid_match_sends(mode: NetworkManager.Mode) -> Array:
	_as_client(mode)
	var menu: SystemMenuController = auto_free(SystemMenuController.new())
	menu._sync = _sync
	menu._tell_the_others(_end_game)
	return _sync.names()


func test_a_client_leaving_mid_match_concedes_to_a_player_host() -> void:
	assert_array(_mid_match_sends(NetworkManager.Mode.CLIENT)).is_equal(["_rpc_concede", "_rpc_rematch_declined"])
	assert_array(_mid_match_sends(NetworkManager.Mode.ONLINE_CLIENT)).is_equal(["_rpc_concede", "_rpc_rematch_declined"])


func test_a_dedicated_servers_client_leaving_mid_match_sends_nothing() -> void:
	assert_array(_mid_match_sends(NetworkManager.Mode.ONLINE)).is_empty()
