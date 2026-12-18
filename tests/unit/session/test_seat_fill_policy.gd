extends GdUnitTestSuite

## SeatFillPolicy (scripts/session/seat_fill_policy.gd): how this screen's
## seats are filled, read from NetworkManager (and a lesson's SessionConfig),
## for GameSession.table (maintainability T3,
## hunterdurbin/godzilla-sim-issue-tracker#263). The only code that reads
## those singletons for seat fills (scripts/tools/check_table_view_reads.py).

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


## The view this screen gets: the policy's fills and viewer, no GameState.
func _view(config: SessionConfig = null) -> TableView:
	return TableView.for_fills(null, SeatFillPolicy.local_fills(config), SeatFillPolicy.local_viewer())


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
	var view := TableView.for_fills(null, SeatFillPolicy.server_fills(2), -1)
	assert_array(_kinds(view)).is_equal([REMOTE, REMOTE])
	assert_int(view.acting_seat()).is_equal(-1)
