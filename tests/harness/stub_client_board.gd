extends Node

## Minimal client-side `_board` surface for headless protocol tests against
## the dedicated server. Pairs with the REAL GameSession + MultiplayerSync
## chain (node must be named "GameBoard" so the server's branch-relative RPC
## paths resolve). UI hooks are no-ops; prompts surface as signals (with the
## ClientBoard port's typed arguments) so a test driver can answer them.

signal action_context_received(actions: Array, playable: Dictionary)
signal prompt_received(kind: String, args: Array)
signal state_applied
signal match_ended(winner_id: int, reason_key: String)
signal rematch_executed

var is_multiplayer_game: bool = true
var is_bot_game: bool = false
var local_player_id: int = -1
# Polymorphic `_board` fields written by MultiplayerSync, not read locally.
@warning_ignore_start("unused_private_class_variable")
var _first_player_id: int = 0
var _current_sub_phase: int = 0
var _client_playable: Dictionary = {}
var _player_elapsed_ms: Array[int] = [0, 0]
var _game_start_time_ms: int = 0
var _turn_start_time_ms: int = 0
@warning_ignore_restore("unused_private_class_variable")


## The stub's ClientBoard adapter: every decoded prompt becomes
## prompt_received(kind, typed args).
class Port extends ClientBoard:
	var _board: Node

	func _init(board: Node) -> void:
		_board = board

	func _emit(kind: String, args: Array) -> void:
		_board.prompt_received.emit(kind, args)

	func show_choice(options: Array[String], prompt: String, card_ids: Array[String], _source_refs: Array[Dictionary]) -> void:
		_emit("choice", [options, prompt, card_ids])

	func show_deck_search(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool) -> void:
		_emit("deck_search", [matching, all_cards, prompt, allow_skip])

	func show_card_select(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int) -> void:
		_emit("card_select", [matching, all_cards, prompt, min_count, max_count])

	func show_hand_discard(count: int, _source_id: String) -> void:
		_emit("hand_discard", [count])

	func show_hand_card_selection(valid_indices: Array[int], prompt: String, allow_skip: bool, _source_id: String) -> void:
		_emit("hand_card_selection", [valid_indices, prompt, allow_skip])

	func show_zone_target(target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, _card_id: String, _source_id: String) -> void:
		_emit("zone_target", [target_player_id, valid_zones, prompt, allow_skip])

	func show_zones_target(target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, _source_id: String, constraints: Dictionary) -> void:
		_emit("zones_target", [target_player_id, valid_zones, count, up_to, prompt, constraints])

	func show_strategy_target(target_player_id: int, valid_indices: Array[int], prompt: String, _source_id: String) -> void:
		_emit("strategy_target", [target_player_id, valid_indices, prompt])

	func show_deck_arrange(cards: Array[Dictionary], prompt: String) -> void:
		_emit("deck_arrange", [cards, prompt])

	func show_cards_revealed(cards: Array[Dictionary], title: String) -> void:
		_emit("cards_revealed_shown", [cards, title])

	func show_monster_rankup(monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> void:
		_emit("monster_rankup", [monsters, valid_indices, prompt])

	func show_confirmation(prompt: String, setting: String) -> void:
		_emit("confirmation", [prompt, setting])


func _ready() -> void:
	var sync: MultiplayerSync = get_node("GameSession/MultiplayerSync")
	sync.client_board = Port.new(self)


# --- Client receive-path hooks (no UI) ---

func _append_log_entry(_entry) -> void: pass
func _apply_remote_player_names(_names) -> void: pass
func _update_turn_tracker(_pid: int, _phase, _sub: int) -> void: pass
func _sync_boards() -> void: state_applied.emit()
func _update_hand_visibility(_pid: int) -> void: pass
func _apply_client_monster_gradients() -> void: pass


# --- RPC forward targets ---

func _rpc_receive_action_context(actions_json: String, playable_json: String) -> void:
	action_context_received.emit(JSON.parse_string(actions_json), JSON.parse_string(playable_json))


func _rpc_first_player_waiting() -> void:
	prompt_received.emit("first_player_waiting", [])


func _rpc_first_player_choice_requested() -> void:
	prompt_received.emit("first_player_choice", [])


func _rpc_receive_game_ended(winner_id: int, reason_key: String) -> void:
	match_ended.emit(winner_id, reason_key)


func _rpc_first_player_choice_resolved(_id: int) -> void: pass
func _rpc_cleanup_first_player() -> void: pass
func _rpc_receive_log(_text: String) -> void: pass
func _rpc_receive_chat(_pid: int, _text: String) -> void: pass
func _rpc_receive_replay(_bytes: PackedByteArray) -> void: pass
func _rpc_concede() -> void: pass
func _rpc_rematch_requested() -> void: pass
func _rpc_rematch_with_deck(_p: String) -> void: pass
func _rpc_rematch_declined() -> void: pass


func _rpc_execute_rematch() -> void:
	rematch_executed.emit()
func _on_awaiting_action(_valid_actions: Array) -> void: pass
