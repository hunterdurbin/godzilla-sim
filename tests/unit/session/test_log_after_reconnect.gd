extends GdUnitTestSuite

## A client's game log across a dropped link: the lines it missed come with
## the resync, in order and once each, blanked as they were broadcast; a client
## with no log yet (a new process) gets the match's whole log
## (hunterdurbin/godzilla-sim-issue-tracker#448).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const SessionTree := preload("res://tests/fixtures/session_tree.gd")

const PEERS: Array[int] = [20, 21] # by seat
const SECRET := "EBP04-072_0_1"
const SHOWN := "EBP03-030_1_1"


## The dedicated server's sync: a state goes straight to the peer's client,
## or nowhere while its link is down.
class HostSync extends MultiplayerSync:
	var clients: Dictionary[int, MultiplayerSync] = {}
	var links_down: Array[int] = []
	var sender: int = 0

	func _remote_sender_id() -> int:
		return sender

	func send_to_peer(peer_id: int, rpc_method: Callable, args: Array = []) -> void:
		if peer_id in links_down or not clients.has(peer_id):
			return
		if rpc_method.get_method() == &"_rpc_receive_state":
			clients[peer_id]._rpc_receive_state(args[0])


class LogPort extends ClientBoard:
	var entries: Array = []
	var names: Array[String] = []
	## The seats' names each entry came under: a row is drawn with them.
	var names_at_entry: Array = []

	func set_player_names(received: Array[String]) -> void:
		names = received

	func append_log_entry(entry: Variant) -> void:
		entries.append(entry)
		names_at_entry.append(names)


var _host: HostSync
var _tm: TurnManager
var _trees: Array[SessionTree] = []
var _seat_map: Dictionary = {}


func before_test() -> void:
	_seat_map = {}
	_host = HostSync.new()
	_host.net = NetContext.for_room(_seat_map)
	var tree := SessionTree.new(self, false, null, _host)
	_trees = [tree]
	_tm = States.make_turn_manager(States.make_state({"p0": {"main_deck": [Cards.battle(1, 1000, "D0")]}}))
	tree.session._turn_manager = _tm
	for seat in 2:
		_seat_map[PEERS[seat]] = seat
		_connect_client(seat)


func after_test() -> void:
	_trees[0].session._turn_manager = null
	_tm.teardown()
	for tree in _trees:
		tree.board.free()


## A client process with an empty log takes seat `seat`'s place.
func _connect_client(seat: int) -> void:
	var tree := SessionTree.new(self)
	_trees.append(tree)
	tree.session.bind_seated_table(seat)
	tree.session.client_match.gradients_applied = true
	var sync: MultiplayerSync = tree.session.get_node("MultiplayerSync")
	sync._last_resync_request_ms = Time.get_ticks_msec() # the test asks for it (_resync)
	sync.client_board = LogPort.new()
	_host.clients[PEERS[seat]] = sync


func _log_lines(turns: Array) -> void:
	for turn: int in turns:
		_host.queue_log_token(GameLog.turn_start(turn, turn % 2))
		_host.flush_broadcast()


func _received(seat: int) -> Array:
	return (_host.clients[PEERS[seat]].client_board as LogPort).entries


func _turns(seat: int) -> Array:
	return _received(seat).map(func(entry: Dictionary) -> int: return entry["turn"])


func _drop(seat: int) -> void:
	_host.links_down.append(PEERS[seat])


## The link is back, and the client's board asks for the state.
func _return(seat: int) -> void:
	_host.links_down.erase(PEERS[seat])
	_host.clients[PEERS[seat]].reset_client_stream()
	_resync(seat)


func _resync(seat: int) -> void:
	_host.sender = PEERS[seat]
	_host._forget_resync_answers(PEERS[seat])
	_host._rpc_request_resync()


func test_a_returning_client_gets_the_lines_it_missed(seat: int, test_parameters := [[0], [1]]) -> void:
	_log_lines([1, 2])
	_drop(seat)
	_log_lines([3, 4, 5])
	assert_array(_turns(seat)).is_equal([1, 2])

	_return(seat)
	_log_lines([6])

	assert_array(_turns(seat)).is_equal([1, 2, 3, 4, 5, 6])
	assert_array(_turns(1 - seat)).is_equal([1, 2, 3, 4, 5, 6])


func test_a_second_drop_is_made_up_for_too() -> void:
	_log_lines([1])
	_drop(1)
	_log_lines([2])
	_return(1)
	_log_lines([3])
	_drop(1)
	_log_lines([4, 5])
	_return(1)

	assert_array(_turns(1)).is_equal([1, 2, 3, 4, 5])


func test_a_client_that_missed_nothing_gets_no_line_twice() -> void:
	_log_lines([1, 2])
	_drop(1)
	_return(1)
	_resync(1)
	_log_lines([3])

	assert_array(_turns(1)).is_equal([1, 2, 3])


## While the host has no client at all, its lines wait for the next broadcast
## (a relay host that heard of the drop): none is lost or sent twice.
func test_lines_logged_with_no_client_seated_arrive_once() -> void:
	_seat_map.erase(PEERS[0])
	_log_lines([1])
	_drop(1)
	_log_lines([2])
	_seat_map.erase(PEERS[1])
	_log_lines([3, 4])
	_seat_map[PEERS[1]] = 1
	_return(1)
	_log_lines([5])

	assert_array(_turns(1)).is_equal([1, 2, 3, 4, 5])


## The link is up again and a line reaches the client ahead of its resync's
## answer: it waits for the ones before it.
func test_a_line_after_a_gap_waits_for_the_missed_ones() -> void:
	_log_lines([1])
	_drop(1)
	_log_lines([2])
	_host.links_down.clear()
	_log_lines([3])
	assert_array(_turns(1)).is_equal([1])

	_resync(1)

	assert_array(_turns(1)).is_equal([1, 2, 3])


func test_a_new_process_gets_the_whole_log_of_the_match() -> void:
	_log_lines([1, 2])
	_drop(1)
	_connect_client(1)
	_log_lines([3])
	_return(1)
	_log_lines([4])

	assert_array(_turns(1)).is_equal([1, 2, 3, 4])


## A log row is drawn once, when its entry comes, so a new process must know
## the players' names before the first one.
func test_a_new_process_has_the_names_before_the_log() -> void:
	_tm.game_state.player_names.assign(["Ann", "Bob"])
	_log_lines([1, 2])
	_connect_client(1)
	_resync(1)

	var port := _host.clients[PEERS[1]].client_board as LogPort
	assert_array(port.names_at_entry).is_equal([["Ann", "Bob"], ["Ann", "Bob"]])


## Hidden cards are only counted for both seats, the owner included, in what a
## returning client is sent as in what is broadcast.
func test_missed_lines_name_no_hidden_card(seat: int, test_parameters := [[0], [1]]) -> void:
	var single := {"type": "effect_added_card_to_hand", "player_id": 0, "card_id": SECRET, "hidden": true}
	var several := {"type": "cards_to_deck", "player_id": 0, "card_ids": [SHOWN], "hidden_ids": [SECRET, SECRET]}
	_drop(seat)
	_host.queue_log_token(single)
	_host.queue_log_token(several)
	_host.flush_broadcast()
	_return(seat)

	assert_array(_received(seat)).is_equal([GameLog.for_broadcast(single), GameLog.for_broadcast(several)])
	assert_array(_received(seat)).is_equal(_received(1 - seat))
	assert_str(var_to_str(_received(seat))).not_contains(SECRET).contains(SHOWN)
	assert_str(str(single["card_id"])).is_equal(SECRET) # the host's own copy


func test_a_rematch_starts_the_log_afresh() -> void:
	_log_lines([1, 2, 3])
	_host.clear_broadcast_buffers()
	_host.reset_for_rematch()
	for peer_id in PEERS:
		_host.clients[peer_id].reset_for_rematch()
		(_host.clients[peer_id].client_board as LogPort).entries.clear()
	_log_lines([1])
	_drop(1)
	_log_lines([2])
	_return(1)

	assert_array(_turns(1)).is_equal([1, 2])
