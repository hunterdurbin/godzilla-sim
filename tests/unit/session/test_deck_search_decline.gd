extends GdUnitTestSuite

## "Don't evolve" (PlayerInput.DECLINED_SEARCH) over the wire
## (hunterdurbin/godzilla-sim-issue-tracker#341): the host takes it from the
## prompted client only when that deck search offered it.

const CARD_ID := "EBP04-067_0_1"

var _sync: MultiplayerSync
var _session: GameSession
var _input: SignalPlayerInput
var _answers: Array[Dictionary] = []


func before_test() -> void:
	_answers.clear()
	_sync = auto_free(MultiplayerSync.new())
	_session = auto_free(GameSession.new())
	_input = SignalPlayerInput.new()
	_session.player_input = _input
	_session._turn_manager = TurnManager.new()
	_sync._session = _session
	# A direct call has sender 0, which this room seats as player 1.
	_sync.net = NetContext.for_room({0: 1})
	_input.deck_search_requested.connect(func(_p: int, _m: Array[Dictionary], _a: Array[Dictionary],
			_prompt: String, _skip: bool, _decline: PlayerInput.SearchDecline) -> void: pass)


func after_test() -> void:
	_input.teardown()
	_session.turn_manager.teardown()


func _search(decline: PlayerInput.SearchDecline) -> void:
	_sync._pending_interaction = {"method": "deck_search", "player": 1,
			"args": ['["%s"]' % CARD_ID, "[]", "Search", true, decline]}
	var matching: Array[Dictionary] = [{"id": CARD_ID}]
	_answers.append(await _input.search_cards(1, matching, matching, "Search", true, decline))


func test_the_host_takes_an_offered_decline() -> void:
	_search(PlayerInput.SearchDecline.EVOLVE)
	_sync._rpc_deck_search_resolved(JSON.stringify(PlayerInput.DECLINED_SEARCH))

	assert_int(_answers.size()).is_equal(1)
	if _answers.size() == 1:
		assert_bool(PlayerInput.is_declined_search(_answers[0])).is_true()


func test_the_host_refuses_a_decline_the_search_did_not_offer() -> void:
	_search(PlayerInput.SearchDecline.NONE)
	_sync._rpc_deck_search_resolved(JSON.stringify(PlayerInput.DECLINED_SEARCH))

	assert_int(_answers.size()).is_equal(0)
	assert_str(_sync._pending_interaction.get("method", "")).is_equal("deck_search")
