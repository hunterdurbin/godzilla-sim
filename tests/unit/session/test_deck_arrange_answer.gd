extends GdUnitTestSuite

## A client's answer to the deck_arrange prompt
## (hunterdurbin/godzilla-sim-issue-tracker#379): it names the offered cards
## by id, and the host puts its own cards in that order and split. An answer
## that isn't exactly the offered cards leaves the prompt open.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const TOP := "EBP04-067_1_3"
const MIDDLE := "EBP04-089_1_7"
const BOTTOM := "EBP04-067_1_4"
const REST := "EBP01-001_1_9"


## Off the tree: sends nothing.
class SilentSync extends MultiplayerSync:
	func send_to_peer(_peer_id: int, _rpc_method: Callable, _args: Array = []) -> void:
		pass


var _sync: MultiplayerSync
var _session: GameSession
var _input: SignalPlayerInput
var _seat: PlayerState
var _before: Array[Dictionary] = []
## The arrange_deck_top results, once it returned.
var _results: Array[Dictionary] = []


## Seat 1 (the sender of a direct call: peer 0) arranges the top 3 of 4 cards.
func before_test() -> void:
	_results.clear()
	var deck: Array[Dictionary] = []
	for id: String in [TOP, MIDDLE, BOTTOM, REST]:
		deck.append(Cards.battle(2, 2000, id))
	var state := States.make_state({"p1": {"main_deck": deck}})
	_seat = state.players[1]
	_before = _seat.main_deck.duplicate(true)
	_input = SignalPlayerInput.new()
	var handler: EffectHandler = States.make_session(state, _input)["effect_handler"]
	_sync = auto_free(SilentSync.new())
	_session = auto_free(GameSession.new())
	_session.player_input = _input
	_session._turn_manager = TurnManager.new()
	_sync._session = _session
	_sync.net = NetContext.for_room({0: 1})
	_input.deck_arrange_requested.connect(func(seat: int, cards: Array[Dictionary], prompt: String) -> void:
		_sync.prompts.open(&"deck_arrange", seat, {&"cards": cards, &"prompt": prompt}))
	_arrange(handler)


func after_test() -> void:
	_input.teardown()
	_session.turn_manager.teardown()


func _arrange(handler: EffectHandler) -> void:
	_results.append(await handler.arrange_deck_top(1, 3, "arrange"))


func test_the_host_puts_its_own_cards_in_the_answered_order() -> void:
	_sync._rpc_deck_arrange_resolved(JSON.stringify([BOTTOM, TOP]), JSON.stringify([MIDDLE]))

	assert_int(_results.size()).is_equal(1)
	assert_bool(_sync.prompts.is_open()).is_false()
	assert_array(_seat.main_deck).is_equal([_before[2], _before[0], _before[3]])
	assert_array(_seat.discard_pile).is_equal([_before[1]])
	for card: Dictionary in _seat.main_deck + _seat.discard_pile:
		assert_int(typeof(card["rank"])).is_equal(TYPE_INT)


func test_the_host_takes_an_answer_that_discards_every_card() -> void:
	_sync._rpc_deck_arrange_resolved("[]", JSON.stringify([TOP, MIDDLE, BOTTOM]))

	assert_int(_results.size()).is_equal(1)
	assert_array(_seat.main_deck).is_equal([_before[3]])
	assert_int(_seat.discard_pile.size()).is_equal(3)


## Each is refused, and the same prompt still takes the right answer after.
func test_the_host_refuses_any_other_answer_and_keeps_asking() -> void:
	var all := JSON.stringify([TOP, MIDDLE, BOTTOM])
	var card: Dictionary = {"id": BOTTOM, "rank": 9}
	var refused: Array = [
		["", ""],
		["not json", "[]"],
		[all, ""],
		[all, "null"],
		["{}", all],
		["5", "[]"],
		["[]", "[]"],
		[JSON.stringify([TOP, MIDDLE]), "[]"],
		[JSON.stringify([TOP, MIDDLE, MIDDLE]), "[]"],
		[all, JSON.stringify([TOP])],
		[JSON.stringify([TOP, MIDDLE, REST]), "[]"],
		[JSON.stringify([TOP, MIDDLE, 7]), "[]"],
		[JSON.stringify([TOP, MIDDLE, null]), "[]"],
		[JSON.stringify([TOP, MIDDLE, [BOTTOM]]), "[]"],
		[JSON.stringify([TOP, MIDDLE, card]), "[]"],
	]
	for answer: Array in refused:
		_sync._rpc_deck_arrange_resolved(answer[0], answer[1])

		assert_int(_results.size()).override_failure_message(str(answer)).is_equal(0)
		assert_str(String(_sync.prompts.kind())).override_failure_message(str(answer)).is_equal("deck_arrange")

	_sync._rpc_deck_arrange_resolved(all, "[]")

	assert_int(_results.size()).is_equal(1)
	assert_array(_seat.main_deck).is_equal(_before)
