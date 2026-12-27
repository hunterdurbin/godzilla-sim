extends GdUnitTestSuite

## Which sounds a hosted start plays, per mode and StartMoment
## (GameBoard.start_sounds; hunterdurbin/godzilla-sim-issue-tracker#315).
## All Together with a bot has one moment: game_start alone, so game_setup
## does not play on top of it.

const LOCAL := TableView.SeatKind.LOCAL
const BOT := TableView.SeatKind.BOT
const REMOTE := TableView.SeatKind.REMOTE


func _table(kinds: Array) -> TableView:
	var fills: Array[TableView.Fill] = []
	for kind: TableView.SeatKind in kinds:
		fills.append(TableView.Fill.new(kind))
	var table := GameState.Table.HEAD_TO_HEAD if kinds.size() == 2 else GameState.Table.ALL_TOGETHER
	return TableView.for_fills(GameState.new(kinds.size(), table), fills, 0)


func _assert_sounds(kinds: Array, offered: Array, decided: Array) -> void:
	var table := _table(kinds)
	assert_array(GameBoard.start_sounds(GameBoard.StartMoment.CHOICE_OFFERED, table)).is_equal(offered)
	assert_array(GameBoard.start_sounds(GameBoard.StartMoment.DECIDED, table)).is_equal(decided)
	assert_array(GameBoard.start_sounds(GameBoard.StartMoment.RESUMED, table)).is_equal(["game_setup"])
	# check_sfx_names.py does not see these names (they are not passed to play
	# as literals): each must be one SfxManager loaded.
	for sound_name: String in offered + decided + ["game_setup"]:
		assert_float(SfxManager.sound_length(sound_name)).is_greater(0.0)


# CHOICE_OFFERED only happens where a seat chooses (Head-to-head with a bot or
# a remote seat); the All Together rows pin what the rule answers there anyway.
func test_hotseat() -> void:
	_assert_sounds([LOCAL, LOCAL], [], ["game_setup"])


func test_head_to_head_with_a_bot() -> void:
	_assert_sounds([LOCAL, BOT], ["game_start"], ["game_setup"])


func test_online() -> void:
	_assert_sounds([LOCAL, REMOTE], [], ["game_start"])


func test_all_together_without_a_bot() -> void:
	_assert_sounds([LOCAL, LOCAL, LOCAL], [], ["game_setup"])


func test_all_together_with_a_bot() -> void:
	_assert_sounds([LOCAL, BOT, BOT], ["game_start"], ["game_start"])


func test_all_together_with_a_bot_and_another_person() -> void:
	_assert_sounds([LOCAL, LOCAL, BOT], ["game_start"], ["game_start"])
