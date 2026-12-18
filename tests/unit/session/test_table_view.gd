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


# --- Head-to-head, both seats at this screen (hotseat) ---


func test_hotseat_answers_both_seats_as_local() -> void:
	var view := TableView.for_fills(States.make_state(), [LOCAL, LOCAL], 0)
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
	var view := TableView.for_fills(state, [LOCAL, LOCAL], 0)
	assert_int(view.acting_seat()).is_equal(1)
	state.current_player_id = 0
	assert_int(view.acting_seat()).is_equal(0)


# --- Head-to-head against the bot ---


func test_bot_game_seats_the_bot_and_keeps_the_pad_on_the_viewer() -> void:
	var view := TableView.for_fills(States.make_state({"current_player_id": 1}), [LOCAL, BOT], 0)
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
	var view := TableView.for_fills(States.make_state(), [LOCAL, TableView.fill(BOT, true)], 0)
	assert_int(view.kind(1)).is_equal(BOT)
	assert_bool(view.is_lobby_bot()).is_true()
	assert_bool(view.has_remote_seats()).is_false()
	assert_int(view.rematch()).is_equal(TableView.Rematch.IMMEDIATE)


func test_lobby_tag_on_a_seat_that_is_not_a_bot_is_dropped() -> void:
	var view := TableView.for_fills(States.make_state(), [TableView.fill(LOCAL, true), LOCAL], 0)
	assert_bool(view.is_lobby_bot()).is_false()


# --- A lesson (the scripted seat) ---


func test_lesson_hides_the_scripted_seats_hand_and_has_no_rematch() -> void:
	var view := TableView.for_fills(States.make_state({"current_player_id": 1}), [LOCAL, SCRIPTED], 0)
	assert_bool(view.is_lesson()).is_true()
	assert_int(view.kind(1)).is_equal(SCRIPTED)
	assert_int(view.acting_seat()).is_equal(0)
	assert_bool(view.is_remote(1)).is_false()
	assert_bool(view.shows_hand(1)).is_false()
	assert_int(view.rematch()).is_equal(TableView.Rematch.NONE)


# --- Online: the host's and the client's screens ---


func test_remote_host_screen() -> void:
	var view := TableView.for_fills(States.make_state({"current_player_id": 1}), [LOCAL, REMOTE], 0)
	assert_int(view.viewer()).is_equal(0)
	assert_int(view.acting_seat()).is_equal(0)
	assert_bool(view.is_remote(0)).is_false()
	assert_bool(view.is_remote(1)).is_true()
	assert_bool(view.has_remote_seats()).is_true()
	assert_bool(view.shows_hand(1)).is_false()
	assert_int(view.rematch()).is_equal(TableView.Rematch.NEGOTIATED)


func test_remote_client_screen_assumes_head_to_head_without_a_game_state() -> void:
	var view := TableView.for_fills(null, [REMOTE, LOCAL], 1)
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
	var view := TableView.for_fills(States.make_state(), [REMOTE, REMOTE], -1)
	assert_int(view.viewer()).is_equal(-1)
	assert_int(view.acting_seat()).is_equal(-1)
	assert_bool(view.is_remote(0)).is_true()
	assert_bool(view.is_remote(1)).is_true()
	assert_array(_ids(view.opponents_of())).is_empty()
	assert_int(view.rematch()).is_equal(TableView.Rematch.NONE)


# --- A Spectator: a viewer with no seat of their own ---


func test_spectator_watches_from_a_seat_without_playing_any() -> void:
	var view := TableView.for_fills(States.make_state(), [REMOTE, REMOTE], 0)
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
	var view := TableView.for_fills(state, [LOCAL, BOT, BOT, BOT], 1)
	assert_int(view.table()).is_equal(GameState.Table.ALL_TOGETHER)
	assert_int(view.seat_count()).is_equal(4)
	assert_array(_ids(view.opponents_of())).is_equal([2, 3, 0])
	assert_array(_ids(view.opponents_of(0))).is_equal([1, 2, 3])


func test_all_together_opponents_leave_out_isolated_players() -> void:
	var state := States.make_table(3)
	var view := TableView.for_fills(state, [LOCAL, LOCAL, LOCAL], 0)
	assert_array(_ids(view.opponents_of(0))).is_equal([1, 2])
	# Seat 0's counter phase against seat 1: seat 2 is isolated (AT-5.4.2),
	# read live from the GameState.
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 1
	assert_array(_ids(view.opponents_of(0))).is_equal([1])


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


# --- changed: only on a real change ---


func test_changed_fires_on_bind_and_only_when_something_changed() -> void:
	var state := States.make_state()
	var view := TableView.new(func() -> GameState: return state)
	var fired: Array[int] = [0]
	view.changed.connect(func() -> void: fired[0] += 1)
	view.bind([LOCAL, BOT], 0)
	assert_int(fired[0]).is_equal(1)
	view.bind([LOCAL, BOT], 0)
	view.refresh()
	assert_int(fired[0]).is_equal(1)
	view.bind([LOCAL, TableView.fill(BOT, true)], 0) # a seat's fill
	assert_int(fired[0]).is_equal(2)
	view.bind([LOCAL, TableView.fill(BOT, true)], 1) # the viewer
	assert_int(fired[0]).is_equal(3)
	view.bind([LOCAL, LOCAL], 1) # a seat's kind
	assert_int(fired[0]).is_equal(4)


func test_changed_fires_when_the_game_state_seats_another_table() -> void:
	var current: Array[GameState] = [States.make_state()]
	var view := TableView.new(func() -> GameState: return current[0])
	view.bind([LOCAL, LOCAL, LOCAL], 0)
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
	session.table.bind([LOCAL, LOCAL, LOCAL], 0)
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
