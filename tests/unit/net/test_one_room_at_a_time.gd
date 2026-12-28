extends GdUnitTestSuite

## Opening or joining a room closes the earlier one first, whichever it was
## (hunterdurbin/godzilla-sim-issue-tracker#413). The relay is pointed at a
## closed local port, so a relay attempt fails at once.

const PORT := 27879

var _relay: Array
var _peer_before: MultiplayerPeer


func before_test() -> void:
	_peer_before = multiplayer.multiplayer_peer
	_relay = [NetworkManager.relay_host, NetworkManager.relay_port]
	NetworkManager.relay_host = "127.0.0.1"
	NetworkManager.relay_port = 1


func after_test() -> void:
	NetworkManager.disconnect_game()
	NetworkManager.relay_host = _relay[0]
	NetworkManager.relay_port = _relay[1]
	multiplayer.multiplayer_peer = _peer_before


func test_a_lan_host_can_host_again_on_the_same_port() -> void:
	var earlier := _open_a_lan_room()

	assert_int(NetworkManager.host_game(PORT)).is_equal(OK)

	assert_int(earlier.get_connection_status()).is_equal(MultiplayerPeer.CONNECTION_DISCONNECTED)
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.HOST)
	assert_int(NetworkManager.local_player_id).is_equal(0)


## `way`: the NetworkManager call and its arguments. The earlier room is
## closed before the call waits for anything.
func test_every_way_into_a_room_closes_the_earlier_one(way: Array, _test_parameters := [
		[["host_game", 0]], [["join_game", "127.0.0.1", 1]], [["host_online"]],
		[["host_public", "unrestricted"]], [["join_online", "ROOM"]]]) -> void:
	var earlier := _open_a_lan_room()
	NetworkManager.opponent_connected = true
	NetworkManager.version_verified = true
	NetworkManager.peer_player_map[7] = 1

	NetworkManager.callv(way[0], way.slice(1))

	assert_int(earlier.get_connection_status()).is_equal(MultiplayerPeer.CONNECTION_DISCONNECTED)
	assert_bool(NetworkManager.opponent_connected).is_false()
	assert_bool(NetworkManager.version_verified).is_false()
	assert_bool(NetworkManager.peer_player_map.has(7)).is_false()
	var hosts: bool = str(way[0]).begins_with("host")
	assert_bool(multiplayer.peer_connected.is_connected(NetworkManager._on_peer_connected)).is_equal(hosts)
	assert_bool(multiplayer.connected_to_server.is_connected(NetworkManager._on_connected_to_server)) \
			.is_equal(not hosts)
	await get_tree().create_timer(0.3).timeout # a relay attempt notices


## A client whose host left still has its dead connection.
func test_a_client_can_join_again() -> void:
	assert_int(NetworkManager.join_game("127.0.0.1", 1)).is_equal(OK)
	var earlier := multiplayer.multiplayer_peer
	NetworkManager._on_server_disconnected()

	assert_int(NetworkManager.join_game("127.0.0.1", 1)).is_equal(OK)

	assert_int(earlier.get_connection_status()).is_equal(MultiplayerPeer.CONNECTION_DISCONNECTED)
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.CLIENT)


func _open_a_lan_room() -> MultiplayerPeer:
	assert_int(NetworkManager.host_game(PORT)).is_equal(OK)
	return multiplayer.multiplayer_peer
