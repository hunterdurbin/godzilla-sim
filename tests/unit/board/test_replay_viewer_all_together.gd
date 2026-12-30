extends GdUnitTestSuite

## The replay viewer at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#346, part c of #235; spec Q252–Q255,
## Q259): it opens from the recorder's seat, the seat picker switches it (the
## watched board at the bottom, the others in the row above, the one hand
## panel and the log's "You" following it), the standings follow each
## snapshot, and Play From Here is offered at a boundary. A Head-to-head
## replay keeps its two boards and two hand panels, with no picker.

const BuildKind := preload("res://tests/fixtures/build_kind.gd")
const COUNTER := CardEnums.GamePhase.COUNTER
const MAIN := CardEnums.GamePhase.MAIN
const NO_BOT := LocalTableSetup.NO_BOT
const HARD := BotConfig.Difficulty.HARD

var _viewer: Control
var _battle_id: String
var _saved_names: Array[String] = []


func before_test() -> void:
	_saved_names = GameLog.player_names.duplicate()
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	for id: String in CardData.CARD_TEMPLATES.keys():
		if CardData.CARD_TEMPLATES[id].get("card_type", -1) == CardEnums.CardType.BATTLE:
			_battle_id = id
			break


func after_test() -> void:
	FlightQueue.forced_mode = -1
	ReplayData.pending_replay = null
	GameLog.player_names = _saved_names


## `seat` holds seat + 1 hand cards and `points[seat]` counter points.
func _players(seats: int, points: Array) -> Array:
	var out: Array = []
	for seat in range(seats):
		var ps := PlayerState.new(seat)
		for i in range(seat + 1):
			ps.hand.append(GameSerializer.id_to_card("%s_%d_%d" % [_battle_id, seat, i]))
		ps.counter_points = int(points[seat]) if seat < points.size() else 0
		out.append(GameSerializer.serialize_player_state(ps))
	return out


## Snapshots: 0 seat 0's main phase; 1 seat 1's counter phase before the
## choice (not a boundary); 2 against seat 3.
func _at_replay() -> ReplayData:
	var replay := ReplayData.new()
	replay.table = GameState.Table.ALL_TOGETHER
	replay.seat_count = 4
	replay.player_names = ["Bot 1", "Bot 2", "Ann", "Bot 3"] as Array[String]
	replay.deck_names = ["A", "B", "C", "D"] as Array[String]
	replay.bot_difficulties = [HARD, HARD, NO_BOT, HARD] as Array[int]
	replay.format = "rumble_west"
	var shapes := [[0, MAIN, -1, true], [1, COUNTER, -1, false], [1, COUNTER, 3, true]]
	for shape: Array in shapes:
		replay.snapshots.append({
			"turn_number": 2, "current_player_id": shape[0], "phase": shape[1], "sub_phase": 0,
			"is_boundary": shape[3], "players": _players(4, [1, 2, 3, 4]),
			"log_lines": [GameLog.turn_start(2, shape[0])] if shape[0] == 0 else [],
			"counter_opponent_id": shape[2],
		})
	return replay


func _h2h_replay() -> ReplayData:
	var replay := ReplayData.new()
	replay.player_names = ["Alice", "Bob"] as Array[String]
	replay.snapshots.append({
		"turn_number": 1, "current_player_id": 0, "phase": 0, "is_boundary": true,
		"players": _players(2, []), "log_lines": [],
	})
	return replay


func _open(replay: ReplayData) -> void:
	ReplayData.pending_replay = replay
	_viewer = auto_free(load("res://scenes/replay/ReplayViewer.tscn").instantiate())
	add_child(_viewer)
	await get_tree().process_frame
	await get_tree().process_frame


func _live_cards(grid: HBoxContainer) -> int:
	return grid.get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion()).size()


func _row() -> Control:
	return _viewer.board_column.get_node("OpponentRow")


func test_it_opens_from_the_recorder_s_seat_with_every_seat_s_board() -> void:
	await _open(_at_replay())
	assert_int(_viewer.watched_seat()).is_equal(2)
	assert_int(_viewer.player_boards.size()).is_equal(4)
	# The watched board at the bottom, unmirrored; the others in the row,
	# turned, next player (3) on the left.
	var own: Control = _viewer.board_for(2)
	assert_object(own.get_parent()).is_same(_viewer.board_column)
	assert_bool(own.is_mirrored).is_false()
	var row_seats: Array = _row().get_children().map(func(b: Control) -> int: return b.player_id)
	assert_array(row_seats).is_equal([3, 0, 1])
	for seat in [0, 1, 3]:
		assert_bool(_viewer.board_for(seat).is_mirrored).is_true()
		assert_int(_viewer.board_for(seat).viewer_seat).is_equal(2)


func test_the_row_s_boards_are_laid_out_with_the_turn_seat_grown() -> void:
	await _open(_at_replay())
	await get_tree().process_frame
	_viewer._on_next_pressed() # seat 1's turn
	await get_tree().process_frame
	var turn: Control = _viewer.board_for(1)
	var other: Control = _viewer.board_for(3)
	assert_float(turn.size.x).is_greater(0.0)
	assert_float(turn.size.x).is_greater(other.size.x)


func test_one_hand_panel_shows_the_watched_seat_s_hand_and_names_its_seat() -> void:
	await _open(_at_replay())
	assert_bool(_viewer.p2_hand_panel.visible).is_false()
	assert_int(_live_cards(_viewer.p1_hand_grid)).is_equal(3)
	assert_str(_viewer.p1_hand_title.text).contains("3").contains("Ann")


func test_the_seat_picker_switches_board_hand_and_log_reader() -> void:
	await _open(_at_replay())
	assert_int(_viewer.seat_buttons.size()).is_equal(4)
	assert_bool(_viewer.seat_buttons[2].button_pressed).is_true()
	assert_int(_viewer.log_view.viewer_seat).is_equal(2)

	_viewer.seat_buttons[0].pressed.emit()
	await get_tree().process_frame
	assert_int(_viewer.watched_seat()).is_equal(0)
	assert_bool(_viewer.seat_buttons[0].button_pressed).is_true()
	assert_object(_viewer.board_for(0).get_parent()).is_same(_viewer.board_column)
	assert_bool(_viewer.board_for(0).is_mirrored).is_false()
	assert_array(_row().get_children().map(func(b: Control) -> int: return b.player_id)).is_equal([1, 2, 3])
	assert_int(_live_cards(_viewer.p1_hand_grid)).is_equal(1)
	assert_int(_viewer.log_view.viewer_seat).is_equal(0)
	# The flights' hand place follows: only the watched seat's has a row.
	assert_object(_viewer._hand_places[0].grid).is_same(_viewer.p1_hand_grid)
	assert_object(_viewer._hand_places[2].grid).is_null()


func test_switching_seats_frees_the_old_boards_and_closes_what_was_open() -> void:
	await _open(_at_replay())
	var old_boards: Array[Control] = _viewer.player_boards.duplicate()
	var card := GameSerializer.id_to_card("%s_0_0" % _battle_id)
	old_boards[2].card_preview_requested.emit(card, 0, 0)
	old_boards[2].discard_clicked.emit(2)
	_viewer.card_list.zoom_request.call(card, 0)
	assert_bool(_viewer.hover_preview.visible).is_true()
	assert_bool(_viewer.card_list.visible).is_true()
	assert_str(str(_viewer.card_zoom.zoomed_card_data().get("id", ""))).is_equal(str(card["id"]))
	_viewer.watch_seat(1)
	await get_tree().process_frame
	for pboard in old_boards:
		assert_bool(is_instance_valid(pboard)).is_false()
	assert_bool(_viewer.hover_preview.visible).is_false()
	assert_bool(_viewer.card_list.visible).is_false()
	assert_bool(_viewer.card_zoom.visible).is_false()


func test_a_long_name_is_cut_on_its_seat_button_and_whole_in_its_tooltip() -> void:
	var replay := _at_replay()
	replay.player_names[2] = "Abcdefghijklmnopqrstuvwx" # 24 letters
	await _open(replay)
	await get_tree().process_frame
	var btn: Button = _viewer.seat_buttons[2]
	assert_bool(btn.clip_text).is_true()
	assert_str(btn.tooltip_text).contains("Abcdefghijklmnopqrstuvwx")
	assert_float(btn.size.x).is_less_equal(SeatPicker.BUTTON_MAX_WIDTH + 0.5)


func test_the_standings_follow_each_snapshot() -> void:
	await _open(_at_replay())
	var rows: Array[StandingsPanel.Row] = _viewer.standings.rows
	assert_int(rows.size()).is_equal(4)
	assert_str(rows[3].points.text).is_equal("4 / 10")
	assert_bool(rows[3].tag.visible).is_false()
	assert_str(rows[2].seat_name.text).is_equal("● Ann") # the watched seat

	_viewer._render_snapshot(1) # counter phase, no choice yet
	for seat in range(4):
		assert_bool(_viewer.board_for(seat).is_isolated()).is_false()
	assert_bool(rows[3].tag.visible).is_false()

	_viewer._render_snapshot(2) # against seat 3: seats 0 and 2 isolated
	assert_bool(rows[3].tag.visible).is_true()
	assert_array(range(4).map(func(seat: int) -> bool: return _viewer.board_for(seat).is_isolated())) \
			.is_equal([true, false, true, false])
	assert_str(rows[1].marker.text).is_equal("▶")


func test_play_from_here_is_offered_at_a_boundary() -> void:
	await _open(_at_replay())
	assert_bool(_viewer.play_from_here_button.disabled).is_false()
	_viewer._render_snapshot(1)
	assert_bool(_viewer.play_from_here_button.disabled).is_true()
	assert_object(_viewer.get_node_or_null("VBoxContainer/TopBar/AllTogetherNotice")).is_null()


## An exported build plays the replay but starts no match from it
## (hunterdurbin/godzilla-sim-issue-tracker#406,
## hunterdurbin/godzilla-sim-issue-tracker#461).
func test_play_from_here_is_off_where_all_together_is_not_offered(kind: String,
		test_parameters := [[BuildKind.STABLE], [BuildKind.UNSTABLE]]) -> void:
	var build := BuildKind.enter(kind)
	await _open(_at_replay())
	assert_int(_viewer.player_boards.size()).is_equal(4)
	var at_disabled: bool = _viewer.play_from_here_button.disabled
	_viewer._on_play_from_here_pressed()
	var staged := GameSerializer.pending_load
	GameSerializer.pending_load = {}
	_viewer._on_next_pressed()
	var next_disabled: bool = _viewer.next_button.disabled
	await _open(_h2h_replay())
	var h2h_disabled: bool = _viewer.play_from_here_button.disabled
	BuildKind.enter(BuildKind.EDITOR)
	await _open(_at_replay())
	var editor_disabled: bool = _viewer.play_from_here_button.disabled
	BuildKind.restore(build)
	assert_bool(at_disabled).is_true()
	assert_dict(staged).is_empty()
	assert_bool(next_disabled).is_false()
	assert_bool(h2h_disabled).is_false()
	assert_bool(editor_disabled).is_false()


## The tooltip says why, at every step; a button that is off only because an
## effect is pending has none (hunterdurbin/godzilla-sim-issue-tracker#415).
func test_play_from_here_says_why_all_together_is_not_offered(kind: String,
		test_parameters := [[BuildKind.STABLE], [BuildKind.UNSTABLE]]) -> void:
	var build := BuildKind.enter(kind)
	var locale := TranslationServer.get_locale()
	var exported: Array[String] = []
	for language: String in ["en", "ja"]:
		TranslationServer.set_locale(language)
		await _open(_at_replay())
		exported.append(_viewer.play_from_here_button.tooltip_text)
		_viewer._render_snapshot(1) # not a boundary
		exported.append(_viewer.play_from_here_button.tooltip_text)
	TranslationServer.set_locale(locale)
	await _open(_h2h_replay())
	var h2h: String = _viewer.play_from_here_button.tooltip_text
	BuildKind.enter(BuildKind.EDITOR)
	await _open(_at_replay())
	var editor: String = _viewer.play_from_here_button.tooltip_text
	_viewer._render_snapshot(1)
	editor += _viewer.play_from_here_button.tooltip_text
	BuildKind.restore(build)
	var en := "All Together matches can't be opened in this version yet."
	var ja := "「みんなで！ゴジカ」の対戦は、このバージョンではまだ開けません。"
	assert_array(exported).is_equal([en, en, ja, ja])
	assert_str(h2h).is_empty()
	assert_str(editor).is_empty()


func test_a_head_to_head_replay_keeps_two_boards_two_hands_and_no_picker() -> void:
	await _open(_h2h_replay())
	assert_int(_viewer.player_boards.size()).is_equal(2)
	assert_bool(_viewer.p2_hand_panel.visible).is_true()
	assert_int(_live_cards(_viewer.p1_hand_grid)).is_equal(1)
	assert_int(_live_cards(_viewer.p2_hand_grid)).is_equal(2)
	assert_array(_viewer.seat_buttons).is_empty()
	assert_object(_viewer.standings).is_null()
	assert_int(_viewer.log_view.viewer_seat).is_equal(GameLog.NO_VIEWER)
	assert_bool(_viewer.board_for(1).is_mirrored).is_true()
	assert_object(_viewer.board_column.get_node_or_null("OpponentRow")).is_null()
