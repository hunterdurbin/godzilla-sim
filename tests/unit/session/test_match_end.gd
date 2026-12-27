extends GdUnitTestSuite

## MatchHost runs the match end (hunterdurbin/godzilla-sim-issue-tracker#365):
## the final state, the pending prompt closed, the result, the replay, the
## stats report, then match_ended, on which the boards react. Driven here at
## every kind of table with what goes out recorded.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const LOCAL := TableView.SeatKind.LOCAL
const REMOTE := TableView.SeatKind.REMOTE
const BOT := TableView.SeatKind.BOT
const SCRIPTED := TableView.SeatKind.SCRIPTED
const RESULT := "_rpc_receive_game_ended"


## Notes each step of the end in `steps`, sending nothing.
class StepSync extends MultiplayerSync:
	var steps: Array[String] = []
	var held: Array[PackedByteArray] = []
	## Whether a remote prompt was open as the result went out.
	var prompt_open_at_result: bool = false

	func send_to_seat(_seat: int, rpc_method: Callable, _args: Array = []) -> void:
		steps.append(String(rpc_method.get_method()))

	func send_to_peers(rpc_method: Callable, _args: Array = []) -> void:
		steps.append(String(rpc_method.get_method()))
		if rpc_method.get_method() == RESULT:
			prompt_open_at_result = prompts.is_open()

	func broadcast_state() -> void:
		steps.append("broadcast")

	func flush_broadcast() -> void:
		steps.append("flush")

	func hold_replay(compressed: PackedByteArray) -> void:
		steps.append("hold")
		held.append(compressed)


## Notes its save among the steps and keeps no file.
class StepRecorder extends ReplayRecorder:
	var _steps: Array[String]

	func _init(steps: Array[String]) -> void:
		_steps = steps

	func save() -> String:
		_steps.append("save")
		return ""


var _tree: SessionTree
var _session: GameSession
var _sync: StepSync
var _host: MatchHost
var _reports: Array[Dictionary] = []
var _ended: Array = []
## What the board answers for the stats report ({}: not reported).
var _details: Dictionary = {}
var _bot_seed_before: int = -1


func before_test() -> void:
	_bot_seed_before = NetworkManager.bot_seed
	_reports = []
	_ended = []
	_details = {"is_public": true, "reporter": "tester"}
	_sync = StepSync.new()
	_tree = SessionTree.new(self, false, null, _sync)
	_session = _tree.session
	_host = _session.host_match(LocalSeats.new(), func(_seat: int) -> bool: return false,
			func() -> Dictionary: return _details)
	_host.upload_stats = _record_report
	_host.match_ended.connect(func(winner: int, reason: String) -> void:
		_sync.steps.append("match_ended")
		_ended.append([winner, reason]))


func after_test() -> void:
	_session.discard_match()
	NetworkManager.bot_seed = _bot_seed_before
	_tree.board.free()


## Stands in for StatsUploader.upload_game_result.
func _record_report(_state: GameState, winner: int, reason: String, first: int, elapsed: Array[int],
		_total: int, is_disconnect: bool, details: Dictionary) -> void:
	_sync.steps.append("report")
	_reports.append({"winner": winner, "reason": reason, "first": first, "elapsed": elapsed,
			"is_disconnect": is_disconnect, "details": details})


## Plays a match at a table filled as `kinds` up to its first turn, then
## forgets the steps so far.
func _play(kinds: Array, viewer: int, config: SessionConfig = SessionConfig.new()) -> void:
	var fills: Array[TableView.Fill] = []
	for kind: TableView.SeatKind in kinds:
		fills.append(TableView.Fill.new(kind))
	_session.table.bind(fills, viewer)
	_host.start(config)
	_choose_first()
	if _session.replay_recorder != null:
		_session.replay_recorder = StepRecorder.new(_sync.steps)
		_session.setup_replay_recorder()
	_sync.steps.clear()


func _choose_first() -> void:
	if _host.chooser() >= 0:
		_host.first_player_chosen(_host.chooser(), 1)


# --- The order, per table ---

func test_a_player_host_runs_every_step_then_announces() -> void:
	_play([LOCAL, REMOTE], 0)

	_host.concede(1)

	assert_array(_sync.steps).is_equal(["broadcast", "flush", RESULT, "save", "hold", "report", "match_ended"])
	assert_array(_ended).is_equal([[0, GameLog.concede_reason_key(1)]])


func test_the_dedicated_server_keeps_no_replay() -> void:
	_play([REMOTE, REMOTE], -1)

	_host.concede(0)

	assert_array(_sync.steps).is_equal(["broadcast", "flush", RESULT, "report", "match_ended"])


func test_a_table_with_no_remote_seat_sends_and_holds_nothing() -> void:
	_details = {}
	for kinds: Array in [[LOCAL, LOCAL], [LOCAL, BOT]]:
		_play(kinds, 0)

		_host.concede(0)

		assert_array(_sync.steps).not_contains([RESULT, "hold", "report"])
		assert_array(_sync.steps.slice(-2)).is_equal(["save", "match_ended"])


func test_a_lesson_keeps_no_replay_and_no_stats() -> void:
	_details = {}
	var config := SessionConfig.new()
	config.is_lesson = true
	config.scripted_seats = [1] as Array[int]
	_play([LOCAL, SCRIPTED], 0, config)

	_host.concede(0)

	assert_array(_sync.steps).not_contains([RESULT, "save", "hold", "report"])
	assert_array(_ended).has_size(1)


func test_the_open_prompt_is_closed_before_the_result() -> void:
	_play([LOCAL, REMOTE], 0)
	_sync.prompts.open(&"confirmation", 1, {&"prompt": "STR_DRAW", &"setting": "auto_draw"})

	_host.concede(0)

	assert_bool(_sync.prompt_open_at_result).is_false()
	assert_bool(_sync.prompts.is_open()).is_false()


# --- The replay ---

func test_the_held_replay_is_the_finished_one() -> void:
	_play([LOCAL, REMOTE], 0)

	_host.claim_win(0)

	var json := _sync.held[0].decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	var replay := ReplayData.new()
	replay.from_dict(JSON.parse_string(json))
	assert_int(replay.winner_id).is_equal(0)
	assert_str(replay.win_reason).is_equal(TurnManager.REASON_OPPONENT_DISCONNECTED)
	assert_int(replay.first_player_id).is_equal(1)


# --- The stats report ---

func test_the_report_holds_the_boards_details_and_the_matchs_own() -> void:
	var config := SessionConfig.new()
	config.format = "unrestricted"
	config.deck_names = ["One", "Two"]
	config.decklists = [{"main_entries": [], "monster_deck": []}, null]
	_play([LOCAL, REMOTE], 0, config)

	_host.concede(1)

	assert_int(_reports[0]["winner"]).is_equal(0)
	assert_int(_reports[0]["first"]).is_equal(1)
	assert_bool(_reports[0]["is_disconnect"]).is_false()
	assert_dict(_reports[0]["details"]).is_equal({"is_public": true, "reporter": "tester",
			"format": "unrestricted", "deck_names": config.deck_names, "decklists": config.decklists})


func test_a_claimed_win_is_reported_as_a_disconnect() -> void:
	_play([LOCAL, REMOTE], 0)

	_host.claim_win(0)

	assert_bool(_reports[0]["is_disconnect"]).is_true()


func test_a_board_that_says_no_is_not_reported() -> void:
	_details = {}
	_play([LOCAL, REMOTE], 0)

	_host.concede(1)

	assert_array(_reports).is_empty()
	assert_array(_ended).has_size(1)


## The report names the starting player, and nobody started.
func test_a_match_with_no_first_player_is_not_reported() -> void:
	_session.table.bind([TableView.Fill.new(LOCAL), TableView.Fill.new(REMOTE)] as Array[TableView.Fill], 0)
	_host.start(SessionConfig.new())

	_host.concede(1)

	assert_int(_host.chooser()).is_equal(-1)
	assert_array(_reports).is_empty()
	assert_array(_ended).has_size(1)


func test_each_match_ends_and_is_reported_once() -> void:
	_play([LOCAL, REMOTE], 0)
	_host.concede(1)
	_session.turn_manager.game_ended.emit(1, "again")
	assert_array(_reports).has_size(1)
	assert_array(_ended).has_size(1)

	_host.restart(SessionConfig.new())
	_choose_first()
	_host.concede(0)

	assert_array(_reports).has_size(2)
	assert_array(_ended).has_size(2)
	assert_int(_reports[1]["winner"]).is_equal(1)
