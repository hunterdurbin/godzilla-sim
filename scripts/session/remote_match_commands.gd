class_name RemoteMatchCommands
extends MatchCommands

## Client adapter: sends each command to the host as the RPC its
## MultiplayerSync already decodes (`_rpc_submit_action`, `_rpc_*_resolved`),
## wire format unchanged. The host validates and answers; nothing is applied
## here.

var _sync: MultiplayerSync


func _init(sync: MultiplayerSync) -> void:
	_sync = sync


func submit_action(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
	var params_json := JSON.stringify(params) if not params.is_empty() else ""
	RpcLogger.log_send("submit_action", 4 + params_json.length())
	_sync.send_to_host(_sync._rpc_submit_action, [int(action), params_json])


func resolve_confirmation() -> void:
	RpcLogger.log_send("confirmation_resolved", 0)
	_sync.send_to_host(_sync._rpc_confirmation_resolved)


func resolve_first_player(chosen_id: int) -> void:
	RpcLogger.log_send("first_player_choice_resolved", 4)
	_sync.send_to_host(_sync._rpc_first_player_choice_resolved, [chosen_id])


func resolve_choice(index: int) -> void:
	RpcLogger.log_send("choice_resolved", 4)
	_sync.send_to_host(_sync._rpc_choice_resolved, [index])


func resolve_deck_search(selected: Dictionary) -> void:
	var json := JSON.stringify(selected)
	RpcLogger.log_send("deck_search_resolved", json.length())
	_sync.send_to_host(_sync._rpc_deck_search_resolved, [json])


func resolve_deck_arrange(keep: Array[Dictionary], discard: Array[Dictionary]) -> void:
	var keep_json := JSON.stringify(keep)
	var discard_json := JSON.stringify(discard)
	RpcLogger.log_send("deck_arrange_resolved", keep_json.length() + discard_json.length())
	_sync.send_to_host(_sync._rpc_deck_arrange_resolved, [keep_json, discard_json])


## Sent as instance ids; the host maps them back to its own cards.
func resolve_card_select(selected: Array[Dictionary]) -> void:
	var json := JSON.stringify(StateCodec.cards_to_ids(selected))
	RpcLogger.log_send("card_select_resolved", json.length())
	_sync.send_to_host(_sync._rpc_card_select_resolved, [json])


## Only the host's engine waits on a dismissed reveal: nothing to send.
func resolve_cards_revealed() -> void:
	pass


func resolve_monster_rankup(index: int) -> void:
	RpcLogger.log_send("monster_rankup_resolved", 4)
	_sync.send_to_host(_sync._rpc_monster_rankup_resolved, [index])


## The host knows whose hand it asked about: the seat isn't sent.
func resolve_hand_discard(_player_id: int, hand_indices: Array[int]) -> void:
	var indices_json := JSON.stringify(hand_indices)
	RpcLogger.log_send("hand_discard_resolved", indices_json.length())
	_sync.send_to_host(_sync._rpc_hand_discard_resolved, [indices_json])


func resolve_hand_card_selection(hand_index: int) -> void:
	RpcLogger.log_send("hand_card_selection_resolved", 4)
	_sync.send_to_host(_sync._rpc_hand_card_selection_resolved, [hand_index])


func resolve_zone_target(zone_index: int) -> void:
	RpcLogger.log_send("zone_target_resolved", 4)
	_sync.send_to_host(_sync._rpc_zone_target_resolved, [zone_index])


func resolve_zones_target(zone_indices: Array[int]) -> void:
	var zones_json := JSON.stringify(zone_indices)
	RpcLogger.log_send("zones_target_resolved", 4 + zones_json.length())
	_sync.send_to_host(_sync._rpc_zones_target_resolved, [zones_json])


func resolve_strategy_target(strategy_index: int) -> void:
	RpcLogger.log_send("strategy_target_resolved", 4)
	_sync.send_to_host(_sync._rpc_strategy_target_resolved, [strategy_index])
