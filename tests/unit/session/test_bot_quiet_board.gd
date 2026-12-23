extends GdUnitTestSuite

## A bot waits for a Quiet board before each answer
## (hunterdurbin/godzilla-sim-issue-tracker#256): BotPlayer._delay awaits the
## board's PresentationGate first, woken by its changes and capped by
## `quiet_board_ceiling` (a warning, `quiet_board_ceiling_hit`), then its own
## action_delay. No gate: no wait. GameSession.setup_bots hands every bot the
## session's gate. Every wait is bounded (frames or milliseconds), so a
## regression fails by its assert instead of hanging the suite; after_test
## quiets the test's gate, so no bot is left waiting into the next test.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _done: bool = false
var _gate: PresentationGate = null


func before_test() -> void:
	_done = false
	_gate = PresentationGate.new()


func after_test() -> void:
	# Release a bot still waiting (an assert that failed early): quiet every
	# source, so its wait ends and the coroutine finishes here, not later.
	for source: StringName in [&"card_flights", &"turn_toast", &"a", &"b", &"fake"]:
		_gate.set_busy(source, false)
	await get_tree().process_frame
	await get_tree().process_frame


func _bot(gate: PresentationGate) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.scene_tree = get_tree()
	bot.config.action_delay = 0.0
	bot.presentation_gate = gate
	return bot


## Run the bot's pre-answer pause, flagging `_done` when it ends.
func _pause(bot: BotPlayer) -> void:
	await bot._delay()
	_done = true


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _wait_done(max_frames: int) -> void:
	for _i in max_frames:
		if _done:
			return
		await get_tree().process_frame


func test_the_gate_is_busy_while_any_source_plays() -> void:
	var seen: Array[bool] = []
	_gate.busy_changed.connect(func(busy: bool) -> void: seen.append(busy))
	_gate.set_busy(&"a", true)
	_gate.set_busy(&"b", true)
	_gate.set_busy(&"a", false)
	assert_bool(_gate.is_busy()).is_true()
	_gate.set_busy(&"b", false)
	assert_bool(_gate.is_busy()).is_false()
	_gate.set_busy(&"b", false)
	assert_array(seen).is_equal([true, false])


func test_a_watched_signal_feeds_the_gate() -> void:
	var source := FakeSource.new()
	_gate.watch(&"fake", source.busy_changed, true)
	assert_bool(_gate.is_busy()).is_true()
	source.busy_changed.emit(false)
	assert_bool(_gate.is_busy()).is_false()
	source.busy_changed.emit(true)
	assert_bool(_gate.is_busy()).is_true()


func test_a_bot_waits_while_the_board_is_busy_and_resumes_when_it_quiets() -> void:
	_gate.set_busy(&"card_flights", true)
	var bot := _bot(_gate)
	_pause(bot)
	await _frames(10)
	assert_bool(_done).is_false()

	_gate.set_busy(&"card_flights", false)
	await _wait_done(10)
	assert_bool(_done).is_true()
	assert_int(bot.quiet_board_ceiling_hits).is_equal(0)


func test_a_bot_keeps_waiting_when_the_board_turns_busy_again_before_it_wakes() -> void:
	_gate.set_busy(&"card_flights", true)
	_pause(_bot(_gate))
	await _frames(2)
	# One flight group ends and the next starts in the same frame.
	_gate.set_busy(&"card_flights", false)
	_gate.set_busy(&"card_flights", true)
	await _frames(10)
	assert_bool(_done).is_false()

	_gate.set_busy(&"card_flights", false)
	await _wait_done(10)
	assert_bool(_done).is_true()


func test_a_bot_acts_anyway_at_the_ceiling_with_a_warning() -> void:
	_gate.set_busy(&"card_flights", true)
	var bot := _bot(_gate)
	bot.quiet_board_ceiling = 0.2
	var warnings: Array[String] = []
	bot.quiet_board_ceiling_hit.connect(func(message: String) -> void: warnings.append(message))
	var started := Time.get_ticks_msec()
	_pause(bot)
	await await_millis(100)
	assert_bool(_done).is_false()

	while not _done and Time.get_ticks_msec() - started < 2000:
		await get_tree().process_frame
	assert_bool(_done).is_true()
	assert_int(Time.get_ticks_msec() - started).is_greater_equal(200)
	assert_int(bot.quiet_board_ceiling_hits).is_equal(1)
	assert_array(warnings).has_size(1)
	if warnings.size() == 1:
		assert_str(warnings[0]).contains("still busy after 0.2 s")
	assert_bool(_gate.is_busy()).is_true()


func test_without_a_gate_a_bot_only_pauses_its_own_delay() -> void:
	var bot := _bot(null)
	_pause(bot)
	await _wait_done(3)
	assert_bool(_done).is_true()
	assert_int(bot.quiet_board_ceiling_hits).is_equal(0)


func _bot_session(tree: SessionTree) -> GameSession:
	var fills: Array[TableView.Fill] = [TableView.Fill.new(TableView.SeatKind.LOCAL),
			TableView.Fill.new(TableView.SeatKind.BOT)]
	tree.session.table.bind(fills, 0)
	return tree.session


func test_setup_bots_hands_each_bot_the_sessions_gate() -> void:
	var tree := SessionTree.new(self)
	var session := _bot_session(tree)
	session.presentation_gate = _gate
	session.start_host_session(CardData, 0, {}, SessionConfig.new())
	var bot := session.setup_bots(0)[0]
	assert_object(bot.presentation_gate).is_same(_gate)
	session.discard_match()
	tree.board.free()


func test_setup_bots_without_a_board_gate_leaves_the_bot_ungated() -> void:
	var tree := SessionTree.new(self)
	var session := _bot_session(tree)
	session.start_host_session(CardData, 0, {}, SessionConfig.new())
	var bot := session.setup_bots(0)[0]
	assert_object(bot.presentation_gate).is_null()
	session.discard_match()
	tree.board.free()


class FakeSource extends RefCounted:
	signal busy_changed(busy: bool)
