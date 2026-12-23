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

	func resolve_choice(index: int) -> void:
		calls.append(["choice", index])

	func resolve_deck_search(selected_card: Dictionary) -> void:
		calls.append(["deck_search", selected_card])

	func resolve_card_select(selected: Array[Dictionary]) -> void:
		calls.append(["card_select", selected])

	func resolve_hand_discard(player_id: int, hand_indices: Array[int]) -> void:
		calls.append(["hand_discard", player_id, hand_indices])

	func resolve_hand_card_selection(hand_index: int) -> void:
		calls.append(["hand_card_selection", hand_index])

	func resolve_zone_target(zone_index: int) -> void:
		calls.append(["zone_target", zone_index])

	func resolve_zones_target(zone_indices: Array[int]) -> void:
		calls.append(["zones_target", zone_indices])

	func resolve_strategy_target(strategy_index: int) -> void:
		calls.append(["strategy_target", strategy_index])

	func resolve_deck_arrange(keep: Array[Dictionary], discard: Array[Dictionary]) -> void:
		calls.append(["deck_arrange", keep, discard])

	func resolve_cards_revealed() -> void:
		calls.append(["cards_revealed"])

	func resolve_monster_rankup(index: int) -> void:
		calls.append(["monster_rankup", index])

	func resolve_confirmation() -> void:
		calls.append(["confirmation"])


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

	commands.resolve_confirmation()
	commands.resolve_choice(1)
	commands.resolve_deck_search(card)
	commands.resolve_deck_arrange([card] as Array[Dictionary], [other] as Array[Dictionary])
	commands.resolve_card_select([card] as Array[Dictionary])
	commands.resolve_cards_revealed()
	commands.resolve_monster_rankup(2)
	commands.resolve_hand_discard(1, [0, 3] as Array[int])
	commands.resolve_hand_card_selection(-1)
	commands.resolve_zone_target(4)
	commands.resolve_zones_target([5, 6] as Array[int])
	commands.resolve_strategy_target(0)

	assert_array(_input.calls).contains_exactly([
		["confirmation"],
		["choice", 1],
		["deck_search", card],
		["deck_arrange", [card], [other]],
		["card_select", [card]],
		["cards_revealed"],
		["monster_rankup", 2],
		["hand_discard", 1, [0, 3]],
		["hand_card_selection", -1],
		["zone_target", 4],
		["zones_target", [5, 6]],
		["strategy_target", 0],
	])


## Between matches (a rematch tears the engine down) an answer has nowhere to
## go and is dropped, as the router's sends always were.
func test_local_drops_an_answer_without_a_player_input() -> void:
	_session.player_input = null
	var commands := LocalMatchCommands.new(_session)

	commands.resolve_choice(1)
	commands.resolve_cards_revealed()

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

	commands.resolve_confirmation()
	commands.resolve_first_player(1)
	commands.resolve_choice(1)
	commands.resolve_deck_search(card)
	commands.resolve_deck_arrange([card] as Array[Dictionary], [other] as Array[Dictionary])
	commands.resolve_card_select([card, other] as Array[Dictionary])
	commands.resolve_monster_rankup(2)
	commands.resolve_hand_discard(1, [0, 3] as Array[int])
	commands.resolve_hand_card_selection(-1)
	commands.resolve_zone_target(4)
	commands.resolve_zones_target([5, 6] as Array[int])
	commands.resolve_strategy_target(0)

	assert_array(sync.sent).contains_exactly([
		["_rpc_confirmation_resolved"],
		["_rpc_first_player_choice_resolved", 1],
		["_rpc_choice_resolved", 1],
		["_rpc_deck_search_resolved", '{"id":"C-1_0_0","name":"Card"}'],
		["_rpc_deck_arrange_resolved", '[{"id":"C-1_0_0","name":"Card"}]', '[{"id":"C-2_0_1"}]'],
		["_rpc_card_select_resolved", '["C-1_0_0","C-2_0_1"]'],
		["_rpc_monster_rankup_resolved", 2],
		["_rpc_hand_discard_resolved", "[0,3]"],
		["_rpc_hand_card_selection_resolved", -1],
		["_rpc_zone_target_resolved", 4],
		["_rpc_zones_target_resolved", "[5,6]"],
		["_rpc_strategy_target_resolved", 0],
	])


## Only the host's engine waits on a dismissed reveal; a client sends nothing.
func test_remote_sends_nothing_for_a_dismissed_reveal() -> void:
	var sync: RecordingSync = auto_free(RecordingSync.new())
	var commands := RemoteMatchCommands.new(sync)

	commands.resolve_cards_revealed()

	assert_array(sync.sent).is_empty()
