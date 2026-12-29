extends GdUnitTestSuite

## The public lobby starts the match by itself once both decks are legal in
## the room's format; a refused deck opens its owner's pick again in the same
## room (hunterdurbin/godzilla-sim-issue-tracker#383).

const Decks := preload("res://tests/fixtures/deck_payloads.gd")
const LobbySetup := preload("res://tests/fixtures/lobby_setup.gd")
const LEGAL := LobbySetup.LEGAL
const SMALL := LobbySetup.SMALL
const PATH := "res://scenes/lobby/PublicLobby.tscn"


## Counts the match starts and the room list requests, and lists no rooms.
class StillLobby extends "res://scenes/lobby/public_lobby.gd":
	var starts: int = 0
	var room_fetches: int = 0

	func _start_match() -> void:
		starts += 1

	func _fetch_rooms() -> void:
		room_fetches += 1


var _lobby: LobbySetup


func before_test() -> void:
	_lobby = LobbySetup.new(self, PATH, StillLobby)


func after_test() -> void:
	_lobby.restore()


func test_the_match_starts_once_both_decks_are_legal() -> void:
	_host()
	assert_int(_starts()).is_equal(0)

	_receive(Decks.legal())

	assert_int(_starts()).is_equal(1)
	assert_str(_lobby.status()).is_equal(tr("STR_PUBLIC_STARTING_GAME"))


func test_an_opponents_refused_deck_starts_nothing_until_corrected() -> void:
	_host()

	_receive(Decks.too_small())
	assert_int(_starts()).is_equal(0)
	assert_str(_lobby.status()).is_equal(tr("STR_LOBBY_OPPONENT_DECK_REFUSED"))
	assert_bool(_picker_locked()).is_true()

	_receive(Decks.legal())
	assert_int(_starts()).is_equal(1)


## Accepted while the versions are still being compared, then replaced.
func test_auto_start_cannot_use_the_deck_a_refused_one_replaced() -> void:
	_host()
	NetworkManager.version_verified = false
	_receive(Decks.legal())
	_receive(Decks.with_quantity(-1))
	NetworkManager.version_verified = true

	NetworkManager.version_verified_ok.emit()

	assert_int(_starts()).is_equal(0)


## The relay keeps a room open after its joiner leaves, in the format and
## with the deck it had: the next one finds the lobby as the first did.
func test_the_next_player_to_join_starts_a_match() -> void:
	_host()
	_opponent_leaves()
	assert_bool(_controls_locked()).is_true()
	assert_bool(_picker_locked()).is_true()
	assert_bool(_bot_button().visible).is_true()
	assert_bool(_bot_button().disabled).is_false()
	assert_bool(_lobby.scene.queue_timer_label.visible).is_true()

	_opponent_joins()
	assert_bool(_controls_locked()).is_true()
	assert_bool(_picker_locked()).is_true()
	assert_bool(_bot_button().visible).is_true()
	assert_bool(_bot_button().disabled).is_true()
	assert_bool(_lobby.scene.queue_timer_label.visible).is_true()
	assert_int(_starts()).is_equal(0)

	_receive(Decks.too_small())
	assert_str(_lobby.status()).is_equal(tr("STR_LOBBY_OPPONENT_DECK_REFUSED"))
	assert_bool(_controls_locked()).is_true()

	_receive(Decks.legal())
	assert_int(_starts()).is_equal(1)
	assert_str(DecklistManager.get_player_deck_name(0)).is_equal(LEGAL)


## What was open closes with the lock, so the lobby shows the deck and format
## in use.
func test_entering_a_room_closes_the_open_deck_list_and_formats() -> void:
	_lobby.pick(LEGAL)
	var picker: DeckListView = _lobby.scene.deck_select
	picker._on_picker_pressed()
	var list: Control = picker._active_overlay
	var formats: PopupMenu = _lobby.scene.mode_dropdown.get_popup()
	_lobby.scene.mode_dropdown.show_popup()
	assert_bool(formats.visible).is_true()

	_lobby.scene._lock_lobby_controls(true)

	assert_bool(list.is_queued_for_deletion()).is_true()
	assert_object(picker._active_overlay).is_null()
	assert_bool(formats.visible).is_false()
	assert_str(picker.current_selection).is_equal(LEGAL)


## A corrected pick locks the picker again while its list is still closing.
func test_a_pick_in_the_open_list_that_locks_the_picker_closes_it_once() -> void:
	_host("unrestricted", SMALL)
	var picker: DeckListView = _lobby.scene.deck_select
	_lobby.scene._refresh_room()
	assert_bool(_picker_locked()).is_false()
	picker._on_picker_pressed()
	var overlay: Control = picker._active_overlay
	var list: DeckListView = overlay.find_children("*", "VBoxContainer", true, false) \
			.filter(func(n: Node) -> bool: return n is DeckListView)[0]

	_lobby.scene._refresh_room() # still refused: the list stays
	assert_object(picker._active_overlay).is_same(overlay)
	list._on_row_selected(LEGAL)

	assert_bool(_picker_locked()).is_true()
	assert_object(picker._active_overlay).is_null()
	await await_idle_frame()
	assert_bool(is_instance_valid(overlay)).is_false()
	assert_str(picker.current_selection).is_equal(LEGAL)
	assert_int(_lobby.decks.own_state()).is_equal(DeckCheck.State.LEGAL)


func test_when_the_next_player_leaves_the_host_waits_again() -> void:
	_host()
	_opponent_leaves()
	_opponent_joins()

	_opponent_leaves()

	_assert_waiting(tr("STR_LAN_OPPONENT_DISCONNECTED"))


## A replacement picked in the room counts once the lobby opens.
func test_leaving_opens_the_lobby_for_the_deck_now_shown(shown: String, usable: bool,
		_test_parameters := [[LEGAL, true], [SMALL, false]]) -> void:
	_host("unrestricted", SMALL if usable else LEGAL)
	if usable:
		_lobby.scene._refresh_room() # refused: the pick opens
		_lobby.pick(shown)
	else:
		LobbySetup.save(LEGAL, Decks.too_small()) # edited since

	_leave_by("mismatch")

	assert_bool(_picker_locked()).is_false()
	assert_bool(_lobby.scene.create_button.disabled).is_equal(not usable)


## Every way out of a room ends in the same open lobby, with its own message.
## A host whose joiner left is still in its room (_assert_waiting).
func test_every_way_out_of_a_room_opens_the_lobby(way: String, hosting: bool, _test_parameters := [
		["left", false], ["mismatch", true], ["mismatch", false], ["declined", false],
		["failed", false], ["join failed", false], ["create failed", true], ["server error", true]]) -> void:
	if hosting:
		_host()
	else:
		_join(LEGAL)
	_lobby.scene._start_queue_timer()

	var expected := _leave_by(way)

	_assert_lobby_open(expected)
	# Nothing of that room's decks is left for the next one.
	assert_int(_lobby.decks.opponent_state()).is_equal(DeckCheck.State.NONE)
	assert_bool(_lobby.decks.own_refused()).is_false()


## The connection closes right after a mismatch: its message stays.
func test_a_mismatch_message_outlives_the_disconnect_that_follows() -> void:
	_host()
	var message := _leave_by("mismatch")

	_opponent_leaves()

	_assert_lobby_open(message)


func test_a_mismatch_is_forgotten_when_hosting_or_joining_again(hosting: bool,
		_test_parameters := [[true], [false]]) -> void:
	_host()
	_leave_by("mismatch")
	_opponent_leaves()

	_lobby.scene._lock_lobby_controls(true) # as Create and Join do first
	if hosting:
		_host()
	else:
		_join(LEGAL)
	_opponent_leaves()

	if hosting:
		_assert_waiting(tr("STR_LAN_OPPONENT_DISCONNECTED"))
	else:
		_assert_lobby_open(tr("STR_LAN_OPPONENT_DISCONNECTED"))
	assert_bool(_bot_button().disabled).is_false()


## What happened while the join was still being set up is not overwritten.
func test_a_finished_join_keeps_a_newer_message() -> void:
	_join(LEGAL)
	_lobby.scene.status_label.text = tr("STR_PUBLIC_JOINING_FMT") % "ROOM"
	_lobby.scene._on_join_finished(tr("STR_PUBLIC_JOINING_FMT") % "ROOM", OK)
	assert_str(_lobby.status()).is_equal(tr("STR_ONLINE_CONNECTING_HOST"))

	var message := _leave_by("mismatch")
	var fetches: int = _lobby.scene.room_fetches
	_lobby.scene._on_join_finished(tr("STR_PUBLIC_JOINING_FMT") % "ROOM", ERR_CANT_CONNECT)
	_assert_lobby_open(message)
	# A new room list would replace the message with its own.
	assert_int(_lobby.scene.room_fetches).is_equal(fetches)


## The room list may arrive once the player is in a room.
func test_a_room_list_that_arrives_in_a_room_unlocks_nothing() -> void:
	_host()

	_lobby.scene._show_rooms([{"code": "ABCD", "name": "P", "mode": "unrestricted"}])

	assert_bool(_controls_locked()).is_true()
	var join: Button = _lobby.scene.room_list.get_child(-1).get_child(1)
	assert_bool(join.disabled).is_true()

	_opponent_leaves()
	assert_bool(join.disabled).is_true()

	_leave_by("mismatch")
	assert_bool(join.disabled).is_false()


func test_the_rooms_format_decides() -> void:
	_host("bulkzilla")

	_receive(Decks.legal())

	assert_int(_starts()).is_equal(0)


func test_a_refused_client_picks_another_deck_in_the_same_room() -> void:
	_join(SMALL)
	assert_array(_lobby.decks.sent).is_equal([["host", "{}"]])
	assert_bool(_picker_locked()).is_false()
	assert_str(_lobby.status()).contains(tr("STR_LOBBY_DECK_REFUSED_FMT").get_slice("%s", 1))

	_lobby.pick(LEGAL)

	assert_array(_lobby.decks.sent).has_size(2)
	assert_int(DeckCheck.from_json("unrestricted", _lobby.decks.sent[1][1]).state).is_equal(DeckCheck.State.LEGAL)
	assert_bool(_picker_locked()).is_true()
	assert_str(_lobby.status()).is_equal(tr("STR_PUBLIC_CONNECTED_WAITING"))


## The host's check refused a deck this machine passed: its pick opens too.
func test_the_hosts_refusal_opens_the_pick() -> void:
	_join(LEGAL)
	assert_bool(_picker_locked()).is_true()

	_lobby.decks._rpc_deck_states(DeckCheck.State.NOT_LEGAL, DeckCheck.State.LEGAL)

	assert_bool(_picker_locked()).is_false()
	assert_str(_lobby.status()).is_equal(tr("STR_PUBLIC_DECK_INVALID_FORMAT"))


## The host's deck changed on disk between its check and the room.
func test_a_refused_host_picks_another_deck_in_the_same_room() -> void:
	_host("unrestricted", SMALL)
	_receive(Decks.legal())
	assert_int(_starts()).is_equal(0)
	assert_bool(_picker_locked()).is_false()
	assert_bool(_lobby.scene.play_bot_button.disabled).is_true()

	_lobby.pick(LEGAL)

	assert_int(_starts()).is_equal(1)
	assert_bool(_picker_locked()).is_true()


## Play vs Bot is for waiting for an opponent: a relay host with one connected
## stays in the lobby, where the opponent's next deck arrives.
func test_a_relay_host_with_an_opponent_connected_cannot_start_a_bot_game() -> void:
	_host_waiting()
	assert_bool(_bot_button().visible).is_true()
	assert_bool(_bot_button().disabled).is_false()

	_opponent_joins()
	assert_bool(_bot_button().disabled).is_true()

	_receive(Decks.too_small())
	assert_bool(_bot_button().disabled).is_true()


func test_the_bot_game_is_offered_again_once_the_opponent_left() -> void:
	_host_waiting()
	_opponent_joins()
	_receive(Decks.too_small())

	_opponent_leaves()

	assert_bool(_bot_button().disabled).is_false()


## Back from a bot game: the lobby is built anew over the live room.
func test_a_host_back_from_a_bot_game_has_the_button_right(opponent_connected: bool,
		_test_parameters := [[true], [false]]) -> void:
	_lobby.connect_as(NetworkManager.Mode.ONLINE_HOST, "unrestricted")
	NetworkManager.opponent_connected = opponent_connected
	NetworkManager.is_public_room = true
	DecklistManager.select_deck_for_player(0, LEGAL)

	var back := LobbySetup.new(self, PATH, StillLobby)
	var button: Button = back.scene.play_bot_button
	var shown := button.visible
	var disabled := button.disabled
	var format_shown: String = back.scene._get_selected_format()
	var refresh_locked: bool = back.scene.refresh_button.disabled
	var timer_shown: bool = back.scene.queue_timer_label.visible
	back.scene.deck_select.select_deck(LEGAL)
	NetworkManager.opponent_connected = false
	back.scene._on_player_disconnected(2)
	var waiting_after: bool = back.scene.create_button.disabled and button.visible \
			and not button.disabled and back.scene.queue_timer_label.visible
	back.restore()

	assert_bool(shown).is_true()
	assert_bool(disabled).is_equal(opponent_connected)
	assert_str(format_shown).is_equal("unrestricted")
	assert_bool(refresh_locked).is_true()
	assert_bool(timer_shown).is_true()
	assert_bool(waiting_after).is_true()


## The server's room keeps the decks and holds START while the host is in a
## bot game (BUSY / READY), so nothing is missed there.
func test_a_server_rooms_host_may_play_a_bot_with_an_opponent_connected() -> void:
	_lobby.pick(LEGAL)
	_lobby.connect_as(NetworkManager.Mode.ONLINE, "unrestricted")
	_lobby.scene._is_hosting = true
	_lobby.scene._on_seated("ROOM", 0)

	_lobby.scene._on_lobby_update({"opponent_connected": true, "you_deck": 1.0, "opponent_deck": 2.0})

	assert_bool(_bot_button().visible).is_true()
	assert_bool(_bot_button().disabled).is_false()


## A dedicated server's room: the LOBBY message carries both states.
func test_a_server_room_refusal_reads_the_same() -> void:
	_lobby.pick(LEGAL)
	_lobby.connect_as(NetworkManager.Mode.ONLINE, "unrestricted")
	_lobby.scene._is_joining = true
	_lobby.scene._on_seated("ROOM", 1)
	assert_str(_lobby.decks.sent[0][0]).is_equal("server")
	assert_dict(_lobby.decks.sent[0][1]).contains_keys(["monster", "main"])

	_lobby.scene._on_lobby_update({"opponent_connected": true, "you_deck": 1.0, "opponent_deck": 2.0})
	assert_str(_lobby.status()).is_equal(tr("STR_LOBBY_OPPONENT_DECK_REFUSED"))

	_lobby.scene._on_lobby_update({"opponent_connected": true, "you_deck": 3.0, "opponent_deck": 1.0})
	assert_str(_lobby.status()).is_equal(tr("STR_LOBBY_DECK_UNREADABLE"))
	assert_bool(_picker_locked()).is_false()

	_lobby.pick(SMALL)
	assert_array(_lobby.decks.sent.back()).is_equal(["server", {}])


## Hosting a room with `deck_name` in it, a player connected.
func _host(format: String = "unrestricted", deck_name: String = LEGAL) -> void:
	_lobby.pick(deck_name)
	_lobby.connect_as(NetworkManager.Mode.ONLINE_HOST, format)
	_lobby.scene._is_hosting = true
	_lobby.scene._lock_lobby_controls(true)
	_bot_button().visible = true
	_lobby.scene._start_queue_timer()
	_lobby.decks.pick(deck_name)
	_lobby.decks.opponent_joined()


## Hosting a relay room nobody has joined, as after Create Lobby.
func _host_waiting() -> void:
	_lobby.pick(LEGAL)
	_lobby.connect_as(NetworkManager.Mode.ONLINE_HOST, "unrestricted")
	NetworkManager.opponent_connected = false
	_lobby.scene._is_hosting = true
	_bot_button().visible = true
	_lobby.decks.pick(LEGAL)


func _opponent_joins() -> void:
	NetworkManager.opponent_connected = true
	_lobby.scene._on_player_connected(2)


func _opponent_leaves() -> void:
	NetworkManager.opponent_connected = false
	_lobby.scene._on_player_disconnected(2)


## Take one way out of the room; returns the message it shows.
func _leave_by(way: String) -> String:
	var scene := _lobby.scene
	match way:
		"left":
			_opponent_leaves()
			return tr("STR_LAN_OPPONENT_DISCONNECTED")
		"mismatch":
			scene._on_version_mismatch("1", "2")
			return tr("STR_LAN_VERSION_MISMATCH_FMT") % ["1", "2"]
		"declined":
			scene._on_match_declined()
			return tr("STR_PUBLIC_HOST_DECLINED_MATCH")
		"failed":
			scene._on_connection_failed()
			return tr("STR_PUBLIC_CONNECTION_FAILED")
		"join failed":
			scene.status_label.text = tr("STR_PUBLIC_JOINING_FMT") % "ROOM"
			scene._on_join_finished(tr("STR_PUBLIC_JOINING_FMT") % "ROOM", ERR_CANT_CONNECT)
			return tr("STR_PUBLIC_JOIN_FAILED_FMT") % ERR_CANT_CONNECT
		"create failed":
			scene._on_create_finished(ERR_CANT_CONNECT)
			return tr("STR_PUBLIC_CREATE_FAILED_FMT") % ERR_CANT_CONNECT
		"server error":
			scene._on_server_error("full")
			return tr("STR_ONLINE_ROOM_FULL")
	fail("no such way out: %s" % way)
	return ""


## A host waiting for the next player: locked in its room, with the bot game
## and the queue timer offered as for the first.
func _assert_waiting(message: String) -> void:
	assert_str(_lobby.status()).is_equal(message + "\n" + tr("STR_PUBLIC_LOBBY_CREATED"))
	assert_bool(_controls_locked()).is_true()
	assert_bool(_picker_locked()).is_true()
	assert_bool(_bot_button().visible).is_true()
	assert_bool(_bot_button().disabled).is_false()
	assert_bool(_lobby.scene.queue_timer_label.visible).is_true()
	assert_bool(_lobby.scene._in_room()).is_true()


## In no room: every control usable, no bot game or queue timer offered.
func _assert_lobby_open(message: String) -> void:
	assert_str(_lobby.status()).is_equal(message)
	assert_bool(_controls_locked()).is_false()
	assert_bool(_picker_locked()).is_false()
	assert_bool(_bot_button().visible).is_false()
	assert_bool(_lobby.scene.queue_timer_label.visible).is_false()
	assert_bool(_lobby.scene._in_room()).is_false()


## Create, Refresh and the format, which only a player in no room may use.
func _controls_locked() -> bool:
	var scene := _lobby.scene
	var locked: Array = [scene.create_button.disabled, scene.refresh_button.disabled, scene.mode_dropdown.disabled]
	assert_int(locked.count(locked[0])).override_failure_message("half locked: %s" % str(locked)).is_equal(3)
	return locked[0]


## Joined a room, its host asking for our deck.
func _join(deck_name: String) -> void:
	_lobby.pick(deck_name)
	_lobby.connect_as(NetworkManager.Mode.ONLINE_CLIENT, "unrestricted")
	_lobby.scene._is_joining = true
	_lobby.scene._lock_lobby_controls(true)
	_lobby.decks._rpc_deck_states(DeckCheck.State.NONE, DeckCheck.State.LEGAL)
	_lobby.decks.pick(_lobby.scene.deck_select.current_selection)


func _receive(payload: Dictionary) -> void:
	_lobby.decks._rpc_send_deck_data(JSON.stringify(payload))


func _starts() -> int:
	return _lobby.scene.starts


func _picker_locked() -> bool:
	return _lobby.scene.deck_select._picker_button.disabled


func _bot_button() -> Button:
	return _lobby.scene.play_bot_button
