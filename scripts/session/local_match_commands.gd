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


func resolve_confirmation(seat: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_confirmation(seat)


func resolve_first_player(chosen_id: int) -> void:
	if _first_player_sink.is_valid():
		_first_player_sink.call(chosen_id)


func resolve_choice(seat: int, index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_choice(seat, index)


func resolve_deck_search(seat: int, selected: Dictionary) -> void:
	if _session.player_input:
		_session.player_input.resolve_deck_search(seat, selected)


func resolve_deck_arrange(seat: int, keep: Array[Dictionary], discard: Array[Dictionary]) -> void:
	if _session.player_input:
		_session.player_input.resolve_deck_arrange(seat, keep, discard)


func resolve_card_select(seat: int, selected: Array[Dictionary]) -> void:
	if _session.player_input:
		_session.player_input.resolve_card_select(seat, selected)


func resolve_cards_revealed(seat: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_cards_revealed(seat)


func resolve_monster_rankup(seat: int, index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_monster_rankup(seat, index)


func resolve_hand_discard(seat: int, hand_indices: Array[int]) -> void:
	if _session.player_input:
		_session.player_input.resolve_hand_discard(seat, hand_indices)


func resolve_hand_card_selection(seat: int, hand_index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_hand_card_selection(seat, hand_index)


func resolve_zone_target(seat: int, zone_index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_zone_target(seat, zone_index)


func resolve_zones_target(seat: int, zone_indices: Array[int]) -> void:
	if _session.player_input:
		_session.player_input.resolve_zones_target(seat, zone_indices)


func resolve_strategy_target(seat: int, strategy_index: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_strategy_target(seat, strategy_index)


func resolve_opponent_choice(seat: int, chosen_player_id: int) -> void:
	if _session.player_input:
		_session.player_input.resolve_opponent_choice(seat, chosen_player_id)
