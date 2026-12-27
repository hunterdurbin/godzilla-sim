extends GdUnitTestSuite

## What EffectUIRouter mirrors to the clients goes out through
## MultiplayerSync's send helpers (hunterdurbin/godzilla-sim-issue-tracker#318):
## on the dedicated server the zone highlights and the effect stack to every
## peer, and a revealed card to each player, banner first; on a listen-server
## host the reveal goes to the other player only. (Card highlights:
## test_effect_ui_router_highlight_mirror.gd.)


const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const EVERY_PEER := 0
const PEER_0 := 11
const PEER_1 := 12
const CARD := {"id": "EBP01-001"}


## Records [peer (EVERY_PEER for a broadcast), rpc, args] instead of sending.
class RecordingSync extends MultiplayerSync:
	var sent: Array = []

	func send_to_peers(rpc_method: Callable, args: Array = []) -> void:
		sent.append([EVERY_PEER, String(rpc_method.get_method()), args])

	func send_to_peer(peer_id: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append([peer_id, String(rpc_method.get_method()), args])

	func broadcast_state() -> void:
		pass

	func flush_broadcast() -> void:
		pass


var _tree: SessionTree
var _sync: RecordingSync


func before_test() -> void:
	_sync = RecordingSync.new()
	_tree = SessionTree.new(self, true, null, _sync)


func after_test() -> void:
	_tree.session.discard_match()
	_tree.board.free()


## A dedicated server's match, both players connected.
func _start_server() -> void:
	_tree.router.bind_all_prompts = true
	_tree.router.net = NetContext.for_room({PEER_0: 0, PEER_1: 1})
	_tree.session.bind_server_table(2)
	_tree.session.start_host_session(CardData, -1, {}, SessionConfig.new())
	_sync.sent.clear()


func test_the_server_mirrors_zone_highlights_to_every_peer() -> void:
	_start_server()

	_tree.session.effect_handler.effect_zone_highlighted.emit(1, 4)
	_tree.session.effect_handler.effect_zone_unhighlighted.emit(1, 4)

	assert_array(_sync.sent).is_equal([
		[EVERY_PEER, "_rpc_effect_zone_highlighted", [1, 4]],
		[EVERY_PEER, "_rpc_effect_zone_unhighlighted", [1, 4]],
	])


func test_the_server_mirrors_the_effect_stack_to_every_peer() -> void:
	_start_server()
	var stack: Array = [{"card_id": "EBP01-001"}]

	_tree.session.events.effect_stack_changed.emit(stack)

	assert_array(_sync.sent).is_equal([
		[EVERY_PEER, "_rpc_effect_stack_changed", [JSON.stringify(stack)]],
	])


func test_the_server_shows_a_reveal_to_each_player_banner_first() -> void:
	_start_server()

	_tree.router._on_cards_revealed_requested(0, [CARD], "reveal")

	assert_array(_sync.sent).is_equal([
		[PEER_0, "_rpc_ability_banner", ["", ""]],
		[PEER_0, "_rpc_cards_revealed_shown", ['["EBP01-001"]', "reveal"]],
		[PEER_1, "_rpc_ability_banner", ["", ""]],
		[PEER_1, "_rpc_cards_revealed_shown", ['["EBP01-001"]', "reveal"]],
	])


func test_a_listen_server_host_shows_a_reveal_to_the_other_player_only() -> void:
	_tree.router.is_multiplayer = true
	_tree.router.net = NetContext.for_room({1: 0, PEER_1: 1})
	var fills: Array[TableView.Fill] = [
		TableView.Fill.new(TableView.SeatKind.LOCAL),
		TableView.Fill.new(TableView.SeatKind.REMOTE),
	]
	_tree.session.table.bind(fills, 0)
	_tree.router.register_handler("cards_revealed",
			func(_cards: Array, _title: String, _cb: Callable) -> void: pass)

	_tree.router._on_cards_revealed_requested(0, [CARD], "reveal")

	assert_array(_sync.sent).is_equal([
		[PEER_1, "_rpc_ability_banner", ["", ""]],
		[PEER_1, "_rpc_cards_revealed_shown", ['["EBP01-001"]', "reveal"]],
	])
