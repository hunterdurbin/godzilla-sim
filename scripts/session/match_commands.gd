class_name MatchCommands
extends RefCounted

## The board's one send port for game actions (GLOSSARY) and engine-choice
## answers (ADR 0009, hunterdurbin/godzilla-sim-issue-tracker#177). The board
## and the effect UI router call it without asking who runs the engine:
## `LocalMatchCommands` (host / solo) hands each call to the session's
## TurnManager or PlayerInput, `RemoteMatchCommands` (client) sends the RPC
## the host's MultiplayerSync already decodes. UI bookkeeping (pending flags,
## button disabling) stays with the caller.
##
## The base is all no-ops; GameSession starts with a LocalMatchCommands and a
## client board installs a RemoteMatchCommands in _ready.
##
## Every `resolve_*` answer but the coin flip's names the seat answering
## first (the ANSWER intent's seat): the engine takes an answer only from
## the seat it asked (SignalPlayerInput;
## hunterdurbin/godzilla-sim-issue-tracker#336). A client sends no seat: the
## host answers for the sender's.
##
## `scripts/tools/check_board_intents.py` fails on an engine or RPC send made
## anywhere on the board side but here.


## Take a game action (play a card, gain rage, invade, pass).
func submit_action(_action: CardEnums.ActionType, _params: Dictionary = {}) -> void:
	pass


## Answer a draw / next-turn advance confirmation.
func resolve_confirmation(_seat: int) -> void:
	pass


## Answer the coin-flip winner's go-first / go-second choice with the seat
## that goes first.
func resolve_first_player(_chosen_id: int) -> void:
	pass


func resolve_choice(_seat: int, _index: int) -> void:
	pass


## `{}` = skip.
func resolve_deck_search(_seat: int, _selected: Dictionary) -> void:
	pass


func resolve_deck_arrange(_seat: int, _keep: Array[Dictionary], _discard: Array[Dictionary]) -> void:
	pass


## `[]` = skip.
func resolve_card_select(_seat: int, _selected: Array[Dictionary]) -> void:
	pass


## Dismiss a public reveal. Only the engine's side waits on it: a client has
## nothing to send.
func resolve_cards_revealed(_seat: int) -> void:
	pass


func resolve_monster_rankup(_seat: int, _index: int) -> void:
	pass


func resolve_hand_discard(_seat: int, _hand_indices: Array[int]) -> void:
	pass


## -1 = skip.
func resolve_hand_card_selection(_seat: int, _hand_index: int) -> void:
	pass


## -1 = skip.
func resolve_zone_target(_seat: int, _zone_index: int) -> void:
	pass


## `[]` = decline (up-to mode).
func resolve_zones_target(_seat: int, _zone_indices: Array[int]) -> void:
	pass


func resolve_strategy_target(_seat: int, _strategy_index: int) -> void:
	pass


## The opponent chosen (a player id) for PlayerInput.choose_opponent — All
## Together, host / solo only until a client can sit at that table
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 5): no RPC carries it.
func resolve_opponent_choice(_seat: int, _chosen_player_id: int) -> void:
	pass
