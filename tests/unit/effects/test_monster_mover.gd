extends GdUnitTestSuite

## MonsterMover, the monster-movement module (GLOSSARY: Advance): the sole
## writer of monster_zone. An advance runs Crush per step and submits the
## "monster advances" entries; only an advance from an invasion (5.13)
## submits <When invading> (12.3) and can move past zone 8 for victory
## through invasion (5.13.1.1.2). Retreat crushes per step without advance
## triggers; teleport crushes only its destination.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Probe := preload("res://tests/fixtures/effects/monster_movement_probe.gd")


## p0's probe monster in `zone`; opts merge into p0's options.
func _setup(zone: int, p0: Dictionary = {}, p1: Dictionary = {}) -> Dictionary:
	var p0_opts: Dictionary = {"monster_zone": zone, "current_monster": Probe.monster()}
	p0_opts.merge(p0, true)
	var state := States.make_state({"p0": p0_opts, "p1": p1})
	var s := States.make_session(state)
	s["state"] = state
	s["probe"] = Probe.register(s["effect_handler"])
	return s


func _teardown(s: Dictionary) -> void:
	var ah: ActionHandler = s["action_handler"]
	ah.teardown()
	var handler: EffectHandler = s["effect_handler"]
	handler.teardown()


func _mover(s: Dictionary) -> MonsterMover:
	var handler: EffectHandler = s["effect_handler"]
	return handler.monster_mover


## Resolve the check timing and return what the probe saw.
func _resolve(s: Dictionary) -> Array:
	var handler: EffectHandler = s["effect_handler"]
	await handler.check_timing.resolve()
	return s["probe"].seen


func _p0(s: Dictionary) -> PlayerState:
	return s["state"].players[0]


# --- advance ---


func test_an_advance_from_an_invasion_submits_when_invading_and_advance_per_step() -> void:
	var s := _setup(2)

	var victory := _mover(s).advance(0, 2, true)

	assert_bool(victory).is_false()
	assert_int(_p0(s).monster_zone).is_equal(4)
	assert_array(await _resolve(s)).contains_exactly_in_any_order([
			"invading:MON:2>3", "advance:MON:2>3",
			"invading:MON:3>4", "advance:MON:3>4"])
	_teardown(s)


func test_an_advance_not_from_an_invasion_submits_no_when_invading() -> void:
	var s := _setup(2)

	_mover(s).advance(0, 2, false)

	assert_int(_p0(s).monster_zone).is_equal(4)
	assert_array(await _resolve(s)).contains_exactly_in_any_order([
			"advance:MON:2>3", "advance:MON:3>4"])
	_teardown(s)


func test_an_advance_crushes_the_battle_card_in_each_zone_it_crosses() -> void:
	var crossed := Probe.card("CROSSED")
	var s := _setup(1, {"zone_cards": {1: crossed}})  # zone 2

	_mover(s).advance(0, 3, false)

	assert_int(_p0(s).monster_zone).is_equal(4)
	assert_bool(_p0(s).zone_has_cards(1)).is_false()
	assert_array(_p0(s).discard_pile).contains([crossed])
	assert_array(await _resolve(s)).contains(["leave:CROSSED:1"])
	_teardown(s)


func test_an_invasion_past_an_undefended_zone_8_is_victory() -> void:
	var s := _setup(8)

	var victory := _mover(s).advance(0, 2, true)

	assert_bool(victory).is_true()
	assert_int(_p0(s).monster_zone).is_equal(9)
	assert_array(await _resolve(s)).contains_exactly(["invading:MON:8>9"])
	_teardown(s)


func test_an_invasion_stops_at_zone_8_when_the_opponent_defends_it() -> void:
	var s := _setup(8, {}, {"zone_cards": {7: Probe.card("DEFENDER")}})

	var victory := _mover(s).advance(0, 1, true)

	assert_bool(victory).is_false()
	assert_int(_p0(s).monster_zone).is_equal(8)
	assert_bool((s["effect_handler"] as EffectHandler).check_timing.has_pending()).is_false()
	_teardown(s)


func test_an_invasion_past_a_zone_8_holding_a_lone_strategy_card_is_victory() -> void:
	# 5.13.1.1.2: "your opponent's zone with the zone number 8 is not
	# occupied by a battle card". A lone strategy card is an illegal card
	# (11.4.1) awaiting the next rule actions, not a battle card.
	var s := _setup(8, {}, {"zone_cards": {7: Cards.strategy(1)}})

	var victory := _mover(s).advance(0, 1, true)

	assert_bool(victory).is_true()
	assert_int(_p0(s).monster_zone).is_equal(9)
	_teardown(s)


func test_an_advance_not_from_an_invasion_stops_at_zone_8() -> void:
	var s := _setup(7)

	var victory := _mover(s).advance(0, 3, false)

	assert_bool(victory).is_false()
	assert_int(_p0(s).monster_zone).is_equal(8)
	assert_array(await _resolve(s)).contains_exactly(["advance:MON:7>8"])
	_teardown(s)


func test_advance_to_zone_stops_at_the_target() -> void:
	var s := _setup(3)

	_mover(s).advance_to_zone(0, 5)

	assert_int(_p0(s).monster_zone).is_equal(5)
	assert_array(await _resolve(s)).contains_exactly_in_any_order([
			"advance:MON:3>4", "advance:MON:4>5"])
	_teardown(s)


func test_an_advance_emits_monster_advanced_per_step() -> void:
	var s := _setup(2)
	var moves := _record_advanced(s)

	_mover(s).advance(0, 2, false)

	assert_array(moves).is_equal([[0, 2, 3], [0, 3, 4]])
	_teardown(s)


func test_an_effect_advance_emits_monster_advanced_and_monster_changed_per_step() -> void:
	var s := _setup(2)
	var handler: EffectHandler = s["effect_handler"]
	var moves := _record_advanced(s)
	var changes := _count_changed(_p0(s))

	handler.advance_monster_to_zone(0, 4)

	assert_int(_p0(s).monster_zone).is_equal(4)
	assert_array(moves).is_equal([[0, 2, 3], [0, 3, 4]])
	assert_int(changes[0]).is_equal(2)
	_teardown(s)


func test_an_invasion_emits_monster_changed_on_every_step() -> void:
	# PlayerState.set_monster_zone emits per move (hunterdurbin/godzilla-sim-issue-tracker#23): nothing is
	# held back until the invasion ends.
	var s := _setup(7)
	var changes := _count_changed(_p0(s))

	assert_bool(_mover(s).advance(0, 1, true)).is_false()
	assert_int(changes[0]).is_equal(1)

	assert_bool(_mover(s).advance(0, 1, true)).is_true()
	assert_int(changes[0]).is_equal(2)
	_teardown(s)


func _record_advanced(s: Dictionary) -> Array:
	var events: GameEvents = s["events"]
	var moves: Array = []
	events.monster_advanced.connect(func(pid: int, from: int, to: int) -> void:
		moves.append([pid, from, to]))
	return moves


## One-slot counter (an Array, so the lambda can mutate it).
func _count_changed(player: PlayerState) -> Array:
	var count: Array = [0]
	player.monster_changed.connect(func() -> void: count[0] += 1)
	return count


# --- retreat ---


func test_a_retreat_crushes_per_step_without_advance_triggers() -> void:
	var crossed := Probe.card("CROSSED")
	var s := _setup(5, {"zone_cards": {3: crossed}})  # zone 4

	_mover(s).retreat_to_zone(0, 2)

	assert_int(_p0(s).monster_zone).is_equal(2)
	assert_bool(_p0(s).zone_has_cards(3)).is_false()
	assert_array(await _resolve(s)).contains_exactly(["leave:CROSSED:3"])
	_teardown(s)


func test_an_effect_retreat_emits_monster_advanced_and_monster_changed_per_step() -> void:
	# monster_advanced reports every move, downward ones included (as the
	# counter retreat's teleport does).
	var s := _setup(5)
	var handler: EffectHandler = s["effect_handler"]
	var moves := _record_advanced(s)
	var changes := _count_changed(_p0(s))

	handler.retreat_monster_to_zone(0, 3)

	assert_int(_p0(s).monster_zone).is_equal(3)
	assert_array(moves).is_equal([[0, 5, 4], [0, 4, 3]])
	assert_int(changes[0]).is_equal(2)
	_teardown(s)


# --- teleport ---


func test_a_teleport_crushes_only_its_destination() -> void:
	var crossed := Probe.card("CROSSED")
	var landed := Probe.card("LANDED")
	var s := _setup(3, {"zone_cards": {4: crossed, 7: landed}})  # zones 5 and 8

	_mover(s).teleport(0, 8)

	assert_int(_p0(s).monster_zone).is_equal(8)
	assert_array(_p0(s).zones[4]).contains_exactly([crossed])
	assert_bool(_p0(s).zone_has_cards(7)).is_false()
	assert_array(await _resolve(s)).contains_exactly(["leave:LANDED:7"])
	_teardown(s)


func test_a_counter_retreat_moves_zone_8_back_to_zone_3_and_crushes_it() -> void:
	var landed := Probe.card("LANDED")
	var s := _setup(8, {"zone_cards": {2: landed}})  # zone 3
	var moves := _record_advanced(s)

	assert_bool(_mover(s).counter_retreat(0)).is_true()

	assert_int(_p0(s).monster_zone).is_equal(3)
	assert_array(moves).is_equal([[0, 8, 3]])
	assert_bool(_p0(s).zone_has_cards(2)).is_false()
	assert_array(await _resolve(s)).contains_exactly(["leave:LANDED:2"])
	_teardown(s)


func test_a_counter_retreat_leaves_zones_below_6_in_place() -> void:
	var s := _setup(5)

	assert_bool(_mover(s).counter_retreat(0)).is_false()

	assert_int(_p0(s).monster_zone).is_equal(5)
	_teardown(s)


# --- Every move settles (ADR 0013, hunterdurbin/godzilla-sim-issue-tracker#261) ---


## Records each change MonsterMover hands the change finish and each fold it
## closes, then finishes them as the real one does: a "settle:" in the trace
## came through settle, and what follows it is that settle's work.
class FinishSpy:
	extends ChangeFinish
	var trace: Array[String]

	func _init(into: Array[String]) -> void:
		super()
		trace = into

	func settle_all(changes: Array[Change]) -> Array[Change]:
		for change in changes:
			trace.append("settle:%s" % ChangeFinish.Kind.keys()[change.kind])
		return super(changes)

	func close_fold() -> void:
		trace.append("close_fold")
		super()


## Trace log entries, card flights and monster_advanced, with MonsterMover's
## change finish spied on (FinishSpy). Returns the trace.
func _traced(s: Dictionary) -> Array[String]:
	var handler: EffectHandler = s["effect_handler"]
	var trace: Array[String] = []
	handler.log_message.connect(func(token: Dictionary) -> void:
		trace.append("log:%s" % token.get("type")))
	handler.events.card_flight.connect(func(flight: Dictionary) -> void:
		trace.append("flight:%s" % flight[CardFlight.KEY_CAUSE]))
	handler.events.monster_advanced.connect(func(_pid: int, from: int, to: int) -> void:
		trace.append("signal:%d>%d" % [from, to]))
	var finish_spy := FinishSpy.new(trace)
	finish_spy.wire(handler)
	handler.monster_mover.change_finish = finish_spy
	s["spy"] = finish_spy
	return trace


func _teardown_traced(s: Dictionary) -> void:
	(s["spy"] as FinishSpy).unwire()
	_teardown(s)


func test_an_invasion_settles_each_step_then_closes_the_fold() -> void:
	# Step 7>8 crushes p0's own battle card in zone 8; step 8>9 goes past
	# the undefended zone 8 (victory, no crush). Each step: settle (log held,
	# flight, signal, report, crush); the crush's own entry flushes the held
	# step first (its flight goes before it, as before settle); the move's
	# entry closes when the advance returns.
	var crossed := Probe.card("CROSSED")
	var s := _setup(7, {"zone_cards": {7: crossed}})
	var trace := _traced(s)

	var victory := _mover(s).advance(0, 2, true)

	assert_bool(victory).is_true()
	assert_int(_p0(s).monster_zone).is_equal(9)
	assert_array(trace).is_equal(["settle:ADVANCE_STEP", "flight:advance", "signal:7>8",
			"flight:crush", "log:monster_moved", "log:battle_card_crushed",
			"settle:ADVANCE_STEP", "flight:advance", "signal:8>9",
			"close_fold", "log:monster_moved"])
	assert_array(await _resolve(s)).contains_exactly_in_any_order([
			"invading:MON:7>8", "advance:MON:7>8", "advance:CROSSED:7>8", "leave:CROSSED:7",
			"invading:MON:8>9"])
	_teardown_traced(s)


func test_a_retreat_settles_each_step_then_closes_the_fold() -> void:
	var crossed := Probe.card("CROSSED")
	var s := _setup(5, {"zone_cards": {3: crossed}})  # zone 4
	var trace := _traced(s)

	_mover(s).retreat_to_zone(0, 3)

	assert_array(trace).is_equal(["settle:RETREAT_STEP", "flight:retreat", "signal:5>4",
			"flight:crush", "log:monster_moved", "log:battle_card_crushed",
			"settle:RETREAT_STEP", "flight:retreat", "signal:4>3",
			"close_fold", "log:monster_moved"])
	_teardown_traced(s)


func test_a_teleport_logs_its_move_before_the_crush_flies() -> void:
	# The teleport's one entry is emitted before its destination's crush
	# (the TELEPORT row's ends_fold), so the crushed card's flight follows it.
	var landed := Probe.card("LANDED")
	var s := _setup(3, {"zone_cards": {7: landed}})  # zone 8
	var trace := _traced(s)

	_mover(s).teleport(0, 8)

	var moved := trace.find("log:monster_moved")
	var crush_flight := trace.find("flight:crush")
	assert_int(moved).is_greater_equal(0)
	assert_int(crush_flight).is_greater(moved)
	assert_array(trace.slice(0, moved + 1)).is_equal(["settle:TELEPORT", "flight:monster_move", "signal:3>8",
			"close_fold", "log:monster_moved"])
	_teardown_traced(s)


func test_a_counter_retreat_settles_one_teleport() -> void:
	var s := _setup(7)
	var trace := _traced(s)

	assert_bool(_mover(s).counter_retreat(0)).is_true()

	assert_array(trace).is_equal(["settle:TELEPORT", "flight:retreat", "signal:7>4",
			"close_fold", "log:monster_moved"])
	_teardown_traced(s)
