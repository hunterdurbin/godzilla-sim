extends GdUnitTestSuite

## A LAN or relay host begins the match once its client's board is ready
## (hunterdurbin/godzilla-sim-issue-tracker#397): the client says so with
## NetworkManager._rpc_board_ready, which counts only from the seated client
## and once per start and connection. Driven on a NetworkManager of its own,
## with the sender set by the test and no scene changed.

const CLIENT := 7
const STRANGER := 8


class TestManager extends "res://scripts/net/network_manager.gd":
	var sender: int = CLIENT
	var boards_opened: int = 0
	var ready_sent: int = 0

	func _remote_sender_id() -> int:
		return sender

	func _open_board() -> void:
		boards_opened += 1

	func _send_board_ready() -> void:
		ready_sent += 1


var _net: TestManager
var _heard: int = 0
## The scene tree's peer, which every suite shares: disconnect_game drops it.
var _peer_before: MultiplayerPeer


func before_test() -> void:
	_peer_before = multiplayer.multiplayer_peer
	_net = auto_free(TestManager.new())
	_heard = 0
	add_child(_net)
	_net.client_board_ready.connect(func() -> void: _heard += 1)


func after_test() -> void:
	multiplayer.multiplayer_peer = _peer_before


func _host(mode: NetworkManager.Mode = NetworkManager.Mode.HOST) -> void:
	_net.mode = mode
	_net.local_player_id = 0
	_net.peer_player_map[1] = 0
	_seat_client()


func _seat_client() -> void:
	_net.peer_player_map[CLIENT] = 1
	_net.opponent_connected = true


func _client(mode: NetworkManager.Mode = NetworkManager.Mode.CLIENT) -> void:
	_net.mode = mode
	_net.local_player_id = 1
	_net.opponent_connected = true


func _ready_from(sender: int) -> void:
	_net.sender = sender
	_net._rpc_board_ready()


@warning_ignore("unused_parameter")
func test_a_started_match_waits_for_the_clients_board(mode: NetworkManager.Mode,
		test_parameters := [[NetworkManager.Mode.HOST], [NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_host(mode)
	assert_bool(_net.awaits_client_board()).is_false()

	_net.start_lan_game()
	assert_int(_net.boards_opened).is_equal(1)
	assert_bool(_net.awaits_client_board()).is_true()

	_ready_from(CLIENT)
	assert_bool(_net.awaits_client_board()).is_false()
	assert_int(_heard).is_equal(1)


func test_the_ready_message_counts_once_per_start() -> void:
	_host()
	_net.start_lan_game()
	_ready_from(CLIENT)
	_ready_from(CLIENT)
	assert_int(_heard).is_equal(1)

	_net.start_lan_game()
	assert_bool(_net.awaits_client_board()).is_true()
	_ready_from(CLIENT)
	assert_int(_heard).is_equal(2)


## 0 is a direct call, 1 the host itself.
@warning_ignore("unused_parameter")
func test_only_the_seated_client_can_be_ready(sender: int, test_parameters := [[STRANGER], [0], [1]]) -> void:
	_host()
	_net.start_lan_game()
	_ready_from(sender)

	assert_bool(_net.awaits_client_board()).is_true()
	assert_int(_heard).is_equal(0)


func test_a_ready_message_before_the_start_does_not_count() -> void:
	_host()
	_ready_from(CLIENT)
	_net.start_lan_game()

	assert_bool(_net.awaits_client_board()).is_true()
	assert_int(_heard).is_equal(0)


func test_a_client_takes_no_ready_message() -> void:
	_client(NetworkManager.Mode.ONLINE)
	_net.peer_player_map[CLIENT] = 0
	_ready_from(CLIENT)

	assert_int(_heard).is_equal(0)


## A client that drops says it again on its new connection.
func test_a_client_that_dropped_is_awaited_again() -> void:
	_host(NetworkManager.Mode.ONLINE_HOST)
	_net.start_lan_game()
	_ready_from(CLIENT)

	_net._on_peer_disconnected(CLIENT)
	assert_bool(_net.other_player_is_gone()).is_true()
	assert_bool(_net.awaits_client_board()).is_true()

	_seat_client()
	_ready_from(CLIENT)
	assert_bool(_net.awaits_client_board()).is_false()
	assert_int(_heard).is_equal(2)


func test_leaving_the_game_forgets_the_start() -> void:
	_host()
	_net.start_lan_game()
	_net.disconnect_game()
	assert_bool(_net.other_player_is_gone()).is_false()

	_host()
	assert_bool(_net.awaits_client_board()).is_false()


## The dedicated server has its own BOARD_READY; the rest have no host.
@warning_ignore("unused_parameter")
func test_only_a_player_hosted_client_says_its_board_is_ready(mode: NetworkManager.Mode, sent: int, test_parameters := [
		[NetworkManager.Mode.CLIENT, 1], [NetworkManager.Mode.ONLINE_CLIENT, 1],
		[NetworkManager.Mode.HOST, 0], [NetworkManager.Mode.ONLINE_HOST, 0],
		[NetworkManager.Mode.ONLINE, 0], [NetworkManager.Mode.SOLO, 0]]) -> void:
	_client(mode)
	_net.announce_board_ready()

	assert_int(_net.ready_sent).is_equal(sent)


## Nobody to tell: the board says so once it has reconnected.
func test_a_client_without_its_host_says_nothing_yet() -> void:
	_client()
	_net.opponent_connected = false
	_net.announce_board_ready()

	assert_int(_net.ready_sent).is_equal(0)


## With no match started (a board opened alone) nobody is missing.
func test_nobody_is_gone_before_a_start() -> void:
	_host()
	_net.opponent_connected = false

	assert_bool(_net.other_player_is_gone()).is_false()
