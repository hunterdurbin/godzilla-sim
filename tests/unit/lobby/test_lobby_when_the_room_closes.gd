extends GdUnitTestSuite

## A relay room closes with the host's own link to the relay (its 30 minutes
## are over, the network or the relay is gone), whether or not a player is in
## it: the lobby opens again and says so
## (hunterdurbin/godzilla-sim-issue-tracker#413), and hosting a saved match from
## Extras ends the same way (hunterdurbin/godzilla-sim-issue-tracker#427), also
## when a joiner's version differs, which closes the room
## (hunterdurbin/godzilla-sim-issue-tracker#440), or no relay answers
## (hunterdurbin/godzilla-sim-issue-tracker#446).
## Hosted with the real button through a small relay in this suite.

const LobbySetup := preload("res://tests/fixtures/lobby_setup.gd")
const PRIVATE := "res://scenes/lobby/OnlineLobby.tscn"
const PUBLIC := "res://scenes/lobby/PublicLobby.tscn"
const EXTRAS := "res://scenes/menus/Extras.tscn"
const MESSAGE := "STR_ONLINE_ROOM_CLOSED"


## Lists no rooms and starts no match.
class StillLobby extends "res://scenes/lobby/public_lobby.gd":
	func _fetch_rooms() -> void:
		pass

	func _start_match() -> void:
		pass


var _lobby: LobbySetup = null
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
	if _lobby != null:
		_lobby.restore()
	_lobby = null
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
	assert_str(_lobby.status()).is_equal(tr(MESSAGE))
	assert_bool(_locked(path)).is_false()
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.SOLO)
	if path == PRIVATE:
		assert_str(_lobby.scene.code_label.text).is_empty()
		_lobby.pick(LobbySetup.LEGAL) # no room to share a code for
		assert_str(_lobby.status()).is_equal(tr(MESSAGE))


## The approved wording (hunterdurbin/godzilla-sim-issue-tracker#427).
func test_the_message(locale: String, text: String, _test_parameters := [
		["en", "Connection lost. Your room is closed."],
		["ja", "接続が失われました。ルームは閉じられました。"]]) -> void:
	assert_str(str(TranslationServer.get_translation_object(locale).get_message(MESSAGE))).is_equal(text)


## No room ever opened, so none closed.
func test_a_failed_attempt_reads_as_before(path: String, failed: String, _test_parameters := [
		[PRIVATE, "STR_ONLINE_CONNECTION_FAILED_RETRY"], [PUBLIC, "STR_PUBLIC_CONNECTION_FAILED"]]) -> void:
	_tcp.stop()
	_lobby = LobbySetup.new(self, path, StillLobby if path == PUBLIC else null)
	_lobby.pick(LobbySetup.LEGAL)
	_host_button(path).pressed.emit()
	await _until(func() -> bool: return not _locked(path))

	assert_str(_lobby.status()).is_equal(tr("STR_PUBLIC_CREATE_FAILED_FMT" if path == PUBLIC \
			else "STR_ONLINE_RELAY_FAILED_FMT") % ERR_CANT_CONNECT)
	NetworkManager.connection_failed.emit()
	assert_str(_lobby.status()).is_equal(tr(failed))
	assert_int(_heard).is_equal(0)


## Extras: the wait ends, the message says why, and the same save can be hosted
## again.
func test_hosting_a_saved_match_ends_when_the_room_closes(joined: bool, _test_parameters := [
		[false], [true]]) -> void:
	var extras: Control = auto_free((load(EXTRAS) as PackedScene).instantiate())
	add_child(extras)
	await _host_a_save(extras)
	if joined:
		_host_ws.send_text("J")
		await _until(func() -> bool: return NetworkManager.opponent_connected)

	await _close_the_link()

	await _assert_the_wait_ended(extras, tr(MESSAGE))


## The room closes with the mismatch: the wait ends with the message, and the
## same save can be hosted again.
func test_hosting_a_saved_match_ends_when_the_versions_differ() -> void:
	var extras: Control = auto_free((load(EXTRAS) as PackedScene).instantiate())
	add_child(extras)
	await _host_a_save(extras)
	_host_ws.send_text("J")
	await _until(func() -> bool: return NetworkManager.opponent_connected)

	NetworkManager._rpc_exchange_version("0.0.1")
	await _frames(3)

	assert_int(_heard).is_equal(0) # one message, not two
	await _assert_the_wait_ended(extras,
			tr("STR_LAN_VERSION_MISMATCH_FMT") % [NetworkManager.GAME_VERSION, "0.0.1"])


## No relay: the wait ends with the message, and the same save can be hosted
## again.
func test_hosting_a_saved_match_ends_when_no_relay_answers() -> void:
	var port := NetworkManager.relay_port
	_tcp.stop()
	var extras: Control = auto_free((load(EXTRAS) as PackedScene).instantiate())
	add_child(extras)
	GameSerializer.pending_load = {"mode": "solo"}
	extras._show_online_load_lobby()
	await _until(func() -> bool: return not extras._online_load_popup.visible)
	await _frames(3)

	assert_int(_tcp.listen(port, "127.0.0.1")).is_equal(OK)
	await _assert_the_wait_ended(extras, tr("STR_ONLINE_RELAY_FAILED_FMT") % ERR_CANT_CONNECT)


## Cancelled while still connecting: the attempt that ends afterwards says
## nothing either.
func test_cancelling_while_connecting_says_nothing() -> void:
	var extras: Control = auto_free((load(EXTRAS) as PackedScene).instantiate())
	add_child(extras)
	GameSerializer.pending_load = {"mode": "solo"}
	extras._show_online_load_lobby()

	extras._online_load_cancel_btn.pressed.emit()
	await get_tree().create_timer(0.3).timeout # the attempt notices

	assert_array(_open_popups(extras)).is_empty()
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.SOLO)


## Extras: the room outlives its joiner, and the status says why they are gone
## as the lobbies do (hunterdurbin/godzilla-sim-issue-tracker#414).
func test_a_joiner_leaving_a_saved_match(agreed: bool, _test_parameters := [[false], [true]]) -> void:
	var extras: Control = auto_free((load(EXTRAS) as PackedScene).instantiate())
	add_child(extras)
	await _host_a_save(extras)
	_host_ws.send_text("J")
	await _until(func() -> bool: return NetworkManager.opponent_connected)
	if agreed:
		NetworkManager._rpc_exchange_version(NetworkManager.GAME_VERSION)

	_host_ws.send_text("L")
	await _until(func() -> bool: return not NetworkManager.opponent_connected)

	assert_str(extras._online_load_status.text).is_equal(
			tr("STR_EXTRAS_OPPONENT_DISCONNECTED_WAITING") if agreed
			else tr("STR_LAN_OPPONENT_DIFFERENT_VERSION_FMT") % NetworkManager.GAME_VERSION
			+ "\n" + tr("STR_EXTRAS_SHARE_CODE"))
	assert_bool(extras._online_load_start_btn.visible).is_false()
	assert_str(extras._online_load_code_label.text).is_equal(NetworkManager.get_game_code())
	assert_array(_open_popups(extras)).has_size(1)

	_host_ws.send_text("J")
	await _until(func() -> bool: return NetworkManager.opponent_connected)
	assert_str(extras._online_load_status.text).is_equal(tr("STR_EXTRAS_OPPONENT_CONNECTED_VERIFYING"))
	extras._close_online_load_lobby()


## Cancel is the host's own way out: no message.
func test_cancelling_a_saved_match_says_nothing() -> void:
	var extras: Control = auto_free((load(EXTRAS) as PackedScene).instantiate())
	add_child(extras)
	await _host_a_save(extras)

	extras._online_load_cancel_btn.pressed.emit()
	await _frames(10)

	assert_array(_open_popups(extras)).is_empty()
	assert_int(_heard).is_equal(0)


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
	NetworkManager.enter_lobby_bot_game()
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

	assert_str(status).is_equal(tr(MESSAGE))
	assert_bool(in_room).is_false()
	assert_bool(bot_offered).is_false()
	assert_int(mode).is_equal(NetworkManager.Mode.SOLO)


## Press Host or Create and wait until the room is open.
func _host(path: String) -> void:
	_lobby = LobbySetup.new(self, path, StillLobby if path == PUBLIC else null)
	_lobby.pick(LobbySetup.LEGAL)
	_host_button(path).pressed.emit()
	await _until(func() -> bool: return NetworkManager.is_host())
	await _frames(2)
	assert_bool(_locked(path)).is_true()


func _host_button(path: String) -> Button:
	return _lobby.scene.create_button if path == PUBLIC else _lobby.scene.host_button


## Past the save list and the seat choice, which stage the save.
func _host_a_save(extras: Control) -> void:
	GameSerializer.pending_load = {"mode": "solo"}
	extras._show_online_load_lobby()
	await _until(func() -> bool: return NetworkManager.is_host())
	await _frames(2)


## Only `message` is open, and the same save can be hosted again.
func _assert_the_wait_ended(extras: Control, message: String) -> void:
	assert_array(_open_popups(extras)).has_size(1)
	assert_array(_texts(_open_popups(extras)[0])).is_equal([message])
	assert_dict(GameSerializer.pending_load).is_empty()
	assert_int(NetworkManager.mode).is_equal(NetworkManager.Mode.SOLO)

	(_open_popups(extras)[0] as PopupPanel).hide()
	_host_ws = null
	await _host_a_save(extras)
	assert_array(_open_popups(extras)).has_size(1)
	assert_array(_texts(_open_popups(extras)[0])).contains([NetworkManager.get_game_code()])
	extras._close_online_load_lobby()


func _open_popups(extras: Control) -> Array[Node]:
	return extras.get_children().filter(func(child: Node) -> bool:
		return child is PopupPanel and (child as PopupPanel).visible)


## What a popup's labels say.
func _texts(popup: Node) -> Array:
	return popup.find_children("*", "Label", true, false).map(func(label: Label) -> String: return label.text)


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
