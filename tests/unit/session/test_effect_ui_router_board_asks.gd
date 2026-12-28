extends GdUnitTestSuite

## EffectUIRouter opens each board ask through the board's asks
## (hunterdurbin/godzilla-sim-issue-tracker#278): `open_board_ask` is the one
## opener the host's local route and the client port share, and hands the
## key to `board_asks.open_kind` (BoardAsks builds the ask:
## tests/unit/board/test_board_asks_kinds.gd). One off-turn cue rule serves
## the asks that cue and the rank-up overlay: it plays when the prompted
## seat is not the turn seat (`GameSession.match`).

## Stands in for BoardAsks, duck-typed as the router holds it: records what
## it is asked to open; `cueing` are the kinds that cue off turn.
class FakeAsks:
	extends Node

	var opened: Array = [] # [kind, seat, args] per open_kind
	var cueing: Array[String] = ["hand_discard"]

	func open_kind(kind: String, seat: int, args: Array) -> void:
		opened.append([kind, seat, args])

	func cues_off_turn(kind: String) -> bool:
		return kind in cueing

	func is_open(kind: StringName) -> bool:
		return not opened.is_empty() and opened.back()[0] == String(kind)


var _router: EffectUIRouter
var _asks: FakeAsks
var _cues := 0


func before_test() -> void:
	# Not added to the tree: its _ready binds to a GameSession parent. A
	# local two-player game (hotseat), watched from seat 0.
	_router = auto_free(EffectUIRouter.new())
	_router.session = auto_free(GameSession.new()) # No effect resolving: no source card
	var fills: Array[TableView.Fill] = []
	for _seat in range(2):
		fills.append(TableView.Fill.new(TableView.SeatKind.LOCAL))
	_router.session.table.bind(fills, 0)
	_asks = auto_free(FakeAsks.new())
	_router.board_asks = _asks
	_cues = 0
	_router.play_cue = func() -> void: _cues += 1
	_router.register_handler("monster_rankup", func(_monsters: Array, _valid: Array[int], _prompt: String,
			_cb: Callable) -> void: pass)


## Whose turn it is: the session's MatchView's (no engine here, so a
## client's last state broadcast).
func _turn_is(seat: int) -> void:
	_router.session.client_match.apply_snapshot({"current_player_id": seat}, 0)


func test_every_board_ask_key_is_a_board_asks_kind() -> void:
	assert_array(EffectUIRouter._BOARD_ASK_KEYS).contains_exactly_in_any_order(BoardAsks.KINDS.keys())


func test_open_board_ask_hands_the_kind_seat_and_args_to_the_asks() -> void:
	_router.open_board_ask("choice", 1, [["yes", "no"], "choose", ["", ""], [{}, {}], []])

	assert_int(_asks.opened.size()).is_equal(1)
	if _asks.opened.size() == 1:
		assert_array(_asks.opened[0]).is_equal(["choice", 1, [["yes", "no"], "choose", ["", ""], [{}, {}], []]])


func test_a_cueing_ask_cues_only_off_its_seats_turn() -> void:
	_turn_is(0)
	_router.open_board_ask("hand_discard", 1, [2, ""])
	assert_int(_cues).is_equal(1)

	_router.open_board_ask("hand_discard", 0, [2, ""])
	assert_int(_cues).is_equal(1)


func test_a_quiet_ask_never_cues() -> void:
	_turn_is(0)
	_router.open_board_ask("zone_target", 1, [1, [0, 2], "pick a zone", false, "", ""])

	assert_int(_cues).is_equal(0)
	assert_int(_asks.opened.size()).is_equal(1)


func test_no_session_means_no_cue() -> void:
	_router.session = null
	_router.open_board_ask("hand_discard", 1, [2, ""])

	assert_int(_cues).is_equal(0)


func test_a_local_seats_engine_prompt_opens_its_ask() -> void:
	_router._on_hand_discard_requested(0, 2)

	assert_int(_asks.opened.size()).is_equal(1)
	if _asks.opened.size() == 1:
		assert_array(_asks.opened[0]).is_equal(["hand_discard", 0, [2, ""]])


## Hotseat, watched from seat 0: the rank-up cue follows the prompted seat,
## not the viewer (hunterdurbin/godzilla-sim-issue-tracker#285).
func test_rankup_on_the_prompted_seats_own_turn_does_not_cue() -> void:
	_turn_is(1)
	_router._on_monster_rankup_requested(1, [], [0], "rank up")

	assert_int(_cues).is_equal(0)


func test_rankup_for_a_seat_off_its_turn_cues() -> void:
	_turn_is(1)
	_router._on_monster_rankup_requested(0, [], [0], "rank up")

	assert_int(_cues).is_equal(1)


func test_rankup_for_the_other_seat_off_its_turn_cues() -> void:
	_turn_is(0)
	_router._on_monster_rankup_requested(1, [], [0], "rank up")

	assert_int(_cues).is_equal(1)


## A rank-up RPC'd to a client (no seat) is the viewer's.
func test_rankup_with_no_seat_cues_off_the_viewers_turn() -> void:
	_turn_is(1)
	_router.show_monster_rankup([], [0], "rank up")

	assert_int(_cues).is_equal(1)


## What the board says of a prompt the host sends again
## (hunterdurbin/godzilla-sim-issue-tracker#412).
func test_a_board_prompt_shows_while_its_ask_is_open() -> void:
	_router.open_board_ask("hand_discard", 0, [2, ""])

	assert_bool(_router.shows_prompt(&"hand_discard")).is_true()
	assert_bool(_router.shows_prompt(&"zones_target")).is_false()
	assert_bool(_router.shows_prompt(&"action_context")).is_false()
	assert_bool(_router.shows_prompt(&"confirmation")).is_false()


func test_a_gallery_prompt_shows_until_its_answer_is_accepted() -> void:
	var accept := [false]
	_router.answer_sink = func(_intent: BoardIntent, close: Callable) -> bool:
		if accept[0]:
			close.call()
		return accept[0]
	assert_bool(_router.shows_prompt(&"monster_rankup")).is_false()
	_router.show_monster_rankup([], [0], "rank up", 0)
	_router._answer_monster_rankup(0, Callable(), 0)
	assert_bool(_router.shows_prompt(&"monster_rankup")).is_true()

	accept[0] = true
	_router._answer_monster_rankup(0, Callable(), 0)
	assert_bool(_router.shows_prompt(&"monster_rankup")).is_false()
