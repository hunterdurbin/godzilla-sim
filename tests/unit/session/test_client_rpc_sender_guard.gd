extends GdUnitTestSuite

## A client takes a host -> client RPC only from the host or dedicated server
## (`net.host_peer_id`; hunterdurbin/godzilla-sim-issue-tracker#204): the
## dedicated server relays one client's broadcast to the other with the
## original sender's peer id, so a modified client could otherwise reset its
## opponent into a rematch the server never started, end its game, or open
## prompts on it. MultiplayerSync's `_from_authority` drops such a call with
## one warning per sender and RPC; a direct call (sender 0, not an RPC) is
## this peer's own and passes.


class RecordingClient extends ClientBoard:
	var calls: Array = []

	func rematch_executed() -> void:
		calls.append(["rematch_executed"])

	func game_ended(winner_id: int, reason_key: String) -> void:
		calls.append(["game_ended", winner_id, reason_key])

	func first_player_waiting() -> void:
		calls.append(["first_player_waiting"])

	func receive_action_context(actions: Array[int], _playable: Dictionary) -> void:
		calls.append(["action_context", actions])

	func show_choice(options: Array[String], _prompt: String, _card_ids: Array[String], _source_refs: Array[Dictionary],
			_named_ids: Array[String]) -> void:
		calls.append(["choice", options])

	func show_confirmation(prompt: String, _setting: String) -> void:
		calls.append(["confirmation", prompt])

	func receive_log(text: String) -> void:
		calls.append(["log", text])

	func play_cancelled(player_id: int) -> void:
		calls.append(["play_cancelled", player_id])

	func replays_sent() -> void:
		calls.append(["replays_sent"])

	func replay_received(compressed: PackedByteArray) -> void:
		calls.append(["replay", compressed.size()])

	func receive_chat(text: String) -> void:
		calls.append(["chat", text])

	func rematch_requested() -> void:
		calls.append(["rematch_requested"])


## A sync whose RPC sender is set by the test (no SceneMultiplayer here).
class SenderSync extends MultiplayerSync:
	var sender_peer: int = 0

	func _remote_sender_id() -> int:
		return sender_peer


## The host / dedicated server is peer 1 in every mode (LAN, relay, server).
const HOST_PEER := 1
## The opponent client, as the dedicated server's relay reports it.
const OPPONENT_PEER := 3

var _sync: SenderSync
var _client: RecordingClient


func before_test() -> void:
	_sync = auto_free(SenderSync.new())
	_client = RecordingClient.new()
	_sync.client_board = _client


## Every client-side authority handler, each with arguments it would take.
func _authority_calls() -> Array:
	return [
		[_sync._rpc_first_player_waiting, []],
		[_sync._rpc_first_player_choice_requested, []],
		[_sync._rpc_cleanup_first_player, []],
		[_sync._rpc_execute_rematch, []],
		[_sync._rpc_receive_state, [PackedByteArray([1, 2, 3])]],
		[_sync._rpc_receive_action_context, ["[0]", "{}"]],
		[_sync._rpc_receive_log, ["forged"]],
		[_sync._rpc_ability_banner, ["EBP01-001", "forged"]],
		[_sync._rpc_prompt_number, [7]],
		[_sync._rpc_deck_search_requested, ["[]", "[]", "forged", true]],
		[_sync._rpc_deck_arrange_requested, ["[]", "forged"]],
		[_sync._rpc_card_select_requested, ["[]", "[]", "forged", 0, 1]],
		[_sync._rpc_hand_card_selection_requested, ["[0]", "forged", true, ""]],
		[_sync._rpc_confirmation_requested, ["forged", ""]],
		[_sync._rpc_hand_discard_requested, [1, ""]],
		[_sync._rpc_zone_target_requested, [0, "[1]", "forged", true, "", ""]],
		[_sync._rpc_zones_target_requested, [0, "[1]", 1, true, "forged", "", ""]],
		[_sync._rpc_strategy_target_requested, [0, "[0]", "forged", ""]],
		[_sync._rpc_choice_requested, ['["forged"]', "forged", "[]", "[]"]],
		[_sync._rpc_monster_rankup_requested, ["[]", "[0]", "forged"]],
		[_sync._rpc_cards_revealed_shown, ['["EBP01-001"]', "forged"]],
		[_sync._rpc_play_cancelled, [0]],
		[_sync._rpc_effect_zone_highlighted, [0, 1]],
		[_sync._rpc_effect_zone_unhighlighted, [0, 1]],
		[_sync._rpc_effect_card_highlighted, [0, "EBP01-001"]],
		[_sync._rpc_effect_card_unhighlighted, [0, "EBP01-001"]],
		[_sync._rpc_effect_stack_changed, ["[]"]],
		[_sync._rpc_receive_game_ended, [0, "STR_FORGED"]],
		[_sync._rpc_receive_replay, [PackedByteArray([1])]],
		[_sync._rpc_replays_sent, []],
	]


func test_execute_rematch_from_the_host_is_taken() -> void:
	_sync.sender_peer = HOST_PEER

	_sync._rpc_execute_rematch()

	assert_array(_client.calls).contains_exactly([["rematch_executed"]])
	assert_array(_sync._sender_guard.rejected()).is_empty()


## The bug: a modified client broadcasts execute rematch right after a game
## ends, the dedicated server relays it, and the opponent's board reset into
## a rematch nobody started.
func test_execute_rematch_from_the_opponent_is_dropped() -> void:
	_sync.sender_peer = OPPONENT_PEER

	_sync._rpc_execute_rematch()

	assert_array(_client.calls).is_empty()
	assert_array(_sync._sender_guard.rejected()).contains_exactly(["_rpc_execute_rematch:%d" % OPPONENT_PEER])


func test_every_client_side_authority_rpc_drops_a_non_host_sender() -> void:
	_sync.sender_peer = OPPONENT_PEER
	var calls := _authority_calls()

	for entry: Array in calls:
		var handler: Callable = entry[0]
		handler.callv(entry[1])

	assert_array(_client.calls).is_empty()
	var expected: Array = []
	for entry: Array in calls:
		expected.append("%s:%d" % [(entry[0] as Callable).get_method(), OPPONENT_PEER])
	assert_array(_sync._sender_guard.rejected()).contains_exactly_in_any_order(expected)


func test_the_host_sender_reaches_the_port() -> void:
	_sync.sender_peer = HOST_PEER

	_sync._rpc_first_player_waiting()
	_sync._rpc_receive_action_context("[2.0]", "{}")
	_sync._rpc_choice_requested('["a", "b"]', "Pick", "[]", "[]")
	_sync._rpc_confirmation_requested("Go?", "")
	_sync._rpc_receive_log("hello")
	_sync._rpc_play_cancelled(1)
	_sync._rpc_receive_game_ended(1, "STR_X")
	_sync._rpc_receive_replay(PackedByteArray([1, 2]))

	assert_array(_client.calls).contains_exactly([
		["first_player_waiting"],
		["action_context", [2]],
		["choice", ["a", "b"]],
		["confirmation", "Go?"],
		["log", "hello"],
		["play_cancelled", 1],
		["game_ended", 1, "STR_X"],
		["replay", 2],
	])
	assert_array(_sync._sender_guard.rejected()).is_empty()


## One warning per sender and RPC: a flooding peer can't flood the log.
func test_a_repeated_forgery_is_recorded_once_per_sender_and_rpc() -> void:
	_sync.sender_peer = OPPONENT_PEER
	_sync._rpc_execute_rematch()
	_sync._rpc_execute_rematch()
	_sync._rpc_receive_game_ended(0, "STR_FORGED")
	_sync.sender_peer = OPPONENT_PEER + 1
	_sync._rpc_execute_rematch()

	assert_array(_client.calls).is_empty()
	assert_array(_sync._sender_guard.rejected()).contains_exactly_in_any_order([
		"_rpc_execute_rematch:%d" % OPPONENT_PEER,
		"_rpc_receive_game_ended:%d" % OPPONENT_PEER,
		"_rpc_execute_rematch:%d" % (OPPONENT_PEER + 1),
	])


## Sender 0 is no RPC at all (Godot's get_remote_sender_id outside an RPC):
## this peer's own direct call, which no remote peer can produce.
func test_a_direct_call_is_taken() -> void:
	_sync.sender_peer = 0

	_sync._rpc_execute_rematch()

	assert_array(_client.calls).contains_exactly([["rematch_executed"]])


## On the host a client-bound RPC is dropped as before, without a warning:
## the dedicated server receives every client broadcast it relays.
func test_the_host_drops_client_bound_rpcs_silently() -> void:
	_sync.net = NetContext.for_room({OPPONENT_PEER: 1})
	_sync.sender_peer = OPPONENT_PEER

	for entry: Array in _authority_calls():
		var handler: Callable = entry[0]
		handler.callv(entry[1])

	assert_array(_client.calls).is_empty()
	assert_array(_sync._sender_guard.rejected()).is_empty()


## Peer-to-peer RPCs stay open on a client: the opponent's chat and rematch
## request arrive relayed, from the opponent's peer id.
func test_peer_to_peer_rpcs_still_take_the_opponent() -> void:
	_sync.sender_peer = OPPONENT_PEER

	_sync._rpc_receive_chat(0, "gg")
	_sync._rpc_rematch_requested()

	assert_array(_client.calls).contains_exactly([["chat", "gg"], ["rematch_requested"]])
	assert_array(_sync._sender_guard.rejected()).is_empty()
