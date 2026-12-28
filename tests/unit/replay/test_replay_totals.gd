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


# --- The counter phase's beginning ---


## Seat 0's 5,000 counter power battle card in the column of seat 1's
## EBP02-029 (zones 3 and 8, Q305), which doubles it at the beginning of the
## counter phase. The board projects the 10,000 before the phase; the
## recorder's boundary snapshot of the phase's first step, taken before the
## ability resolves, keeps it.
func _column_players(doubler: int) -> Dictionary:
	return {
		"p0": {"zone_cards": {7: Cards.battle(3, 5000, "COLUMN")}},
		"p%d" % doubler: {"current_monster": Real.instance("EBP02-029"), "monster_zone": 3},
	}


## The turn seat's main phase, then its counter phase up to the Counter Check
## as TurnManager runs it (`opponent`: the counter opponent, chosen before the
## phase's first step).
func _main_to_counter_check(opponent: int) -> void:
	var state := _tm.game_state
	state.current_player_id = 0
	state.current_phase = CardEnums.GamePhase.MAIN
	state.current_sub_phase = 1
	_tm.sub_phase_changed.emit(1)
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = opponent
	state.current_sub_phase = 0
	_tm.sub_phase_changed.emit(0)
	_tm.effect_handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER)
	await _tm.effect_handler.check_timing.resolve()
	state.current_sub_phase = 1
	_tm.sub_phase_changed.emit(1)


func _cp_steps(replay: ReplayData, seat: int = 0) -> Array:
	return replay.snapshots.map(func(snap: Dictionary) -> int: return ReplayData.totals_of(snap, seat)[0])


func test_the_doubling_at_the_counter_phases_beginning_does_not_dip() -> void:
	var recorder := _record(States.make_state(_column_players(1)))
	await _main_to_counter_check(1)
	assert_int(int(_live_totals()[0][0])).is_equal(10000)
	await get_tree().process_frame
	await get_tree().process_frame
	var replay := recorder.finish(-1, "", 0)

	# Main, Resolve Effects, Counter Check, the final one: no extra step.
	assert_array(_cp_steps(replay)).is_equal([10000, 10000, 10000, 10000])
	# Play From Here loads the phase's first step before the doubling.
	assert_str(JSON.stringify(replay.snapshots[1]["players"])).not_contains(ValueChange.TURN_CP_INCREASES_KEY)
	assert_bool(replay.snapshots[1]["is_boundary"]).is_true()


## Wherever the doubler sits (hunterdurbin/godzilla-sim-issue-tracker#421).
@warning_ignore("unused_parameter")
func test_all_together_the_counter_opponents_doubling_does_not_dip(doubler: int,
		test_parameters := [[1], [2], [3]]) -> void:
	var recorder := _record(States.make_table(4, _column_players(doubler)))
	await _main_to_counter_check(doubler)
	assert_int(int(_live_totals()[0][0])).is_equal(10000)
	assert_array(_cp_steps(recorder.finish(-1, "", 0))).is_equal([10000, 10000, 10000, 10000])


## The doubler sits the counter phase out (AT-5.4.2): no projection once the
## counter opponent is chosen, as the live board.
func test_all_together_an_isolated_doubler_is_left_out_from_the_first_step() -> void:
	var recorder := _record(States.make_table(4, _column_players(2)))
	await _main_to_counter_check(1)
	assert_int(int(_live_totals()[0][0])).is_equal(5000)
	assert_array(_cp_steps(recorder.finish(-1, "", 0))).is_equal([10000, 5000, 5000, 5000])


# --- Changes that no area signal announces ---


func _frames() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func test_a_doubling_with_no_boundary_after_it_gets_its_own_snapshot() -> void:
	var recorder := _record(States.make_state(_column_players(1)))
	_tm.game_state.current_phase = CardEnums.GamePhase.COUNTER
	_tm.game_state.current_sub_phase = 1
	recorder.on_phase_boundary(1)
	_tm.effect_handler.double_counter_power_for_turn(0, [7] as Array[int], _tm.game_state.players[1].current_monster, 1)
	await _frames()
	assert_int(recorder._replay.snapshots.size()).is_equal(2)
	assert_array(_cp_steps(recorder._replay)).is_equal([5000, 10000])
	assert_bool(recorder._replay.snapshots[1]["is_boundary"]).is_false()


func test_a_lasting_modifier_gets_a_snapshot_when_applied_and_when_it_ends() -> void:
	var mecha := Real.instance("EBP03-032")
	var recorder := _record(States.make_state({"p0": {"zone_cards": {2: mecha}}}))
	var printed := int(mecha["counter_power"])
	recorder.on_phase_boundary(1)
	_tm.effect_handler.apply_lasting_modifier(0, mecha, LastingModifier.Stat.COUNTER_POWER, 3000,
			LastingModifier.Duration.END_OF_TURN)
	await _frames()
	_tm.effect_handler.lasting_modifier.end_turn()
	_tm.log_message.emit(GameLog.turn_end(1, 0))
	await _frames()
	assert_array(_cp_steps(recorder._replay)).is_equal([printed, printed + 3000, printed])


func test_a_change_with_an_area_change_in_its_frame_is_one_snapshot() -> void:
	var mecha := Real.instance("EBP03-032")
	var recorder := _record(States.make_state({"p0": {"zone_cards": {2: mecha}}}))
	recorder.on_phase_boundary(1)
	_tm.effect_handler.apply_lasting_modifier(0, mecha, LastingModifier.Stat.COUNTER_POWER, 3000,
			LastingModifier.Duration.END_OF_TURN)
	_tm.game_state.players[0].set_rage(1)
	await _frames()
	assert_int(recorder._replay.snapshots.size()).is_equal(2)


## Mechagodzilla(1974)'s own ability at the counter phase's beginning.
func test_a_real_lasting_modifier_shows_from_the_counter_check() -> void:
	var mecha := Real.instance("EBP03-032")
	var state := States.make_state({"p0": {"zone_cards": {2: mecha}, "monster_zone": 2,
			"hand": [Cards.battle(1, 1000, "H-1"), Cards.battle(1, 1000, "H-2")]}})
	var recorder := _record(state)
	(_tm.player_input as ScriptedPlayerInput).answers["select_hand_card"] = [0]
	await _main_to_counter_check(1)
	var printed := int(mecha["counter_power"])
	assert_array(_cp_steps(recorder._replay)).is_equal([printed, printed, printed + 2000])
	recorder.finish(-1, "", 0)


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
