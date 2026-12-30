class_name RemoteMatchCommands
extends MatchCommands

## Client adapter: sends each command to the host as the RPC its
## MultiplayerSync already decodes (`_rpc_submit_action`, `_rpc_*_resolved`),
## wire format unchanged. The host validates and answers; nothing is applied
## here. No answer sends its seat: the host takes the sender's.

var _sync: MultiplayerSync


func _init(sync: MultiplayerSync) -> void:
	_sync = sync


func submit_action(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
	var params_json := JSON.stringify(params) if not params.is_empty() else ""
	_answer(_sync._rpc_submit_action, [int(action), params_json])


func resolve_confirmation(_seat: int) -> void:
	_answer(_sync._rpc_confirmation_resolved)


func resolve_first_player(chosen_id: int) -> void:
	_sync.send_to_host(_sync._rpc_first_player_choice_resolved, [chosen_id])


func resolve_choice(_seat: int, index: int) -> void:
	_answer(_sync._rpc_choice_resolved, [index])


## The picked card goes by its id alone, like card_select's; a skip and "don't
## evolve" as they are.
func resolve_deck_search(_seat: int, selected: Dictionary) -> void:
	var json := JSON.stringify({"id": selected["id"]} if selected.has("id") else selected)
	_answer(_sync._rpc_deck_search_resolved, [json])


## Sent as instance ids, like card_select: the host arranges its own cards.
func resolve_deck_arrange(_seat: int, keep: Array[Dictionary], discard: Array[Dictionary]) -> void:
	var keep_json := JSON.stringify(StateCodec.cards_to_ids(keep))
	var discard_json := JSON.stringify(StateCodec.cards_to_ids(discard))
	_answer(_sync._rpc_deck_arrange_resolved, [keep_json, discard_json])


## Sent as instance ids; the host maps them back to its own cards.
func resolve_card_select(_seat: int, selected: Array[Dictionary]) -> void:
	var json := JSON.stringify(StateCodec.cards_to_ids(selected))
	_answer(_sync._rpc_card_select_resolved, [json])


## Only the host's engine waits on a dismissed reveal: nothing to send.
func resolve_cards_revealed(_seat: int) -> void:
	pass


func resolve_monster_rankup(_seat: int, index: int) -> void:
	_answer(_sync._rpc_monster_rankup_resolved, [index])


func resolve_hand_discard(_seat: int, hand_indices: Array[int]) -> void:
	var indices_json := JSON.stringify(hand_indices)
	_answer(_sync._rpc_hand_discard_resolved, [indices_json])


func resolve_hand_card_selection(_seat: int, hand_index: int) -> void:
	_answer(_sync._rpc_hand_card_selection_resolved, [hand_index])


func resolve_zone_target(_seat: int, zone_index: int) -> void:
	_answer(_sync._rpc_zone_target_resolved, [zone_index])


func resolve_zones_target(_seat: int, zone_indices: Array[int]) -> void:
	var zones_json := JSON.stringify(zone_indices)
	_answer(_sync._rpc_zones_target_resolved, [zones_json])


func resolve_strategy_target(_seat: int, strategy_index: int) -> void:
	_answer(_sync._rpc_strategy_target_resolved, [strategy_index])


## The answer to the host's open prompt (RemotePrompts), an action included.
func _answer(rpc_method: Callable, args: Array = []) -> void:
	_sync.prompts.answer_sent()
	_sync.send_to_host(rpc_method, args)
