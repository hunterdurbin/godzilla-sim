class_name LocalMatchCommands
extends MatchCommands

## Host / solo adapter: hands each command to the session's TurnManager or
## PlayerInput, read at call time (a rematch replaces both). An answer that
## arrives while no PlayerInput is live (between matches) is dropped.

var _session: GameSession
## Receives the local coin-flip choice: it runs before the engine starts, so
## it is the board's FirstPlayerUI, not an engine call. Unset = dropped.
var _first_player_sink: Callable


func _init(session: GameSession, first_player_sink: Callable = Callable()) -> void:
	_session = session
	_first_player_sink = first_player_sink


func submit_action(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
	_session.turn_manager.submit_action(action, params)


func resolve_confirmation() -> void:
	if _session.player_input:
		_session.player_input.resolve_confirmation()


func resolve_first_player(chosen_id: int) -> void:
	if _first_player_sink.is_valid():
		_first_player_sink.call(chosen_id)


func resolve_choice(index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_choice(index)


func resolve_deck_search(selected: Dictionary) -> void:
	if _session.player_input:
		_session.player_input.resolve_deck_search(selected)


func resolve_deck_arrange(keep: Array[Dictionary], discard: Array[Dictionary]) -> void:
	if _session.player_input:
		_session.player_input.resolve_deck_arrange(keep, discard)


func resolve_card_select(selected: Array[Dictionary]) -> void:
	if _session.player_input:
		_session.player_input.resolve_card_select(selected)


func resolve_cards_revealed() -> void:
	if _session.player_input:
		_session.player_input.resolve_cards_revealed()


func resolve_monster_rankup(index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_monster_rankup(index)


func resolve_hand_discard(player_id: int, hand_indices: Array[int]) -> void:
	if _session.player_input:
		_session.player_input.resolve_hand_discard(player_id, hand_indices)


func resolve_hand_card_selection(hand_index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_hand_card_selection(hand_index)


func resolve_zone_target(zone_index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_zone_target(zone_index)


func resolve_zones_target(zone_indices: Array[int]) -> void:
	if _session.player_input:
		_session.player_input.resolve_zones_target(zone_indices)


func resolve_strategy_target(strategy_index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_strategy_target(strategy_index)


func resolve_opponent_choice(chosen_player_id: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_opponent_choice(chosen_player_id)
