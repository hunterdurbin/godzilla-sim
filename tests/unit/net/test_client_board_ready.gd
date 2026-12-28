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
	var started_again: Array[int] = []

	func _remote_sender_id() -> int:
		return sender

	func _open_board() -> void:
		boards_opened += 1

	func _send_board_ready() -> void:
		ready_sent += 1

	func _send_start_again(peer_id: int) -> void:
		started_again.append(peer_id)


var _net: TestManager
var _heard: int = 0
## The scene tree's peer, which every suite shares: disconnect_game drops it.
var _peer_before: MultiplayerPeer
var _saves_disabled_before: bool


func before_test() -> void:
	_peer_before = multiplayer.multiplayer_peer
	_saves_disabled_before = GameSettings.saves_disabled
	GameSettings.saves_disabled = true
	GameSettings.clear_reconnect_session()
	_net = auto_free(TestManager.new())
	_heard = 0
	add_child(_net)
	_net.client_board_ready.connect(func() -> void: _heard += 1)


func after_test() -> void:
	multiplayer.multiplayer_peer = _peer_before
	GameSettings.clear_reconnect_session()
	GameSettings.saves_disabled = _saves_disabled_before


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


# --- A client that rejoins by the room code ---

func _version_from(sender: int) -> void:
	_net.sender = sender
	_net._rpc_exchange_version(NetworkManager.GAME_VERSION)


## A client that hears the host: its own peer id is not the host's.
func _hear_the_host() -> void:
	_client(NetworkManager.Mode.ONLINE_CLIENT)
	_net.host_peer_id = 99


## Its app closed as the match started (or later): the new connection hears of
## the start once its version is known to match, not before.
@warning_ignore("unused_parameter")
func test_a_client_back_in_a_started_match_is_told_again(was_ready: bool, test_parameters := [[false], [true]]) -> void:
	_host(NetworkManager.Mode.ONLINE_HOST)
	_version_from(CLIENT)
	_net.start_lan_game()
	assert_array(_net.started_again).is_empty()
	if was_ready:
		_ready_from(CLIENT)

	_net._on_peer_disconnected(CLIENT)
	_seat_client()
	assert_array(_net.started_again).is_empty()
	_version_from(CLIENT)
	assert_array(_net.started_again).is_equal([CLIENT])

	_ready_from(CLIENT)
	assert_bool(_net.awaits_client_board()).is_false()


func test_another_version_is_not_told_of_the_start() -> void:
	_host(NetworkManager.Mode.ONLINE_HOST)
	_net.start_lan_game()
	_net.sender = CLIENT
	_net._rpc_exchange_version("another version")

	assert_array(_net.started_again).is_empty()


## A LAN match ended with the drop, and a public room is listed again once its
## client is gone: whoever joins either is not known to be the same player.
@warning_ignore("unused_parameter")
func test_a_lan_or_public_joiner_is_not_told_of_the_start(mode: NetworkManager.Mode, public: bool,
		test_parameters := [[NetworkManager.Mode.HOST, false], [NetworkManager.Mode.ONLINE_HOST, true]]) -> void:
	_host(mode)
	_net.is_public_room = public
	_net.start_lan_game()
	_net._on_peer_disconnected(CLIENT)
	_seat_client()
	_version_from(CLIENT)

	assert_array(_net.started_again).is_empty()


## GameBoard asks for the state where is_in_game is set before it opens.
@warning_ignore("unused_parameter")
func test_a_client_opens_its_board_once(under_way: bool, test_parameters := [[false], [true]]) -> void:
	_hear_the_host()
	_net._rpc_start_game(under_way)
	assert_int(_net.boards_opened).is_equal(1)
	assert_bool(_net.is_in_game).is_equal(under_way)

	_net._rpc_start_game(true) # its link dropped and came back: the board is open
	assert_int(_net.boards_opened).is_equal(1)


## The match keeps the deck the host was given: a deck picked in the lobby on
## the way back is not this seat's.
func test_a_deck_picked_on_the_way_back_is_forgotten() -> void:
	DecklistManager.set_player_deck_from_entries(1, "picked again", [], [])
	_hear_the_host()
	_net._rpc_start_game(true)
	var kept := DecklistManager.get_player_deck_name(1)
	DecklistManager.clear_selections()

	assert_str(kept).is_empty()


## The main menu's Reconnect opens the board itself; a failed one leaves
## nothing behind that would refuse a later start.
func test_a_failed_reconnect_forgets_the_match() -> void:
	_net.relay_host = "127.0.0.1"
	_net.relay_port = 1 # nobody listens
	var err: Error = await _net.join_online("NOROOM", "", false, true)

	assert_int(err).is_not_equal(OK)
	assert_bool(_net._match_started).is_false()


# --- The session a restarted app comes back with ---

## The app can close while the board loads: the start itself saves the session
## the main menu's Reconnect uses, before the board opens
## (hunterdurbin/godzilla-sim-issue-tracker#419).
@warning_ignore("unused_parameter")
func test_the_start_saves_a_relay_clients_reconnect_session(public: bool, under_way: bool,
		test_parameters := [[true, false], [false, false], [false, true]]) -> void:
	_hear_the_host()
	_net._room_code = "ROOM"
	_net.format = "bulkzilla" if public else ""
	_net.is_public_room = public
	assert_bool(GameSettings.has_valid_reconnect_session()).is_false()

	_net._rpc_start_game(under_way)

	assert_bool(GameSettings.has_valid_reconnect_session()).is_true()
	assert_str(GameSettings.reconnect_room_code).is_equal("ROOM")
	assert_bool(GameSettings.reconnect_is_host).is_false()
	assert_str(GameSettings.reconnect_format).is_equal(_net.format)
	assert_bool(GameSettings.reconnect_is_public).is_equal(public)


## A LAN match ends with the drop: there is nothing to come back to.
func test_a_lan_client_has_no_reconnect_session() -> void:
	_hear_the_host()
	_net.mode = NetworkManager.Mode.CLIENT
	_net._rpc_start_game(false)

	assert_int(_net.boards_opened).is_equal(1)
	assert_bool(GameSettings.has_valid_reconnect_session()).is_false()


# --- Whether the opponent is there ---

func test_a_hosts_opponent_is_there_once_their_board_is_ready() -> void:
	_host(NetworkManager.Mode.ONLINE_HOST)
	_net.start_lan_game()
	assert_bool(_net.opponent_is_there()).is_false()

	_ready_from(CLIENT)
	assert_bool(_net.opponent_is_there()).is_true()

	_net._on_peer_disconnected(CLIENT)
	assert_bool(_net.opponent_is_there()).is_false()

	_seat_client()
	assert_bool(_net.opponent_is_there()).is_false()


## A client, and a player on the dedicated server, go by the connection.
@warning_ignore("unused_parameter")
func test_any_other_players_opponent_is_there_while_connected(mode: NetworkManager.Mode, test_parameters := [
		[NetworkManager.Mode.CLIENT], [NetworkManager.Mode.ONLINE_CLIENT], [NetworkManager.Mode.ONLINE]]) -> void:
	_client(mode)
	_net._match_started = true
	assert_bool(_net.opponent_is_there()).is_true()

	_net.opponent_connected = false
	assert_bool(_net.opponent_is_there()).is_false()
