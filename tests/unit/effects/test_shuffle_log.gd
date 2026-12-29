extends GdUnitTestSuite

## Every shuffle of a deck during a match has one log line of its own,
## `deck_shuffled`, under what caused it
## (hunterdurbin/godzilla-sim-issue-tracker#428). Each test runs the engine
## path that shuffles and reads the whole log as the plain text both players
## get (2 spaces per depth), so the line's text, place and number are checked
## together, and counts the shuffles through their card flight.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const SHUFFLED := "Player 1 shuffled their deck"
const SHUFFLED_2 := "Player 2 shuffled their deck"
const LARVA := "ESD02-007"
const IMAGO := "ESD02-010"
## A battle card with an <Enter> that always resolves.
const WITH_ENTER := "EBP04-061"

var _state: GameState
var _handler: EffectHandler
var _action_handler: ActionHandler
var _input: ScriptedPlayerInput
var _tokens: Array[Dictionary] = []
## The causes of the card flights and the types of the log tokens, in order.
var _trace: Array[String] = []
var _saved_locale: String
var _saved_names: Array[String]


func before_test() -> void:
	_saved_locale = TranslationServer.get_locale()
	_saved_names = GameLog.player_names
	TranslationServer.set_locale("en")
	GameLog.player_names = ["Player 1", "Player 2"]


func after_test() -> void:
	TranslationServer.set_locale(_saved_locale)
	GameLog.player_names = _saved_names
	if _handler != null:
		_action_handler.teardown()
		_handler.teardown()
		_handler = null


func _start(state: GameState, answers: Dictionary = {}) -> void:
	_state = state
	_input = ScriptedPlayerInput.new()
	_input.answers = answers
	var s := States.make_session(state, _input)
	_handler = s["effect_handler"]
	_action_handler = s["action_handler"]
	_tokens = []
	_trace = []
	_handler.log_message.connect(func(token: Dictionary) -> void:
		_tokens.append(token)
		_trace.append(str(token["type"])))
	_handler.events.card_flight.connect(func(flight: Dictionary) -> void:
		_trace.append("flight:%s" % flight[CardFlight.KEY_CAUSE]))


## Seat `pid`'s `body` resolves as the <Enter> of a card named by its id
## "SRC", then everything it left in standby.
func _resolve(body: Callable, pid: int = 0) -> void:
	await _handler.check_timing.run_effect(pid, {"id": "SRC"}, body, "on_enter")
	await _handler.check_timing.resolve()


## The log as plain text, without the marks around a card's name.
func _lines(tokens: Array = _tokens) -> Array[String]:
	var out: Array[String] = []
	for line in GameLog.render_plain_lines(tokens):
		out.append(line.replace("❰", "").replace("❱", ""))
	return out


## One line per shuffle: as many of them as the deck was animated.
func _assert_log(expected: Array[String]) -> void:
	assert_array(_lines()).is_equal(expected)
	assert_int(_trace.count("deck_shuffled")).is_equal(_trace.count("flight:deck_shuffle"))


func _any(_card: Dictionary) -> bool:
	return true


func _none(_card: Dictionary) -> bool:
	return false


func _deck(n: int) -> Array:
	return range(n).map(func(i: int) -> Dictionary: return Cards.battle(1, 1000, "D%d" % i))


# --- Deck searches ---

func test_a_search_that_finds_a_card_logs_the_shuffle_after_its_result() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(3)}}), {"search_cards": [{"id": "D1"}]})
	await _resolve(func() -> void:
		_handler.add_card_to_hand(0, await _handler.search_deck(0, _any, "")))
	_assert_log(["✦ SRC · Enter", "  Player 1 added 1 card to hand", "  " + SHUFFLED])


func test_a_search_that_takes_nothing_logs_the_shuffle_alone(filter: Callable, picked: Dictionary,
		test_parameters := [[_any, {}], [_none, {}]]) -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(3)}}), {"search_cards": [picked]})
	await _resolve(func() -> void: await _handler.search_deck(0, filter, ""))
	_assert_log(["✦ SRC · Enter", "  " + SHUFFLED])


func test_a_declined_search_logs_no_shuffle() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(3)}}), {"choose_option": [1]})
	await _resolve(func() -> void: await _handler.may_search_deck(0, _any, ""))
	_assert_log(["✦ SRC · Enter (declined)"])


## EBP03-052 searches twice, each card going under it.
func test_each_of_two_searches_logs_its_shuffle_after_its_own_card() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(4), "zone_cards": {3: Cards.battle(1, 1000, "TOP")}}}),
			{"search_cards": [{"id": "D1"}, {"id": "D2"}]})
	await _resolve(func() -> void:
		for i in range(2):
			_handler.place_card_under_zone(_state.players[0], await _handler.search_deck(0, _any, ""), 3))
	_assert_log(["✦ SRC · Enter",
			"  " + _under("D1"), "  " + SHUFFLED,
			"  " + _under("D2"), "  " + SHUFFLED])


func _under(id: String) -> String:
	return _lines([GameLog.placed_under_zone(0, id, 3)])[0]


## Two cards searched for before either is put down: each shuffle has its line.
func test_a_second_search_before_the_first_card_is_put_down_loses_no_line() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(4)}}), {"search_cards": [{"id": "D1"}, {"id": "D2"}]})
	await _resolve(func() -> void:
		var found: Array[Dictionary] = []
		for i in range(2):
			found.append(await _handler.search_deck(0, _any, ""))
		_handler.add_cards_to_hand(0, found))
	_assert_log(["✦ SRC · Enter", "  " + SHUFFLED, "  Player 1 added 2 cards to hand", "  " + SHUFFLED])


## The found card never reaches an area (its zone prompt went unanswered).
func test_a_found_card_that_is_never_put_down_still_logs_the_shuffle() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(3)}}), {"search_cards": [{"id": "D1"}]})
	await _resolve(func() -> void: await _handler.search_deck(0, _any, ""))
	_assert_log(["✦ SRC · Enter", "  " + SHUFFLED])


## EBP03-036: the card found goes back when no zone was chosen. The search's
## shuffle comes first, then the return with its own.
func test_a_found_card_shuffled_back_logs_both_shuffles_in_order() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(3)}}), {"search_cards": [{"id": "D1"}]})
	await _resolve(func() -> void:
		_handler.shuffle_cards_into_deck(0, [await _handler.search_deck(0, _any, "")] as Array[Dictionary]))
	_assert_log(["✦ SRC · Enter", "  " + SHUFFLED, "  Player 1 returned 1 card to the deck", "    " + SHUFFLED])


## A found card played onto a stack: the play, the Overload inside it, the
## shuffle; then the played card's <Enter>, which the play triggered.
func test_a_found_card_that_is_played_logs_the_shuffle_after_the_play() -> void:
	_start(States.make_state({"p0": {"main_deck": [Real.instance(WITH_ENTER)], "zone_cards": {3: Cards.battle(1, 1000, "OLD")}}}),
			{"search_cards": [null]})
	await _resolve(func() -> void:
		_handler.play_battle_card_from_deck(0, await _handler.search_deck(0, _any, ""), 3))
	var types: Array = _tokens.map(func(t: Dictionary) -> String: return t["type"])
	assert_array(types.slice(0, 5)).is_equal(
			["ability_resolved", "effect_played_card", "battle_card_overloaded", "deck_shuffled", "ability_resolved"])
	assert_int(_tokens[2][CauseScope.KEY_CAUSE]).is_equal(_tokens[1][CauseScope.KEY_EID])
	assert_int(_tokens[3][CauseScope.KEY_CAUSE]).is_equal(_tokens[0][CauseScope.KEY_EID])
	assert_int(_tokens[4][CauseScope.KEY_FROM]).is_equal(_tokens[1][CauseScope.KEY_EID])


## Seat 0 searches with a rank 1 strategy card in its deck while seat 1's
## EBP02-070 locks strategy plays.
func _start_locked(first: Dictionary = {}) -> void:
	var p0 := {"main_deck": [Cards.strategy(1, "PLAN"), Cards.battle(1, 1000, "D0")]}
	p0.merge(first)
	_start(States.make_state({"p0": p0, "p1": {"strategy_zones": [Real.instance("EBP02-070")]}}),
			{"search_cards": [{"id": "PLAN"}]})


## EBP04-005: the found strategy card may not be played and stays in the deck
## (Q354, 12.11.3), so one search is one shuffle, told after what stopped it.
func test_a_found_strategy_card_that_may_not_be_played_logs_one_shuffle() -> void:
	var godzilla := Real.instance("EBP04-005")
	_start_locked({"current_monster": godzilla})
	_handler.dispatcher.trigger_enter(0, godzilla, true, true)
	await _handler.check_timing.resolve()
	var lines := _lines()
	assert_array(lines).has_size(3)
	assert_str(lines[1]).starts_with("  ").ends_with("prevented playing a strategy card")
	assert_str(lines[2]).is_equal("  " + SHUFFLED)
	assert_str(GameLog.render_plain_lines(_tokens, 0)[2]).is_equal("  You shuffled your deck")
	assert_int(_trace.count("flight:deck_shuffle")).is_equal(1)
	assert_int(_trace.count("flight:shuffle_in")).is_equal(0)
	assert_int(_state.players[0].main_deck.size()).is_equal(2)


## The line comes with the stop, not after whatever the ability does next, and
## nothing still says that the card is out of the deck.
func test_a_locked_plays_shuffle_comes_before_what_the_ability_does_next() -> void:
	_start_locked()
	await _resolve(func() -> void:
		var found: Dictionary = await _handler.search_deck(0, _any, "")
		_handler.play_strategy_from_effect(0, found)
		assert_bool(_handler.mover.is_taken("PLAN")).is_false()
		_handler.gain_rage(0, 1))
	assert_array(_tokens.slice(0, 3).map(func(t: Dictionary) -> String: return t["type"])) \
			.is_equal(["ability_resolved", "continuous_stop", "deck_shuffled"])
	assert_int(_trace.count("deck_shuffled")).is_equal(1)
	assert_int(_tokens.size()).is_equal(4)


## A found battle card refused by its zone (the monster's) goes back too.
func test_a_found_battle_card_that_may_not_enter_logs_one_shuffle() -> void:
	_start(States.make_state({"p0": {"monster_zone": 3, "main_deck": _deck(2)}}), {"search_cards": [{"id": "D1"}]})
	await _resolve(func() -> void:
		var found: Dictionary = await _handler.search_deck(0, _any, "")
		assert_bool(_handler.play_battle_card_from_deck(0, found, 2)).is_false()
		_handler.gain_rage(0, 1))
	assert_array(_tokens.map(func(t: Dictionary) -> String: return t["type"])) \
			.is_equal(["ability_resolved", "deck_shuffled", "rage_gained"])
	assert_bool(_handler.mover.is_taken("D1")).is_false()
	assert_int(_state.players[0].main_deck.size()).is_equal(2)


# --- Evolution ---

func _evolve(answers: Dictionary) -> void:
	_start(States.make_state({"p0": {"zone_cards": {2: Real.instance(LARVA)},
			"main_deck": [Cards.battle(1, 1000, "OTHER"), Real.instance(IMAGO)]}}), answers)
	await _resolve(func() -> void: await _handler.perform_evolution(0, 2))


func test_an_evolve_logs_the_shuffle_under_its_own_line() -> void:
	await _evolve({"choose_option": [0], "search_cards": [null]})
	var lines := _lines()
	assert_str(lines[1]).starts_with("  Player 1 Zone 3: Evolution")
	assert_str(lines[2]).is_equal("    " + SHUFFLED)
	assert_int(_trace.count("deck_shuffled")).is_equal(1)
	# What the evolved card's play triggers was triggered by the Evolution.
	for token in _tokens:
		if token.has(CauseScope.KEY_FROM):
			assert_int(token[CauseScope.KEY_FROM]).is_equal(_tokens[1][CauseScope.KEY_EID])


func test_an_evolve_that_takes_nothing_logs_the_shuffle_under_the_ability() -> void:
	await _evolve({"choose_option": [0], "search_cards": [{}]})
	_assert_log(["✦ SRC · Enter", "  " + SHUFFLED])


func test_a_declined_evolve_logs_no_shuffle() -> void:
	await _evolve({"choose_option": [1]})
	_assert_log(["✦ SRC · Enter (declined)"])


# --- Cards going into the deck ---

func test_a_hand_returned_to_the_deck_logs_the_shuffle_under_it() -> void:
	_start(States.make_state({"p0": {"hand": _deck(4)}, "p1": {"hand": _deck(2)}}))
	await _resolve(func() -> void:
		_handler.shuffle_hand_into_deck(0)
		_handler.shuffle_hand_into_deck(1))
	_assert_log(["✦ SRC · Enter",
			"  Player 1 returned 4 cards from hand to the deck", "    " + SHUFFLED,
			"  Player 2 returned 2 cards from hand to the deck", "    " + SHUFFLED_2])


func test_revealed_cards_returned_to_the_deck_log_the_shuffle_under_them() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(4)}}), {"search_cards": [{"id": "D0"}]})
	await _resolve(func() -> void: await _handler.reveal_deck_top_add_to_hand(0, 3, _any, ""))
	_assert_log(["✦ SRC · Enter", "  Player 1 added D0 to hand", "  Player 1 returned D1, D2 to the deck",
			"    " + SHUFFLED])


func test_a_shuffle_with_no_cards_logs_the_shuffle_alone() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(2)}}))
	await _resolve(func() -> void: _handler.shuffle_cards_into_deck(0, [] as Array[Dictionary]))
	_assert_log(["✦ SRC · Enter", "  " + SHUFFLED])


func test_a_discard_pile_returned_by_an_effect_logs_the_shuffle_under_it() -> void:
	_start(States.make_state())
	_state.players[0].add_cards_to_discard(_deck(3))
	await _resolve(func() -> void: _handler.shuffle_discard_into_deck(0))
	_assert_log(["✦ SRC · Enter", "  Player 1 returned the discard pile to the deck (3 cards)", "    " + SHUFFLED])


## A rule's refill, at no cause's depth: the shuffle is still under it.
func test_a_refill_of_an_empty_deck_logs_the_shuffle_under_it() -> void:
	_start(States.make_state())
	_state.players[0].add_cards_to_discard(_deck(3))
	_action_handler.execute_start_phase_draw(_state)
	assert_array(_lines().slice(0, 3)).is_equal([
			"Player 1 returned the discard pile to the deck (3 cards)", "  " + SHUFFLED, "Player 1 drew 1 card"])
	assert_int(_trace.count("deck_shuffled")).is_equal(1)


## EBP05-020 keeps the discard pile where it is; the deck is shuffled.
func test_a_prevented_return_logs_the_shuffle_beside_what_stopped_it() -> void:
	_start(States.make_state({"p0": {"current_monster": Real.instance("EBP05-020"), "main_deck": _deck(1)}}))
	_state.players[0].discard_pile.append(Cards.battle(1, 1000, "X1"))
	await _handler.check_timing.run_effect(1, Cards.battle(1, 1000, "OPP"),
			func() -> void: _handler.shuffle_discard_into_deck(0), "on_enter")
	var types: Array = _tokens.map(func(t: Dictionary) -> String: return t["type"])
	assert_array(types).is_equal(["ability_resolved", "continuous_stop", "deck_shuffled"])
	assert_int(_tokens[2][CauseScope.KEY_CAUSE]).is_equal(_tokens[0][CauseScope.KEY_EID])


# --- Order, visibility, older logs ---

## The deck is animated when it is shuffled, and never waits for the line.
func test_the_shuffle_keeps_its_animation_order() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(3)}}), {"search_cards": [{"id": "D1"}]})
	await _resolve(func() -> void:
		_handler.add_card_to_hand(0, await _handler.search_deck(0, _any, "")))
	assert_array(_trace.filter(func(t: String) -> bool: return t != "ability_resolved")).is_equal(
			["flight:deck_shuffle", "effect_added_card_to_hand", "flight:add_to_hand", "deck_shuffled"])


func test_the_line_names_no_card() -> void:
	_start(States.make_state({"p0": {"main_deck": _deck(3)}}), {"search_cards": [{"id": "D1"}]})
	await _resolve(func() -> void:
		_handler.add_card_to_hand(0, await _handler.search_deck(0, _any, "")))
	var token: Dictionary = _tokens[-1]
	assert_array(token.keys()).contains_exactly_in_any_order(
			["type", "player_id", CauseScope.KEY_EID, CauseScope.KEY_CAUSE])
	assert_dict(GameLog.for_broadcast(token)).is_equal(token)


## The viewer's own deck is "your deck"; anyone else's, and every deck in a
## replay with no viewer, "their deck".
func test_the_line_says_your_deck_to_its_own_player_only() -> void:
	var token := GameLog.deck_shuffled(0)
	assert_str(GameLog.render_plain(token, 0)).is_equal("You shuffled your deck")
	assert_str(GameLog.render_plain(token, 1)).is_equal(SHUFFLED)
	assert_str(GameLog.render_plain(token, GameLog.NO_VIEWER)).is_equal(SHUFFLED)
	TranslationServer.set_locale("ja")
	assert_str(GameLog.render_plain(token, 0)).is_equal("あなた: デッキをシャッフル")
	assert_str(GameLog.render_plain(token, 1)).is_equal("Player 1: デッキをシャッフル")


## An All Together table: one line for a seat's search, read by each seat.
func test_each_seat_of_a_table_reads_whose_deck_was_shuffled(seats: int, test_parameters := [[3], [4]]) -> void:
	GameLog.player_names.assign(range(seats).map(func(i: int) -> String: return "Player %d" % (i + 1)))
	_start(States.make_table(seats, {"p2": {"main_deck": _deck(3)}}), {"search_cards": [{}]})
	await _resolve(func() -> void: await _handler.search_deck(2, _any, ""), 2)
	assert_int(_trace.count("deck_shuffled")).is_equal(1)
	for viewer in range(seats):
		assert_str(GameLog.render_plain_lines(_tokens, viewer)[1]).is_equal(
				"  You shuffled your deck" if viewer == 2 else "  Player 3 shuffled their deck")


func test_an_older_logs_lines_still_say_that_they_shuffled() -> void:
	var older: Array[Dictionary] = [
		{"type": "effect_shuffled_hand_into_deck", "player_id": 0, "source_id": "", "count": 4},
		{"type": "effect_shuffled_cards_into_deck", "player_id": 0, "source_id": "", "card_ids": ["A"]},
		{"type": "effect_shuffled_discard_into_deck", "player_id": 0, "cards": ["A", "B"]},
	]
	assert_array(_lines(older)).is_equal([
		"Player 1 returned 4 cards from hand to the deck and shuffled it",
		"Player 1 returned A to the deck and shuffled it",
		"Player 1 shuffled discard pile into deck (2 cards)"])
	TranslationServer.set_locale("ja")
	for line in GameLog.render_plain_lines(older):
		assert_str(line).contains("シャッフル")


func test_the_lines_read_in_japanese() -> void:
	TranslationServer.set_locale("ja")
	assert_array(_lines([
		GameLog.deck_shuffled(0),
		GameLog.effect_shuffled_hand_into_deck(0, "", 4),
		GameLog.effect_shuffled_cards_into_deck(0, "", [{"id": "A"}] as Array[Dictionary]),
		GameLog.effect_shuffled_discard_into_deck(0, ["A", "B"]),
	])).is_equal(["Player 1: デッキをシャッフル", "Player 1: 手札4枚をデッキに戻す", "Player 1: Aをデッキに戻す",
		"Player 1: 捨て札をデッキに戻す (2枚)"])


## A log from a newer build: a type this one lacks is an empty system line.
func test_an_unknown_type_shows_as_a_system_line() -> void:
	var newer := {"type": "not_known_yet", "player_id": 0, "eid": 1, "cause": 0}
	assert_int(GameLog.kind_of(newer)).is_equal(GameLog.Kind.SYSTEM)
	assert_str(GameLog.render(newer)).is_empty()
	assert_array(GameLog.render_plain_lines([newer])).has_size(1)


func test_the_shuffle_has_its_own_icon_and_accent() -> void:
	assert_int(GameLog.kind_of(GameLog.deck_shuffled(0))).is_equal(GameLog.Kind.SHUFFLE)
	assert_str(GameLogRow.KIND_ICONS[GameLog.Kind.SHUFFLE]).is_equal("res://assets/ui/log_kinds/shuffle.svg")
	assert_object(load(GameLogRow.KIND_ICONS[GameLog.Kind.SHUFFLE])).is_not_null()
	assert_str(GameLogRow.KIND_ACCENTS[GameLog.Kind.SHUFFLE].to_html(false)).is_equal("5fd3bc")
	for token: Dictionary in [GameLog.effect_shuffled_hand_into_deck(0, "", 1),
			GameLog.effect_shuffled_discard_into_deck(0, []),
			GameLog.effect_shuffled_cards_into_deck(0, "", [] as Array[Dictionary])]:
		assert_int(GameLog.kind_of(token)).is_equal(GameLog.Kind.MOVE)
