class_name GameBoardLocalSeats
extends LocalSeats

## GameBoard's LocalSeats adapter (ADR 0014,
## hunterdurbin/godzilla-sim-issue-tracker#275): MatchHost hands it the
## seat-addressed events of a seat played at this screen, and it shows them
## on the board. Each call names its seat, so a hotseat board serves both of
## its seats through it. Installed by GameBoard._ready with
## GameSession.host_match; GameBoardHostPort is its twin for what the host
## receives from its clients.

var _board: GameBoard


func _init(board: GameBoard) -> void:
	_board = board


## The chooser picks go first / go second (FirstPlayerUI; the answer comes
## back through the board's first-player sink). Another seat here waits,
## unless the chooser is played here too: then the board shows the choice.
func offer_first_player_choice(seat: int, chooser: int) -> void:
	var table := _board.session.table
	if seat == chooser:
		_board.board_sfx.play_start_sounds(BoardSfx.StartMoment.CHOICE_OFFERED)
		_board.first_player.start_choice(chooser)
	elif table.kind(chooser) != TableView.SeatKind.LOCAL:
		_board.first_player.start_waiting()
		_board.first_player.chooser_id = chooser


## `seat`'s game actions: the action buttons for `valid_actions` (the
## playable cards and zones are the session's MatchView's).
func prompt_action(_seat: int, valid_actions: Array) -> void:
	_board.action_offers.update_action_buttons(valid_actions)


## `seat`'s advance confirmation: auto-skipped when the seat's setting says so
## and the policy allows it (a refused auto-skip shows the step instead: it
## is the setting's, not a gesture), else shown on the Confirm button.
func request_confirmation(seat: int, prompt: String, setting: String) -> void:
	if _board.turn_tracker.player_settings[seat].get(setting, false) \
			and _board.input_router.allows(BoardIntent.confirm_advance(seat, BoardIntent.PROBE)):
		_board.input_router.submit(BoardIntent.confirm_advance(seat, &"auto_skip"))
		return
	_board.show_advance_confirmation(prompt, seat)


## `seat`'s dragged card goes back to its hand, then the boards redraw in
## case the cost prompt changed hand or discard state.
func restore_cancelled_play(seat: int) -> void:
	_board.return_cancelled_play_to_hand(seat)
	_board.sync_seat_boards()
