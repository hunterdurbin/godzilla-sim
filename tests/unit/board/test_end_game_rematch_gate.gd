extends GdUnitTestSuite

## A rematch request from the opponent — with or without a deck change —, a
## decline and the host's execute are taken only once the match has ended, on
## the host and on the client alike:
## one check in EndGameController, which both board adapters forward to
## (hunterdurbin/godzilla-sim-issue-tracker#202, after #51 for the server).


## The LogChat calls the modules make (`_board.log_chat`).
class StubLogChat extends RefCounted:
	var logged: Array[Dictionary] = []

	func append_message(token: Dictionary) -> void:
		logged.append(token)


## The board fields the rematch handlers read.
class StubBoard extends Node:
	var end_game_panel: Control
	var btn_rematch: Button
	var log_chat := StubLogChat.new()
	var rematch_resets: int = 0

	func execute_rematch() -> void:
		rematch_resets += 1


var _board: StubBoard
var _end_game: EndGameController


func before_test() -> void:
	_board = auto_free(StubBoard.new())
	_board.end_game_panel = auto_free(Control.new())
	_board.end_game_panel.visible = false # mid-match
	_board.btn_rematch = auto_free(Button.new())
	_board.btn_rematch.visible = true
	_end_game = auto_free(EndGameController.new())
	_end_game._board = _board


func test_mid_match_request_with_deck_changes_nothing() -> void:
	_end_game.rpc_rematch_with_deck()

	assert_bool(_end_game.opponent_rematch_requested).is_false()
	assert_array(_board.log_chat.logged).is_empty()


func test_mid_match_plain_request_changes_nothing() -> void:
	_end_game.rpc_rematch_requested()

	assert_bool(_end_game.opponent_rematch_requested).is_false()
	assert_array(_board.log_chat.logged).is_empty()


func test_mid_match_decline_changes_nothing() -> void:
	_end_game.show_rematch_declined()

	assert_bool(_board.btn_rematch.visible).is_true()


func test_mid_match_execute_rematch_does_not_reset_the_board() -> void:
	_end_game.rpc_execute_rematch()

	assert_int(_board.rematch_resets).is_equal(0)


func test_execute_rematch_after_the_match_ends_resets_the_board() -> void:
	_board.end_game_panel.visible = true

	_end_game.rpc_execute_rematch()

	assert_int(_board.rematch_resets).is_equal(1)


func test_request_with_deck_after_the_match_ends_logs_a_new_deck() -> void:
	_board.end_game_panel.visible = true

	_end_game.rpc_rematch_with_deck()

	assert_bool(_end_game.opponent_rematch_requested).is_true()
	assert_array(_board.log_chat.logged).contains_exactly([GameLog.opponent_wants_rematch(true)])


func test_plain_request_after_the_match_ends_is_taken() -> void:
	_board.end_game_panel.visible = true

	_end_game.rpc_rematch_requested()

	assert_bool(_end_game.opponent_rematch_requested).is_true()
	assert_array(_board.log_chat.logged).has_size(1)


## A win this screen's player claimed because the opponent left reads "You
## Win! Opponent disconnected" (the game-over path picks it from the reason
## and the winner; hunterdurbin/godzilla-sim-issue-tracker#275 PR 3).
func test_a_claimed_win_reads_you_win_opponent_disconnected() -> void:
	var table := TableView.new(func() -> GameState: return null)
	table.bind([TableView.Fill.new(TableView.SeatKind.LOCAL), TableView.Fill.new(TableView.SeatKind.REMOTE)] as Array[TableView.Fill], 0)
	_end_game._table = table

	assert_str(_end_game._end_text(0, EndGameController.REASON_DISCONNECT)).is_equal(tr("STR_GB_YOU_WIN_OPP_DISC"))
