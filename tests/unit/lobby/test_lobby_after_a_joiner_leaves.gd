extends GdUnitTestSuite

## The host's lobby after a joiner left, through NetworkManager's own
## disconnect callback (hunterdurbin/godzilla-sim-issue-tracker#413,
## hunterdurbin/godzilla-sim-issue-tracker#414): the room is still open, so
## the host stays in it, reads who left and why, and waits for the next.

const LobbySetup := preload("res://tests/fixtures/lobby_setup.gd")
const LAN := "res://scenes/lobby/LanLobby.tscn"
const PRIVATE := "res://scenes/lobby/OnlineLobby.tscn"
const PUBLIC := "res://scenes/lobby/PublicLobby.tscn"
const HOSTING := "Hosting here"
const JOINER := 2


## A relay link that just dropped: SceneMultiplayer hasn't noticed yet.
class DroppedRelay extends RelayMultiplayerPeer:
	func _init() -> void:
		_connection_status = CONNECTION_CONNECTED

	func has_link() -> bool:
		return false


var _lobby: LobbySetup


func after_test() -> void:
	NetworkManager.disconnect_game() # closes a room a test really opened
	_lobby.restore()


func test_a_joiner_leaving_reads_as_a_disconnect(path: String, mode: int, _test_parameters := [
		[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST],
		[PUBLIC, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_in_a_room(path, mode)

	NetworkManager._on_peer_disconnected(JOINER)

	assert_str(_lobby.status()).is_equal(tr("STR_LAN_OPPONENT_DISCONNECTED") + "\n" + _waiting_text(path))
	assert_bool(_locked(path)).is_true()
	assert_bool(NetworkManager.version_verified).is_false()


## One whose version never came may run a build that can't send it.
func test_a_joiner_whose_version_never_agreed_reads_as_a_different_version(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST],
		[PUBLIC, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_in_a_room(path, mode)
	NetworkManager.version_verified = false

	NetworkManager._on_peer_disconnected(JOINER)

	assert_str(_lobby.status()).is_equal(tr("STR_LAN_OPPONENT_DIFFERENT_VERSION_FMT")
			% NetworkManager.GAME_VERSION + "\n" + _waiting_text(path))
	assert_bool(_locked(path)).is_true()


## A mismatch closes the room: the lobby opens and keeps saying so.
func test_a_version_mismatch_still_says_so(path: String, mode: int, _test_parameters := [
		[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST],
		[PUBLIC, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_in_a_room(path, mode)

	NetworkManager._rpc_exchange_version("0.0.1")
	NetworkManager._on_peer_disconnected(JOINER)

	assert_str(_lobby.status()).is_equal(tr("STR_LAN_VERSION_MISMATCH_FMT") % [NetworkManager.GAME_VERSION, "0.0.1"])
	assert_bool(_locked(path)).is_false()


## The next joiner's status replaces who left, and it does not come back with
## the refreshes that follow.
func test_the_next_joiner_replaces_the_message(path: String, mode: int, _test_parameters := [
		[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST],
		[PUBLIC, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_in_a_room(path, mode)
	NetworkManager._on_peer_disconnected(JOINER)
	_lobby.decks.changed.emit()
	assert_str(_lobby.status()).starts_with(tr("STR_LAN_OPPONENT_DISCONNECTED"))

	NetworkManager.opponent_connected = true
	NetworkManager.version_verified = true
	NetworkManager.player_connected.emit(JOINER)

	assert_str(_lobby.status()).is_equal(tr("STR_PUBLIC_OPPONENT_CONNECTED_STARTING") if path == PUBLIC
			else tr("STR_LAN_OPPONENT_CONNECTED_HOST"))
	NetworkManager.opponent_connected = false
	_lobby.decks.changed.emit()
	assert_str(_lobby.status()).is_equal(_waiting_text(path))


## A relay room is gone with the host's own link: nobody can join it, so the
## host may open another.
func test_a_host_whose_own_link_dropped_is_out_of_the_room(path: String,
		_test_parameters := [[PRIVATE], [PUBLIC]]) -> void:
	_in_a_room(path, NetworkManager.Mode.ONLINE_HOST)
	NetworkManager.multiplayer.multiplayer_peer = DroppedRelay.new()
	if path == PRIVATE:
		_lobby.scene._show_code("ABCDEF")

	NetworkManager._on_peer_disconnected(JOINER)

	if path == PRIVATE:
		assert_str(_lobby.scene.code_label.text).is_empty()
	assert_str(_lobby.status()).is_equal(tr("STR_LAN_OPPONENT_DISCONNECTED"))
	assert_bool(_locked(path)).is_false()


## A relay client hears twice that the host is gone: from the relay, then
## from its own link closing.
func test_a_client_told_twice_keeps_the_first_message(path: String,
		_test_parameters := [[PRIVATE], [PUBLIC]]) -> void:
	_in_a_room(path, NetworkManager.Mode.ONLINE_CLIENT)

	NetworkManager._on_peer_disconnected(1)
	NetworkManager._on_server_disconnected()

	assert_str(_lobby.status()).is_equal(tr("STR_LAN_OPPONENT_DISCONNECTED"))
	assert_bool(_locked(path)).is_false()


## A real LAN room, from the Host button on: one player joins and leaves,
## another joins, and Host works on the same port after that.
func test_a_lan_room_takes_the_next_player_and_can_be_opened_again() -> void:
	_lobby = LobbySetup.new(self, LAN)
	_lobby.scene.port_edit.text = "27877"
	_lobby.scene.host_button.pressed.emit()
	var waiting := _lobby.status()
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.HOST)

	var first := await _join_as_a_bare_peer(27877)
	assert_bool(NetworkManager.opponent_connected).is_true()
	NetworkManager.version_verified = true # a bare peer sends none
	first.close()
	await _until(func() -> bool: return not NetworkManager.opponent_connected)
	assert_str(_lobby.status()).is_equal(tr("STR_LAN_OPPONENT_DISCONNECTED") + "\n" + waiting)
	assert_bool(_lobby.scene.host_button.disabled).is_true()

	var second := await _join_as_a_bare_peer(27877)
	assert_bool(NetworkManager.opponent_connected).is_true()
	assert_str(_lobby.status()).is_equal(tr("STR_LAN_OPPONENT_CONNECTED_HOST"))
	second.close()

	assert_int(NetworkManager.host_game(27877)).is_equal(OK)


## Hosting (or, for a client mode, joined to) a room with the other player in
## it, the versions agreed and the controls locked.
func _in_a_room(path: String, mode: int) -> void:
	_lobby = LobbySetup.new(self, path)
	_lobby.connect_as(mode as NetworkManager.Mode, "unrestricted" if path == PUBLIC else "")
	if path == PUBLIC:
		_lobby.scene._is_hosting = NetworkManager.is_host()
		_lobby.scene._is_joining = not NetworkManager.is_host()
		_lobby.scene._lock_lobby_controls(true)
	else:
		_lobby.scene._set_buttons_locked(true)
	if path == LAN:
		_lobby.scene._hosting_text = HOSTING


func _waiting_text(path: String) -> String:
	match path:
		LAN: return HOSTING
		PRIVATE: return tr("STR_ONLINE_SHARE_CODE")
	return tr("STR_PUBLIC_LOBBY_CREATED")


func _locked(path: String) -> bool:
	if path == PUBLIC:
		return _lobby.scene._in_room() and _lobby.scene.refresh_button.disabled
	return _lobby.scene.host_button.disabled and _lobby.scene.join_button.disabled


func _join_as_a_bare_peer(port: int) -> ENetMultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	assert_int(peer.create_client("127.0.0.1", port)).is_equal(OK)
	await _until(func() -> bool:
		peer.poll()
		return NetworkManager.opponent_connected)
	return peer


func _until(done: Callable) -> void:
	for i in 300:
		if done.call():
			return
		await get_tree().process_frame
	fail("timed out")
