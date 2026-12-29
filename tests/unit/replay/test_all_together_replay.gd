extends GdUnitTestSuite

## Replays at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#344, part a of #235; spec Q248,
## Q249, Q251, Q256): the file names its table, seat count, format, first
## player and every seat's name, deck and bot difficulty (version 2), and
## each snapshot every seat's PlayerState and the counter opponent. A file
## that names no table is Head-to-head: a Head-to-head replay is written key
## for key as before (version 1), the only new content in one being the
## MatchHost lines its log now records (test_match_host.gd: the seed line);
## an old version 1 file loads unchanged; the name table tells apart a clash
## of N seats.
##
## The serializer resolves cards by id through CardData, so the cards are
## real vanilla ones (tests/README.md § Fixture policy, save/load suites).

const Real := preload("res://tests/fixtures/real_cards.gd")

const MONSTER := "ESD01-001"
const BATTLE := "ESD02-013"

## Today's Head-to-head file keys and snapshot keys (before #344).
const HEAD_TO_HEAD_KEYS := ["version", "game_version", "timestamp", "timestamp_unix",
		"game_seed", "player_names", "deck_names", "mode", "bot_difficulty",
		"winner_id", "win_reason", "first_player_id", "total_turns", "label", "snapshots"]
const HEAD_TO_HEAD_SNAPSHOT_KEYS := ["turn_number", "current_player_id", "phase",
		"sub_phase", "is_boundary", "players", "log_lines", "flights"]

var _paths: Array[String] = []


func after_test() -> void:
	for path in _paths:
		DirAccess.remove_absolute(path)
	_paths.clear()


func _state(seats: int) -> GameState:
	var table := GameState.Table.HEAD_TO_HEAD if seats == 2 else GameState.Table.ALL_TOGETHER
	var state := GameState.new(seats, table)
	state.turn_number = 3
	for pid in range(seats):
		var p := state.players[pid]
		p.current_monster = Real.instance(MONSTER, pid)
		p.monster_zone = 2 + pid
		p.main_deck.append(Real.instance(BATTLE, 100 * pid))
		state.player_names[pid] = "Seat %d" % pid
	return state


func _names(values: Array) -> Array[String]:
	var out: Array[String] = []
	for v in values:
		out.append(str(v))
	return out


## Through a file and back, as a viewer or the replay list reads it.
func _saved(replay: ReplayData) -> String:
	var path := "user://test_replay_%d_%d.json" % [Time.get_ticks_usec(), _paths.size()]
	_paths.append(path)
	assert_int(ReplayData.save_to_file(replay, path)).is_equal(OK)
	return path


func _write_json(data: Dictionary) -> String:
	var path := "user://test_replay_raw_%d_%d.json" % [Time.get_ticks_usec(), _paths.size()]
	_paths.append(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return path


func _four_seat_replay() -> ReplayData:
	var state := _state(4)
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 4
	cfg.format = "rumble_west"
	cfg.bot_difficulties = [LocalTableSetup.NO_BOT, BotConfig.Difficulty.EASY,
			BotConfig.Difficulty.HARD, BotConfig.Difficulty.NORMAL] as Array[int]
	var recorder := ReplayRecorder.new()
	recorder.on_log_message(GameLog.seed_announce(77)) # before start: MatchHost's line
	recorder.start(state, 77, "solo_bot", "HARD", _names(["A", "B", "C", "D"]), get_tree(), cfg)
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.current_player_id = 3
	state.counter_opponent_id = 1
	state.players[2].counter_points = 7
	recorder.on_phase_boundary(0)
	state.counter_opponent_id = -1
	return recorder.finish(2, "STR_LOG_REASON_INVASION_VICTORY", 3)


func test_a_four_seat_replay_round_trips_every_seat_the_table_and_the_counter_opponent() -> void:
	var replay := ReplayData.load_from_file(_saved(_four_seat_replay()))

	assert_object(replay).is_not_null()
	assert_int(replay.version).is_equal(ReplayData.REPLAY_VERSION)
	assert_int(replay.version).is_equal(2)
	assert_bool(replay.is_all_together()).is_true()
	assert_int(replay.seat_count).is_equal(4)
	assert_str(replay.format).is_equal("rumble_west")
	assert_int(replay.first_player_id).is_equal(3)
	assert_int(replay.winner_id).is_equal(2)
	assert_array(Array(replay.player_names)).is_equal(["Seat 0", "Seat 1", "Seat 2", "Seat 3"])
	assert_array(Array(replay.deck_names)).is_equal(["A", "B", "C", "D"])
	assert_array(Array(replay.bot_difficulties)).is_equal([LocalTableSetup.NO_BOT,
			BotConfig.Difficulty.EASY, BotConfig.Difficulty.HARD, BotConfig.Difficulty.NORMAL])
	assert_str(replay.bot_difficulty).is_empty()
	assert_int(replay.snapshots.size()).is_equal(2)
	var counter: Dictionary = replay.snapshots[0]
	assert_int((counter["players"] as Array).size()).is_equal(4)
	assert_int(int(counter["counter_opponent_id"])).is_equal(1)
	assert_int(int(replay.snapshots[1]["counter_opponent_id"])).is_equal(-1)
	var restored := GameSerializer.deserialize_to_player_state(counter["players"][2])
	assert_int(restored.counter_points).is_equal(7)
	assert_int(restored.monster_zone).is_equal(4)
	# The seed line opened the log, ahead of the engine's.
	var first_line: Dictionary = counter["log_lines"][0]
	assert_str(str(first_line.get("type"))).is_equal("seed")
	assert_int(int(first_line.get("seed"))).is_equal(77)


func test_the_replay_list_reads_every_seat_and_the_table() -> void:
	var meta := ReplayData._load_metadata_from_file(_saved(_four_seat_replay()))

	assert_array(meta["player_names"]).is_equal(["Seat 0", "Seat 1", "Seat 2", "Seat 3"])
	assert_array(meta["deck_names"]).is_equal(["A", "B", "C", "D"])
	assert_int(meta["table"]).is_equal(GameState.Table.ALL_TOGETHER)
	assert_int(meta["seat_count"]).is_equal(4)


## The client's copy (EndGameController.rpc_receive_replay): the host's
## dictionary through JSON (ints come back floats), read and written again,
## keeps every seat and the table.
func test_the_clients_resave_keeps_every_seat() -> void:
	var wire: Dictionary = JSON.parse_string(JSON.stringify(_four_seat_replay().to_dict()))
	var copy := ReplayData.new()
	copy.from_dict(wire)

	var resaved := copy.to_dict()
	assert_int(resaved["version"]).is_equal(2)
	assert_int(resaved["table"]).is_equal(GameState.Table.ALL_TOGETHER)
	assert_int(resaved["seat_count"]).is_equal(4)
	assert_array(resaved["player_names"]).has_size(4)
	assert_array(resaved["deck_names"]).is_equal(["A", "B", "C", "D"])
	assert_array(resaved["bot_difficulties"]).is_equal([LocalTableSetup.NO_BOT,
			BotConfig.Difficulty.EASY, BotConfig.Difficulty.HARD, BotConfig.Difficulty.NORMAL])


## A Head-to-head replay is written as before #344: version 1, the same
## keys, two seats per snapshot and no counter opponent.
func test_a_head_to_head_replay_keeps_todays_keys() -> void:
	var state := _state(2)
	var recorder := ReplayRecorder.new()
	recorder.start(state, 5, "solo_bot", "HARD", _names(["A", "B"]), get_tree(), SessionConfig.new())
	recorder.on_phase_boundary(0)
	var data := recorder.finish(1, "r", 0).to_dict()

	assert_array(data.keys()).contains_exactly_in_any_order(HEAD_TO_HEAD_KEYS)
	assert_int(data["version"]).is_equal(1)
	assert_str(data["bot_difficulty"]).is_equal("HARD")
	for snap: Dictionary in data["snapshots"]:
		assert_array(snap.keys()).contains_exactly_in_any_order(HEAD_TO_HEAD_SNAPSHOT_KEYS)
		assert_array(snap["players"]).has_size(2)


## A version 1 file as the game wrote it before #344 loads as Head-to-head
## and writes back the same dictionary.
func test_an_old_version_one_file_loads_unchanged() -> void:
	var state := _state(2)
	var v1 := {
		"version": 1, "game_version": "0.9", "timestamp": "2026-01-02 03:04:05",
		"timestamp_unix": 1767322245.0, "game_seed": 42,
		"player_names": ["Ann", "Bob"], "deck_names": ["Deck A", "Deck B"],
		"mode": "online", "bot_difficulty": "", "winner_id": 0,
		"win_reason": "STR_LOG_REASON_INVASION_VICTORY", "first_player_id": 1,
		"total_turns": 9, "label": "keep",
		"snapshots": [{"turn_number": 1, "current_player_id": 1, "phase": 0,
				"sub_phase": 0, "is_boundary": true, "log_lines": [],
				"players": [GameSerializer.serialize_player_state(state.players[0]),
						GameSerializer.serialize_player_state(state.players[1])]}],
	}
	var on_disk: Dictionary = JSON.parse_string(JSON.stringify(v1))
	var replay := ReplayData.load_from_file(_write_json(v1))

	assert_bool(replay.is_all_together()).is_false()
	assert_int(replay.version).is_equal(1)
	assert_int(replay.seat_count).is_equal(2)
	assert_array(Array(replay.player_names)).is_equal(["Ann", "Bob"])
	assert_array(Array(replay.deck_names)).is_equal(["Deck A", "Deck B"])
	var rewritten: Dictionary = JSON.parse_string(JSON.stringify(replay.to_dict()))
	assert_dict(rewritten).is_equal(on_disk)
	var meta := ReplayData._load_metadata_from_file(_paths[-1])
	assert_array(meta["player_names"]).is_equal(["Ann", "Bob"])
	assert_int(meta["table"]).is_equal(GameState.Table.HEAD_TO_HEAD)
	assert_int(meta["seat_count"]).is_equal(2)


## A recorder opened but never started (its match never built) records
## nothing and finishes with no replay.
func test_an_unstarted_recorder_has_no_replay() -> void:
	var recorder := ReplayRecorder.new()
	recorder.on_log_message(GameLog.seed_announce(1))
	recorder.on_phase_boundary(0)
	recorder.on_state_changed()

	assert_bool(recorder.is_started()).is_false()
	assert_object(recorder.finish(-1, "", 0)).is_null()
	assert_str(recorder.save()).is_empty()
	assert_array(recorder.export_compressed()).is_empty()


## A file short of names (the oldest) still reads two seats.
func test_a_file_without_names_reads_two_default_seats() -> void:
	var replay := ReplayData.new()
	replay.from_dict({})

	assert_array(Array(replay.player_names)).is_equal(["Player 1", "Player 2"])
	assert_array(Array(replay.deck_names)).is_equal(["", ""])


# --- GameLog.disambiguate ---

func test_head_to_head_names_the_clashing_opponent_two() -> void:
	assert_array(Array(GameLog.disambiguate(_names(["Bot", "Bot"]), 0))).is_equal(["Bot", "Bot (2)"])
	assert_array(Array(GameLog.disambiguate(_names(["Bot", "Bot"]), 1))).is_equal(["Bot (2)", "Bot"])
	assert_array(Array(GameLog.disambiguate(_names(["Ann", "Bob"]), 0))).is_equal(["Ann", "Bob"])
	# A screen with no seat (a replay, the server) numbers seat 1.
	assert_array(Array(GameLog.disambiguate(_names(["Bot", "Bot"]), GameLog.NO_VIEWER))).is_equal(["Bot", "Bot (2)"])


func test_all_together_numbers_each_clashing_seat_but_the_viewers() -> void:
	assert_array(Array(GameLog.disambiguate(_names(["Ann", "Ann", "Bob", "Ann"]), 0))) \
			.is_equal(["Ann", "Ann (2)", "Bob", "Ann (4)"])
	assert_array(Array(GameLog.disambiguate(_names(["Ann", "Bot", "Bot"]), 0))) \
			.is_equal(["Ann", "Bot (2)", "Bot (3)"])
	assert_array(Array(GameLog.disambiguate(_names(["Ann", "Bot", "Bot"]), GameLog.NO_VIEWER))) \
			.is_equal(["Ann", "Bot (2)", "Bot (3)"])
	assert_array(Array(GameLog.disambiguate(_names(["Ann", "Bob", "Cy"]), 1))) \
			.is_equal(["Ann", "Bob", "Cy"])


## The recorder writes the screen's seat as the human's at an All Together
## table (hunterdurbin/godzilla-sim-issue-tracker#346, Q292), never at
## Head-to-head; a file without it reads -1.
func test_the_recorder_writes_the_human_seat_at_all_together_only() -> void:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 4
	var at := ReplayRecorder.new()
	at.start(_state(4), 1, "solo_bot", "", _names(["A", "B", "C", "D"]), get_tree(), cfg, 2)
	var at_replay := ReplayData.load_from_file(_saved(at.finish(-1, "", 0)))
	assert_int(at_replay.human_seat).is_equal(2)

	var h2h := ReplayRecorder.new()
	h2h.start(_state(2), 1, "solo_bot", "HARD", _names(["A", "B"]), get_tree(), null, 1)
	var h2h_replay := h2h.finish(0, "", 0)
	assert_bool(h2h_replay.to_dict().has("human_seat")).is_false()
	assert_int(ReplayData.load_from_file(_saved(_four_seat_replay())).human_seat).is_equal(-1)
