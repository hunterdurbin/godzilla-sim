class_name SeatFillPolicy
extends RefCounted

## How this screen's seats are filled, for GameSession.table (TableView;
## maintainability T3, hunterdurbin/godzilla-sim-issue-tracker#263). The only
## code that reads NetworkManager / SessionConfig for seat fills: the board
## asks the view, never those singletons (check_table_view_reads.py).
##
## Fills, per NetworkManager.mode (the viewer's seat is always LOCAL):
## - online / LAN (NetworkManager.is_multiplayer()): every other seat REMOTE;
## - SOLO_BOT: every other seat BOT, tagged lobby-bot while a lobby waits
##   behind the match (NetworkManager.is_lobby_bot_game());
## - LESSON: the config's scripted seats SCRIPTED (else every other seat);
## - SOLO: every seat LOCAL (hotseat).
## The dedicated server's are every seat REMOTE, watched by nobody (-1).


## This screen's fills, one per seat of `config`'s Table (two seats when
## there is no config: the board's own SessionConfig is built later, from
## the same singletons).
static func local_fills(config: SessionConfig = null) -> Array:
	var seats: int = config.seat_count if config else 2
	var viewer_seat := local_viewer()
	var others := TableView.SeatKind.LOCAL
	var lobby_bot := false
	if NetworkManager.is_multiplayer():
		others = TableView.SeatKind.REMOTE
	elif NetworkManager.mode == NetworkManager.Mode.SOLO_BOT:
		others = TableView.SeatKind.BOT
		lobby_bot = NetworkManager.is_lobby_bot_game()
	var scripted: Array[int] = []
	if NetworkManager.mode == NetworkManager.Mode.LESSON:
		if config and config.is_lesson:
			scripted = config.scripted_seats
		else:
			for seat in range(seats):
				if seat != viewer_seat:
					scripted.append(seat)
	var fills: Array = []
	for seat in range(seats):
		if seat == viewer_seat:
			fills.append(TableView.fill(TableView.SeatKind.LOCAL))
		elif seat in scripted:
			fills.append(TableView.fill(TableView.SeatKind.SCRIPTED))
		else:
			fills.append(TableView.fill(others, lobby_bot))
	return fills


## The seat this screen watches from: the seat NetworkManager assigned it
## online, else the local seat it set (a loaded save's or a lesson's), else 0.
static func local_viewer() -> int:
	if NetworkManager.is_multiplayer():
		return NetworkManager.get_local_player_id()
	return NetworkManager.local_player_id if NetworkManager.local_player_id >= 0 else 0


## The dedicated server's fills: every seat REMOTE (its viewer is -1).
static func server_fills(seat_count: int) -> Array:
	var fills: Array = []
	for _seat in range(seat_count):
		fills.append(TableView.fill(TableView.SeatKind.REMOTE))
	return fills
