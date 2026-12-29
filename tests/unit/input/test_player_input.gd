extends GdUnitTestSuite

## Tests for the PlayerInput decision port: base defaults, scripted answers,
## and the SignalPlayerInput request/resolve round trip (including
## synchronous-resolve-during-emit, the old deadlock case).

const Cards := preload("res://tests/fixtures/cards.gd")


# --- Base defaults (headless fallbacks) ---

func test_base_defaults_auto_pick_first() -> void:
	var input := PlayerInput.new()
	assert_int(await input.choose_option(0, ["a", "b"], "p")).is_equal(0)
	assert_int(await input.choose_option(0, [], "p")).is_equal(-1)
	var matching: Array[Dictionary] = [Cards.battle(1, 5000, "A"), Cards.battle(1, 5000, "B")]
	assert_str(str((await input.search_cards(0, matching, matching, "p", true)).get("id"))).is_equal("A")
	assert_bool((await input.search_cards(0, [], [], "p", true)).is_empty()).is_true()
	assert_int(await input.select_zone(0, 1, [3, 5], "p", false)).is_equal(3)
	assert_int(await input.select_zone(0, 1, [], "p", false)).is_equal(-1)
	assert_int(await input.select_hand_card(0, [2, 4], "p", false)).is_equal(2)
	assert_int(await input.choose_rankup(0, [], [1, 2], "p")).is_equal(1)


func test_base_select_zones_picks_first_n() -> void:
	var input := PlayerInput.new()
	assert_array(await input.select_zones(0, 1, [3, 5, 7], 2, false, "p")).contains_exactly([3, 5])
	# Count capped by available zones.
	assert_array(await input.select_zones(0, 1, [4], 3, false, "p")).contains_exactly([4])
	assert_array(await input.select_zones(0, 1, [], 2, false, "p")).is_empty()
	# Up-to mode: the aggressive fallback still takes the max.
	assert_array(await input.select_zones(0, 1, [2, 6], 2, true, "p")).contains_exactly([2, 6])


func test_base_hand_discard_defaults_to_back_of_hand() -> void:
	var input := PlayerInput.new()
	assert_array(await input.choose_hand_discards(0, 2, 5)).contains_exactly([4, 3])
	# Count capped by hand size.
	assert_array(await input.choose_hand_discards(0, 9, 2)).contains_exactly([1, 0])


func test_base_arrange_deck_keeps_original_order() -> void:
	var input := PlayerInput.new()
	var cards: Array[Dictionary] = [Cards.battle(1, 5000, "A"), Cards.battle(1, 5000, "B")]
	var result: Dictionary = await input.arrange_deck(0, cards, "p")
	assert_array(result["keep"]).is_equal(cards)
	assert_array(result["discard"]).is_empty()


# --- ScriptedPlayerInput ---

func test_scripted_answers_pop_in_order_then_fall_back() -> void:
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [2, 1]}
	assert_int(await input.choose_option(0, ["a", "b", "c"], "p")).is_equal(2)
	assert_int(await input.choose_option(0, ["a", "b", "c"], "p")).is_equal(1)
	# Queue empty -> base default (first option).
	assert_int(await input.choose_option(0, ["a", "b", "c"], "p")).is_equal(0)
	assert_int(input.count_calls("choose_option")).is_equal(3)


func test_scripted_records_call_details() -> void:
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [5]}
	var zone: int = await input.select_zone(1, 0, [3, 5, 7], "destroy a zone", true)
	assert_int(zone).is_equal(5)
	assert_int(input.calls.size()).is_equal(1)
	assert_str(str(input.calls[0]["kind"])).is_equal("select_zone")
	assert_int(int(input.calls[0]["player_id"])).is_equal(1)
	assert_array(input.calls[0]["valid"]).contains_exactly([3, 5, 7])


func test_scripted_calls_of_filters_by_kind_in_order() -> void:
	var input := ScriptedPlayerInput.new()
	await input.select_zone(0, 0, [1], "first", true)
	await input.choose_option(0, ["A", "B"] as Array[String], "between")
	await input.select_zone(1, 0, [2], "second", true)
	var zones := input.calls_of("select_zone")
	assert_array(zones.map(func(c: Dictionary) -> String: return c["prompt"])) \
		.contains_exactly(["first", "second"])
	assert_array(input.calls_of("search_cards")).is_empty()


func test_scripted_select_zones_coerces_json_floats() -> void:
	var input := ScriptedPlayerInput.new()
	# JSON round trips turn ints into floats — the scripted answer must re-int-ify.
	input.answers = {"select_zones": [[5.0, 3.0]]}
	var zones: Array[int] = await input.select_zones(0, 1, [3, 5, 7], 2, false, "destroy zones")
	assert_array(zones).contains_exactly([5, 3])
	assert_int(input.count_calls("select_zones")).is_equal(1)
	assert_int(int(input.calls[0]["count"])).is_equal(2)
	assert_bool(input.calls[0]["up_to"]).is_false()
	# Queue empty -> base default (first N).
	assert_array(await input.select_zones(0, 1, [3, 5, 7], 2, false, "p")).contains_exactly([3, 5])


# --- SignalPlayerInput ---

func test_signal_input_falls_back_when_unconnected() -> void:
	var input := SignalPlayerInput.new()
	assert_int(await input.choose_option(0, ["a", "b"], "p")).is_equal(0)
	assert_int(await input.select_zone(0, 1, [4], "p", false)).is_equal(4)
	# confirm_step with no listeners returns immediately (no hang).
	await input.confirm_step(0, "Draw", "auto_draw")


func test_signal_input_synchronous_resolve_during_emit() -> void:
	# A handler that answers during the request emit must not deadlock the await.
	var input := SignalPlayerInput.new()
	input.choice_requested.connect(func(_pid: int, _options: Array[String], _prompt: String) -> void:
		input.resolve_choice(0, 1))
	assert_int(await input.choose_option(0, ["a", "b"], "p")).is_equal(1)
	assert_array(input.pending_kinds()).is_empty()


func test_signal_input_deferred_resolve() -> void:
	var input := SignalPlayerInput.new()
	input.zone_target_requested.connect(func(_pid: int, _tpid: int, _zones: Array[int], _prompt: String, _skip: bool, _max_rank: int) -> void:
		input.resolve_zone_target.call_deferred(0, 7))
	assert_int(await input.select_zone(0, 1, [3, 7], "p", false)).is_equal(7)


func test_signal_input_zones_target_round_trip() -> void:
	var input := SignalPlayerInput.new()
	var seen: Array = []
	input.zones_target_requested.connect(func(_pid: int, _tpid: int, zones: Array[int], count: int, up_to: bool, _prompt: String, _constraints: Dictionary) -> void:
		seen.append([zones, count, up_to])
		var picks: Array[int] = [7, 3]
		input.resolve_zones_target.call_deferred(0, picks))
	assert_array(await input.select_zones(0, 1, [3, 5, 7], 2, false, "p")).contains_exactly([7, 3])
	assert_int(seen.size()).is_equal(1)
	assert_int(int(seen[0][1])).is_equal(2)
	assert_bool(seen[0][2]).is_false()


func test_signal_input_zones_target_falls_back_when_unconnected() -> void:
	var input := SignalPlayerInput.new()
	assert_array(await input.select_zones(0, 1, [4, 6], 2, false, "p")).contains_exactly([4, 6])


func test_signal_input_confirmation_round_trip() -> void:
	var input := SignalPlayerInput.new()
	var seen: Array = []
	input.confirmation_requested.connect(func(pid: int, prompt: String, setting: String) -> void:
		seen.append([pid, prompt, setting])
		input.resolve_confirmation(0))
	await input.confirm_step(0, "Draw 2 card(s)", "auto_draw")
	assert_int(seen.size()).is_equal(1)
	assert_int(int(seen[0][0])).is_equal(0)
	assert_str(str(seen[0][2])).is_equal("auto_draw")


func test_signal_input_unsolicited_resolve_ignored() -> void:
	var input := SignalPlayerInput.new()
	input.resolve_choice(0, 3)  # Nothing pending — must not crash or leave state behind.
	assert_array(input.pending_kinds()).is_empty()


func test_signal_input_drops_another_seats_late_answer() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#336: seat 1's late reveal answer
	# (e.g. a bot's, after its delay) while seat 0's reveal is pending leaves
	# seat 0's pending; only seat 0's own answer resolves it.
	var input := SignalPlayerInput.new()
	input.cards_revealed_requested.connect(_leave_reveal_open)
	var engine := WaitingEngine.new(input)
	@warning_ignore("redundant_await", "return_value_discarded")
	engine.run() # seat 0's reveal opens and waits
	input.resolve_cards_revealed(1)
	await get_tree().process_frame
	assert_bool(engine.finished).is_false()
	assert_array(input.pending_kinds()).contains_exactly(["cards_revealed"])
	assert_int(input.pending_seat("cards_revealed")).is_equal(0)
	input.resolve_cards_revealed(0)
	assert_bool(engine.finished).is_true()
	assert_array(input.pending_kinds()).is_empty()


func test_signal_input_settles_with_the_seat_asked() -> void:
	var input := SignalPlayerInput.new()
	var settled: Array = []
	input.decision_settled.connect(func(kind: String, seat: int) -> void: settled.append([kind, seat]))
	input.choice_requested.connect(func(pid: int, _options: Array[String], _prompt: String) -> void:
		input.resolve_choice.call_deferred(pid, 1))
	assert_int(await input.choose_option(2, ["a", "b"], "p")).is_equal(1)
	assert_array(settled).contains_exactly([["choice", 2]])


func test_signal_input_confirmation_is_the_asked_seats() -> void:
	# confirm_step asks the turn player, and confirmation_requested carries it.
	var input := SignalPlayerInput.new()
	var asked: Array[int] = []
	var pending_after_wrong_seat: Array = []
	var settled: Array = []
	input.decision_settled.connect(func(kind: String, seat: int) -> void: settled.append([kind, seat]))
	input.confirmation_requested.connect(func(pid: int, _prompt: String, _setting: String) -> void:
		asked.append(pid)
		input.resolve_confirmation(0) # not the asked seat: dropped
		pending_after_wrong_seat.append(input.pending_seat("confirmation"))
		input.resolve_confirmation.call_deferred(pid))
	await input.confirm_step(1, "Draw", "auto_draw")
	assert_array(asked).contains_exactly([1])
	assert_array(pending_after_wrong_seat).contains_exactly([1]) # still seat 1's, unresolved
	assert_array(settled).contains_exactly([["confirmation", 1]])
	assert_array(input.pending_kinds()).is_empty()


func test_teardown_during_a_pending_choice_settles_nothing() -> void:
	var input := SignalPlayerInput.new()
	var settled: Array = []
	input.decision_settled.connect(func(kind: String, seat: int) -> void: settled.append([kind, seat]))
	input.choice_requested.connect(func(_pid: int, _options: Array[String], _prompt: String) -> void:
		input.teardown.call_deferred())
	var answer: int = await input.choose_option(0, ["a", "b"], "p")
	assert_int(answer).is_equal(0) # the PlayerInput default
	assert_array(settled).is_empty()


func test_signal_input_hand_discard_round_trip() -> void:
	var input := SignalPlayerInput.new()
	input.hand_discard_requested.connect(func(_pid: int, _count: int) -> void:
		var picks: Array[int] = [0, 2]
		input.resolve_hand_discard(0, picks))
	assert_array(await input.choose_hand_discards(0, 2, 5)).contains_exactly([0, 2])


func test_signal_input_arrange_round_trip() -> void:
	var input := SignalPlayerInput.new()
	var a := Cards.battle(1, 5000, "A")
	var b := Cards.battle(1, 5000, "B")
	input.deck_arrange_requested.connect(func(_pid: int, _cards: Array[Dictionary], _prompt: String) -> void:
		var keep: Array[Dictionary] = [b]
		var discard: Array[Dictionary] = [a]
		input.resolve_deck_arrange(0, keep, discard))
	var cards: Array[Dictionary] = [a, b]
	var result: Dictionary = await input.arrange_deck(0, cards, "p")
	assert_str(str(result["keep"][0].get("id"))).is_equal("B")
	assert_str(str(result["discard"][0].get("id"))).is_equal("A")


# --- Teardown releases suspended decisions (hunterdurbin/godzilla-sim-issue-tracker#192) ---

## An engine object awaiting a decision, as the match's effect coroutines do.
class WaitingEngine extends RefCounted:
	var input: SignalPlayerInput
	var finished: bool = false

	func _init(p_input: SignalPlayerInput) -> void:
		input = p_input

	func run() -> void:
		# Engine coroutines keep their handler / context in locals; a
		# suspended frame holds its locals strongly.
		var handler: WaitingEngine = self
		await input.acknowledge_reveal(0, [], "Revealed")
		handler.finished = true


func _leave_reveal_open(_pid: int, _cards: Array[Dictionary], _title: String) -> void:
	pass # the board was freed before anyone answered


func test_teardown_frees_a_decision_left_unanswered() -> void:
	# A match left while a decision is open (e.g. a reveal shown during the
	# bot's turn): the coroutine awaiting it holds the engine, and the input's
	# signal holds the coroutine. Teardown must break that cycle.
	var input := SignalPlayerInput.new()
	input.cards_revealed_requested.connect(_leave_reveal_open)
	var engine := WaitingEngine.new(input)
	@warning_ignore("redundant_await", "return_value_discarded")
	engine.run() # suspends on the open reveal
	var engine_ref: WeakRef = weakref(engine)
	var input_ref: WeakRef = weakref(input)
	assert_array(input.pending_kinds()).contains_exactly(["cards_revealed"])

	input.teardown()
	engine = null
	input = null

	assert_object(engine_ref.get_ref()).is_null()
	assert_object(input_ref.get_ref()).is_null()


func _leave_choice_open(_pid: int, _options: Array[String], _prompt: String) -> void:
	pass


func _leave_card_select_open(_pid: int, _matching: Array[Dictionary], _all: Array[Dictionary], _prompt: String, _min: int, _max: int) -> void:
	pass


## Asks two decisions and records the answers once they come back.
class AnswerRecorder extends RefCounted:
	var choice: int = -2
	var picked: Array[Dictionary] = []
	var picked_answered: bool = false

	func ask_choice(input: SignalPlayerInput) -> void:
		choice = await input.choose_option(0, ["a", "b"], "p")

	func ask_cards(input: SignalPlayerInput, matching: Array[Dictionary]) -> void:
		picked = await input.select_cards(0, matching, matching, "p", 1, 1)
		picked_answered = true


func test_teardown_answers_open_decisions_with_the_defaults() -> void:
	# The resumed engine gets the answer an unconnected input gives, typed as
	# the decision returns it.
	var input := SignalPlayerInput.new()
	input.choice_requested.connect(_leave_choice_open)
	input.card_select_requested.connect(_leave_card_select_open)
	var matching: Array[Dictionary] = [Cards.battle(1, 5000, "A"), Cards.battle(1, 5000, "B")]
	var recorder := AnswerRecorder.new()
	@warning_ignore("redundant_await", "return_value_discarded")
	recorder.ask_choice(input)
	@warning_ignore("redundant_await", "return_value_discarded")
	recorder.ask_cards(input, matching)
	assert_int(recorder.choice).is_equal(-2) # still open

	input.teardown()

	assert_int(recorder.choice).is_equal(0)
	assert_bool(recorder.picked_answered).is_true()
	assert_array(recorder.picked).has_size(1)
