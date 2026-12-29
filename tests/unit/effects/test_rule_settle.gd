extends GdUnitTestSuite

## The phase draws, the Burst discard, the activation flight and the 11.4
## illegal-card cleanup end with one change finish (ADR 0013,
## hunterdurbin/godzilla-sim-issue-tracker#262 T2b step 4): the write, then
## ChangeFinish.settle of a Change.draw / pile / activation /
## stack_discarded, or LeaveZone.leave's settle, which runs log → card
## flight → signal → report. Their order is unchanged, except that a draw
## that draws nothing settles nothing (the start-phase draw used to signal
## cards_drawn anyway, with the count it asked for).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const FinishSpy := preload("res://tests/fixtures/change_finish_spy.gd")


## A session over `opts` tracing log lines, card flights (with their group
## and KEY_BY_PLAY) and cards_drawn, with the change finish spied on
## (FinishSpy, its reports on a ReportSpy: nothing really enters standby):
## the facade's, which PhaseActions and CheckTiming read, and LeaveZone's
## own.
func _traced(opts: Dictionary = {}) -> Dictionary:
	var state := States.make_state(opts)
	var s := States.make_session(state)
	s["state"] = state
	var handler: EffectHandler = s["effect_handler"]
	var trace: Array[String] = []
	var flights: Array[Dictionary] = []
	s["trace"] = trace
	s["flights"] = flights
	handler.log_message.connect(func(token: Dictionary) -> void:
		trace.append("log:%s" % token.get("type")))
	handler.events.card_flight.connect(func(flight: Dictionary) -> void:
		flights.append(flight)
		trace.append("flight:%s" % flight[CardFlight.KEY_CAUSE]))
	handler.events.cards_drawn.connect(func(pid: int, count: int) -> void:
		trace.append("signal:cards_drawn(%d,%d)" % [pid, count]))
	var finish_spy := FinishSpy.new(trace)
	finish_spy.wire(handler)
	finish_spy.dispatcher = FinishSpy.ReportSpy.new(trace)
	s["real_finish"] = handler.change_finish
	handler.change_finish = finish_spy
	handler.leave_zone.change_finish = finish_spy
	s["spy"] = finish_spy
	return s


func _teardown(s: Dictionary) -> void:
	var handler: EffectHandler = s["effect_handler"]
	handler.change_finish = s["real_finish"]
	(s["spy"] as FinishSpy).unwire()
	(s["action_handler"] as ActionHandler).teardown()
	handler.teardown()


func _ah(s: Dictionary) -> ActionHandler:
	return s["action_handler"]


func _check_timing(s: Dictionary) -> CheckTiming:
	return (s["effect_handler"] as EffectHandler).check_timing


func _p0(s: Dictionary) -> PlayerState:
	return (s["state"] as GameState).players[0]


static func _deck(count: int) -> Array:
	var deck: Array = []
	for i in range(count):
		deck.append(Cards.battle(1, 5000, "D%d" % i))
	return deck


# --- phase_actions ---


func test_the_start_phase_draw_settles_one_rule_draw() -> void:
	var s := _traced({"p0": {"main_deck": _deck(3)}, "p1": {"current_monster": Cards.monster(2, 7000)}})

	_ah(s).execute_start_phase_draw(s["state"])

	assert_array(s["trace"]).is_equal(["settle:DRAW", "log:cards_drawn", "flight:draw", "signal:cards_drawn(0,2)",
			"settled:DRAW"])
	assert_int(_p0(s).hand.size()).is_equal(2)
	_teardown(s)


func test_a_start_phase_draw_that_draws_nothing_settles_nothing() -> void:
	# Behaviour change (ADR 0013): no cards_drawn for an empty draw.
	var s := _traced()

	_ah(s).execute_start_phase_draw(s["state"])

	assert_array(s["trace"]).is_empty()
	_teardown(s)


func test_a_short_start_phase_draw_signals_the_count_drawn() -> void:
	# Behaviour change (ADR 0013): cards_drawn names the cards drawn, not the
	# count asked for.
	var s := _traced({"p0": {"main_deck": _deck(1)}, "p1": {"current_monster": Cards.monster(2, 7000)}})

	_ah(s).execute_start_phase_draw(s["state"])

	assert_array(s["trace"]).is_equal(["settle:DRAW", "log:cards_drawn", "flight:draw", "signal:cards_drawn(0,1)",
			"settled:DRAW"])
	_teardown(s)


func test_the_end_phase_draw_settles_one_rule_draw() -> void:
	var s := _traced({"p0": {"hand": [Cards.battle(1, 5000, "H1")], "main_deck": _deck(6)}})

	_ah(s).execute_end_phase_draw(s["state"])

	assert_array(s["trace"]).is_equal(["settle:DRAW", "log:cards_drawn", "flight:draw", "signal:cards_drawn(0,4)",
			"settled:DRAW"])
	_teardown(s)


func test_a_full_hand_settles_no_end_phase_draw() -> void:
	var hand: Array = _deck(5)
	var s := _traced({"p0": {"hand": hand, "main_deck": [Cards.battle(1, 5000, "X")]}})

	_ah(s).execute_end_phase_draw(s["state"])

	assert_array(s["trace"]).is_empty()
	_teardown(s)


func test_the_burst_discard_logs_then_flies_from_the_monster() -> void:
	var pre_burst := Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "PRE")
	var burst := Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "BURST")
	var s := _traced({"p0": {"current_monster": burst}})
	_p0(s).burst_monster = burst
	_p0(s).pre_burst_monster = pre_burst
	_p0(s).monster_stack = [pre_burst]

	await _ah(s).execute_end_phase_burst_discard(s["state"])

	assert_array(s["trace"]).is_equal(["settle:PILE", "log:burst_discarded", "flight:burst_discard", "settled:PILE"])
	var flight: Dictionary = (s["flights"] as Array[Dictionary])[0]
	assert_dict(flight[CardFlight.KEY_FROM]).is_equal(LogPlace.location(0, LogPlace.AREA_MONSTER))
	assert_dict(flight[CardFlight.KEY_TO]).is_equal(LogPlace.location(0, LogPlace.AREA_DISCARD))
	assert_str(str(_p0(s).discard_pile[0].get("id"))).is_equal("BURST")
	_teardown(s)


# --- CheckTiming ---


func test_an_activation_settles_its_flight_where_the_card_sits() -> void:
	var card := Cards.battle(1, 5000, "ACT")
	var s := _traced({"p0": {"zone_cards": {3: card}}})

	var eid := _check_timing(s).open_ability_entry(0, card, "on_enter")
	_check_timing(s).close_ability_entry(eid)

	assert_array((s["trace"] as Array[String]).slice(0, 3)).is_equal(["settle:ACTIVATION", "flight:activate",
			"settled:ACTIVATION"])
	var flight: Dictionary = (s["flights"] as Array[Dictionary])[0]
	var at := LogPlace.location(0, LogPlace.AREA_ZONE, 3)
	assert_dict(flight[CardFlight.KEY_FROM]).is_equal(at)
	assert_dict(flight[CardFlight.KEY_TO]).is_equal(at)
	assert_bool(flight.has(CardFlight.KEY_BY_PLAY)).is_false()
	_teardown(s)


func test_an_activation_its_play_set_off_is_marked_by_play() -> void:
	var card := Cards.battle(1, 5000, "ACT")
	var s := _traced({"p0": {"zone_cards": {3: card}}})

	var by_play := true
	var eid := _check_timing(s).open_ability_entry(0, card, "on_enter", CheckTiming.CAUSE_OPEN, -1, {}, by_play)
	_check_timing(s).close_ability_entry(eid)

	var flight: Dictionary = (s["flights"] as Array[Dictionary])[0]
	assert_bool(flight.get(CardFlight.KEY_BY_PLAY, false)).is_true()
	_teardown(s)


func test_an_activation_from_the_hand_settles_nothing() -> void:
	var card := Cards.battle(1, 5000, "ACT")
	var s := _traced({"p0": {"hand": [card]}})

	var eid := _check_timing(s).open_ability_entry(0, card, "on_enter")
	_check_timing(s).close_ability_entry(eid)

	assert_bool((s["trace"] as Array[String]).has("settle:ACTIVATION")).is_false()
	assert_array(s["flights"]).is_empty()
	_teardown(s)


func test_an_illegal_zone_card_logs_in_its_leaves_settle_then_flies_and_reports() -> void:
	var s := _traced({"p0": {"zone_cards": {3: Cards.strategy(1, "S1")}}})

	_check_timing(s).perform_rule_actions()

	assert_array(s["trace"]).is_equal(["settle:LEAVE", "log:illegal_card_discarded", "flight:illegal_card",
			"report:leave_play(0,S1,3)", "settled:LEAVE"])
	assert_str(str(_p0(s).discard_pile[0].get("id"))).is_equal("S1")
	_teardown(s)


func test_an_illegal_strategy_zone_card_settles_one_silent_discard() -> void:
	var s := _traced({"p0": {"strategy_zones": [Cards.battle(1, 5000, "B1")]}})

	_check_timing(s).perform_rule_actions()

	assert_array(s["trace"]).is_equal(["settle:PILE", "log:strategy_left", "flight:illegal_card", "settled:PILE"])
	var flight: Dictionary = (s["flights"] as Array[Dictionary])[0]
	assert_dict(flight[CardFlight.KEY_FROM]).is_equal(LogPlace.location(0, LogPlace.AREA_STRATEGY, 0))
	assert_dict(flight[CardFlight.KEY_TO]).is_equal(LogPlace.location(0, LogPlace.AREA_DISCARD))
	assert_bool(_p0(s).strategy_zones[0].is_empty()).is_true()
	assert_str(str(_p0(s).discard_pile[0].get("id"))).is_equal("B1")
	_teardown(s)


func test_an_illegal_token_in_a_strategy_zone_is_removed_with_no_line() -> void:
	# Change.stack_discarded logs nothing for a stack of tokens only (9.1.4.2).
	var s := _traced({"p0": {"strategy_zones": [Cards.battle(1, 5000, "TK", [CardEnums.CardTrait.TOKEN])]}})

	_check_timing(s).perform_rule_actions()

	assert_array(s["trace"]).is_equal(["settle:PILE", "flight:remove_from_game", "settled:PILE"])
	assert_array(_p0(s).discard_pile).is_empty()
	_teardown(s)
