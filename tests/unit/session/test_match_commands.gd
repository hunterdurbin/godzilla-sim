extends GdUnitTestSuite

## MatchCommands is the one send port for the board's game actions and
## engine-choice answers (ADR 0009, hunterdurbin/godzilla-sim-issue-tracker#177).
## LocalMatchCommands hands them to the session's TurnManager / PlayerInput;
## RemoteMatchCommands sends today's RPCs to the host, wire format unchanged.


class RecordingTurnManager extends TurnManager:
	var calls: Array = []

	func submit_action(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
		calls.append(["submit_action", action, params])


class RecordingInput extends SignalPlayerInput:
	var calls: Array = []

	func resolve_choice(seat: int, index: int) -> void:
		calls.append(["choice", seat, index])

	func resolve_deck_search(seat: int, selected_card: Dictionary) -> void:
		calls.append(["deck_search", seat, selected_card])

	func resolve_card_select(seat: int, selected: Array[Dictionary]) -> void:
		calls.append(["card_select", seat, selected])

	func resolve_hand_discard(seat: int, hand_indices: Array[int]) -> void:
		calls.append(["hand_discard", seat, hand_indices])

	func resolve_hand_card_selection(seat: int, hand_index: int) -> void:
		calls.append(["hand_card_selection", seat, hand_index])

	func resolve_zone_target(seat: int, zone_index: int) -> void:
		calls.append(["zone_target", seat, zone_index])

	func resolve_zones_target(seat: int, zone_indices: Array[int]) -> void:
		calls.append(["zones_target", seat, zone_indices])

	func resolve_strategy_target(seat: int, strategy_index: int) -> void:
		calls.append(["strategy_target", seat, strategy_index])

	func resolve_deck_arrange(seat: int, keep: Array[Dictionary], discard: Array[Dictionary]) -> void:
		calls.append(["deck_arrange", seat, keep, discard])

	func resolve_cards_revealed(seat: int) -> void:
		calls.append(["cards_revealed", seat])

	func resolve_monster_rankup(seat: int, index: int) -> void:
		calls.append(["monster_rankup", seat, index])

	func resolve_confirmation(seat: int) -> void:
		calls.append(["confirmation", seat])


## Records what would go on the wire instead of sending it.
class RecordingSync extends MultiplayerSync:
	var sent: Array = []

	func send_to_host(rpc_method: Callable, args: Array = []) -> void:
		sent.append([String(rpc_method.get_method())] + args)


var _session: GameSession
var _input: RecordingInput
var _turn_manager: RecordingTurnManager


func before_test() -> void:
	_session = auto_free(GameSession.new())
	_turn_manager = RecordingTurnManager.new()
	_session._turn_manager = _turn_manager
	_input = RecordingInput.new()
	_session.player_input = _input


func after_test() -> void:
	_turn_manager.teardown()
	_session._turn_manager = null


# --- Local ---

func test_local_submits_the_action_to_the_turn_manager() -> void:
	var commands := LocalMatchCommands.new(_session)

	commands.submit_action(CardEnums.ActionType.GAIN_RAGE, {"hand_index": 2})

	assert_array(_turn_manager.calls).contains_exactly([
		["submit_action", CardEnums.ActionType.GAIN_RAGE, {"hand_index": 2}],
	])


func test_local_answers_each_engine_choice_through_player_input() -> void:
	var commands := LocalMatchCommands.new(_session)
	var card := {"id": "C-1_0_0"}
	var other := {"id": "C-2_0_1"}

	commands.resolve_confirmation(1)
	commands.resolve_choice(1, 1)
	commands.resolve_deck_search(1, card)
	commands.resolve_deck_arrange(1, [card] as Array[Dictionary], [other] as Array[Dictionary])
	commands.resolve_card_select(1, [card] as Array[Dictionary])
	commands.resolve_cards_revealed(1)
	commands.resolve_monster_rankup(1, 2)
	commands.resolve_hand_discard(1, [0, 3] as Array[int])
	commands.resolve_hand_card_selection(1, -1)
	commands.resolve_zone_target(1, 4)
	commands.resolve_zones_target(1, [5, 6] as Array[int])
	commands.resolve_strategy_target(1, 0)

	assert_array(_input.calls).contains_exactly([
		["confirmation", 1],
		["choice", 1, 1],
		["deck_search", 1, card],
		["deck_arrange", 1, [card], [other]],
		["card_select", 1, [card]],
		["cards_revealed", 1],
		["monster_rankup", 1, 2],
		["hand_discard", 1, [0, 3]],
		["hand_card_selection", 1, -1],
		["zone_target", 1, 4],
		["zones_target", 1, [5, 6]],
		["strategy_target", 1, 0],
	])


## Between matches (a rematch tears the engine down) an answer has nowhere to
## go and is dropped, as the router's sends always were.
func test_local_drops_an_answer_without_a_player_input() -> void:
	_session.player_input = null
	var commands := LocalMatchCommands.new(_session)

	commands.resolve_choice(0, 1)
	commands.resolve_cards_revealed(0)

	assert_array(_input.calls).is_empty()


## The coin flip runs before the engine starts: the local choice goes to the
## sink the board installed (its FirstPlayerUI), not to an engine call.
func test_local_hands_the_first_player_choice_to_its_sink() -> void:
	var chosen: Array[int] = []
	var commands := LocalMatchCommands.new(_session, func(id: int) -> void: chosen.append(id))

	commands.resolve_first_player(1)

	assert_array(chosen).contains_exactly([1])


# --- Remote (wire format: what the host's MultiplayerSync decodes today) ---

func test_remote_sends_the_action_with_its_params_as_json() -> void:
	var sync: RecordingSync = auto_free(RecordingSync.new())
	var commands := RemoteMatchCommands.new(sync)

	commands.submit_action(CardEnums.ActionType.GAIN_RAGE, {"hand_index": 2})
	commands.submit_action(CardEnums.ActionType.PASS)

	assert_array(sync.sent).contains_exactly([
		["_rpc_submit_action", int(CardEnums.ActionType.GAIN_RAGE), '{"hand_index":2}'],
		["_rpc_submit_action", int(CardEnums.ActionType.PASS), ""],
	])


func test_remote_sends_each_engine_choice_answer_to_the_host() -> void:
	var sync: RecordingSync = auto_free(RecordingSync.new())
	var commands := RemoteMatchCommands.new(sync)
	var card := {"id": "C-1_0_0", "name": "Card"}
	var other := {"id": "C-2_0_1"}

	commands.resolve_confirmation(1)
	commands.resolve_first_player(1)
	commands.resolve_choice(1, 1)
	commands.resolve_deck_search(1, card)
	commands.resolve_deck_arrange(1, [card] as Array[Dictionary], [other] as Array[Dictionary])
	commands.resolve_card_select(1, [card, other] as Array[Dictionary])
	commands.resolve_monster_rankup(1, 2)
	commands.resolve_hand_discard(1, [0, 3] as Array[int])
	commands.resolve_hand_card_selection(1, -1)
	commands.resolve_zone_target(1, 4)
	commands.resolve_zones_target(1, [5, 6] as Array[int])
	commands.resolve_strategy_target(1, 0)

	assert_array(sync.sent).contains_exactly([
		["_rpc_confirmation_resolved"],
		["_rpc_first_player_choice_resolved", 1],
		["_rpc_choice_resolved", 1],
		["_rpc_deck_search_resolved", '{"id":"C-1_0_0"}'],
		["_rpc_deck_arrange_resolved", '["C-1_0_0"]', '["C-2_0_1"]'],
		["_rpc_card_select_resolved", '["C-1_0_0","C-2_0_1"]'],
		["_rpc_monster_rankup_resolved", 2],
		["_rpc_hand_discard_resolved", "[0,3]"],
		["_rpc_hand_card_selection_resolved", -1],
		["_rpc_zone_target_resolved", 4],
		["_rpc_zones_target_resolved", "[5,6]"],
		["_rpc_strategy_target_resolved", 0],
	])


## A skip and "don't evolve" name no card.
func test_remote_sends_a_deck_search_skip_and_decline_as_they_are() -> void:
	var sync: RecordingSync = auto_free(RecordingSync.new())
	var commands := RemoteMatchCommands.new(sync)

	commands.resolve_deck_search(1, {})
	commands.resolve_deck_search(1, PlayerInput.DECLINED_SEARCH)

	assert_array(sync.sent).contains_exactly([
		["_rpc_deck_search_resolved", "{}"],
		["_rpc_deck_search_resolved", '{"declined":true}'],
	])


## Only the host's engine waits on a dismissed reveal; a client sends nothing.
func test_remote_sends_nothing_for_a_dismissed_reveal() -> void:
	var sync: RecordingSync = auto_free(RecordingSync.new())
	var commands := RemoteMatchCommands.new(sync)

	commands.resolve_cards_revealed(1)

	assert_array(sync.sent).is_empty()
