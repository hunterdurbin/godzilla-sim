extends GdUnitTestSuite

## Bot hints of the opponent-Rage reducers that resolve on their owner's turn
## (hunterdurbin/godzilla-sim-issue-tracker#110): each answers through
## CardEffect.opponent_rage_reducible_now — the cap RageMover.decrease
## applies — and keeps its card's own condition or cost. On the bot's turn the
## opponent's <Opponent's Turn> Rage floor (EBP05-005 <Dominate>, 3) and
## reduction prevention (EBP03-004 <Awakening4>) are active: a hint that read
## has_rage() said "yes" to a play whose reduction does nothing.

const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Boards := preload("res://tests/fixtures/bot_rage_boards.gd")

const SCALE_ATTACK_061 := "EBP01-061" # strategy: opponent at 5+ Rage → -3
const JET_JAGUAR_034 := "EBP03-034" # <Enter> discard a strategy: opponent Rage -1
const MOTHRA_042 := "EBP04-042" # <Enter> 3 rank 1 strategies in discard: -1
const SUPER_X3_035 := "EBP05-035" # own counter start: under-cards away → -3
const GODZILLA_ESD03_006 := "ESD03-006" # <Enter> opponent's rank I monster: -1
const LAND_MOGUERA_046 := "EBP03-046" # <Awakening4> <Enter> Star Falcon: destroy a strategy or -1
const SUPER_X_ESD02_009 := "ESD02-009" # <Awakening4> <Enter> in zone 8: -1
const BATTRA_050 := "EBP04-050" # own invasion, zone 8: draw 1 / discard 1, or discard 1: -1
const MEGANULA_045 := "EBP01-045" # <Enter> its column, 2+ other battle cards: -1
const KAIZER_033 := "EBP04-033" # <Enter> 3+ colors among discard battle cards: -1
const GIGAN_042 := "EBP02-042" # <Enter> discard a King Ghidorah / Megalon card: -2
const GODZILLA_041 := "EBP03-041" # <Enter> its column, own Rage 2+: -2
const GODZILLA_007 := "EBP01-007" # own invasion crushes its own battle card: -2
const GIGAN_044 := "EBP02-044" # own invasion, opponent in zones 6–8: -2
const DRAGON_KING_029 := "EBP03-029" # own invasion, 7+ under it: destroy all, both discard to 2, or both Rage -2
const KIRYU_073 := "EBP01-073" # own invasion, a discard monster under it: set to 0
const EBIRAH_049 := "EBP04-049" # own counter start, rank 8+ battle card, top card not blue: -2
const JET_JAGUAR_064 := "EBP04-064" # own counter start, 10+ green in discard: destroy itself → -3
const PROMPT_035 := "STR_EFF_EBP05_035_CONFIRM"
const YES_NO: Array[String] = ["Yes", "No"]

## Own-turn -1 (or more) reducers whose hint has no condition beyond the
## board _bot_opts sets up.
const ENTER_REDUCERS: Array[String] = [
	"EBP01-024", # Minilla(2004): -1
	"EBP01-013", # Fest Godzilla: 4+ battle cards → -1
	"EBP01-042", # Godzilla(2000): 5+ monsters in discard → discard 1: -1
	"EBP01-045", # Meganula: 2+ other battle cards → -1
	"EBP02-075", # Chibi Mothra: Chibi Mechagodzilla in zones → -1
	"EBP03-026", # Mothra(imago)(2001): 2 discard monsters under it → -1
	"EBP03-048", # Mechagodzilla(1993): 2+ other battle cards → -1
	"EBP03-079", # Godzilla Captured!: set to 0
	"EBP04-033", # Kaizer Ghidorah: -1
	"EBP05-009", # Godzilla(1995) R3: zones 1–5 → -1
	"EBP05-010", # Godzilla(1995) R4: even zone → -1 per blue battle card
	"EBP05-032", # Rodan(1993): offspring battle card → -1
	"ESD01-011", # Godzilla(2023) B5: own Rage 2+ → -1
	"ESD04-004", # Destoroyah Perfect Form: discard a strategy → -1
	"EBP02-T01", # Conductorless Train Bombers: -1
	JET_JAGUAR_034,
	MOTHRA_042,
	GIGAN_042,
	GODZILLA_041,
]


func _me(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[1]


func _opp(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[0]


## A bot board that meets every listed card's own condition: monster in zone
## 2 (even, zones 1–5, dominated by the floor's zone 3), Rage 2, four blue
## battle cards (one an offspring, one named "Chibi Mechagodzilla"), a
## strategy card and a Megalon card in hand, and in the discard pile what
## _with_discard adds.
func _bot_opts(card_id: String) -> Dictionary:
	var offspring := _blue_battle("OFFSPRING")
	offspring["traits"] = [CardUtils.GODZILLA_OFFSPRING_TRAITS[0]]
	var chibi := _blue_battle("CHIBI")
	chibi["name"] = "Chibi Mechagodzilla"
	return {"monster_zone": 2, "rage": 2,
		"hand": [Real.instance(card_id), Cards.strategy(2, "HAND-STR"),
			Cards.battle(3, 3000, "HAND-MEGALON", [CardEnums.CardTrait.MEGALON])],
		"zone_cards": {2: _blue_battle("B1"), 3: _blue_battle("B2"), 4: offspring, 5: chibi}}


func _blue_battle(id: String) -> Dictionary:
	var card := Cards.battle(2, 3000, id)
	card["colors"] = [CardEnums.CardColor.BLUE]
	return card


## Battle cards of `count` different colors for a discard pile.
func _color_battles(count: int) -> Array[Dictionary]:
	var colors: Array[CardEnums.CardColor] = [CardEnums.CardColor.RED, CardEnums.CardColor.BLUE, CardEnums.CardColor.GREEN]
	var cards: Array[Dictionary] = []
	for i in range(count):
		var card := Cards.battle(2, 2000, "DISCARD-BTL-%d" % i)
		card["colors"] = [colors[i]]
		cards.append(card)
	return cards


## 5 monsters, battle cards of 3 colors and `rank_one_strategies` rank 1
## strategies in the bot's discard pile.
func _with_discard(bot: BotPlayer, rank_one_strategies: int) -> BotPlayer:
	_me(bot).discard_pile.append_array(_color_battles(3))
	for i in range(5):
		_me(bot).discard_pile.append(Cards.monster(1, 5000, [], "DISCARD-MON-%d" % i))
	for i in range(rank_one_strategies):
		_me(bot).discard_pile.append(Cards.strategy(1, "DISCARD-STR-%d" % i))
	return bot


func _open_opp(rage: int = 4) -> Dictionary:
	return {"current_monster": Cards.monster(1), "monster_zone": 3, "rage": rage}


func _bot_for(card_id: String, opponent_opts: Dictionary) -> BotPlayer:
	return _with_discard(Boards.make_bot(_bot_opts(card_id), opponent_opts), 3)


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
		assert_bool(_enter_hint(_bot_for(card_id, Boards.floor_opp(4)))).override_failure_message(
				_fail(card_id, "floor at 4")).is_true()


func test_enter_hints_fail_while_a_rage_floor_holds() -> void:
	for card_id: String in ENTER_REDUCERS:
		assert_bool(_enter_hint(_bot_for(card_id, Boards.floor_opp(3)))).override_failure_message(
				_fail(card_id, "floor at 3")).is_false()


func test_enter_hints_fail_while_ebp03_004_prevents_the_reduction() -> void:
	for card_id: String in ENTER_REDUCERS:
		assert_bool(_enter_hint(_bot_for(card_id, Boards.guard_opp()))).override_failure_message(
				_fail(card_id, "prevented")).is_false()


func test_enter_hints_fail_with_no_rage_to_take() -> void:
	for card_id: String in ENTER_REDUCERS:
		assert_bool(_enter_hint(_bot_for(card_id, _open_opp(0)))).override_failure_message(
				_fail(card_id, "Rage 0")).is_false()


func test_enter_hints_without_a_handler_read_the_printed_rage() -> void:
	for card_id: String in ENTER_REDUCERS:
		assert_bool(_enter_hint(_bot_for(card_id, Boards.floor_opp(3)), false)).override_failure_message(
				_fail(card_id, "no handler, Rage 3")).is_true()
		assert_bool(_enter_hint(_bot_for(card_id, _open_opp(0)), false)).override_failure_message(
				_fail(card_id, "no handler, Rage 0")).is_false()


func test_042_hint_needs_three_rank_one_strategies_in_the_discard_pile() -> void:
	# "If you have 3 or more rank 1 strategy cards in your discard pile".
	var two := _with_discard(Boards.make_bot(_bot_opts(MOTHRA_042), _open_opp()), 2)
	assert_bool(_enter_hint(two)).is_false()
	var three := _with_discard(Boards.make_bot(_bot_opts(MOTHRA_042), _open_opp()), 3)
	assert_bool(_enter_hint(three)).is_true()


func test_042_hint_counts_rank_one_strategies_only() -> void:
	var bot := _with_discard(Boards.make_bot(_bot_opts(MOTHRA_042), _open_opp()), 2)
	_me(bot).discard_pile.append(Cards.strategy(2, "RANK-2-STR"))
	_me(bot).discard_pile.append(Cards.battle(1, 1000, "RANK-1-BTL"))
	assert_bool(_enter_hint(bot)).is_false()


func test_034_hint_needs_a_strategy_card_in_hand_to_discard() -> void:
	# "You may discard 1 strategy card from your hand. If you do, reduce...".
	var opts := _bot_opts(JET_JAGUAR_034)
	opts["hand"] = [Real.instance(JET_JAGUAR_034), Cards.battle(1, 1000, "HAND-BTL")]
	assert_bool(_enter_hint(Boards.make_bot(opts, _open_opp()))).is_false()
	opts = _bot_opts(JET_JAGUAR_034)
	assert_bool(_enter_hint(Boards.make_bot(opts, _open_opp()))).is_true()


func test_061_hint_keeps_its_five_rage_condition() -> void:
	# "If your opponent has 5 or more <Rage>, reduce their <Rage> by 3." The
	# floor (3) never holds 5 Rage, so only prevention can stop it at 5.
	assert_bool(_enter_hint(_bot_for(SCALE_ATTACK_061, _open_opp(4)))).is_false()
	assert_bool(_enter_hint(_bot_for(SCALE_ATTACK_061, _open_opp(5)))).is_true()
	assert_bool(_enter_hint(_bot_for(SCALE_ATTACK_061, Boards.floor_opp(5)))).is_true()
	assert_bool(_enter_hint(_bot_for(SCALE_ATTACK_061, Boards.guard_opp(5)))).is_false()


func test_033_hint_needs_three_colors_among_discarded_battle_cards() -> void:
	# "If there are 3 or more different colors among battle cards in your
	# discard pile".
	var bot := Boards.make_bot(_bot_opts(KAIZER_033), _open_opp())
	_me(bot).discard_pile.append_array(_color_battles(2))
	# A strategy or monster card's color does not count.
	var green := Cards.strategy(1, "GREEN-STR")
	green["colors"] = [CardEnums.CardColor.GREEN]
	_me(bot).discard_pile.append(green)
	assert_bool(_enter_hint(bot)).is_false()
	_me(bot).discard_pile.append(_color_battles(3)[2])
	assert_bool(_enter_hint(bot)).is_true()


func test_042_gigan_hint_needs_a_card_it_can_discard() -> void:
	# "You may discard a card with <《King Ghidorah》> or <《Megalon》> from
	# your hand to reduce your opponent's <Rage> by 2."
	var opts := _bot_opts(GIGAN_042)
	opts["hand"] = [Real.instance(GIGAN_042), Cards.battle(1, 1000, "HAND-BTL")]
	_assert_042_hint_with_cost(opts, [], false)
	_assert_042_hint_with_cost(opts, [CardEnums.CardTrait.KING_GHIDORAH], true)
	_assert_042_hint_with_cost(opts, [CardEnums.CardTrait.MEGALON], true)


func _assert_042_hint_with_cost(opts: Dictionary, traits: Array, expected: bool) -> void:
	opts["hand"][1] = Cards.battle(1, 1000, "HAND-BTL", traits)
	assert_bool(_enter_hint(Boards.make_bot(opts, _open_opp()))).is_equal(expected)


func test_041_hint_needs_two_own_rage() -> void:
	# "and your monster card has 2 or more <Rage>".
	var opts := _bot_opts(GODZILLA_041)
	opts["rage"] = 1
	assert_bool(_enter_hint(Boards.make_bot(opts, _open_opp()))).is_false()
	opts["rage"] = 2
	assert_bool(_enter_hint(Boards.make_bot(opts, _open_opp()))).is_true()


func test_045_hint_needs_two_other_battle_cards() -> void:
	# The Japanese text counts other cards: "あなたのエリアに他の交戦カードが
	# ２枚以上いるなら". Q173: "It refers to “other battle cards” excluding
	# this card."
	var opts := _bot_opts(MEGANULA_045)
	opts["zone_cards"] = {3: _blue_battle("B1")}
	assert_bool(_enter_hint(Boards.make_bot(opts, _open_opp()))).is_false()
	opts["zone_cards"] = {3: _blue_battle("B1"), 4: _blue_battle("B2")}
	assert_bool(_enter_hint(Boards.make_bot(opts, _open_opp()))).is_true()


func test_column_reducer_hints_need_a_zone_facing_the_opponents_monster() -> void:
	# "in the same column as your opponent's monster card": the opponent's
	# zone 4 faces our zone 2 alone, their zone 2 our zones 4 and 7.
	for card_id: String in [GODZILLA_041, MEGANULA_045]:
		for entry: Array in [[2, 4, false], [3, 4, true], [4, 2, true], [7, 2, true]]:
			var opts := _bot_opts(card_id)
			opts["monster_zone"] = entry[0]
			opts["zone_cards"] = {0: _blue_battle("B1"), 4: _blue_battle("B2")}
			var opponent_opts := _open_opp()
			opponent_opts["monster_zone"] = entry[1]
			assert_bool(_enter_hint(Boards.make_bot(opts, opponent_opts))).override_failure_message(
					_fail(card_id, "own zone %d, opponent zone %d" % [entry[0], entry[1]])).is_equal(entry[2])


func test_column_reducer_hints_fail_while_the_facing_zones_are_blocked() -> void:
	# EBP02-055 with 3 Crystals: "your opponent cannot play battle cards in
	# zones in the same column as this card."
	for card_id: String in [GODZILLA_041, MEGANULA_045]:
		var opts := _bot_opts(card_id)
		opts["monster_zone"] = 1
		opts["zone_cards"] = {3: _blue_battle("B1"), 4: _blue_battle("B2")}
		var bot := Boards.make_bot(opts, {"current_monster": Real.instance("EBP02-055"), "monster_zone": 4,
			"rage": 4, "zone_cards": {5: Real.instance("EBP02-T03", 0), 6: Real.instance("EBP02-T03", 1),
				7: Real.instance("EBP02-T03", 2)}})
		assert_array(bot.effect_handler.legal_play_zones(1, {})).not_contains([1])
		assert_bool(_enter_hint(bot)).override_failure_message(_fail(card_id, "blocked")).is_false()


# --- ESD03-006: the opponent's rank I monster --------------------------------


## A rank I opponent monster with the floor's or the guard's ability: a
## hand-built card carrying the real effect script (no printed rank I monster
## has either).
func _rank_one_with(card_id: String) -> Dictionary:
	var monster := Cards.monster(1, 5000, [], "RANK-I-" + card_id)
	monster["effect_script"] = Real.instance(card_id)["effect_script"]
	return monster


func test_esd03_006_hint_needs_a_rank_one_monster_whose_rage_it_can_take() -> void:
	# "Reduce your opponent's rank I monster card's <Rage> by 1."
	assert_bool(_enter_hint(_bot_for(GODZILLA_ESD03_006, _open_opp()))).is_true()
	var rank_two := _open_opp()
	rank_two["current_monster"] = Cards.monster(2)
	assert_bool(_enter_hint(_bot_for(GODZILLA_ESD03_006, rank_two))).is_false()
	var floor_monster := _rank_one_with(Boards.GODZILLA_005)
	assert_bool(_enter_hint(_bot_for(GODZILLA_ESD03_006, Boards.floor_opp(3, floor_monster)))).is_false()
	assert_bool(_enter_hint(_bot_for(GODZILLA_ESD03_006, Boards.floor_opp(4, floor_monster)))).is_true()
	var guard_monster := _rank_one_with(Boards.RAGE_GUARD_004)
	assert_bool(_enter_hint(_bot_for(GODZILLA_ESD03_006, Boards.guard_opp(4, guard_monster)))).is_false()


# --- <Awakening4> reducers: the bot's monster in zone 4 -----------------------


## The bot's monster in zone 4 (<Awakening4>), Star Falcon in zone 1; the
## opponent's monster moved to zone 4 so EBP05-005 still dominates it.
func _awakened_bot(card_id: String, opponent_opts: Dictionary) -> BotPlayer:
	var star_falcon := Cards.battle(3, 3000, "STAR-FALCON")
	star_falcon["name"] = "Star Falcon"
	var opts := opponent_opts.duplicate()
	opts["monster_zone"] = 4
	return Boards.make_bot({"monster_zone": 4, "hand": [Real.instance(card_id)],
		"zone_cards": {0: star_falcon}}, opts)


func test_awakening_reducer_hints_read_what_the_reduction_can_take() -> void:
	for card_id: String in [LAND_MOGUERA_046, SUPER_X_ESD02_009]:
		assert_bool(_enter_hint(_awakened_bot(card_id, _open_opp()))).override_failure_message(
				_fail(card_id, "open")).is_true()
		assert_bool(_enter_hint(_awakened_bot(card_id, Boards.floor_opp(4)))).override_failure_message(
				_fail(card_id, "floor at 4")).is_true()
		assert_bool(_enter_hint(_awakened_bot(card_id, Boards.floor_opp(3)))).override_failure_message(
				_fail(card_id, "floor at 3")).is_false()
		assert_bool(_enter_hint(_awakened_bot(card_id, Boards.guard_opp()))).override_failure_message(
				_fail(card_id, "prevented")).is_false()
		var asleep := _awakened_bot(card_id, _open_opp())
		_me(asleep).monster_zone = 3
		assert_bool(_enter_hint(asleep)).override_failure_message(_fail(card_id, "zone 3")).is_false()


func test_046_hint_holds_with_a_strategy_to_destroy_while_the_rage_cannot_drop() -> void:
	# "choose one: <Destroy> 1 of your opponent's strategy cards / Reduce your
	# opponent's <Rage> by 1."
	var bot := _awakened_bot(LAND_MOGUERA_046, Boards.guard_opp())
	_opp(bot).place_strategy(0, Cards.strategy(1, "OPP-STR"), 1)
	assert_bool(_enter_hint(bot)).is_true()


func test_046_hint_needs_star_falcon() -> void:
	var bot := _awakened_bot(LAND_MOGUERA_046, _open_opp())
	_me(bot).clear_zone(0)
	assert_bool(_enter_hint(bot)).is_false()


# --- Choose-one answers: the option that does something ----------------------


## A Rage that outscores destroying a strategy card in the bot's generic
## option scorer, so an answer of "destroy" is the card's own.
const TEMPTING_RAGE := 20


## The bot's answer to `card_id`'s choose-one prompt while the ability
## resolves for it; `facts`: what each option does.
func _answer_choice(bot: BotPlayer, card_id: String, options: Array[String], prompt: String, facts: Array[Dictionary]) -> int:
	var out := {"pick": -1}
	bot.effect_handler.choice_option_facts = facts
	await bot.effect_handler.check_timing.run_effect(1, Real.instance(card_id),
		func() -> void: out["pick"] = bot._score_choice_options(options, prompt))
	return out["pick"]


func _answer_046(opponent_opts: Dictionary, with_strategy: bool = true) -> int:
	var bot := _awakened_bot(LAND_MOGUERA_046, opponent_opts)
	var options: Array[String] = [tr("STR_EFF_EBP03_046_CHOICE_B")]
	var facts: Array[Dictionary] = [{"reduces_opponent_rage": 1}]
	if with_strategy:
		_opp(bot).place_strategy(0, Cards.strategy(1, "OPP-STR"), 1)
		options.push_front(tr("STR_EFF_EBP03_046_CHOICE_A"))
		facts.push_front({"destroys_strategies": 1})
	return await _answer_choice(bot, LAND_MOGUERA_046, options, tr("STR_EFF_CHOOSE_EFFECT"), facts)


func test_046_destroys_the_strategy_card_while_the_rage_cannot_drop() -> void:
	assert_int(await _answer_046(Boards.guard_opp(TEMPTING_RAGE))).is_equal(0)
	assert_int(await _answer_046(Boards.floor_opp(3))).is_equal(0)


func test_046_leaves_the_choice_to_the_scorer_while_the_rage_can_drop() -> void:
	assert_int(await _answer_046(_open_opp(TEMPTING_RAGE))).is_equal(1)
	assert_int(await _answer_046(Boards.floor_opp(TEMPTING_RAGE))).is_equal(1)
	assert_int(await _answer_046(_open_opp(1))).is_equal(0)


func test_046_answers_a_prompt_with_the_rage_option_alone() -> void:
	assert_int(await _answer_046(Boards.guard_opp(), false)).is_equal(0)


func test_046_still_offers_both_options_while_the_rage_cannot_drop() -> void:
	# The hint is the bot's only: what the card offers does not change.
	var card := Real.instance(LAND_MOGUERA_046)
	var star_falcon := Cards.battle(3, 3000, "STAR-FALCON")
	star_falcon["name"] = "Star Falcon"
	var bot := Boards.make_bot({"monster_zone": 4, "zone_cards": {0: star_falcon, 5: card}}, Boards.guard_opp())
	_opp(bot).place_strategy(0, Cards.strategy(1, "OPP-STR"), 1)
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]}
	var handler: EffectHandler = States.make_session(bot.game_state, input)["effect_handler"]
	handler.dispatcher.trigger_enter(1, card)
	await handler.check_timing.resolve()
	var prompts := input.calls.filter(func(entry: Dictionary) -> bool: return entry["kind"] == "choose_option")
	assert_int(prompts.size()).is_equal(1)
	assert_array(prompts[0]["options"] if prompts.size() == 1 else []).is_equal(
			[tr("STR_EFF_EBP03_046_CHOICE_A"), tr("STR_EFF_EBP03_046_CHOICE_B")])


func _answer_050(opponent_opts: Dictionary) -> int:
	var bot := Boards.make_bot({"monster_zone": 2, "zone_cards": {7: Real.instance(BATTRA_050)},
		"hand": [Cards.battle(1, 1000, "HAND-BTL")]}, opponent_opts)
	var options: Array[String] = [tr("STR_EFF_EBP04_050_CHOICE_A"), tr("STR_EFF_EBP04_050_CHOICE_B")]
	return await _answer_choice(bot, BATTRA_050, options, tr("STR_EFF_CHOOSE_ONE"),
			[{}, {"reduces_opponent_rage": 1}])


func test_050_draws_instead_of_discarding_for_a_reduction_that_takes_nothing() -> void:
	# "choose one: Draw 1 card, then discard 1 card. / Discard 1 card from your
	# hand. If you do, reduce your opponent's <Rage> by 1."
	assert_int(await _answer_050(Boards.floor_opp(3))).is_equal(0)
	assert_int(await _answer_050(Boards.guard_opp())).is_equal(0)
	assert_int(await _answer_050(_open_opp(0))).is_equal(0)


func test_050_leaves_the_choice_to_the_scorer_while_the_rage_can_drop() -> void:
	assert_int(await _answer_050(_open_opp())).is_equal(1)
	assert_int(await _answer_050(Boards.floor_opp(4))).is_equal(1)


## The bot's EBP03-029 with `own` and `theirs` battle cards in the zones and
## `own_hand` and `opponent_hand` cards in the hands.
func _bot_029(opponent_opts: Dictionary, own: int, theirs: int, own_hand: int, opponent_hand: int) -> BotPlayer:
	var opts := opponent_opts.duplicate()
	opts["zone_cards"] = _battle_zones(theirs, "THEIRS")
	opts["hand"] = _battle_hand(opponent_hand, "OPP-HAND")
	return Boards.make_bot({"current_monster": Real.instance(DRAGON_KING_029), "monster_zone": 2,
		"zone_cards": _battle_zones(own, "OWN"), "hand": _battle_hand(own_hand, "OWN-HAND")}, opts)


func _answer_029(opponent_opts: Dictionary, own: int, theirs: int, own_hand: int, opponent_hand: int) -> int:
	var options: Array[String] = [tr("STR_EFF_EBP03_029_CHOICE_A"), tr("STR_EFF_EBP03_029_CHOICE_B"),
		tr("STR_EFF_EBP03_029_CHOICE_C")]
	return await _answer_choice(_bot_029(opponent_opts, own, theirs, own_hand, opponent_hand),
		DRAGON_KING_029, options, tr("STR_EFF_CHOOSE_ONE"),
		[{"destroys_all": true}, {}, {"reduces_opponent_rage": 2}])


func _battle_hand(count: int, id: String) -> Array[Dictionary]:
	var hand: Array[Dictionary] = []
	for i in range(count):
		hand.append(Cards.battle(1, 1000, "%s-%d" % [id, i]))
	return hand


## `count` battle cards from zone 8 down, clear of the monsters in zones 2–4.
func _battle_zones(count: int, id: String) -> Dictionary:
	var zones := {}
	for i in range(count):
		zones[7 - i] = Cards.battle(2, 2000, "%s-%d" % [id, i])
	return zones


## Opponents whose Rage a reduction of the bot's cannot lower.
func _held_opponents() -> Array[Dictionary]:
	return [Boards.guard_opp(TEMPTING_RAGE), Boards.floor_opp(3), _open_opp(0)]


func _assert_029_answers(own: int, theirs: int, own_hand: int, opponent_hand: int, expected: int) -> void:
	for held: Dictionary in _held_opponents():
		assert_int(await _answer_029(held, own, theirs, own_hand, opponent_hand)).override_failure_message(
				"battle cards %d to %d, hands %d to %d, Rage %d" % [own, theirs, own_hand, opponent_hand, held["rage"]]
				).is_equal(expected)


func test_029_destroys_all_when_not_ahead_on_battle_cards() -> void:
	# "choose one: <Destroy> all battle cards of both players. / Each player
	# discards cards until they have 2 cards remaining in their hand. / Reduce
	# each player's monster card's <Rage> by 2."
	await _assert_029_answers(1, 2, 0, 5, 0)
	await _assert_029_answers(2, 2, 0, 5, 0)


func test_029_discards_to_two_when_the_opponent_loses_at_least_as_many_cards() -> void:
	await _assert_029_answers(2, 1, 0, 3, 1)
	await _assert_029_answers(2, 1, 3, 3, 1)
	await _assert_029_answers(2, 1, 5, 6, 1)


func test_029_discards_to_two_when_it_costs_the_bot_nothing() -> void:
	# Ahead on battle cards, and nothing in the bot's hand to discard.
	await _assert_029_answers(4, 0, 0, 2, 1)
	await _assert_029_answers(4, 0, 2, 2, 1)
	await _assert_029_answers(4, 0, 2, 0, 1)


func test_029_reduces_rage_rather_than_lose_more_than_the_opponent() -> void:
	# Ahead on battle cards, and more to discard than the opponent.
	await _assert_029_answers(4, 0, 3, 2, 2)
	await _assert_029_answers(2, 1, 8, 3, 2)
	await _assert_029_answers(2, 1, 4, 3, 2)


func test_029_leaves_the_choice_to_the_scorer_while_the_rage_can_drop() -> void:
	assert_int(await _answer_029(_open_opp(TEMPTING_RAGE), 2, 1, 0, 3)).is_equal(2)
	assert_int(await _answer_029(_open_opp(1), 2, 1, 0, 3)).is_equal(0)


## Answers the bot's choices as the bot, everything else by default.
class BotChoiceInput extends ScriptedPlayerInput:
	var bot: BotPlayer
	var picks: Array[int] = []

	func choose_option(_player_id: int, options: Array[String], prompt: String) -> int:
		picks.append(bot._score_choice_options(options, prompt))
		return picks[-1]


## The bot invades with its EBP03-029 (7 cards under it), paying with a hand
## card, and answers the choice the effect asks: the options it picked.
func _invade_029(bot: BotPlayer) -> Array[int]:
	for i in range(7):
		_me(bot).monster_stack.append(Cards.monster(1, 4000, [], "UNDER-%d" % i))
	var input := BotChoiceInput.new()
	var session := States.make_session(bot.game_state, input)
	bot.effect_handler = session["effect_handler"]
	input.bot = bot
	await session["action_handler"].execute(CardEnums.ActionType.INVADE, {"hand_index": 0}, bot.game_state)
	await bot.effect_handler.check_timing.resolve()
	input.bot = null
	return input.picks


func test_029_counts_the_hands_after_the_invasion_cost_is_paid() -> void:
	# 4 cards to the opponent's 3; paying the cost leaves 3 to 3.
	var bot := _bot_029(_open_opp(0), 2, 1, 4, 3)
	assert_array(await _invade_029(bot)).is_equal([1])
	assert_int(_me(bot).hand.size()).is_equal(2)
	assert_int(_opp(bot).hand.size()).is_equal(2)


func test_029_scores_the_effects_own_options_only_while_the_rage_can_drop() -> void:
	# Ahead 2 to 1 with nobody to discard: held Rage takes the discard, which
	# the scorer would value below destroying all; Rage that can drop is the
	# scorer's (1 Rage: destroy all; much Rage: the Rage option).
	assert_array(await _invade_029(_bot_029(_open_opp(0), 2, 1, 1, 2))).is_equal([1])
	assert_array(await _invade_029(_bot_029(_open_opp(1), 2, 1, 1, 2))).is_equal([0])
	assert_array(await _invade_029(_bot_029(_open_opp(TEMPTING_RAGE), 2, 1, 1, 2))).is_equal([2])


# --- EBP05-035 Super X3: counter-phase -3 ------------------------------------


func _super_x3_bot(opponent_opts: Dictionary) -> BotPlayer:
	var bot := Boards.make_bot({"monster_zone": 2, "zone_cards": {3: Real.instance(SUPER_X3_035)}}, opponent_opts)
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
	assert_bool(_phase_start_hint(_super_x3_bot(Boards.floor_opp(4)))).is_true()
	assert_bool(_phase_start_hint(_super_x3_bot(Boards.floor_opp(3)))).is_false()
	assert_bool(_phase_start_hint(_super_x3_bot(Boards.guard_opp()))).is_false()


func test_035_spends_its_under_cards_only_where_the_decrease_takes_rage() -> void:
	assert_int(await _answer_035(_super_x3_bot(_open_opp()))).is_equal(0)
	assert_int(await _answer_035(_super_x3_bot(Boards.floor_opp(4)))).is_equal(0)
	assert_int(await _answer_035(_super_x3_bot(Boards.floor_opp(3)))).is_equal(1)
	assert_int(await _answer_035(_super_x3_bot(Boards.guard_opp()))).is_equal(1)
	assert_int(await _answer_035(_super_x3_bot(_open_opp(0)))).is_equal(1)


# --- <When Invading> reducers ------------------------------------------------


func _invading_hint(bot: BotPlayer) -> bool:
	var effect := bot.effect_handler.get_effect(_me(bot).current_monster)
	return effect.bot_can_fulfill_on_when_invading(_me(bot), _opp(bot), bot.effect_handler)


## The bot's Godzilla(1975) in zone 2 with a battle card in 0-indexed
## `crush_zone` and an Invade `icon` card in hand.
func _godzilla_1975_bot(opponent_opts: Dictionary, crush_zone: int = 2, icon: int = 1) -> BotPlayer:
	return Boards.make_bot({"current_monster": Real.instance(GODZILLA_007), "monster_zone": 2,
		"zone_cards": {crush_zone: Cards.battle(1, 1000, "CRUSHED")},
		"hand": [Cards.battle(1, 1000, "COST", [], icon)]}, opponent_opts)


func test_007_hint_reads_what_the_reduction_can_take() -> void:
	assert_bool(_invading_hint(_godzilla_1975_bot(_open_opp()))).is_true()
	assert_bool(_invading_hint(_godzilla_1975_bot(Boards.floor_opp(4)))).is_true()
	assert_bool(_invading_hint(_godzilla_1975_bot(Boards.floor_opp(3)))).is_false()
	assert_bool(_invading_hint(_godzilla_1975_bot(Boards.guard_opp()))).is_false()
	assert_bool(_invading_hint(_godzilla_1975_bot(_open_opp(0)))).is_false()


func test_007_hint_needs_an_own_battle_card_the_invasion_crushes() -> void:
	# "When this card <Destroy> your battle cards": one in a zone it steps into.
	assert_bool(_invading_hint(_godzilla_1975_bot(_open_opp(), 0))).is_false()
	assert_bool(_invading_hint(_godzilla_1975_bot(_open_opp(), 4, 2))).is_false()
	# Two zones ahead: only an Invade 2 cost gets there.
	assert_bool(_invading_hint(_godzilla_1975_bot(_open_opp(), 3, 1))).is_false()
	assert_bool(_invading_hint(_godzilla_1975_bot(_open_opp(), 3, 2))).is_true()


func test_007_hint_holds_no_crush_past_zone_8() -> void:
	var bot := _godzilla_1975_bot(_open_opp(), 6, 2)
	_me(bot).monster_zone = 8
	assert_bool(_invading_hint(bot)).is_false()


func _modified_gigan_bot(opponent_opts: Dictionary, opponent_zone: int) -> BotPlayer:
	var opts := opponent_opts.duplicate()
	opts["monster_zone"] = opponent_zone
	return Boards.make_bot({"current_monster": Real.instance(GIGAN_044), "monster_zone": 2}, opts)


func test_044_hint_needs_the_opponent_in_zones_6_to_8_and_rage_to_take() -> void:
	# "If your opponent's monster card is in zones 6–8, reduce their <Rage> by 2."
	assert_bool(_invading_hint(_modified_gigan_bot(_open_opp(), 5))).is_false()
	assert_bool(_invading_hint(_modified_gigan_bot(_open_opp(), 6))).is_true()
	assert_bool(_invading_hint(_modified_gigan_bot(Boards.floor_opp(4), 6))).is_true()
	assert_bool(_invading_hint(_modified_gigan_bot(Boards.floor_opp(3), 6))).is_false()
	assert_bool(_invading_hint(_modified_gigan_bot(Boards.guard_opp(), 6))).is_false()


# --- "When your monster card invades" watchers --------------------------------


func _watcher_bot(card_id: String, opponent_opts: Dictionary) -> BotPlayer:
	return Boards.make_bot({"monster_zone": 2, "hand": [Real.instance(card_id)]}, opponent_opts)


func _invasion_observed_hint(bot: BotPlayer) -> bool:
	var effect := bot.effect_handler.get_effect(_me(bot).hand[0])
	return effect.bot_can_fulfill_on_invasion_observed(_me(bot), _opp(bot), bot.effect_handler)


func test_073_hint_needs_a_discarded_monster_and_rage_to_take() -> void:
	# "you may place 1 monster card from your discard pile under this card to
	# set your opponent's <Rage> to 0."
	assert_bool(_invasion_observed_hint(_watcher_bot(KIRYU_073, _open_opp()))).is_false()
	for entry: Array in [[_open_opp(), true], [Boards.floor_opp(4), true], [Boards.floor_opp(3), false],
			[Boards.guard_opp(), false], [_open_opp(0), false]]:
		var bot := _with_discard(_watcher_bot(KIRYU_073, entry[0]), 0)
		assert_bool(_invasion_observed_hint(bot)).is_equal(entry[1])


func test_050_hint_holds_while_either_option_does_something() -> void:
	# "Draw 1 card, then discard 1 card." works with the Rage held.
	var bot := _watcher_bot(BATTRA_050, Boards.guard_opp())
	assert_bool(_invasion_observed_hint(bot)).is_false()
	_me(bot).main_deck.append(Cards.battle(1, 1000, "DECK-BTL"))
	assert_bool(_invasion_observed_hint(bot)).is_true()
	assert_bool(_invasion_observed_hint(_watcher_bot(BATTRA_050, _open_opp()))).is_true()


func test_a_false_invasion_watcher_hint_costs_the_play_the_unfulfilled_penalty() -> void:
	var open := _with_discard(_watcher_bot(KIRYU_073, _open_opp()), 0)
	var held := _with_discard(_watcher_bot(KIRYU_073, Boards.guard_opp()), 0)
	var card: Dictionary = _me(open).hand[0]
	assert_int(_trigger_penalty(open, card)).is_equal(0)
	assert_int(_trigger_penalty(held, card)).is_equal(held.config.unfulfilled_trigger_penalty)


func _trigger_penalty(bot: BotPlayer, card: Dictionary) -> int:
	return bot._scoring._unfulfilled_trigger_penalty(card, bot.effect_handler.get_effect(card), _me(bot), _opp(bot))


# --- Counter-phase start reducers ---------------------------------------------


func _counter_start_hint(bot: BotPlayer, with_handler: bool = true) -> bool:
	var effect := bot.effect_handler.get_effect(_me(bot).hand[0])
	return effect.bot_can_fulfill_on_phase_start(_me(bot), _opp(bot), bot.effect_handler if with_handler else null)


func _ebirah_bot(opponent_opts: Dictionary, own_rank: int = 8) -> BotPlayer:
	return Boards.make_bot({"monster_zone": 2, "hand": [Real.instance(EBIRAH_049)],
		"main_deck": [Cards.battle(1, 1000, "DECK-BTL")],
		"zone_cards": {3: Cards.battle(own_rank, 8000, "BIG")}}, opponent_opts)


func test_049_hint_needs_a_rank_8_battle_card_and_rage_to_take() -> void:
	# "if you have a rank 8 or higher battle card in your zones".
	assert_bool(_counter_start_hint(_ebirah_bot(_open_opp()))).is_true()
	assert_bool(_counter_start_hint(_ebirah_bot(_open_opp(), 7))).is_false()
	assert_bool(_counter_start_hint(_ebirah_bot(Boards.floor_opp(4)))).is_true()
	assert_bool(_counter_start_hint(_ebirah_bot(Boards.floor_opp(3)))).is_false()
	assert_bool(_counter_start_hint(_ebirah_bot(Boards.guard_opp()))).is_false()


func test_049_hint_needs_a_card_in_the_main_deck_to_reveal() -> void:
	# "reveal the top card of your deck": an empty deck is not reshuffled.
	var bot := _ebirah_bot(_open_opp())
	_me(bot).main_deck.clear()
	_me(bot).discard_pile.append(Cards.battle(1, 1000, "DISCARD-BTL"))
	assert_bool(_counter_start_hint(bot)).is_false()


func test_049_hint_without_a_handler_reads_printed_ranks() -> void:
	assert_bool(_counter_start_hint(_ebirah_bot(_open_opp()), false)).is_true()
	assert_bool(_counter_start_hint(_ebirah_bot(_open_opp(), 7), false)).is_false()


func _jet_jaguar_bot(opponent_opts: Dictionary, green_count: int = 10) -> BotPlayer:
	var bot := Boards.make_bot({"monster_zone": 2, "hand": [Real.instance(JET_JAGUAR_064)]}, opponent_opts)
	for i in range(green_count):
		var green := Cards.battle(1, 1000, "GREEN-%d" % i)
		green["colors"] = [CardEnums.CardColor.GREEN]
		_me(bot).discard_pile.append(green)
	return bot


func test_064_hint_needs_ten_green_battle_cards_and_rage_to_take() -> void:
	# "if you have 10 or more green battle cards in your discard pile".
	assert_bool(_counter_start_hint(_jet_jaguar_bot(_open_opp()))).is_true()
	assert_bool(_counter_start_hint(_jet_jaguar_bot(_open_opp(), 9))).is_false()
	assert_bool(_counter_start_hint(_jet_jaguar_bot(Boards.floor_opp(4)))).is_true()
	assert_bool(_counter_start_hint(_jet_jaguar_bot(Boards.floor_opp(3)))).is_false()
	assert_bool(_counter_start_hint(_jet_jaguar_bot(Boards.guard_opp()))).is_false()


func _answer_064(opponent_opts: Dictionary) -> int:
	var options: Array[String] = [tr("STR_EFF_EBP04_064_CHOICE"), tr("STR_EFF_BTN_SKIP")]
	return await _answer_choice(_jet_jaguar_bot(opponent_opts), JET_JAGUAR_064, options, tr("STR_EFF_EBP04_064_PROMPT"),
		[{"destroys_self": true, "reduces_opponent_rage": 3}, {}])


func test_064_keeps_the_card_while_the_rage_cannot_drop() -> void:
	# "you may <Destroy> this card. If you do, reduce your opponent's <Rage>
	# by 3."
	assert_int(await _answer_064(Boards.floor_opp(3))).is_equal(1)
	assert_int(await _answer_064(Boards.guard_opp())).is_equal(1)
	assert_int(await _answer_064(_open_opp(0))).is_equal(1)


func test_064_leaves_the_choice_to_the_scorer_while_the_rage_can_drop() -> void:
	assert_int(await _answer_064(_open_opp())).is_equal(0)
	assert_int(await _answer_064(Boards.floor_opp(4))).is_equal(0)
	# One Rage is not worth the card to the scorer.
	assert_int(await _answer_064(_open_opp(1))).is_equal(1)
