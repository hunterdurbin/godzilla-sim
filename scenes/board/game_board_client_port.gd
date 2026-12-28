class_name GameBoardClientPort
extends ClientBoard

## GameBoard's ClientBoard adapter: opens each decoded host prompt for the
## viewer's seat — an engine prompt's ask through
## `EffectUIRouter.open_board_ask`, a gallery overlay through the router's
## `show_*` (hunterdurbin/godzilla-sim-issue-tracker#278) —, and forwards the
## client lifecycle events to the board's modules. Installed on
## MultiplayerSync.client_board in GameBoard._ready; GameBoardHostPort is its
## host-side twin.

var _board: GameBoard


func _init(board: GameBoard) -> void:
	_board = board


## An engine prompt RPC'd to this peer is its viewer's: the router opens the
## ask (`args`: the prompt's arguments after the seat).
func _open_ask(key: String, args: Array) -> void:
	_board.effect_router.open_board_ask(key, _board.session.table.viewer(), args)


func show_choice(options: Array[String], prompt: String, card_ids: Array[String], source_refs: Array[Dictionary],
		named_ids: Array[String]) -> void:
	_open_ask("choice", [options, prompt, card_ids, source_refs, named_ids])


func show_deck_search(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool, decline: PlayerInput.SearchDecline) -> void:
	_board.effect_router.show_deck_search(matching, all_cards, prompt, allow_skip, decline)


func show_card_select(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int) -> void:
	_board.effect_router.show_card_select(matching, all_cards, prompt, min_count, max_count)


func show_hand_discard(count: int, source_id: String) -> void:
	_open_ask("hand_discard", [count, source_id])


func show_hand_card_selection(valid_indices: Array[int], prompt: String, allow_skip: bool, source_id: String) -> void:
	_open_ask("hand_card_selection", [valid_indices, prompt, allow_skip, source_id])


func show_zone_target(target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, card_id: String, source_id: String) -> void:
	_open_ask("zone_target", [target_player_id, valid_zones, prompt, allow_skip, card_id, source_id])


func show_zones_target(target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, source_id: String, constraints: Dictionary) -> void:
	_open_ask("zones_target", [target_player_id, valid_zones, count, up_to, prompt, source_id, constraints])


func show_strategy_target(target_player_id: int, valid_indices: Array[int], prompt: String, source_id: String) -> void:
	_open_ask("strategy_target", [target_player_id, valid_indices, prompt, source_id])


func show_opponent_choice(_candidates: Array[int], _prompt: String, _kind: PlayerInput.OpponentChoice) -> void:
	# An All Together table is local-only until phase 3 (ClientBoard), so no
	# client receives this yet; the board prompt is
	# hunterdurbin/godzilla-sim-issue-tracker#232.
	pass


func show_deck_arrange(cards: Array[Dictionary], prompt: String) -> void:
	_board.effect_router.show_deck_arrange(cards, prompt)


## Display-only: the host already resolved the effect; dismissing only hides
## the local overlay. Through the router so the ability banner shows above it.
func show_cards_revealed(cards: Array[Dictionary], title: String) -> void:
	_board.effect_router.show_cards_revealed(cards, title)


func show_monster_rankup(monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> void:
	_board.effect_router.show_monster_rankup(monsters, valid_indices, prompt)


func show_confirmation(prompt: String, setting: String) -> void:
	_board.auto_steps.request(_board.session.table.viewer(), prompt, setting)


func keeps_prompt(kind: StringName) -> bool:
	return _board.effect_router.shows_prompt(kind)


func set_zone_highlight(player_id: int, zone_index: int, on: bool) -> void:
	_board.highlights.apply_zone_highlight(player_id, zone_index, on)


func set_card_highlight(player_id: int, card_id: String, on: bool) -> void:
	_board.highlights.apply_card_highlight(player_id, card_id, on)


func show_effect_stack(rows: Array[Dictionary]) -> void:
	_board.effect_stack.show_stack(rows)


# --- Turn flow and applied state ---

func receive_action_context(actions: Array[int], playable: Dictionary) -> void:
	_board.offer_remote_actions(actions, playable)


func apply_state(current_player_id: int, phase: CardEnums.GamePhase, sub_phase: int) -> void:
	_board.turn_tracker.queue_phase(current_player_id, phase, sub_phase)
	_board.sync_seat_boards()
	_board.layout.update_hand_visibility()


func apply_monster_gradients() -> void:
	_board.apply_client_monster_gradients()


func set_player_names(names: Array[String]) -> void:
	_board.apply_remote_player_names(names)


# --- Card flights ---

func play_flights(flights: Array[Dictionary]) -> void:
	_board.flight_queue.enqueue_all(flights)


# --- Log and chat ---

func append_log_entry(entry: Variant) -> void:
	_board.log_chat.append_remote_entry(entry)


func receive_log(text: String) -> void:
	_board.log_chat.receive_log(text)


## A client's only peer is the host, its one opponent at Head-to-head (the
## RPC carries no trusted sender seat; online All Together,
## hunterdurbin/godzilla-sim-issue-tracker#236, must send one).
func receive_chat(text: String) -> void:
	_board.log_chat.receive_chat(_board.session.table.head_to_head_opponent_seat(), text)


# --- First-player choice ---

func first_player_waiting() -> void:
	_board.first_player.rpc_waiting()


func first_player_choice_requested() -> void:
	_board.first_player.rpc_choice_requested()


func first_player_cleanup() -> void:
	_board.first_player.rpc_cleanup()


# --- Rematch and game end ---
# The rematch handlers take a request only once the match has ended
# (EndGameController._rematch_open; on the host, MatchHost's own check).

func rematch_requested() -> void:
	_board.end_game.rpc_rematch_requested()


func rematch_with_deck() -> void:
	_board.end_game.rpc_rematch_with_deck()


func rematch_declined() -> void:
	_board.end_game.show_rematch_declined()


func rematch_executed() -> void:
	_board.end_game.rpc_execute_rematch()


func game_ended(winner_id: int, reason_key: String) -> void:
	_board.end_game.rpc_receive_game_ended(winner_id, reason_key)


func replay_received(compressed: PackedByteArray) -> void:
	_board.end_game.rpc_receive_replay(compressed)


func replays_sent() -> void:
	_board.end_game.rpc_replays_sent()


func play_cancelled(player_id: int) -> void:
	_board.return_cancelled_play_to_hand(player_id)
