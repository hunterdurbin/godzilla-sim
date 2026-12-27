extends GdUnitTestSuite

## A room's format is the room's own: entering one never takes over the format
## an earlier room or a failed reconnect had
## (hunterdurbin/godzilla-sim-issue-tracker#383). The relay and the dedicated
## server are pointed at a closed local port, so joining fails at once.

const EARLIER := "bulkzilla"

var _hosts: Array
var _session: Array


func before_test() -> void:
	_hosts = [NetworkManager.relay_host, NetworkManager.relay_port,
			NetworkManager.server_host, NetworkManager.server_port]
	NetworkManager.relay_host = "127.0.0.1"
	NetworkManager.relay_port = 1
	NetworkManager.server_host = "127.0.0.1"
	NetworkManager.server_port = 1
	_session = [GameSettings.reconnect_room_code, GameSettings.reconnect_timestamp_sec,
			GameSettings.reconnect_is_host, GameSettings.reconnect_format,
			GameSettings.reconnect_is_public, GameSettings.reconnect_token]


func after_test() -> void:
	NetworkManager.disconnect_game()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new() # as before any game
	NetworkManager.relay_host = _hosts[0]
	NetworkManager.relay_port = _hosts[1]
	NetworkManager.server_host = _hosts[2]
	NetworkManager.server_port = _hosts[3]
	GameSettings.reconnect_room_code = _session[0]
	GameSettings.reconnect_timestamp_sec = _session[1]
	GameSettings.reconnect_is_host = _session[2]
	GameSettings.reconnect_format = _session[3]
	GameSettings.reconnect_is_public = _session[4]
	GameSettings.reconnect_token = _session[5]


func test_a_lan_room_has_no_format() -> void:
	_leave_behind_a_format()
	assert_int(NetworkManager.host_game(0)).is_equal(OK)
	_assert_format("", false)
	NetworkManager.disconnect_game()

	_leave_behind_a_format()
	assert_int(NetworkManager.join_game("127.0.0.1", 1)).is_equal(OK)
	_assert_format("", false)


func test_a_private_relay_room_has_no_format() -> void:
	_leave_behind_a_format()
	@warning_ignore("missing_await")
	NetworkManager.host_online()
	_assert_format("", false)
	await _attempt_over()

	_leave_behind_a_format()
	@warning_ignore("missing_await")
	NetworkManager.join_online("ROOM")
	_assert_format("", false)
	await _attempt_over()


func test_a_failed_join_forgets_the_format_it_was_given() -> void:
	@warning_ignore("missing_await")
	NetworkManager.join_online("ROOM", EARLIER, true)
	_assert_format(EARLIER, true)

	await _attempt_over()

	_assert_format("", false)


## The main menu's Reconnect: every try has the saved match's format, and a
## failed one leaves none for the next game. `token`: a dedicated server's
## seat, "" for the relay.
func test_a_retried_reconnect_has_its_format_again(token: String,
		_test_parameters := [[""], ["seat"]]) -> void:
	GameSettings.reconnect_room_code = "ROOM"
	GameSettings.reconnect_timestamp_sec = int(Time.get_unix_time_from_system())
	GameSettings.reconnect_is_host = false
	GameSettings.reconnect_format = EARLIER
	GameSettings.reconnect_is_public = true
	GameSettings.reconnect_token = token
	var menu: Control = auto_free(load("res://scenes/menus/MainMenu.tscn").instantiate())
	add_child(menu)
	var button := _button(menu, tr("STR_MENU_RECONNECT"))

	for attempt in 2:
		button.pressed.emit()
		_assert_format(EARLIER, true)
		for i in 100:
			if not button.disabled:
				break
			await get_tree().create_timer(0.05).timeout
		_assert_format("", false)
		assert_str(button.text).is_equal(tr("STR_MENU_RETRY"))


func _leave_behind_a_format() -> void:
	NetworkManager.format = EARLIER
	NetworkManager.is_public_room = true


func _assert_format(format: String, is_public: bool) -> void:
	assert_str(NetworkManager.format).is_equal(format)
	assert_bool(NetworkManager.is_public_room).is_equal(is_public)


## The relay attempt has failed and its caller has gone on.
func _attempt_over() -> void:
	for i in 100:
		if multiplayer.multiplayer_peer is not RelayMultiplayerPeer:
			break
		await get_tree().create_timer(0.05).timeout
	assert_bool(multiplayer.multiplayer_peer is RelayMultiplayerPeer).is_false()
	await get_tree().process_frame


func _button(root: Node, text: String) -> Button:
	for button: Button in root.find_children("*", "Button", true, false):
		if button.text == text:
			return button
	fail("no button '%s'" % text)
	return null
