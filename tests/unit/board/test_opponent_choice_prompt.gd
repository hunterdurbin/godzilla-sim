extends GdUnitTestSuite

## The All Together choose-opponent prompt (hunterdurbin/godzilla-sim-issue-tracker#232):
## which candidate's board a point lands on, where the controller cursor
## lands, and — on a fake board — a click on a lit card answering the board
## and the zone, the remembered card's one use, and the prompt following the
## engine's `choices`.

const RECTS := {
	1: Rect2(10, 0, 400, 200),
	2: Rect2(420, 0, 400, 200),
	3: Rect2(830, 0, 400, 200),
}


func _rects() -> Dictionary[int, Rect2]:
	var out: Dictionary[int, Rect2] = {}
	out.assign(RECTS)
	return out


func _zones(entries: Dictionary) -> Dictionary[int, Array]:
	var out: Dictionary[int, Array] = {}
	out.assign(entries)
	return out


func test_a_point_on_a_candidates_board_names_that_seat() -> void:
	var rects := _rects()
	assert_int(OpponentChoicePrompt.seat_at(Vector2(20, 10), rects)).is_equal(1)
	assert_int(OpponentChoicePrompt.seat_at(Vector2(500, 150), rects)).is_equal(2)
	assert_int(OpponentChoicePrompt.seat_at(Vector2(1229, 199), rects)).is_equal(3)


func test_a_point_off_every_candidate_names_no_seat() -> void:
	var rects := _rects()
	assert_int(OpponentChoicePrompt.seat_at(Vector2(415, 10), rects)).is_equal(-1) # the gap
	assert_int(OpponentChoicePrompt.seat_at(Vector2(500, 400), rects)).is_equal(-1) # your board
	assert_int(OpponentChoicePrompt.seat_at(Vector2(500, 100), {} as Dictionary[int, Rect2])).is_equal(-1)


func test_cursor_lands_on_the_first_lit_zone_of_a_target_pick() -> void:
	var zones := _zones({2: [4, 1], 3: [0]})
	assert_that(OpponentChoicePrompt.landing([2, 3] as Array[int], zones)).is_equal(Vector2i(2, 1))
	assert_that(OpponentChoicePrompt.landing([3, 2] as Array[int], zones)).is_equal(Vector2i(3, 0))


func test_cursor_lands_mid_board_on_the_first_candidate_without_lit_zones() -> void:
	# A player pick (SINGLE opponent, counter tie): no zones are lit; Zone 3,
	# the middle of the board's line by the screen's top edge.
	assert_that(OpponentChoicePrompt.landing([2, 3] as Array[int], _zones({}))).is_equal(Vector2i(2, 2))
	assert_that(OpponentChoicePrompt.landing([] as Array[int], _zones({}))).is_equal(Vector2i(-1, -1))


# --- On a fake board -----------------------------------------------------------

## The GameBoard API OpponentChoicePrompt uses, on a bare Control.
const FAKE_BOARD_SOURCE := """extends Control
var boards: Dictionary = {}
var input_router: Object
var card_select_prompt := Label.new()
var action_prompt_panel := Control.new()
var announced: Array = []
var step_buttons_shown := true
func board_for(seat: int) -> Control:
	return boards.get(seat, null)
func announce_prompt(mode: String, valid: Array[int]) -> void:
	announced.append([mode, valid.duplicate()])
func disable_action_buttons() -> void:
	pass
func translated_text(text: String) -> String:
	return text
func set_step_buttons_shown(on: bool) -> void:
	step_buttons_shown = on
"""

## A PlayerBoard's choose-opponent surface: a playmat rect and 8 zones of
## 40x40 along its top, zone z at x = 10 + 45 z.
const FAKE_PLAYER_BOARD_SOURCE := """extends Control
var rect := Rect2()
var ring: int = 0
var lit: Array[int] = []
var picked: Array[int] = []
func playmat_global_rect() -> Rect2:
	return rect
func zone_drawn_rect(zone: int) -> Rect2:
	return Rect2(rect.position + Vector2(10 + 45 * zone, 10), Vector2(40, 40))
func set_choice_ring(r: int) -> void:
	ring = r
func highlight_valid_zones(zones: Array[int]) -> void:
	lit = zones.duplicate()
func set_zone_picked(zone: int, on: bool) -> void:
	if on and zone not in picked:
		picked.append(zone)
	elif not on:
		picked.erase(zone)
"""

## Records submitted intents; runs `before_run` and accepts unless `refuse`.
class FakeRouter:
	extends RefCounted
	var submitted: Array[BoardIntent] = []
	var refuse := false

	func allows(_probe: BoardIntent) -> bool:
		return true

	func submit(intent: BoardIntent, before_run: Callable = Callable()) -> bool:
		if refuse:
			return false
		if before_run.is_valid():
			before_run.call()
		submitted.append(intent)
		return true


var _board: Control
var _router: FakeRouter
var _prompt: OpponentChoicePrompt


func before_test() -> void:
	var board_script := GDScript.new()
	board_script.source_code = FAKE_BOARD_SOURCE
	board_script.reload()
	var pboard_script := GDScript.new()
	pboard_script.source_code = FAKE_PLAYER_BOARD_SOURCE
	pboard_script.reload()
	_board = auto_free(Control.new())
	_board.set_script(board_script)
	_router = FakeRouter.new()
	_board.input_router = _router
	for seat: int in RECTS:
		var pboard := Control.new()
		pboard.set_script(pboard_script)
		pboard.rect = RECTS[seat]
		_board.add_child(pboard)
		_board.boards[seat] = pboard
	_prompt = OpponentChoicePrompt.new()
	_board.add_child(_prompt)
	add_child(_board)


func after_test() -> void:
	if is_instance_valid(_board):
		_board.card_select_prompt.free()
		_board.action_prompt_panel.free()


## A GvKG-style pick: seat -> lit zones, one card picked, three to pick.
func _open_target_pick(choices: Array[int], zones: Dictionary) -> void:
	var pick := TargetBoardPick.new()
	pick.zones.assign(zones)
	pick.picked = [Vector2i(1, 5)] as Array[Vector2i]
	pick.count = 3
	_prompt.show_prompt(0, choices, "Destroy", PlayerInput.OpponentChoice.TARGET_BOARD, pick)


func _zone_center(seat: int, zone: int) -> Vector2:
	return (_board.boards[seat].zone_drawn_rect(zone) as Rect2).get_center()


func test_a_click_on_a_lit_card_answers_its_board_and_its_zone() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	assert_array(_board.boards[2].lit).is_equal([1, 4])

	assert_bool(_prompt.press_at(_zone_center(2, 4))).is_true()

	assert_int(_router.submitted.size()).is_equal(1)
	if _router.submitted.is_empty():
		return
	var answer: BoardIntent = _router.submitted[0]
	assert_int(answer.kind).is_equal(BoardIntent.Kind.ANSWER)
	assert_str(answer.prompt).is_equal("opponent_choice")
	assert_int(int(answer.value)).is_equal(2)
	assert_bool(_prompt.is_open).is_false()
	# The zone prompt that follows on that board takes the card.
	assert_int(_prompt.take_pre_pick(2, [1, 4] as Array[int])).is_equal(4)


func test_a_click_elsewhere_on_a_candidates_board_answers_the_board_alone() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	# Zone 7 of seat 3's board is not lit: the board is answered, no card.
	assert_bool(_prompt.press_at(_zone_center(3, 6))).is_true()
	assert_int(_router.submitted.size()).is_equal(1)
	if _router.submitted.is_empty():
		return
	assert_int(int(_router.submitted[0].value)).is_equal(3)
	assert_int(_prompt.take_pre_pick(3, [0, 6] as Array[int])).is_equal(-1)


func test_the_remembered_card_answers_only_its_own_board_and_zone_once() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	_prompt.press_at(_zone_center(2, 4))
	# Another board: ignored — and used up.
	assert_int(_prompt.take_pre_pick(1, [4] as Array[int])).is_equal(-1)
	assert_int(_prompt.take_pre_pick(2, [4] as Array[int])).is_equal(-1)

	# A zone the prompt does not take: ignored — and used up.
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	_prompt.press_at(_zone_center(2, 4))
	assert_int(_prompt.take_pre_pick(2, [1] as Array[int])).is_equal(-1)
	assert_int(_prompt.take_pre_pick(2, [4] as Array[int])).is_equal(-1)


func test_a_reset_forgets_the_remembered_card() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	_prompt.press_at(_zone_center(1, 2))
	_prompt.close() # a rematch reset
	assert_int(_prompt.take_pre_pick(1, [2] as Array[int])).is_equal(-1)


func test_a_refused_answer_keeps_the_prompt_open_and_remembers_nothing() -> void:
	_open_target_pick([1, 2, 3] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	_router.refuse = true
	assert_bool(_prompt.press_at(_zone_center(2, 1))).is_true()
	assert_bool(_prompt.is_open).is_true()
	assert_int(_prompt.take_pre_pick(2, [1] as Array[int])).is_equal(-1)


func test_only_the_boards_the_engine_offers_are_candidates() -> void:
	# The pick still holds seat 3's card, but the engine no longer offers its
	# board (e.g. one card per opponent): not lit, not ringed, not clickable.
	_open_target_pick([1, 2] as Array[int], {1: [2], 2: [1, 4], 3: [0]})
	assert_array(_prompt.lit_zones.keys()).contains_exactly_in_any_order([1, 2])
	assert_array(_board.boards[3].lit).is_empty()
	assert_int(_board.boards[3].ring).is_equal(0)
	assert_bool(_prompt.press_at(_zone_center(3, 0))).is_false()
	assert_bool(_prompt.choose(3, 0)).is_false()
	assert_array(_router.submitted).is_empty()


func test_the_picked_cards_show_and_the_hint_counts_them() -> void:
	_open_target_pick([1, 2] as Array[int], {1: [2], 2: [1, 4]})
	assert_array(_board.boards[1].picked).is_equal([5])
	assert_str(_board.card_select_prompt.text).contains(tr("STR_GB_PICKED_PROGRESS_FMT") % [1, 3])
	_prompt.close()
	assert_array(_board.boards[1].picked).is_empty()


func test_the_cancel_confirm_row_is_blanked_while_the_prompt_is_open() -> void:
	_prompt.show_prompt(0, [1, 2] as Array[int], "Choose", PlayerInput.OpponentChoice.PLAYER)
	assert_bool(_board.step_buttons_shown).is_false()
	assert_array(_board.announced.back()).is_equal(["opponent_choice", [1, 2]])
	_prompt.choose(2)
	assert_bool(_board.step_buttons_shown).is_true()
	assert_array(_board.announced.back()).is_equal(["none", []])
