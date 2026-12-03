class_name GameBoardHostPort
extends HostBoard

## GameBoard's HostBoard adapter (hunterdurbin/godzilla-sim-issue-tracker#44):
## forwards what the listen-server host receives from its client to the
## board's modules. Installed on MultiplayerSync.host_board in GameBoard._ready;
## GameBoardClientPort is its client-side twin.

var _board: GameBoard


func _init(board: GameBoard) -> void:
	_board = board


func first_player_chosen(sender_player_id: int, chosen_id: int) -> void:
	_board._first_player.rpc_choice_resolved(sender_player_id, chosen_id)


func concede(sender_player_id: int) -> void:
	_board._end_game.rpc_concede(sender_player_id)


func rematch_requested(_sender_player_id: int) -> void:
	if _match_ended():
		_board._end_game.rpc_rematch_requested()


func rematch_with_deck(sender_player_id: int, payload: Dictionary) -> void:
	if _match_ended():
		_board._end_game.rpc_rematch_with_deck(sender_player_id, payload)


func rematch_declined(_sender_player_id: int) -> void:
	if _match_ended():
		_board._end_game.rpc_rematch_declined()


func receive_chat(sender_player_id: int, text: String) -> void:
	_board._log_chat.receive_chat(sender_player_id, text)


func player_names_changed() -> void:
	_board._on_player_names_updated()


func resume_action_prompt(valid_actions: Array) -> void:
	_board._on_awaiting_action(valid_actions)


## Rematch negotiation only happens once the match has ended. The end-game
## panel is the right signal: it is where the host itself presses Rematch,
## and a disconnect win shows it without setting turn_manager.is_game_over.
func _match_ended() -> bool:
	if _board.end_game_panel.visible:
		return true
	push_warning("[Rematch] Ignored a rematch RPC: the match has not ended")
	return false
