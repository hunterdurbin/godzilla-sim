extends GdUnitTestSuite

## The real totals in replays (hunterdurbin/godzilla-sim-issue-tracker#359):
## each snapshot a match records holds every seat's counter power total and
## threat level as the live board's labels show them (MatchView.SeatDisplay),
## reading them changes nothing in the match, and `ReplayData.totals_of`
## reads them back from a file; a replay recorded before them has none.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _tree: SessionTree
var _tm: TurnManager
var _paths: Array[String] = []


func after_test() -> void:
	if _tree != null:
		_tree.session._turn_manager = null
		_tree.board.free()
		_tree = null
	if _tm != null:
		_tm.teardown()
		_tm = null
	for path in _paths:
		DirAccess.remove_absolute(path)
	_paths.clear()


func _record(state: GameState) -> ReplayRecorder:
	_tree = SessionTree.new(self)
	_tm = States.make_turn_manager(state)
	_tree.session._turn_manager = _tm
	_tree.session.events = _tm.events
	return _tree.session.setup_replay_recorder()


## Seat 0: EBP05-022 adds 4,000 to the total with a strategy card with a
## trait in play (EBP05-066); EBP02-033 (rank 2) cannot engage, kept from it
## by seat 1's EBP01-014 (Awakening4, 2 battle cards); EBP01-017 in zone 8
## has its own continuous counter power; seat 0's monster EBP02-002 its
## continuous threat level.
func _players() -> Dictionary:
	return {
		"p0": {
			"current_monster": Real.instance("EBP02-002"),
			"monster_zone": 4,
			"rage": 1,
			"strategy_zones": [Real.instance("EBP05-066")],
			"zone_cards": {0: Real.instance("EBP02-033"), 2: Real.instance("EBP05-022"),
					5: Cards.battle(6, 6000, "BIG")},
		},
		"p1": {
			"current_monster": Real.instance("EBP01-014"),
			"monster_zone": 4,
			"zone_cards": {0: Cards.battle(2, 1000, "F-1"), 7: Real.instance("EBP01-017")},
		},
	}


## Every seat's [CP, threat] as the live board's labels show them now.
func _live_totals() -> Array:
	return _tree.session.match.seat_displays().map(func(d: MatchView.SeatDisplay) -> Array:
		return [d.cp_total(), d.threat_total()])


func _recorded(snap: Dictionary, seats: int) -> Array:
	return range(seats).map(func(seat: int) -> Array: return Array(ReplayData.totals_of(snap, seat)))


func _through_a_file(replay: ReplayData) -> ReplayData:
	var path := "user://test_replay_totals_%d.json" % Time.get_ticks_usec()
	_paths.append(path)
	assert_int(ReplayData.save_to_file(replay, path)).is_equal(OK)
	return ReplayData.load_from_file(path)


func test_a_snapshot_records_the_totals_the_live_board_shows() -> void:
	var state := States.make_state(_players())
	var recorder := _record(state)
	var live := _live_totals()
	recorder.on_phase_boundary(0)
	# The board moves on: the next snapshot has its own totals.
	state.players[0].set_rage(3)
	var live_after := _live_totals()
	var replay := _through_a_file(recorder.finish(-1, "", 0))

	assert_array(_recorded(replay.snapshots[0], 2)).is_equal(live)
	assert_array(_recorded(replay.snapshots[-1], 2)).is_equal(live_after)
	# Something to compare: the real totals are not the printed ones.
	var p0 := state.players[0]
	assert_int(int(live[0][0])).is_equal(10000) # 6,000 + 4,000 to the total
	assert_int(int(live[0][0])).is_not_equal(p0.get_total_counter_power())
	assert_int(int(live_after[0][1])).is_not_equal(p0.get_threat_level())
	assert_int(int(live_after[0][1])).is_equal(int(live[0][1]) + 10000)
	assert_int(int(live[1][0])).is_not_equal(state.players[1].get_total_counter_power())


func test_every_all_together_seat_has_its_totals_in_a_counter_phase_too() -> void:
	var opts := _players()
	opts["p2"] = opts["p0"]
	opts.erase("p0")
	var state := States.make_table(4, opts)
	var recorder := _record(state)
	var live := _live_totals()
	recorder.on_phase_boundary(0)
	# Seat 0's counter against seat 2 (seats 1 and 3 isolated, AT-5.4.2).
	state.players[3].set_rage(2)
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 2
	var countering := _live_totals()
	recorder.on_phase_boundary(1)
	var replay := _through_a_file(recorder.finish(-1, "", 0))

	assert_array(_recorded(replay.snapshots[0], 4)).is_equal(live)
	assert_array(_recorded(replay.snapshots[1], 4)).is_equal(countering)
	assert_array(countering).is_not_equal(live)


func test_reading_the_totals_leaves_the_match_and_the_random_order_alone() -> void:
	var state := States.make_state(_players())
	var recorder := _record(state)
	var players_before := JSON.stringify(state.players.map(GameSerializer.serialize_player_state))
	seed(359)
	var expected := [randi(), randi()]
	seed(359)
	var got := [randi()]
	recorder.on_phase_boundary(0)
	got.append(randi())

	assert_array(got).is_equal(expected)
	assert_str(JSON.stringify(state.players.map(GameSerializer.serialize_player_state))).is_equal(players_before)


func test_the_clients_copy_keeps_the_totals() -> void:
	var recorder := _record(States.make_state(_players()))
	recorder.finish(-1, "", 0)
	var wire := recorder.export_compressed().decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	var copy := ReplayData.new()
	copy.from_dict(JSON.parse_string(wire))

	assert_array(_recorded(copy.snapshots[0], 2)).is_equal(_live_totals())


func test_a_save_made_from_the_replay_has_no_totals() -> void:
	var recorder := _record(States.make_state(_players()))
	recorder.on_phase_boundary(0)
	var replay := recorder.finish(-1, "", 0)

	var save := ReplaySeats.play_from_here_save(replay, replay.snapshots[0], 0)
	assert_str(JSON.stringify(save)).not_contains("totals")


## A snapshot still due when its match is torn down (left mid-game) asks no
## engine.
func test_a_snapshot_after_the_teardown_has_no_totals() -> void:
	var recorder := _record(States.make_state(_players()))
	_tm.teardown()
	recorder.on_phase_boundary(0)

	assert_bool(recorder.finish(-1, "", 0).snapshots[0].has("totals")).is_false()


## A replay recorded before the totals, a recorder without an engine to ask,
## or a damaged file: none, so the viewer shows the printed ones.
func test_no_or_malformed_totals_read_as_none() -> void:
	for raw: Variant in [null, "x", {}, [], [[1]], ["x"], [["a", 2]], [[1, 2, 3]], [null]]:
		assert_array(Array(ReplayData.totals_of({"totals": raw}, 0))).is_empty()
	assert_array(Array(ReplayData.totals_of({}, 0))).is_empty()
	assert_array(Array(ReplayData.totals_of({"totals": [[1, 2]]}, 1))).is_empty()
	assert_array(Array(ReplayData.totals_of({"totals": [[1, 2]]}, -1))).is_empty()
	assert_array(Array(ReplayData.totals_of({"totals": [[1000.0, 5000.0]]}, 0))).is_equal([1000, 5000])
