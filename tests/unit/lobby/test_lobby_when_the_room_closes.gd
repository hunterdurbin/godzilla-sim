extends GdUnitTestSuite

## A relay room closes with the host's own link to the relay (its 30 minutes
## are over, the network or the relay is gone), whether or not a player is in
## it: the lobby opens again and says so
## (hunterdurbin/godzilla-sim-issue-tracker#413). Hosted with the real button
## through a small relay in this suite.

const LobbySetup := preload("res://tests/fixtures/lobby_setup.gd")
const PRIVATE := "res://scenes/lobby/OnlineLobby.tscn"
const PUBLIC := "res://scenes/lobby/PublicLobby.tscn"


## Lists no rooms and starts no match.
class StillLobby extends "res://scenes/lobby/public_lobby.gd":
	func _fetch_rooms() -> void:
		pass

	func _start_match() -> void:
		pass


var _lobby: LobbySetup
var _relay: Array
var _peer_before: MultiplayerPeer
var _tcp: TCPServer
var _host_ws: WebSocketPeer
var _heard: int = 0


func before_test() -> void:
	_peer_before = multiplayer.multiplayer_peer
	_relay = [NetworkManager.relay_host, NetworkManager.relay_port]
	_tcp = TCPServer.new()
	assert_int(_tcp.listen(0, "127.0.0.1")).is_equal(OK)
	NetworkManager.relay_host = "127.0.0.1"
	NetworkManager.relay_port = _tcp.get_local_port()
	_heard = 0
	NetworkManager.room_closed.connect(_count)


func after_test() -> void:
	NetworkManager.room_closed.disconnect(_count)
	NetworkManager.disconnect_game()
	_lobby.restore()
	_host_ws = null
	_tcp.stop()
	NetworkManager.relay_host = _relay[0]
	NetworkManager.relay_port = _relay[1]
	multiplayer.multiplayer_peer = _peer_before


## `heard_first`: what the relay said before the link closed. "L" is its word that
## the joiner left, read while the link is still open.
func test_the_lobby_opens_when_the_room_closes(path: String, heard_first: Array, _test_parameters := [
		[PRIVATE, []], [PRIVATE, ["J"]], [PRIVATE, ["J", "L"]],
		[PUBLIC, []], [PUBLIC, ["J"]], [PUBLIC, ["J", "L"]]]) -> void:
	await _host(path)
	for word: String in heard_first:
		_host_ws.send_text(word)
		await _until(func() -> bool: return NetworkManager.opponent_connected == (word == "J"))
		assert_bool(_locked(path)).is_true()

	await _close_the_link()

	assert_int(_heard).is_equal(1)
	assert_str(_lobby.status()).is_equal(tr("STR_PUBLIC_CONNECTION_FAILED"))
	assert_bool(_locked(path)).is_false()
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.SOLO)
	if path == PRIVATE:
		assert_str(_lobby.scene.code_label.text).is_empty()
		_lobby.pick(LobbySetup.LEGAL) # no room to share a code for
		assert_str(_lobby.status()).is_equal(tr("STR_PUBLIC_CONNECTION_FAILED"))


## The host's own way out is no closed room.
func test_a_host_that_leaves_hears_nothing() -> void:
	await _host(PRIVATE)

	NetworkManager.disconnect_game()
	await _frames(10)

	assert_int(_heard).is_equal(0)


## From the start on, the board handles a lost connection (ReconnectController).
func test_a_host_in_a_match_keeps_its_session() -> void:
	await _host(PRIVATE)
	NetworkManager._match_started = true

	await _close_the_link()

	assert_int(_heard).is_equal(0)
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.ONLINE_HOST)


## Closed during the bot game, which nothing interrupts: the lobby says so
## when the host is back.
func test_a_room_closed_during_a_bot_game() -> void:
	await _host(PUBLIC)
	NetworkManager.enter_lobby_bot_game(BotConfig.Difficulty.NORMAL)
	_lobby.scene.queue_free()
	await _close_the_link()
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.SOLO_BOT)
	NetworkManager.exit_lobby_bot_game()

	var back := LobbySetup.new(self, PUBLIC, StillLobby)
	var status := back.status()
	var in_room: bool = back.scene._in_room()
	var bot_offered: bool = back.scene.play_bot_button.visible
	var mode := NetworkManager.mode
	back.restore()
	_lobby.scene = Control.new() # its own is gone
	add_child(_lobby.scene)

	assert_str(status).is_equal(tr("STR_PUBLIC_CONNECTION_FAILED"))
	assert_bool(in_room).is_false()
	assert_bool(bot_offered).is_false()
	assert_int(mode).is_equal(NetworkManager.Mode.SOLO)


## Press Host or Create and wait until the room is open.
func _host(path: String) -> void:
	_lobby = LobbySetup.new(self, path, StillLobby if path == PUBLIC else null)
	_lobby.pick(LobbySetup.LEGAL)
	(_lobby.scene.create_button if path == PUBLIC else _lobby.scene.host_button).pressed.emit()
	await _until(func() -> bool: return NetworkManager.is_host())
	await _frames(2)
	assert_bool(_locked(path)).is_true()


func _close_the_link() -> void:
	_host_ws.close()
	await _until(func() -> bool:
		return multiplayer.multiplayer_peer == null or multiplayer.multiplayer_peer.get_connection_status() \
				!= MultiplayerPeer.CONNECTION_CONNECTED or not multiplayer.multiplayer_peer is RelayMultiplayerPeer)
	await _frames(3)


func _locked(path: String) -> bool:
	return _lobby.scene._in_room() if path == PUBLIC else _lobby.scene.host_button.disabled


func _count() -> void:
	_heard += 1


func _frames(count: int) -> void:
	for i in count:
		_poll_relay()
		await get_tree().process_frame


func _until(done: Callable) -> void:
	for i in 600:
		_poll_relay()
		if done.call():
			return
		await get_tree().process_frame
	fail("timed out")


func _poll_relay() -> void:
	if _host_ws == null and _tcp.is_connection_available():
		_host_ws = WebSocketPeer.new()
		_host_ws.accept_stream(_tcp.take_connection())
	if _host_ws != null:
		_host_ws.poll()
