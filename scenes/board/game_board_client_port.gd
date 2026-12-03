class_name GameBoardClientPort
extends ClientBoard

## GameBoard's ClientBoard adapter: forwards each decoded host prompt to the
## board's `_show_remote_*` handler (overlays, selection modes, sounds).
## Installed on MultiplayerSync.client_board in GameBoard._ready.

var _board: GameBoard


func _init(board: GameBoard) -> void:
	_board = board


func show_choice(options: Array[String], prompt: String, card_ids: Array[String], source_refs: Array[Dictionary]) -> void:
	_board._show_remote_choice(options, prompt, card_ids, source_refs)


func show_deck_search(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool) -> void:
	_board._show_remote_deck_search(matching, all_cards, prompt, allow_skip)


func show_card_select(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, min_count: int, max_count: int) -> void:
	_board._show_remote_card_select(matching, all_cards, prompt, min_count, max_count)


func show_hand_discard(count: int, source_id: String) -> void:
	_board._show_remote_hand_discard(count, source_id)


func show_hand_card_selection(valid_indices: Array[int], prompt: String, allow_skip: bool, source_id: String) -> void:
	_board._show_remote_hand_card_selection(valid_indices, prompt, allow_skip, source_id)


func show_zone_target(target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, card_id: String, source_id: String) -> void:
	_board._show_remote_zone_target(target_player_id, valid_zones, prompt, allow_skip, card_id, source_id)


func show_zones_target(target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, source_id: String, constraints: Dictionary) -> void:
	_board._show_remote_zones_target(target_player_id, valid_zones, count, up_to, prompt, source_id, constraints)


func show_strategy_target(target_player_id: int, valid_indices: Array[int], prompt: String, source_id: String) -> void:
	_board._show_remote_strategy_target(target_player_id, valid_indices, prompt, source_id)


func show_deck_arrange(cards: Array[Dictionary], prompt: String) -> void:
	_board._show_remote_deck_arrange(cards, prompt)


func show_cards_revealed(cards: Array[Dictionary], title: String) -> void:
	_board._show_remote_cards_revealed(cards, title)


func show_monster_rankup(monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> void:
	_board._show_remote_monster_rankup(monsters, valid_indices, prompt)


func show_confirmation(prompt: String, setting: String) -> void:
	_board._show_remote_confirmation(prompt, setting)


func set_zone_highlight(player_id: int, zone_index: int, on: bool) -> void:
	_board._apply_zone_highlight(player_id, zone_index, on)


func set_card_highlight(player_id: int, card_id: String, on: bool) -> void:
	_board._apply_card_highlight(player_id, card_id, on)


func show_effect_stack(rows: Array[Dictionary]) -> void:
	_board._show_remote_effect_stack(rows)
