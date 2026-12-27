extends GdUnitTestSuite

## The invasion payoff (hunterdurbin/godzilla-sim-issue-tracker#61): a
## COUNTER or BALANCED HARD bot, which otherwise invades only on its zone
## schedule, invades whenever the invasion itself fires the invading
## monster's ability — a <When Invading> ability it can fulfil
## (CardEffect.bot_can_fulfill_on_when_invading) or an "if this card invaded
## this turn" one (CardEffect.bot_wants_invasion). Each test drives
## BotPlayer._decide_main_action on a scripted main-phase board.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const GODZILLA_001 := "EBP05-001" # rank 1: invaded this turn → Rage -1, advance opponent
const GODZILLA_002 := "EBP05-002" # rank 2: <When Invading> into zone 6 → search MINUS ZERO
const KG_015 := "EBP05-015" # rank 2: MINUS ZERO cost → destroy 1 (rank <= 6)
const KG_017 := "EBP05-017" # rank 3: MINUS ZERO cost → opponent Rage -1
const GODZILLA_007 := "EBP01-007" # rank 4: crushes your battle card → opponent Rage -2
const GIGAN_044 := "EBP02-044" # rank 4: opponent in zones 6–8 → their Rage -2
const MZ_INVADE_1 := "EBP05-014" # MINUS ZERO monster, invasion icon 1
const MZ_INVADE_2 := "EBP05-017" # MINUS ZERO monster, invasion icon 2
const OTHER_MONSTER := "ESD02-001" # monster with no MINUS ZERO

const ACTIONS: Array = [CardEnums.ActionType.INVADE, CardEnums.ActionType.PASS]


## Bot is player 1; player 0 is the opponent. The bot's zone-1 wall keeps
## it ahead on counter power, so the CP-defense gate stays out of the way.
func _make_bot(playstyle: BotPlayer.Playstyle, bot_opts: Dictionary,
		opponent_opts: Dictionary = {}) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	if not bot_opts.has("zone_cards"):
		bot_opts["zone_cards"] = {7: Cards.battle(1, 30000, "WALL")}
	bot.game_state = States.make_state({"current_player_id": 1, "p0": opponent_opts, "p1": bot_opts})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	bot.playstyle = playstyle
	return bot


func _assert_invades_with(action: Array, hand_index: int) -> void:
	assert_int(action[0]).is_equal(CardEnums.ActionType.INVADE)
	assert_int(action[1].get("hand_index", -1)).is_equal(hand_index)


func _assert_passes(action: Array) -> void:
	assert_int(action[0]).is_equal(CardEnums.ActionType.PASS)


func _main_deck() -> Array:
	return [Cards.battle(1, 1000, "D1"), Cards.battle(1, 1000, "D2")]


# --- <When Invading> payoff -----------------------------------------------------


func test_counter_deck_invades_to_fire_015_with_the_minus_zero_cost() -> void:
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "TWO", [], 2), Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	# The preferred cost wins over the bigger icon: only it fires the destroy.
	_assert_invades_with(bot._decide_main_action(ACTIONS), 1)


func test_counter_deck_holds_when_015_cannot_fire() -> void:
	# No MINUS ZERO card to pay with: the invasion buys nothing.
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN")]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	_assert_passes(bot._decide_main_action(ACTIONS))


func test_counter_deck_without_an_invasion_ability_still_holds() -> void:
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"monster_zone": 2, "hand": [Cards.battle(1, 5000, "PLAIN")]},
		{"monster_zone": 2})
	_assert_passes(bot._decide_main_action(ACTIONS))


func test_007_payoff_needs_an_own_battle_card_to_crush() -> void:
	for entry: Array in [[2, true], [7, false]]:
		var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
			{"current_monster": Real.instance(GODZILLA_007), "monster_zone": 2,
				"zone_cards": {entry[0]: Cards.battle(1, 30000, "WALL")},
				"hand": [Cards.battle(1, 5000, "PLAIN")]},
			{"monster_zone": 2, "rage": 2})
		if entry[1]:
			_assert_invades_with(bot._decide_main_action(ACTIONS), 0)
		else:
			_assert_passes(bot._decide_main_action(ACTIONS))


## The bot's Godzilla(1975) in zone 5, its only battle card two zones ahead
## in zone 7: an Invade 2 cost crushes it, an Invade 1 cost does not.
func _godzilla_1975_two_ahead(monsters_in_hand: int) -> BotPlayer:
	var hand: Array[Dictionary] = [Cards.battle(1, 5000, "TWO", [], 2), Cards.battle(1, 5000, "ONE")]
	for i in range(monsters_in_hand):
		hand.append(Cards.monster(4, 5000, [], "HAND-MON-%d" % i))
	return _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_007), "monster_zone": 5,
			"zone_cards": {6: Cards.battle(1, 30000, "WALL")}, "hand": hand},
		{"monster_zone": 2, "rage": 2})


func test_007_payoff_invades_two_zones_with_the_invade_2_cost() -> void:
	_assert_invades_with(_godzilla_1975_two_ahead(2)._decide_main_action(ACTIONS), 0)


func test_007_payoff_holds_when_the_rage_guard_leaves_an_invade_1_cost() -> void:
	# Fewer than 2 monster cards in hand: no step into zone 7, and one step
	# into zone 6 crushes nothing.
	_assert_passes(_godzilla_1975_two_ahead(0)._decide_main_action(ACTIONS))


func test_007_payoff_holds_when_the_invade_2_cost_was_cancelled() -> void:
	var bot := _godzilla_1975_two_ahead(2)
	bot._cancelled.add(bot.game_state.turn_number, CardEnums.ActionType.INVADE, bot.game_state.players[1].hand[0]["id"], -1)
	_assert_passes(bot._decide_main_action(ACTIONS))


func test_044_payoff_needs_the_opponent_in_zone_6_or_beyond() -> void:
	for entry: Array in [[6, true], [5, false]]:
		var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
			{"current_monster": Real.instance(GIGAN_044), "monster_zone": 2,
				"hand": [Cards.battle(1, 5000, "PLAIN")]},
			{"monster_zone": entry[0], "rage": 2})
		if entry[1]:
			_assert_invades_with(bot._decide_main_action(ACTIONS), 0)
		else:
			_assert_passes(bot._decide_main_action(ACTIONS))


func test_002_payoff_needs_a_step_into_zone_6() -> void:
	var far := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_002), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN")], "main_deck": _main_deck()},
		{"monster_zone": 2})
	_assert_passes(far._decide_main_action(ACTIONS))

	var near := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_002), "monster_zone": 5,
			"hand": [Cards.battle(1, 5000, "PLAIN")], "main_deck": _main_deck()},
		{"monster_zone": 2})
	_assert_invades_with(near._decide_main_action(ACTIONS), 0)


func test_002_at_zone_4_needs_an_invade_2_card() -> void:
	var one_step := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_002), "monster_zone": 4,
			"hand": [Cards.battle(1, 5000, "PLAIN")], "main_deck": _main_deck()},
		{"monster_zone": 2})
	_assert_passes(one_step._decide_main_action(ACTIONS))

	var two_step := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_002), "monster_zone": 4,
			"hand": [Cards.battle(1, 5000, "PLAIN"), Cards.battle(1, 5000, "TWO", [], 2)],
			"main_deck": _main_deck()},
		{"monster_zone": 2})
	_assert_invades_with(two_step._decide_main_action(ACTIONS), 1)


func test_balanced_deck_invades_for_the_payoff_below_its_zone_4_gate() -> void:
	var bot := _make_bot(BotPlayer.Playstyle.BALANCED,
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	_assert_invades_with(bot._decide_main_action(ACTIONS), 0)


func test_payoff_invade_still_yields_to_cp_defense() -> void:
	# Behind on counter power (no wall vs a raged opponent): cards first.
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Real.instance(MZ_INVADE_1)], "zone_cards": {}},
		{"monster_zone": 2, "rage": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	_assert_passes(bot._decide_main_action(ACTIONS))


func test_payoff_invade_falls_back_to_invade_1_under_the_rage_guard() -> void:
	# Zone 5 with no monsters in hand: the invade 2 card (5 → 7) is refused,
	# the invade 1 card still steps into zone 6.
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_002), "monster_zone": 5,
			"hand": [Cards.battle(1, 5000, "TWO", [], 2), Cards.battle(1, 5000, "ONE")],
			"main_deck": _main_deck()},
		{"monster_zone": 2})
	_assert_invades_with(bot._decide_main_action(ACTIONS), 1)


func test_rage_guard_does_not_count_a_monster_paid_as_the_cost() -> void:
	# Zone 5, two monsters in hand, one of them the invade 2 MINUS ZERO cost
	# EBP05-017 wants: paying it leaves one monster for Rage, so 5 -> 7 is
	# refused and no preferred invade 1 card is left to fall back on.
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(KG_017), "monster_zone": 5,
			"hand": [Real.instance(MZ_INVADE_2, 1), Real.instance(OTHER_MONSTER)]},
		{"monster_zone": 2, "rage": 2})
	_assert_passes(bot._decide_main_action(ACTIONS))
	# A third monster keeps two after the cost: the guard lets it through.
	bot.game_state.players[1].hand.append(Real.instance(OTHER_MONSTER, 1))
	_assert_invades_with(bot._decide_main_action(ACTIONS), 0)


func test_rage_guard_on_the_schedule_does_not_count_the_monster_cost() -> void:
	# INVASION playstyle, zone 5: the invade 2 monster card is the only
	# 2-step cost, and paying it leaves one monster in hand.
	var bot := _make_bot(BotPlayer.Playstyle.INVASION,
		{"monster_zone": 5, "hand": [Real.instance(MZ_INVADE_2, 1), Real.instance(OTHER_MONSTER)]},
		{"monster_zone": 2})
	_assert_passes(bot._decide_main_action(ACTIONS))


func test_preferred_monster_cost_does_not_trip_the_rage_guard() -> void:
	# INVASION, zone 5, -017 wants the MINUS ZERO invade 2 monster card, but
	# paying it leaves one monster for Rage. The plain invade 2 card keeps
	# two, so the guard lets it through: the preference must not swap it out.
	var bot := _make_bot(BotPlayer.Playstyle.INVASION,
		{"current_monster": Real.instance(KG_017), "monster_zone": 5,
			"hand": [Cards.battle(1, 5000, "TWO", [], 2), Real.instance(MZ_INVADE_2, 1),
				Real.instance(OTHER_MONSTER)]},
		{"monster_zone": 2, "rage": 2})
	_assert_invades_with(bot._decide_main_action(ACTIONS), 0)


func test_base_strategy_in_play_holds_the_payoff_invade() -> void:
	var base := Cards.strategy(1, "BASE")
	base["is_base"] = true
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Real.instance(MZ_INVADE_1)], "strategy_zones": [base]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	_assert_passes(bot._decide_main_action(ACTIONS))


func test_balanced_deck_that_may_not_invade_holds_the_payoff_invade() -> void:
	var bot := _make_bot(BotPlayer.Playstyle.BALANCED,
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	bot.config.balanced_can_invade = false
	_assert_passes(bot._decide_main_action(ACTIONS))


func test_easy_bot_never_invades_for_a_payoff() -> void:
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	bot.config = BotConfig.easy()
	_assert_passes(bot._decide_main_action(ACTIONS))


# --- "If this card invaded this turn" payoff ------------------------------------


func test_counter_deck_invades_to_arm_001() -> void:
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_001), "monster_zone": 2, "rage": 1,
			"hand": [Cards.battle(1, 5000, "PLAIN")]},
		{"monster_zone": 2})
	_assert_invades_with(bot._decide_main_action(ACTIONS), 0)


func test_001_wants_no_invasion_without_rage_to_pay() -> void:
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_001), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN")]},
		{"monster_zone": 2})
	_assert_passes(bot._decide_main_action(ACTIONS))


func test_001_wants_no_invasion_when_dominate_stays_off() -> void:
	# Two zones behind: a 1-step invasion leaves the opponent ahead.
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_001), "monster_zone": 1, "rage": 1,
			"hand": [Cards.battle(1, 5000, "PLAIN")]},
		{"monster_zone": 3})
	_assert_passes(bot._decide_main_action(ACTIONS))


func test_001_wants_no_invasion_that_would_advance_the_opponent_to_zone_6() -> void:
	var bot := _make_bot(BotPlayer.Playstyle.COUNTER,
		{"current_monster": Real.instance(GODZILLA_001), "monster_zone": 5, "rage": 1,
			"hand": [Cards.battle(1, 5000, "PLAIN")]},
		{"monster_zone": 5})
	_assert_passes(bot._decide_main_action(ACTIONS))

