class_name SeatFillPolicy
extends RefCounted

## How this screen's seats are filled, for GameSession.table (TableView;
## maintainability T3, hunterdurbin/godzilla-sim-issue-tracker#263). The only
## code that reads NetworkManager / SessionConfig for seat fills: the board
## asks the view, never those singletons (check_table_view_reads.py).
##
## A policy reads the singletons once, when it is made (local / server), as
## the old seat flags were set once: NetworkManager's mode changes under a
## live lobby-bot board. fills(n) then answers one fill per seat for a match
## of n seats, so GameSession refills the view from the GameState it actually
## runs (a loaded All Together save, a config's Table).
##
## Fills, per NetworkManager.mode (the viewer's seat is always LOCAL):
## - online / LAN (NetworkManager.is_multiplayer()): every other seat REMOTE;
## - SOLO_BOT: every other seat BOT, tagged lobby-bot while a lobby waits
##   behind the match (NetworkManager.is_lobby_bot_game());
## - LESSON: the config's scripted seats SCRIPTED (else every other seat);
## - SOLO: every seat LOCAL (hotseat).
## The dedicated server's are every seat REMOTE, watched by nobody (-1); a
## screen seated with no NetworkManager seat (the harness stub, session
## tests) has its own seat LOCAL and every other REMOTE.

## The seat this screen watches from; -1 on the dedicated server.
var viewer_seat: int = -1
## How many seats to fill before the match's GameState exists: the config's
## Table, else Head-to-head (a client never has a GameState: #236).
var seats_before_match: int = 2
## How a seat that is neither the viewer's nor scripted is filled.
var _others: TableView.SeatKind = TableView.SeatKind.LOCAL
var _lobby_bot: bool = false
## Seats the lesson script plays (SCRIPTED).
var _scripted: Array[int] = []
## A lesson with no config naming its scripted seats: every other seat is.
var _script_every_other_seat: bool = false


## This screen's policy, read from NetworkManager now (and `config`'s Table
## and scripted seats, when the board starts a match from one).
static func local(config: SessionConfig = null) -> SeatFillPolicy:
	var policy := SeatFillPolicy.new()
	policy.viewer_seat = _local_viewer()
	if config:
		policy.seats_before_match = config.seat_count
	if NetworkManager.is_multiplayer():
		policy._others = TableView.SeatKind.REMOTE
	elif NetworkManager.mode == NetworkManager.Mode.SOLO_BOT:
		policy._others = TableView.SeatKind.BOT
		policy._lobby_bot = NetworkManager.is_lobby_bot_game()
	if NetworkManager.mode == NetworkManager.Mode.LESSON:
		if config and config.is_lesson:
			policy._scripted = config.scripted_seats.duplicate()
		else:
			policy._script_every_other_seat = true
	return policy


## The dedicated server's policy: every seat REMOTE, its viewer -1.
static func server(seat_count: int) -> SeatFillPolicy:
	var policy := SeatFillPolicy.new()
	policy.seats_before_match = seat_count
	policy._others = TableView.SeatKind.REMOTE
	return policy


## A screen seated at `seat` with no NetworkManager seat (the harness stub,
## told its seat by the server; session tests): every other seat REMOTE, at
## Head-to-head (GameSession.bind_seated_table).
static func seated(seat: int) -> SeatFillPolicy:
	var policy := SeatFillPolicy.new()
	policy.viewer_seat = seat
	policy._others = TableView.SeatKind.REMOTE
	return policy


## One fill per seat of a match of `seat_count` seats.
func fills(seat_count: int) -> Array[TableView.Fill]:
	var out: Array[TableView.Fill] = []
	for seat in range(seat_count):
		if seat == viewer_seat:
			out.append(TableView.Fill.new(TableView.SeatKind.LOCAL))
		elif _script_every_other_seat or seat in _scripted:
			out.append(TableView.Fill.new(TableView.SeatKind.SCRIPTED))
		else:
			out.append(TableView.Fill.new(_others, _lobby_bot))
	return out


## The seat this screen watches from: the seat NetworkManager assigned it
## online, else the local seat it set (a loaded save's or a lesson's), else 0.
static func _local_viewer() -> int:
	if NetworkManager.is_multiplayer():
		return NetworkManager.get_local_player_id()
	return NetworkManager.local_player_id if NetworkManager.local_player_id >= 0 else 0
