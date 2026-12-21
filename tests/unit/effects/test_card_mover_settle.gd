extends GdUnitTestSuite

## CardMover's pile traffic ends with one change finish (ADR 0013,
## hunterdurbin/godzilla-sim-issue-tracker#262 T2b step 2): the write, then
## ChangeFinish.settle / settle_all of a Change.hand_discard / draw / pile /
## return_from_discard / deck_put / reveal, which runs log → card flight →
## signal → report. The hand discard, the discards and adds, the deck puts
## and the shuffles into the deck now log before they fly (they used to fly
## first).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const FinishSpy := preload("res://tests/fixtures/change_finish_spy.gd")

const SRC := "SRC"


## A session over p0 (`p0` its options) tracing log lines, card flights
## (with their group), cards_discarded_from_hand and cards_drawn, with
## CardMover's change finish spied on (FinishSpy, its reports on a
## ReportSpy: nothing really enters standby), inside the card code of p0's
## SRC (CheckTiming.open_controller), which the lines and reports name.
func _traced(p0: Dictionary = {}) -> Dictionary:
	var state := States.make_state({"p0": p0})
	var s := States.make_session(state)
	s["state"] = state
	var handler: EffectHandler = s["effect_handler"]
	var trace: Array[String] = []
	var groups: Array[int] = []
	s["trace"] = trace
	s["groups"] = groups
	handler.log_message.connect(func(token: Dictionary) -> void:
		trace.append("log:%s" % token.get("type")))
	handler.events.card_flight.connect(func(flight: Dictionary) -> void:
		groups.append(int(flight[CardFlight.KEY_GROUP]))
		trace.append("flight:%s" % flight[CardFlight.KEY_CAUSE]))
	handler.events.cards_discarded_from_hand.connect(func(pid: int, cards: Array) -> void:
		trace.append("signal:cards_discarded_from_hand(%d,%d)" % [pid, cards.size()]))
	handler.events.cards_drawn.connect(func(pid: int, count: int) -> void:
		trace.append("signal:cards_drawn(%d,%d)" % [pid, count]))
	var finish_spy := FinishSpy.new(trace)
	finish_spy.wire(handler)
	finish_spy.dispatcher = FinishSpy.ReportSpy.new(trace)
	handler.mover.change_finish = finish_spy
	s["spy"] = finish_spy
	s["saved"] = handler.check_timing.open_controller(0, {"id": SRC})
	return s


func _teardown(s: Dictionary) -> void:
	var handler: EffectHandler = s["effect_handler"]
	handler.check_timing.close_controller(s["saved"])
	(s["spy"] as FinishSpy).unwire()
	(s["action_handler"] as ActionHandler).teardown()
	handler.teardown()


func _mover(s: Dictionary) -> CardMover:
	return (s["effect_handler"] as EffectHandler).mover


func _p0(s: Dictionary) -> PlayerState:
	return (s["state"] as GameState).players[0]


## The trace from the first settle on (what a setup step traced dropped).
func _from_settle(s: Dictionary, kind: String) -> Array[String]:
	var trace: Array[String] = s["trace"]
	return trace.slice(trace.find("settle:%s" % kind))


func test_an_effect_hand_discard_logs_before_it_flies() -> void:
	var s := _traced({"hand": [Cards.battle(1, 5000, "H1")]})
	var card: Dictionary = _p0(s).hand[0]

	_mover(s).discard_from_hand(0, [card], CardMover.DiscardCause.EFFECT)

	assert_array(s["trace"]).is_equal(["settle:HAND_DISCARD", "log:effect_discarded_cards", "flight:effect_discard",
			"signal:cards_discarded_from_hand(0,1)",
			"report:hand_cards_discarded_batch(0,1,%d,0)" % CardMover.DiscardCause.EFFECT, "settled:HAND_DISCARD"])
	assert_array(_p0(s).discard_pile).contains([card])
	_teardown(s)


func test_a_gain_rage_discard_logs_nothing_and_is_no_effects() -> void:
	var s := _traced({"hand": [Cards.battle(1, 5000, "H1")]})

	_mover(s).discard_from_hand(0, [_p0(s).hand[0]], CardMover.DiscardCause.GAIN_RAGE)

	assert_array(s["trace"]).is_equal(["settle:HAND_DISCARD", "flight:rage_discard",
			"signal:cards_discarded_from_hand(0,1)",
			"report:hand_cards_discarded_batch(0,1,%d,-1)" % CardMover.DiscardCause.GAIN_RAGE, "settled:HAND_DISCARD"])
	_teardown(s)


func test_an_effect_draw_settles_one_draw() -> void:
	var s := _traced({"main_deck": [Cards.battle(1, 5000, "D1"), Cards.battle(1, 5000, "D2")]})

	assert_int(_mover(s).draw_cards(0, 2).size()).is_equal(2)

	assert_array(s["trace"]).is_equal(["settle:DRAW", "log:cards_drawn", "flight:draw", "signal:cards_drawn(0,2)",
			"report:cards_drawn(0,2,%s)" % SRC, "settled:DRAW"])
	_teardown(s)


func test_a_draw_from_an_empty_deck_settles_the_reshuffle_first() -> void:
	var s := _traced()
	_p0(s).add_cards_to_discard([Cards.battle(1, 5000, "X1")])

	assert_int(_mover(s).draw_cards(0, 1).size()).is_equal(1)

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "log:effect_shuffled_discard_into_deck",
			"flight:deck_refill", "flight:deck_shuffle", "settled:DECK_PUT",
			"settle:DRAW", "log:cards_drawn", "flight:draw", "signal:cards_drawn(0,1)",
			"report:cards_drawn(0,1,%s)" % SRC, "settled:DRAW"])
	_teardown(s)


func test_a_mill_settles_one_silent_pile_change() -> void:
	var s := _traced({"main_deck": [Cards.battle(1, 5000, "D1")]})

	assert_int(_mover(s).mill(0, 1).size()).is_equal(1)

	assert_array(s["trace"]).is_equal(["settle:PILE", "flight:effect_discard", "settled:PILE"])
	_teardown(s)


func test_a_reveal_settles_a_reveal_per_place_in_one_group() -> void:
	var s := _traced({"hand": [Cards.battle(1, 5000, "H1")], "main_deck": [Cards.battle(1, 5000, "D1")]})
	var cards: Array[Dictionary] = [_p0(s).hand[0], _p0(s).main_deck[0]]

	_mover(s).reveal(cards)

	assert_array(s["trace"]).is_equal(["settle:REVEAL", "settle:REVEAL", "flight:reveal", "flight:reveal",
			"settled:REVEAL", "settled:REVEAL"])
	var groups: Array[int] = s["groups"]
	assert_int(groups[0]).is_equal(groups[1])
	_teardown(s)


func test_cards_added_to_the_hand_log_before_they_fly_as_one_group() -> void:
	# One card off each player's deck: two places, two changes, one line,
	# one flight group.
	var s := _traced({"main_deck": [Cards.battle(1, 5000, "D1")]})
	var state: GameState = s["state"]
	state.players[1].main_deck.append(Cards.battle(1, 5000, "E1"))
	var taken: Array[Dictionary] = []
	taken.append_array(_mover(s).take_deck_top(0, 1))
	taken.append_array(_mover(s).take_deck_top(1, 1))

	_mover(s).add_cards_to_hand(0, taken)

	assert_array(_from_settle(s, "PILE")).is_equal(["settle:PILE", "settle:PILE", "log:effect_added_cards_to_hand",
			"flight:add_to_hand", "flight:add_to_hand", "settled:PILE", "settled:PILE"])
	var groups: Array[int] = s["groups"]
	assert_int(groups[-1]).is_equal(groups[-2])
	_teardown(s)


func test_a_card_added_to_the_hand_logs_before_it_flies() -> void:
	var s := _traced({"main_deck": [Cards.battle(1, 5000, "D1")]})
	var taken := _mover(s).take_deck_top(0, 1)

	_mover(s).add_card_to_hand(0, taken[0])

	assert_array(_from_settle(s, "PILE")).is_equal(["settle:PILE", "log:effect_added_card_to_hand",
			"flight:add_to_hand", "settled:PILE"])
	_teardown(s)


func test_a_card_with_no_known_origin_still_settles_its_line() -> void:
	var s := _traced()

	_mover(s).add_card_to_hand(0, Cards.battle(1, 5000, "N1"))

	assert_array(s["trace"]).is_equal(["settle:PILE", "log:effect_added_card_to_hand", "settled:PILE"])
	_teardown(s)


func test_cards_discarded_off_the_deck_log_before_they_fly() -> void:
	var s := _traced({"main_deck": [Cards.battle(1, 5000, "D1")]})
	var taken := _mover(s).take_deck_top(0, 1)

	_mover(s).discard_cards(0, taken)

	assert_array(_from_settle(s, "PILE")).is_equal(["settle:PILE", "log:effect_discarded_cards",
			"flight:effect_discard", "settled:PILE"])
	_teardown(s)


func test_a_return_from_the_discard_pile_logs_flies_then_reports() -> void:
	var s := _traced()
	var card := Cards.battle(1, 5000, "R1")
	_p0(s).add_cards_to_discard([card])

	_mover(s).return_discard_to_hand(0, card)

	assert_array(s["trace"]).is_equal(["settle:PILE", "log:effect_returned_card_to_hand", "flight:add_to_hand",
			"report:card_returned_from_discard(0,R1)", "settled:PILE"])
	assert_array(_p0(s).hand).contains([card])
	_teardown(s)


func test_a_card_put_on_the_deck_logs_before_it_flies() -> void:
	var s := _traced()
	var card := Cards.battle(1, 5000, "T1")
	_p0(s).add_cards_to_discard([card])

	_mover(s).put_card_on_top_of_deck(0, card)

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "log:effect_put_card_on_top_of_deck", "flight:deck_move",
			"settled:DECK_PUT"])
	_teardown(s)


func test_a_card_put_on_the_deck_bottom_settles_its_line() -> void:
	# Taken out of the hand by hand: no known origin, so nothing flies.
	var s := _traced({"hand": [Cards.battle(1, 5000, "B1")]})
	var card := _p0(s).remove_hand_card_at(0)

	_mover(s).put_card_on_bottom_of_deck(0, card)

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "log:effect_put_card_on_bottom_of_deck",
			"settled:DECK_PUT"])
	_teardown(s)


func test_the_hand_shuffled_into_the_deck_logs_flies_then_shuffles() -> void:
	var s := _traced({"hand": [Cards.battle(1, 5000, "H1")]})

	assert_int(_mover(s).shuffle_hand_into_deck(0)).is_equal(1)

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "log:effect_shuffled_hand_into_deck", "flight:shuffle_in",
			"flight:deck_shuffle", "settled:DECK_PUT"])
	_teardown(s)


func test_cards_shuffled_back_into_their_deck_log_before_the_shuffle() -> void:
	# Off this deck and back: they stay put, only the shuffle flies.
	var s := _traced({"main_deck": [Cards.battle(1, 5000, "D1")]})
	var taken := _mover(s).take_deck_top(0, 1)

	_mover(s).shuffle_cards_into_deck(0, taken)

	assert_array(_from_settle(s, "DECK_PUT")).is_equal(["settle:DECK_PUT", "log:effect_shuffled_cards_into_deck",
			"flight:deck_shuffle", "settled:DECK_PUT"])
	_teardown(s)


func test_shuffling_no_cards_in_settles_the_shuffle_alone() -> void:
	var s := _traced()

	_mover(s).shuffle_cards_into_deck(0, [] as Array[Dictionary])

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "flight:deck_shuffle", "settled:DECK_PUT"])
	_teardown(s)


func test_the_discard_pile_shuffled_into_the_deck_settles_its_reshuffle() -> void:
	var s := _traced()
	_p0(s).add_cards_to_discard([Cards.battle(1, 5000, "X1")])

	assert_int(_mover(s).shuffle_discard_into_deck(0)).is_equal(1)

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "log:effect_shuffled_discard_into_deck",
			"flight:deck_refill", "flight:deck_shuffle", "settled:DECK_PUT"])
	_teardown(s)
