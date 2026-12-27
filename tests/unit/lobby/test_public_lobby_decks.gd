extends GdUnitTestSuite

## The public lobby starts the match by itself once both decks are legal in
## the room's format; a refused deck opens its owner's pick again in the same
## room (hunterdurbin/godzilla-sim-issue-tracker#383).

const Decks := preload("res://tests/fixtures/deck_payloads.gd")
const LobbySetup := preload("res://tests/fixtures/lobby_setup.gd")
const LEGAL := LobbySetup.LEGAL
const SMALL := LobbySetup.SMALL
const PATH := "res://scenes/lobby/PublicLobby.tscn"


## Counts the match starts and lists no rooms.
class StillLobby extends "res://scenes/lobby/public_lobby.gd":
	var starts: int = 0

	func _start_match() -> void:
		starts += 1

	func _fetch_rooms() -> void:
		pass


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


## The relay keeps a room open after its joiner leaves.
func test_the_next_player_to_join_starts_a_match() -> void:
	_host()
	NetworkManager.opponent_connected = false
	_lobby.scene._on_player_disconnected(2)
	NetworkManager.opponent_connected = true
	_lobby.decks.opponent_joined()
	assert_int(_starts()).is_equal(0)

	_receive(Decks.too_small())
	assert_str(_lobby.status()).is_equal(tr("STR_LOBBY_OPPONENT_DECK_REFUSED"))
	_receive(Decks.legal())

	assert_int(_starts()).is_equal(1)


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
	_lobby.decks.pick(deck_name)
	_lobby.decks.opponent_joined()


## Joined a room, its host asking for our deck.
func _join(deck_name: String) -> void:
	_lobby.pick(deck_name)
	_lobby.connect_as(NetworkManager.Mode.ONLINE_CLIENT, "unrestricted")
	_lobby.scene._is_joining = true
	_lobby.decks._rpc_deck_states(DeckCheck.State.NONE, DeckCheck.State.LEGAL)
	_lobby.decks.pick(_lobby.scene.deck_select.current_selection)


func _receive(payload: Dictionary) -> void:
	_lobby.decks._rpc_send_deck_data(JSON.stringify(payload))


func _starts() -> int:
	return _lobby.scene.starts


func _picker_locked() -> bool:
	return _lobby.scene.deck_select._picker_button.disabled
