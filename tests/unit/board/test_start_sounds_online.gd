extends GdUnitTestSuite

## Online, the host queues the start sound for its clients with the next state
## broadcast, once per match
## (hunterdurbin/godzilla-sim-issue-tracker#384): a listen host (GameBoard's
## BoardSfx) and the dedicated server (HeadlessBoard's), each rematch too.
## Which sound a mode plays: test_start_sounds.gd.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const States := preload("res://tests/fixtures/states.gd")
const LOCAL := TableView.SeatKind.LOCAL
const REMOTE := TableView.SeatKind.REMOTE


## Holds the broadcasts, so what is queued for the clients stays readable.
class HeldSync extends MultiplayerSync:
	func broadcast_state() -> void:
		pass

	func flush_broadcast() -> void:
		pass

	func send_to_seat(_seat: int, _rpc_method: Callable, _args: Array = []) -> void:
		pass

	func send_to_peers(_rpc_method: Callable, _args: Array = []) -> void:
		pass


## The room HeadlessBoard asks for a rematch's config.
class StubRoom extends Node:
	var code: String = "TEST"
	var is_public: bool = false
	var stats_enabled: bool = false
	var match_over: bool = false

	func can_claim_win(_seat: int) -> bool:
		return false

	func on_match_ended(_winner_id: int, _reason_key: String) -> void:
		pass

	func build_session_config() -> SessionConfig:
		return SessionConfig.new()


## BoardSfx that also lists what this screen plays.
class ListeningSfx extends BoardSfx:
	var played: Array[String] = []

	func play(sound_name: String) -> void:
		played.append(sound_name)
		super(sound_name)


var _tree: SessionTree
var _sync: HeldSync
var _host: MatchHost
var _sfx: ListeningSfx
var _volume_before: int = 0


func before_test() -> void:
	_volume_before = GameSettings.sound_volume
	_sync = HeldSync.new()


func after_test() -> void:
	GameSettings.sound_volume = _volume_before
	SfxManager.stop_all()
	_tree.session.discard_match()
	_tree.board.free()


## A board of its own screen with a BoardSfx, its two seats filled as `kinds`.
func _build_screen(kinds: Array, multiplayer_match: bool) -> void:
	if multiplayer_match:
		_sync.net = NetContext.for_room({})
	_tree = SessionTree.new(self, false, null, _sync)
	_sfx = ListeningSfx.new()
	_tree.board.add_child(_sfx)
	_host = _tree.session.host_match(LocalSeats.new(), func(_seat: int) -> bool: return false)
	var fills: Array[TableView.Fill] = []
	for kind: TableView.SeatKind in kinds:
		fills.append(TableView.Fill.new(kind))
	_tree.session.table.bind(fills, 0)


func _build_server() -> void:
	_sync.net = NetContext.for_room({})
	_tree = SessionTree.new(self, true, HeadlessBoard, _sync)
	_tree.board.room = auto_free(StubRoom.new())
	_host = _tree.session.match_host


func _queued(sound_name: String) -> int:
	return _sync.pending_sound_events.count(sound_name)


func test_a_listen_host_queues_the_start_sound_once_the_first_player_is_decided() -> void:
	_build_screen([LOCAL, REMOTE], true)
	_host.start(SessionConfig.new())
	assert_int(_queued("game_start")).is_equal(0)

	_host.first_player_chosen(_host.chooser(), 0)

	assert_int(_queued("game_start")).is_equal(1)
	assert_int(_sfx.played.count("game_start")).is_equal(1)
	# First, as here: a client's SfxManager drops what its pool has no room for.
	assert_str(_sync.pending_sound_events[0]).is_equal("game_start")


func test_a_listen_hosts_rematch_queues_it_once_more() -> void:
	_build_screen([LOCAL, REMOTE], true)
	for rematch in range(3):
		if rematch == 0:
			_host.start(SessionConfig.new())
		else:
			_host.concede(0)
			_host.restart(SessionConfig.new()) # drops the last match's buffers
		_host.first_player_chosen(_host.chooser(), 1)

		assert_int(_queued("game_start")).is_equal(1)
		assert_int(_sfx.played.count("game_start")).is_equal(rematch + 1)


func test_the_server_queues_the_start_sound_each_match() -> void:
	_build_server()
	_tree.board.start_match(SessionConfig.new())
	assert_int(_queued("game_start")).is_equal(0)
	_host.first_player_chosen(_host.chooser(), 0)
	assert_int(_queued("game_start")).is_equal(1)
	assert_int(_queued("game_setup")).is_equal(0)

	_host.concede(0)
	_host.rematch_requested(0)
	_host.rematch_requested(1)
	assert_int(_queued("game_start")).is_equal(0)
	_host.first_player_chosen(_host.chooser(), 0)

	assert_int(_queued("game_start")).is_equal(1)


func test_a_match_ended_before_the_choice_queues_none() -> void:
	_build_server()
	_tree.board.start_match(SessionConfig.new())

	_host.concede(0)

	assert_int(_queued("game_start")).is_equal(0)


func test_a_resumed_online_save_queues_its_setup_sound_and_no_start_sound() -> void:
	_build_screen([LOCAL, REMOTE], true)
	_host.prepare(SessionConfig.new(), {"turn_number": 3})
	_sync.clear_broadcast_buffers()

	_host.match_resumed.emit() # begin()'s, without running the engine

	assert_array(_sync.pending_sound_events).contains_exactly(["game_setup"])


func test_a_local_start_queues_nothing() -> void:
	_build_screen([LOCAL, LOCAL], false)

	_host.start(SessionConfig.new())

	assert_int(_sfx.played.count("game_setup")).is_equal(1)
	assert_array(_sync.pending_sound_events).is_empty()


## The client end: the sound the host queued plays once, and a resync's full
## state (no sounds aboard) plays nothing.
func test_a_client_plays_the_broadcast_start_sound_once() -> void:
	GameSettings.sound_volume = 1
	SfxManager.stop_all()
	_tree = SessionTree.new(self, false, null, _sync)
	_tree.session.bind_seated_table(1)
	_tree.session.client_match.gradients_applied = true

	_receive({"v": 1, "bv": -1, "d": _full_state(), "sfx": ["game_start"]})
	assert_int(_playing("game_start")).is_equal(1)

	_receive({"v": 2, "bv": -1, "d": _full_state()})
	assert_int(_playing("game_start")).is_equal(1)


func _full_state() -> Dictionary:
	var state := States.make_state({})
	return {"current_player_id": 0, "current_phase": 0, "turn_number": 1,
			"players": [StateCodec.serialize_player_state(state.players[0]),
					StateCodec.serialize_player_state(state.players[1])]}


func _receive(envelope: Dictionary) -> void:
	_sync._rpc_receive_state(StateCodec.wrap_state_payload(var_to_bytes(envelope)))


## How many of SfxManager's players are playing `sound_name`.
func _playing(sound_name: String) -> int:
	var count := 0
	for player in SfxManager.get_children():
		if player is AudioStreamPlayer and player.playing \
				and player.stream.resource_path.get_file() == sound_name + ".wav":
			count += 1
	return count
