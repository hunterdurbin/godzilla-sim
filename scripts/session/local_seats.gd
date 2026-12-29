class_name LocalSeats
extends RefCounted

## What MatchHost hands the board for a seat played at this screen
## (`TableView.kind(seat) == LOCAL`; ADR 0014,
## hunterdurbin/godzilla-sim-issue-tracker#275): the four seat-addressed
## events of the host's match flow. Each call names its seat, so a hotseat
## board serves both of its seats through one adapter. A REMOTE seat's events
## go over the network instead, and a BOT or SCRIPTED seat's to nobody (what
## drives the seat answers the engine itself). Redraws come from
## MatchHost.match_changed, not from here.
##
## Every method is a no-op here. The dedicated server's HeadlessBoard keeps
## this base (it seats nobody); GameBoard installs an adapter subclass.


## `seat` sees the first-player choice: it chooses who goes first when it is
## `chooser`, otherwise it waits for the chooser. The answer goes back through
## MatchHost.first_player_chosen.
func offer_first_player_choice(_seat: int, _chooser: int) -> void:
	pass


## The engine awaits `seat`'s next game action; `valid_actions` are the
## ActionTypes it may take.
func prompt_action(_seat: int, _valid_actions: Array) -> void:
	pass


## `seat`'s turn reached a step it confirms (`prompt`, a translation key);
## `setting` names the player's auto-skip setting for it.
func request_confirmation(_seat: int, _prompt: String, _setting: String) -> void:
	pass


## `seat`'s pending play was cancelled (a declined cost, an aborted
## invasion): put the dragged card back in its hand.
func restore_cancelled_play(_seat: int) -> void:
	pass
