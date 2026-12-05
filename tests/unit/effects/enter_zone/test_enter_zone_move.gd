extends GdUnitTestSuite

## EnterZone.move_stack: a zone's whole stack moves to another zone. It
## overloads the destination, and the moved card stays in play, so it fires
## on_zone_changed (EBP04-067 link) and no <Enter> or "when played".

const States := preload("res://tests/fixtures/states.gd")
const Probe := preload("res://tests/fixtures/effects/enter_zone_probe.gd")

const Source := EnterZone.Source

const MONSTER_ZONE_IDX := 3  # p0's monster in zone 4
const ZONE := 5
const WATCH_ZONE := 0


## p0 with its monster in zone 4 and a probe watcher in zone 1.
func _setup(p0: Dictionary = {}) -> Dictionary:
	var p0_opts: Dictionary = {"monster_zone": MONSTER_ZONE_IDX + 1,
			"zone_cards": {WATCH_ZONE: Probe.card("WATCH")}}
	for key: String in p0:
		if key == "zone_cards":
			p0_opts["zone_cards"].merge(p0[key])
		else:
			p0_opts[key] = p0[key]
	var state := States.make_state({"p0": p0_opts})
	var s := States.make_session(state)
	s["state"] = state
	s["probe"] = Probe.register(s["effect_handler"])
	return s


func _teardown(s: Dictionary) -> void:
	var ah: ActionHandler = s["action_handler"]
	ah.teardown()
	var handler: EffectHandler = s["effect_handler"]
	handler.teardown()


func _enter(s: Dictionary, card: Dictionary, zone: int, source: EnterZone.Source,
		stack_on_top: bool = false) -> bool:
	var handler: EffectHandler = s["effect_handler"]
	return handler.enter_zone.enter(0, card, zone, source, true, stack_on_top)


## Resolve the check timing and return what the probe saw.
func _resolve(s: Dictionary) -> Array:
	var handler: EffectHandler = s["effect_handler"]
	await handler.check_timing.resolve()
	return s["probe"].seen


func test_a_stack_moves_overloads_the_destination_and_fires_zone_changed() -> void:
	var top := Probe.card("TOP")
	var under := Probe.card("UNDER")
	var s := _setup({"zone_cards": {ZONE: Probe.card("OLD"), 1: top}})
	var p0: PlayerState = s["state"].players[0]
	p0.zones[1].append(under)

	assert_bool(s["effect_handler"].enter_zone.move_stack(0, 1, ZONE)).is_true()

	assert_bool(p0.zone_has_cards(1)).is_false()
	assert_array(p0.zones[ZONE]).contains_exactly([top, under])
	assert_array(await _resolve(s)).contains_exactly_in_any_order([
			"leave:OLD:%d" % ZONE, "moved:TOP:1>%d" % ZONE])
	_teardown(s)


func test_moving_an_empty_zone_or_onto_itself_does_nothing() -> void:
	var top := Probe.card("TOP")
	var s := _setup({"zone_cards": {1: top}})

	assert_bool(s["effect_handler"].enter_zone.move_stack(0, 2, ZONE)).is_false()
	assert_bool(s["effect_handler"].enter_zone.move_stack(0, 1, 1)).is_false()

	assert_array(s["state"].players[0].zones[1]).contains_exactly([top])
	assert_array(await _resolve(s)).is_empty()
	_teardown(s)


## EnterZone.move_under: "put this card under <card> in your zones" (EBP03-042
## / 043). The card stays in a zone, so it is a Move (hunterdurbin/godzilla-sim-issue-tracker#35 row 9): it fires
## on_zone_changed, not on_leave_play. The cards that were under it go to the
## discard pile, not destroyed (5.12.1.1).
func test_putting_a_card_under_another_zone_fires_zone_changed_not_leave_play() -> void:
	var top := Probe.card("TOP")
	var under := Probe.card("UNDER")
	var target := Probe.card("TARGET")
	var s := _setup({"zone_cards": {1: top, ZONE: target}})
	var p0: PlayerState = s["state"].players[0]
	p0.zones[1].append(under)

	assert_bool(s["effect_handler"].enter_zone.move_under(0, 1, ZONE)).is_true()

	assert_bool(p0.zone_has_cards(1)).is_false()
	assert_array(p0.zones[ZONE]).contains_exactly([target, top])
	assert_array(p0.discard_pile).contains_exactly([under])
	assert_array(p0.cards_destroyed_this_turn).is_empty()
	assert_array(await _resolve(s)).contains_exactly(["moved:TOP:1>%d" % ZONE])
	_teardown(s)


func test_putting_a_card_under_an_empty_zone_or_itself_does_nothing() -> void:
	var top := Probe.card("TOP")
	var s := _setup({"zone_cards": {1: top}})

	assert_bool(s["effect_handler"].enter_zone.move_under(0, 1, ZONE)).is_false()
	assert_bool(s["effect_handler"].enter_zone.move_under(0, 1, 1)).is_false()
	assert_bool(s["effect_handler"].enter_zone.move_under(0, 2, 1)).is_false()

	assert_array(s["state"].players[0].zones[1]).contains_exactly([top])
	assert_array(await _resolve(s)).is_empty()
	_teardown(s)


## Crush (11.3) is an interrupt rule action (11.1.2.1): a stack moved into
## its master's monster's zone is destroyed by the move itself, not at the
## next check timing. Its abilities still enter standby.
func test_a_stack_moved_into_its_monsters_zone_is_crushed_at_once() -> void:
	var top := Probe.card("TOP")
	var s := _setup({"zone_cards": {1: top}})
	var p0: PlayerState = s["state"].players[0]
	var crushed := _watch_crushes(s)

	assert_bool(s["effect_handler"].enter_zone.move_stack(0, 1, MONSTER_ZONE_IDX)).is_true()

	assert_bool(p0.zone_has_cards(MONSTER_ZONE_IDX)).is_false()
	assert_array(p0.discard_pile).contains_exactly([top])
	assert_array(crushed).contains_exactly([[0, MONSTER_ZONE_IDX, "TOP"]])
	assert_array(await _resolve(s)).contains_exactly_in_any_order([
			"moved:TOP:1>%d" % MONSTER_ZONE_IDX, "leave:TOP:%d" % MONSTER_ZONE_IDX])
	_teardown(s)


## CardMover.swap_zones with the (empty) monster's zone moves the other stack
## into it: the same immediate Crush (11.3, 11.1.2.1).
func test_a_stack_swapped_into_its_monsters_zone_is_crushed_at_once() -> void:
	var top := Probe.card("TOP")
	var s := _setup({"zone_cards": {1: top}})
	var p0: PlayerState = s["state"].players[0]
	var crushed := _watch_crushes(s)

	s["effect_handler"].swap_zones(p0, 1, MONSTER_ZONE_IDX)

	assert_bool(p0.zone_has_cards(1)).is_false()
	assert_bool(p0.zone_has_cards(MONSTER_ZONE_IDX)).is_false()
	assert_array(p0.discard_pile).contains_exactly([top])
	assert_array(crushed).contains_exactly([[0, MONSTER_ZONE_IDX, "TOP"]])
	assert_array(await _resolve(s)).contains_exactly_in_any_order([
			"moved:TOP:1>%d" % MONSTER_ZONE_IDX, "leave:TOP:%d" % MONSTER_ZONE_IDX])
	_teardown(s)


## A Move on the opponent's field (EBP02-057 moves the opponent's battle
## card) crushes against that field's monster: the crushed card's master is
## the field's player (11.3.3), not the effect's.
func test_a_stack_moved_on_the_opponents_field_is_crushed_by_their_monster() -> void:
	var state := States.make_state({"p1": {"monster_zone": MONSTER_ZONE_IDX + 1,
			"zone_cards": {1: Probe.card("THEIRS")}},
			"p0": {"monster_zone": 1, "zone_cards": {MONSTER_ZONE_IDX: Probe.card("MINE")}}})
	var s := States.make_session(state)
	Probe.register(s["effect_handler"])
	var crushed := _watch_crushes(s)

	assert_bool(s["effect_handler"].enter_zone.move_stack(1, 1, MONSTER_ZONE_IDX)).is_true()

	assert_bool(state.players[1].zone_has_cards(MONSTER_ZONE_IDX)).is_false()
	assert_bool(state.players[0].zone_has_cards(MONSTER_ZONE_IDX)).is_true()
	assert_array(crushed).contains_exactly([[1, MONSTER_ZONE_IDX, "THEIRS"]])
	_teardown(s)


## Record each GameEvents.battle_card_crushed as [player, zone, card id].
func _watch_crushes(s: Dictionary) -> Array:
	var crushed: Array = []
	var events: GameEvents = s["events"]
	events.battle_card_crushed.connect(func(pid: int, zone: int, card: Dictionary) -> void:
		crushed.append([pid, zone, card.get("id")]))
	return crushed
