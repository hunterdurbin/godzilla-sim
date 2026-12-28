extends GdUnitTestSuite

## LAN and private (code) lobbies start a match only once both decks are legal
## under the deck-building rules
## (hunterdurbin/godzilla-sim-issue-tracker#383). The two scenes share the
## host-client flow, so every test runs on both.

const Decks := preload("res://tests/fixtures/deck_payloads.gd")
const LobbySetup := preload("res://tests/fixtures/lobby_setup.gd")
const LEGAL := LobbySetup.LEGAL
const SMALL := LobbySetup.SMALL
const LAN := "res://scenes/lobby/LanLobby.tscn"
const PRIVATE := "res://scenes/lobby/OnlineLobby.tscn"

var _lobby: LobbySetup


func after_test() -> void:
	_lobby.restore()


func test_the_host_can_start_with_two_legal_decks(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_host(path, mode)

	_receive(Decks.legal("Theirs"))

	assert_bool(_lobby.scene.start_button.visible).is_true()
	assert_str(_lobby.status()).is_equal(tr("STR_LAN_OPPONENT_DECK_READY"))
	assert_str(DecklistManager.get_player_deck_name(1)).is_equal("Theirs")
	assert_array(_lobby.decks.sent.back()).is_equal(["client", DeckCheck.State.LEGAL, DeckCheck.State.LEGAL])


func test_a_refused_opponents_deck_replaces_the_accepted_one(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_host(path, mode)
	_receive(Decks.legal())

	_receive(Decks.split(10, -6))

	assert_bool(_lobby.scene.start_button.visible).is_false()
	assert_bool(DecklistManager.has_player_deck(1)).is_false()
	assert_str(_lobby.status()).is_equal(tr("STR_LOBBY_OPPONENT_DECK_REFUSED"))
	assert_array(_lobby.decks.sent.back()).is_equal(["client", DeckCheck.State.NOT_LEGAL, DeckCheck.State.LEGAL])

	_receive(Decks.legal("Fixed"))

	assert_bool(_lobby.scene.start_button.visible).is_true()
	assert_str(DecklistManager.get_player_deck_name(1)).is_equal("Fixed")


func test_malformed_deck_data_is_refused(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_host(path, mode)
	for text: String in ["", "not json", "[]", "null", "7", "{\"monster\": 3, \"main\": \"x\"}",
			"{\"monster\": [1], \"main\": [null]}", JSON.stringify(Decks.with_quantity("4")),
			JSON.stringify(Decks.with_quantity(1.5)),
			JSON.stringify(Decks.with_entries("main", DeckCheck.MAX_ENTRIES + 1, 1)),
			JSON.stringify(Decks.with_entries("main", 2, DeckCheck.MAX_QUANTITY))]:
		_lobby.decks._rpc_send_deck_data(text)

		assert_bool(_lobby.scene.start_button.visible).override_failure_message(text).is_false()
		assert_array(_lobby.decks.sent.back()).is_equal(
				["client", DeckCheck.State.UNREADABLE, DeckCheck.State.LEGAL])


## The host's own deck follows the same rule, and the client hears only that
## it isn't legal.
func test_the_hosts_own_deck_that_is_not_legal_hides_start(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_host(path, mode)
	_receive(Decks.legal())

	_lobby.pick(SMALL)

	assert_bool(_lobby.scene.start_button.visible).is_false()
	assert_bool(DecklistManager.has_player_deck(0)).is_false()
	assert_str(_lobby.status()).is_equal(_own_problem())
	assert_array(_lobby.decks.sent.back()).is_equal(["client", DeckCheck.State.LEGAL, DeckCheck.State.NOT_LEGAL])

	_lobby.pick(LEGAL)

	assert_bool(_lobby.scene.start_button.visible).is_true()


## Start is checked again when pressed.
func test_a_start_press_without_two_legal_decks_does_nothing(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_host(path, mode)
	var starts: Array = [0]
	var count := func() -> void: starts[0] += 1
	NetworkManager.game_starting.connect(count)

	_lobby.scene.start_button.pressed.emit()

	NetworkManager.game_starting.disconnect(count)
	assert_int(starts[0]).is_equal(0)


func test_a_player_who_leaves_takes_their_deck_with_them(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_host(path, mode)
	_receive(Decks.legal())

	_lobby.scene._on_player_disconnected(2)
	_lobby.scene._on_player_connected(3)

	assert_bool(_lobby.scene.start_button.visible).is_false()
	assert_bool(DecklistManager.has_player_deck(1)).is_false()


## The room outlives its joiner: Host and Join stay locked for the next one,
## so they can't replace the connection.
func test_the_next_player_to_join_finds_the_lobby_locked(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_host(path, mode)
	NetworkManager.opponent_connected = false
	_lobby.scene._on_player_disconnected(2)
	assert_array(_locks()).not_contains([false])

	NetworkManager.opponent_connected = true
	_lobby.scene._on_player_connected(3)
	_receive(Decks.too_small())
	assert_array(_locks()).not_contains([false])
	assert_bool(_lobby.scene.start_button.visible).is_false()

	_receive(Decks.legal())
	assert_bool(_lobby.scene.start_button.visible).is_true()

	NetworkManager.opponent_connected = false
	_lobby.scene._on_player_disconnected(3)
	assert_array(_locks()).not_contains([false])
	assert_bool(_lobby.scene.start_button.visible).is_false()


func test_a_clients_legal_deck_is_sent(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.CLIENT], [PRIVATE, NetworkManager.Mode.ONLINE_CLIENT]]) -> void:
	_join(path, mode)

	_lobby.pick(LEGAL)

	assert_array(_lobby.decks.sent).has_size(1)
	assert_str(_lobby.decks.sent[0][0]).is_equal("host")
	assert_int(DeckCheck.from_json("", _lobby.decks.sent[0][1]).state).is_equal(DeckCheck.State.LEGAL)
	assert_str(_lobby.status()).is_equal(tr("STR_LAN_DECK_SENT_FMT") % LEGAL)
	assert_str(DecklistManager.get_player_deck_name(1)).is_equal(LEGAL)


## The reason and the deck stay on its owner's machine: the message is empty.
func test_a_clients_refused_deck_never_leaves_its_machine(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.CLIENT], [PRIVATE, NetworkManager.Mode.ONLINE_CLIENT]]) -> void:
	_join(path, mode)

	_lobby.pick(SMALL)

	assert_array(_lobby.decks.sent).is_equal([["host", "{}"]])
	assert_str(_lobby.status()).is_equal(_own_problem())
	assert_bool(DecklistManager.has_player_deck(1)).is_false()

	_lobby.pick(LEGAL)

	assert_str(_lobby.status()).is_equal(tr("STR_LAN_DECK_SENT_FMT") % LEGAL)


func test_a_client_hears_that_the_hosts_deck_is_not_legal(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.CLIENT], [PRIVATE, NetworkManager.Mode.ONLINE_CLIENT]]) -> void:
	_join(path, mode)
	_lobby.pick(LEGAL)

	_lobby.decks._rpc_deck_states(DeckCheck.State.LEGAL, DeckCheck.State.NOT_LEGAL)
	assert_str(_lobby.status()).is_equal(tr("STR_LOBBY_OPPONENT_DECK_REFUSED"))

	_lobby.decks._rpc_deck_states(DeckCheck.State.LEGAL, DeckCheck.State.LEGAL)
	assert_str(_lobby.status()).is_equal(tr("STR_LAN_DECK_SENT_FMT") % LEGAL)


func test_a_client_is_told_when_the_host_refuses_its_deck(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.CLIENT], [PRIVATE, NetworkManager.Mode.ONLINE_CLIENT]]) -> void:
	_join(path, mode)
	_lobby.pick(LEGAL)

	_lobby.decks._rpc_deck_states(DeckCheck.State.UNREADABLE, DeckCheck.State.LEGAL)

	assert_str(_lobby.status()).is_equal(tr("STR_LOBBY_DECK_UNREADABLE"))


## A host resuming a saved match has no LobbyDecks: it never answers, and the
## client's deck is not refused.
func test_a_client_of_a_resumed_match_is_not_refused(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.CLIENT], [PRIVATE, NetworkManager.Mode.ONLINE_CLIENT]]) -> void:
	_lobby = LobbySetup.new(self, path)
	_lobby.connect_as(mode)

	_lobby.pick(SMALL)

	assert_str(_lobby.status()).is_equal(tr("STR_LAN_DECK_SENT_FMT") % SMALL)


## Every way out of a room ends with Host and Join usable and no Start. A
## host whose joiner left is still in its room
## (test_lobby_after_a_joiner_leaves.gd).
func test_every_way_out_of_a_room_opens_the_lobby(path: String, mode: int, way: String, _test_parameters := [
		[LAN, NetworkManager.Mode.CLIENT, "left"],
		[LAN, NetworkManager.Mode.HOST, "mismatch"], [LAN, NetworkManager.Mode.CLIENT, "mismatch"],
		[LAN, NetworkManager.Mode.CLIENT, "failed"],
		[PRIVATE, NetworkManager.Mode.ONLINE_CLIENT, "left"],
		[PRIVATE, NetworkManager.Mode.ONLINE_HOST, "mismatch"],
		[PRIVATE, NetworkManager.Mode.ONLINE_CLIENT, "mismatch"],
		[PRIVATE, NetworkManager.Mode.ONLINE_CLIENT, "failed"]]) -> void:
	_in_a_ready_room(path, mode)

	var message := _leave_by(way)

	_assert_lobby_open(message)
	assert_int(_lobby.decks.opponent_state()).is_equal(DeckCheck.State.NONE)


func test_a_mismatch_message_outlives_the_disconnect_that_follows(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_in_a_ready_room(path, mode)
	var message := _leave_by("mismatch")

	_leave_by("left")

	_assert_lobby_open(message)


func test_a_mismatch_is_forgotten_when_hosting_or_joining_again(path: String, mode: int, _test_parameters := [
		[LAN, NetworkManager.Mode.HOST], [LAN, NetworkManager.Mode.CLIENT],
		[PRIVATE, NetworkManager.Mode.ONLINE_HOST], [PRIVATE, NetworkManager.Mode.ONLINE_CLIENT]]) -> void:
	_in_a_ready_room(path, mode)
	_leave_by("mismatch")
	_leave_by("left")

	_lobby.scene._set_buttons_locked(true) # as Host and Join do
	_lobby.connect_as(mode as NetworkManager.Mode)
	_lobby.scene._on_player_connected(3)

	var message := _leave_by("left")
	assert_str(_lobby.status()).starts_with(message)


## The same through the real Host button.
func test_hosting_again_after_a_mismatch_with_the_button() -> void:
	_in_a_ready_room(LAN, NetworkManager.Mode.HOST)
	_leave_by("mismatch")
	_leave_by("left")
	_lobby.scene.port_edit.text = "0" # any free port

	_lobby.scene.host_button.pressed.emit()
	assert_array(_locks()).not_contains([false])
	_lobby.connect_as(NetworkManager.Mode.HOST)
	_lobby.scene._on_player_connected(3)
	var message := _leave_by("left")
	var shown := _lobby.status()
	NetworkManager.disconnect_game()

	assert_str(shown).is_equal(message + "\n" + _lobby.scene._hosting_text)


## A closed room's code is not offered for sharing; one whose joiner left is.
func test_the_code_is_shown_while_its_room_is_open() -> void:
	_in_a_ready_room(PRIVATE, NetworkManager.Mode.ONLINE_HOST)
	_lobby.scene.code_label.text = "ABCD"
	_lobby.scene.copy_button.visible = true

	_leave_by("left")
	assert_str(_lobby.scene.code_label.text).is_equal("ABCD")
	assert_bool(_lobby.scene.copy_button.visible).is_true()

	_leave_by("mismatch")
	assert_str(_lobby.scene.code_label.text).is_empty()
	assert_bool(_lobby.scene.copy_button.visible).is_false()


## What happened while the join was still being set up is not overwritten.
func test_a_finished_join_keeps_a_newer_message() -> void:
	_in_a_ready_room(PRIVATE, NetworkManager.Mode.ONLINE_CLIENT)
	_lobby.pick(SMALL)
	_lobby.scene._on_join_finished(OK)
	assert_str(_lobby.status()).is_equal(_own_problem())

	var message := _leave_by("mismatch")
	_lobby.scene._on_join_finished(ERR_CANT_CONNECT)
	_assert_lobby_open(message)

	_lobby.scene.status_label.text = tr("STR_ONLINE_CONNECTING_RELAY")
	_lobby.scene._on_join_finished(ERR_CANT_CONNECT)
	_assert_lobby_open(tr("STR_ONLINE_CONNECT_FAILED_FMT") % ERR_CANT_CONNECT)


## LAN and private matches have no format: a card a format bans is fine.
func test_no_format_means_no_ban_list(path: String, mode: int,
		_test_parameters := [[LAN, NetworkManager.Mode.HOST], [PRIVATE, NetworkManager.Mode.ONLINE_HOST]]) -> void:
	_host(path, mode)
	var restricted := Decks.legal()
	assert_array(FormatValidator.validate("bulkzilla", restricted["monster"], restricted["main"])).is_not_empty()

	_receive(restricted)

	assert_bool(_lobby.scene.start_button.visible).is_true()


## The first pick goes out as soon as the client is connected, before the
## host's word on the format: one left by an earlier room doesn't judge it.
func test_an_earlier_rooms_format_does_not_judge_the_deck(path: String, button: String, _test_parameters := [
		[LAN, "host_button"], [LAN, "join_button"], [PRIVATE, "join_button"]]) -> void:
	var relay := [NetworkManager.relay_host, NetworkManager.relay_port]
	NetworkManager.relay_host = "127.0.0.1"
	NetworkManager.relay_port = 1 # closed
	_lobby = LobbySetup.new(self, path)
	_lobby.scene.deck_select.select_deck(LEGAL)
	if path == LAN:
		_lobby.scene.port_edit.text = "0" # any free port
		_lobby.scene.ip_edit.text = "127.0.0.1"
		_lobby.scene.join_port_edit.text = "1"
	else:
		_lobby.scene.code_edit.text = "ROOM"
	NetworkManager.format = "bulkzilla" # restricts a card of this deck
	NetworkManager.is_public_room = true

	(_lobby.scene.get(button) as Button).pressed.emit()
	NetworkManager.opponent_connected = true
	_lobby.scene._on_player_connected(2)
	var state: DeckCheck.State = _lobby.decks.own_state()
	NetworkManager.disconnect_game()
	await get_tree().create_timer(0.3).timeout # the relay join notices
	NetworkManager.relay_host = relay[0]
	NetworkManager.relay_port = relay[1]

	assert_int(state).is_equal(DeckCheck.State.LEGAL)


## While the host waits, the refusal goes under the line the joiner needs.
func test_a_waiting_host_keeps_seeing_where_to_join() -> void:
	_lobby = LobbySetup.new(self, LAN)
	_lobby.connect_as(NetworkManager.Mode.HOST)
	NetworkManager.opponent_connected = false
	_lobby.scene._hosting_text = "Hosting here"

	_lobby.pick(SMALL)

	assert_str(_lobby.status()).is_equal("Hosting here\n" + _own_problem())


## A host with a legal deck and a player connected.
func _host(path: String, mode: int) -> void:
	_lobby = LobbySetup.new(self, path)
	_lobby.connect_as(mode as NetworkManager.Mode)
	_lobby.scene._set_buttons_locked(true)
	_lobby.scene._on_player_connected(2)
	_lobby.pick(LEGAL)


## A client whose host has announced itself.
func _join(path: String, mode: int) -> void:
	_lobby = LobbySetup.new(self, path)
	_lobby.connect_as(mode as NetworkManager.Mode)
	_lobby.decks._rpc_deck_states(DeckCheck.State.NONE, DeckCheck.State.LEGAL)


## Connected, controls locked, both decks legal.
func _in_a_ready_room(path: String, mode: int) -> void:
	if mode in [NetworkManager.Mode.HOST, NetworkManager.Mode.ONLINE_HOST]:
		_host(path, mode)
		_receive(Decks.legal())
	else:
		_join(path, mode)
		_lobby.pick(LEGAL)
		_lobby.scene._set_buttons_locked(true)


## Take one way out of the room; returns the message it shows.
func _leave_by(way: String) -> String:
	var scene := _lobby.scene
	match way:
		"left":
			NetworkManager.opponent_connected = false
			scene._on_player_disconnected(2)
			return tr("STR_LAN_OPPONENT_DISCONNECTED")
		"mismatch":
			scene._on_version_mismatch("1", "2")
			return tr("STR_LAN_VERSION_MISMATCH_FMT") % ["1", "2"]
		"failed":
			scene._on_connection_failed()
			return tr("STR_LAN_CONNECTION_FAILED_RETRY") if "ip_edit" in scene \
					else tr("STR_ONLINE_CONNECTION_FAILED_RETRY")
	fail("no such way out: %s" % way)
	return ""


func _assert_lobby_open(message: String) -> void:
	assert_str(_lobby.status()).is_equal(message)
	assert_array(_locks()).not_contains([true])
	assert_bool(_lobby.scene.start_button.visible).is_false()


func _receive(payload: Dictionary) -> void:
	_lobby.decks._rpc_send_deck_data(JSON.stringify(payload))


func _own_problem() -> String:
	var small := DecklistManager.load_decklist(SMALL)
	return tr("STR_LOBBY_DECK_REFUSED_FMT") % FormatValidator.validate("", small["monster"], small["main"])[0]


## Whether each of Host, Join and their fields is locked.
func _locks() -> Array:
	var scene := _lobby.scene
	var locks: Array = [scene.host_button.disabled, scene.join_button.disabled]
	for field: String in ["ip_edit", "join_port_edit", "port_edit", "code_edit"]:
		if field in scene:
			locks.append(not (scene.get(field) as LineEdit).editable)
	return locks
