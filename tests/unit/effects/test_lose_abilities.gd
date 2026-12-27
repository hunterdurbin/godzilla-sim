extends GdUnitTestSuite

## Lose abilities (GLOSSARY; hunterdurbin/godzilla-sim-issue-tracker#65
## rows 1 and 12, EBP05-060): while a topmost monster card has lost its
## abilities, all of its effect text counts as not existing — its automatic
## abilities never trigger, its continuous effects never apply, and the
## keywords written in that text (<Overlord> included) go with it. Its stats
## and traits stay. One engine query (EffectQueries.has_abilities) is asked
## wherever the engine reads a card's effect (EffectModule.get_effect /
## has_trigger, TriggerGate), never per card.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const GODZILLA := CardEnums.CardTrait.GODZILLA
const SILENCER := "test://silencer"
const MONSTER := "test://monster_with_abilities"
const BATTLE := "test://battle_with_modifier"


## A strategy card that makes its master's topmost monster card lose its
## abilities while `active` is true.
class Silencer:
	extends CardEffect
	var active := true
	func makes_lose_abilities(ctx: EffectContext, card: Dictionary) -> bool:
		return active and card.get("id", "") == ctx.owner.current_monster.get("id", "")


## A monster card with a triggered ability and continuous modifiers.
class MonsterWithAbilities:
	extends CardEffect
	var resolved: Array[String] = []
	func on_phase_start(_ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		resolved.append("phase_start")
	func get_threat_level_modifier(_ctx: EffectContext) -> int:
		return 3000
	func get_counter_power_modifier(_ctx: EffectContext) -> int:
		return 2000


class BattleWithModifier:
	extends CardEffect
	func get_counter_power_modifier(_ctx: EffectContext) -> int:
		return 1000


func _silencer_card() -> Dictionary:
	var card := Cards.strategy(1, "SILENCER")
	card["effect_script"] = SILENCER
	return card


func _monster(id: String = "MONSTER") -> Dictionary:
	var card := Cards.monster(2, 7000, [GODZILLA], id)
	card["effect_script"] = MONSTER
	return card


func _overlord(rank: int) -> Dictionary:
	var card := Cards.monster(rank, 9000, [GODZILLA], "OVERLORD")
	card["overlord"] = true
	return card


## {handler, rules, silencer, monster_effect} over `state`, with the test
## effects registered.
func _wire(state: GameState) -> Dictionary:
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var silencer := Silencer.new()
	var monster_effect := MonsterWithAbilities.new()
	handler.registry.register_for_test(SILENCER, silencer, ["makes_lose_abilities"])
	handler.registry.register_for_test(MONSTER, monster_effect,
			["on_phase_start", "get_threat_level_modifier", "get_counter_power_modifier"])
	handler.registry.register_for_test(BATTLE, BattleWithModifier.new(), ["get_counter_power_modifier"])
	return {"handler": handler, "rules": session["rules"], "silencer": silencer,
		"monster_effect": monster_effect, "events": session["events"]}


func test_a_monster_has_its_abilities_by_default() -> void:
	var state := States.make_state({"p0": {"current_monster": _monster()}})
	var w := _wire(state)

	assert_bool(w["handler"].queries.has_abilities(state.players[0].current_monster)).is_true()


func test_a_monster_loses_its_abilities_while_the_source_says_so() -> void:
	var state := States.make_state({"p0": {"current_monster": _monster(),
		"strategy_zones": [_silencer_card()]}})
	var w := _wire(state)
	var queries: EffectQueries = w["handler"].queries

	assert_bool(queries.has_abilities(state.players[0].current_monster)).is_false()
	var remover: Dictionary = queries.ability_remover(state.players[0].current_monster)
	assert_int(int(remover.get("owner", -1))).is_equal(0)
	assert_str(str(remover.get("card", {}).get("id"))).is_equal("SILENCER")
	w["silencer"].active = false
	assert_bool(queries.has_abilities(state.players[0].current_monster)).is_true()


func test_its_automatic_abilities_do_not_trigger() -> void:
	var state := States.make_state({"p0": {"current_monster": _monster(),
		"strategy_zones": [_silencer_card()]}})
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()

	assert_array(w["monster_effect"].resolved).is_empty()


func test_its_automatic_abilities_trigger_again_once_the_loss_ends() -> void:
	var state := States.make_state({"p0": {"current_monster": _monster(),
		"strategy_zones": [_silencer_card()]}})
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]
	w["silencer"].active = false

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()

	assert_array(w["monster_effect"].resolved).contains_exactly(["phase_start"])


func test_its_continuous_effects_do_not_apply_but_its_stats_stay() -> void:
	var state := States.make_state({"p0": {"current_monster": _monster(),
		"strategy_zones": [_silencer_card()]}})
	var w := _wire(state)
	var queries: EffectQueries = w["handler"].queries

	assert_int(queries.get_threat_level_modifier(0)).is_equal(0)
	assert_int(queries.get_monster_cp_modifier(0)).is_equal(0)
	assert_int(TotalBreakdown.sum(queries.totals.threat(0))).is_equal(7000)


func test_only_the_topmost_monster_card_loses_abilities() -> void:
	# A source that answers true for any card still leaves battle cards alone.
	var battle := Cards.battle(1, 3000, "BTL")
	battle["effect_script"] = BATTLE
	var state := States.make_state({"p0": {"current_monster": _monster(), "monster_zone": 1,
		"zone_cards": {2: battle}, "strategy_zones": [_silencer_card()]}})
	var w := _wire(state)
	var queries: EffectQueries = w["handler"].queries

	assert_bool(queries.has_abilities(battle)).is_true()
	assert_int(queries.get_zone_cp_modifiers(0)[2]).is_equal(1000)


func test_an_overlord_that_lost_its_abilities_can_be_ranked_up() -> void:
	# Row 12: <Overlord> is effect text, so it goes with the abilities.
	var state := States.make_state({"p1": {"current_monster": _overlord(2),
		"monster_deck": [Cards.monster(3, 9000, [GODZILLA], "RANK-3")],
		"strategy_zones": [_silencer_card()]}})
	var w := _wire(state)
	var rules: RulesEngine = w["rules"]

	assert_array(rules.get_rank_up_candidates(state.players[1])).contains_exactly([0])
	assert_bool(EnterZone.can_play_monster_on_top(state.players[1], w["handler"].queries)).is_true()


func test_an_overlord_with_its_abilities_still_blocks() -> void:
	var state := States.make_state({"p1": {"current_monster": _overlord(2),
		"monster_deck": [Cards.monster(3, 9000, [GODZILLA], "RANK-3")],
		"strategy_zones": [_silencer_card()]}})
	var w := _wire(state)
	w["silencer"].active = false

	assert_array(w["rules"].get_rank_up_candidates(state.players[1])).is_empty()


func test_the_play_action_onto_an_overlord_that_lost_its_abilities() -> void:
	var state := States.make_state({"p0": {"current_monster": _overlord(2),
		"hand": [Cards.monster(2, 7000, [GODZILLA], "SAME-RANK")],
		"strategy_zones": [_silencer_card()]}})
	var w := _wire(state)

	assert_array(w["rules"].get_playable_monsters(state.players[0])).contains_exactly([0])


func test_a_skipped_ability_notes_the_source() -> void:
	var state := States.make_state({"p0": {"current_monster": _monster(),
		"strategy_zones": [_silencer_card()]}})
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]
	var seen: Array[String] = []
	w["events"].passive_applied.connect(func(pid: int, card_id: String, kind: String) -> void:
		seen.append("p%d %s %s" % [pid, card_id, kind]))

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()

	assert_array(seen).contains(["p0 SILENCER lose_abilities"])


func test_countered_with_an_overlord_that_lost_its_abilities_ranks_up() -> void:
	# The counter rank-up happens on the opponent's turn — where EBP05-060's
	# loss applies — so the countered player ranks up instead of losing.
	var state := States.make_state({
		"p0": {"monster_zone": 2, "zone_cards": {0: Cards.battle(1, 9000)}},
		"p1": {"current_monster": _overlord(2), "monster_zone": 7,
			"monster_deck": [Cards.monster(3, 9000, [GODZILLA], "RANK-3")],
			"strategy_zones": [_silencer_card()]},
	})
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]
	var game_overs: Array = []
	state.game_over.connect(func(winner_id: int, _reason: String) -> void: game_overs.append(winner_id))

	await handler.action_handler.resolve_counter(state)

	assert_array(game_overs).is_empty()
	assert_str(str(state.players[1].current_monster.get("id"))).is_equal("RANK-3")
	handler.action_handler.teardown()


func test_a_skipped_ability_its_filter_would_drop_notes_nothing() -> void:
	# The monster's phase-start ability is "<Your Turn>" only: on the
	# opponent's turn it would not have triggered anyway.
	var state := States.make_state({"current_player_id": 1, "p0": {"current_monster": _monster(),
		"strategy_zones": [_silencer_card()]}})
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]
	handler.registry.register_for_test(MONSTER, w["monster_effect"],
			["on_phase_start", "get_threat_level_modifier", "get_counter_power_modifier"],
			{"on_phase_start": [{"own_turn": true}]})
	var seen: Array[String] = []
	w["events"].passive_applied.connect(func(pid: int, card_id: String, kind: String) -> void:
		seen.append("p%d %s %s" % [pid, card_id, kind]))

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()

	assert_array(seen).is_empty()


func test_a_skipped_ability_its_dominate_gate_would_drop_notes_nothing() -> void:
	# The monster's phase-start ability is <Dominate>: behind the opponent's
	# monster it would not have triggered anyway (ADR 0004).
	var state := States.make_state({"p0": {"current_monster": _monster(), "monster_zone": 2,
		"strategy_zones": [_silencer_card()]}, "p1": {"monster_zone": 3}})
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]
	handler.registry.register_for_test(MONSTER, w["monster_effect"],
			["on_phase_start", "get_threat_level_modifier", "get_counter_power_modifier"],
			{"on_phase_start": [{"dominate": true}]})
	var seen: Array[String] = []
	w["events"].passive_applied.connect(func(pid: int, card_id: String, kind: String) -> void:
		seen.append("p%d %s %s" % [pid, card_id, kind]))

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()

	assert_array(seen).is_empty()
