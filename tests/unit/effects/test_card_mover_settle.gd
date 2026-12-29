extends GdUnitTestSuite

## CardMover's pile traffic ends with one change finish (ADR 0013,
## hunterdurbin/godzilla-sim-issue-tracker#262 T2b step 2): the write, then
## ChangeFinish.settle / settle_all of a Change.hand_discard / draw / pile /
## return_from_discard / deck_put / reveal, which runs log → card flight →
## signal → report. The hand discard, the discards and adds, the deck puts
## and the shuffles into the deck now log before they fly (they used to fly
## first).
##
## So do its zone operations (T2b step 3), through the crush: the swap, the
## places under a zone card, the monster or a strategy card, a strategy card
## moved under a zone card, the cards under a zone card to the hand or the
## discard pile, a zone card to the deck bottom. The swap, the places under
## and the strategy card's move now log before they fly; a zone card put on
## the deck bottom logs its line inside the Leave's settle, before the
## flights and its leave-play.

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

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "log:effect_shuffled_discard_into_deck", "log:deck_shuffled",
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

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "log:effect_shuffled_hand_into_deck", "log:deck_shuffled",
			"flight:shuffle_in",
			"flight:deck_shuffle", "settled:DECK_PUT"])
	_teardown(s)


func test_cards_shuffled_back_into_their_deck_log_before_the_shuffle() -> void:
	# Off this deck and back: they stay put, only the shuffle flies.
	var s := _traced({"main_deck": [Cards.battle(1, 5000, "D1")]})
	var taken := _mover(s).take_deck_top(0, 1)

	_mover(s).shuffle_cards_into_deck(0, taken)

	assert_array(_from_settle(s, "DECK_PUT")).is_equal(["settle:DECK_PUT", "log:effect_shuffled_cards_into_deck", "log:deck_shuffled",
			"flight:deck_shuffle", "settled:DECK_PUT"])
	_teardown(s)


func test_shuffling_no_cards_in_settles_the_shuffle_alone() -> void:
	var s := _traced()

	_mover(s).shuffle_cards_into_deck(0, [] as Array[Dictionary])

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "log:deck_shuffled", "flight:deck_shuffle", "settled:DECK_PUT"])
	_teardown(s)


func test_the_discard_pile_shuffled_into_the_deck_settles_its_reshuffle() -> void:
	var s := _traced()
	_p0(s).add_cards_to_discard([Cards.battle(1, 5000, "X1")])

	assert_int(_mover(s).shuffle_discard_into_deck(0)).is_equal(1)

	assert_array(s["trace"]).is_equal(["settle:DECK_PUT", "log:effect_shuffled_discard_into_deck", "log:deck_shuffled",
			"flight:deck_refill", "flight:deck_shuffle", "settled:DECK_PUT"])
	_teardown(s)


# --- Zone operations (T2b step 3) ---


## `_traced`, with LeaveZone's change finish the same spy and its crush
## stage traced ("crush:<player id>", CrushSpy: nothing is crushed).
func _zone_traced(p0: Dictionary = {}) -> Dictionary:
	var s := _traced(p0)
	var handler: EffectHandler = s["effect_handler"]
	var finish_spy: FinishSpy = s["spy"]
	finish_spy.check_timing = FinishSpy.CrushSpy.new(s["trace"])
	handler.leave_zone.change_finish = finish_spy
	return s


func test_a_swap_logs_flies_reports_then_crushes() -> void:
	var s := _zone_traced({"zone_cards": {2: Cards.battle(1, 5000, "A"), 4: Cards.battle(1, 5000, "B")}})

	_mover(s).swap_zones(_p0(s), 2, 4)

	assert_array(s["trace"]).is_equal(["settle:SWAP", "log:zone_card_moved", "log:zone_card_moved", "flight:move",
			"flight:move", "report:zone_changed(0,A,2,4)", "report:zone_changed(0,B,4,2)", "crush:0", "settled:SWAP"])
	var groups: Array[int] = s["groups"]
	assert_int(groups[0]).is_equal(groups[1])
	assert_str(str(_p0(s).get_zone_top_card(4).get("id"))).is_equal("A")
	_teardown(s)


func test_a_card_placed_under_a_zone_card_logs_flies_then_crushes() -> void:
	var s := _zone_traced({"zone_cards": {3: Cards.battle(1, 5000, "TOP")}})
	var card := Cards.battle(1, 5000, "U1")
	_p0(s).add_cards_to_discard([card])

	_mover(s).place_card_under_zone(_p0(s), card, 3)

	assert_array(s["trace"]).is_equal(["settle:PLACE_UNDER", "log:placed_under_zone", "flight:place_under", "crush:0",
			"settled:PLACE_UNDER"])
	assert_array(_p0(s).get_zone_stack(3)).contains([card])
	_teardown(s)


func test_a_card_with_no_known_origin_placed_under_still_logs_and_crushes() -> void:
	var s := _zone_traced({"zone_cards": {3: Cards.battle(1, 5000, "TOP")}})

	_mover(s).place_card_under_zone(_p0(s), Cards.battle(1, 5000, "N1"), 3)

	assert_array(s["trace"]).is_equal(["settle:PLACE_UNDER", "log:placed_under_zone", "crush:0",
			"settled:PLACE_UNDER"])
	_teardown(s)


func test_cards_placed_under_the_monster_log_then_fly_as_one_group() -> void:
	# One from the discard pile, one from the monster deck: two places.
	var s := _zone_traced({"monster_deck": [Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "M2")]})
	var from_discard := Cards.battle(1, 5000, "U1")
	_p0(s).add_cards_to_discard([from_discard])
	var cards: Array[Dictionary] = [from_discard, _p0(s).monster_deck[0]]

	_mover(s).place_cards_under_monster(0, cards)

	assert_array(s["trace"]).is_equal(["settle:PLACE_UNDER", "settle:PLACE_UNDER", "log:effect_placed_under_monster",
			"flight:place_under", "flight:place_under", "crush:0", "settled:PLACE_UNDER", "settled:PLACE_UNDER"])
	var groups: Array[int] = s["groups"]
	assert_int(groups[0]).is_equal(groups[1])
	_teardown(s)


func test_a_strategy_card_moved_under_a_zone_card_logs_flies_reports_then_crushes() -> void:
	var s := _zone_traced({"zone_cards": {3: Cards.battle(1, 5000, "TOP")},
			"strategy_zones": [Cards.strategy(1, "S1")]})

	assert_bool(_mover(s).move_strategy_card_under_zone(_p0(s), 0, 3)).is_true()

	assert_array(s["trace"]).is_equal(["settle:STRATEGY_LEFT", "log:strategy_left", "flight:move",
			"report:strategy_area_left(0,S1)", "crush:0", "settled:STRATEGY_LEFT"])
	_teardown(s)


func test_the_cards_under_a_zone_card_return_to_the_hand_in_one_settle() -> void:
	var s := _zone_traced({"zone_cards": {3: Cards.battle(1, 5000, "TOP")}})
	_p0(s).add_card_under_zone(3, Cards.battle(1, 5000, "U1"))

	assert_int(_mover(s).return_cards_under_top_to_hand(_p0(s), 3).size()).is_equal(1)

	assert_array(s["trace"]).is_equal(["settle:PILE", "log:effect_added_cards_to_hand", "flight:destroy",
			"settled:PILE"])
	_teardown(s)


func test_the_cards_under_a_zone_card_sent_to_the_discard_pile_log_then_fly() -> void:
	var s := _zone_traced({"zone_cards": {3: Cards.battle(1, 5000, "TOP")}})
	_p0(s).add_card_under_zone(3, Cards.battle(1, 5000, "U1"))

	assert_int(_mover(s).send_cards_under_top_to_discard(_p0(s), 3).size()).is_equal(1)

	assert_array(s["trace"]).is_equal(["settle:PILE", "log:effect_discarded_cards", "flight:effect_discard",
			"settled:PILE"])
	_teardown(s)


func test_a_zone_card_put_on_the_deck_bottom_logs_both_lines_before_its_flights() -> void:
	# The Leave's settle: the cards under it, then the card's own line, then
	# the flights (top to the deck, the cards under it to the discard pile),
	# then its leave-play. A Leave never crushes.
	var top := Cards.battle(1, 5000, "TOP")
	var s := _zone_traced({"zone_cards": {3: top}})
	_p0(s).add_card_under_zone(3, Cards.battle(1, 5000, "U1"))

	_mover(s).move_zone_card_to_deck_bottom(_p0(s), top)

	assert_array(s["trace"]).is_equal(["settle:LEAVE", "log:effect_discarded_cards",
			"log:effect_put_card_on_bottom_of_deck", "flight:deck_move", "flight:deck_move",
			"report:leave_play(0,TOP,3)", "settled:LEAVE"])
	assert_array(_p0(s).main_deck).contains([top])
	_teardown(s)


func test_stacks_placed_under_a_strategy_card_log_once_then_fly_as_one_group() -> void:
	var s := _zone_traced({"zone_cards": {2: Cards.battle(1, 5000, "A"), 4: Cards.battle(1, 5000, "B")},
			"strategy_zones": [Cards.strategy(1, "S1")]})
	var zones: Array[int] = [2, 4, 5]  # zone 5 is empty: nothing placed

	assert_int(_mover(s).place_battle_cards_under_strategy(0, zones, _p0(s).strategy_zones[0])).is_equal(2)

	assert_array(s["trace"]).is_equal(["settle:PLACE_UNDER_STRATEGY", "settle:PLACE_UNDER_STRATEGY",
			"log:effect_placed_under_strategy", "flight:place_under_strategy", "flight:place_under_strategy",
			"settled:PLACE_UNDER_STRATEGY", "settled:PLACE_UNDER_STRATEGY"])
	var groups: Array[int] = s["groups"]
	assert_int(groups[0]).is_equal(groups[1])
	assert_bool(_p0(s).zone_has_cards(2) or _p0(s).zone_has_cards(4)).is_false()
	_teardown(s)


func test_a_stack_under_a_strategy_card_with_no_zone_to_enter_logs_then_flies_to_the_discard_pile() -> void:
	# Every zone is blocked by the opponent (EBP02-055 style): the stack
	# cannot be played back (Q270) and is discarded, one PILE change.
	var strategy := Cards.strategy(5, "S1")
	var s := _zone_traced({"strategy_zones": [strategy]})
	_p0(s).place_stack_under_strategy("S1", [Cards.battle(1, 5000, "B_TOP"), Cards.battle(1, 5000, "B_UNDER")])
	var handler: EffectHandler = s["effect_handler"]
	var blocker := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "BLOCKER")
	blocker["effect_script"] = "test://blocks_every_zone"
	handler.registry.register_for_test("test://blocks_every_zone", BlocksEveryZone.new(), ["get_blocked_opponent_zones"])
	(s["state"] as GameState).players[1].current_monster = blocker

	assert_int(await _mover(s).play_stacks_under_strategy(0, strategy)).is_equal(0)

	assert_array(s["trace"]).is_equal(["settle:PILE", "log:effect_discarded_cards", "flight:effect_discard",
			"settled:PILE"])
	assert_int(_p0(s).discard_pile.size()).is_equal(2)
	_teardown(s)


class BlocksEveryZone:
	extends CardEffect
	func get_blocked_opponent_zones(_ctx: EffectContext) -> Array[int]:
		return [0, 1, 2, 3, 4, 5, 6, 7]
