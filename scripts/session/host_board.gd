class_name HostBoard
extends RefCounted

## What the HOST of a multiplayer match receives from its clients
## (hunterdurbin/godzilla-sim-issue-tracker#44 rows 1-3): the first-player
## choice, concede, claim-win, rematch negotiation and chat, plus the session's
## host-side callbacks. MultiplayerSync drops these RPCs on a client, resolves
## the sender's seat from its NetContext (a sender with no seat is dropped)
## and calls one of these methods with typed values. What a client receives
## goes to ClientBoard instead.
##
## Every method is a no-op here. GameBoard and HeadlessBoard each hold an
## adapter subclass that overrides what it handles; the harness stub is never
## a host and keeps this base.


# --- From a client (sender_player_id = the sender's seat) ---

func first_player_chosen(_sender_player_id: int, _chosen_id: int) -> void:
	pass


func concede(_sender_player_id: int) -> void:
	pass


## Dedicated server only: may this seat claim the win (the opponent's
## reconnect grace period ran out)?
func can_claim_win(_sender_player_id: int) -> bool:
	return false


func rematch_requested(_sender_player_id: int) -> void:
	pass


## A rematch request with a changed deck: {deck_name, monster, main}.
func rematch_with_deck(_sender_player_id: int, _payload: Dictionary) -> void:
	pass


func rematch_declined(_sender_player_id: int) -> void:
	pass


## The client has one more of the replays the host handed over.
func replay_saved(_sender_player_id: int) -> void:
	pass


func receive_chat(_sender_player_id: int, _text: String) -> void:
	pass


# --- From the session ---

## A client's player name landed in game_state.player_names.
func player_names_changed() -> void:
	pass


## Resync with no prompt pending: re-offer the current turn's actions.
func resume_action_prompt(_valid_actions: Array) -> void:
	pass
