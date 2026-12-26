extends GdUnitTestSuite

## The replay viewer plays a snapshot's recorded card flights when a step
## shows it, and a seek lands on the end state with nothing flying or held
## (hunterdurbin/godzilla-sim-issue-tracker#239 rows 6, 14, #249). A replay
## recorded before flights existed plays with none.

const BoardReads := preload("res://tests/fixtures/board_reads.gd")

var _viewer: Control
var _battle_id: String
## The viewer sets the global GameLog.player_names from the replay; restore
## it so later log suites see their own names.
var _saved_names: Array[String] = []


func before_test() -> void:
	_saved_names = GameLog.player_names.duplicate()
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	for id: String in CardData.CARD_TEMPLATES.keys():
		if CardData.CARD_TEMPLATES[id].get("card_type", -1) == CardEnums.CardType.BATTLE:
			_battle_id = id
			break


func after_test() -> void:
	FlightQueue.forced_mode = -1
	ReplayData.pending_replay = null
	GameLog.player_names = _saved_names


func _player(pid: int, hand: int, deck: int) -> Dictionary:
	var ps := PlayerState.new(pid)
	for i in range(hand):
		ps.hand.append(GameSerializer.id_to_card("%s_%d_%d" % [_battle_id, pid, i]))
	for i in range(deck):
		ps.main_deck.append(GameSerializer.id_to_card("%s_%d_%d" % [_battle_id, pid, 50 + i]))
	return GameSerializer.serialize_player_state(ps)


func _draw_flight(ids: Array) -> Dictionary:
	return CardFlight.make(ids, LogPlace.location(0, LogPlace.AREA_DECK),
			LogPlace.location(0, LogPlace.AREA_HAND), CardFlight.CAUSE_DRAW, 1)


## Snapshots: 0 hand 1 / deck 10; 1 draws 2 (hand 3 / deck 8); 2 the same;
## 3 draws 1 more (hand 4 / deck 7).
func _replay(with_flights: bool) -> ReplayData:
	var replay := ReplayData.new()
	replay.player_names = ["Alice", "Bob"] as Array[String]
	var shapes := [[1, 10], [3, 8], [3, 8], [4, 7]]
	var flights := [[], [_draw_flight(["%s_0_1" % _battle_id, "%s_0_2" % _battle_id])], [],
			[_draw_flight(["%s_0_3" % _battle_id])]]
	for i in range(shapes.size()):
		var snap := {
			"turn_number": 1, "current_player_id": 0, "phase": 0, "is_boundary": true,
			"players": [_player(0, shapes[i][0], shapes[i][1]), _player(1, 2, 5)],
			"log_lines": [],
		}
		if with_flights:
			snap["flights"] = flights[i]
		replay.snapshots.append(snap)
	return replay


func _open(replay: ReplayData) -> void:
	ReplayData.pending_replay = replay
	_viewer = auto_free(load("res://scenes/replay/ReplayViewer.tscn").instantiate())
	add_child(_viewer)
	await get_tree().process_frame
	await get_tree().process_frame


## Waits until the queue drains; `each_frame`, when given, is called every
## frame until then (first before anything waits).
func _drained(each_frame: Callable = Callable()) -> void:
	for _i in range(240):
		if each_frame.is_valid():
			each_frame.call()
		if not _viewer._flights.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")


func _hand_alpha(grid: HBoxContainer) -> Array[float]:
	var out: Array[float] = []
	for child in grid.get_children():
		if not child.is_queued_for_deletion():
			out.append((child as Control).modulate.a)
	return out


func _deck_text() -> String:
	return _viewer.board_for(0)._deck_count_badge.text


func test_a_step_flies_the_drawn_cards_into_the_hand_panel() -> void:
	await _open(_replay(true))
	# Slow enough that two frames never see every card take off, even under
	# the full suite's load (it flaked at 4.0).
	_viewer._flights.speed_override = 0.5
	_viewer._on_next_pressed()
	await get_tree().process_frame
	await get_tree().process_frame

	assert_bool(_viewer._flights.is_busy()).is_true()
	assert_array(_hand_alpha(_viewer.p1_hand_grid)).is_equal([1.0, 0.0, 0.0])
	assert_int(int(_deck_text())).is_greater(8) # still counts the cards that have not taken off

	await _drained()
	assert_array(_hand_alpha(_viewer.p1_hand_grid)).is_equal([1.0, 1.0, 1.0])
	assert_str(_deck_text()).is_equal("8")


func test_a_seek_lands_on_the_end_state_with_nothing_flying() -> void:
	await _open(_replay(true))
	_viewer._flights.speed_override = 0.25 # slow enough to still be flying
	_viewer._on_next_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(_viewer._flights.is_busy()).is_true()

	_viewer._on_turn_slider_changed(3.0)
	assert_bool(_viewer._flights.is_busy()).is_false()
	assert_int(_viewer._flights._flying.size()).is_equal(0)
	assert_array(_hand_alpha(_viewer.p1_hand_grid)).is_equal([1.0, 1.0, 1.0, 1.0])
	assert_str(_deck_text()).is_equal("7")
	await get_tree().process_frame
	assert_bool(_viewer._flights.is_busy()).is_false() # a seek queues no flights


func test_stepping_back_and_turn_jumps_play_no_flights() -> void:
	await _open(_replay(true))
	_viewer._render_snapshot(3)
	await get_tree().process_frame
	_viewer._on_prev_pressed()
	await get_tree().process_frame
	assert_bool(_viewer._flights.is_busy()).is_false()
	_viewer._on_next_turn_pressed()
	await get_tree().process_frame
	assert_bool(_viewer._flights.is_busy()).is_false()
	assert_array(_hand_alpha(_viewer.p1_hand_grid)).is_equal([1.0, 1.0, 1.0, 1.0])


func test_a_replay_without_flights_plays_with_none() -> void:
	await _open(_replay(false))
	_viewer._on_next_pressed()
	await get_tree().process_frame
	assert_bool(_viewer._flights.is_busy()).is_false()
	assert_array(_hand_alpha(_viewer.p1_hand_grid)).is_equal([1.0, 1.0, 1.0])
	assert_str(_deck_text()).is_equal("8")


func test_off_plays_nothing_and_shows_the_end_state() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	await _open(_replay(true))
	_viewer._on_next_pressed()
	await get_tree().process_frame
	assert_bool(_viewer._flights.is_busy()).is_false()
	assert_array(_hand_alpha(_viewer.p1_hand_grid)).is_equal([1.0, 1.0, 1.0])


func test_auto_play_waits_for_the_flights_before_the_next_step() -> void:
	await _open(_replay(true))
	_viewer._flights.speed_override = 0.25
	_viewer._auto_playing = true
	_viewer._auto_timer = 100.0
	_viewer._process(0.016)
	assert_int(_viewer._snapshot_index).is_equal(1)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(_viewer._flights.is_busy()).is_true()
	_viewer._auto_timer = 100.0
	_viewer._process(0.016)
	assert_int(_viewer._snapshot_index).is_equal(1) # still flying: holds
	_viewer._auto_playing = false


## Until the N-seat viewer (hunterdurbin/godzilla-sim-issue-tracker#346), an
## All Together replay offers no Play From Here and says it shows two seats
## (hunterdurbin/godzilla-sim-issue-tracker#344, Q267, Q268).
func test_an_all_together_replay_holds_play_from_here_and_says_so() -> void:
	var replay := _replay(false)
	replay.table = GameState.Table.ALL_TOGETHER
	await _open(replay)

	assert_bool(_viewer.play_from_here_button.disabled).is_true()
	assert_bool(_viewer.can_play_from(replay.snapshots[0])).is_false()
	var notice: Label = _viewer.get_node_or_null("VBoxContainer/TopBar/AllTogetherNotice")
	assert_object(notice).is_not_null()
	if notice != null:
		assert_str(notice.text).is_equal(tr("STR_RV_ALL_TOGETHER_TWO_SEATS"))


func test_a_head_to_head_replay_plays_from_a_boundary_with_no_notice() -> void:
	await _open(_replay(false))

	assert_bool(_viewer.play_from_here_button.disabled).is_false()
	assert_object(_viewer.get_node_or_null("VBoxContainer/TopBar/AllTogetherNotice")).is_null()


func test_flights_of_decodes_json_and_drops_junk() -> void:
	var snap := {"flights": [
		{"card_ids": ["A"], "from": {"side": 0.0, "area": "deck", "index": -1.0},
			"to": {"side": 0.0, "area": "hand", "index": -1.0}, "cause": "draw", "group": 3.0},
		{"cause": "nonsense"}, 7]}
	var flights := ReplayData.flights_of(snap)
	assert_int(flights.size()).is_equal(1)
	assert_int(LogPlace.side_of(flights[0][CardFlight.KEY_FROM])).is_equal(0)
	assert_int(int(flights[0][CardFlight.KEY_GROUP])).is_equal(3)
	assert_int(ReplayData.flights_of({}).size()).is_equal(0)


func test_flights_survive_a_save_and_load() -> void:
	var replay := _replay(true)
	var path := "user://test_replay_flights.json"
	assert_int(ReplayData.save_to_file(replay, path)).is_equal(OK)
	var loaded := ReplayData.load_from_file(path)
	DirAccess.remove_absolute(path)
	assert_int(ReplayData.flights_of(loaded.snapshots[1]).size()).is_equal(1)


func test_a_card_leaving_a_hand_takes_off_from_its_hand_panel_card() -> void:
	# Snapshot 1 discards the first hand card (#248, the #249 carry-over:
	# the viewer has no board hand, so the step before's hand panel is where
	# it leaves from).
	var replay := _replay(false)
	var gone := "%s_0_0" % _battle_id
	var snap: Dictionary = replay.snapshots[1]
	var ps := GameSerializer.deserialize_to_player_state(replay.snapshots[0]["players"][0])
	ps.hand.remove_at(0)
	ps.discard_pile.append(GameSerializer.id_to_card(gone))
	snap["players"][0] = GameSerializer.serialize_player_state(ps)
	snap["flights"] = [CardFlight.make([gone], LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_DISCARD), CardFlight.CAUSE_EFFECT_DISCARD, 1)]
	await _open(replay)
	_viewer._flights.speed_override = 0.25
	var card: Control = _viewer.p1_hand_grid.get_child(0)
	var at: Vector2 = card.global_position

	_viewer._on_next_pressed()

	# The hand panel's place stands it in on the viewer until it takes off.
	var standing := BoardReads.stand_ins(_viewer)
	assert_int(standing.size()).override_failure_message("nothing stands in for the hand card") \
			.is_equal(1)
	if standing.is_empty():
		return
	var fly: Control = standing[0]
	assert_vector(fly.global_position).is_equal_approx(at, Vector2(1, 1))
	assert_bool(fly.is_face_down).is_false()
	await _drained()


func test_a_flight_is_the_viewers_card_only_on_the_replay_viewers_seat() -> void:
	# The replay watches from REPLAY_VIEWER_SEAT (seat 0): custom card-back
	# mode 1 shows the custom back on seat 0's flights only
	# (hunterdurbin/godzilla-sim-issue-tracker#302). Snapshot 1 draws for
	# both seats.
	var replay := _replay(false)
	var snap: Dictionary = replay.snapshots[1]
	snap["players"][1] = _player(1, 3, 4)
	snap["flights"] = [
		_draw_flight(["%s_0_1" % _battle_id]),
		CardFlight.make(["%s_1_2" % _battle_id], LogPlace.location(1, LogPlace.AREA_DECK),
				LogPlace.location(1, LogPlace.AREA_HAND), CardFlight.CAUSE_DRAW, 2),
	]
	await _open(replay)
	_viewer._flights.speed_override = 1.0
	_viewer._on_next_pressed()

	var flags := {}
	await _drained(func() -> void:
		for fly: Control in BoardReads.stand_ins(_viewer):
			flags[str(fly.card_data.get("id", ""))] = fly.is_viewers_card)
	assert_dict(flags).is_equal({"%s_0_1" % _battle_id: true, "%s_1_2" % _battle_id: false})
