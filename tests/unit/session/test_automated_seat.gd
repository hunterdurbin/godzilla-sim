extends GdUnitTestSuite

## An automated seat (the bot, or a lesson's scripted seat) never sees a
## prompt on the local board: EffectUIRouter skips its gallery prompts and
## auto-acknowledges its reveals (the board prompts are SelectionController's,
## which runs the same check), so whatever drives that seat answers
## (hunterdurbin/godzilla-sim-issue-tracker#186;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 4, 14; ADR 0009).


## The one board field the session layer reads.
class StubBoard extends Node:
	var local_player_id: int = 0


const HUMAN := 0
const SCRIPTED := 1
const _CARDS: Array[Dictionary] = [{"id": "A"}, {"id": "B"}]

var _board: StubBoard
var _session: GameSession
var _router: EffectUIRouter
var _shown: Array = []


func before_test() -> void:
	_shown = []
	_board = StubBoard.new()
	_board.name = "GameBoard"
	_session = GameSession.new()
	_session.name = "GameSession"
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	_session.add_child(sync)
	_router = EffectUIRouter.new()
	_router.name = "EffectUIRouter"
	_session.add_child(_router)
	_board.add_child(_session)
	add_child(_board)
	_router.register_handler("card_select", func(matching: Array, _all: Array, _prompt: String, _min: int, _max: int, _resolve: Callable) -> void:
		_shown.append(["card_select", matching]))
	_router.register_handler("cards_revealed", func(cards: Array, _title: String, _resolve: Callable) -> void:
		_shown.append(["cards_revealed", cards]))


func after_test() -> void:
	_board.free()


## A lesson's session: started from a snapshot (lessons always load one)
## with seat 1 scripted.
func _start_lesson() -> void:
	var cfg := SessionConfig.new()
	cfg.is_lesson = true
	cfg.scripted_seats = [SCRIPTED] as Array[int]
	_session.start_host_session(CardData, HUMAN, {"turn_number": 3}, cfg)


func test_a_scripted_seat_is_automated_and_the_human_is_not() -> void:
	_start_lesson()

	assert_bool(_session.is_automated_seat(SCRIPTED)).is_true()
	assert_bool(_session.is_automated_seat(HUMAN)).is_false()


func test_a_solo_hotseat_has_no_automated_seat() -> void:
	_session.start_host_session(CardData, HUMAN, {"turn_number": 3}, SessionConfig.new())

	assert_bool(_session.is_automated_seat(0)).is_false()
	assert_bool(_session.is_automated_seat(1)).is_false()


func test_the_scripted_seat_card_select_never_reaches_the_board() -> void:
	_start_lesson()

	_session.player_input.card_select_requested.emit(SCRIPTED, _CARDS, _CARDS, "pick", 1, 1)

	assert_array(_shown).is_empty()


func test_the_human_card_select_still_reaches_the_board() -> void:
	_start_lesson()

	_session.player_input.card_select_requested.emit(HUMAN, _CARDS, _CARDS, "pick", 1, 1)

	assert_int(_shown.size()).is_equal(1)
	if _shown.size() == 1:
		assert_array(_shown[0][1]).contains_exactly(_CARDS)


func test_the_scripted_seat_reveal_is_acknowledged_without_the_board() -> void:
	_start_lesson()
	var pin: SignalPlayerInput = _session.player_input

	pin.acknowledge_reveal(SCRIPTED, [] as Array[Dictionary], "revealed")

	assert_array(_shown).is_empty()
	assert_array(pin.pending_kinds()).is_empty()


func test_a_lesson_config_from_the_singletons_scripts_the_opponent_seat() -> void:
	var saved_mode := NetworkManager.mode
	NetworkManager.mode = NetworkManager.Mode.LESSON

	var cfg := SessionConfig.from_singletons()
	NetworkManager.mode = saved_mode

	assert_bool(cfg.is_lesson).is_true()
	assert_array(cfg.scripted_seats).contains_exactly([SCRIPTED])


func test_a_solo_config_from_the_singletons_scripts_no_seat() -> void:
	var saved_mode := NetworkManager.mode
	NetworkManager.mode = NetworkManager.Mode.SOLO

	var cfg := SessionConfig.from_singletons()
	NetworkManager.mode = saved_mode

	assert_bool(cfg.is_lesson).is_false()
	assert_array(cfg.scripted_seats).is_empty()
