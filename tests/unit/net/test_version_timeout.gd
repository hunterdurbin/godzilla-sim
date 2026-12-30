extends GdUnitTestSuite

## The other player has VERSION_TIMEOUT seconds to send their version. The wait
## is theirs alone: it ends when they leave or the room closes, and the next
## one starts from the full time
## (hunterdurbin/godzilla-sim-issue-tracker#446). Over real LAN connections to
## bare peers, which send no version; the waits pass at SPEED times the clock.

const PORT := 27883
const SPEED := 10.0
## Into the wait of the first connection, when the second is made.
const LATE := NetworkManager.VERSION_TIMEOUT - 1.0

var _peer_before: MultiplayerPeer
var _bare: Array[ENetMultiplayerPeer] = []
var _mismatches: Array = []


func before_test() -> void:
	_peer_before = multiplayer.multiplayer_peer
	_mismatches = []
	NetworkManager.version_mismatch.connect(_on_mismatch)


func after_test() -> void:
	NetworkManager.version_mismatch.disconnect(_on_mismatch)
	NetworkManager.disconnect_game()
	for peer in _bare:
		peer.close()
	_bare = []
	multiplayer.multiplayer_peer = _peer_before


## Host: the first joiner leaves, or the room is closed and opened again.
func test_the_next_joiner_has_the_full_time(new_room: bool, _test_parameters := [[false], [true]]) -> void:
	assert_int(NetworkManager.host_game(PORT)).is_equal(OK)
	await _join()
	await _pass_time(LATE)
	if new_room:
		assert_int(NetworkManager.host_game(PORT)).is_equal(OK)
	else:
		_bare[0].close()
		await _until(func() -> bool: return not NetworkManager.opponent_connected)
	await _join()

	await _pass_time(2.0)
	assert_array(_mismatches).is_empty()
	assert_bool(NetworkManager.opponent_connected).is_true()

	await _pass_time(LATE)
	_assert_timed_out_once()


## Client: the host drops it, or it leaves by itself, and it joins again.
func test_a_client_that_joins_again_waits_the_full_time(dropped: bool, _test_parameters := [[true], [false]]) -> void:
	_open_a_bare_room()
	await _join_the_bare_room()
	await _pass_time(LATE)
	if dropped:
		_bare[0].disconnect_peer(multiplayer.get_unique_id())
		await _until(func() -> bool: return not NetworkManager.opponent_connected)
	await _join_the_bare_room()

	await _pass_time(2.0)
	assert_array(_mismatches).is_empty()
	assert_bool(NetworkManager.opponent_connected).is_true()

	await _pass_time(LATE)
	_assert_timed_out_once()


## However the connection ends, no wait runs on.
func test_the_wait_ends_with_the_connection(way: String, _test_parameters := [["disconnect_game"],
		["_rpc_peer_leaving"], ["_on_peer_disconnected"], ["_on_server_disconnected"]]) -> void:
	assert_int(NetworkManager.host_game(PORT)).is_equal(OK)
	await _join()
	assert_bool(NetworkManager._version_timer.is_stopped()).is_false()

	NetworkManager.callv(way, [_bare[0].get_unique_id()] if way == "_on_peer_disconnected" else [])

	assert_bool(NetworkManager.opponent_connected).is_false()
	assert_bool(NetworkManager._version_timer.is_stopped()).is_true()


func test_nobody_is_timed_out_once_the_versions_agree() -> void:
	assert_int(NetworkManager.host_game(PORT)).is_equal(OK)
	await _join()
	NetworkManager._rpc_exchange_version(NetworkManager.GAME_VERSION)

	await _pass_time(NetworkManager.VERSION_TIMEOUT + 1.0)

	assert_array(_mismatches).is_empty()
	assert_bool(NetworkManager.opponent_connected).is_true()


func _assert_timed_out_once() -> void:
	assert_array(_mismatches).is_equal([[NetworkManager.GAME_VERSION, "unknown"]])
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.SOLO)


func _join() -> void:
	var peer := ENetMultiplayerPeer.new()
	assert_int(peer.create_client("127.0.0.1", PORT)).is_equal(OK)
	_bare.append(peer)
	await _until(func() -> bool: return NetworkManager.opponent_connected)


func _open_a_bare_room() -> void:
	var peer := ENetMultiplayerPeer.new()
	assert_int(peer.create_server(PORT, 2)).is_equal(OK)
	_bare.append(peer)


func _join_the_bare_room() -> void:
	assert_int(NetworkManager.join_game("127.0.0.1", PORT)).is_equal(OK)
	await _until(func() -> bool: return NetworkManager.opponent_connected)


func _pass_time(seconds: float) -> void:
	var scale_before := Engine.time_scale
	Engine.time_scale = SPEED
	var over := [false]
	get_tree().create_timer(seconds).timeout.connect(func() -> void: over[0] = true)
	await _until(func() -> bool: return over[0])
	Engine.time_scale = scale_before


func _until(done: Callable) -> void:
	var limit := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < limit:
		for peer in _bare:
			if peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
				peer.poll()
		if done.call():
			return
		await get_tree().process_frame
	fail("timed out")


func _on_mismatch(local_version: String, remote_version: String) -> void:
	_mismatches.append([local_version, remote_version])
