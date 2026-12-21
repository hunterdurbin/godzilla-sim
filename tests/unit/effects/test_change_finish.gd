extends GdUnitTestSuite

## ChangeFinish (ADR 0013, hunterdurbin/godzilla-sim-issue-tracker#261): the
## one finish of every zone-changing operation. The operation writes, then
## hands over a Change; settle runs log → card flight → GameEvents signal →
## report → crush in that fixed order (a teleport, `ends_fold`, logs its
## held move after the report, before the crush), the kind table deciding
## the report, the signal and whether (and whom) the kind crushes. Every
## kind has a row in ChangeFinish.kinds and one here (_ROWS).
##
## The report and crush stages are watched through spies on the module's own
## dispatcher and check timing (the finish's collaborators, not its
## internals); a few tests use the real ones to see the results come back
## on the record.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Probe := preload("res://tests/fixtures/effects/monster_movement_probe.gd")


## Records the change reports the finish makes, in order.
class SpyDispatcher:
	extends TriggerDispatcher
	var trace: Array[String]

	func _init(into: Array[String]) -> void:
		trace = into

	func trigger_when_invading(player_id: int, from_zone: int, to_zone: int) -> Array[EffectContext]:
		trace.append("report:when_invading(%d,%d,%d)" % [player_id, from_zone, to_zone])
		return [] as Array[EffectContext]

	func trigger_monster_advance(player_id: int, from_zone: int, to_zone: int) -> void:
		trace.append("report:monster_advance(%d,%d,%d)" % [player_id, from_zone, to_zone])

	func trigger_enter(player_id: int, card_data: Dictionary, from_effect: bool = false,
			through_evolution: bool = false, by_play: bool = true) -> void:
		trace.append("report:enter(%d,%s,%s,%s,%s)" % [player_id, card_data.get("id"), from_effect,
				through_evolution, by_play])

	func trigger_battle_card_played(player_id: int, card_data: Dictionary, zone_index: int,
			played_from_deck: bool = false) -> void:
		trace.append("report:battle_card_played(%d,%s,%d,%s)" % [player_id, card_data.get("id"), zone_index,
				played_from_deck])

	func trigger_monster_played(player_id: int, old_monster: Dictionary, new_monster: Dictionary,
			discard_snapshot: Array = []) -> void:
		trace.append("report:monster_played(%d,%s,%s,%d)" % [player_id, old_monster.get("id", ""),
				new_monster.get("id"), discard_snapshot.size()])

	func trigger_leave_play(player_id: int, leaving_card: Dictionary, zone_index: int) -> void:
		trace.append("report:leave_play(%d,%s,%d)" % [player_id, leaving_card.get("id"), zone_index])

	func trigger_on_destroy(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
		trace.append("report:on_destroy(%d,%s,%d)" % [player_id, destroyed_card.get("id"), zone_idx])

	func trigger_crush_and_revenge(player_id: int, card_data: Dictionary, crushed: bool) -> void:
		trace.append("report:crush_and_revenge(%d,%s,%s)" % [player_id, card_data.get("id"), crushed])

	func trigger_zone_card_destroyed(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
		trace.append("report:zone_card_destroyed(%d,%s,%d)" % [player_id, destroyed_card.get("id"), zone_idx])

	func trigger_zone_changed(player_id: int, moved_card: Dictionary, from_zone: int, to_zone: int) -> void:
		trace.append("report:zone_changed(%d,%s,%d,%d)" % [player_id, moved_card.get("id"), from_zone, to_zone])

	func trigger_strategy_discarded(player_id: int, strategy_card: Dictionary) -> void:
		trace.append("report:strategy_discarded(%d,%s)" % [player_id, strategy_card.get("id")])

	func trigger_strategy_area_left(player_id: int, strategy_card: Dictionary) -> void:
		trace.append("report:strategy_area_left(%d,%s)" % [player_id, strategy_card.get("id")])

	func trigger_hand_cards_discarded_batch(player_id: int, cards: Array, cause: CardMover.DiscardCause,
			cause_player_id: int) -> void:
		trace.append("report:hand_cards_discarded_batch(%d,%d,%d,%d)" % [player_id, cards.size(), cause,
				cause_player_id])

	func trigger_card_returned_from_discard(returning_player_id: int, card: Dictionary) -> void:
		trace.append("report:card_returned_from_discard(%d,%s)" % [returning_player_id, card.get("id")])

	func trigger_cards_drawn(player_id: int, count: int, source_card: Dictionary) -> void:
		trace.append("report:cards_drawn(%d,%d,%s)" % [player_id, count, source_card.get("id", "")])

	func trigger_rage_changed(player_id: int, old_rage: int, new_rage: int) -> void:
		trace.append("report:rage_changed(%d,%d,%d)" % [player_id, old_rage, new_rage])


## Records the crushes the finish asks for (-1 = every player) and crushes
## nothing.
class SpyCheckTiming:
	extends CheckTiming
	var trace: Array[String]

	func _init(into: Array[String]) -> void:
		trace = into

	func crush_now(player_id: int = -1) -> Dictionary[int, DestructionEngine.Outcome]:
		trace.append("crush:%d" % player_id)
		var none: Dictionary[int, DestructionEngine.Outcome] = {}
		return none


## A crush_now that crushed one card for each of players 0 and 1, whoever
## it was asked for: what each change's share of it is.
class CrushBothCheckTiming:
	extends CheckTiming
	var outcomes: Dictionary[int, DestructionEngine.Outcome] = {}

	func _init() -> void:
		for pid in [0, 1]:
			var outcome := DestructionEngine.Outcome.new()
			outcome.card = {"id": "X%d" % pid}
			outcomes[pid] = outcome

	func crush_now(player_id: int = -1) -> Dictionary[int, DestructionEngine.Outcome]:
		if player_id < 0:
			return outcomes.duplicate()
		var one: Dictionary[int, DestructionEngine.Outcome] = {player_id: outcomes[player_id]}
		return one


## Kind → the row's builder: (s) -> [Change, expected trace]. The builder
## does the operation's write first, as the operation would.
var _ROWS: Dictionary = {
	ChangeFinish.Kind.ADVANCE_STEP: _row_advance_step,
	ChangeFinish.Kind.RETREAT_STEP: _row_retreat_step,
	ChangeFinish.Kind.TELEPORT: _row_teleport,
	ChangeFinish.Kind.ENTER: _row_enter,
	ChangeFinish.Kind.MONSTER_PLAY: _row_monster_play,
	ChangeFinish.Kind.STRATEGY_PLAY: _row_strategy_play,
	ChangeFinish.Kind.LEAVE: _row_leave,
	ChangeFinish.Kind.DESTROY: _row_destroy,
	ChangeFinish.Kind.ZONE_MOVE: _row_zone_move,
	ChangeFinish.Kind.SWAP: _row_swap,
	ChangeFinish.Kind.PLACE_UNDER: _row_place_under,
	ChangeFinish.Kind.STRATEGY_LEFT: _row_strategy_left,
	ChangeFinish.Kind.HAND_DISCARD: _row_hand_discard,
	ChangeFinish.Kind.PILE: _row_pile,
	ChangeFinish.Kind.DECK_PUT: _row_deck_put,
	ChangeFinish.Kind.DRAW: _row_draw,
	ChangeFinish.Kind.REVEAL: _row_reveal,
	ChangeFinish.Kind.RAGE: _row_rage,
}


# --- fixture ---


func _setup(opts: Dictionary = {}) -> Dictionary:
	var state := States.make_state(opts)
	var s := States.make_session(state)
	s["state"] = state
	var trace: Array[String] = []
	s["trace"] = trace
	var handler: EffectHandler = s["effect_handler"]
	handler.log_message.connect(func(token: Dictionary) -> void: trace.append("log:%s" % token.get("type")))
	var events: GameEvents = s["events"]
	events.card_flight.connect(func(flight: Dictionary) -> void:
		trace.append("flight:%s" % flight[CardFlight.KEY_CAUSE]))
	events.monster_advanced.connect(func(pid: int, from_zone: int, to_zone: int) -> void:
		trace.append("signal:monster_advanced(%d,%d,%d)" % [pid, from_zone, to_zone]))
	events.battle_card_played.connect(func(pid: int, card: Dictionary, zone: int) -> void:
		trace.append("signal:battle_card_played(%d,%s,%d)" % [pid, card.get("id"), zone]))
	events.monster_played.connect(func(pid: int, old: Dictionary, new: Dictionary) -> void:
		trace.append("signal:monster_played(%d,%s,%s)" % [pid, old.get("id", ""), new.get("id")]))
	events.strategy_card_played.connect(func(pid: int, card: Dictionary, idx: int) -> void:
		trace.append("signal:strategy_card_played(%d,%s,%d)" % [pid, card.get("id"), idx]))
	events.battle_card_crushed.connect(func(pid: int, zone: int, card: Dictionary) -> void:
		trace.append("signal:battle_card_crushed(%d,%d,%s)" % [pid, zone, card.get("id")]))
	events.cards_discarded_from_hand.connect(func(pid: int, cards: Array) -> void:
		trace.append("signal:cards_discarded_from_hand(%d,%d)" % [pid, cards.size()]))
	events.cards_drawn.connect(func(pid: int, count: int) -> void:
		trace.append("signal:cards_drawn(%d,%d)" % [pid, count]))
	events.rage_gained.connect(func(pid: int, rage: int) -> void:
		trace.append("signal:rage_gained(%d,%d)" % [pid, rage]))
	handler.card_destroyed.connect(func(pid: int, zone: int) -> void:
		trace.append("signal:card_destroyed(%d,%d)" % [pid, zone]))
	return s


## The finish with its report and crush stages spied on.
func _spied(s: Dictionary) -> ChangeFinish:
	var finish := _finish(s)
	finish.dispatcher = SpyDispatcher.new(s["trace"])
	finish.check_timing = SpyCheckTiming.new(s["trace"])
	return finish


func _finish(s: Dictionary) -> ChangeFinish:
	var handler: EffectHandler = s["effect_handler"]
	return handler.change_finish


func _teardown(s: Dictionary) -> void:
	var ah: ActionHandler = s["action_handler"]
	ah.teardown()
	var handler: EffectHandler = s["effect_handler"]
	handler.teardown()


func _p(s: Dictionary, pid: int) -> PlayerState:
	return (s["state"] as GameState).players[pid]


static func _card(id: String) -> Dictionary:
	return {"id": id, "name": id, "card_type": CardEnums.CardType.BATTLE, "rank": 1, "counter_power": 1000,
			"traits": []}


static func _strategy(id: String) -> Dictionary:
	return {"id": id, "name": id, "card_type": CardEnums.CardType.STRATEGY, "rank": 1, "traits": []}


static func _at(pid: int, area: String, index: int = -1) -> Dictionary:
	return LogPlace.location(pid, area, index)


# --- the kind table ---


func test_every_kind_has_one_row_naming_its_report_signal_and_crush() -> void:
	var s := _setup()
	var finish := _finish(s)
	var kinds: Array = finish.kinds.keys()
	kinds.sort()
	assert_array(kinds).is_equal(ChangeFinish.Kind.values())
	for kind: ChangeFinish.Kind in finish.kinds:
		var row: ChangeFinish.KindRow = finish.kinds[kind]
		# A stage is this module's own method, or none.
		for stage: Callable in [row.report, row.emits]:
			if not stage.is_null():
				assert_object(stage.get_object()).is_same(finish)
				assert_bool(finish.has_method(stage.get_method())).is_true()
		assert_array(ChangeFinish.Crush.values()).contains([row.crush])
	_teardown(s)


func test_every_kind_has_a_row_in_this_suite() -> void:
	var kinds: Array = _ROWS.keys()
	kinds.sort()
	assert_array(kinds).is_equal(ChangeFinish.Kind.values())


func test_leave_and_destroy_cannot_crush_so_a_crush_never_recurses() -> void:
	var s := _setup()
	var kinds := _finish(s).kinds
	assert_int(kinds[ChangeFinish.Kind.LEAVE].crush).is_equal(ChangeFinish.Crush.NONE)
	assert_int(kinds[ChangeFinish.Kind.DESTROY].crush).is_equal(ChangeFinish.Crush.NONE)
	_teardown(s)


func test_only_the_monster_steps_fold_their_log_line_and_fly_the_monster_stack() -> void:
	var s := _setup()
	var steps := [ChangeFinish.Kind.ADVANCE_STEP, ChangeFinish.Kind.RETREAT_STEP, ChangeFinish.Kind.TELEPORT]
	for kind: ChangeFinish.Kind in _finish(s).kinds:
		var row: ChangeFinish.KindRow = _finish(s).kinds[kind]
		assert_bool(row.folds_log).is_equal(kind in steps)
		assert_bool(row.flies_monster_stack).is_equal(kind in steps)
	_teardown(s)


func test_only_a_teleport_ends_its_fold_before_the_crush() -> void:
	# A teleport is a whole move by itself; a step's operation closes the
	# fold after its last step.
	var s := _setup()
	for kind: ChangeFinish.Kind in _finish(s).kinds:
		assert_bool(_finish(s).kinds[kind].ends_fold).is_equal(kind == ChangeFinish.Kind.TELEPORT)
	_teardown(s)


func test_each_kind_settles_as_its_row_says() -> void:
	for kind: int in _ROWS:
		var s := _setup({"p0": {"monster_zone": 2}})
		var built: Array = (_ROWS[kind] as Callable).call(s)
		var change: ChangeFinish.Change = built[0]
		assert_int(change.kind).is_equal(kind)
		_spied(s).settle(change)
		assert_array(s["trace"]).override_failure_message("%s settled as %s, expected %s" % [
				ChangeFinish.Kind.keys()[kind], str(s["trace"]), str(built[1])]).is_equal(built[1])
		_teardown(s)


# --- one row per kind (p0's monster in zone 2: zone index 1) ---


func _row_advance_step(s: Dictionary) -> Array:
	_p(s, 0).set_monster_zone(3)
	# The step's log line is held by the fold (close_fold emits it).
	return [ChangeFinish.Change.advance_step(0, 2, 3, true), [
		"flight:advance", "signal:monster_advanced(0,2,3)",
		"report:when_invading(0,2,3)", "report:monster_advance(0,2,3)", "crush:-1"]]


func _row_retreat_step(s: Dictionary) -> Array:
	_p(s, 0).set_monster_zone(1)
	return [ChangeFinish.Change.retreat_step(0, 2, 1), [
		"flight:retreat", "signal:monster_advanced(0,2,1)", "crush:-1"]]


func _row_teleport(s: Dictionary) -> Array:
	_p(s, 0).set_monster_zone(6)
	# A whole move by itself (ends_fold): its held line is emitted before the crush.
	return [ChangeFinish.Change.teleport(0, 2, 6, CardFlight.CAUSE_MONSTER_MOVE), [
		"flight:monster_move", "signal:monster_advanced(0,2,6)", "log:monster_moved", "crush:0"]]


func _row_enter(s: Dictionary) -> Array:
	var card := _card("B1")
	_p(s, 0).push_zone_card(3, card)
	return [ChangeFinish.Change.enter(0, card, _at(0, LogPlace.AREA_HAND), 3, EnterZone.Source.HAND, false, true,
			GameLog.played_battle(0, "B1", 3)), [
		"log:played_battle", "flight:play_battle", "signal:battle_card_played(0,B1,3)",
		"report:enter(0,B1,false,false,true)", "report:battle_card_played(0,B1,3,false)", "crush:0"]]


func _row_monster_play(s: Dictionary) -> Array:
	# A monster play cannot put a battle card in a monster's zone: no crush.
	var old := _card("OLD")
	var card := _card("M2")
	_p(s, 0).set_current_monster(card)
	return [ChangeFinish.Change.monster_play(0, card, old, true, [_card("D1")],
			GameLog.monster_deck_played(0, "M2")), [
		"log:monster_deck_played", "flight:play_monster", "signal:monster_played(0,OLD,M2)",
		"report:enter(0,M2,true,false,true)", "report:monster_played(0,OLD,M2,1)"]]


func _row_strategy_play(s: Dictionary) -> Array:
	var card := _strategy("S2")
	_p(s, 0).place_strategy(1, card, 1)
	return [ChangeFinish.Change.strategy_play(0, card, _at(0, LogPlace.AREA_HAND), 1, false,
			GameLog.played_strategy(0, "S2", false, false)), [
		"log:played_strategy", "flight:play_strategy", "signal:strategy_card_played(0,S2,1)",
		"report:enter(0,S2,false,false,true)"]]


func _row_leave(s: Dictionary) -> Array:
	var top := _card("TOP")
	var under := _card("UNDER")
	var p0 := _p(s, 0)
	p0.add_cards_to_discard([top, under])
	return [ChangeFinish.Change.leave(0, 4, [top, under], _at(0, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DESTROY,
			{}), ["flight:destroy", "report:leave_play(0,TOP,4)"]]


func _row_destroy(_s: Dictionary) -> Array:
	var card := _card("C1")
	return [ChangeFinish.Change.destroy(0, card, 1, DestructionEngine.Cause.CRUSH, false,
			GameLog.battle_card_crushed("C1", 0, 1)), [
		"log:battle_card_crushed", "signal:battle_card_crushed(0,1,C1)",
		"report:on_destroy(0,C1,1)", "report:crush_and_revenge(0,C1,true)", "report:zone_card_destroyed(0,C1,1)"]]


func _row_zone_move(s: Dictionary) -> Array:
	var card := _card("M1")
	_p(s, 0).push_zone_card(5, card)
	return [ChangeFinish.Change.zone_move(0, [card], 3, 5, GameLog.zone_card_moved(0, "M1", 3, 5)), [
		"log:zone_card_moved", "flight:move", "report:zone_changed(0,M1,3,5)", "crush:0"]]


func _row_swap(s: Dictionary) -> Array:
	var a := _card("A")
	var b := _card("B")
	_p(s, 0).push_zone_card(3, b)
	_p(s, 0).push_zone_card(5, a)
	var logs: Array[Dictionary] = [GameLog.zone_card_moved(0, "A", 3, 5), GameLog.zone_card_moved(0, "B", 5, 3)]
	return [ChangeFinish.Change.swap(0, 3, 5, [a], [b], logs), [
		"log:zone_card_moved", "log:zone_card_moved", "flight:move", "flight:move",
		"report:zone_changed(0,A,3,5)", "report:zone_changed(0,B,5,3)", "crush:0"]]


func _row_place_under(s: Dictionary) -> Array:
	var top := _card("TOP")
	var card := _card("U1")
	_p(s, 0).push_zone_card(4, top)
	_p(s, 0).add_card_under_zone(4, card)
	return [ChangeFinish.Change.place_under(0, [card], _at(0, LogPlace.AREA_DISCARD), _at(0, LogPlace.AREA_ZONE, 4),
			GameLog.placed_under_zone(0, "U1", 4)), [
		"log:placed_under_zone", "flight:place_under", "crush:0"]]


func _row_strategy_left(s: Dictionary) -> Array:
	var card := _strategy("S1")
	_p(s, 0).add_cards_to_discard([card])
	return [ChangeFinish.Change.strategy_left(0, card, 1, _at(0, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DESTROY,
			true, GameLog.strategy_left(0, "S1")), [
		"log:strategy_left", "flight:destroy", "report:strategy_discarded(0,S1)",
		"report:strategy_area_left(0,S1)", "crush:0"]]


func _row_hand_discard(s: Dictionary) -> Array:
	var card := _card("H1")
	_p(s, 0).add_cards_to_discard([card])
	var discarded: Array[Dictionary] = [card]
	return [ChangeFinish.Change.hand_discard(0, discarded, CardMover.DiscardCause.GAIN_RAGE,
			CardFlight.CAUSE_RAGE_DISCARD, {}), [
		"flight:rage_discard", "signal:cards_discarded_from_hand(0,1)",
		"report:hand_cards_discarded_batch(0,1,%d,-1)" % CardMover.DiscardCause.GAIN_RAGE]]


func _row_pile(s: Dictionary) -> Array:
	# From the discard pile to the hand: a return from the discard pile.
	var card := _card("P1")
	_p(s, 0).add_to_hand(card)
	return [ChangeFinish.Change.return_from_discard(0, [card], _at(0, LogPlace.AREA_DISCARD),
			GameLog.effect_returned_card_to_hand(0, "", "P1")), [
		"log:effect_returned_card_to_hand", "flight:add_to_hand", "report:card_returned_from_discard(0,P1)"]]


func _row_deck_put(s: Dictionary) -> Array:
	var card := _card("D1")
	_p(s, 0).put_on_deck_top(card)
	return [ChangeFinish.Change.deck_put(0, [card], _at(0, LogPlace.AREA_HAND), CardFlight.CAUSE_SHUFFLE_IN,
			{}, true), ["flight:shuffle_in", "flight:deck_shuffle"]]


func _row_draw(s: Dictionary) -> Array:
	var cards: Array[Dictionary] = [_card("W1"), _card("W2")]
	_p(s, 0).add_cards_to_hand(cards)
	return [ChangeFinish.Change.draw(0, cards, true), [
		"log:cards_drawn", "flight:draw", "signal:cards_drawn(0,2)", "report:cards_drawn(0,2,)"]]


func _row_reveal(_s: Dictionary) -> Array:
	return [ChangeFinish.Change.reveal([_card("R1")], _at(0, LogPlace.AREA_HAND)), ["flight:reveal"]]


func _row_rage(s: Dictionary) -> Array:
	_p(s, 0).set_rage(4)
	return [ChangeFinish.Change.rage(0, 2, 4, CardFlight.CAUSE_RAGE_INCREASE, GameLog.rage_gained(0, 2, 4)), [
		"log:rage_gained", "flight:rage_increase", "signal:rage_gained(0,4)", "report:rage_changed(0,2,4)"]]


# --- variants a row decides by the change ---


func test_an_advance_not_from_an_invasion_reports_no_when_invading() -> void:
	var s := _setup({"p0": {"monster_zone": 2}})
	_p(s, 0).set_monster_zone(3)

	_spied(s).settle(ChangeFinish.Change.advance_step(0, 2, 3, false))

	assert_array(s["trace"]).is_equal([
		"flight:advance", "signal:monster_advanced(0,2,3)", "report:monster_advance(0,2,3)", "crush:-1"])
	_teardown(s)


func test_a_step_past_zone_8_reports_only_when_invading_and_crushes_nothing() -> void:
	# 5.13.1.1.2: past zone 8 there is no zone of its own, so no advance
	# watcher and no crush; it flies into the opponent's zone 8.
	var s := _setup({"p0": {"monster_zone": 8}})
	_p(s, 0).set_monster_zone(9)
	var flights: Array[Dictionary] = []
	(s["events"] as GameEvents).card_flight.connect(func(f: Dictionary) -> void: flights.append(f))

	_spied(s).settle(ChangeFinish.Change.advance_step(0, 8, 9, true))

	assert_array(s["trace"]).is_equal([
		"flight:advance", "signal:monster_advanced(0,8,9)", "report:when_invading(0,8,9)"])
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_at(1, LogPlace.AREA_ZONE, 7))
	_teardown(s)


func test_an_effect_play_emits_no_play_action_signal() -> void:
	var s := _setup()
	var card := _card("B1")
	_p(s, 0).push_zone_card(3, card)

	_spied(s).settle(ChangeFinish.Change.enter(0, card, _at(0, LogPlace.AREA_DECK), 3, EnterZone.Source.DECK, true,
			true, {}))

	assert_array(s["trace"]).is_equal(["flight:play_battle", "report:enter(0,B1,true,false,true)",
			"report:battle_card_played(0,B1,3,true)", "crush:0"])
	_teardown(s)


func test_an_effect_destroy_signals_card_destroyed_and_resolves_its_on_destroy_elsewhere() -> void:
	var s := _setup()
	var card := _card("C1")

	_spied(s).settle(ChangeFinish.Change.destroy(0, card, 1, DestructionEngine.Cause.EFFECT, false, {}))

	assert_array(s["trace"]).is_equal(["signal:card_destroyed(0,1)",
			"report:crush_and_revenge(0,C1,false)", "report:zone_card_destroyed(0,C1,1)"])
	_teardown(s)


func test_a_replaced_destroy_reports_nothing() -> void:
	var s := _setup()

	_spied(s).settle(ChangeFinish.Change.destroy(0, _card("C1"), 1, DestructionEngine.Cause.CRUSH, true, {}))

	assert_array(s["trace"]).is_empty()
	_teardown(s)


func test_a_replaced_destroy_line_logs_and_nothing_else() -> void:
	# One line of a replaced destroy (the "would be …" line, the replacement
	# line): DestructionEngine settles each on its own around the leave and
	# the replaced destroy's own change signals afterwards. No flight, no
	# signal, no report, no crush.
	var s := _setup()

	_spied(s).settle(ChangeFinish.Change.replaced_destroy_line(0, _card("R"), 4, DestructionEngine.Cause.EFFECT,
			GameLog.would_be_destroyed("R", 0, 4, GameLog.WOULD_BE_DESTROYED)))

	assert_array(s["trace"]).is_equal(["log:would_be_destroyed"])
	_teardown(s)


func test_settle_opens_no_scope() -> void:
	# ADR 0013: settle runs inside its operation's cause scope and opens none
	# — not even for a "would be …" line, whose scope the replaced destroy
	# opens itself (DestructionEngine). Each line it logs is under the scope
	# open around it, and the scope is the same after it.
	var s := _setup()
	var handler: EffectHandler = s["effect_handler"]
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	handler.log_message.emit(GameLog.would_be_destroyed("OUTER", 0, 3, GameLog.WOULD_BE_DESTROYED))
	var outer := handler.log_scope.push_last_entry()
	var cause_before := handler.log_scope.current_cause()

	_spied(s).settle(ChangeFinish.Change.replaced_destroy_line(0, _card("R"), 4, DestructionEngine.Cause.EFFECT,
			GameLog.would_be_destroyed("R", 0, 4, GameLog.WOULD_BE_DESTROYED)))
	_spied(s).settle(ChangeFinish.Change.leave(0, 4, [_card("R"), _card("UNDER")], _at(0, LogPlace.AREA_DECK),
			CardFlight.CAUSE_DESTROY, GameLog.effect_discarded_cards(0, "R", 0, [_card("UNDER")], false)))

	assert_int(handler.log_scope.current_cause()).is_equal(cause_before)
	assert_int(tokens.size()).is_equal(3)
	if tokens.size() == 3:
		assert_int(int(tokens[1].get("cause", -1))).is_equal(outer)
		assert_int(int(tokens[2].get("cause", -1))).is_equal(outer)
	handler.log_scope.pop(outer)
	_teardown(s)


func test_an_overload_has_no_revenge() -> void:
	var s := _setup()

	_spied(s).settle(ChangeFinish.Change.destroy(0, _card("C1"), 1, DestructionEngine.Cause.OVERLOAD, false, {}))

	assert_array(s["trace"]).is_equal(["report:on_destroy(0,C1,1)", "report:zone_card_destroyed(0,C1,1)"])
	_teardown(s)


func test_a_leave_to_the_hand_flies_the_top_card_there_and_the_rest_to_the_discard_pile() -> void:
	var s := _setup()
	var flights: Array[Dictionary] = []
	(s["events"] as GameEvents).card_flight.connect(func(f: Dictionary) -> void: flights.append(f))

	_spied(s).settle(ChangeFinish.Change.leave(0, 4, [_card("TOP"), _card("UNDER")], _at(0, LogPlace.AREA_HAND),
			CardFlight.CAUSE_DESTROY, {}))

	assert_int(flights.size()).is_equal(2)
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_at(0, LogPlace.AREA_HAND))
	assert_array(flights[0][CardFlight.KEY_CARD_IDS]).is_equal(["TOP"])
	assert_dict(flights[1][CardFlight.KEY_TO]).is_equal(_at(0, LogPlace.AREA_DISCARD))
	assert_int(flights[1][CardFlight.KEY_GROUP]).is_equal(flights[0][CardFlight.KEY_GROUP])
	_teardown(s)


func test_a_leave_without_a_flight_cause_flies_nothing() -> void:
	var s := _setup()

	_spied(s).settle(ChangeFinish.Change.leave(0, 4, [_card("TOP")], _at(0, LogPlace.AREA_DECK), "", {}))

	assert_array(s["trace"]).is_equal(["report:leave_play(0,TOP,4)"])
	_teardown(s)


func test_a_rule_draw_reports_no_draw_watcher() -> void:
	var s := _setup()
	var cards: Array[Dictionary] = [_card("W1")]
	_p(s, 0).add_cards_to_hand(cards)

	_spied(s).settle(ChangeFinish.Change.draw(0, cards, false))

	assert_array(s["trace"]).is_equal(["log:cards_drawn", "flight:draw", "signal:cards_drawn(0,1)"])
	_teardown(s)


func test_a_rage_decrease_emits_no_rage_gained() -> void:
	var s := _setup({"p0": {"rage": 4}})
	_p(s, 0).set_rage(1)

	_spied(s).settle(ChangeFinish.Change.rage(0, 4, 1, CardFlight.CAUSE_RAGE_DECREASE, GameLog.rage_reduced(0, 3, 1)))

	assert_array(s["trace"]).is_equal(["log:rage_reduced", "flight:rage_decrease", "report:rage_changed(0,4,1)"])
	_teardown(s)


func test_a_pile_move_that_is_no_return_from_the_discard_pile_reports_nothing() -> void:
	var s := _setup()

	_spied(s).settle(ChangeFinish.Change.pile([_card("P1")], _at(0, LogPlace.AREA_DECK), _at(0, LogPlace.AREA_HAND),
			CardFlight.CAUSE_ADD_TO_HAND))

	assert_array(s["trace"]).is_equal(["flight:add_to_hand"])
	_teardown(s)


func test_a_pile_move_from_the_discard_pile_to_the_hand_reports_no_return_unless_the_operation_says_so() -> void:
	# Only CardMover.return_discard_to_hand reports the return today: other
	# discard → hand traffic moving onto `pile` must not add the trigger.
	var s := _setup()

	_spied(s).settle(ChangeFinish.Change.pile([_card("P1")], _at(0, LogPlace.AREA_DISCARD),
			_at(0, LogPlace.AREA_HAND), CardFlight.CAUSE_ADD_TO_HAND))

	assert_array(s["trace"]).is_equal(["flight:add_to_hand"])
	_teardown(s)


func test_a_return_from_the_discard_pile_reports_even_when_a_search_took_the_card_out_earlier() -> void:
	# return_discard_to_hand flies from {} when search_discard already took
	# the card out; the return is still reported.
	var s := _setup()
	var card := _card("P1")
	_p(s, 0).add_to_hand(card)

	var change := ChangeFinish.Change.return_from_discard(0, [card], {}, {})
	assert_bool(change.returned_from_discard).is_true()
	_spied(s).settle(change)

	assert_array(s["trace"]).is_equal(["flight:add_to_hand", "report:card_returned_from_discard(0,P1)"])
	_teardown(s)


func test_a_step_past_zone_8_is_decided_once_on_the_record() -> void:
	assert_bool(ChangeFinish.Change.advance_step(0, 8, 9, true).past_zone_8).is_true()
	assert_bool(ChangeFinish.Change.advance_step(0, 7, 8, true).past_zone_8).is_false()
	assert_bool(ChangeFinish.Change.teleport(0, 2, 6, CardFlight.CAUSE_MONSTER_MOVE).past_zone_8).is_false()


func test_a_destroy_keeps_its_cause() -> void:
	var change := ChangeFinish.Change.destroy(0, _card("C1"), 1, DestructionEngine.Cause.OVERLOAD, false, {})

	assert_int(change.destroy_cause).is_equal(DestructionEngine.Cause.OVERLOAD)


# --- the order, with the real report and crush ---


func test_the_order_is_log_flight_signal_report_then_crush() -> void:
	# A battle card the Play action put into its monster's zone (index 1):
	# the play's own line, flight, signal and abilities come first, then the
	# crush: its leave (flight, leave-play) and its destroy (line, signal,
	# abilities), each settled by the same finish (ADR 0005, ADR 0013).
	var s := _setup({"p0": {"monster_zone": 2}})
	var finish := _finish(s)
	finish.dispatcher = SpyDispatcher.new(s["trace"])
	var card := _card("B1")
	_p(s, 0).push_zone_card(1, card)

	var change := finish.settle(ChangeFinish.Change.enter(0, card, _at(0, LogPlace.AREA_HAND), 1,
			EnterZone.Source.HAND, false, true, GameLog.played_battle(0, "B1", 1)))

	assert_array(s["trace"]).is_equal([
		"log:played_battle", "flight:play_battle", "signal:battle_card_played(0,B1,1)",
		"report:enter(0,B1,false,false,true)", "report:battle_card_played(0,B1,1,false)",
		"flight:crush", "report:leave_play(0,B1,1)", "log:battle_card_crushed",
		"signal:battle_card_crushed(0,1,B1)", "report:on_destroy(0,B1,1)", "report:crush_and_revenge(0,B1,true)",
		"report:zone_card_destroyed(0,B1,1)"])
	# The crush's result comes back on the record.
	assert_dict(change.crush_outcomes[0].card).is_equal(card)
	assert_bool(change.crush_outcomes[0].replaced).is_false()
	_teardown(s)


func test_settle_returns_the_record_with_the_when_invading_contexts() -> void:
	var s := _setup({"p0": {"monster_zone": 2, "current_monster": Probe.monster()}})
	Probe.register(s["effect_handler"])
	_p(s, 0).set_monster_zone(3)

	var change := _finish(s).settle(ChangeFinish.Change.advance_step(0, 2, 3, true))

	assert_int(change.invading.size()).is_equal(1)
	assert_dict(change.crush_outcomes).is_empty()
	_teardown(s)


# --- settle_all ---


func test_settle_all_runs_each_stage_for_every_change_then_one_crush() -> void:
	var s := _setup({"p0": {"monster_zone": 2}})
	var a := _card("A")
	var b := _card("B")
	_p(s, 0).push_zone_card(5, a)
	_p(s, 0).push_zone_card(6, b)
	var changes: Array[ChangeFinish.Change] = [
		ChangeFinish.Change.zone_move(0, [a], 3, 5, GameLog.zone_card_moved(0, "A", 3, 5)),
		ChangeFinish.Change.zone_move(0, [b], 4, 6, GameLog.zone_card_moved(0, "B", 4, 6)),
	]

	var settled := _spied(s).settle_all(changes)

	assert_array(s["trace"]).is_equal([
		"log:zone_card_moved", "log:zone_card_moved", "flight:move", "flight:move",
		"report:zone_changed(0,A,3,5)", "report:zone_changed(0,B,4,6)", "crush:0"])
	assert_array(settled).is_equal(changes)
	_teardown(s)


func test_settle_all_flies_every_change_as_one_group() -> void:
	var s := _setup()
	var flights: Array[Dictionary] = []
	(s["events"] as GameEvents).card_flight.connect(func(f: Dictionary) -> void: flights.append(f))
	var changes: Array[ChangeFinish.Change] = [
		ChangeFinish.Change.strategy_left(0, _strategy("S1"), 0, _at(0, LogPlace.AREA_DISCARD),
				CardFlight.CAUSE_STRATEGY_CLEAR, true, {}),
		ChangeFinish.Change.strategy_left(0, _strategy("S2"), 1, _at(0, LogPlace.AREA_DISCARD),
				CardFlight.CAUSE_STRATEGY_CLEAR, true, {}),
	]

	_spied(s).settle_all(changes)

	assert_int(flights.size()).is_equal(2)
	assert_int(flights[1][CardFlight.KEY_GROUP]).is_equal(flights[0][CardFlight.KEY_GROUP])
	_teardown(s)


func test_strategy_cards_settled_one_at_a_time_fly_in_the_callers_group() -> void:
	# The 7.2.3 start-phase clear settles each strategy card on its own (an
	# interceptor may prompt between them) yet flies them as one group.
	var s := _setup()
	var flights: Array[Dictionary] = []
	(s["events"] as GameEvents).card_flight.connect(func(f: Dictionary) -> void: flights.append(f))
	var group := CardFlight.new_group(s["events"])
	var finish := _spied(s)

	finish.settle(ChangeFinish.Change.strategy_left(0, _strategy("S1"), 0, _at(0, LogPlace.AREA_DISCARD),
			CardFlight.CAUSE_STRATEGY_CLEAR, true, {}, group))
	finish.settle(ChangeFinish.Change.strategy_left(0, _strategy("S2"), 1, _at(0, LogPlace.AREA_DISCARD),
			CardFlight.CAUSE_STRATEGY_CLEAR, true, {}, group))

	assert_int(flights.size()).is_equal(2)
	assert_int(flights[0][CardFlight.KEY_GROUP]).is_equal(group)
	assert_int(flights[1][CardFlight.KEY_GROUP]).is_equal(group)
	_teardown(s)


func test_a_strategy_card_without_a_callers_group_flies_in_its_own() -> void:
	var s := _setup()
	var flights: Array[Dictionary] = []
	(s["events"] as GameEvents).card_flight.connect(func(f: Dictionary) -> void: flights.append(f))
	var finish := _spied(s)

	finish.settle(ChangeFinish.Change.strategy_left(0, _strategy("S1"), 0, _at(0, LogPlace.AREA_DISCARD),
			CardFlight.CAUSE_DESTROY, true, {}))
	finish.settle(ChangeFinish.Change.strategy_left(0, _strategy("S2"), 1, _at(0, LogPlace.AREA_DISCARD),
			CardFlight.CAUSE_DESTROY, true, {}))

	assert_int(flights[1][CardFlight.KEY_GROUP]).is_not_equal(flights[0][CardFlight.KEY_GROUP])
	_teardown(s)


func test_each_change_gets_its_own_share_of_the_one_crush() -> void:
	# One crush of every player (the advance step's); p0's advance sees both
	# outcomes, p1's Move only p1's, the Leave none (it cannot crush), and
	# no two changes share a dictionary.
	var s := _setup({"p0": {"monster_zone": 2}})
	_p(s, 0).set_monster_zone(3)
	var finish := _finish(s)
	finish.dispatcher = SpyDispatcher.new(s["trace"])
	var crush := CrushBothCheckTiming.new()
	finish.check_timing = crush
	var changes: Array[ChangeFinish.Change] = [
		ChangeFinish.Change.advance_step(0, 2, 3, false),
		ChangeFinish.Change.zone_move(1, [], 3, 5, {}),
		ChangeFinish.Change.leave(0, 4, [_card("TOP")], _at(0, LogPlace.AREA_DISCARD), "", {}),
	]

	finish.settle_all(changes)

	assert_array(changes[0].crush_outcomes.keys()).contains_exactly_in_any_order([0, 1])
	assert_array(changes[1].crush_outcomes.keys()).is_equal([1])
	assert_object(changes[1].crush_outcomes[1]).is_same(crush.outcomes[1])
	assert_dict(changes[2].crush_outcomes).is_empty()
	changes[0].crush_outcomes.erase(1)
	assert_bool(changes[1].crush_outcomes.has(1)).is_true()
	_teardown(s)


func test_settle_all_crushes_every_player_once_when_any_change_crushes_every_player() -> void:
	var s := _setup({"p0": {"monster_zone": 2}})
	_p(s, 0).set_monster_zone(3)
	var changes: Array[ChangeFinish.Change] = [
		ChangeFinish.Change.advance_step(0, 2, 3, false),
		ChangeFinish.Change.zone_move(0, [], 3, 5, {}),
	]

	_spied(s).settle_all(changes)

	assert_array((s["trace"] as Array).filter(func(t: String) -> bool: return t.begins_with("crush:"))) \
			.is_equal(["crush:-1"])
	_teardown(s)


func test_settle_all_rejects_a_teleport_batched_with_a_monster_step() -> void:
	# The log scope holds one move: a teleport (ends_fold) closing the fold
	# would end the batched step's held move early, so the batch is refused
	# and nothing of it settles.
	var s := _setup({"p0": {"monster_zone": 2}})
	_p(s, 0).set_monster_zone(6)
	var changes: Array[ChangeFinish.Change] = [
		ChangeFinish.Change.advance_step(0, 2, 3, false),
		ChangeFinish.Change.teleport(0, 3, 6, CardFlight.CAUSE_MONSTER_MOVE),
	]
	var finish := _spied(s)

	@warning_ignore("redundant_await")
	await assert_error(func() -> void: finish.settle_all(changes)) \
			.is_push_error(ChangeFinish.MIXED_FOLD_ERROR)

	assert_array(s["trace"]).is_empty()
	_teardown(s)


func test_settle_all_settles_a_teleport_batched_with_a_change_that_does_not_fold() -> void:
	var s := _setup({"p0": {"monster_zone": 2}})
	_p(s, 0).set_monster_zone(6)
	var changes: Array[ChangeFinish.Change] = [
		ChangeFinish.Change.teleport(0, 2, 6, CardFlight.CAUSE_MONSTER_MOVE),
		ChangeFinish.Change.reveal([_card("R1")], _at(0, LogPlace.AREA_HAND)),
	]

	_spied(s).settle_all(changes)

	assert_array(s["trace"]).is_equal([
		"flight:monster_move", "flight:reveal", "signal:monster_advanced(0,2,6)", "log:monster_moved",
		"crush:0"])
	_teardown(s)


func test_settle_all_of_nothing_does_nothing() -> void:
	var s := _setup()
	var none: Array[ChangeFinish.Change] = []

	assert_array(_spied(s).settle_all(none)).is_empty()
	assert_array(s["trace"]).is_empty()
	_teardown(s)


func test_settle_is_settle_all_of_one() -> void:
	var s := _setup()
	var change := ChangeFinish.Change.reveal([_card("R1")], _at(0, LogPlace.AREA_HAND))

	assert_object(_spied(s).settle(change)).is_same(change)
	_teardown(s)


# --- close_fold ---


func test_close_fold_emits_the_held_steps_of_one_move_as_one_entry() -> void:
	var s := _setup({"p0": {"monster_zone": 2}})
	var finish := _spied(s)
	var tokens: Array[Dictionary] = []
	(s["effect_handler"] as EffectHandler).log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	_p(s, 0).set_monster_zone(3)
	finish.settle(ChangeFinish.Change.advance_step(0, 2, 3, false))
	_p(s, 0).set_monster_zone(4)
	finish.settle(ChangeFinish.Change.advance_step(0, 3, 4, false))
	assert_array(tokens).is_empty()

	finish.close_fold()

	assert_int(tokens.size()).is_equal(1)
	assert_str(str(tokens[0]["type"])).is_equal("monster_moved")
	assert_int(int(tokens[0]["from_zone"])).is_equal(2)
	assert_int(int(tokens[0]["to_zone"])).is_equal(4)
	assert_array(tokens[0][GameLog.KEY_STEPS]).is_equal([[2, 3], [3, 4]])
	_teardown(s)


func test_close_fold_with_nothing_held_emits_nothing() -> void:
	var s := _setup()

	_spied(s).close_fold()

	assert_array(s["trace"]).is_empty()
	_teardown(s)


# --- a bare session ---


func test_a_session_without_a_bus_settles_without_flights_or_signals() -> void:
	var s := _setup()
	var handler: EffectHandler = s["effect_handler"]
	handler.events = null
	_p(s, 0).set_rage(2)

	_spied(s).settle(ChangeFinish.Change.rage(0, 0, 2, CardFlight.CAUSE_RAGE_INCREASE, GameLog.rage_gained(0, 2, 2)))

	assert_array(s["trace"]).is_equal(["log:rage_gained", "report:rage_changed(0,0,2)"])
	_teardown(s)
