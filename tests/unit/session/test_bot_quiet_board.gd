extends GdUnitTestSuite

## A bot waits for a Quiet board before each answer
## (hunterdurbin/godzilla-sim-issue-tracker#256): BotPlayer._delay awaits the
## board's PresentationGate first, woken by its change signal and capped by
## `quiet_board_ceiling` (a warning and a counted hit), then its own
## action_delay. No gate: no wait. GameSession.setup_bot hands every bot the
## session's gate. Every wait here is polled by frames, so a regression fails
## by its assert instead of hanging the suite.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _done: bool = false


func before_test() -> void:
	_done = false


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
	var gate := PresentationGate.new()
	var seen: Array[bool] = []
	gate.busy_changed.connect(func(busy: bool) -> void: seen.append(busy))
	gate.set_busy(&"a", true)
	gate.set_busy(&"b", true)
	gate.set_busy(&"a", false)
	assert_bool(gate.is_busy()).is_true()
	gate.set_busy(&"b", false)
	assert_bool(gate.is_busy()).is_false()
	gate.set_busy(&"b", false)
	assert_array(seen).is_equal([true, false])


func test_a_watched_signal_feeds_the_gate() -> void:
	var gate := PresentationGate.new()
	var source := FakeSource.new()
	gate.watch(&"fake", source.busy_changed, true)
	assert_bool(gate.is_busy()).is_true()
	source.busy_changed.emit(false)
	assert_bool(gate.is_busy()).is_false()
	source.busy_changed.emit(true)
	assert_bool(gate.is_busy()).is_true()


func test_a_bot_waits_while_the_board_is_busy_and_resumes_when_it_quiets() -> void:
	var gate := PresentationGate.new()
	gate.set_busy(&"card_flights", true)
	var bot := _bot(gate)
	_pause(bot)
	await _frames(10)
	assert_bool(_done).is_false()

	gate.set_busy(&"card_flights", false)
	await _wait_done(10)
	assert_bool(_done).is_true()
	assert_int(bot.quiet_board_ceiling_hits).is_equal(0)


func test_a_bot_keeps_waiting_when_the_board_turns_busy_again_before_it_wakes() -> void:
	var gate := PresentationGate.new()
	gate.set_busy(&"card_flights", true)
	_pause(_bot(gate))
	await _frames(2)
	# One flight group ends and the next starts in the same frame.
	gate.set_busy(&"card_flights", false)
	gate.set_busy(&"card_flights", true)
	await _frames(10)
	assert_bool(_done).is_false()

	gate.set_busy(&"card_flights", false)
	await _wait_done(10)
	assert_bool(_done).is_true()


func test_a_bot_acts_anyway_at_the_ceiling_and_counts_the_hit() -> void:
	var gate := PresentationGate.new()
	gate.set_busy(&"card_flights", true)
	var bot := _bot(gate)
	bot.quiet_board_ceiling = 0.2
	_pause(bot)
	await _frames(2)
	assert_bool(_done).is_false()

	await _wait_done(120)
	assert_bool(_done).is_true()
	assert_int(bot.quiet_board_ceiling_hits).is_equal(1)
	assert_bool(gate.is_busy()).is_true()


func test_the_ceiling_is_about_three_seconds() -> void:
	assert_float(BotPlayer.new().quiet_board_ceiling).is_equal(3.0)


func test_without_a_gate_a_bot_only_pauses_its_own_delay() -> void:
	var bot := _bot(null)
	_pause(bot)
	await _wait_done(3)
	assert_bool(_done).is_true()
	assert_int(bot.quiet_board_ceiling_hits).is_equal(0)


func test_setup_bot_hands_the_bot_the_sessions_gate() -> void:
	var tree := SessionTree.new(self)
	var session := tree.session
	var gate := PresentationGate.new()
	session.presentation_gate = gate
	session.start_host_session(CardData, 0, {}, SessionConfig.new())
	var bot := session.setup_bot(0)
	assert_object(bot.presentation_gate).is_same(gate)
	session.discard_match()
	tree.board.free()


func test_setup_bot_without_a_board_gate_leaves_the_bot_ungated() -> void:
	var tree := SessionTree.new(self)
	var session := tree.session
	session.start_host_session(CardData, 0, {}, SessionConfig.new())
	var bot := session.setup_bot(0)
	assert_object(bot.presentation_gate).is_null()
	session.discard_match()
	tree.board.free()


class FakeSource extends RefCounted:
	signal busy_changed(busy: bool)
