extends GdUnitTestSuite

## A gallery overlay's answer is the prompted seat's ANSWER (ADR 0009,
## hunterdurbin/godzilla-sim-issue-tracker#184): EffectUIRouter tags the
## BoardIntent with the seat the engine asked, so in a local two-player game
## seat 1's answers are seat 1's, not the board's local seat. A prompt shown
## through the client RPC path (`show_*`, no seat) is the local seat's.

var _router: EffectUIRouter
var _answers: Array[BoardIntent] = []
## The resolve callback the overlay was handed, per gallery key.
var _resolve: Dictionary = {}


func before_test() -> void:
	# Not added to the tree: its _ready binds to a GameSession parent. A
	# local two-player game, watched from seat 0.
	_router = auto_free(EffectUIRouter.new())
	_router.session = auto_free(GameSession.new()) # No effect resolving: no banner
	_watch_from(0, TableView.SeatKind.LOCAL)
	_answers.clear()
	_resolve.clear()
	_router.answer_sink = func(intent: BoardIntent, before_run: Callable) -> bool:
		_answers.append(intent)
		before_run.call()
		return true
	# Each overlay handler keeps the resolve callback (its last argument).
	_router.register_handler("deck_search", func(_matching: Array, _all: Array, _prompt: String,
			_skip: bool, cb: Callable) -> void: _resolve["deck_search"] = cb)
	_router.register_handler("deck_arrange", func(_cards: Array, _prompt: String,
			cb: Callable) -> void: _resolve["deck_arrange"] = cb)
	_router.register_handler("card_select", func(_matching: Array, _all: Array, _prompt: String,
			_min: int, _max: int, cb: Callable) -> void: _resolve["card_select"] = cb)
	_router.register_handler("cards_revealed", func(_cards: Array, _title: String,
			cb: Callable) -> void: _resolve["cards_revealed"] = cb)
	_router.register_handler("monster_rankup", func(_monsters: Array, _valid: Array[int], _prompt: String,
			cb: Callable) -> void: _resolve["monster_rankup"] = cb)


## The router's session's view: watched from `viewer`, the other seat filled
## as `other`.
func _watch_from(viewer: int, other: TableView.SeatKind) -> void:
	var fills: Array[TableView.Fill] = []
	for seat in range(2):
		fills.append(TableView.Fill.new(TableView.SeatKind.LOCAL if seat == viewer else other))
	_router.session.table.bind(fills, viewer)


func _only_answer_seat() -> int:
	assert_int(_answers.size()).is_equal(1)
	return _answers[0].seat if _answers.size() == 1 else -99


func test_a_deck_search_answer_is_the_prompted_seats() -> void:
	_router._on_deck_search_requested(1, [], [], "search", true)
	(_resolve["deck_search"] as Callable).call({}, Callable())

	assert_int(_only_answer_seat()).is_equal(1)


func test_a_deck_arrange_answer_is_the_prompted_seats() -> void:
	_router._on_deck_arrange_requested(1, [], "arrange")
	(_resolve["deck_arrange"] as Callable).call([], [], Callable())

	assert_int(_only_answer_seat()).is_equal(1)


func test_a_card_select_answer_is_the_prompted_seats() -> void:
	_router._on_card_select_requested(1, [], [], "select", 0, 1)
	(_resolve["card_select"] as Callable).call([], Callable())

	assert_int(_only_answer_seat()).is_equal(1)


func test_a_reveal_dismissal_is_the_prompted_seats() -> void:
	_router._on_cards_revealed_requested(1, [], "reveal")
	(_resolve["cards_revealed"] as Callable).call(Callable())

	assert_int(_only_answer_seat()).is_equal(1)


func test_a_rankup_answer_is_the_prompted_seats() -> void:
	_router._on_monster_rankup_requested(1, [], [0], "rank up")
	(_resolve["monster_rankup"] as Callable).call(0, Callable())

	assert_int(_only_answer_seat()).is_equal(1)


func test_a_prompt_shown_by_the_client_path_is_the_local_seats() -> void:
	_watch_from(1, TableView.SeatKind.REMOTE)
	_router.show_deck_search([], [], "search", true)
	(_resolve["deck_search"] as Callable).call({}, Callable())

	assert_int(_only_answer_seat()).is_equal(1)


func test_a_networked_hosts_reveal_dismissal_answers_the_asked_seat() -> void:
	# A reveal is public: the host shows it on its own board whichever seat
	# the engine asked, and only the host's dismissal resolves it — so it
	# answers for the seat asked, the only seat the engine takes it from
	# (hunterdurbin/godzilla-sim-issue-tracker#336).
	_router.is_multiplayer = true
	_router.net = NetContext.for_room({}) # No remote peers: nothing is RPC'd
	_watch_from(0, TableView.SeatKind.REMOTE)
	_router._on_cards_revealed_requested(1, [], "reveal")
	(_resolve["cards_revealed"] as Callable).call(Callable())

	assert_int(_only_answer_seat()).is_equal(1)


# --- A gallery prompt the engine moved past (hunterdurbin/godzilla-sim-issue-tracker#336) ---

func test_a_gallery_prompt_the_engine_moved_past_hides_unanswered() -> void:
	var closed: Array[String] = []
	_router.register_closer("cards_revealed", func() -> void: closed.append("cards_revealed"))
	_router._on_cards_revealed_requested(1, [], "reveal")

	_router._on_decision_settled("cards_revealed", 1)
	assert_array(closed).is_empty() # deferred
	await get_tree().process_frame

	assert_array(closed).contains_exactly(["cards_revealed"])
	assert_array(_answers).is_empty()


func test_an_answered_or_other_seats_gallery_prompt_is_not_closed_again() -> void:
	var closed: Array[String] = []
	_router.register_closer("deck_search", func() -> void: closed.append("deck_search"))
	_router._on_deck_search_requested(1, [], [], "search", true)
	_router._on_decision_settled("deck_search", 0) # another seat's
	(_resolve["deck_search"] as Callable).call({}, Callable()) # its own answer
	_router._on_decision_settled("deck_search", 1)
	await get_tree().process_frame

	assert_array(closed).is_empty()
