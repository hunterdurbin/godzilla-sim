extends GdUnitTestSuite

## TurnTrackerModule's turn indicators (scenes/board/modules/turn_tracker.gd):
## the playmat outline and the turn toast follow the seat a person plays at
## this screen, so in hotseat every seat's turn is "your turn"; a bot's, a
## lesson script's or a remote seat's turn is the opponent's
## (hunterdurbin/godzilla-sim-issue-tracker#284). Modes:
## GameSettings.IndicatorMode.

const States := preload("res://tests/fixtures/states.gd")

const LOCAL := TableView.SeatKind.LOCAL
const REMOTE := TableView.SeatKind.REMOTE
const BOT := TableView.SeatKind.BOT
const SCRIPTED := TableView.SeatKind.SCRIPTED
const OWN := GameSettings.IndicatorMode.OWN_TURN
const OPPONENT := GameSettings.IndicatorMode.OPPONENT_TURN
const BOTH := GameSettings.IndicatorMode.BOTH


## A tracker (never added to the tree: no _ready) reading a view with these
## fills, watched from seat 0.
func _tracker(kinds: Array) -> TurnTrackerModule:
	var fills: Array[TableView.Fill] = []
	for seat_kind: Variant in kinds:
		fills.append(TableView.Fill.new(int(seat_kind) as TableView.SeatKind))
	var tracker: TurnTrackerModule = auto_free(TurnTrackerModule.new())
	tracker._table = TableView.for_fills(States.make_state(), fills, 0)
	return tracker


## Which GameSettings.IndicatorMode values show an indicator on `pid`'s turn.
func _modes(tracker: TurnTrackerModule, pid: int) -> Array:
	var out: Array = []
	for mode: int in GameSettings.IndicatorMode.values():
		if tracker.indicator_applies(pid, mode):
			out.append(mode)
	return out


func test_hotseat_every_seats_turn_is_your_turn() -> void:
	var tracker := _tracker([LOCAL, LOCAL])
	assert_array(_modes(tracker, 0)).is_equal([OWN, BOTH])
	assert_array(_modes(tracker, 1)).is_equal([OWN, BOTH])
	assert_str(tracker.turn_toast_text(0)).is_equal(tracker.tr("STR_GB_YOUR_TURN"))
	assert_str(tracker.turn_toast_text(1)).is_equal(tracker.tr("STR_GB_YOUR_TURN"))


func test_bot_game_the_bots_turn_is_the_opponents() -> void:
	var tracker := _tracker([LOCAL, BOT])
	assert_array(_modes(tracker, 0)).is_equal([OWN, BOTH])
	assert_array(_modes(tracker, 1)).is_equal([OPPONENT, BOTH])
	assert_str(tracker.turn_toast_text(0)).is_equal(tracker.tr("STR_GB_YOUR_TURN"))
	assert_str(tracker.turn_toast_text(1)).is_equal(tracker.tr("STR_GB_OPPONENT_TURN"))


func test_online_game_the_remote_seats_turn_is_the_opponents() -> void:
	var tracker := _tracker([LOCAL, REMOTE])
	assert_array(_modes(tracker, 0)).is_equal([OWN, BOTH])
	assert_array(_modes(tracker, 1)).is_equal([OPPONENT, BOTH])
	assert_str(tracker.turn_toast_text(0)).is_equal(tracker.tr("STR_GB_YOUR_TURN"))
	assert_str(tracker.turn_toast_text(1)).is_equal(tracker.tr("STR_GB_OPPONENT_TURN"))


func test_lesson_the_scripted_seats_turn_is_the_opponents() -> void:
	var tracker := _tracker([LOCAL, SCRIPTED])
	assert_array(_modes(tracker, 1)).is_equal([OPPONENT, BOTH])
	assert_str(tracker.turn_toast_text(1)).is_equal(tracker.tr("STR_GB_OPPONENT_TURN"))


func test_the_two_toast_texts_differ() -> void:
	# Guards the assertions above against a missing translation that would
	# make both texts the same key.
	var tracker := _tracker([LOCAL, BOT])
	assert_str(tracker.tr("STR_GB_YOUR_TURN")).is_not_equal(tracker.tr("STR_GB_OPPONENT_TURN"))
