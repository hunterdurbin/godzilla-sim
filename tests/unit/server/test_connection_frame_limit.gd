extends GdUnitTestSuite

## The dedicated server closes a connection that sends more than
## KICK_FRAMES_PER_S frames in a second, over a real local socket
## (ServerConnectionManager; hunterdurbin/godzilla-sim-issue-tracker#400).

const LIMIT := ServerConnectionManager.KICK_FRAMES_PER_S
const WAIT_MS := 5000

var _server: ServerConnectionManager
var _client: WebSocketPeer
var _closed: Array[int] = []


func before_test() -> void:
	_closed.clear()
	_server = auto_free(ServerConnectionManager.new())
	add_child(_server)
	_server.connection_closed.connect(func(conn_id: int) -> void: _closed.append(conn_id))
	assert_int(_server.listen(0)).is_equal(OK) # 0: any free port
	_client = WebSocketPeer.new()
	_client.connect_to_url("ws://127.0.0.1:%d/" % _server._tcp.get_local_port())
	await _poll_until(func() -> bool: return _client.get_ready_state() == WebSocketPeer.STATE_OPEN)
	assert_int(_client.get_ready_state()).is_equal(WebSocketPeer.STATE_OPEN)


func after_test() -> void:
	_client.close()
	_server._tcp.stop()


func test_a_connection_over_the_limit_is_closed_with_its_reason() -> void:
	# Twice the limit and one more: over it in one of two windows, wherever
	# the server's one-second window starts.
	_send_frames(2 * LIMIT + 1)
	await _poll_until(func() -> bool: return not _closed.is_empty())

	assert_int(_client.get_ready_state()).is_equal(WebSocketPeer.STATE_CLOSED)
	assert_int(_client.get_close_code()).is_equal(4008)
	assert_str(_client.get_close_reason()).is_equal("Rate limit")
	assert_int(_closed.size()).is_equal(1)


func test_a_connection_at_the_limit_stays_open() -> void:
	_send_frames(LIMIT - 1)
	_client.send_text(JSON.stringify({"type": "LAST"})) # the last of LIMIT frames
	var got: Array[Dictionary] = []
	_server.control_received.connect(func(_id: int, msg: Dictionary) -> void: got.append(msg))
	await _poll_until(func() -> bool: return not got.is_empty())

	assert_int(got.size()).is_equal(1)
	assert_int(_client.get_ready_state()).is_equal(WebSocketPeer.STATE_OPEN)
	assert_array(_closed).is_empty()


func _send_frames(count: int) -> void:
	for i in range(count):
		_client.send_text("K")


## The server polls itself, once a frame; the client is polled here.
func _poll_until(done: Callable) -> void:
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < WAIT_MS:
		_client.poll()
		if done.call():
			return
		await get_tree().process_frame
