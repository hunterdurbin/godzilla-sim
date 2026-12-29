extends GdUnitTestSuite

## On the dedicated server (`bind_all_prompts`, no board UI) EffectUIRouter
## mirrors the engine's effect card highlights to every client, next to the
## zone highlights and the effect stack. Before
## hunterdurbin/godzilla-sim-issue-tracker#275 the server sent none, so a
## server game's clients never lit the resolving card. A GameBoard host's
## EffectHighlightController sends them itself; its router leaves them alone,
## so a listen-server host does not send them twice.


const SessionTree := preload("res://tests/fixtures/session_tree.gd")


## Records what would go to every peer instead of sending it.
class RecordingSync extends MultiplayerSync:
	var sent: Array = []

	func send_to_peers(rpc_method: Callable, args: Array = []) -> void:
		sent.append([String(rpc_method.get_method())] + args)

	func send_to_seat(seat: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append([String(rpc_method.get_method()), seat] + args)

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


## Start a server-hosted match; `server` = the dedicated server's router.
func _start(server: bool) -> EffectHandler:
	_tree.router.bind_all_prompts = server
	_tree.session.bind_server_table(2)
	_tree.session.start_host_session(CardData, -1, {}, SessionConfig.new())
	_sync.sent.clear()
	return _tree.session.effect_handler


func _highlight_rows() -> Array:
	return _sync.sent.filter(func(row: Array) -> bool:
		return (row[0] as String).begins_with("_rpc_effect_card_"))


func test_the_server_mirrors_card_highlights_to_every_client() -> void:
	var eh := _start(true)

	eh.effect_card_highlighted.emit(1, "A-1")
	eh.effect_card_unhighlighted.emit(1, "A-1")

	assert_array(_highlight_rows()).is_equal([
		["_rpc_effect_card_highlighted", 1, "A-1"],
		["_rpc_effect_card_unhighlighted", 1, "A-1"],
	])


func test_a_board_hosts_router_leaves_card_highlights_to_the_board() -> void:
	var eh := _start(false)

	eh.effect_card_highlighted.emit(1, "A-1")
	eh.effect_card_unhighlighted.emit(1, "A-1")

	assert_array(_highlight_rows()).is_empty()
