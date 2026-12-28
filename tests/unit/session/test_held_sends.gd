extends GdUnitTestSuite

## While the client's board is not ready, what the host sends every peer is
## held and goes out in order, after the state, once it is
## (MultiplayerSync.hold_sends / release_sends,
## hunterdurbin/godzilla-sim-issue-tracker#397). Counted by RpcLogger, which
## notes each message as it is sent.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")


var _tree: SessionTree
var _sync: MultiplayerSync
var _stats_before: Dictionary


func before_test() -> void:
	_stats_before = RpcLogger._send_stats
	RpcLogger._send_stats = {}
	_sync = MultiplayerSync.new()
	_sync.net = NetContext.for_room({21: 1})
	_tree = SessionTree.new(self, false, null, _sync)
	_tree.session.bind_seated_table(0)
	_tree.session.start_host_session(CardData, 0, {}, SessionConfig.new())


func after_test() -> void:
	RpcLogger._send_stats = _stats_before
	_tree.session.discard_match()
	_tree.board.free()


## The messages sent, in the order of their first send.
func _sent() -> Array:
	return RpcLogger._send_stats.keys()


func _chat() -> void:
	_sync.send_to_peers(_sync._rpc_receive_chat, [0, "hello"])


func test_nothing_goes_out_while_held() -> void:
	_sync.hold_sends()
	_chat()
	_sync.send_game_ended(0, "R")
	_sync.queue_sound("card_play")
	_sync.broadcast_state()
	_sync.flush_broadcast()
	_sync.resync_client(21)

	assert_array(_sent()).is_empty()
	assert_array(Array(_sync.pending_sound_events)).is_equal(["card_play"])


func test_the_state_goes_out_first_then_what_was_held() -> void:
	_sync.hold_sends()
	_chat()
	_sync.send_game_ended(0, "R")
	_sync.release_sends()

	assert_array(_sent()).is_equal(["receive_state", "receive_chat", "receive_game_ended"])
	assert_bool(_sync.is_holding_sends()).is_false()


func test_what_was_held_goes_out_once() -> void:
	_sync.hold_sends()
	_chat()
	_sync.release_sends()
	_sync.hold_sends()
	_sync.release_sends()

	assert_int(RpcLogger._send_stats["receive_chat"]["count"]).is_equal(1)
