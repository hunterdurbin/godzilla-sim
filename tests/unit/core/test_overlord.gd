extends GdUnitTestSuite

## Overlord (hunterdurbin/godzilla-sim-issue-tracker#54, GLOSSARY): no
## monster card can be played on top of an Overlord monster card — not the
## Play action (normal, Burst or alternate cost), not an effect play, not
## the counter rank-up. A player whose topmost monster card is an Overlord
## can never rank up, so being countered with it topmost loses, at any rank.
## Rules 12.11.2 ("you cannot play monster cards") and 12.11.3 (a monster
## that would be stacked on top of an Overlord is not stacked and stays in
## its original area); the counter loss is 1.2.1.2 (unable to play a new
## monster card when countered), the reading decided in
## hunterdurbin/godzilla-sim-issue-tracker#52 row 3.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const GODZILLA := CardEnums.CardTrait.GODZILLA


class BurstOntoRankTwo:
	extends CardEffect
	func get_burst_rank() -> int:
		return 2


class AlternateMonsterPlay:
	extends CardEffect
	func can_play_as_monster(_ctx: EffectContext) -> bool:
		return true


## A monster card carrying the Overlord template flag.
func _overlord(rank: int, id: String = "OVERLORD") -> Dictionary:
	var card := Cards.monster(rank, 4000 + rank * 2000, [GODZILLA], id)
	card["overlord"] = true
	return card


func _rules_with_effect(state: GameState, script_path: String, effect: CardEffect,
		triggers: Array) -> RulesEngine:
	var handler := EffectHandler.new()
	handler.setup(state, PlayerInput.new())
	handler.registry.register_for_test(script_path, effect, triggers)
	var rules := RulesEngine.new()
	rules.queries = handler.queries
	return rules


# --- The Play action ---

func test_no_monster_card_can_be_played_on_top_of_an_overlord() -> void:
	# Same rank and a shared trait: playable on any other monster card.
	var state := States.make_state({"p0": {
		"hand": [Cards.monster(2, 7000, [GODZILLA], "SAME-RANK")],
		"current_monster": _overlord(2),
	}})
	var rules := States.make_rules(state)

	assert_array(rules.get_playable_monsters(state.players[0])).is_empty()
	assert_array(rules.get_valid_actions(state)).not_contains([CardEnums.ActionType.PLAY_MONSTER])


func test_a_burst_card_cannot_be_played_on_top_of_an_overlord() -> void:
	var burst := Cards.monster(3, 9000, [GODZILLA], "BURST")
	burst["effect_script"] = "test://burst_onto_rank_two"
	var state := States.make_state({"p0": {"hand": [burst], "current_monster": _overlord(2)}})
	var rules := _rules_with_effect(state, "test://burst_onto_rank_two", BurstOntoRankTwo.new(), [])

	assert_array(rules.get_playable_monsters(state.players[0])).is_empty()


func test_an_alternate_cost_cannot_play_a_card_on_top_of_an_overlord() -> void:
	var alt := Cards.monster(3, 9000, [GODZILLA], "ALT")
	alt["effect_script"] = "test://alt_monster_play"
	var state := States.make_state({"p0": {"hand": [alt], "current_monster": _overlord(1)}})
	var rules := _rules_with_effect(state, "test://alt_monster_play", AlternateMonsterPlay.new(),
			["can_play_as_monster"])

	assert_array(rules.get_playable_monsters(state.players[0])).is_empty()


# --- The counter rank-up ---

func test_an_overlord_has_no_rank_up_candidates_even_below_rank_4() -> void:
	var state := States.make_state({"p1": {
		"current_monster": _overlord(2),
		"monster_deck": [Cards.monster(3, 9000, [GODZILLA]), Cards.monster(4, 12000, [GODZILLA])],
	}})
	var rules := States.make_rules(state)

	assert_array(rules.get_rank_up_candidates(state.players[1])).is_empty()
	assert_bool(rules.can_opponent_rank_up(state.players[1])).is_false()


func test_a_monster_under_the_top_card_being_an_overlord_does_not_block() -> void:
	# Only the topmost monster card counts.
	var state := States.make_state({"p1": {
		"current_monster": Cards.monster(2, 7000, [GODZILLA], "TOP"),
		"monster_deck": [Cards.monster(3, 9000, [GODZILLA])],
	}})
	state.players[1].monster_stack = [_overlord(1)]
	var rules := States.make_rules(state)

	assert_array(rules.get_rank_up_candidates(state.players[1])).contains_exactly([0])


func test_countered_with_an_overlord_topmost_loses_at_any_rank() -> void:
	# A rank-2 Overlord with a legal rank-3 rank-up in the monster deck.
	var state := States.make_state({
		"p0": {"monster_zone": 2, "zone_cards": {0: Cards.battle(1, 9000)}},
		"p1": {
			"current_monster": _overlord(2),
			"monster_zone": 7,
			"monster_deck": [Cards.monster(3, 9000, [GODZILLA], "RANK-3")],
		},
	})
	var input := ScriptedPlayerInput.new()
	var session := States.make_session(state, input)
	var game_overs: Array = []
	state.game_over.connect(func(winner_id: int, reason: String) -> void:
		game_overs.append([winner_id, reason]))

	await session["action_handler"].resolve_counter(state)

	assert_array(game_overs).contains_exactly([[0, "STR_LOG_REASON_COUNTER_VICTORY"]])
	assert_int(input.count_calls("choose_rankup")).is_equal(0)
	assert_str(str(state.players[1].current_monster.get("id"))).is_equal("OVERLORD")
	session["action_handler"].teardown()


# --- Effect plays ---

func test_an_effect_cannot_play_a_monster_card_on_top_of_an_overlord() -> void:
	# EBP03-074 style: an effect plays a monster card from the monster deck.
	var next := Cards.monster(3, 9000, [GODZILLA], "NEXT")
	var state := States.make_state({"p0": {"current_monster": _overlord(2), "monster_deck": [next]}})
	var session := States.make_session(state)
	var played: Array = []
	session["events"].monster_played.connect(func(_pid: int, _old: Dictionary, _new: Dictionary) -> void:
		played.append(true))

	session["action_handler"].play_monster_from_effect(state, 0, next)

	assert_str(str(state.players[0].current_monster.get("id"))).is_equal("OVERLORD")
	assert_array(state.players[0].monster_deck).contains_exactly([next])
	assert_array(played).is_empty()
	session["action_handler"].teardown()


func test_a_play_action_onto_an_overlord_that_slips_past_validation_changes_nothing() -> void:
	var same_rank := Cards.monster(2, 7000, [GODZILLA], "SAME-RANK")
	var state := States.make_state({"p0": {"hand": [same_rank], "current_monster": _overlord(2)}})
	var session := States.make_session(state)
	var p0: PlayerState = state.players[0]

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_MONSTER, {"hand_index": 0}, state)

	assert_str(str(p0.current_monster.get("id"))).is_equal("OVERLORD")
	assert_array(p0.hand).contains_exactly([same_rank])
	assert_bool(p0.has_played_monster_this_turn).is_false()
	assert_bool(p0.burst_monster.is_empty()).is_true()
	assert_int(p0.rage).is_equal(0)
	session["action_handler"].teardown()


func test_the_bot_does_not_count_on_ebp03_074_on_top_of_an_overlord() -> void:
	var player := PlayerState.new(0)
	player.current_monster = _overlord(2)
	var effect: CardEffect = load("res://scripts/effects/ebp03/ebp03_074.gd").new()
	assert_bool(effect.bot_can_fulfill_on_enter(player, PlayerState.new(1))).is_false()
