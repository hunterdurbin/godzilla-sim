class_name ClientBoard
extends RefCounted

## The board a multiplayer CLIENT shows the host's prompts on
## (hunterdurbin/godzilla-sim-issue-tracker#35 row 30). MultiplayerSync receives each prompt RPC, decodes its wire arguments (JSON
## strings, floats for ints) and calls one of these methods with typed values.
## Every method is a no-op here: the dedicated server's HeadlessBoard uses
## this base as-is (it never shows a prompt). GameBoard and the harness stub
## each hold an adapter subclass that forwards to their own UI / driver.
##
## One `show_<kind>` per SignalPlayerInput `<kind>_requested` prompt signal —
## scripts/tools/check_player_input_contract.py fails on a missing one.
## Answers go back through MultiplayerSync's `_rpc_*_resolved` RPCs, not
## through this port.
##
## Card lists arrive as display copies (StateCodec.ids_to_cards).


# --- PlayerInput prompts ---

func show_choice(_options: Array[String], _prompt: String, _card_ids: Array[String], _source_refs: Array[Dictionary]) -> void:
	pass


func show_deck_search(_matching: Array[Dictionary], _all_cards: Array[Dictionary], _prompt: String, _allow_skip: bool) -> void:
	pass


func show_card_select(_matching: Array[Dictionary], _all_cards: Array[Dictionary], _prompt: String, _min_count: int, _max_count: int) -> void:
	pass


func show_hand_discard(_count: int, _source_id: String) -> void:
	pass


func show_hand_card_selection(_valid_indices: Array[int], _prompt: String, _allow_skip: bool, _source_id: String) -> void:
	pass


func show_zone_target(_target_player_id: int, _valid_zones: Array[int], _prompt: String, _allow_skip: bool, _card_id: String, _source_id: String) -> void:
	pass


## `constraints` is a ZoneSelectConstraints dictionary ({} = none).
func show_zones_target(_target_player_id: int, _valid_zones: Array[int], _count: int, _up_to: bool, _prompt: String, _source_id: String, _constraints: Dictionary) -> void:
	pass


func show_strategy_target(_target_player_id: int, _valid_indices: Array[int], _prompt: String, _source_id: String) -> void:
	pass


## Reorder / discard `cards` (first = top of deck).
func show_deck_arrange(_cards: Array[Dictionary], _prompt: String) -> void:
	pass


## Display-only: the host already resolved the reveal; dismissing it answers
## nothing.
func show_cards_revealed(_cards: Array[Dictionary], _title: String) -> void:
	pass


func show_monster_rankup(_monsters: Array[Dictionary], _valid_indices: Array[int], _prompt: String) -> void:
	pass


## `setting` is the auto-skip settings key; the board may answer at once.
func show_confirmation(_prompt: String, _setting: String) -> void:
	pass


# --- Effect-resolution display ---

func set_zone_highlight(_player_id: int, _zone_index: int, _on: bool) -> void:
	pass


func set_card_highlight(_player_id: int, _card_id: String, _on: bool) -> void:
	pass


## Pending standby abilities, top first. Each row carries `player_id` and a
## `location` {player_id, index, ...} with ints restored.
func show_effect_stack(_rows: Array[Dictionary]) -> void:
	pass
