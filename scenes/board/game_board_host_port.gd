class_name GameBoardHostPort
extends HostBoard

## GameBoard's HostBoard adapter (hunterdurbin/godzilla-sim-issue-tracker#44):
## forwards what the listen-server host receives from its client. The match
## flow's calls (first-player choice, concede, claim-win, the three rematch
## calls, the resync re-prompt) go to MatchHost (ADR 0014); chat and player
## names to the board's modules. Installed on
## MultiplayerSync.host_board in GameBoard._ready; GameBoardClientPort is its
## client-side twin, GameBoardLocalSeats what MatchHost hands this screen's
## seats.

var _board: GameBoard


func _init(board: GameBoard) -> void:
	_board = board


func first_player_chosen(sender_player_id: int, chosen_id: int) -> void:
	_board._session.match_host.first_player_chosen(sender_player_id, chosen_id)


func concede(sender_player_id: int) -> void:
	_board._session.match_host.concede(sender_player_id)


func can_claim_win(sender_player_id: int) -> bool:
	return _board._session.match_host.can_claim_win(sender_player_id)


## The rematch negotiation is MatchHost's (it takes a request only once the
## match is over); the board hears back through rematch_asked,
## rematch_deck_changed and rematch_agreed. A decline also updates the end
## panel (EndGameController.rpc_rematch_declined).
func rematch_requested(sender_player_id: int) -> void:
	_board._session.match_host.rematch_requested(sender_player_id)


func rematch_with_deck(sender_player_id: int, payload: Dictionary) -> void:
	_board._session.match_host.rematch_with_deck(sender_player_id, payload)


func rematch_declined(sender_player_id: int) -> void:
	_board._end_game.rpc_rematch_declined()
	_board._session.match_host.rematch_declined(sender_player_id)


func receive_chat(sender_player_id: int, text: String) -> void:
	_board._log_chat.receive_chat(sender_player_id, text)


func player_names_changed() -> void:
	_board._on_player_names_updated()


func resume_action_prompt(valid_actions: Array) -> void:
	_board._session.match_host.resume_action_prompt(valid_actions)
