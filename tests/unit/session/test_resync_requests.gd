extends GdUnitTestSuite

## The host answers a client's resync requests at most once per
## RESYNC_ANSWER_INTERVAL_MS, and answers every one: a request that comes
## sooner is held, not dropped (hunterdurbin/godzilla-sim-issue-tracker#364).

const SessionTree := preload("res://tests/fixtures/session_tree.gd")

const PEER := 21
const OTHER := 20


class CountingSync extends MultiplayerSync:
	var sender: int = PEER
	var answered: Array[int] = []

	func _remote_sender_id() -> int:
		return sender

	func resync_client(peer_id: int) -> void:
		answered.append(peer_id)


var _sync: CountingSync
var _peers: Dictionary
var _tree: SessionTree


func before_test() -> void:
	_peers = {PEER: 1, OTHER: 0}
	_sync = CountingSync.new()
	_sync.net = NetContext.for_room(_peers)
	_tree = SessionTree.new(self, false, null, _sync)


func after_test() -> void:
	_tree.board.free()


func _request(from_peer: int = PEER) -> void:
	_sync.sender = from_peer
	_sync._rpc_request_resync()


func _wait_out_the_interval() -> void:
	await await_millis(MultiplayerSync.RESYNC_ANSWER_INTERVAL_MS + 200)


func test_the_first_request_is_answered_at_once() -> void:
	_request()

	assert_array(_sync.answered).is_equal([PEER])


func test_requests_in_quick_succession_get_one_more_answer_later() -> void:
	for i in 5:
		_request()
	assert_array(_sync.answered).is_equal([PEER])

	await _wait_out_the_interval()
	assert_array(_sync.answered).is_equal([PEER, PEER])


func test_a_request_after_the_interval_is_answered_at_once() -> void:
	_request()
	await _wait_out_the_interval()
	_request()

	assert_array(_sync.answered).is_equal([PEER, PEER])


## A client that comes back has a new peer id, or its old one: either way it
## gets its answer.
func test_a_returning_client_is_answered() -> void:
	_request()
	_peers.erase(PEER)
	_peers[PEER + 1] = 1
	_request(PEER + 1)
	assert_array(_sync.answered).is_equal([PEER, PEER + 1])

	_request(PEER + 1)
	_peers.erase(PEER + 1)
	_peers[PEER + 1] = 1
	_request(PEER + 1)
	await _wait_out_the_interval()
	assert_array(_sync.answered).is_equal([PEER, PEER + 1, PEER + 1])


func test_another_clients_request_is_not_held() -> void:
	_request()
	_request(OTHER)

	assert_array(_sync.answered).is_equal([PEER, OTHER])


func test_a_held_answer_for_a_client_that_left_is_dropped() -> void:
	_request()
	_request()
	_peers.erase(PEER)

	await _wait_out_the_interval()
	assert_array(_sync.answered).is_equal([PEER])
