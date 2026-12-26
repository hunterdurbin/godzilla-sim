extends GdUnitTestSuite

## A display name from another peer is sanitized at every place it arrives:
## host from client, client from host, and the dedicated server's HELLO
## (hunterdurbin/godzilla-sim-issue-tracker#351).

const States := preload("res://tests/fixtures/states.gd")
const ServerMain := preload("res://scripts/server/server_main.gd")

var _hostile := " Bo\n" + String.chr(0x202E) + "b " + "x".repeat(100)
var _clean := ("Bob " + "x".repeat(100)).left(ChatFilter.NAME_MAX_LENGTH)


func test_the_sanitizer_strips_caps_filters_and_falls_back() -> void:
	assert_str(ChatFilter.sanitize_name(_hostile, "P")).is_equal(_clean)
	assert_str(ChatFilter.sanitize_name("shit", "P")).is_equal("****")
	assert_str(ChatFilter.sanitize_name(String.chr(0x2066) + " \n", "P")).is_equal("P")


func test_the_host_sanitizes_a_clients_name() -> void:
	var tm := States.make_turn_manager(States.make_state({}), ScriptedPlayerInput.new())
	var board: Node = auto_free(Node.new())
	board.name = "GameBoard"
	var game_session := GameSession.new()
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	# A test's RPC sender id is 0; seat it at 1.
	sync.net = NetContext.for_room({0: 1})
	game_session.add_child(sync)
	board.add_child(game_session)
	add_child(board)
	game_session._turn_manager = tm
	game_session.events = tm.events

	sync._rpc_send_player_name(_hostile)

	assert_str(tm.game_state.player_names[1]).is_equal(_clean)
	await get_tree().process_frame # the debounced re-broadcast
	game_session._turn_manager = null
	tm.teardown()


func test_a_client_sanitizes_the_hosts_names() -> void:
	assert_array(MultiplayerSync._received_names([_hostile, ""])) \
			.contains_exactly([_clean, "Player 2"])


func test_the_server_sanitizes_the_hello_name() -> void:
	var server: Node = auto_free(ServerMain.new())
	server.conn_mgr = auto_free(ServerConnectionManager.new())

	server._on_control(7, {"type": "HELLO", "version": server.GAME_VERSION, "name": _hostile})

	assert_str(server._conn_hello[7]["name"]).is_equal(_clean)
