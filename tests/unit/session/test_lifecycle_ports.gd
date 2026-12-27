extends GdUnitTestSuite

## MultiplayerSync routes each lifecycle RPC by direction
## (hunterdurbin/godzilla-sim-issue-tracker#44 rows 1-3, 9-10): what a client
## receives goes to the ClientBoard port, what the host receives goes to the
## HostBoard port with the sender's seat. The wrong direction, a seatless
## sender or a malformed payload is dropped.


class RecordingClient extends ClientBoard:
	var calls: Array = []

	func receive_action_context(actions: Array[int], playable: Dictionary) -> void:
		calls.append(["action_context", actions, playable])

	func receive_chat(text: String) -> void:
		calls.append(["chat", text])

	func first_player_waiting() -> void:
		calls.append(["first_player_waiting"])

	func rematch_with_deck() -> void:
		calls.append(["rematch_with_deck"])

	func rematch_executed() -> void:
		calls.append(["rematch_executed"])

	func game_ended(winner_id: int, reason_key: String) -> void:
		calls.append(["game_ended", winner_id, reason_key])

	func play_cancelled(player_id: int) -> void:
		calls.append(["play_cancelled", player_id])


class RecordingHost extends HostBoard:
	var calls: Array = []
	var claim_allowed: bool = false

	func first_player_chosen(sender_player_id: int, chosen_id: int) -> void:
		calls.append(["first_player_chosen", sender_player_id, chosen_id])

	func concede(sender_player_id: int) -> void:
		calls.append(["concede", sender_player_id])

	func can_claim_win(sender_player_id: int) -> bool:
		calls.append(["can_claim_win", sender_player_id])
		return claim_allowed

	func rematch_requested(sender_player_id: int) -> void:
		calls.append(["rematch_requested", sender_player_id])

	func rematch_with_deck(sender_player_id: int, payload: Dictionary) -> void:
		calls.append(["rematch_with_deck", sender_player_id, payload])

	func receive_chat(sender_player_id: int, text: String) -> void:
		calls.append(["chat", sender_player_id, text])

	func replays_received(sender_player_id: int) -> void:
		calls.append(["replays_received", sender_player_id])


## A sync whose RPC sender is set by the test (no SceneMultiplayer here).
class SenderSync extends MultiplayerSync:
	var sender_peer: int = 0

	func _remote_sender_id() -> int:
		return sender_peer


const CLIENT_PEER := 7
const CLIENT_SEAT := 1

var _sync: SenderSync
var _client: RecordingClient
var _host: RecordingHost


func before_test() -> void:
	_sync = auto_free(SenderSync.new())
	_client = RecordingClient.new()
	_host = RecordingHost.new()
	_sync.client_board = _client
	_sync.host_board = _host


func _as_host() -> void:
	_sync.net = NetContext.for_room({CLIENT_PEER: CLIENT_SEAT, 9: 0})
	_sync.sender_peer = CLIENT_PEER


# --- Client side ---

func test_action_context_arrives_as_ints() -> void:
	_sync._rpc_receive_action_context("[0.0, 3.0]", '{"battle_cards": [1.0, 2.0], "battle_zones": {"C-1": [4.0]}}')

	var rec: Array = _client.calls[0]
	var actions: Array[int] = rec[1]
	assert_array(actions).contains_exactly([0, 3])
	var playable: Dictionary = rec[2]
	assert_array(playable["battle_cards"]).contains_exactly([1, 2])
	# The valid actions ride along for the board's cancel path.
	assert_array(playable["valid_actions"]).contains_exactly([0, 3])


func test_malformed_action_context_is_dropped() -> void:
	_sync._rpc_receive_action_context("{}", "[]")

	assert_array(_client.calls).is_empty()


## To a client the RPC says the opponent's deck changed, whatever it carries
## (hunterdurbin/godzilla-sim-issue-tracker#376).
func test_client_hears_of_a_rematch_deck_change_with_or_without_a_payload() -> void:
	_sync._rpc_rematch_with_deck("{}")
	_sync._rpc_rematch_with_deck('{"deck_name": "Mine", "main": []}')

	assert_array(_client.calls).contains_exactly([["rematch_with_deck"], ["rematch_with_deck"]])


## A client's only peer is its opponent; the seat the sender put in the RPC
## is not trusted (it could name the receiver).
func test_client_chat_arrives_without_the_senders_seat_claim() -> void:
	_sync._rpc_receive_chat(0, "hi")

	assert_array(_client.calls).contains_exactly([["chat", "hi"]])


func test_client_receives_lifecycle_events() -> void:
	_sync._rpc_first_player_waiting()
	_sync._rpc_receive_game_ended(1, "STR_X")
	_sync._rpc_play_cancelled(1)
	_sync._rpc_execute_rematch()

	assert_array(_client.calls).contains_exactly([
		["first_player_waiting"],
		["game_ended", 1, "STR_X"],
		["play_cancelled", 1],
		["rematch_executed"],
	])
	assert_array(_host.calls).is_empty()


func test_client_drops_host_bound_rpcs() -> void:
	_sync._rpc_concede()
	_sync._rpc_first_player_choice_resolved(0)

	assert_array(_host.calls).is_empty()
	assert_array(_client.calls).is_empty()


# --- Host side ---

func test_host_drops_client_bound_rpcs() -> void:
	_as_host()

	_sync._rpc_first_player_waiting()
	_sync._rpc_receive_game_ended(1, "STR_X")
	_sync._rpc_play_cancelled(1)
	_sync._rpc_execute_rematch()
	_sync._rpc_receive_action_context("[0]", "{}")

	assert_array(_client.calls).is_empty()


func test_host_gets_the_senders_seat() -> void:
	_as_host()

	_sync._rpc_concede()
	_sync._rpc_first_player_choice_resolved(0)
	_sync._rpc_rematch_requested()

	assert_array(_host.calls).contains_exactly([
		["concede", CLIENT_SEAT],
		["first_player_chosen", CLIENT_SEAT, 0],
		["rematch_requested", CLIENT_SEAT],
	])


func test_host_drops_a_seatless_sender() -> void:
	_as_host()
	_sync.sender_peer = 42

	_sync._rpc_concede()
	_sync._rpc_receive_chat(0, "spoof")

	assert_array(_host.calls).is_empty()


func test_host_chat_uses_the_resolved_seat_not_the_argument() -> void:
	_as_host()

	_sync._rpc_receive_chat(0, "I am player 0")

	assert_array(_host.calls).contains_exactly([["chat", CLIENT_SEAT, "I am player 0"]])


func test_host_rematch_payload_needs_a_dictionary() -> void:
	_as_host()

	_sync._rpc_rematch_with_deck('{"deck_name": "D"}')
	_sync._rpc_rematch_with_deck("not json")

	assert_array(_host.calls).contains_exactly([["rematch_with_deck", CLIENT_SEAT, {"deck_name": "D"}]])


func test_claim_win_asks_the_host_board_by_seat_and_ends_the_game() -> void:
	_as_host()
	var session: GameSession = auto_free(GameSession.new())
	session._turn_manager = TurnManager.new()
	MatchFactory.setup_from_save(session.turn_manager, {})
	_sync._session = session

	_sync._rpc_claim_win()
	assert_bool(session.turn_manager.is_game_over).is_false()

	_host.claim_allowed = true
	_sync._rpc_claim_win()

	assert_array(_host.calls).contains_exactly([["can_claim_win", CLIENT_SEAT], ["can_claim_win", CLIENT_SEAT]])
	assert_bool(session.turn_manager.is_game_over).is_true()
	session.turn_manager.teardown()


## The client's receipt for the replays reaches the host with its seat; a
## seatless sender's, or one that lands on a client, is dropped
## (hunterdurbin/godzilla-sim-issue-tracker#378).
func test_the_replay_receipt_reaches_the_host_with_the_senders_seat() -> void:
	_sync._rpc_replays_received()
	_as_host()
	_sync._rpc_replays_received()
	_sync.sender_peer = 99
	_sync._rpc_replays_received()

	assert_array(_host.calls).contains_exactly([["replays_received", CLIENT_SEAT]])
	assert_array(_client.calls).is_empty()
