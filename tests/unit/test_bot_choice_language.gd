extends GdUnitTestSuite

## The bot's answer to a choice prompt is the same in every UI language: it
## scores what each option does (EffectHandler.choice_option_facts), not the
## text shown. Each case runs the real card's ability with the bot's own
## scorer answering (KaijuRolloutInput, the live bot's scorer without the
## frame waits), so the card's facts are covered too
## (hunterdurbin/godzilla-sim-issue-tracker#385).

const Boards := preload("res://tests/fixtures/bot_rage_boards.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const LANGUAGES: Array[String] = ["en", "ja"]
const NO_PROMPT := -1

var _saved_locale := ""


func before_test() -> void:
	_saved_locale = TranslationServer.get_locale()


func after_test() -> void:
	TranslationServer.set_locale(_saved_locale)


func _battles(ranks: Dictionary) -> Dictionary:
	var zones := {}
	for zone: int in ranks:
		zones[zone] = Cards.battle(ranks[zone], 1000, "BTL-%d" % zone)
	return zones


func _filler(count: int) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for i in range(count):
		cards.append(Cards.battle(1, 1000, "FILL-%d" % i))
	return cards


## A bot (seat 1) whose engine asks it through KaijuRolloutInput, so
## `decision_log` holds its picks.
func _make_bot(me: Dictionary, opponent: Dictionary) -> BotPlayer:
	var bot := Boards.make_bot(me, opponent)
	var player: PlayerState = bot.game_state.players[1]
	player.monster_stack.assign(me.get("stack", []))
	player.discard_pile.assign(me.get("discard", []))
	var input := KaijuRolloutInput.new()
	input.policy = bot
	input.planner_player_id = 1
	bot.effect_handler.input = input
	return bot


## The bot's first choice while `ask` runs, NO_PROMPT when none came.
func _first_choice(bot: BotPlayer, ask: Callable) -> int:
	var input: KaijuRolloutInput = bot.effect_handler.input
	await ask.call()
	var pick := NO_PROMPT
	for entry: Dictionary in input.decision_log:
		if entry["m"] == "choice":
			pick = entry["v"]
			break
	input.teardown()
	return pick


## The option the bot takes when `card_id`'s `method` ability asks it.
func _pick_of(card_id: String, method: String, args: Array, me: Dictionary, opponent: Dictionary) -> int:
	var board := me.duplicate(true)
	var card := Real.instance(card_id)
	if me.has("card_zone"):
		var zones: Dictionary = board.get("zone_cards", {})
		zones[me["card_zone"]] = card
		board["zone_cards"] = zones
	var bot := _make_bot(board, opponent.duplicate(true))
	var ctx := EffectContext.create(bot.game_state, 1, card, bot.effect_handler)
	var ability := Callable(bot.effect_handler.get_effect(card), method).bindv([ctx] + args)
	return await _first_choice(bot, func() -> void:
		await bot.effect_handler.check_timing.run_effect(1, card, ability))


func _green(count: int) -> Array[Dictionary]:
	var cards := _filler(count)
	for card in cards:
		card["colors"] = [CardEnums.CardColor.GREEN]
	return cards


func _monsters(count: int, rank: int = 1) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for i in range(count):
		cards.append(Cards.monster(rank, 5000, [], "MON-%d" % i))
	return cards


## [label, card id, ability method, its arguments, bot's board, opponent's
## board, the option taken]. The taken option is not the first wherever the
## card allows it: an option the bot cannot value leaves it at the first.
func _card_cases() -> Array:
	var counter := [CardEnums.GamePhase.COUNTER]
	var own_four := _battles({1: 1, 2: 1, 3: 1, 4: 1})
	var strategy := [Cards.strategy(1, "OPP-STR")]
	var green_zones := {}
	for zone in range(1, 5):
		green_zones[zone] = _green(1)[0]
	var colours: Array[Dictionary] = []
	for color: CardEnums.CardColor in [CardEnums.CardColor.RED, CardEnums.CardColor.BLUE]:
		var card := Cards.battle(1)
		card["colors"] = [color]
		colours.append(card)
	return [
		["whole area over one card", "EBP01-064", "on_enter", [],
			{"zone_cards": own_four}, {"zone_cards": _battles({2: 3})}, 1],
		["zone 8 while the monster is in zone 6", "EBP02-038", "on_enter", [],
			{"monster_zone": 6, "discard": _monsters(10)}, {"zone_cards": _battles({2: 3, 7: 7})}, 1],
		["the rank cap while the monster is in zone 5", "EBP02-038", "on_enter", [],
			{"monster_zone": 5, "discard": _monsters(10)}, {"zone_cards": _battles({2: 3, 7: 7})}, 0],
		["a large hand over one card (to 3)", "EBP02-049", "on_enter", [],
			{"stack": _monsters(3), "main_deck": _filler(5)},
			{"zone_cards": _battles({2: 3}), "hand": _filler(12)}, 1],
		["a small hand under one card (to 3)", "EBP02-049", "on_enter", [],
			{"stack": _monsters(3), "main_deck": _filler(5)},
			{"zone_cards": _battles({2: 3}), "hand": _filler(4)}, 0],
		["a large hand over one card (to 2)", "EBP02-050", "on_enter", [],
			{"stack": _monsters(5)}, {"zone_cards": _battles({2: 3}), "hand": _filler(11)}, 1],
		["a small hand under one card (to 2)", "EBP02-050", "on_enter", [],
			{"stack": _monsters(5)}, {"zone_cards": _battles({2: 3}), "hand": _filler(3)}, 0],
		["three of rank 4 over two of rank 6", "EBP02-071", "on_enter", [],
			{"monster_zone": 8}, {"zone_cards": _battles({2: 3, 3: 6})}, 0],
		["high Rage over few battle cards", "EBP03-029", "on_when_invading", [1, 2],
			{"stack": _monsters(7)}, {"rage": 20}, 2],
		["battle cards over low Rage", "EBP03-029", "on_when_invading", [1, 2],
			{"stack": _monsters(7)}, {"rage": 2, "zone_cards": _battles({2: 3})}, 0],
		["high Rage over a strategy card", "EBP03-046", "on_enter", [],
			{"monster_zone": 4, "zone_cards": {0: _star_falcon()}},
			{"rage": 20, "strategy_zones": strategy}, 1],
		["a strategy card over low Rage", "EBP03-046", "on_enter", [],
			{"monster_zone": 4, "zone_cards": {0: _star_falcon()}},
			{"rage": 2, "strategy_zones": strategy}, 0],
		["any monster over a low rank one", "EBP03-077", "on_enter", [],
			{"stack": _monsters(5), "discard": _monsters(1)}, {}, 1],
		["as many as allowed", "EBP04-035", "on_enter", [],
			{"discard": colours}, {"zone_cards": _battles({2: 3, 3: 3})}, 0],
		["a Rage reduction over a redraw", "EBP04-050", "on_invasion_observed", [1, 1, 2],
			{"card_zone": 7, "hand": _filler(2), "main_deck": _filler(2)}, {"rage": 4}, 1],
		["the cost over losing the card", "EBP04-055", "on_enter", [],
			{"card_zone": 5, "zone_cards": green_zones}, {}, 0],
		["skip: the Rage is too low for the card", "EBP04-064", "on_phase_start", counter,
			{"card_zone": 5, "discard": _green(10)}, {"rage": 1}, 1],
		["the Rage is worth the card", "EBP04-064", "on_phase_start", counter,
			{"card_zone": 5, "discard": _green(10)}, {"rage": 5}, 0],
	]


func _star_falcon() -> Dictionary:
	var card := Cards.battle(3, 3000, "STAR-FALCON")
	card["name"] = "Star Falcon"
	return card


func test_a_card_choice_is_answered_alike_in_every_language() -> void:
	for language in LANGUAGES:
		TranslationServer.set_locale(language)
		for case: Array in _card_cases():
			var pick: int = await _pick_of(case[1], case[2], case[3], case[4], case[5])
			assert_int(pick).override_failure_message("%s, %s: %s — took option %d, expected %d"
					% [language, case[1], case[0], pick, case[6]]).is_equal(case[6])


## Evolve order: the zone whose number holds the opponent's highest counter
## power goes first, wherever the prompt lists it.
func test_the_evolve_order_is_answered_alike_in_every_language() -> void:
	for language in LANGUAGES:
		TranslationServer.set_locale(language)
		for best: int in [2, 3, 5]:
			var theirs := _battles({2: 1, 3: 1, 5: 1})
			theirs[best]["counter_power"] = 9000
			var bot := _make_bot({"zone_cards": _battles({2: 1, 3: 1, 5: 1})}, {"zone_cards": theirs})
			var zones: Array[int] = [2, 3, 5]
			var pick: int = await _first_choice(bot, func() -> void:
				await bot.effect_handler.mover.evolve_zones_in_order(1, zones))
			assert_int(pick).override_failure_message("%s: best zone index %d, took option %d"
					% [language, best, pick]).is_equal(zones.find(best))


## Which of its waiting abilities the bot plays first: Oxygen Destroyer's
## <Enter> ahead of one listed before it.
func test_oxygen_destroyer_goes_first_in_every_language() -> void:
	for language in LANGUAGES:
		TranslationServer.set_locale(language)
		var bot := _make_bot({}, {})
		var pick: int = await _first_choice(bot, func() -> void:
			for id: String in ["EBP01-024", "EBP01-077"]:
				bot.effect_handler.dispatcher.trigger_enter(1, Real.instance(id))
			await bot.effect_handler.check_timing.resolve())
		assert_int(pick).override_failure_message("%s: took option %d" % [language, pick]).is_equal(1)


## The same for Destroy All Monsters among the abilities an invasion triggers.
func test_destroy_all_monsters_goes_first_in_every_language() -> void:
	for language in LANGUAGES:
		TranslationServer.set_locale(language)
		var bot := _make_bot({"zone_cards": {7: Real.instance("EBP04-050")},
				"strategy_zones": [Real.instance("EBP01-076")]}, {})
		var offered: Array[String] = []
		bot.effect_handler.input = _ListingInput.new(offered, bot)
		var pick: int = await _first_choice(bot, func() -> void:
			bot.effect_handler.dispatcher.trigger_invasion_observed(1, 1, 2)
			await bot.effect_handler.check_timing.resolve())
		assert_array(offered).contains(["EBP01-076", "EBP04-050"])
		assert_int(pick).override_failure_message("%s: took option %d of %s" % [language, pick, offered]) \
				.is_equal(offered.find("EBP01-076"))


## With neither among them, the first listed.
func test_other_abilities_are_played_as_listed_in_every_language() -> void:
	for language in LANGUAGES:
		TranslationServer.set_locale(language)
		var bot := _make_bot({}, {})
		var pick: int = await _first_choice(bot, func() -> void:
			for id: String in ["EBP01-024", "EBP01-013"]:
				bot.effect_handler.dispatcher.trigger_enter(1, Real.instance(id))
			await bot.effect_handler.check_timing.resolve())
		assert_int(pick).override_failure_message("%s: took option %d" % [language, pick]).is_equal(0)


## KaijuRolloutInput noting the card ids of the first choice offered.
class _ListingInput extends KaijuRolloutInput:
	var _offered: Array[String]

	func _init(offered: Array[String], bot: BotPlayer) -> void:
		_offered = offered
		policy = bot
		planner_player_id = 1

	func choose_option(player_id: int, options: Array[String], prompt: String) -> int:
		if _offered.is_empty():
			_offered.append_array(policy.effect_handler.choice_card_ids)
		return super(player_id, options, prompt)
