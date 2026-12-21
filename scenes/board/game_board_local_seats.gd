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
	var table := _board._session.table
	if seat == chooser:
		if not table.has_remote_seats():
			SfxManager.play("game_start") # a bot game's human chooses
		_board._first_player.start_choice(chooser)
	elif table.kind(chooser) != TableView.SeatKind.LOCAL:
		_board._first_player.start_waiting()
		_board._first_player.chooser_id = chooser


## `seat`'s game actions: the action buttons for `valid_actions` (with a
## remote seat at the table, the playable cards and zones as a client gets
## them).
func prompt_action(_seat: int, valid_actions: Array) -> void:
	if _board._session.table.has_remote_seats():
		_board._client_playable = _board._sync.compute_playable_data()
	_board._update_action_buttons(valid_actions)


## `seat`'s step confirmation: auto-skipped when the seat's setting says so
## and the policy allows it (a refused auto-skip shows the step instead: it
## is the setting's, not a gesture), else shown on the Confirm button.
func request_confirmation(seat: int, prompt: String, setting: String) -> void:
	if _board._player_settings[seat].get(setting, false) \
			and _board.input_router.allows(BoardIntent.confirm_step(seat, BoardIntent.PROBE)):
		_board.input_router.submit(BoardIntent.confirm_step(seat, &"auto_skip"))
		return
	_board._show_confirmation(prompt, seat)


## `seat`'s dragged card goes back to its hand, then the boards redraw in
## case the cost prompt changed hand or discard state.
func restore_cancelled_play(seat: int) -> void:
	_board._restore_cancelled_play(seat)
	_board._sync_boards()
