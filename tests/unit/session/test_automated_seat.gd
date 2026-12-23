extends GdUnitTestSuite

## An automated seat (the bot, or a lesson's scripted seat) never sees a
## prompt on the local board: EffectUIRouter skips its gallery prompts and
## auto-acknowledges its reveals (the board prompts are SelectionController's,
## which runs the same check), so whatever drives that seat answers. A bot
## seat's reveal is left to the bot, which dismisses it after its pause
## (hunterdurbin/godzilla-sim-issue-tracker#329; #186;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 4, 14; ADR 0009).


const HUMAN := 0
const SCRIPTED := 1
const _CARDS: Array[Dictionary] = [{"id": "A"}, {"id": "B"}]
const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _tree: SessionTree
var _session: GameSession
var _router: EffectUIRouter
var _shown: Array = []


func before_test() -> void:
	_shown = []
	_tree = SessionTree.new(self, true)
	_session = _tree.session
	_router = _tree.router
	_router.register_handler("card_select", func(matching: Array, _all: Array, _prompt: String, _min: int, _max: int, _resolve: Callable) -> void:
		_shown.append(["card_select", matching]))
	_router.register_handler("cards_revealed", func(cards: Array, _title: String, _resolve: Callable) -> void:
		_shown.append(["cards_revealed", cards]))


func after_test() -> void:
	_tree.board.free()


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


func test_a_bot_seat_reveal_is_left_to_the_bot() -> void:
	var fills: Array[TableView.Fill] = [TableView.Fill.new(TableView.SeatKind.LOCAL),
			TableView.Fill.new(TableView.SeatKind.BOT)]
	_session.table.bind(fills, HUMAN)
	_session.start_host_session(CardData, HUMAN, {}, SessionConfig.new())
	var bot: BotPlayer = _session.setup_bots(HUMAN)[0]
	bot.config.action_delay = 0.0
	var pin: SignalPlayerInput = _session.player_input
	var resolved := [false]
	pin.cards_revealed_requested.connect(func(_p: int, _c: Array, _t: String) -> void: pass)

	var ack := func() -> void:
		await pin.acknowledge_reveal(bot.bot_player_id, [] as Array[Dictionary], "revealed")
		resolved[0] = true
	ack.call()

	# Not resolved during the ask: the router leaves it to the bot.
	assert_bool(resolved[0]).is_false()
	assert_array(pin.pending_kinds()).contains_exactly(["cards_revealed"])
	for _i in 30:
		if resolved[0]:
			break
		await get_tree().process_frame
	assert_bool(resolved[0]).is_true()
	assert_array(_shown).is_empty()
	_session.discard_match()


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
