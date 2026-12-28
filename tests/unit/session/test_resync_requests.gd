extends GdUnitTestSuite

## The host answers a client's resync request with the state and what the
## client may have missed: its open prompt, or the match's result. One that
## comes sooner than RESYNC_ANSWER_INTERVAL_MS after its last answer is held
## until then and gets the state alone: everything sent since that answer has
## reached the client. A new connection starts afresh
## (hunterdurbin/godzilla-sim-issue-tracker#364).

const SessionTree := preload("res://tests/fixtures/session_tree.gd")

const PEER := 21
const OTHER := 20
const STATE := &"state"
const NUMBER := &"_rpc_prompt_number" # just ahead of each prompt
const DISCARD := &"_rpc_hand_discard_requested"
const ZONE := &"_rpc_strategy_target_requested"
const RESULT := &"_rpc_receive_game_ended"


## Records what each peer is sent, in order.
class RecordingSync extends MultiplayerSync:
	var sender: int = PEER
	var sent: Dictionary = {} # peer_id -> Array[StringName]

	func _remote_sender_id() -> int:
		return sender

	func _note(peer_id: int, what: StringName) -> void:
		if not sent.has(peer_id):
			sent[peer_id] = []
		sent[peer_id].append(what)

	func force_full_broadcast(peer_id: int = 0) -> void:
		_note(peer_id, STATE)

	func send_to_peer(peer_id: int, rpc_method: Callable, _args: Array = []) -> void:
		_note(peer_id, rpc_method.get_method())

	func send_to_peers(rpc_method: Callable, args: Array = []) -> void:
		for peer_id: int in net.peer_player_map:
			send_to_peer(peer_id, rpc_method, args)


var _sync: RecordingSync
var _peers: Dictionary
var _tree: SessionTree
var _tm: TurnManager


func before_test() -> void:
	_peers = {PEER: 1, OTHER: 0}
	_sync = RecordingSync.new()
	_sync.net = NetContext.for_room(_peers)
	_tree = SessionTree.new(self, false, null, _sync)
	_tm = null


func after_test() -> void:
	if _tm:
		_tree.session._turn_manager = null
		_tm.teardown()
	_tree.board.free()


func _request(from_peer: int = PEER) -> void:
	_sync.sender = from_peer
	_sync._rpc_request_resync()


func _ask_discard() -> void:
	_sync.prompts.open(&"hand_discard", 1, {&"count": 1, &"source_id": ""})


func _ask_strategy() -> void:
	_sync.prompts.open(&"strategy_target", 1, {
			&"target_player_id": 0, &"valid_indices": [0], &"prompt": "", &"source_id": ""})


## The player's connection drops, and comes back as `peer_id`.
func _leave() -> void:
	_peers.erase(PEER)


func _return_as(peer_id: int) -> void:
	_peers[peer_id] = 1
	_sync.multiplayer.peer_connected.emit(peer_id)


func _end_match() -> void:
	_tm = TurnManager.new()
	_tm.is_game_over = true
	_tree.session._turn_manager = _tm
	_sync.send_game_ended(0, "R")


func _sent(peer_id: int = PEER) -> Array:
	return _sync.sent.get(peer_id, [])


func _wait_out_the_interval() -> void:
	await await_millis(MultiplayerSync.RESYNC_ANSWER_INTERVAL_MS + 200)


func test_the_first_request_is_answered_at_once_with_the_open_prompt() -> void:
	_ask_discard()
	_sync.sent.clear()
	_request()

	assert_array(_sent()).is_equal([STATE, NUMBER, DISCARD])


func test_a_held_request_gets_the_state_once_and_its_prompt_is_left_alone() -> void:
	_ask_discard()
	_sync.sent.clear()
	for i in 5:
		_request()
	assert_array(_sent()).is_equal([STATE, NUMBER, DISCARD])

	await _wait_out_the_interval()
	assert_array(_sent()).is_equal([STATE, NUMBER, DISCARD, STATE])


func test_a_prompt_opened_while_a_request_is_held_goes_out_once() -> void:
	_ask_discard()
	_sync.sent.clear()
	_request()
	_request()
	_ask_strategy()

	await _wait_out_the_interval()
	assert_array(_sent()).is_equal([STATE, NUMBER, DISCARD, NUMBER, ZONE, STATE])


func test_a_request_after_the_interval_is_answered_at_once_and_in_full() -> void:
	_ask_discard()
	_sync.sent.clear()
	_request()
	await _wait_out_the_interval()
	_request()

	assert_array(_sent()).is_equal([STATE, NUMBER, DISCARD, STATE, NUMBER, DISCARD])


## Under its old peer id or a new one: what was asked while it was away reaches
## it at once, and the request held for its old connection is over.
func test_a_returning_client_gets_the_open_prompt(back_as: int, test_parameters := [[PEER], [PEER + 1]]) -> void:
	_ask_discard()
	_request()
	_request()
	_leave()
	_ask_strategy()
	_sync.sent.clear()
	_return_as(back_as)
	_request(back_as)
	assert_array(_sent(back_as)).is_equal([STATE, NUMBER, ZONE])

	await _wait_out_the_interval()
	assert_array(_sent(back_as)).is_equal([STATE, NUMBER, ZONE])


func test_another_clients_request_is_not_held() -> void:
	_request()
	_request(OTHER)

	assert_array(_sent(OTHER)).is_equal([STATE])


func test_a_held_answer_for_a_client_that_left_is_dropped() -> void:
	_request()
	_request()
	_leave()

	await _wait_out_the_interval()
	assert_array(_sent()).is_equal([STATE])


func test_a_result_sent_while_a_request_is_held_goes_out_once() -> void:
	_request()
	_request()
	_end_match()

	await _wait_out_the_interval()
	assert_array(_sent()).is_equal([STATE, RESULT, STATE])


func test_a_client_that_returns_after_the_end_gets_the_result() -> void:
	_request()
	_leave()
	_end_match()
	_sync.sent.clear()
	_return_as(PEER)
	_request()

	assert_array(_sent()).is_equal([STATE, RESULT])
