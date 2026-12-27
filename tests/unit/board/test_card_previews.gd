extends GdUnitTestSuite

## The prompt previews: the row of mini cards above the prompt panel (an
## effect's source, the card being placed) and the sticky pending-effect
## preview, which joins the row or stands alone; their place at
## Head-to-head (an All Together table's: test_all_together_layout.gd) and
## the pad's hint_<i> stops (hunterdurbin/godzilla-sim-issue-tracker#368).

const SessionTree := preload("res://tests/fixtures/session_tree.gd")

const SOURCE := "EBP01-016"
const PLACED := "EBP01-044"
const PENDING := "EBP01-050"
const MINI := Vector2(72, 101)


class SpyLook extends RefCounted:
	var shown: Array[String] = []
	var hidden := 0
	var zoomed: Array[String] = []

	func show_card_preview(card: Dictionary, _mod: int = 0) -> void:
		shown.append(str(card["id"]))

	func hide_card_preview() -> void:
		hidden += 1

	func show_card_zoom(card: Dictionary, _mod: int = 0) -> void:
		zoomed.append(str(card["id"]))


class StubBoard extends Node:
	var action_prompt_panel := PanelContainer.new()
	var all_together_layout: AllTogetherLayout = null
	var look := SpyLook.new()

	func _init() -> void:
		action_prompt_panel.position = Vector2(10, 600)
		action_prompt_panel.size = Vector2(310, 50)
		add_child(action_prompt_panel)


var _board: StubBoard
var _session: GameSession
var _previews: SelectionController
var _changes: Array[int] = []


func before_test() -> void:
	var tree := SessionTree.new(self, false, StubBoard)
	_board = tree.board as StubBoard
	_session = tree.session
	_previews = SelectionController.new()
	_board.add_child(_previews)
	_previews.action_prompt_panel = _board.action_prompt_panel
	_changes.clear()
	_previews.prompt_previews_changed.connect(func() -> void: _changes.append(_previews.prompt_preview_count()))


func after_test() -> void:
	_board.free()


## The ids of the pad's stops, left to right.
func _stops() -> Array[String]:
	var ids: Array[String] = []
	for i in range(_previews.prompt_preview_count()):
		ids.append(str(_previews.prompt_preview_control(i).card_data["id"]))
	return ids


## The caption across the top of preview `card`, "" for none.
func _caption(card: Control) -> String:
	for child in card.get_children():
		if child is Label and child.z_index == BoardZ.CAPTION:
			return (child as Label).text
	return ""


## The pending-effect preview standing alone, null when it does not.
func _standalone() -> Control:
	for child in _previews.get_children():
		if child.has_meta("stack_hover_box") and not child.is_queued_for_deletion():
			return child
	return null


## The deferred positioner has run.
func _settle() -> void:
	for _i in range(3):
		await get_tree().process_frame


func test_the_source_sits_left_captioned_and_the_placed_card_right() -> void:
	_previews.show_prompt_previews(SOURCE, PLACED)

	assert_array(_stops()).is_equal([SOURCE, PLACED])
	assert_str(_caption(_previews.prompt_preview_control(0))).is_equal(tr("STR_GB_EFFECT_SOURCE"))
	assert_str(_caption(_previews.prompt_preview_control(1))).is_empty()
	assert_array(_changes).is_equal([2])


func test_one_preview_alone_has_no_caption() -> void:
	_previews.show_prompt_previews(SOURCE, "")
	assert_array(_stops()).is_equal([SOURCE])
	assert_str(_caption(_previews.prompt_preview_control(0))).is_empty()


func test_the_same_card_twice_shows_once() -> void:
	_previews.show_prompt_previews(SOURCE, SOURCE)
	assert_array(_stops()).is_equal([SOURCE])


func test_no_known_card_shows_no_row() -> void:
	_previews.show_prompt_previews("", "NO-SUCH-CARD")
	assert_array(_stops()).is_empty()
	assert_array(_changes).is_empty()
	assert_object(_previews.prompt_preview_control(0)).is_null()


## Hidden until it is placed (no flash at the top left), then its bottom
## left sits 6 above the prompt panel.
func test_the_row_goes_just_above_the_prompt_panel() -> void:
	_previews.show_prompt_previews(SOURCE, PLACED)
	var row := _previews.prompt_preview_control(0).get_parent() as Control
	assert_bool(row.visible).is_false()

	await _settle()

	assert_bool(row.visible).is_true()
	assert_vector(_previews.prompt_preview_control(0).size).is_equal(MINI)
	assert_vector(row.global_position).is_equal_approx(Vector2(10, 600 - MINI.y - 6), Vector2(0.01, 0.01))


func test_clearing_the_row_drops_its_stops_and_the_big_preview() -> void:
	_previews.show_prompt_previews(SOURCE, PLACED)
	_previews.clear_prompt_previews()

	assert_array(_stops()).is_empty()
	assert_array(_changes).is_equal([2, 0])
	assert_int(_board.look.hidden).is_equal(1)
	_previews.clear_prompt_previews() # none up: nothing to announce
	assert_array(_changes).is_equal([2, 0])


func test_hover_mirrors_a_preview_and_a_click_zooms_it() -> void:
	_previews.show_prompt_previews(SOURCE, "")
	var card := _previews.prompt_preview_control(0)
	card.mouse_entered.emit()
	card.card_clicked.emit(card)
	card.mouse_exited.emit()

	assert_array(_board.look.shown).is_equal([SOURCE])
	assert_array(_board.look.zoomed).is_equal([SOURCE])
	assert_int(_board.look.hidden).is_equal(1)


# --- The sticky pending-effect preview ---

## Alone it stands where the row would, captioned, and is no pad stop.
func test_the_pending_effect_stands_alone_with_no_row() -> void:
	_previews.show_stack_hover_preview(PENDING)
	var box := _standalone()
	assert_object(box).is_not_null()
	assert_bool(box.visible).is_false()
	assert_array(_stops()).is_empty()

	await _settle()

	assert_bool(box.visible).is_true()
	assert_vector(box.global_position).is_equal_approx(Vector2(10, 600 - MINI.y - 6), Vector2(0.01, 0.01))
	assert_str(_caption(box.get_child(0))).is_equal(tr("STR_GB_PENDING_EFFECT"))
	assert_vector(box.get_child(0).size).is_equal(MINI)


## The next hovered row changes the card in place (a new one would flash).
func test_another_pending_effect_swaps_in_place() -> void:
	_previews.show_stack_hover_preview(PENDING)
	var card := _standalone().get_child(0)
	_previews.show_stack_hover_preview(SOURCE)

	assert_object(_standalone().get_child(0)).is_same(card)
	assert_str(str(card.card_data["id"])).is_equal(SOURCE)


func test_an_unknown_or_empty_pending_effect_changes_nothing() -> void:
	_previews.show_stack_hover_preview(PENDING)
	_previews.show_stack_hover_preview("")
	_previews.show_stack_hover_preview("NO-SUCH-CARD")
	assert_str(str(_standalone().get_child(0).card_data["id"])).is_equal(PENDING)


func test_the_pending_effect_joins_a_row_already_up_as_its_last_stop() -> void:
	_previews.show_prompt_previews(SOURCE, PLACED)
	_previews.show_stack_hover_preview(PENDING)

	assert_array(_stops()).is_equal([SOURCE, PLACED, PENDING])
	assert_str(_caption(_previews.prompt_preview_control(2))).is_equal(tr("STR_GB_PENDING_EFFECT"))
	assert_object(_standalone()).is_null()
	assert_array(_changes).is_equal([2, 3])


## A row opening over the lone preview takes it in; a row going leaves it
## standing alone again.
func test_the_pending_effect_moves_into_a_new_row_and_out_of_a_cleared_one() -> void:
	_previews.show_stack_hover_preview(PENDING)
	_previews.show_prompt_previews(SOURCE, "")
	assert_array(_stops()).is_equal([SOURCE, PENDING])
	assert_object(_standalone()).is_null()

	_previews.clear_prompt_previews()
	assert_array(_stops()).is_empty()
	await _settle()

	assert_str(str(_standalone().get_child(0).card_data["id"])).is_equal(PENDING)
	assert_bool(_standalone().visible).is_true()


## One prompt's row straight after another's keeps the pending effect in it.
func test_the_pending_effect_follows_the_next_row() -> void:
	_previews.show_prompt_previews(SOURCE, "")
	_previews.show_stack_hover_preview(PENDING)
	_previews.show_prompt_previews(PLACED, "")
	await _settle()

	assert_array(_stops()).is_equal([PLACED, PENDING])
	assert_object(_standalone()).is_null()


func test_the_pending_effect_stays_until_it_leaves_the_stack() -> void:
	_previews.show_prompt_previews(SOURCE, "")
	_previews.show_stack_hover_preview(PENDING)
	_previews.prune_stack_hover_preview([SOURCE, PENDING])
	assert_array(_stops()).is_equal([SOURCE, PENDING])

	_previews.prune_stack_hover_preview([SOURCE])
	assert_array(_stops()).is_equal([SOURCE])
	assert_array(_changes).is_equal([1, 2, 1])


func test_a_match_reset_clears_the_row_and_the_pending_effect() -> void:
	_previews.show_prompt_previews(SOURCE, PLACED)
	_previews.show_stack_hover_preview(PENDING)

	_session.reset_match()
	await _settle()

	assert_array(_stops()).is_empty()
	assert_object(_standalone()).is_null()
