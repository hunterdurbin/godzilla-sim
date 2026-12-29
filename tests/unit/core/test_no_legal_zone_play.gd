extends GdUnitTestSuite

## A battle card with no zone it may be played into is not playable: playing
## one means indicating "1 of your zones that your invading monster does not
## occupy" (10.5.2.1.2), its own text limits which zones count (1.3.1), and a
## restriction beats the permission to play (1.3.3; Q269 "It cannot be played.
## In general, “cannot” takes priority."). So the Play action never offers it
## and the engine refuses it (hunterdurbin/godzilla-sim-issue-tracker#381).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const EARTH := "EBP04-067" # rank 7: "This card can only be played in zone 8."
const SPACE_GODZILLA := "EBP02-055" # blocks its column with 3 Crystals, <Awakening4>
const CRYSTAL := "EBP02-T03"
const RANK_RAISE := "EBP05-065" # opponent's battle cards in hand: rank +1
const LARVA := "EBP05-023" # red Godzilla / Rodan from the hand: rank -1
const ZONE_8 := 7
const PLAY := CardEnums.ActionType.PLAY_BATTLE


## Godzilla Earth's zone limit on a fixture card.
class OnlyZone8:
	extends CardEffect
	func get_required_play_zones(_ctx: EffectContext) -> Array[int]:
		return [7]


## P0 to act with `hand`, monster in `monster_zone`; the opponent's monster in
## zone 8, so every rank fits.
func _setup(hand: Array, monster_zone: int, opponent: Dictionary = {}, player: Dictionary = {}) -> Dictionary:
	var p0: Dictionary = {"hand": hand, "monster_zone": monster_zone}
	p0.merge(player)
	var p1: Dictionary = {"monster_zone": 8}
	p1.merge(opponent, true)
	var state := States.make_state({"p0": p0, "p1": p1})
	var s := States.make_session(state)
	s["state"] = state
	return s


func _playable(s: Dictionary) -> Array[int]:
	var state: GameState = s["state"]
	return (s["rules"] as RulesEngine).get_playable_battle_cards(state.players[0], state.players[1])


func _zones(s: Dictionary, card: Dictionary) -> Array[int]:
	var state: GameState = s["state"]
	return (s["rules"] as RulesEngine).get_valid_zones_for_card(card, state.players[0], state.players[1])


## No zone is accepted for hand card 0 as a submitted Play action.
func _assert_refused_everywhere(s: Dictionary) -> void:
	for zone_idx in range(-1, 9):
		assert_bool((s["rules"] as RulesEngine).validate_action(s["state"], PLAY,
				{"hand_index": 0, "zone_index": zone_idx})).is_false()


func test_earth_is_not_playable_while_its_monster_holds_zone_8() -> void:
	var earth := Real.instance(EARTH)
	var s := _setup([earth], 8)

	assert_array(_zones(s, earth)).is_empty()
	assert_array(_playable(s)).is_empty()
	assert_array((s["rules"] as RulesEngine).get_valid_actions(s["state"])).not_contains([PLAY])
	_assert_refused_everywhere(s)


func test_earth_is_playable_in_zone_8_with_the_monster_in_any_other_zone() -> void:
	for monster_zone in range(1, 8):
		var earth := Real.instance(EARTH)
		var s := _setup([earth], monster_zone)
		var rules: RulesEngine = s["rules"]

		assert_array(_playable(s)).is_equal([0])
		assert_array(_zones(s, earth)).is_equal([ZONE_8])
		assert_array(rules.get_valid_actions(s["state"])).contains([PLAY])
		assert_bool(rules.validate_action(s["state"], PLAY, {"hand_index": 0, "zone_index": ZONE_8})).is_true()
		assert_bool(rules.validate_action(s["state"], PLAY,
				{"hand_index": 0, "zone_index": monster_zone % 7})).is_false()


func test_only_the_card_without_a_zone_leaves_the_list() -> void:
	var s := _setup([Real.instance(EARTH), Cards.battle(1, 1000, "ANY")], 8)
	assert_array(_playable(s)).is_equal([1])
	assert_array((s["rules"] as RulesEngine).get_valid_actions(s["state"])).contains([PLAY])


func test_earth_is_not_playable_while_the_opponent_blocks_zone_8() -> void:
	# SpaceGodzilla in zone 8 faces zones 3 and 8.
	var crystals := {0: Real.instance(CRYSTAL, 0), 1: Real.instance(CRYSTAL, 1), 2: Real.instance(CRYSTAL, 2)}
	var s := _setup([Real.instance(EARTH), Cards.battle(1, 1000, "ANY")], 1,
			{"current_monster": Real.instance(SPACE_GODZILLA), "zone_cards": crystals})
	assert_array(_playable(s)).is_equal([1])
	_assert_refused_everywhere(s)

	# Two Crystals: no block, so Earth is back on the list.
	(s["state"] as GameState).players[1].clear_zone(0)
	assert_array(_playable(s)).is_equal([0, 1])


func test_a_full_board_leaves_every_battle_card_playable() -> void:
	# Q71 "Q: Can I play battle cards into a zone that already has battle
	# cards? A: Yes, you can. In such a situation, the battle card that was
	# originally placed will be destroyed and put into the discard pile."
	var full := {}
	for zone_idx in range(1, 8):
		full[zone_idx] = Cards.battle(1, 1000, "FULL%d" % zone_idx)
	var earth := Real.instance(EARTH)
	var s := _setup([earth, Cards.battle(1, 1000, "ANY")], 1, {}, {"zone_cards": full})
	assert_array(_playable(s)).is_equal([0, 1])
	assert_array(_zones(s, earth)).is_equal([ZONE_8])


func test_a_rank_raise_does_not_keep_out_a_card_with_no_zone() -> void:
	# The raise decides only for the card that has a zone to go to.
	var raise := {"strategy_zones": [Real.instance(RANK_RAISE)], "monster_zone": 7}
	var s := _setup([Real.instance(EARTH), Cards.battle(7, 7000, "SEVEN")], 8, raise)
	var state: GameState = s["state"]
	assert_array((s["rules"] as RulesEngine).get_battle_cards_raised_out_by_opponent(
			state.players[0], state.players[1])).is_equal([1])


func test_the_play_action_refuses_an_illegal_zone_and_keeps_the_card() -> void:
	# A local submit skips validate_action, so the action itself refuses.
	for zone_idx: int in [ZONE_8, 2]:
		var earth := Real.instance(EARTH)
		var s := _setup([earth], 8)
		var cancelled: Array[int] = []
		(s["events"] as GameEvents).play_cancelled.connect(func(pid: int) -> void: cancelled.append(pid))

		await (s["action_handler"] as ActionHandler).execute(PLAY,
				{"hand_index": 0, "zone_index": zone_idx}, s["state"])

		var p0: PlayerState = (s["state"] as GameState).players[0]
		assert_array(p0.hand).is_equal([earth])
		assert_bool(p0.zone_has_cards(zone_idx)).is_false()
		assert_array(p0.discard_pile).is_empty()
		assert_array(cancelled).is_equal([0])


func test_the_bot_counts_no_unlock_for_a_card_with_no_zone() -> void:
	# Larva makes a rank-5 red Godzilla fit zone 4; one that may only enter
	# zone 8 gains nothing from it while the bot's monster is there.
	var target := Cards.battle(5, 5000, "RED5", [CardEnums.CardTrait.GODZILLA])
	target["effect_script"] = "test://only_zone_8"
	for monster_zone: int in [8, 2]:
		var bot := BotPlayer.new()
		bot.config = BotConfig.hard()
		bot.game_state = States.make_state({"current_player_id": 1, "p0": {"monster_zone": 4},
				"p1": {"monster_zone": monster_zone, "hand": [Real.instance(LARVA), target]}})
		var s := States.make_session(bot.game_state)
		bot.rules_engine = s["rules"]
		bot.effect_handler = s["effect_handler"]
		bot.action_handler = s["action_handler"]
		bot.effect_handler.registry.register_for_test("test://only_zone_8", OnlyZone8.new(),
				["get_required_play_zones"])
		var me := bot.game_state.players[1]
		assert_int(bot._hand_unlock_count(me.hand[0], me, bot.game_state.players[0])) \
				.is_equal(0 if monster_zone == 8 else 1)
