extends GdUnitTestSuite

## A bot at an All Together table answers the engine's choose-opponent prompt
## (hunterdurbin/godzilla-sim-issue-tracker#270): GameSession.setup_bots wires
## BotPlayer._on_opponent_choice_requested, so SignalPlayerInput.choose_opponent
## (a tied counter opponent, a SINGLE-scope effect) is answered instead of
## waiting forever. The ask is never awaited directly, so a regression fails
## the test by timeout instead of hanging the suite.

const BOT := 1
const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _tree: SessionTree
var _session: GameSession
var _answer: int = -99
var _answered: bool = false


func before_test() -> void:
	_answer = -99
	_answered = false
	_tree = SessionTree.new(self)
	_session = _tree.session


func after_test() -> void:
	if _session.turn_manager != null:
		_session.discard_match()
	_tree.board.free()


func _ask_as_bot(candidates: Array[int], kind: PlayerInput.OpponentChoice) -> void:
	var pin: SignalPlayerInput = _session.player_input
	var answer: int = await pin.choose_opponent(BOT, candidates, "counter", kind)
	_answer = answer
	_answered = true


func test_a_bot_answers_a_tied_counter_opponent_choice_at_a_three_seat_table() -> void:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 3
	var fills: Array[TableView.Fill] = [TableView.Fill.new(TableView.SeatKind.LOCAL),
			TableView.Fill.new(TableView.SeatKind.BOT), TableView.Fill.new(TableView.SeatKind.LOCAL)]
	_session.table.bind(fills, 0)
	_session.start_host_session(CardData, 0, {}, cfg)
	var bots := _session.setup_bots(0)
	assert_int(bots.size()).is_equal(1)
	var bot := bots[0]
	bot.config.action_delay = 0.0
	# An inert stand-in for the board's BoardAsks listener (which returns early
	# for an automated seat): it makes the connection list non-empty, which is
	# what used to hang the ask.
	_session.player_input.opponent_choice_requested.connect(
		func(_pid: int, _c: Array[int], _p: String, _k: PlayerInput.OpponentChoice) -> void: pass)

	_ask_as_bot([0, 2] as Array[int], PlayerInput.OpponentChoice.PLAYER)
	for _i in 120:
		if _answered:
			break
		await get_tree().process_frame

	assert_bool(_answered).is_true()
	assert_bool(_answer in [0, 2]).is_true()
