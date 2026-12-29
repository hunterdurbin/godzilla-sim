extends GdUnitTestSuite

## The end panel's counter-point line (hunterdurbin/godzilla-sim-issue-tracker#233):
## at an All Together table every player's counter points follow the result
## (AT-3.2.1, AT-5.4.3), a counter-point victory's 10 among them; at
## Head-to-head there is no such line.

const States := preload("res://tests/fixtures/states.gd")
const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _host: SessionTree
var _tm: TurnManager
var _saved_names: Array[String] = []


func before_test() -> void:
	_saved_names = GameLog.player_names.duplicate()


func after_test() -> void:
	GameLog.player_names = _saved_names
	if _host != null:
		_host.session._turn_manager = null
		_host.board.free()
		_host = null
	if _tm != null:
		_tm.teardown()
		_tm = null


func _end_game(state: GameState) -> EndGameController:
	_host = SessionTree.new(self)
	_tm = States.make_turn_manager(state)
	_host.session._turn_manager = _tm
	var fills: Array[TableView.Fill] = []
	for _seat in range(state.seat_count()):
		fills.append(TableView.Fill.new(TableView.SeatKind.LOCAL))
	var end_game: EndGameController = auto_free(EndGameController.new())
	end_game._session = _host.session
	end_game._table = TableView.for_fills(state, fills, 0)
	var names: Array[String] = []
	for seat in range(state.seat_count()):
		names.append("P%d" % seat)
	GameLog.player_names = names
	return end_game


func test_all_together_lists_every_players_counter_points() -> void:
	var state := States.make_table(4)
	for seat in range(4):
		state.players[seat].counter_points = [3, 10, 0, 7][seat]
	var text := _end_game(state)._end_text(1, CounterResolver.REASON_COUNTER_POINT_VICTORY)
	var lines := text.split("\n")
	# The result, the reason, the header, then one player per line.
	assert_int(lines.size()).is_equal(7)
	for seat in range(4):
		assert_str(lines[3 + seat]).is_equal("P%d: %d" % [seat, [3, 10, 0, 7][seat]])


func test_head_to_head_has_no_counter_point_line() -> void:
	var state := States.make_table(2)
	var text := _end_game(state)._end_text(0, "STR_LOG_REASON_INVASION_VICTORY")
	assert_int(text.split("\n").size()).is_equal(2)
