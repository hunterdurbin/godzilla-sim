extends GdUnitTestSuite

## The host blanks the ids of hidden cards before log tokens join the state
## broadcast, while its replay recorder keeps the full token
## (hunterdurbin/godzilla-sim-issue-tracker#123 rows 17–18, #126).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const LogTokens := preload("res://tests/fixtures/log_tokens.gd")

const SEARCHED := "EBP04-072_0_1"


func _of_type(tokens: Array, type: String) -> Array:
	return LogTokens.entries(tokens).filter(func(t: Dictionary) -> bool: return t.get("type") == type)


func test_envelope_has_no_hidden_card_id_but_the_recorder_does() -> void:
	var found := Cards.battle(3, 3000, SEARCHED)
	var state := States.make_state({"p0": {"main_deck": [found, Cards.battle(1, 1000, "X")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [found]}
	var tm := States.make_turn_manager(state, input)
	# GameSession._ready checks its scene contract (GameBoard parent,
	# MultiplayerSync child); satisfy it so the test runs clean.
	var board: Node = auto_free(Node.new())
	board.name = "GameBoard"
	var game_session := GameSession.new()
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	game_session.add_child(sync)
	board.add_child(game_session)
	add_child(board)
	game_session.turn_manager = tm
	game_session.events = tm.events
	var recorder := game_session.setup_replay_recorder(false)
	# The host's boards hand every token to the sync (LogChat / HeadlessBoard).
	var handler := tm.effect_handler
	handler.log_message.connect(sync.queue_log_token)

	# Seat 0's "search your deck for 1 card, add it to your hand" (no reveal).
	var card: Dictionary = await handler.search_deck(0, func(_c: Dictionary) -> bool: return true, "")
	handler.add_card_to_hand(0, card)

	var sent := _of_type(sync.pending_log_tokens, "effect_added_card_to_hand")
	assert_int(sent.size()).is_equal(1)
	assert_str(var_to_str(sync.pending_log_tokens)).not_contains("EBP04-072")
	# The opponent's client reads "1 card".
	assert_str(GameLog.render_plain(sent[0], 1)).ends_with("added 1 card to hand")

	recorder.on_state_changed()  # finish flushes the pending snapshot
	var replay := recorder.finish(-1, "", 0)
	var recorded: Array = []
	for snap: Dictionary in replay.snapshots:
		recorded.append_array(snap.get("log_lines", []))
	var kept := _of_type(recorded, "effect_added_card_to_hand")
	assert_int(kept.size()).is_equal(1)
	assert_str(str(kept[0].get("card_id"))).is_equal(SEARCHED)
	game_session.turn_manager = null
	tm.teardown()
