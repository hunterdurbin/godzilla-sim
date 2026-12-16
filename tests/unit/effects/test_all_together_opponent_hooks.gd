extends GdUnitTestSuite

## The `*opponent*` hooks, opponent watchers, <Opponent's Turn> and
## <Dominate> at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#223;
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 13, 14): a continuous
## lock or modifier reaches every opponent, each asked with that opponent as
## its ctx.opponent; a watcher fires on any opponent's event with that
## opponent as its ctx.opponent; <Opponent's Turn> is any turn that is not
## yours; <Dominate> compares against the opponent pool (your turn: the most
## advanced opponent, an opponent's turn: the turn player, your counter
## phase: the counter opponent). Each on your own turn, an opponent's turn
## and a counter phase, at 4 seats; Head-to-head unchanged.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const CP_SOURCE := "test://at_hooks_cp_source"
const WATCHER := "test://at_hooks_watcher"
const INVASION_LOCK := "test://at_hooks_invasion_lock"
const DOMINATE := "test://at_hooks_dominate"
## A ledger row with EACH scope (AllTogetherOpponentScope): its abilities
## keep the context's opponent (no SINGLE resolution).
const EACH_ID := "EBP01-071"
## A ledger row with SINGLE scope: an opponent watcher's event already names
## its opponent, so it is not resolved again (no prompt, no pool overwrite).
const SINGLE_ID := "EBP01-005"


## <Your Turn> each battle card in your opponent's zones gets -2000 counter
## power: reads ctx.opponent's zones, so a wrong ctx.opponent shows.
class CpSource:
	extends CardEffect

	func get_opponent_zone_cp_modifiers(ctx: EffectContext) -> Dictionary:
		var mods := {}
		if not ctx.is_own_turn():
			return mods
		for zi in ctx.opponent.get_battle_card_zone_indices():
			mods[zi] = -2000
		return mods


## Records ctx.opponent for each opponent watcher that resolves.
class Watcher:
	extends CardEffect
	var seen: Array = []

	func on_opponent_rage_changed(ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
		seen.append(["rage", ctx.opponent.player_id])

	func on_opponent_draw(ctx: EffectContext, _count: int, _source_card: Dictionary) -> void:
		seen.append(["draw", ctx.opponent.player_id])

	func on_opponent_zone_card_destroyed(ctx: EffectContext, _card: Dictionary, _zone_idx: int) -> void:
		seen.append(["destroyed", ctx.opponent.player_id])

	func on_battle_card_played(ctx: EffectContext, _zone_index: int, _from_deck: bool = false) -> void:
		seen.append(["played", ctx.opponent.player_id])


## Your opponent cannot invade — only seat 2 (reads ctx.opponent).
class InvasionLock:
	extends CardEffect

	func prevents_opponent_invasion(ctx: EffectContext) -> bool:
		return ctx.opponent.player_id == 2


class DominateTrigger:
	extends CardEffect

	func on_phase_start(_ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		pass


func _handler(state: GameState, input: PlayerInput = null) -> EffectHandler:
	return States.make_session(state, input)["effect_handler"]


func _at(state: GameState, turn: int, phase: CardEnums.GamePhase = CardEnums.GamePhase.MAIN,
		counter_opponent: int = -1) -> void:
	state.current_player_id = turn
	state.current_phase = phase
	state.counter_opponent_id = counter_opponent


func _scripted(card: Dictionary, script_path: String) -> Dictionary:
	card["effect_script"] = script_path
	return card


func _deck(count: int, prefix: String) -> Array:
	var deck: Array = []
	for i in range(count):
		deck.append(Cards.battle(1, 1000, "%s%d" % [prefix, i]))
	return deck


# --- A lock: EBP02-070 "<Opponent's Turn> Your opponent cannot play strategy cards" ---


func _lock_state() -> GameState:
	return States.make_table(4, {"p3": {"strategy_zones": [Real.instance("EBP02-070")]}})


func test_lock_reaches_every_opponent_on_their_own_turn() -> void:
	var state := _lock_state()
	var q := _handler(state).queries
	for pid in [0, 1, 2]:
		_at(state, pid)
		assert_bool(q.are_opponent_strategy_plays_blocked(pid)).is_true()
		var blocker := q.opponent_strategy_plays_blocker(pid)
		assert_int(q.active_card_owner(blocker)).is_equal(3)


func test_lock_applies_on_another_opponents_turn_and_not_on_its_owners() -> void:
	var state := _lock_state()
	var q := _handler(state).queries
	# Seat 0's turn is an opponent's turn for seat 3: seat 1 is locked too.
	_at(state, 0)
	assert_bool(q.are_opponent_strategy_plays_blocked(1)).is_true()
	# Seat 3's own turn: the lock is off for everyone.
	_at(state, 3)
	for pid in [0, 1, 2]:
		assert_bool(q.are_opponent_strategy_plays_blocked(pid)).is_false()


func test_lock_applies_in_the_counter_phase_of_its_counter_opponent() -> void:
	var state := _lock_state()
	var rules := States.make_rules(state)
	_at(state, 1, CardEnums.GamePhase.COUNTER, 3)
	assert_bool(rules.queries.are_opponent_strategy_plays_blocked(1)).is_true()
	assert_dict(rules.strategy_lock_blocker(state.players[1])).is_not_empty()


func test_strategy_rank_lock_reads_the_locked_player_as_its_opponent() -> void:
	# EBP05-045 (seat 2, zone 3): <Opponent's Turn> if your opponent has no
	# strategy cards in play, they cannot play rank 3 strategy cards. Seat 1
	# has one in play, seat 0 none.
	var state := States.make_table(4, {"p2": {"zone_cards": {2: Real.instance("EBP05-045")}},
		"p1": {"strategy_zones": [Cards.strategy(1, "S1")]}})
	var q := _handler(state).queries
	_at(state, 0)
	var locks := q.opponent_strategy_rank_locks(0)
	assert_int(locks.size()).is_equal(1)
	if locks.size() == 1:
		assert_int(int(locks[0]["owner"])).is_equal(2)
		assert_int(int(locks[0]["rank"])).is_equal(3)
	_at(state, 1)
	assert_array(q.opponent_strategy_rank_locks(1)).is_empty()


# --- A counter power modifier (get_opponent_zone_cp_modifiers) ---


func _cp_state() -> GameState:
	var state := States.make_table(4, {
		"p0": {"current_monster": _scripted(Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], EACH_ID),
				CP_SOURCE)},
		"p1": {"zone_cards": {2: Cards.battle(1, 5000, "B1")}},
		"p2": {"zone_cards": {4: Cards.battle(1, 5000, "B2")}},
		"p3": {"zone_cards": {6: Cards.battle(1, 5000, "B3")}},
	})
	return state


func _cp_handler(state: GameState) -> EffectHandler:
	var handler := _handler(state)
	handler.registry.register_for_test(CP_SOURCE, CpSource.new(), ["get_opponent_zone_cp_modifiers"])
	return handler


func test_cp_modifier_reaches_every_opponent_on_your_turn() -> void:
	var state := _cp_state()
	var q := _cp_handler(state).queries
	_at(state, 0)
	assert_int(q.get_zone_cp_modifiers(1)[2]).is_equal(-2000)
	assert_int(q.get_zone_cp_modifiers(2)[4]).is_equal(-2000)
	assert_int(q.get_zone_cp_modifiers(3)[6]).is_equal(-2000)


func test_cp_modifier_is_off_on_an_opponents_turn() -> void:
	var state := _cp_state()
	var q := _cp_handler(state).queries
	_at(state, 2)
	for pair: Array in [[1, 2], [2, 4], [3, 6]]:
		assert_int(q.get_zone_cp_modifiers(pair[0])[pair[1]]).is_equal(0)


func test_cp_modifier_applies_to_the_counter_opponent_in_your_counter_phase() -> void:
	var state := _cp_state()
	var q := _cp_handler(state).queries
	_at(state, 0, CardEnums.GamePhase.COUNTER, 2)
	assert_int(q.get_zone_cp_modifiers(2)[4]).is_equal(-2000)


func test_field_rank_modifier_reaches_every_opponent_on_your_turn_only() -> void:
	# EBP03-025: <Your Turn> reduce the rank of all battle cards in your
	# opponent's zones by 1.
	var state := States.make_table(4, {
		"p0": {"current_monster": Real.instance("EBP03-025")},
		"p2": {"zone_cards": {4: Cards.battle(3, 5000, "B2")}},
		"p3": {"zone_cards": {4: Cards.battle(3, 5000, "B3")}},
	})
	var q := _handler(state).queries
	var b2 := state.players[2].get_zone_top_card(4)
	var b3 := state.players[3].get_zone_top_card(4)
	_at(state, 0)
	assert_int(q.get_effective_field_rank(b2, 2)).is_equal(2)
	assert_int(q.get_effective_field_rank(b3, 3)).is_equal(2)
	assert_int(ModifierBreakdown.sum(q.get_field_rank_breakdown(2)[4])).is_equal(-1)
	_at(state, 2)
	assert_int(q.get_effective_field_rank(b2, 2)).is_equal(3)
	_at(state, 0, CardEnums.GamePhase.COUNTER, 3)
	assert_int(q.get_effective_field_rank(b3, 3)).is_equal(2)


func test_field_rank_modifiers_of_two_opponents_add_up() -> void:
	var state := States.make_table(4, {
		"current_player_id": 2,
		"p0": {"current_monster": Real.instance("EBP03-025")},
		"p1": {"current_monster": Real.instance("EBP03-025", 1), "zone_cards": {4: Cards.battle(3, 5000, "B1")}},
	})
	var q := _handler(state).queries
	# Seat 2's turn: an opponent's turn for both sources.
	assert_int(q.get_effective_field_rank(state.players[1].get_zone_top_card(4), 1)).is_equal(3)
	state.current_player_id = 0
	# Seat 0's turn: seat 0's applies to seat 1, seat 1's is off.
	assert_int(q.get_effective_field_rank(state.players[1].get_zone_top_card(4), 1)).is_equal(2)


# --- An invasion lock (prevents_opponent_invasion) asked about each invader ---


func test_invasion_lock_is_asked_with_the_invader_as_its_opponent() -> void:
	var state := States.make_table(4, {
		"p0": {"zone_cards": {4: _scripted(Cards.battle(1, 5000, EACH_ID), INVASION_LOCK)}},
	})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	handler.registry.register_for_test(INVASION_LOCK, InvasionLock.new(), ["prevents_opponent_invasion"])
	var rules: RulesEngine = session["rules"]
	assert_dict(rules.invasion_blocker(state.players[2])).is_not_empty()
	assert_dict(rules.invasion_blocker(state.players[1])).is_empty()
	assert_dict(rules.invasion_blocker(state.players[3])).is_empty()


# --- Watchers: any opponent's event, with that opponent as ctx.opponent ---


func _watcher_session(state: GameState, id: String = EACH_ID, input: PlayerInput = null) -> Array:
	state.players[0].push_zone_card(4, _scripted(Cards.battle(1, 5000, id), WATCHER))
	var handler := _handler(state, input)
	var watcher := Watcher.new()
	handler.registry.register_for_test(WATCHER, watcher,
			["on_opponent_rage_changed", "on_opponent_draw", "on_opponent_zone_card_destroyed",
			"on_battle_card_played"])
	return [handler, watcher]


func test_rage_watcher_fires_for_each_opponent_on_every_turn() -> void:
	for turn: int in [0, 2]:
		var state := States.make_table(4, {"current_player_id": turn})
		var pair := _watcher_session(state)
		var handler: EffectHandler = pair[0]
		var watcher: Watcher = pair[1]
		handler.dispatcher.trigger_rage_changed(2, 0, 1)
		handler.dispatcher.trigger_rage_changed(3, 0, 1)
		await handler.check_timing.resolve()
		assert_array(watcher.seen).contains_exactly_in_any_order([["rage", 2], ["rage", 3]])


func test_rage_watcher_fires_in_a_counter_phase() -> void:
	var state := States.make_table(4)
	_at(state, 1, CardEnums.GamePhase.COUNTER, 0)
	var pair := _watcher_session(state)
	var handler: EffectHandler = pair[0]
	var watcher: Watcher = pair[1]
	handler.dispatcher.trigger_rage_changed(1, 0, 1)
	await handler.check_timing.resolve()
	assert_array(watcher.seen).contains_exactly([["rage", 1]])


func test_own_rage_change_reaches_no_opponent_watcher_of_its_own() -> void:
	var state := States.make_table(4)
	var pair := _watcher_session(state)
	var handler: EffectHandler = pair[0]
	var watcher: Watcher = pair[1]
	handler.dispatcher.trigger_rage_changed(0, 0, 1)
	await handler.check_timing.resolve()
	assert_array(watcher.seen).is_empty()


func test_draw_destroy_and_play_watchers_name_the_opponent_of_the_event() -> void:
	var state := States.make_table(4, {"current_player_id": 1})
	var pair := _watcher_session(state)
	var handler: EffectHandler = pair[0]
	var watcher: Watcher = pair[1]
	handler.dispatcher.trigger_cards_drawn(3, 1, Cards.battle(1, 1000, "SRC"))
	handler.dispatcher.trigger_zone_card_destroyed(2, Cards.battle(1, 1000, "GONE"), 5)
	handler.dispatcher.trigger_battle_card_played(1, Cards.battle(1, 1000, "NEW"), 3)
	await handler.check_timing.resolve()
	assert_array(watcher.seen).contains_exactly_in_any_order(
			[["draw", 3], ["destroyed", 2], ["played", 1]])


func test_a_single_watcher_keeps_the_opponent_its_event_names() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#211 row 7: the controller
	# chooses only when a player-directed effect needs one opponent — an
	# opponent watcher's event already named it. On its own turn (pool of
	# three) no prompt; on an opponent's turn (pool: the turn player, seat 1)
	# the event's opponent is not replaced by the turn player.
	for turn: int in [0, 1]:
		var state := States.make_table(4, {"current_player_id": turn})
		var input := ScriptedPlayerInput.new()
		var pair := _watcher_session(state, SINGLE_ID, input)
		var handler: EffectHandler = pair[0]
		var watcher: Watcher = pair[1]
		handler.dispatcher.trigger_rage_changed(2, 0, 1)
		handler.dispatcher.trigger_cards_drawn(3, 1, Cards.battle(1, 1000, "SRC"))
		await handler.check_timing.resolve()
		assert_int(input.count_calls("choose_opponent")).is_equal(0)
		assert_array(watcher.seen).contains_exactly_in_any_order([["rage", 2], ["draw", 3]])


func test_epr_020_gains_rage_on_its_own_turn_without_asking_for_an_opponent() -> void:
	# EPR-020 (SINGLE): <Your Turn> When your opponent's <Rage> becomes 0,
	# increase this card's <Rage> by 2. Seat 2's Rage drops to 0 on seat 0's
	# turn: that is the opponent, with no choose_opponent prompt.
	var state := States.make_table(3, {"p0": {"current_monster": Real.instance("EPR-020")},
		"p2": {"rage": 1}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)
	await handler.check_timing.run_effect(1, Cards.battle(1, 1000, "REDUCER"),
			func() -> void: handler.reduce_rage(2, 1))
	await handler.check_timing.resolve()
	assert_int(input.count_calls("choose_opponent")).is_equal(0)
	assert_int(state.players[0].rage).is_equal(2)


func test_ebp05_046_gains_rage_when_any_opponent_draws() -> void:
	# EBP05-046 King Ghidorah in zone 8: each time your opponent draws with a
	# battle card effect, +1 Rage per card drawn.
	for case: Array in [[0, CardEnums.GamePhase.MAIN], [2, CardEnums.GamePhase.MAIN],
			[2, CardEnums.GamePhase.COUNTER]]:
		var state := States.make_table(4, {"p0": {"zone_cards": {7: Real.instance("EBP05-046")}},
			"p2": {"main_deck": _deck(4, "D2")}, "p3": {"main_deck": _deck(4, "D3")}})
		_at(state, case[0], case[1])
		var handler := _handler(state)
		await handler.check_timing.run_effect(2, Cards.battle(1, 1000, "DRAWER2"),
				func() -> void: handler.draw_cards(2, 2))
		await handler.check_timing.resolve()
		await handler.check_timing.run_effect(3, Cards.battle(1, 1000, "DRAWER3"),
				func() -> void: handler.draw_cards(3, 1))
		await handler.check_timing.resolve()
		assert_int(state.players[0].rage).is_equal(3)


# --- <Opponent's Turn> ---


func test_opponents_turn_is_any_turn_that_is_not_yours() -> void:
	var state := States.make_table(4)
	var ctx := EffectContext.create(state, 0, Cards.battle(1), null)
	for turn in [1, 2, 3]:
		state.current_player_id = turn
		assert_bool(ctx.is_opponent_turn()).is_true()
		assert_bool(ctx.is_opponent(turn)).is_true()
	state.current_player_id = 0
	assert_bool(ctx.is_opponent_turn()).is_false()
	assert_bool(ctx.is_opponent(0)).is_false()


# --- <Dominate> (provisional: hunterdurbin/godzilla-sim-issue-tracker#211 row 14) ---


func _dominate_state() -> GameState:
	return States.make_table(4, {"p0": {"monster_zone": 4}, "p1": {"monster_zone": 2},
		"p2": {"monster_zone": 5}, "p3": {"monster_zone": 3}})


func test_dominate_on_your_turn_compares_against_the_most_advanced_opponent() -> void:
	var state := _dominate_state()
	var ctx := EffectContext.create(state, 0, Cards.battle(1), null)
	_at(state, 0)
	assert_bool(ctx.is_dominate()).is_false()
	state.players[2].monster_zone = 4
	assert_bool(ctx.is_dominate()).is_true()


func test_dominate_on_an_opponents_turn_compares_against_the_turn_player() -> void:
	var state := _dominate_state()
	var ctx := EffectContext.create(state, 0, Cards.battle(1), null)
	_at(state, 3)
	assert_bool(ctx.is_dominate()).is_true()
	_at(state, 2)
	assert_bool(ctx.is_dominate()).is_false()
	# The turn player's counter phase, you as its counter opponent.
	_at(state, 1, CardEnums.GamePhase.COUNTER, 0)
	assert_bool(ctx.is_dominate()).is_true()


func test_dominate_in_your_counter_phase_compares_against_the_counter_opponent() -> void:
	var state := _dominate_state()
	var ctx := EffectContext.create(state, 0, Cards.battle(1), null)
	_at(state, 0, CardEnums.GamePhase.COUNTER, 1)
	assert_bool(ctx.is_dominate()).is_true()
	_at(state, 0, CardEnums.GamePhase.COUNTER, 2)
	assert_bool(ctx.is_dominate()).is_false()


func test_dominate_gates_an_automatic_ability_against_the_pool() -> void:
	var state := _dominate_state()
	var handler := _handler(state)
	handler.registry.register_for_test(DOMINATE, DominateTrigger.new(), ["on_phase_start"],
			{"on_phase_start": [{"dominate": true}]})
	var card := _scripted(Cards.battle(1, 5000, EACH_ID), DOMINATE)
	state.players[0].push_zone_card(5, card)
	var ev := func(turn: int, phase: CardEnums.GamePhase) -> TriggerEvent:
		return TriggerEvent.new("on_phase_start").for_master(0).in_turn(turn, phase)
	_at(state, 0, CardEnums.GamePhase.MAIN, 1)
	assert_bool(handler.queries.ability_triggers(card, ev.call(0, CardEnums.GamePhase.MAIN))).is_false()
	assert_bool(handler.queries.ability_triggers(card, ev.call(3, CardEnums.GamePhase.MAIN))).is_true()
	assert_bool(handler.queries.ability_triggers(card, ev.call(0, CardEnums.GamePhase.COUNTER))).is_true()


func test_ebp05_005_rage_floor_reads_the_turn_players_zone() -> void:
	# EBP05-005: <Opponent's Turn> <Dominate> your Rage cannot be reduced
	# below 3.
	var state := _dominate_state()
	state.players[0].current_monster = Real.instance("EBP05-005")
	var q := _handler(state).queries
	_at(state, 0)
	assert_int(q.get_rage_floor(0)).is_equal(0)
	_at(state, 3)
	assert_int(q.get_rage_floor(0)).is_equal(3)
	_at(state, 2)
	assert_int(q.get_rage_floor(0)).is_equal(0)
	_at(state, 3, CardEnums.GamePhase.COUNTER, 0)
	assert_int(q.get_rage_floor(0)).is_equal(3)


func test_head_to_head_dominate_is_the_one_comparison() -> void:
	var state := States.make_state({"p0": {"monster_zone": 3}, "p1": {"monster_zone": 3}})
	var ctx := EffectContext.create(state, 0, Cards.battle(1), null)
	for turn in range(2):
		state.current_player_id = turn
		assert_bool(ctx.is_dominate()).is_true()
	state.players[1].monster_zone = 4
	for turn in range(2):
		state.current_player_id = turn
		assert_bool(ctx.is_dominate()).is_false()
