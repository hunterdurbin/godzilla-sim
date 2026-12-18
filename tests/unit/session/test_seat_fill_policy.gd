extends GdUnitTestSuite

## SeatFillPolicy (scripts/session/seat_fill_policy.gd): how this screen's
## seats are filled, read from NetworkManager (and a lesson's SessionConfig),
## for GameSession.table (maintainability T3,
## hunterdurbin/godzilla-sim-issue-tracker#263). The only code that reads
## those singletons for seat fills (scripts/tools/check_table_view_reads.py).

## The one board field the session layer reads (test_automated_seat.gd).
class StubBoard extends Node:
	var local_player_id: int = 0


const LOCAL := TableView.SeatKind.LOCAL
const REMOTE := TableView.SeatKind.REMOTE
const BOT := TableView.SeatKind.BOT
const SCRIPTED := TableView.SeatKind.SCRIPTED

var _mode_before: NetworkManager.Mode
var _pid_before: int
var _lobby_before: bool


func before_test() -> void:
	_mode_before = NetworkManager.mode
	_pid_before = NetworkManager.local_player_id
	_lobby_before = NetworkManager._lobby_resume_active


func after_test() -> void:
	NetworkManager.mode = _mode_before
	NetworkManager.local_player_id = _pid_before
	NetworkManager._lobby_resume_active = _lobby_before


## The view this screen gets before its match: the policy's fills and viewer,
## no GameState.
func _view(config: SessionConfig = null) -> TableView:
	var policy := SeatFillPolicy.local(config)
	return TableView.for_fills(null, policy.fills(policy.seats_before_match), policy.viewer_seat)


func _fill_kinds(fills: Array[TableView.Fill]) -> Array:
	var out: Array = []
	for f in fills:
		out.append(f.kind)
	return out


func _kinds(view: TableView) -> Array:
	var out: Array = []
	for seat in range(view.seat_count()):
		out.append(view.kind(seat))
	return out


func test_solo_fills_every_seat_at_this_screen() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO
	NetworkManager.local_player_id = 0
	var view := _view()
	assert_array(_kinds(view)).is_equal([LOCAL, LOCAL])
	assert_int(view.viewer()).is_equal(0)


func test_solo_watches_from_a_loaded_save_seat() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO
	NetworkManager.local_player_id = 1
	assert_int(_view().viewer()).is_equal(1)


func test_solo_with_no_seat_set_watches_from_seat_zero() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO
	NetworkManager.local_player_id = -1
	assert_int(_view().viewer()).is_equal(0)


func test_solo_bot_seats_the_bot() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_player_id = 0
	NetworkManager._lobby_resume_active = false
	var view := _view()
	assert_array(_kinds(view)).is_equal([LOCAL, BOT])
	assert_bool(view.is_lobby_bot()).is_false()


func test_lobby_bot_tags_the_bot_fill() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_player_id = 0
	NetworkManager._lobby_resume_active = true
	var view := _view()
	assert_array(_kinds(view)).is_equal([LOCAL, BOT])
	assert_bool(view.is_lobby_bot()).is_true()


func test_lesson_scripts_every_seat_but_the_humans() -> void:
	NetworkManager.mode = NetworkManager.Mode.LESSON
	NetworkManager.local_player_id = NetworkManager.LESSON_HUMAN_SEAT
	var view := _view()
	assert_bool(view.is_lesson()).is_true()
	assert_int(view.viewer()).is_equal(NetworkManager.LESSON_HUMAN_SEAT)
	assert_int(view.kind(NetworkManager.LESSON_HUMAN_SEAT)).is_equal(LOCAL)
	assert_int(view.kind(1 - NetworkManager.LESSON_HUMAN_SEAT)).is_equal(SCRIPTED)


func test_lesson_config_names_the_scripted_seats() -> void:
	NetworkManager.mode = NetworkManager.Mode.LESSON
	NetworkManager.local_player_id = 0
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 3
	cfg.is_lesson = true
	cfg.scripted_seats = [2] as Array[int]
	assert_array(_kinds(_view(cfg))).is_equal([LOCAL, LOCAL, SCRIPTED])


func test_online_client_watches_from_its_own_seat_and_the_other_is_remote() -> void:
	NetworkManager.mode = NetworkManager.Mode.ONLINE_CLIENT
	NetworkManager.local_player_id = 1
	var view := _view()
	assert_array(_kinds(view)).is_equal([REMOTE, LOCAL])
	assert_int(view.viewer()).is_equal(1)
	assert_bool(view.has_remote_seats()).is_true()


func test_lan_host_seat_zero_local() -> void:
	NetworkManager.mode = NetworkManager.Mode.HOST
	NetworkManager.local_player_id = 0
	assert_array(_kinds(_view())).is_equal([LOCAL, REMOTE])


func test_a_config_seats_the_table_it_names() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO
	NetworkManager.local_player_id = 0
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 4
	assert_array(_kinds(_view(cfg))).is_equal([LOCAL, LOCAL, LOCAL, LOCAL])


func test_dedicated_server_fills_every_seat_remote() -> void:
	var policy := SeatFillPolicy.server(2)
	assert_int(policy.viewer_seat).is_equal(-1)
	assert_int(policy.seats_before_match).is_equal(2)
	var view := TableView.for_fills(null, policy.fills(2), policy.viewer_seat)
	assert_array(_kinds(view)).is_equal([REMOTE, REMOTE])
	assert_int(view.acting_seat()).is_equal(-1)
	assert_array(_fill_kinds(policy.fills(4))).is_equal([REMOTE, REMOTE, REMOTE, REMOTE])


# --- One fill per seat of the match actually run ---


func test_with_no_config_the_policy_expects_head_to_head() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO
	assert_int(SeatFillPolicy.local().seats_before_match).is_equal(2)


func test_fills_cover_every_seat_asked_for() -> void:
	NetworkManager.local_player_id = 0
	NetworkManager._lobby_resume_active = false
	NetworkManager.mode = NetworkManager.Mode.SOLO
	assert_array(_fill_kinds(SeatFillPolicy.local().fills(4))).is_equal([LOCAL, LOCAL, LOCAL, LOCAL])
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	assert_array(_fill_kinds(SeatFillPolicy.local().fills(3))).is_equal([LOCAL, BOT, BOT])
	NetworkManager.mode = NetworkManager.Mode.LESSON
	assert_array(_fill_kinds(SeatFillPolicy.local().fills(3))).is_equal([LOCAL, SCRIPTED, SCRIPTED])
	NetworkManager.mode = NetworkManager.Mode.HOST
	assert_array(_fill_kinds(SeatFillPolicy.local().fills(3))).is_equal([LOCAL, REMOTE, REMOTE])


## The singletons are read once, when the policy is made: NetworkManager's mode
## changes under a live lobby-bot board, and the old flags were set once.
func test_the_policy_is_read_once() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_player_id = 0
	NetworkManager._lobby_resume_active = true
	var policy := SeatFillPolicy.local()
	NetworkManager.mode = NetworkManager.Mode.HOST
	NetworkManager._lobby_resume_active = false
	var view := TableView.for_fills(null, policy.fills(2), policy.viewer_seat)
	assert_array(_kinds(view)).is_equal([LOCAL, BOT])
	assert_bool(view.is_lobby_bot()).is_true()


# --- On the session: the fills follow the GameState it runs ---


## A session in the board's tree contract (GameBoard/GameSession), as
## test_automated_seat.gd builds it.
func _session_in_tree() -> GameSession:
	var board: StubBoard = auto_free(StubBoard.new())
	board.name = "GameBoard"
	var session := GameSession.new()
	session.name = "GameSession"
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	session.add_child(sync)
	var router := EffectUIRouter.new()
	router.name = "EffectUIRouter"
	session.add_child(router)
	board.add_child(session)
	add_child(board)
	return session


func _all_together_save(seats: int) -> Dictionary:
	var players: Array = []
	for seat in range(seats):
		players.append({"player_id": seat})
	return {"turn_number": 3, "table": GameState.Table.ALL_TOGETHER, "players": players}


func test_a_loaded_all_together_save_fills_every_seat_and_is_not_multiplayer() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO
	NetworkManager.local_player_id = 0
	var session := _session_in_tree()
	session.bind_table() # no config: the board's is built later
	assert_int(session.table.seat_count()).is_equal(2)
	session.start_host_session(CardData, 0, _all_together_save(3), SessionConfig.new())
	assert_int(session.table.table()).is_equal(GameState.Table.ALL_TOGETHER)
	assert_array(_kinds(session.table)).is_equal([LOCAL, LOCAL, LOCAL])
	assert_bool(session.table.has_remote_seats()).is_false()


func test_a_four_seat_bot_match_fills_every_seat() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_player_id = 0
	NetworkManager._lobby_resume_active = false
	var session := _session_in_tree()
	session.bind_table()
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 4
	session.start_host_session(CardData, 0, {}, cfg)
	assert_array(_kinds(session.table)).is_equal([LOCAL, BOT, BOT, BOT])
	assert_bool(session.table.has_remote_seats()).is_false()
	assert_bool(session.table.has_kind(BOT)).is_true()


func test_the_dedicated_servers_match_stays_every_seat_remote() -> void:
	var session := _session_in_tree()
	session.bind_server_table(3)
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 3
	session.start_host_session(CardData, -1, {}, cfg)
	assert_array(_kinds(session.table)).is_equal([REMOTE, REMOTE, REMOTE])
	assert_int(session.table.viewer()).is_equal(-1)
