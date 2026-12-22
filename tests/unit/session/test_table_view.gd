extends GdUnitTestSuite

## TableView (scripts/session/table_view.gd): the Table and its seats as the
## board asks about them (GLOSSARY: Table, Scripted seat; maintainability T3,
## hunterdurbin/godzilla-sim-issue-tracker#263). Built with for_fills, as the
## replay viewer does.

const States := preload("res://tests/fixtures/states.gd")

const LOCAL := TableView.SeatKind.LOCAL
const REMOTE := TableView.SeatKind.REMOTE
const BOT := TableView.SeatKind.BOT
const SCRIPTED := TableView.SeatKind.SCRIPTED


func _ids(seats: Array[int]) -> Array:
	return Array(seats)


## One fill per entry: a SeatKind, or a TableView.Fill kept as is.
func _fills(entries: Array) -> Array[TableView.Fill]:
	var out: Array[TableView.Fill] = []
	for entry: Variant in entries:
		if entry is TableView.Fill:
			out.append(entry)
		else:
			out.append(TableView.Fill.new(int(entry) as TableView.SeatKind))
	return out


## A view over `state` with these fills, watched from `viewer_seat`.
func _view(state: GameState, entries: Array, viewer_seat: int) -> TableView:
	return TableView.for_fills(state, _fills(entries), viewer_seat)


# --- Head-to-head, both seats at this screen (hotseat) ---


func test_hotseat_answers_both_seats_as_local() -> void:
	var view := _view(States.make_state(), [LOCAL, LOCAL], 0)
	assert_int(view.viewer()).is_equal(0)
	assert_int(view.kind(0)).is_equal(LOCAL)
	assert_int(view.kind(1)).is_equal(LOCAL)
	assert_int(view.table()).is_equal(GameState.Table.HEAD_TO_HEAD)
	assert_int(view.seat_count()).is_equal(2)
	assert_bool(view.has_remote_seats()).is_false()
	assert_bool(view.is_remote(1)).is_false()
	assert_bool(view.shows_hand(0)).is_true()
	assert_bool(view.shows_hand(1)).is_true()
	assert_bool(view.is_lesson()).is_false()
	assert_bool(view.is_lobby_bot()).is_false()
	assert_int(view.rematch()).is_equal(TableView.Rematch.IMMEDIATE)
	assert_array(_ids(view.opponents_of())).is_equal([1])
	assert_array(_ids(view.opponents_of(1))).is_equal([0])


func test_hotseat_pad_follows_the_turn_seat() -> void:
	var state := States.make_state({"current_player_id": 1})
	var view := _view(state, [LOCAL, LOCAL], 0)
	assert_int(view.acting_seat()).is_equal(1)
	state.current_player_id = 0
	assert_int(view.acting_seat()).is_equal(0)


func test_plays_every_seat_only_in_hotseat() -> void:
	assert_bool(_view(States.make_state(), [LOCAL, LOCAL], 0).plays_every_seat()).is_true()
	assert_bool(_view(States.make_table(3), [LOCAL, LOCAL, LOCAL], 0).plays_every_seat()).is_true()
	assert_bool(_view(States.make_state(), [LOCAL, BOT], 0).plays_every_seat()).is_false()
	assert_bool(_view(States.make_state(), [LOCAL, TableView.Fill.new(BOT, true)], 0).plays_every_seat()).is_false()
	assert_bool(_view(States.make_state(), [LOCAL, SCRIPTED], 0).plays_every_seat()).is_false()
	assert_bool(_view(States.make_state(), [LOCAL, REMOTE], 0).plays_every_seat()).is_false()
	assert_bool(_view(null, [REMOTE, LOCAL], 1).plays_every_seat()).is_false()
	assert_bool(TableView.new().plays_every_seat()).is_false()


func test_plays_every_seat_counts_isolated_seats() -> void:
	var state := States.make_table(3)
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 1
	assert_bool(state.is_isolated(2)).is_true()
	var view := _view(state, [LOCAL, LOCAL, LOCAL], 0)
	assert_array(_ids(view.opponents_of(0))).is_equal([1])
	assert_bool(view.plays_every_seat()).is_true()


# --- Head-to-head against the bot ---


func test_bot_game_seats_the_bot_and_keeps_the_pad_on_the_viewer() -> void:
	var view := _view(States.make_state({"current_player_id": 1}), [LOCAL, BOT], 0)
	assert_int(view.kind(1)).is_equal(BOT)
	assert_int(view.acting_seat()).is_equal(0)
	assert_bool(view.is_remote(1)).is_false()
	assert_bool(view.has_remote_seats()).is_false()
	assert_bool(view.shows_hand(0)).is_true()
	assert_bool(view.shows_hand(1)).is_false()
	assert_bool(view.is_lobby_bot()).is_false()
	assert_int(view.rematch()).is_equal(TableView.Rematch.IMMEDIATE)
	assert_array(_ids(view.opponents_of())).is_equal([1])


func test_lobby_bot_is_a_tag_on_the_bot_fill() -> void:
	var view := _view(States.make_state(), [LOCAL, TableView.Fill.new(BOT, true)], 0)
	assert_int(view.kind(1)).is_equal(BOT)
	assert_bool(view.is_lobby_bot()).is_true()
	assert_bool(view.has_remote_seats()).is_false()
	assert_int(view.rematch()).is_equal(TableView.Rematch.IMMEDIATE)


func test_lobby_tag_on_a_seat_that_is_not_a_bot_is_dropped() -> void:
	var view := _view(States.make_state(), [TableView.Fill.new(LOCAL, true), LOCAL], 0)
	assert_bool(view.is_lobby_bot()).is_false()


# --- A lesson (the scripted seat) ---


func test_lesson_hides_the_scripted_seats_hand_and_has_no_rematch() -> void:
	var view := _view(States.make_state({"current_player_id": 1}), [LOCAL, SCRIPTED], 0)
	assert_bool(view.is_lesson()).is_true()
	assert_int(view.kind(1)).is_equal(SCRIPTED)
	assert_int(view.acting_seat()).is_equal(0)
	assert_bool(view.is_remote(1)).is_false()
	assert_bool(view.shows_hand(1)).is_false()
	assert_int(view.rematch()).is_equal(TableView.Rematch.NONE)


# --- Online: the host's and the client's screens ---


func test_remote_host_screen() -> void:
	var view := _view(States.make_state({"current_player_id": 1}), [LOCAL, REMOTE], 0)
	assert_int(view.viewer()).is_equal(0)
	assert_int(view.acting_seat()).is_equal(0)
	assert_bool(view.is_remote(0)).is_false()
	assert_bool(view.is_remote(1)).is_true()
	assert_bool(view.has_remote_seats()).is_true()
	assert_bool(view.shows_hand(1)).is_false()
	assert_int(view.rematch()).is_equal(TableView.Rematch.NEGOTIATED)


func test_remote_client_screen_assumes_head_to_head_without_a_game_state() -> void:
	var view := _view(null, [REMOTE, LOCAL], 1)
	assert_int(view.viewer()).is_equal(1)
	assert_int(view.acting_seat()).is_equal(1)
	assert_int(view.table()).is_equal(GameState.Table.HEAD_TO_HEAD)
	assert_int(view.seat_count()).is_equal(2)
	assert_bool(view.is_remote(0)).is_true()
	assert_bool(view.shows_hand(1)).is_true()
	assert_bool(view.shows_hand(0)).is_false()
	assert_array(_ids(view.opponents_of())).is_equal([0])
	assert_int(view.rematch()).is_equal(TableView.Rematch.NEGOTIATED)


func test_dedicated_server_has_no_viewer_and_every_seat_remote() -> void:
	var view := _view(States.make_state(), [REMOTE, REMOTE], -1)
	assert_int(view.viewer()).is_equal(-1)
	assert_int(view.acting_seat()).is_equal(-1)
	assert_bool(view.is_remote(0)).is_true()
	assert_bool(view.is_remote(1)).is_true()
	assert_array(_ids(view.opponents_of())).is_empty()
	assert_int(view.rematch()).is_equal(TableView.Rematch.NONE)


# --- A Spectator: a viewer with no seat of their own ---


func test_spectator_watches_from_a_seat_without_playing_any() -> void:
	var view := _view(States.make_state(), [REMOTE, REMOTE], 0)
	assert_int(view.viewer()).is_equal(0)
	assert_int(view.acting_seat()).is_equal(-1)
	assert_bool(view.is_remote(0)).is_true()
	assert_bool(view.is_remote(1)).is_true()
	assert_bool(view.shows_hand(0)).is_false()
	assert_bool(view.shows_hand(1)).is_false()
	assert_array(_ids(view.opponents_of())).is_equal([1])
	assert_int(view.rematch()).is_equal(TableView.Rematch.NONE)


# --- All Together ---


func test_all_together_reads_seats_and_opponents_from_the_game_state() -> void:
	var state := States.make_table(4)
	var view := _view(state, [LOCAL, BOT, BOT, BOT], 1)
	assert_int(view.table()).is_equal(GameState.Table.ALL_TOGETHER)
	assert_int(view.seat_count()).is_equal(4)
	assert_array(_ids(view.opponents_of())).is_equal([2, 3, 0])
	assert_array(_ids(view.opponents_of(0))).is_equal([1, 2, 3])


func test_all_together_opponents_leave_out_isolated_players() -> void:
	var state := States.make_table(3)
	var view := _view(state, [LOCAL, LOCAL, LOCAL], 0)
	assert_array(_ids(view.opponents_of(0))).is_equal([1, 2])
	# Seat 0's counter phase against seat 1: seat 2 is isolated (AT-5.4.2),
	# read live from the GameState.
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 1
	assert_array(_ids(view.opponents_of(0))).is_equal([1])


func test_all_together_tables_played_here_are_not_multiplayer() -> void:
	for seats in [3, 4]:
		var hotseat: Array = []
		var bots: Array = [LOCAL]
		var lesson: Array = [LOCAL]
		for seat in range(seats):
			hotseat.append(LOCAL)
			if seat > 0:
				bots.append(BOT)
				lesson.append(SCRIPTED)
		for entries: Array in [hotseat, bots, lesson]:
			var view := _view(States.make_table(seats), entries, 0)
			assert_int(view.seat_count()).is_equal(seats)
			assert_bool(view.has_remote_seats()).is_false()
			for seat in range(seats):
				assert_bool(view.is_remote(seat)).is_false()
			assert_int(view.rematch()).is_equal(TableView.Rematch.IMMEDIATE if entries != lesson else TableView.Rematch.NONE)


# --- A seat of the Table with no fill: an error, never REMOTE ---


func test_a_seat_without_a_fill_is_an_error_and_not_remote() -> void:
	var view := _view(States.make_table(4), [LOCAL, LOCAL], 0)
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: view.kind(3)) \
		.is_push_error("[TableView] Seat 3 of 4 has no fill (2 bound): SeatFillPolicy must fill every seat of the GameState the session runs.")
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: view.has_remote_seats()).is_push_error(
		"[TableView] Seat 2 of 4 has no fill (2 bound): SeatFillPolicy must fill every seat of the GameState the session runs.")
	assert_int(view.kind(3)).is_equal(TableView.UNFILLED_KIND)
	assert_bool(view.is_remote(3)).is_false()
	assert_bool(view.has_remote_seats()).is_false()
	assert_bool(view.shows_hand(3)).is_false()
	assert_bool(view.has_kind(REMOTE)).is_false()


func test_a_seat_off_the_table_is_remote_without_an_error() -> void:
	var view := _view(States.make_state(), [LOCAL, LOCAL], 0)
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: view.kind(5)).is_success()
	assert_int(view.kind(5)).is_equal(REMOTE)
	assert_int(view.kind(-1)).is_equal(REMOTE)


# --- has_kind: one scan over the seats ---


func test_has_kind_asks_every_seat_of_the_table() -> void:
	var view := _view(States.make_table(3), [LOCAL, BOT, SCRIPTED], 0)
	assert_bool(view.has_kind(LOCAL)).is_true()
	assert_bool(view.has_kind(BOT)).is_true()
	assert_bool(view.has_kind(SCRIPTED)).is_true()
	assert_bool(view.has_kind(REMOTE)).is_false()


func test_has_kind_ignores_fills_past_the_tables_seats() -> void:
	var view := _view(States.make_state(), [LOCAL, LOCAL, REMOTE], 0)
	assert_bool(view.has_kind(REMOTE)).is_false()
	assert_bool(view.has_remote_seats()).is_false()


# --- Before binding ---


func test_unbound_view_answers_nothing() -> void:
	var view := TableView.new()
	assert_int(view.viewer()).is_equal(-1)
	assert_int(view.acting_seat()).is_equal(-1)
	assert_array(_ids(view.opponents_of())).is_empty()
	assert_array(_ids(view.opponents_of(0))).is_empty()
	assert_bool(view.is_remote(0)).is_false()
	assert_bool(view.has_remote_seats()).is_false()
	assert_bool(view.shows_hand(0)).is_false()
	assert_bool(view.is_lesson()).is_false()
	assert_bool(view.is_lobby_bot()).is_false()
	assert_int(view.rematch()).is_equal(TableView.Rematch.NONE)
	assert_int(view.seat_count()).is_equal(0)
	assert_bool(view.has_kind(LOCAL)).is_false()
	assert_bool(view.has_kind(REMOTE)).is_false()


# --- is_other_seat_here: a seat played at this screen, not the viewer ---


func test_other_seat_here_in_hotseat_is_the_other_local_seat() -> void:
	var view := _view(States.make_state(), [LOCAL, LOCAL], 0)
	assert_bool(view.is_other_seat_here(0)).is_false()
	assert_bool(view.is_other_seat_here(1)).is_true()


func test_other_seat_here_at_an_all_together_hotseat_is_every_seat_but_the_viewer() -> void:
	var view := _view(States.make_table(3), [LOCAL, LOCAL, LOCAL], 1)
	assert_bool(view.is_other_seat_here(0)).is_true()
	assert_bool(view.is_other_seat_here(1)).is_false()
	assert_bool(view.is_other_seat_here(2)).is_true()


func test_other_seat_here_in_a_bot_game_is_the_bots_seat() -> void:
	var view := _view(States.make_state(), [LOCAL, BOT], 0)
	assert_bool(view.is_other_seat_here(0)).is_false()
	assert_bool(view.is_other_seat_here(1)).is_true()


func test_other_seat_here_with_a_lobby_bot_is_the_bots_seat() -> void:
	var view := _view(States.make_state(), [LOCAL, TableView.Fill.new(BOT, true)], 0)
	assert_bool(view.is_other_seat_here(0)).is_false()
	assert_bool(view.is_other_seat_here(1)).is_true()


func test_other_seat_here_in_a_lesson_is_the_scripted_seat() -> void:
	var view := _view(States.make_state(), [LOCAL, SCRIPTED], 0)
	assert_bool(view.is_other_seat_here(0)).is_false()
	assert_bool(view.is_other_seat_here(1)).is_true()


# --- is_played_here_by_human: a LOCAL seat (#284) ---


func test_played_here_by_human_in_hotseat_is_every_seat() -> void:
	var view := _view(States.make_state({"current_player_id": 1}), [LOCAL, LOCAL], 0)
	assert_bool(view.is_played_here_by_human(0)).is_true()
	assert_bool(view.is_played_here_by_human(1)).is_true()


func test_played_here_by_human_is_never_a_bot_lesson_or_remote_seat() -> void:
	for other: TableView.SeatKind in [BOT, SCRIPTED, REMOTE]:
		var view := _view(States.make_state(), [LOCAL, other], 0)
		assert_bool(view.is_played_here_by_human(0)).is_true()
		assert_bool(view.is_played_here_by_human(1)).is_false()


func test_played_here_by_human_on_a_client_and_the_server() -> void:
	var client := _view(null, [REMOTE, LOCAL], 1)
	assert_bool(client.is_played_here_by_human(0)).is_false()
	assert_bool(client.is_played_here_by_human(1)).is_true()
	var server := _view(States.make_state(), [REMOTE, REMOTE], -1)
	assert_bool(server.is_played_here_by_human(0)).is_false()
	assert_bool(server.is_played_here_by_human(1)).is_false()


func test_played_here_by_human_off_the_table_and_before_binding() -> void:
	var view := _view(States.make_state(), [LOCAL, LOCAL], 0)
	assert_bool(view.is_played_here_by_human(-1)).is_false()
	assert_bool(view.is_played_here_by_human(2)).is_false()
	assert_bool(TableView.new().is_played_here_by_human(0)).is_false()


func test_other_seat_here_is_never_a_remote_seat() -> void:
	var host := _view(States.make_state(), [LOCAL, REMOTE], 0)
	assert_bool(host.is_other_seat_here(0)).is_false()
	assert_bool(host.is_other_seat_here(1)).is_false()
	var server := _view(States.make_state(), [REMOTE, REMOTE], -1)
	assert_bool(server.is_other_seat_here(0)).is_false()
	assert_bool(server.is_other_seat_here(1)).is_false()


func test_other_seat_here_on_a_client_without_a_game_state() -> void:
	var view := _view(null, [REMOTE, LOCAL], 1)
	assert_bool(view.is_other_seat_here(0)).is_false()
	assert_bool(view.is_other_seat_here(1)).is_false()


func test_other_seat_here_is_never_a_seat_off_the_table() -> void:
	var view := _view(States.make_state(), [LOCAL, LOCAL], 0)
	assert_bool(view.is_other_seat_here(-1)).is_false()
	assert_bool(view.is_other_seat_here(2)).is_false()


func test_other_seat_here_before_binding_is_no_seat() -> void:
	var view := TableView.new()
	assert_bool(view.is_other_seat_here(-1)).is_false()
	assert_bool(view.is_other_seat_here(0)).is_false()
	assert_bool(view.is_other_seat_here(1)).is_false()


# --- is_head_to_head: a two-seat Table ---


func test_is_head_to_head_at_a_head_to_head_table() -> void:
	assert_bool(_view(States.make_state(), [LOCAL, BOT], 0).is_head_to_head()).is_true()
	assert_bool(_view(States.make_state(), [LOCAL, LOCAL], 0).is_head_to_head()).is_true()


func test_is_not_head_to_head_at_an_all_together_table() -> void:
	assert_bool(_view(States.make_table(3), [LOCAL, BOT, BOT], 0).is_head_to_head()).is_false()
	assert_bool(_view(States.make_table(4), [LOCAL, BOT, BOT, BOT], 2).is_head_to_head()).is_false()


func test_is_head_to_head_on_a_client_without_a_game_state() -> void:
	assert_bool(_view(null, [REMOTE, LOCAL], 1).is_head_to_head()).is_true()


func test_is_head_to_head_before_binding_is_false() -> void:
	assert_bool(TableView.new().is_head_to_head()).is_false()


# --- head_to_head_opponent_seat: the one opponent at Head-to-head ---


func test_head_to_head_opponent_is_the_other_seat() -> void:
	var view := _view(States.make_state(), [LOCAL, BOT], 0)
	assert_int(view.head_to_head_opponent_seat()).is_equal(1)
	assert_int(view.head_to_head_opponent_seat(0)).is_equal(1)
	assert_int(view.head_to_head_opponent_seat(1)).is_equal(0)


func test_head_to_head_opponent_defaults_to_the_viewers() -> void:
	var view := _view(States.make_state(), [REMOTE, LOCAL], 1)
	assert_int(view.head_to_head_opponent_seat()).is_equal(0)


func test_head_to_head_opponent_on_a_client_without_a_game_state() -> void:
	var view := _view(null, [REMOTE, LOCAL], 1)
	assert_int(view.head_to_head_opponent_seat()).is_equal(0)


func test_head_to_head_opponent_is_none_at_an_all_together_table() -> void:
	var view := _view(States.make_table(3), [LOCAL, BOT, BOT], 0)
	assert_int(view.head_to_head_opponent_seat()).is_equal(-1)
	assert_int(view.head_to_head_opponent_seat(1)).is_equal(-1)


func test_head_to_head_opponent_of_no_seat_is_none() -> void:
	var server := _view(States.make_state(), [REMOTE, REMOTE], -1)
	assert_int(server.head_to_head_opponent_seat()).is_equal(-1)
	var view := _view(States.make_state(), [LOCAL, LOCAL], 0)
	assert_int(view.head_to_head_opponent_seat(-1)).is_equal(-1)
	assert_int(view.head_to_head_opponent_seat(2)).is_equal(-1)
	assert_int(TableView.new().head_to_head_opponent_seat()).is_equal(-1)


# --- changed: only on a real change ---


func test_changed_fires_on_bind_and_only_when_something_changed() -> void:
	var state := States.make_state()
	var view := TableView.new(func() -> GameState: return state)
	var fired: Array[int] = [0]
	view.changed.connect(func() -> void: fired[0] += 1)
	view.bind(_fills([LOCAL, BOT]), 0)
	assert_int(fired[0]).is_equal(1)
	view.bind(_fills([LOCAL, BOT]), 0)
	view.refresh()
	assert_int(fired[0]).is_equal(1)
	view.bind(_fills([LOCAL, TableView.Fill.new(BOT, true)]), 0) # a seat's fill
	assert_int(fired[0]).is_equal(2)
	view.bind(_fills([LOCAL, TableView.Fill.new(BOT, true)]), 1) # the viewer
	assert_int(fired[0]).is_equal(3)
	view.bind(_fills([LOCAL, LOCAL]), 1) # a seat's kind
	assert_int(fired[0]).is_equal(4)
	view.bind(_fills([LOCAL, LOCAL, LOCAL]), 1) # a fill past the Table's seats
	assert_int(fired[0]).is_equal(4)


## The lobby-bot tag counts as part of a seat's fill: is_lobby_bot() is one of
## the view's answers, so a listener re-reading on `changed` must never miss
## its change.
func test_changed_fires_when_the_lobby_bot_tag_changes() -> void:
	var view := _view(States.make_state(), [LOCAL, BOT], 0)
	var fired: Array[int] = [0]
	view.changed.connect(func() -> void: fired[0] += 1)
	view.bind(_fills([LOCAL, TableView.Fill.new(BOT, true)]), 0)
	assert_int(fired[0]).is_equal(1)
	view.bind(_fills([LOCAL, BOT]), 0)
	assert_int(fired[0]).is_equal(2)


func test_changed_fires_when_the_table_seats_more_players() -> void:
	var current: Array[GameState] = [States.make_table(3)]
	var view := TableView.new(func() -> GameState: return current[0])
	view.bind(_fills([LOCAL, LOCAL, LOCAL, LOCAL]), 0)
	var fired: Array[int] = [0]
	view.changed.connect(func() -> void: fired[0] += 1)
	current[0] = States.make_table(4) # same Table, a fourth seat
	view.refresh()
	assert_int(fired[0]).is_equal(1)


func test_changed_fires_when_the_game_state_seats_another_table() -> void:
	var current: Array[GameState] = [States.make_state()]
	var view := TableView.new(func() -> GameState: return current[0])
	view.bind(_fills([LOCAL, LOCAL, LOCAL]), 0)
	var fired: Array[int] = [0]
	view.changed.connect(func() -> void: fired[0] += 1)
	view.refresh()
	assert_int(fired[0]).is_equal(0)
	current[0] = States.make_table(3) # a rematch at an All Together table
	view.refresh()
	assert_int(fired[0]).is_equal(1)
	view.refresh()
	assert_int(fired[0]).is_equal(1)


# --- On the session ---


func test_session_table_reads_the_sessions_game_state_live() -> void:
	var session: GameSession = auto_free(GameSession.new())
	session.table.bind(_fills([LOCAL, LOCAL, LOCAL]), 0)
	assert_int(session.table.seat_count()).is_equal(3) # no GameState yet: one seat per fill
	assert_int(session.table.table()).is_equal(GameState.Table.HEAD_TO_HEAD)
	session.game_state = States.make_table(3)
	assert_int(session.table.table()).is_equal(GameState.Table.ALL_TOGETHER)
	assert_array(_ids(session.table.opponents_of())).is_equal([1, 2])


func test_session_binds_the_dedicated_servers_table() -> void:
	var session: GameSession = auto_free(GameSession.new())
	session.bind_server_table(2)
	assert_int(session.table.viewer()).is_equal(-1)
	assert_bool(session.table.is_remote(0)).is_true()
	assert_bool(session.table.is_remote(1)).is_true()


func test_session_binds_a_seated_table() -> void:
	# The harness stub: seated by the server, with no NetworkManager seat.
	var session: GameSession = auto_free(GameSession.new())
	session.bind_seated_table(1)
	assert_int(session.table.viewer()).is_equal(1)
	assert_int(session.table.acting_seat()).is_equal(1)
	assert_bool(session.table.is_remote(0)).is_true()
	assert_bool(session.table.is_remote(1)).is_false()
	assert_bool(session.table.is_head_to_head()).is_true()
