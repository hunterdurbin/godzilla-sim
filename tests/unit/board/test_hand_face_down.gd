extends GdUnitTestSuite

## Which hands a board shows face down (BoardLayoutController.hand_face_down;
## hunterdurbin/godzilla-sim-issue-tracker#346): at a Solo v Bot table the
## human's hand is face up at any seat — a replay's Play From Here seats
## you where you watched — and each bot's follows the bot-cards toggle.

const K := TableView.SeatKind


func _table(kinds: Array, viewer: int) -> TableView:
	var fills: Array[TableView.Fill] = []
	for kind: int in kinds:
		fills.append(TableView.Fill.new(kind))
	var table := GameState.Table.HEAD_TO_HEAD if kinds.size() == 2 else GameState.Table.ALL_TOGETHER
	return TableView.for_fills(GameState.new(kinds.size(), table), fills, viewer)


func _face_down(table: TableView, shown: bool, automated: Array = []) -> Array:
	var out: Array = []
	for seat in range(table.seat_count()):
		out.append(BoardLayoutController.hand_face_down(table, seat, shown, seat in automated))
	return out


func test_an_all_together_human_in_seat_3_sees_their_own_hand() -> void:
	var table := _table([K.BOT, K.BOT, K.LOCAL, K.BOT], 2)
	assert_array(_face_down(table, false)).is_equal([true, true, false, true])
	assert_array(_face_down(table, true)).is_equal([false, false, false, false])


func test_a_head_to_head_human_in_seat_2_sees_their_own_hand() -> void:
	var table := _table([K.BOT, K.LOCAL], 1)
	assert_array(_face_down(table, false)).is_equal([true, false])
	assert_array(_face_down(table, true)).is_equal([false, false])
	assert_array(_face_down(_table([K.LOCAL, K.BOT], 0), false)).is_equal([false, true])


func test_a_lesson_hides_the_scripted_seat_only() -> void:
	var table := _table([K.LOCAL, K.SCRIPTED], 0)
	assert_array(_face_down(table, false, [1])).is_equal([false, true])


func test_multiplayer_shows_only_this_screen_s_hand() -> void:
	var table := _table([K.REMOTE, K.LOCAL], 1)
	assert_array(_face_down(table, true)).is_equal([true, false])


func test_hotseat_shows_every_hand() -> void:
	assert_array(_face_down(_table([K.LOCAL, K.LOCAL], 0), false)).is_equal([false, false])
