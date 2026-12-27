extends GdUnitTestSuite

## A client's action answers the action prompt the host opened for its seat
## (hunterdurbin/godzilla-sim-issue-tracker#382): the host takes it only while
## that prompt is open and the engine awaits it. Refused, it leaves whatever
## prompt is open as it was; accepted, it closes the action prompt before the
## engine opens the next one. Played on a real match flow (MatchHost,
## TurnManager), both seats remote.

const Cards := preload("res://tests/fixtures/cards.gd")
const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const States := preload("res://tests/fixtures/states.gd")
const REMOTE := TableView.SeatKind.REMOTE
const AWAITING := TurnManager.FlowState.AWAITING_ACTION
const PASS := CardEnums.ActionType.PASS
const GAIN_RAGE := CardEnums.ActionType.GAIN_RAGE
const PLAY_BATTLE := CardEnums.ActionType.PLAY_BATTLE

const NOT_OPEN := "[Sync] Rejected action_context answer: no matching pending prompt"


## Sends nothing; the peer a direct call comes from is `sender`.
class SilentSync extends MultiplayerSync:
	var sender: int = 10
	var resent: Array[StringName] = []

	func _remote_sender_id() -> int:
		return sender

	func send_to_seat(_seat: int, _rpc_method: Callable, _args: Array = []) -> void:
		pass

	func send_to_peers(_rpc_method: Callable, _args: Array = []) -> void:
		pass

	func send_to_peer(_peer_id: int, rpc_method: Callable, _args: Array = []) -> void:
		resent.append(rpc_method.get_method())

	func broadcast_state() -> void:
		pass

	func flush_broadcast() -> void:
		pass


## The host's port, as the boards': a resync offers the actions through MatchHost.
class HostPort extends HostBoard:
	var host: MatchHost

	func resume_action_prompt(valid_actions: Array) -> void:
		host.resume_action_prompt(valid_actions)


var _tree: SessionTree
var _sync: SilentSync
var _tm: TurnManager
var _input: SignalPlayerInput


## Seat 0 (peer 10) and seat 1 (peer 11), seat 0's turn, in its main phase
## with the action prompt open.
func before_test() -> void:
	_sync = SilentSync.new()
	_tree = SessionTree.new(self, false, null, _sync)
	_sync.net = NetContext.for_room({10: 0, 11: 1})
	var fills: Array[TableView.Fill] = [TableView.Fill.new(REMOTE), TableView.Fill.new(REMOTE)]
	_tree.session.table.bind(fills, -1)
	var host := _tree.session.host_match(LocalSeats.new(), func(_seat: int) -> bool: return false)
	var port := HostPort.new()
	port.host = host
	_sync.host_board = port
	var deck: Array = []
	for i in range(20):
		deck.append(Cards.battle(1, 5000, "DECK-%d" % i))
	var state := States.make_state({
		"turn_number": 0,
		"p0": {"main_deck": deck.duplicate(true), "hand": [Cards.monster(1, 5000, [], "RAGE-0"), Cards.monster(1, 5000, [], "RAGE-1")]},
		"p1": {"main_deck": deck.duplicate(true)},
	})
	_input = SignalPlayerInput.new()
	_tm = States.make_turn_manager(state, _input)
	_tree.session._turn_manager = _tm
	_tree.session.player_input = _input
	host._bind(_tm)
	_tm.start_game(0)
	_confirm_until_action()


func after_test() -> void:
	_tree.session.discard_match()
	_tree.board.free()


## Answer the turn seat's confirmations until its action prompt opens.
func _confirm_until_action() -> void:
	var steps := 0
	while _kind() == "confirmation" and steps < 20:
		steps += 1
		_sync.sender = 10 + _sync.prompts.seat()
		_sync._rpc_confirmation_resolved()
	assert_str(_kind()).is_equal("action_context")
	assert_int(_tm.flow_state).is_equal(AWAITING)


func _kind() -> String:
	return String(_sync.prompts.kind())


func _submit(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
	_sync._rpc_submit_action(action, JSON.stringify(params) if not params.is_empty() else "")


func _submit_refused(action: CardEnums.ActionType, warning: String, params: Dictionary = {}) -> void:
	assert_error(func() -> void: _submit(action, params)).is_push_warning(warning)


# --- Accepted ---

## The engine opens the next action prompt before submit_action returns: it
## stays open, and takes the next action.
func test_an_accepted_action_leaves_the_next_action_prompt_open() -> void:
	var hand: int = _tm.game_state.players[0].hand.size()

	_submit(GAIN_RAGE, {"hand_index": 0})

	assert_int(_tm.game_state.players[0].hand.size()).is_equal(hand - 1)
	assert_str(_kind()).is_equal("action_context")
	assert_int(_tm.flow_state).is_equal(AWAITING)

	_submit(PASS)
	assert_str(_kind()).is_equal("confirmation")


func test_an_accepted_pass_leaves_the_confirmation_it_opens() -> void:
	_submit(PASS)

	assert_str(_kind()).is_equal("confirmation")
	assert_int(_sync.prompts.seat()).is_equal(0)
	assert_array(_input.pending_kinds()).is_equal(["confirmation"])


func test_the_other_seats_first_action_is_accepted_on_its_turn() -> void:
	_submit(PASS)
	_confirm_until_action()
	assert_int(_sync.prompts.seat()).is_equal(1)

	_submit(PASS)

	assert_str(_kind()).is_equal("confirmation")


func test_an_action_after_a_resync_is_accepted() -> void:
	_sync.resync_client(10)
	assert_array(_sync.resent).contains([&"_rpc_receive_action_context"])

	_submit(PASS)

	assert_str(_kind()).is_equal("confirmation")


## Nothing was open for the returning seat: the resync offers its actions.
func test_an_action_the_resync_offered_anew_is_accepted() -> void:
	_sync.prompts.clear()
	_sync.resync_client(10)

	_submit(PASS)

	assert_str(_kind()).is_equal("confirmation")


# --- Refused: the open prompt stays ---

## A second action sent right after an accepted one finds the next prompt.
func test_a_second_action_leaves_the_prompt_the_first_one_opened() -> void:
	_submit(PASS)
	_submit_refused(PASS, NOT_OPEN)

	assert_str(_kind()).is_equal("confirmation")
	_sync._rpc_confirmation_resolved()
	_confirm_until_action()
	assert_int(_tm.game_state.current_player_id).is_equal(1)


func test_an_action_during_a_choice_leaves_the_choice_open_for_its_answer() -> void:
	_tm.flow_state = TurnManager.FlowState.PROCESSING_ACTION
	var options: Array[String] = ["A", "B"]
	_input.choice_requested.connect(func(seat: int, asked: Array[String], prompt: String) -> void:
		_sync.prompts.open(&"choice", seat, {&"options": asked, &"prompt": prompt,
				&"card_ids": [], &"source_refs": [], &"named_ids": []}))
	var answers: Array[int] = []
	var ask := func() -> void: answers.append(await _input.choose_option(0, options, "Pick"))
	ask.call()

	_submit_refused(PASS, NOT_OPEN)
	assert_str(_kind()).is_equal("choice")
	assert_array(answers).is_empty()

	_sync._rpc_choice_resolved(1)
	assert_array(answers).is_equal([1])
	assert_bool(_sync.prompts.is_open()).is_false()


func test_an_action_with_no_prompt_open_is_refused() -> void:
	_sync.prompts.clear()

	_submit_refused(PASS, NOT_OPEN)

	assert_bool(_sync.prompts.is_open()).is_false()
	assert_int(_tm.flow_state).is_equal(AWAITING)


func test_another_seats_action_is_refused() -> void:
	_sync.sender = 11

	_submit_refused(PASS, "[Sync] Rejected action_context answer: sender 11 doesn't own the prompt")

	assert_str(_kind()).is_equal("action_context")
	assert_int(_tm.flow_state).is_equal(AWAITING)


func test_an_invalid_action_keeps_the_action_prompt() -> void:
	_submit_refused(PLAY_BATTLE,
			"[Sync] Rejected invalid action %d from player 0 (params={\"hand_index\":99,\"zone_index\":42})" % PLAY_BATTLE,
			{"hand_index": 99, "zone_index": 42})
	assert_str(_kind()).is_equal("action_context")

	_submit(PASS)
	assert_str(_kind()).is_equal("confirmation")


func test_an_action_whose_params_are_no_json_object_keeps_the_action_prompt() -> void:
	assert_error(func() -> void: _sync._rpc_submit_action(GAIN_RAGE, "[0]")) \
			.is_push_warning("[Sync] Rejected action %d: its params aren't a JSON object" % GAIN_RAGE)
	assert_str(_kind()).is_equal("action_context")

	_submit(GAIN_RAGE, {"hand_index": 0})
	assert_str(_kind()).is_equal("action_context")
	assert_int(_tm.flow_state).is_equal(AWAITING)


## A resync while the engine resolves the last action offers the actions
## early: the prompt waits until the engine takes one.
func test_an_action_the_engine_does_not_await_yet_keeps_the_action_prompt() -> void:
	_tm.flow_state = TurnManager.FlowState.PROCESSING_ACTION

	_submit_refused(PASS, "[Sync] Rejected action %d: the engine awaits none" % PASS)
	assert_str(_kind()).is_equal("action_context")

	_tm.flow_state = AWAITING
	_submit(PASS)
	assert_str(_kind()).is_equal("confirmation")
