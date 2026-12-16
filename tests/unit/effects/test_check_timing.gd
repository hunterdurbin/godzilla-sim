extends GdUnitTestSuite

## CheckTiming (10.4.3): rule actions — crush (11.3) and illegal cards (11.4) —
## the standby pool (turn player first, order choice, abilities spawned
## mid-resolution), queueing behind a running ability, and the active-ability
## bookkeeping of run_effect.
##
## Built from a GameState + ScriptedPlayerInput + hand-made StandbyEntry
## objects; CheckTiming reaches the trigger collectors and the order prompt
## through a bare EffectHandler (no ActionHandler / session wiring).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func _handler(state: GameState, input: PlayerInput = null) -> EffectHandler:
	var handler := EffectHandler.new()
	handler.setup(state, input if input else ScriptedPlayerInput.new())
	return handler


func _entry(player_id: int, card: Dictionary, callback: Callable) -> StandbyEntry:
	return StandbyEntry.new(player_id, card, callback)


# --- Rule actions ---

func test_crush_destroys_battle_card_under_monster() -> void:
	var state := States.make_state({"allow_illegal": true, "p0": {
		"monster_zone": 3,
		"zone_cards": {2: Cards.battle(1, 5000, "UNDER")},
	}})
	var ct := _handler(state).check_timing

	await ct.resolve()

	assert_bool(state.players[0].zone_has_cards(2)).is_false()
	assert_int(state.players[0].discard_pile.size()).is_equal(1)
	assert_int(state.players[0].cards_destroyed_this_turn.size()).is_equal(1)


func test_crush_checks_both_players_turn_player_first() -> void:
	var state := States.make_state({"allow_illegal": true, 
		"current_player_id": 1,
		"p0": {"monster_zone": 2, "zone_cards": {1: Cards.battle(1, 5000, "P0")}},
		"p1": {"monster_zone": 5, "zone_cards": {4: Cards.battle(1, 5000, "P1")}},
	})
	var handler := _handler(state)
	handler.events = GameEvents.new()
	var crush_order: Array = []
	handler.events.battle_card_crushed.connect(func(pid: int, _z: int, _c: Dictionary) -> void:
		crush_order.append(pid))

	await handler.check_timing.resolve()

	# Turn player (1) crushes first (11.1.2.1.1).
	assert_array(crush_order).contains_exactly([1, 0])


func test_no_crush_when_zone_clear() -> void:
	var state := States.make_state({"p0": {
		"monster_zone": 3,
		"zone_cards": {4: Cards.battle(1, 5000, "ELSEWHERE")},
	}})
	await _handler(state).check_timing.resolve()
	assert_bool(state.players[0].zone_has_cards(4)).is_true()
	assert_int(state.players[0].discard_pile.size()).is_equal(0)


func test_crush_now_crushes_only_the_named_player() -> void:
	var state := States.make_state({"allow_illegal": true, 
		"p0": {"monster_zone": 2, "zone_cards": {1: Cards.battle(1, 5000, "P0")}},
		"p1": {"monster_zone": 5, "zone_cards": {4: Cards.battle(1, 5000, "P1")}},
	})
	_handler(state).check_timing.crush_now(1)
	assert_bool(state.players[0].zone_has_cards(1)).is_true()
	assert_bool(state.players[1].zone_has_cards(4)).is_false()


func test_a_lone_strategy_card_in_the_monsters_zone_is_an_illegal_card_not_crushed() -> void:
	# 11.3.3 crushes a battle card; a strategy card not stacked under another
	# card is an illegal card (11.4.1): discarded, not destroyed (no crush).
	var lone := Cards.strategy(1, "LONE")
	var state := States.make_state({"allow_illegal": true, "p0": {
		"monster_zone": 3,
		"zone_cards": {2: lone},
	}})
	var handler := _handler(state)
	handler.events = GameEvents.new()
	var crushed: Array = []
	handler.events.battle_card_crushed.connect(func(_p: int, _z: int, c: Dictionary) -> void:
		crushed.append(c["id"]))

	handler.check_timing.crush_now(0)
	assert_array(crushed).is_empty()
	assert_bool(state.players[0].zone_has_cards(2)).is_true()

	await handler.check_timing.resolve()

	assert_bool(state.players[0].zone_has_cards(2)).is_false()
	assert_array(state.players[0].discard_pile).contains_exactly([lone])
	assert_array(crushed).is_empty()
	assert_array(state.players[0].cards_destroyed_this_turn).is_empty()


func test_crush_destroys_the_battle_card_on_top_and_discards_the_cards_under_it() -> void:
	# The battle card on top is in the zone and is destroyed (11.3.3); the
	# strategy card under it goes to the discard with it but is not
	# destroyed (5.12.1.1: "other than a card below the topmost card").
	var top := Cards.battle(1, 5000, "TOP")
	var under := Cards.strategy(1, "UNDER")
	var state := States.make_state({"allow_illegal": true, "p0": {
		"monster_zone": 3,
		"zone_cards": {2: top},
	}})
	state.players[0].add_card_under_zone(2, under)
	var handler := _handler(state)
	handler.events = GameEvents.new()
	var crushed: Array = []
	handler.events.battle_card_crushed.connect(func(_p: int, _z: int, c: Dictionary) -> void:
		crushed.append(c["id"]))

	handler.check_timing.crush_now(0)

	assert_array(crushed).contains_exactly(["TOP"])
	assert_bool(state.players[0].zone_has_cards(2)).is_false()
	assert_array(state.players[0].discard_pile).contains_exactly_in_any_order([top, under])
	assert_array(state.players[0].cards_destroyed_this_turn).contains_exactly([top])


func test_a_battle_card_under_a_strategy_card_in_the_monsters_zone_is_not_crushed() -> void:
	# Q163: "Cards stacked underneath are not considered to be in the zone."
	# With a strategy card on top, no battle card is in the monster's zone:
	# no crush (11.3.2). The strategy card is an illegal card (11.4.1) and
	# leaves for the discard, taking the stack under it along; nothing is
	# destroyed.
	var top := Cards.strategy(1, "TOP")
	var under := Cards.battle(1, 5000, "UNDER")
	var state := States.make_state({"allow_illegal": true, "p0": {
		"monster_zone": 3,
		"zone_cards": {2: top},
	}})
	state.players[0].add_card_under_zone(2, under)
	var handler := _handler(state)
	handler.events = GameEvents.new()
	var crushed: Array = []
	handler.events.battle_card_crushed.connect(func(_p: int, _z: int, c: Dictionary) -> void:
		crushed.append(c["id"]))

	await handler.check_timing.resolve()

	assert_array(crushed).is_empty()
	assert_bool(state.players[0].zone_has_cards(2)).is_false()
	assert_array(state.players[0].discard_pile).contains_exactly_in_any_order([top, under])
	assert_array(state.players[0].cards_destroyed_this_turn).is_empty()


func test_illegal_strategy_in_zone_discarded() -> void:
	var state := States.make_state({"p0": {
		"zone_cards": {4: Cards.strategy(1, "ILLEGAL")},
	}})
	await _handler(state).check_timing.resolve()
	assert_bool(state.players[0].zone_has_cards(4)).is_false()
	assert_int(state.players[0].discard_pile.size()).is_equal(1)


func test_a_lone_monster_card_in_a_zone_is_an_illegal_card() -> void:
	# 11.4.1: "monster cards that are not a part of an invading monster" in a
	# zone are illegal: discarded, not crushed (11.3.3 crushes a battle card).
	var stray := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "STRAY")
	var state := States.make_state({"allow_illegal": true, "p0": {
		"monster_zone": 3,
		"zone_cards": {2: stray},
	}})
	var handler := _handler(state)
	handler.events = GameEvents.new()
	var crushed: Array = []
	handler.events.battle_card_crushed.connect(func(_p: int, _z: int, c: Dictionary) -> void:
		crushed.append(c["id"]))

	await handler.check_timing.resolve()

	assert_bool(state.players[0].zone_has_cards(2)).is_false()
	assert_array(state.players[0].discard_pile).contains_exactly([stray])
	assert_array(crushed).is_empty()
	assert_array(state.players[0].cards_destroyed_this_turn).is_empty()


func test_illegal_battle_card_in_strategy_zone_discarded() -> void:
	var state := States.make_state({"p0": {
		"strategy_zones": [Cards.battle(1, 5000, "WRONG-SLOT")],
	}})
	await _handler(state).check_timing.resolve()
	assert_bool(state.players[0].strategy_zones[0].is_empty()).is_true()
	assert_int(state.players[0].discard_pile.size()).is_equal(1)


# --- "Then," (5.20) ---

func test_reach_then_performs_rule_actions_mid_effect() -> void:
	# 5.20.1.1: when the effect reaches "Then," rule actions are performed
	# once, inside the resolving effect, before the rest of it — here the
	# crush (11.3) and an illegal strategy card in a zone (11.4).
	var state := States.make_state({"allow_illegal": true, "p0": {
		"monster_zone": 3,
		"zone_cards": {2: Cards.battle(1, 5000, "UNDER"), 4: Cards.strategy(1, "ILLEGAL")},
	}})
	var handler := _handler(state)
	var p0 := state.players[0]
	var seen: Array = []
	var effect := func() -> void:
		seen.append(p0.discard_pile.size())
		handler.reach_then()
		seen.append(p0.discard_pile.size())
	await handler.check_timing.run_effect(0, Cards.strategy(1, "SOURCE"), effect)

	assert_array(seen).contains_exactly([0, 2])
	assert_bool(p0.zone_has_cards(2)).is_false()
	assert_bool(p0.zone_has_cards(4)).is_false()


func test_reach_then_leaves_standby_for_the_check_timing() -> void:
	# 5.20.1.1 performs rule actions only: abilities in standby still wait for
	# the check timing after the effect (10.4.3.2).
	var state := States.make_state()
	var handler := _handler(state)
	var ct := handler.check_timing
	var ran: Array = []
	var effect := func() -> void:
		ct.submit([_entry(0, Cards.battle(1, 5000, "WAITING"), func() -> void: ran.append("waiting"))])
		handler.reach_then()
		ran.append("after-then")
	ct.submit([_entry(0, Cards.strategy(1, "SOURCE"), effect)])
	await ct.resolve()

	assert_array(ran).contains_exactly(["after-then", "waiting"])


func test_reach_then_outside_a_pass_never_resolves_standby() -> void:
	# With no pass or ability running, a check timing would play the pool;
	# "Then," performs rule actions only (5.20.1.1).
	var state := States.make_state({"p0": {"zone_cards": {4: Cards.strategy(1, "ILLEGAL")}}})
	var handler := _handler(state)
	var ct := handler.check_timing
	var ran: Array = []
	ct.submit([_entry(0, Cards.battle(1, 5000, "WAITING"), func() -> void: ran.append("waiting"))])

	handler.reach_then()

	assert_bool(state.players[0].zone_has_cards(4)).is_false()
	assert_array(ran).is_empty()
	assert_bool(ct.has_pending()).is_true()


# --- Standby pool ---

func test_submit_only_queues_until_the_check_timing() -> void:
	var state := States.make_state()
	var ct := _handler(state).check_timing
	var ran: Array = []
	ct.submit([_entry(0, Cards.battle(1), func() -> void: ran.append(1))])
	# Submitting never resolves on the spot (10.6.2): the ability waits in
	# standby for the next check timing.
	assert_int(ran.size()).is_equal(0)
	assert_bool(ct.has_pending()).is_true()

	await ct.resolve()
	assert_int(ran.size()).is_equal(1)
	assert_bool(ct.has_pending()).is_false()


func test_turn_player_resolves_first() -> void:
	var state := States.make_state({"current_player_id": 1})
	var ct := _handler(state).check_timing
	var order: Array = []
	ct.submit([
		_entry(0, Cards.battle(1, 5000, "P0-CARD"), func() -> void: order.append("p0")),
		_entry(1, Cards.battle(1, 5000, "P1-CARD"), func() -> void: order.append("p1")),
	])
	await ct.resolve()
	# Player 1 is the turn player -> their ability resolves first.
	assert_array(order).contains_exactly(["p1", "p0"])


func test_multiple_abilities_prompt_order_choice() -> void:
	var state := States.make_state()
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]}  # pick the second listed ability first
	var ct := _handler(state, input).check_timing
	var order: Array = []
	ct.submit([
		_entry(0, Cards.battle(1, 5000, "A"), func() -> void: order.append("a")),
		_entry(0, Cards.battle(1, 5000, "B"), func() -> void: order.append("b")),
	])
	await ct.resolve()
	assert_array(order).contains_exactly(["b", "a"])
	# The order prompt fired exactly once (second round has a single entry left).
	assert_int(input.count_calls("choose_option")).is_equal(1)


func test_single_ability_no_prompt() -> void:
	var state := States.make_state()
	var input := ScriptedPlayerInput.new()
	var ct := _handler(state, input).check_timing
	var ran: Array = []
	ct.submit([_entry(0, Cards.battle(1), func() -> void: ran.append(1))])
	await ct.resolve()
	assert_int(ran.size()).is_equal(1)
	assert_int(input.count_calls("choose_option")).is_equal(0)


func test_entries_submitted_mid_resolution_join_the_pool() -> void:
	var state := States.make_state()
	var ct := _handler(state).check_timing
	var order: Array = []
	var spawner := func() -> void:
		order.append("first")
		# Abilities triggered while another resolves queue behind it.
		ct.submit([_entry(0, Cards.battle(1, 5000, "SPAWNED"), func() -> void: order.append("spawned"))])
		order.append("first-done")
	ct.submit([_entry(0, Cards.battle(1, 5000, "FIRST"), spawner)])
	await ct.resolve()
	assert_array(order).contains_exactly(["first", "first-done", "spawned"])


func test_still_applies_false_drops_entry() -> void:
	var state := States.make_state()
	var ct := _handler(state).check_timing
	var ran: Array = []
	ct.submit([
		StandbyEntry.new(0, Cards.battle(1, 5000, "GONE"), func() -> void: ran.append("gone"),
				func() -> bool: return false),
		StandbyEntry.new(0, Cards.battle(1, 5000, "KEPT"), func() -> void: ran.append("kept"),
				func() -> bool: return true),
	])
	await ct.resolve()
	assert_array(ran).contains_exactly(["kept"])


func test_ability_resolves_after_its_card_changes_areas() -> void:
	# 10.6.7: an ability in standby is still played even if its card has
	# changed areas since it triggered — no "still in play" filter.
	var state := States.make_state()
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0]}
	var ct := _handler(state, input).check_timing
	var on_field := Cards.battle(1, 5000, "ON-FIELD")
	state.players[0].push_zone_card(2, on_field)
	var gone := Cards.battle(1, 5000, "GONE")
	state.players[0].discard_pile.append(gone)
	var ran: Array = []
	ct.submit([
		_entry(0, on_field, func() -> void: ran.append("on_field")),
		_entry(0, gone, func() -> void: ran.append("gone")),
	])
	await ct.resolve()
	assert_array(ran).contains_exactly_in_any_order(["on_field", "gone"])


# --- One pool per check timing (real trigger sources) ---

const RECORDER := "test://check_timing_recorder"


## One shared instance (as the registry shares effects per script path):
## records which hook ran on which card, and whether zone idx 0 — the turn
## player's monster zone — still held a battle card when an <Enter> resolved.
class Recorder:
	extends CardEffect
	var seen: Array = []

	func on_enter(ctx: EffectContext) -> void:
		seen.append("enter:%s:crushed=%s" % [ctx.card_data["id"], not ctx.owner.zone_has_cards(0)])

	func on_leave_play(ctx: EffectContext, _zone_index: int) -> void:
		seen.append("leave:%s" % ctx.card_data["id"])

	func on_battle_card_played(ctx: EffectContext, _zone_index: int, _played_from_deck: bool = false) -> void:
		seen.append("played:%s" % ctx.card_data["id"])

	func on_monster_advance(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
		seen.append("advance:%s" % ctx.card_data["id"])

	func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		seen.append("phase:%s" % ctx.card_data["id"])

	func on_phase_end(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		seen.append("phase-end:%s" % ctx.card_data["id"])

	func on_invasion_observed(ctx: EffectContext, _invading_player_id: int, _from_zone: int, _to_zone: int) -> void:
		seen.append("invasion:%s" % ctx.card_data["id"])


func _recorded(id: String) -> Dictionary:
	var card := Cards.battle(1, 5000, id)
	card["effect_script"] = RECORDER
	return card


func _recorder_session(state: GameState, input: ScriptedPlayerInput, triggers: Array) -> Dictionary:
	var s := States.make_session(state, input)
	var effect := Recorder.new()
	(s["effect_handler"] as EffectHandler).registry.register_for_test(RECORDER, effect, triggers)
	s["recorder"] = effect
	return s


func test_one_plays_triggers_share_one_pool_turn_player_first() -> void:
	# Turn player 0 plays NEW over OLD (overload → OLD's leave-play), NEW has
	# <Enter>, and both players' watchers see the play. A battle card sitting
	# in player 0's monster zone is crushed by the check timing's rule
	# actions before any ability resolves (10.4.3.1).
	var state := States.make_state({"allow_illegal": true, 
		"current_player_id": 0,
		"p0": {"hand": [_recorded("NEW")], "zone_cards": {
			0: Cards.battle(1, 5000, "CRUSHED"), 3: _recorded("OLD"), 5: _recorded("OWN-WATCH")}},
		"p1": {"monster_zone": 8, "zone_cards": {4: _recorded("OPP-WATCH")}},
	})
	var input := ScriptedPlayerInput.new()
	# Player 0's pool, in submission order: OLD leave-play, NEW <Enter>,
	# OWN-WATCH played. Pick <Enter> (1), then the watcher (1 of the 2 left).
	input.answers = {"choose_option": [1, 1]}
	var s := _recorder_session(state, input, ["on_enter", "on_leave_play", "on_battle_card_played"])
	var recorder: Recorder = s["recorder"]
	var handler: EffectHandler = s["effect_handler"]

	await s["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE, {"hand_index": 0, "zone_index": 3}, state)

	# The play itself resolves nothing: every ability waits in standby.
	assert_array(recorder.seen).is_empty()

	await handler.check_timing.resolve() # 10.4.4.1

	assert_array(recorder.seen).contains_exactly([
		"enter:NEW:crushed=true",
		"played:OWN-WATCH",
		"leave:OLD",
		"played:OPP-WATCH",  # non-turn player's ability only once player 0 has none
	])
	# Player 0 chose twice among their own abilities; player 1 had one, no prompt.
	var choosers: Array = input.calls_of("choose_option").map(
		func(c: Dictionary) -> int: return c["player_id"])
	assert_array(choosers).contains_exactly([0, 0])
	assert_bool(handler.check_timing.has_pending()).is_false()


func test_crushed_cards_advance_ability_still_resolves() -> void:
	# 10.6.7: the monster advances onto ADV, which triggers on the advance;
	# the same movement crushes ADV, and its ability still resolves.
	var state := States.make_state({"p0": {"monster_zone": 2, "zone_cards": {2: _recorded("ADV")}}})
	var s := _recorder_session(state, ScriptedPlayerInput.new(), ["on_monster_advance"])
	var recorder: Recorder = s["recorder"]
	var handler: EffectHandler = s["effect_handler"]

	handler.advance_monster_to_zone(0, 3)
	await handler.check_timing.resolve()

	assert_bool(state.players[0].zone_has_cards(2)).is_false()
	assert_str(str(state.players[0].discard_pile.back().get("id"))).is_equal("ADV")
	assert_array(recorder.seen).contains_exactly(["advance:ADV"])


# --- All Together: clockwise from the turn player ---
# hunterdurbin/godzilla-sim-issue-tracker#211 row 15, AT-6.3.1: where the
# rules say "the turn player, then the non-turn player" (10.4.3.2-10.4.3.3,
# 11.1.2.1.1), the order is clockwise from the turn player.

func test_standby_resolves_clockwise_from_the_turn_player_at_four_seats() -> void:
	var state := States.make_table(4, {"current_player_id": 1})
	var ct := _handler(state).check_timing
	var order: Array[int] = []
	ct.submit([
		_entry(2, Cards.battle(1, 5000, "P2-CARD"), func() -> void: order.append(2)),
		_entry(0, Cards.battle(1, 5000, "P0-CARD"), func() -> void: order.append(0)),
		_entry(3, Cards.battle(1, 5000, "P3-CARD"), func() -> void: order.append(3)),
		_entry(1, Cards.battle(1, 5000, "P1-CARD"), func() -> void: order.append(1)),
	])
	await ct.resolve()
	assert_array(order).contains_exactly([1, 2, 3, 0])


func test_standby_skips_seats_without_abilities_at_four_seats() -> void:
	# Seats 2, 0 and 3 have abilities in standby on seat 1's turn.
	var state := States.make_table(4, {"current_player_id": 1})
	var ct := _handler(state).check_timing
	var order: Array[int] = []
	ct.submit([
		_entry(2, Cards.battle(1, 5000, "P2-CARD"), func() -> void: order.append(2)),
		_entry(0, Cards.battle(1, 5000, "P0-CARD"), func() -> void: order.append(0)),
		_entry(3, Cards.battle(1, 5000, "P3-CARD"), func() -> void: order.append(3)),
	])
	await ct.resolve()
	assert_array(order).contains_exactly([2, 3, 0])


func test_an_ability_triggered_mid_pass_for_an_earlier_seat_goes_next() -> void:
	# 10.4.3.2 returns to 10.4.3.1 after every ability: the order restarts
	# from the turn player, so seat 0's new ability (on seat 0's turn) beats
	# seat 2's waiting one.
	var state := States.make_table(3, {"current_player_id": 0})
	var ct := _handler(state).check_timing
	var order: Array[String] = []
	var spawn := func() -> void:
		order.append("p1")
		ct.submit([_entry(0, Cards.battle(1, 5000, "P0-NEW"), func() -> void: order.append("p0-new"))])
	ct.submit([
		_entry(2, Cards.battle(1, 5000, "P2-CARD"), func() -> void: order.append("p2")),
		_entry(1, Cards.battle(1, 5000, "P1-CARD"), spawn),
	])
	await ct.resolve()
	assert_array(order).contains_exactly(["p1", "p0-new", "p2"])


func test_within_one_seat_that_player_chooses_the_order_at_three_seats() -> void:
	var state := States.make_table(3, {"current_player_id": 2})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]} # seat 0 picks its second ability first
	var ct := _handler(state, input).check_timing
	var order: Array[String] = []
	ct.submit([
		_entry(0, Cards.battle(1, 5000, "A"), func() -> void: order.append("0a")),
		_entry(0, Cards.battle(1, 5000, "B"), func() -> void: order.append("0b")),
		_entry(1, Cards.battle(1, 5000, "C"), func() -> void: order.append("1c")),
	])
	await ct.resolve()
	assert_array(order).contains_exactly(["0b", "0a", "1c"])
	assert_int(input.count_calls("choose_option")).is_equal(1)


func test_crush_goes_clockwise_from_the_turn_player_at_four_seats() -> void:
	var opts := {"allow_illegal": true, "current_player_id": 2}
	for pid in range(4):
		opts["p%d" % pid] = {"monster_zone": 2, "zone_cards": {1: Cards.battle(1, 5000, "P%d" % pid)}}
	var state := States.make_table(4, opts)
	var handler := _handler(state)
	handler.events = GameEvents.new()
	var crush_order: Array[int] = []
	handler.events.battle_card_crushed.connect(func(pid: int, _z: int, _c: Dictionary) -> void:
		crush_order.append(pid))

	handler.check_timing.crush_now()

	assert_array(crush_order).contains_exactly([2, 3, 0, 1])


func test_rule_actions_reach_every_seat_at_four_seats() -> void:
	var opts := {"allow_illegal": true, "current_player_id": 0}
	for pid in range(4):
		opts["p%d" % pid] = {"monster_zone": 2, "zone_cards": {
			1: Cards.battle(1, 5000, "CRUSH-%d" % pid), 4: Cards.strategy(1, "ILLEGAL-%d" % pid)}}
	var state := States.make_table(4, opts)

	await _handler(state).check_timing.resolve()

	for pid in range(4):
		assert_bool(state.players[pid].zone_has_cards(1)).is_false()
		assert_bool(state.players[pid].zone_has_cards(4)).is_false()
		assert_int(state.players[pid].discard_pile.size()).is_equal(2)


func _four_seats_with_recorded_watchers(turn_pid: int) -> GameState:
	var opts := {"current_player_id": turn_pid}
	for pid in range(4):
		opts["p%d" % pid] = {"zone_cards": {3: _recorded("W%d" % pid)}}
	return States.make_table(4, opts)


func test_phase_triggers_reach_every_seat_clockwise_at_four_seats() -> void:
	var state := _four_seats_with_recorded_watchers(3)
	var s := _recorder_session(state, ScriptedPlayerInput.new(), ["on_phase_start", "on_phase_end"])
	var recorder: Recorder = s["recorder"]
	var handler: EffectHandler = s["effect_handler"]

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()
	handler.dispatcher.trigger_phase_end(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()

	assert_array(recorder.seen).contains_exactly([
		"phase:W3", "phase:W0", "phase:W1", "phase:W2",
		"phase-end:W3", "phase-end:W0", "phase-end:W1", "phase-end:W2"])


func test_invasion_watchers_on_every_seat_see_an_invasion_at_four_seats() -> void:
	var state := _four_seats_with_recorded_watchers(1)
	var s := _recorder_session(state, ScriptedPlayerInput.new(), ["on_invasion_observed"])
	var recorder: Recorder = s["recorder"]
	var handler: EffectHandler = s["effect_handler"]

	handler.dispatcher.trigger_invasion_observed(1, 5, 6)
	await handler.check_timing.resolve()

	assert_array(recorder.seen).contains_exactly(["invasion:W1", "invasion:W2", "invasion:W3", "invasion:W0"])


# --- Running an ability ---

func test_run_effect_marks_active_and_queues_submissions() -> void:
	var state := States.make_state()
	var ct := _handler(state).check_timing
	var ran: Array = []
	var seen_active: Array = []
	await ct.run_effect(0, Cards.battle(1, 5000, "ACTIVE"), func() -> void:
		seen_active.append(ct.active_card.get("id", ""))
		ct.submit([_entry(0, Cards.battle(1), func() -> void: ran.append(1))])
		# Queued, not run, while the ability resolves.
		seen_active.append(ran.size()))
	assert_array(seen_active).contains_exactly(["ACTIVE", 0])
	assert_bool(ct.has_active_effect()).is_false()
	assert_bool(ct.has_pending()).is_true()

	await ct.resolve()
	assert_int(ran.size()).is_equal(1)
	assert_bool(ct.has_pending()).is_false()


func test_run_effect_restores_the_outer_ability() -> void:
	var state := States.make_state()
	var ct := _handler(state).check_timing
	var seen: Array = []
	await ct.run_effect(1, Cards.battle(1, 5000, "OUTER"), func() -> void:
		await ct.run_effect(0, Cards.battle(1, 5000, "INNER"), func() -> void:
			seen.append("%d:%s" % [ct.active_player_id, ct.active_card.get("id", "")]))
		seen.append("%d:%s" % [ct.active_player_id, ct.active_card.get("id", "")]))
	assert_array(seen).contains_exactly(["0:INNER", "1:OUTER"])
	assert_int(ct.active_player_id).is_equal(-1)


func test_standby_callback_runs_as_the_active_ability() -> void:
	var state := States.make_state()
	var ct := _handler(state).check_timing
	var seen: Array = []
	ct.submit([_entry(0, Cards.battle(1, 5000, "ABILITY"), func() -> void:
		seen.append(ct.active_card.get("id", "")))])
	await ct.resolve()
	# During the callback the entry's card was active; afterwards cleared.
	assert_array(seen).contains_exactly(["ABILITY"])
	assert_bool(ct.has_active_effect()).is_false()


# --- Card location refs ---

func test_card_location_label() -> void:
	var state := States.make_state({"p0": {"monster_zone": 1}})
	var zone_card := Cards.battle(1, 5000, "Z")
	zone_card["name"] = "Zone Dweller"
	state.players[0].push_zone_card(4, zone_card)
	assert_str(CheckTiming.card_location_label(state, 0, zone_card)).is_equal("Zone Dweller (Zone 5)")
	var monster: Dictionary = state.players[0].current_monster
	assert_str(CheckTiming.card_location_label(state, 0, monster)).contains("(Monster)")


func test_card_location_ref_kinds() -> void:
	var strat := Cards.strategy(1, "S")
	var state := States.make_state({"p0": {"monster_zone": 1, "strategy_zones": [strat]}})
	var zone_card := Cards.battle(1, 5000, "Z")
	state.players[0].push_zone_card(4, zone_card)
	var discarded := Cards.battle(1, 5000, "D")
	state.players[0].discard_pile.append(discarded)

	var zref := CheckTiming.card_location_ref(state, 0, zone_card)
	assert_str(zref["kind"]).is_equal("zone")
	assert_int(zref["index"]).is_equal(4)
	assert_str(zref["instance_id"]).is_equal("Z")
	assert_int(zref["player_id"]).is_equal(0)
	assert_str(zref["label"]).is_equal(zone_card["name"] + " (Zone 5)")

	var mref := CheckTiming.card_location_ref(state, 0, state.players[0].current_monster)
	assert_str(mref["kind"]).is_equal("monster")
	assert_str(mref["label"]).contains("(Monster)")

	var sref := CheckTiming.card_location_ref(state, 0, strat)
	assert_str(sref["kind"]).is_equal("strategy")
	assert_int(sref["index"]).is_equal(0)

	var dref := CheckTiming.card_location_ref(state, 0, discarded)
	assert_str(dref["kind"]).is_equal("discard")

	# The marker scan must not leave residue on the card dicts.
	assert_bool(zone_card.has("__ref_marker")).is_false()


func test_card_location_ref_finds_covered_zone_card() -> void:
	# A standby ability whose card was evolved over still resolves (10.6.7);
	# the stack UI must still locate the card underneath.
	var state := States.make_state()
	var under := Cards.battle(6, 5000, "UNDER")
	under["name"] = "Flying"
	var top := Cards.battle(8, 5000, "TOP")
	state.players[0].push_zone_card(2, under)
	state.players[0].push_zone_card(2, top)

	var ref := CheckTiming.card_location_ref(state, 0, under)
	assert_str(ref["kind"]).is_equal("zone")
	assert_int(ref["index"]).is_equal(2)
	assert_bool(ref.get("covered", false)).is_true()
	assert_str(ref["label"]).is_equal("Flying (Zone 3, covered)")
	assert_bool(CheckTiming.card_location_ref(state, 0, top).get("covered", false)).is_false()
	assert_bool(under.has("__ref_marker")).is_false()


func test_card_location_ref_disambiguates_duplicate_ids() -> void:
	var state := States.make_state()
	var a := Cards.battle(1, 5000, "DUP")
	var b := Cards.battle(1, 5000, "DUP")
	state.players[0].push_zone_card(1, a)
	state.players[0].push_zone_card(6, b)
	assert_int(CheckTiming.card_location_ref(state, 0, a)["index"]).is_equal(1)
	assert_int(CheckTiming.card_location_ref(state, 0, b)["index"]).is_equal(6)


# --- Order prompt side channels + stack notifications ---

class RefSnapshotInput extends ScriptedPlayerInput:
	## Snapshots the handler's choice_source_refs side-channel at prompt time,
	## the way the live choice UI reads it.
	var handler: EffectHandler
	var snapshot: Array = []

	func choose_option(player_id: int, options: Array[String], prompt: String) -> int:
		if handler:
			snapshot = handler.choice_source_refs.duplicate(true)
		return super(player_id, options, prompt)


func test_choice_source_refs_populated_and_cleared() -> void:
	var state := States.make_state()
	var input := RefSnapshotInput.new()
	input.answers = {"choose_option": [0]}
	var handler := _handler(state, input)
	input.handler = handler
	var a := Cards.battle(1, 5000, "A")
	var b := Cards.battle(1, 5000, "B")
	# Zone 1 holds the monster (a check timing would crush a card there).
	state.players[0].push_zone_card(1, a)
	state.players[0].push_zone_card(3, b)
	handler.check_timing.submit([
		_entry(0, a, func() -> void: pass),
		_entry(0, b, func() -> void: pass),
	])
	await handler.check_timing.resolve()
	# During the order prompt the refs paralleled the options...
	assert_int(input.snapshot.size()).is_equal(2)
	assert_str(input.snapshot[0]["kind"]).is_equal("zone")
	assert_int(input.snapshot[0]["index"]).is_equal(1)
	assert_int(input.snapshot[1]["index"]).is_equal(3)
	# ...and were cleared once the choice resolved.
	assert_int(handler.choice_source_refs.size()).is_equal(0)


func test_effect_stack_changed_emission_sequence() -> void:
	var state := States.make_state()
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0]}
	var handler := _handler(state, input)
	handler.events = GameEvents.new()
	var snapshots: Array = []
	handler.events.effect_stack_changed.connect(func(stack: Array) -> void:
		snapshots.append(stack.duplicate(true)))
	var a := Cards.battle(1, 5000, "A")
	var b := Cards.battle(1, 5000, "B")
	state.players[0].push_zone_card(1, a)
	state.players[0].push_zone_card(3, b)
	handler.check_timing.submit([
		_entry(0, a, func() -> void: pass),
		_entry(0, b, func() -> void: pass),
	])
	await handler.check_timing.resolve()
	assert_bool(snapshots.size() >= 3).is_true()
	# Some publish showed the whole batch pending (during the order prompt),
	# some publish marked exactly one entry as resolving, and the final
	# publish is the drained (empty) stack.
	var had_two_pending := false
	var had_one_resolving := false
	for snap in snapshots:
		var pending := 0
		var resolving := 0
		for row in snap:
			if row["status"] == "pending":
				pending += 1
			elif row["status"] == "resolving":
				resolving += 1
		if pending == 2 and resolving == 0:
			had_two_pending = true
		if resolving == 1:
			had_one_resolving = true
	assert_bool(had_two_pending).is_true()
	assert_bool(had_one_resolving).is_true()
	assert_int((snapshots.back() as Array).size()).is_equal(0)


func test_submit_marks_the_stack_and_resolve_publishes_it() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#35 row 3: submit only marks the stack changed; the stack is published
	# once when resolve() starts (and between abilities of a pass).
	var state := States.make_state()
	var handler := _handler(state)
	handler.events = GameEvents.new()
	var snapshots: Array = []
	handler.events.effect_stack_changed.connect(func(stack: Array) -> void:
		snapshots.append(stack.duplicate(true)))
	var ct := handler.check_timing
	await ct.run_effect(0, Cards.battle(1, 5000, "ACTIVE"), func() -> void:
		ct.submit([_entry(0, Cards.battle(1, 5000, "Q1"), func() -> void: pass)])
		ct.submit([_entry(0, Cards.battle(1, 5000, "Q2"), func() -> void: pass)]))
	assert_int(snapshots.size()).is_equal(0)

	await ct.resolve()

	assert_bool(snapshots.size() > 0).is_true()
	var first: Array = snapshots[0]
	assert_int(first.size()).is_equal(2)
	assert_str(first[0]["status"]).is_equal("pending")
	assert_str(first[1]["status"]).is_equal("pending")


func test_submit_stamps_increasing_sequence_numbers() -> void:
	var state := States.make_state()
	var ct := _handler(state).check_timing
	var first := _entry(0, Cards.battle(1), func() -> void: pass)
	var second := _entry(1, Cards.battle(1), func() -> void: pass)
	var third := _entry(0, Cards.battle(1), func() -> void: pass)
	assert_int(first.seq).is_equal(-1)

	ct.submit([first, second])
	ct.submit([third])

	assert_bool(first.seq < second.seq).is_true()
	assert_bool(second.seq < third.seq).is_true()


func test_order_prompt_lists_abilities_in_submission_order() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#35 row 4: the 10.4.3 order-choice options follow submission order,
	# not board position.
	var state := States.make_state()
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0, 0]}
	var handler := _handler(state, input)
	var late_zone := Cards.battle(1, 5000, "LATE-ZONE")
	var early_zone := Cards.battle(1, 5000, "EARLY-ZONE")
	var third := Cards.battle(1, 5000, "THIRD")
	state.players[0].push_zone_card(6, late_zone)
	state.players[0].push_zone_card(1, early_zone)
	state.players[0].push_zone_card(3, third)
	var ran: Array = []
	handler.check_timing.submit([_entry(0, late_zone, func() -> void: ran.append("LATE-ZONE"))])
	handler.check_timing.submit([_entry(0, early_zone, func() -> void: ran.append("EARLY-ZONE"))])
	handler.check_timing.submit([_entry(0, third, func() -> void: ran.append("THIRD"))])

	await handler.check_timing.resolve()

	var prompts := input.calls_of("choose_option")
	assert_int(prompts.size()).is_equal(2)
	var options: Array = prompts[0]["options"] if prompts.size() > 0 else []
	assert_array(options).is_equal([
		CheckTiming.card_location_label(state, 0, late_zone),
		CheckTiming.card_location_label(state, 0, early_zone),
		CheckTiming.card_location_label(state, 0, third),
	])
	assert_array(ran).is_equal(["LATE-ZONE", "EARLY-ZONE", "THIRD"])


func test_no_stack_emission_without_events_bus() -> void:
	var state := States.make_state()
	var ct := _handler(state).check_timing
	# events stays null (bare test wiring) — resolving must not crash.
	var ran: Array = []
	ct.submit([_entry(0, Cards.battle(1), func() -> void: ran.append(1))])
	await ct.resolve()
	assert_int(ran.size()).is_equal(1)
