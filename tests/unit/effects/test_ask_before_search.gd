extends GdUnitTestSuite

## An optional deck search is asked first, and no deck card is shown before
## the player agrees (hunterdurbin/godzilla-sim-issue-tracker#418): every
## Evolve, and EBP04-072's "you may search your deck". Declining is no
## search and no shuffle (Q124 "Q: At the start of the Main Phase, can I
## choose not to activate Evolution at all, including the searching and
## shuffling of my deck? A: Yes, you may."); agreeing and then picking nothing
## is a search, so the deck is shuffled (Q798 "Q: If a valid card exists in
## the deck when searching, can you choose not to find it? A: Yes, you may.").

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const SEARCH := 0
const DECLINE := 1
const LARVA := "ESD02-007"
const DESTOROYAH := "EBP05-034"
const SANDA := "EBP04-072"
const ASK_EVOLVE_LARVA := 'STR_EFF_ASK_EVOLVE_FMT[{"card":"ESD02-007"}]'

var _handler: EffectHandler
var _action_handler: ActionHandler
var _state: GameState
var _input: AskingInput
var _shuffles: int = 0
var _log: Array[Dictionary] = []


## Notes what each question offers beside its texts.
class AskingInput extends ScriptedPlayerInput:
	var handler: EffectHandler
	var asked: Array[Dictionary] = []

	func choose_option(player_id: int, options: Array[String], prompt: String) -> int:
		asked.append({"player_id": player_id, "options": options.duplicate(), "prompt": prompt,
				"card_ids": handler.choice_card_ids.duplicate(),
				"places": handler.choice_source_refs.map(func(ref: Dictionary) -> Array:
						return [ref.get("kind"), ref.get("index")])})
		return super(player_id, options, prompt)


func after_test() -> void:
	_action_handler.teardown()
	_handler.teardown()


## A match on `state` whose question is answered `answer` and whose search, if
## it comes, `picked` ({} finds nothing, null takes the first match).
func _start(state: GameState, answer: int, picked: Variant = {}) -> void:
	_state = state
	_input = AskingInput.new()
	_input.answers = {"choose_option": [answer]}
	if picked != null:
		_input.answers["search_cards"] = [picked]
	var s := States.make_session(state, _input)
	_handler = s["effect_handler"]
	_action_handler = s["action_handler"]
	_input.handler = _handler
	_shuffles = 0
	_log = []
	_handler.events.card_flight.connect(func(flight: Dictionary) -> void:
		if flight[CardFlight.KEY_CAUSE] == CardFlight.CAUSE_DECK_SHUFFLE:
			_shuffles += 1)


func _larva_state(deck: Array) -> GameState:
	return States.make_state({"p0": {"zone_cards": {2: Real.instance(LARVA)}, "main_deck": deck}})


func _deck_ids() -> Array:
	return _state.players[0].main_deck.map(func(card: Dictionary) -> String: return card["id"])


func test_an_evolve_asks_before_it_searches() -> void:
	_start(_larva_state([Cards.battle(1, 1000, "OTHER"), Real.instance("ESD02-010")]), SEARCH, null)

	assert_bool(await _handler.perform_evolution(0, 2)).is_true()

	assert_array(_input.asked).is_equal([{
		"player_id": 0, "prompt": ASK_EVOLVE_LARVA,
		"options": ["STR_EFF_BTN_SEARCH", "STR_EFF_BTN_DONT_EVOLVE"],
		"card_ids": [LARVA, LARVA], "places": [["zone", 2], ["zone", 2]],
	}])
	assert_array(_input.calls.map(func(ask: Dictionary) -> String: return ask["kind"])) \
			.is_equal(["choose_option", "search_cards"])


func test_a_declined_evolve_searches_nothing_and_keeps_the_deck_order() -> void:
	_start(_larva_state([Cards.battle(1, 1000, "OTHER"), Real.instance("ESD02-010")]), DECLINE)
	var deck := _deck_ids()

	assert_bool(await _handler.perform_evolution(0, 2)).is_false()

	assert_int(_input.count_calls("search_cards")).is_equal(0)
	assert_int(_shuffles).is_equal(0)
	assert_array(_deck_ids()).is_equal(deck)


func test_an_agreed_evolve_that_finds_nothing_shuffles() -> void:
	_start(_larva_state([Cards.battle(1, 1000, "OTHER"), Real.instance("ESD02-010")]), SEARCH, {})

	assert_bool(await _handler.perform_evolution(0, 2)).is_false()

	assert_int(_input.count_calls("search_cards")).is_equal(1)
	assert_int(_shuffles).is_equal(1)


## The question is the same whatever the deck holds.
func test_the_question_says_nothing_about_the_deck() -> void:
	var asked: Array = []
	for deck: Array in [[Real.instance("ESD02-010")], [Cards.battle(1, 1000, "OTHER")], []]:
		_start(_larva_state(deck), DECLINE)
		await _handler.perform_evolution(0, 2)
		asked.append(_input.asked)
	assert_array(asked[0]).has_size(1)
	assert_array(asked[1]).is_equal(asked[0])
	assert_array(asked[2]).is_equal(asked[0])


## Two evolves in a row: each question names its own card and place.
func test_each_of_several_evolves_is_asked_for_its_own_card() -> void:
	_start(States.make_state({"p0": {"zone_cards": {1: Real.instance(LARVA), 3: Real.instance("ESD02-008")},
			"main_deck": [Cards.battle(1, 1000, "OTHER")]}}), 0)
	_input.answers["choose_option"] = [0, DECLINE, DECLINE]

	await _handler.evolve_zones_in_order(0, [1, 3] as Array[int])

	assert_array(_input.asked.map(func(ask: Dictionary) -> Array: return [ask["prompt"], ask["places"]])).is_equal([
		["STR_EFF_CHOOSE_EVOLVE_ZONE", []],
		[ASK_EVOLVE_LARVA, [["zone", 1], ["zone", 1]]],
		['STR_EFF_ASK_EVOLVE_FMT[{"card":"ESD02-008"}]', [["zone", 3], ["zone", 3]]],
	])


# --- "You may search your deck": EBP04-072; "search your deck": EBP05-034 ---

## p0's Destoroyah Aggregate Form destroyed by p1's effect, with a copy in
## p0's deck.
func _destroy_destoroyah(answer: int, picked: Variant = {}) -> void:
	_start(States.make_state({"p0": {"zone_cards": {6: Real.instance(DESTOROYAH)},
			"main_deck": [Cards.battle(1, 1000, "OTHER"), Real.instance(DESTOROYAH, 1)]}}), answer, picked)
	await _handler.check_timing.run_effect(1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await _handler.destroy_zones(_state.players[0], [6] as Array[int]))
	await _handler.check_timing.resolve()


## p0's Sanda in zone 5 sees p1 play a battle card from the deck.
func _play_against_sanda(answer: int, picked: Variant = {}) -> void:
	_start(States.make_state({"current_player_id": 1, "p0": {"zone_cards": {4: Real.instance(SANDA)},
			"main_deck": [Cards.battle(1, 1000, "OTHER"), Cards.battle(2, 2000, "WANTED")]}}), answer, picked)
	_handler.log_message.connect(func(token: Dictionary) -> void: _log.append(token))
	_handler.dispatcher.trigger_battle_card_played(1, Cards.battle(3, 3000, "PLAYED"), 2, true)
	await _handler.check_timing.resolve()


func test_sanda_asks_before_it_searches() -> void:
	await _play_against_sanda(SEARCH, null)
	assert_array(_input.asked.map(func(ask: Dictionary) -> Array:
			return [ask["prompt"], ask["options"], ask["card_ids"]])).is_equal([
		["STR_EFF_ASK_SEARCH", ["STR_EFF_BTN_SEARCH", "STR_EFF_BTN_DONT_SEARCH"], [SANDA, SANDA]]])
	assert_array(_kinds()).is_equal(["choose_option", "search_cards"])
	assert_int(_shuffles).is_equal(1)
	assert_int(_state.players[0].main_deck.size()).is_equal(1)


func test_sanda_declined_does_nothing() -> void:
	await _play_against_sanda(DECLINE)
	assert_array(_kinds()).is_equal(["choose_option"])
	assert_int(_shuffles).is_equal(0)
	assert_int(_state.players[0].main_deck.size()).is_equal(2)
	assert_str(_state.players[0].main_deck[0]["id"]).is_equal("OTHER")
	assert_array(_state.players[0].hand).is_empty()


func test_sanda_agreed_and_skipped_shuffles() -> void:
	await _play_against_sanda(SEARCH, {})
	assert_array(_kinds()).is_equal(["choose_option", "search_cards"])
	assert_int(_shuffles).is_equal(1)
	assert_int(_state.players[0].main_deck.size()).is_equal(2)


## Its text has no "you may": it always searches and shuffles, and the player
## may still take no card (Q798).
func test_destoroyah_searches_without_a_question(picked: Variant, asks: Array, left: int,
		test_parameters := [
			[null, ["search_cards", "select_zone"], 1],
			[{}, ["search_cards"], 2],
		]) -> void:
	await _destroy_destoroyah(DECLINE, picked)
	assert_array(_kinds()).is_equal(asks)
	assert_bool(_input.calls[0].get("allow_skip", false)).is_true()
	assert_int(_shuffles).is_equal(1)
	assert_int(_state.players[0].main_deck.size()).is_equal(left)


func test_destoroyahs_text_has_no_you_may() -> void:
	assert_str(Real.instance(DESTOROYAH)["description"]).is_equal("When this card is <Destroy> by your opponent's "
			+ "effect, search your deck for up to 1 card with the same name as this card, play it in any zone from "
			+ "1 to 5, then shuffle your deck.")


func _kinds() -> Array:
	return _input.calls.map(func(ask: Dictionary) -> String: return ask["kind"])


## Refusing the search is refusing the ability: its log entry reads "declined".
func test_a_declined_search_logs_the_ability_as_declined() -> void:
	await _play_against_sanda(DECLINE)
	assert_array(_log.map(func(token: Dictionary) -> String: return str(token.get("result", "")))) \
			.is_equal(["declined"])


# --- What the player reads ---

func test_the_questions_read_as_approved(language: String, evolve: String, plain: String, buttons: Array,
		test_parameters := [
			["en", "Search your deck to evolve Mothra(larva)(1992)?", "Search your deck?",
					["Search", "Don't evolve", "Don't search"]],
			["ja", "山札を探してモスラ幼虫(1992)を進化させますか？", "山札を探しますか？",
					["探す", "進化させない", "探さない"]],
		]) -> void:
	_start(_larva_state([]), DECLINE)
	var saved := TranslationServer.get_locale()
	TranslationServer.set_locale(language)
	var read_evolve := PromptText.shown(ASK_EVOLVE_LARVA)
	var read_plain := PromptText.shown("STR_EFF_ASK_SEARCH")
	var read_buttons: Array = ["STR_EFF_BTN_SEARCH", "STR_EFF_BTN_DONT_EVOLVE", "STR_EFF_BTN_DONT_SEARCH"] \
			.map(func(key: String) -> String: return PromptText.shown(key))
	TranslationServer.set_locale(saved)
	assert_str(read_evolve).is_equal(evolve)
	assert_str(read_plain).is_equal(plain)
	assert_array(read_buttons).is_equal(buttons)
