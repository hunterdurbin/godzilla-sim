extends GdUnitTestSuite

## The rank-up activation check (hunterdurbin/godzilla-sim-issue-tracker#109):
## BotScoring scores a rank-up candidate with the card-play penalty for each
## trigger that won't fire (_unfulfilled_trigger_penalty), and asks
## TriggerGate for its <Awakening N> / <Dominate> gates in the zone it ranks
## up in, so the monster's bot_can_fulfill_* hint carries no copy of them.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const GODZILLA_2001_R1 := "EBP03-001" # <Awakening4> end-phase advance (hint: not from zone 8, a rank 5+ card)
const GODZILLA_2001_R2 := "EBP03-002" # <Opponent's Turn> <Awakening4> / <Awakening8> counter-phase Rage
const GODZILLA_2001_R3 := "EBP03-003" # <Awakening8> counter-phase Rage + destroy (hint: a rank 5+ card)
const GODZILLA_2001_R3B := "EBP04-008" # <Awakening 8> counter-phase hand disruption, no hint
const GODZILLA_2016 := "EBP02-005" # <Your Turn> <Awakening6> on a Rage increase, no hint
const GODZILLA_EBP01_043 := "EBP01-043" # <Awakening4> on counter success (hint: 5 monsters in discard)
const DESTOROYAH_ESD04 := "ESD04-001" # <Dominate> end-phase take (hint: a battle card in hand)
const ANGUIRUS_2004 := "EBP04-040" # battle: <Awakening 6> <Enter>, no hint
const GODZILLA_2026_R3 := "ESD03-003" # <Opponent's Turn> <Dominate> counter-phase destroy, no hint
const PROBE := "res://tests/fixtures/effects/rankup_gate_probe.gd" # registered, no file


## Bot is player 1 (BotPlayer default); player 0 is the opponent.
func _make_bot(bot_opts: Dictionary, opponent_opts: Dictionary = {}, turn_player: int = 0) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	bot.game_state = States.make_state({"current_player_id": turn_player, "p0": opponent_opts, "p1": bot_opts})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	return bot


## A 3-seat All Together table; the bot is seat 1.
func _make_table_bot(seat_opts: Array[Dictionary]) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	bot.game_state = States.make_table(3, {"p0": seat_opts[0], "p1": seat_opts[1], "p2": seat_opts[2]})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	return bot


func _me(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[1]


func _opp(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[0]


func _rankup_score(bot: BotPlayer, monster: Dictionary) -> int:
	return bot._scoring._rankup_score(monster, _me(bot), _opp(bot))


func _penalty(bot: BotPlayer, monster: Dictionary) -> int:
	## What the activation check takes off `monster`'s rank-up score.
	var checked := _rankup_score(bot, monster)
	bot.config.use_activation_check = false
	var unchecked := _rankup_score(bot, monster)
	bot.config.use_activation_check = true
	return unchecked - checked


func _r5() -> Dictionary:
	return Cards.battle(5, 3000, "R5")


# --- The pick ---------------------------------------------------------------------


func test_rankup_picks_the_candidate_whose_ability_can_fire(zone: int, expected: int,
		_test_parameters := [[7, 1], [8, 0]]) -> void:
	# A vanilla twin of EBP04-008 (same rank and threat level, no effect):
	# the twin wins below zone 8, and the first candidate wins the tie at 8.
	var awakening := Real.instance(GODZILLA_2001_R3B)
	var twin := awakening.duplicate(true)
	twin.erase("effect_script")
	twin["id"] = "T-TWIN"
	var monsters: Array[Dictionary] = [awakening, twin]
	var bot := _make_bot({"monster_zone": zone, "monster_deck": monsters})
	var valid: Array[int] = [0, 1]
	assert_int(bot._score_rankup_candidates(monsters, valid)).is_equal(expected)


func test_rankup_without_the_activation_check_ignores_the_gate() -> void:
	var awakening := Real.instance(GODZILLA_2001_R3B)
	var twin := awakening.duplicate(true)
	twin.erase("effect_script")
	twin["id"] = "T-TWIN"
	var monsters: Array[Dictionary] = [awakening, twin]
	var bot := _make_bot({"monster_zone": 7, "monster_deck": monsters})
	bot.config.use_activation_check = false
	var valid: Array[int] = [0, 1]
	assert_int(bot._score_rankup_candidates(monsters, valid)).is_equal(0)


# --- Declared condition keywords, asked of TriggerGate ---------------------------


func test_awakening_penalty_below_the_declared_zone_only(card_id: String, zone: int, penalised: bool,
		_test_parameters := [
			[GODZILLA_2001_R3B, 7, true], [GODZILLA_2001_R3B, 8, false],
			[GODZILLA_2001_R3, 7, true], [GODZILLA_2001_R3, 8, false],
			[GODZILLA_2016, 5, true], [GODZILLA_2016, 6, false],
		]) -> void:
	var bot := _make_bot({"monster_zone": zone, "hand": [_r5()]})
	var expected: int = bot.config.unfulfilled_trigger_penalty if penalised else 0
	assert_int(_penalty(bot, Real.instance(card_id))).is_equal(expected)


func test_ebp03_002_either_ability_counts_in_either_turn(turn_player: int, zone: int, penalised: bool,
		_test_parameters := [[0, 3, true], [1, 3, true], [0, 4, false], [1, 4, false], [1, 8, false]]) -> void:
	# <Awakening4> on the opponent's turn, <Awakening8> on the bot's: the
	# opponent's counter phase comes whoever's turn it is now.
	var bot := _make_bot({"monster_zone": zone, "hand": [_r5()]}, {}, turn_player)
	var expected: int = bot.config.unfulfilled_trigger_penalty if penalised else 0
	assert_int(_penalty(bot, Real.instance(GODZILLA_2001_R2))).is_equal(expected)


func test_awakening_on_counter_success_reads_the_declared_zone(zone: int, penalised: bool,
		_test_parameters := [[3, true], [4, false]]) -> void:
	var bot := _make_bot({"monster_zone": zone})
	for i in range(5):
		_me(bot).discard_pile.append(Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "T-MON-%d" % i))
	var expected: int = bot.config.unfulfilled_trigger_penalty if penalised else 0
	assert_int(_penalty(bot, Real.instance(GODZILLA_EBP01_043))).is_equal(expected)


func test_dominate_reads_the_opponents_zone(opponent_zone: int, penalised: bool,
		_test_parameters := [[4, true], [3, false], [2, false]]) -> void:
	var bot := _make_bot({"monster_zone": 3, "hand": [_r5()]}, {"monster_zone": opponent_zone})
	var expected: int = bot.config.unfulfilled_trigger_penalty if penalised else 0
	assert_int(_penalty(bot, Real.instance(DESTOROYAH_ESD04))).is_equal(expected)


# --- The hint's own conditions still count ---------------------------------------


func test_hint_conditions_beyond_the_keyword_still_penalise() -> void:
	# EBP03-003 at zone 8: the gate passes, the hint wants a rank 5+ card.
	var bot := _make_bot({"monster_zone": 8, "hand": [Cards.battle(4, 3000, "R4")]})
	assert_int(_penalty(bot, Real.instance(GODZILLA_2001_R3))).is_equal(bot.config.unfulfilled_trigger_penalty)
	_me(bot).hand.append(_r5())
	assert_int(_penalty(bot, Real.instance(GODZILLA_2001_R3))).is_equal(0)


func test_ebp03_001_advance_fires_from_zone_4_to_7(zone: int, penalised: bool,
		_test_parameters := [[3, true], [4, false], [7, false], [8, true]]) -> void:
	# <Awakening4> is the gate's; from zone 8 there is nowhere to advance.
	var bot := _make_bot({"monster_zone": zone, "hand": [_r5()]})
	var card := Real.instance(GODZILLA_2001_R1)
	# The <Awakening6> threat level hint is a continuous ability's, not gated.
	var threat_penalty: int = bot.config.unfulfilled_trigger_penalty if zone < 6 else 0
	var expected: int = threat_penalty + (bot.config.unfulfilled_trigger_penalty if penalised else 0)
	assert_int(_penalty(bot, card)).is_equal(expected)


# --- Card play is unchanged ------------------------------------------------------


func test_card_play_does_not_ask_the_gate() -> void:
	# EBP04-040's <Enter> is <Awakening 6> with no hint: card-play scoring
	# keeps reading only the hint, so zone 3 costs it nothing.
	var bot := _make_bot({"monster_zone": 3, "hand": [Real.instance(ANGUIRUS_2004)]})
	var card: Dictionary = _me(bot).hand[0]
	var checked: int = bot._score_card(card, _me(bot), _opp(bot), false, false)
	bot.config.use_activation_check = false
	var unchecked: int = bot._score_card(card, _me(bot), _opp(bot), false, false)
	assert_int(checked).is_equal(unchecked)


# --- Which keys skip the gate ----------------------------------------------------


func _probe(bot: BotPlayer, ability: Dictionary) -> Dictionary:
	## A monster whose on_battle_card_played ability declares `ability`.
	bot.effect_handler.registry.register_for_test(PROBE, CardEffect.new(), ["on_battle_card_played"],
			{"on_battle_card_played": [ability]})
	var card := Cards.monster(3, 20000, [CardEnums.CardTrait.GODZILLA], "T-PROBE")
	card["effect_script"] = PROBE
	return card


func test_a_supported_key_the_card_does_not_declare_does_not_skip_the_gate(zone: int, passes: bool,
		_test_parameters := [[7, false], [8, true]]) -> void:
	# on_battle_card_played supports subject_trait, whose subject card the
	# plan leaves unset; the probe declares only <Awakening 8>.
	var bot := _make_bot({"monster_zone": zone})
	var card := _probe(bot, {"awakening": 8})
	assert_bool(bot._scoring._trigger_filters_pass(card, "on_battle_card_played", _me(bot))).is_equal(passes)


func test_a_declared_key_the_plan_leaves_unset_skips_the_gate() -> void:
	var bot := _make_bot({"monster_zone": 7})
	var card := _probe(bot, {"awakening": 8, "subject_trait": CardEnums.CardTrait.GODZILLA})
	assert_bool(bot._scoring._trigger_filters_pass(card, "on_battle_card_played", _me(bot))).is_true()


# --- All Together: every seat's turn ---------------------------------------------


func test_dominate_is_read_on_every_seats_turn(third_seat_zone: int, penalised: bool,
		_test_parameters := [[2, false], [6, true]]) -> void:
	# ESD03-003's <Opponent's Turn> <Dominate> compares with the turn player.
	# Seat 0 (zone 5) is the primary opponent; seat 2's turn alone can let it
	# fire.
	var bot := _make_table_bot([{"monster_zone": 5}, {"monster_zone": 3}, {"monster_zone": third_seat_zone}])
	var expected: int = bot.config.unfulfilled_trigger_penalty if penalised else 0
	assert_int(_penalty(bot, Real.instance(GODZILLA_2026_R3))).is_equal(expected)
