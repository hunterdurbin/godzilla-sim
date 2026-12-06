extends GdUnitTestSuite

## <Dominate> on an automatic ability is checked when the ability triggers,
## not when it resolves (12.10.1-12.10.2, 10.6.2, 10.6.7;
## hunterdurbin/godzilla-sim-issue-tracker#76, ADR 0004). The cards declare
## it as TRIGGER_FILTERS "dominate": true, and TriggerDispatcher.has_trigger
## reads it. Each case changes the zone relation between the trigger and the
## check timing that resolves it. An ability that triggered while Dominate held
## resolves even when Dominate no longer holds. An ability that could not
## trigger stays untriggered when Dominate holds later.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


func _session(state: GameState, input: PlayerInput = null) -> EffectHandler:
	return States.make_session(state, input)["effect_handler"]


# --- ESD04-001: <Dominate> At the beginning of your end phase, reveal a battle
# --- card from your hand, put it on the bottom of your deck, draw 1 ---


func _esd04_001_state(my_zone: int, opp_zone: int) -> GameState:
	var state := States.make_state({
		"p0": {"current_monster": Real.instance("ESD04-001"), "monster_zone": my_zone,
			"hand": [Cards.battle(2, 3000, "BTL")], "main_deck": [Cards.battle(1, 1000, "TOP")]},
		"p1": {"monster_zone": opp_zone},
	})
	state.current_phase = CardEnums.GamePhase.END
	return state


func test_esd04_001_dominate_at_trigger_resolves_after_the_opponent_moves_ahead() -> void:
	var state := _esd04_001_state(3, 3)
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [0]}
	var handler := _session(state, input)

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.END)
	state.players[1].set_monster_zone(5)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("select_hand_card")).is_equal(1)
	assert_str(str(state.players[0].main_deck.back().get("id"))).is_equal("BTL")
	assert_str(str(state.players[0].hand[0].get("id"))).is_equal("TOP")


func test_esd04_001_no_dominate_at_trigger_stays_untriggered_after_the_opponent_falls_behind() -> void:
	var state := _esd04_001_state(2, 3)
	var input := ScriptedPlayerInput.new()
	var handler := _session(state, input)

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.END)
	state.players[1].set_monster_zone(1)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("select_hand_card")).is_equal(0)
	assert_str(str(state.players[0].hand[0].get("id"))).is_equal("BTL")


# --- ESD05-003: Dorat — <Dominate> <Enter> send the top 3 of your deck to the
# --- discard pile (a battle card: its master is found from its zone) ---


func _esd05_003_state(pid: int, my_zone: int, opp_zone: int) -> GameState:
	var deck: Array = []
	for i in range(4):
		deck.append(Cards.battle(1, 1000, "D%d" % i))
	var me := "p%d" % pid
	var them := "p%d" % (1 - pid)
	return States.make_state({
		"current_player_id": pid,
		me: {"zone_cards": {4: Real.instance("ESD05-003")}, "monster_zone": my_zone, "main_deck": deck},
		them: {"monster_zone": opp_zone},
	})


func test_esd05_003_dominate_at_trigger_mills_after_the_opponent_moves_ahead(pid: int,
		_test_parameters := [[0], [1]]) -> void:
	var state := _esd05_003_state(pid, 3, 3)
	var handler := _session(state)

	handler.dispatcher.trigger_enter(pid, state.players[pid].get_zone_top_card(4))
	state.players[1 - pid].set_monster_zone(6)
	await handler.check_timing.resolve()

	assert_int(state.players[pid].discard_pile.size()).is_equal(3)


func test_esd05_003_no_dominate_at_trigger_does_not_mill_after_the_opponent_falls_behind(pid: int,
		_test_parameters := [[0], [1]]) -> void:
	var state := _esd05_003_state(pid, 2, 4)
	var handler := _session(state)

	handler.dispatcher.trigger_enter(pid, state.players[pid].get_zone_top_card(4))
	state.players[1 - pid].set_monster_zone(1)
	await handler.check_timing.resolve()

	assert_int(state.players[pid].discard_pile.size()).is_equal(0)
	assert_int(state.players[pid].main_deck.size()).is_equal(4)


# --- ESD03-003: <Opponent's Turn> <Dominate> At the beginning of the counter
# --- phase, destroy the opponent's rank 6 or lower battle cards in this
# --- card's column ---


func _esd03_003_state(my_zone: int, opp_zone: int) -> GameState:
	var state := States.make_state({
		"current_player_id": 1,
		"p0": {"current_monster": Real.instance("ESD03-003"), "monster_zone": my_zone},
		# Column of zone 3 (idx 2) on the opponent's side: idx 2 and 7.
		"p1": {"monster_zone": opp_zone, "zone_cards": {7: Cards.battle(6, 5000, "OPP-R6")}},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	return state


func test_esd03_003_dominate_at_trigger_destroys_after_the_opponent_moves_ahead() -> void:
	var state := _esd03_003_state(3, 2)
	var handler := _session(state)

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER)
	state.players[1].set_monster_zone(5)
	await handler.check_timing.resolve()

	assert_bool(state.players[1].zone_has_cards(7)).is_false()


func test_esd03_003_no_dominate_at_trigger_keeps_the_card_after_the_opponent_falls_behind() -> void:
	var state := _esd03_003_state(3, 5)
	var handler := _session(state)

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER)
	state.players[1].set_monster_zone(2)
	await handler.check_timing.resolve()

	assert_bool(state.players[1].zone_has_cards(7)).is_true()


# --- EBP05-001: <Dominate> At the beginning of your end phase, if this card
# --- invaded this turn, you may decrease its Rage by 1 to advance the
# --- opponent's monster card by 1 zone ---


func _ebp05_001_state(my_zone: int, opp_zone: int) -> GameState:
	var state := States.make_state({
		"p0": {"current_monster": Real.instance("EBP05-001"), "monster_zone": my_zone,
			"rage": 2, "has_invaded_this_turn": true},
		"p1": {"monster_zone": opp_zone},
	})
	state.current_phase = CardEnums.GamePhase.END
	return state


func test_ebp05_001_dominate_at_trigger_resolves_after_the_opponent_moves_ahead() -> void:
	var state := _ebp05_001_state(4, 3)
	var input := ScriptedPlayerInput.new()
	var handler := _session(state, input)

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.END)
	state.players[1].set_monster_zone(6)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("choose_option")).is_equal(1)
	assert_int(state.players[0].rage).is_equal(1)
	assert_int(state.players[1].monster_zone).is_equal(7)


func test_ebp05_001_no_dominate_at_trigger_stays_untriggered_after_the_opponent_falls_behind() -> void:
	var state := _ebp05_001_state(2, 3)
	var input := ScriptedPlayerInput.new()
	var handler := _session(state, input)

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.END)
	state.players[1].set_monster_zone(1)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("choose_option")).is_equal(0)
	assert_int(state.players[0].rage).is_equal(2)
	assert_int(state.players[1].monster_zone).is_equal(1)


# --- The gate lives in EffectModule.has_trigger, so the destruction engine's
# --- on-the-spot "when this card is destroyed" ability honours it too ---

const DOMINATE_ON_DESTROY := "res://tests/fake/dominate_on_destroy.gd"


class DominateOnDestroy:
	extends CardEffect
	var resolved := 0
	func on_destroy(_ctx: EffectContext, _zone_idx: int) -> void:
		resolved += 1


func test_on_destroy_by_effect_triggers_only_while_dominate_holds(my_zone: int, resolves: bool,
		_test_parameters := [[3, true], [2, false]]) -> void:
	var card := Cards.battle(2, 3000, "WATCHER")
	card["effect_script"] = DOMINATE_ON_DESTROY
	var state := States.make_state({
		"p0": {"monster_zone": my_zone, "zone_cards": {5: card}},
		"p1": {"monster_zone": 3},
	})
	var handler := _session(state)
	var effect := DominateOnDestroy.new()
	handler.registry.register_for_test(DOMINATE_ON_DESTROY, effect, ["on_destroy"],
			{"on_destroy": {"dominate": true}})

	var targets: Array[int] = [5]
	await handler.destroy_zones(state.players[0], targets)
	await handler.check_timing.resolve()

	assert_int(effect.resolved).is_equal(1 if resolves else 0)
