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

	func _execute_rematch() -> void:
		rematch_resets += 1


const SEAT := 1

var _board: StubBoard
var _end_game: EndGameController
var _saved_mode: String
var _saved_deck: Variant


func before_test() -> void:
	_board = auto_free(StubBoard.new())
	_board.end_game_panel = auto_free(Control.new())
	_board.end_game_panel.visible = false # mid-match
	_board.btn_rematch = auto_free(Button.new())
	_board.btn_rematch.visible = true
	_end_game = auto_free(EndGameController.new())
	_end_game._board = _board
	_saved_mode = NetworkManager.format
	NetworkManager.format = "unrestricted"
	_saved_deck = DecklistManager._player_decks[SEAT]


func after_test() -> void:
	NetworkManager.format = _saved_mode
	DecklistManager._player_decks[SEAT] = _saved_deck


func test_mid_match_request_with_deck_changes_nothing() -> void:
	_end_game.rpc_rematch_with_deck(SEAT, _legal_deck_payload())

	assert_that(DecklistManager._player_decks[SEAT]).is_equal(_saved_deck)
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


func test_request_with_deck_after_the_match_ends_is_taken() -> void:
	_board.end_game_panel.visible = true

	_end_game.rpc_rematch_with_deck(SEAT, _legal_deck_payload())

	assert_str(DecklistManager.get_player_deck_name(SEAT)).is_equal("Blue Mech")
	assert_bool(_end_game.opponent_rematch_requested).is_true()
	assert_array(_board.log_chat.logged).has_size(1)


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


## A legal deck (a 50-card sim deck), as the rematch RPC carries it.
func _legal_deck_payload() -> Dictionary:
	var payload := {"deck_name": "Blue Mech", "monster": [], "main": []}
	var section := ""
	for line in FileAccess.get_file_as_string("res://tests/sim/decks/blue_mech_03.deck").split("\n"):
		line = line.strip_edges()
		if line.begins_with("["):
			section = "monster" if line == "[monster deck]" else "main"
		elif not line.is_empty():
			payload[section].append({"card_number": line.get_slice(" ", 1), "quantity": int(line.get_slice(" ", 0))})
	assert_array(FormatValidator.validate("unrestricted", payload["monster"], payload["main"])).is_empty()
	return payload
