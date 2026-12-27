extends GdUnitTestSuite

## What the Rematch button sends with a changed deck
## (hunterdurbin/godzilla-sim-issue-tracker#376): the host builds the next
## match, so it gets a client's deck; a client only hears that the host's
## deck changed.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const METHOD := "_rpc_rematch_with_deck"


## The board fields the Rematch button writes.
class StubBoard extends Node:
	var btn_rematch := Button.new()

	func _init() -> void:
		add_child(btn_rematch)


## Records the wire instead of sending it: [target, method, args...], the
## target "peers", "host" or a peer id.
class RecordingSync extends MultiplayerSync:
	var sent: Array = []
	var peers: PackedInt32Array = [1]

	func _connected_peers() -> PackedInt32Array:
		return peers

	func send_to_peers(rpc_method: Callable, args: Array = []) -> void:
		sent.append(["peers", String(rpc_method.get_method())] + args)

	func send_to_host(rpc_method: Callable, args: Array = []) -> void:
		sent.append(["host", String(rpc_method.get_method())] + args)

	func send_to_peer(peer_id: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append([peer_id, String(rpc_method.get_method())] + args)


var _tree: SessionTree
var _sync: RecordingSync
var _end_game: EndGameController
var _picker: VBoxContainer
var _deck: String
var _saved_mode: NetworkManager.Mode
var _saved_decks: Array


func before_test() -> void:
	_saved_mode = NetworkManager.mode
	_saved_decks = DecklistManager._player_decks.duplicate()
	_deck = DecklistManager.get_all_decklists()[0]
	_sync = RecordingSync.new()
	_tree = SessionTree.new(self, false, StubBoard, _sync)
	_picker = auto_free(load("res://scenes/deck_builder/DeckSelect.tscn").instantiate())
	add_child(_picker)
	_end_game = auto_free(EndGameController.new())
	_end_game._board = _tree.board
	_end_game._session = _tree.session
	_end_game._sync = _sync
	_end_game.rematch_deck_select = _picker


func after_test() -> void:
	_tree.board.free()
	NetworkManager.mode = _saved_mode
	DecklistManager._player_decks = _saved_decks


func test_the_hosts_message_holds_no_entries() -> void:
	_press_rematch_with_a_changed_deck(NetworkManager.Mode.HOST)

	assert_array(_sync.sent).contains_exactly([["peers", METHOD, "{}"]])


func test_a_relay_hosts_message_holds_no_entries() -> void:
	_press_rematch_with_a_changed_deck(NetworkManager.Mode.ONLINE_HOST)

	assert_array(_sync.sent).contains_exactly([["peers", METHOD, "{}"]])


## The host's own pick is the one its next match deals.
func test_the_host_keeps_its_changed_deck_for_the_next_match() -> void:
	_press_rematch_with_a_changed_deck(NetworkManager.Mode.HOST)

	assert_str(DecklistManager.get_player_deck_name(0)).is_equal(_deck)


func test_a_clients_message_carries_its_deck() -> void:
	_press_rematch_with_a_changed_deck(NetworkManager.Mode.CLIENT)

	assert_array(_sync.sent).has_size(1)
	assert_array(_sync.sent[0].slice(0, 2)).contains_exactly(["host", METHOD])
	_assert_the_deck(_sync.sent[0][2])


## A client of the dedicated server has its opponent as a peer too: it hears
## only that the deck changed, and before the host does, whose restart (once
## both asked) would otherwise overtake it.
func test_a_clients_deck_goes_to_the_host_alone() -> void:
	_sync.peers = [1, 7]

	_press_rematch_with_a_changed_deck(NetworkManager.Mode.ONLINE)

	assert_array(_sync.sent).has_size(2)
	assert_array(_sync.sent[0]).contains_exactly([7, METHOD, "{}"])
	assert_array(_sync.sent[1].slice(0, 2)).contains_exactly(["host", METHOD])
	_assert_the_deck(_sync.sent[1][2])


func _assert_the_deck(payload_json: String) -> void:
	var payload: Dictionary = JSON.parse_string(payload_json)
	var on_disk := DecklistManager.load_decklist(_deck)
	assert_str(payload["deck_name"]).is_equal(_deck)
	assert_array(payload["monster"]).has_size((on_disk["monster"] as Array).size()).is_not_empty()
	assert_array(payload["main"]).has_size((on_disk["main"] as Array).size()).is_not_empty()


## This screen's player (seat 0 on a host, 1 on a client) picked another deck
## at the match end and presses Rematch.
func _press_rematch_with_a_changed_deck(mode: NetworkManager.Mode) -> void:
	NetworkManager.mode = mode
	var hosts := NetworkManager.is_host()
	if hosts:
		_tree.session.host_match(LocalSeats.new(), func(_seat: int) -> bool: return false)
	var table := TableView.new()
	table.bind([
		TableView.Fill.new(TableView.SeatKind.LOCAL if hosts else TableView.SeatKind.REMOTE),
		TableView.Fill.new(TableView.SeatKind.REMOTE if hosts else TableView.SeatKind.LOCAL),
	] as Array[TableView.Fill], 0 if hosts else 1)
	_end_game._table = table
	_end_game.rematch_deck_changed = true
	_end_game.rematch_deck_name = _deck

	_end_game.on_rematch_pressed()
