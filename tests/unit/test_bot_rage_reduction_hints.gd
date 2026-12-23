extends GdUnitTestSuite

## Bot hints of the opponent-Rage reducers that resolve on their owner's turn
## (hunterdurbin/godzilla-sim-issue-tracker#110): each answers through
## CardEffect.opponent_rage_reducible_now — the cap RageMover.decrease
## applies — and keeps its card's own condition or cost. On the bot's turn the
## opponent's <Opponent's Turn> Rage floor (EBP05-005 <Dominate>, 3) and
## reduction prevention (EBP03-004 <Awakening4>) are active: a hint that read
## has_rage() said "yes" to a play whose reduction does nothing.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const GODZILLA_005 := "EBP05-005" # <Opponent's Turn> <Dominate> Rage floor 3
const RAGE_GUARD_004 := "EBP03-004" # opponent's effects cannot reduce its Rage
const SCALE_ATTACK_061 := "EBP01-061" # strategy: opponent at 5+ Rage → -3
const JET_JAGUAR_034 := "EBP03-034" # <Enter> discard a strategy: opponent Rage -1
const MOTHRA_042 := "EBP04-042" # <Enter> 3 rank 1 strategies in discard: -1
const SUPER_X3_035 := "EBP05-035" # own counter start: under-cards away → -3
const PROMPT_035 := "STR_EFF_EBP05_035_CONFIRM"
const YES_NO: Array[String] = ["Yes", "No"]

## Own-turn -1 (or more) reducers whose hint has no condition beyond the
## board this suite sets up (_bot_opts), each paired with that board.
const ENTER_REDUCERS: Array[String] = [
	"EBP01-024", # Minilla(2004): -1
	"EBP01-013", # Fest Godzilla: 4+ battle cards → -1
	"EBP01-045", # Meganula: 2+ battle cards → -1
	"EBP02-075", # Chibi Mothra: Chibi Mechagodzilla in zones → -1
	"EBP03-048", # Mechagodzilla(1993): 2+ other battle cards → -1
	"EBP03-079", # Godzilla Captured!: set to 0
	"EBP04-033", # Kaizer Ghidorah: -1
	"EBP05-009", # Godzilla(1995) R3: zones 1–5 → -1
	"EBP05-010", # Godzilla(1995) R4: even zone → -1 per blue battle card
	"EBP05-032", # Rodan(1993): offspring battle card → -1
	"ESD01-011", # Godzilla(2023) B5: own Rage 2+ → -1
	"ESD03-006", # Godzilla(2023) B3: opponent's rank I monster → -1
	"ESD04-004", # Destoroyah Perfect Form: discard a strategy → -1
	JET_JAGUAR_034,
	MOTHRA_042,
]


## Bot is player 1 (BotPlayer default); player 0 is the opponent.
func _make_bot(bot_opts: Dictionary, opponent_opts: Dictionary) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	bot.game_state = States.make_state({"current_player_id": 1, "p0": opponent_opts, "p1": bot_opts})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	return bot


func _me(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[1]


func _opp(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[0]


## A bot board that meets every listed card's own condition: monster in zone
## 2 (even, zones 1–5, dominated by the floor's zone 3), Rage 2, four blue
## battle cards (one an offspring, one named "Chibi Mechagodzilla"), a
## strategy card in hand and 3 rank 1 strategies in the discard pile (set by
## _with_discard).
func _bot_opts(card_id: String) -> Dictionary:
	var offspring := _blue_battle("OFFSPRING")
	offspring["traits"] = [CardUtils.GODZILLA_OFFSPRING_TRAITS[0]]
	var chibi := _blue_battle("CHIBI")
	chibi["name"] = "Chibi Mechagodzilla"
	return {"monster_zone": 2, "rage": 2,
		"hand": [Real.instance(card_id), Cards.strategy(2, "HAND-STR")],
		"zone_cards": {2: _blue_battle("B1"), 3: _blue_battle("B2"), 4: offspring, 5: chibi}}


func _blue_battle(id: String) -> Dictionary:
	var card := Cards.battle(2, 3000, id)
	card["colors"] = [CardEnums.CardColor.BLUE]
	return card


func _with_discard(bot: BotPlayer, rank_one_strategies: int) -> BotPlayer:
	for i in range(rank_one_strategies):
		_me(bot).discard_pile.append(Cards.strategy(1, "DISCARD-STR-%d" % i))
	return bot


## The opponent's monster, rank I so ESD03-006's condition holds too (no
## printed rank I monster sets a floor or prevents reduction; both read the
## zone, not the rank).
func _rank_one(card_id: String) -> Dictionary:
	var monster := Real.instance(card_id)
	monster["rank"] = 1
	return monster


func _open_opp(rage: int = 4) -> Dictionary:
	return {"current_monster": Cards.monster(1), "monster_zone": 3, "rage": rage}


func _floor_opp(rage: int) -> Dictionary:
	return {"current_monster": _rank_one(GODZILLA_005), "monster_zone": 3, "rage": rage}


func _guard_opp(rage: int = 4) -> Dictionary:
	return {"current_monster": _rank_one(RAGE_GUARD_004), "monster_zone": 4, "rage": rage}


func _bot_for(card_id: String, opponent_opts: Dictionary) -> BotPlayer:
	return _with_discard(_make_bot(_bot_opts(card_id), opponent_opts), 3)


func _enter_hint(bot: BotPlayer, with_handler: bool = true) -> bool:
	var effect := bot.effect_handler.get_effect(_me(bot).hand[0])
	if not with_handler:
		return effect.bot_can_fulfill_on_enter(_me(bot), _opp(bot))
	return effect.bot_can_fulfill_on_enter(_me(bot), _opp(bot), bot.effect_handler)


func _fail(card_id: String, situation: String) -> String:
	return "%s: %s" % [card_id, situation]


# --- <Enter> / strategy reducers ---------------------------------------------


func test_enter_hints_hold_where_the_reduction_takes_rage() -> void:
	for card_id: String in ENTER_REDUCERS:
		assert_bool(_enter_hint(_bot_for(card_id, _open_opp()))).override_failure_message(
				_fail(card_id, "open")).is_true()
		# Floor 3 at Rage 4: one point gets through.
		assert_bool(_enter_hint(_bot_for(card_id, _floor_opp(4)))).override_failure_message(
				_fail(card_id, "floor at 4")).is_true()


func test_enter_hints_fail_while_a_rage_floor_holds() -> void:
	for card_id: String in ENTER_REDUCERS:
		assert_bool(_enter_hint(_bot_for(card_id, _floor_opp(3)))).override_failure_message(
				_fail(card_id, "floor at 3")).is_false()


func test_enter_hints_fail_while_ebp03_004_prevents_the_reduction() -> void:
	for card_id: String in ENTER_REDUCERS:
		assert_bool(_enter_hint(_bot_for(card_id, _guard_opp()))).override_failure_message(
				_fail(card_id, "prevented")).is_false()


func test_enter_hints_fail_with_no_rage_to_take() -> void:
	for card_id: String in ENTER_REDUCERS:
		assert_bool(_enter_hint(_bot_for(card_id, _open_opp(0)))).override_failure_message(
				_fail(card_id, "Rage 0")).is_false()


func test_enter_hints_without_a_handler_read_the_printed_rage() -> void:
	for card_id: String in ENTER_REDUCERS:
		assert_bool(_enter_hint(_bot_for(card_id, _floor_opp(3)), false)).override_failure_message(
				_fail(card_id, "no handler, Rage 3")).is_true()
		assert_bool(_enter_hint(_bot_for(card_id, _open_opp(0)), false)).override_failure_message(
				_fail(card_id, "no handler, Rage 0")).is_false()


func test_042_hint_needs_three_rank_one_strategies_in_the_discard_pile() -> void:
	# "If you have 3 or more rank 1 strategy cards in your discard pile".
	var two := _with_discard(_make_bot(_bot_opts(MOTHRA_042), _open_opp()), 2)
	assert_bool(_enter_hint(two)).is_false()
	var three := _with_discard(_make_bot(_bot_opts(MOTHRA_042), _open_opp()), 3)
	assert_bool(_enter_hint(three)).is_true()


func test_042_hint_counts_rank_one_strategies_only() -> void:
	var bot := _with_discard(_make_bot(_bot_opts(MOTHRA_042), _open_opp()), 2)
	_me(bot).discard_pile.append(Cards.strategy(2, "RANK-2-STR"))
	_me(bot).discard_pile.append(Cards.battle(1, 1000, "RANK-1-BTL"))
	assert_bool(_enter_hint(bot)).is_false()


func test_034_hint_needs_a_strategy_card_in_hand_to_discard() -> void:
	# "You may discard 1 strategy card from your hand. If you do, reduce...".
	var opts := _bot_opts(JET_JAGUAR_034)
	opts["hand"] = [Real.instance(JET_JAGUAR_034), Cards.battle(1, 1000, "HAND-BTL")]
	assert_bool(_enter_hint(_make_bot(opts, _open_opp()))).is_false()
	opts = _bot_opts(JET_JAGUAR_034)
	assert_bool(_enter_hint(_make_bot(opts, _open_opp()))).is_true()


func test_061_hint_keeps_its_five_rage_condition() -> void:
	# "If your opponent has 5 or more <Rage>, reduce their <Rage> by 3." The
	# floor (3) never holds 5 Rage, so only prevention can stop it at 5.
	assert_bool(_enter_hint(_bot_for(SCALE_ATTACK_061, _open_opp(4)))).is_false()
	assert_bool(_enter_hint(_bot_for(SCALE_ATTACK_061, _open_opp(5)))).is_true()
	assert_bool(_enter_hint(_bot_for(SCALE_ATTACK_061, _floor_opp(5)))).is_true()
	assert_bool(_enter_hint(_bot_for(SCALE_ATTACK_061, _guard_opp(5)))).is_false()


# --- EBP05-035 Super X3: counter-phase -3 ------------------------------------


func _super_x3_bot(opponent_opts: Dictionary) -> BotPlayer:
	var bot := _make_bot({"monster_zone": 2, "zone_cards": {3: Real.instance(SUPER_X3_035)}}, opponent_opts)
	_me(bot).add_card_under_zone(3, Cards.battle(1, 1000, "UNDER"))
	return bot


func _phase_start_hint(bot: BotPlayer) -> bool:
	var effect := bot.effect_handler.get_effect(_me(bot).get_zone_top_card(3))
	return effect.bot_can_fulfill_on_phase_start(_me(bot), _opp(bot), bot.effect_handler)


## The bot's answer to -035's own yes/no while its ability resolves for it.
func _answer_035(bot: BotPlayer) -> int:
	var out := {"pick": -1}
	await bot.effect_handler.check_timing.run_effect(1, _me(bot).get_zone_top_card(3),
		func() -> void: out["pick"] = bot._score_choice_options(YES_NO, tr(PROMPT_035)))
	return out["pick"]


func test_035_phase_start_hint_reads_what_the_decrease_can_take() -> void:
	# "At the beginning of your counter phase": our turn, so the floor and
	# prevention are on.
	assert_bool(_phase_start_hint(_super_x3_bot(_open_opp()))).is_true()
	assert_bool(_phase_start_hint(_super_x3_bot(_floor_opp(4)))).is_true()
	assert_bool(_phase_start_hint(_super_x3_bot(_floor_opp(3)))).is_false()
	assert_bool(_phase_start_hint(_super_x3_bot(_guard_opp()))).is_false()


func test_035_spends_its_under_cards_only_where_the_decrease_takes_rage() -> void:
	assert_int(await _answer_035(_super_x3_bot(_open_opp()))).is_equal(0)
	assert_int(await _answer_035(_super_x3_bot(_floor_opp(4)))).is_equal(0)
	assert_int(await _answer_035(_super_x3_bot(_floor_opp(3)))).is_equal(1)
	assert_int(await _answer_035(_super_x3_bot(_guard_opp()))).is_equal(1)
	assert_int(await _answer_035(_super_x3_bot(_open_opp(0)))).is_equal(1)
