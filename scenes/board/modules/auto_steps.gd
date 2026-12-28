class_name AutoSteps
extends Node

## The phase steps a player confirms, shown on Confirm or confirmed by their
## auto setting (hunterdurbin/godzilla-sim-issue-tracker#432; ADR 0012 as
## amended), public as `GameBoard.auto_steps`. The one place for both ways a
## step is asked of this screen: `GameBoardLocalSeats.request_confirmation` (a
## seat played at a host's or solo board) and
## `GameBoardClientPort.show_confirmation` (an online client, whose flights
## arrive with the state broadcast sent ahead of the question).
##
## An automatic step waits until this board's card flights have finished
## (`FlightQueue.is_busy`), so one step's flights never pile up behind
## another's and speed the queue up. Only the flights: the turn toast, which
## a bot's Quiet board includes, doesn't pile up. Nothing shows meanwhile.
## With nothing flying (Animation speed Off) it is confirmed at once, and
## after the bots' ceiling it goes on with a warning. The engine never waits
## for the board: to it, the player has not answered yet.
##
## At most one step waits, the one asked last. It is let go (`drop`) when it
## is answered another way (`GameBoard.close_advance_confirmation`), the match
## ends or is reset, or a client loses its link (its resync asks again) or is
## offered actions. The setting and the policy are read again every frame of
## the wait: turned off, the step shows on Confirm. The wait is this node's
## `_process`, not a coroutine, so a board going away leaves nothing behind.

## Seconds a step waits for the flights at most, the bots' ceiling.
var ceiling: float = BotPlayer.QUIET_BOARD_CEILING_SEC
## Steps that went on at the ceiling with cards still flying (the tests and
## verify scenarios read it; each also warns).
var ceiling_hits: int = 0

var _board: Node
var _session: GameSession
## The step that waits, while `_process` is on.
var _seat: int = -1
var _prompt: String = ""
var _setting: String = ""
var _seconds_left: float = 0.0


func _ready() -> void:
	set_process(false)
	_board = get_parent()
	_session = BoardModule.find_session(self)
	_session.match_reset.connect(drop)


## The engine asks `seat` to confirm a step: `prompt` is Confirm's text,
## `setting` the auto setting that confirms it. A policy that refuses the
## automatic confirmation shows the step instead: it is the setting's, not a
## gesture.
func request(seat: int, prompt: String, setting: String) -> void:
	drop()
	if not _is_automatic(seat, setting):
		_board.show_advance_confirmation(prompt, seat)
	elif not _board.flight_queue.is_busy():
		_confirm(seat)
	else:
		_seat = seat
		_prompt = prompt
		_setting = setting
		_seconds_left = ceiling
		set_process(true)


## Whether an automatic step waits for the card flights.
func is_waiting() -> bool:
	return is_processing()


## Let go of the waiting step unconfirmed. Nothing when none waits.
func drop() -> void:
	set_process(false)


func _process(delta: float) -> void:
	_seconds_left -= delta
	if _session.is_match_over():
		drop()
	elif not _is_automatic(_seat, _setting):
		drop()
		_board.show_advance_confirmation(_prompt, _seat)
	elif not _board.flight_queue.is_busy():
		_confirm(_seat)
	elif _seconds_left <= 0.0:
		ceiling_hits += 1
		push_warning("[AutoSteps] p%d: cards are still flying after %.1f s; confirming %s anyway" % [
				_seat + 1, ceiling, _prompt])
		_confirm(_seat)


func _is_automatic(seat: int, setting: String) -> bool:
	return _board.turn_tracker.player_settings[seat].get(setting, false) \
			and _board.input_router.allows(BoardIntent.confirm_advance(seat, BoardIntent.PROBE))


## The engine may ask the next step before this returns.
func _confirm(seat: int) -> void:
	drop()
	_board.input_router.submit(BoardIntent.confirm_advance(seat, &"auto_skip"))
