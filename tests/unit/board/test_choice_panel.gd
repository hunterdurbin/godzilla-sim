extends GdUnitTestSuite

## The choice panel's opening and closing on a stub board: what it hides,
## dims and locks around itself, where its bottom goes, what a press and a
## hover do, and the preview of the card behind an option
## (hunterdurbin/godzilla-sim-issue-tracker#368). Its size on the real board:
## tests/ui/ChoicePanelGeometryTest.tscn.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")

const CARD_A := "EBP01-016"
const CARD_B := "EBP01-044"
const LOC := {"player_id": 0, "kind": "zone", "index": 2}


class StubLook extends RefCounted:
	func show_card_preview(_card: Dictionary, _mod: int = 0) -> void:
		pass

	func hide_card_preview() -> void:
		pass

	func show_card_zoom(_card: Dictionary, _mod: int = 0) -> void:
		pass


class StubStack extends EffectStackPanel:
	var ids: Array = []

	func _ready() -> void:
		pass # No board scene.

	func stack_base_ids() -> Array:
		return ids


class SpyRouter extends RefCounted:
	var pressed: Array[int] = []

	func choice_option_pressed(index: int) -> void:
		pressed.append(index)


class SpyHighlights extends RefCounted:
	var calls: Array = []

	func set_card_attention(loc: Dictionary, on: bool) -> void:
		calls.append([loc, on])


class SpyLogChat extends RefCounted:
	var dimmed := false

	func set_prompt_dim(on: bool) -> void:
		dimmed = on


class StubMobile extends RefCounted:
	var is_mobile_layout := false


class StubBoard extends Control:
	var action_prompt_panel := PanelContainer.new()
	var all_together_layout: AllTogetherLayout = null
	var hand_toggle_button := Button.new()
	var sort_hand_button := Button.new()
	var effect_stack := StubStack.new()
	var look := StubLook.new()
	var input_router := SpyRouter.new()
	var highlights := SpyHighlights.new()
	var log_chat := SpyLogChat.new()
	var mobile := StubMobile.new()
	var action_buttons_shown := true

	func _init() -> void:
		for node: Node in [action_prompt_panel, hand_toggle_button, sort_hand_button, effect_stack]:
			add_child(node)
		hand_toggle_button.visible = false
		sort_hand_button.visible = false

	func set_action_buttons_visible(vis: bool) -> void:
		action_buttons_shown = vis

	func translated_text(text: String) -> String:
		return "<%s>" % text


var _board: StubBoard
var _panel: SelectionController


func before_test() -> void:
	var tree := SessionTree.new(self, false, StubBoard)
	_board = tree.board as StubBoard
	_panel = SelectionController.new()
	_board.add_child(_panel)
	_panel.action_prompt_panel = _board.action_prompt_panel


func after_test() -> void:
	_board.free()


func _open(card_ids: Array[String] = ["", ""], source_refs: Array = []) -> void:
	_panel.open_choice_panel(["one", "two"] as Array[String], "Pick", card_ids, source_refs)


## The panel on screen, null for none.
func _shown() -> Control:
	return _panel.choice_panel()


func _buttons() -> Array[Button]:
	return _panel.choice_panel().buttons


## The ids of the prompt previews.
func _previewed() -> Array[String]:
	var ids: Array[String] = []
	for i in range(_panel.prompt_preview_count()):
		ids.append(str(_panel.prompt_preview_control(i).card_data["id"]))
	return ids


## The card of the pending-effect preview standing alone, "" for none.
func _pending() -> String:
	for child in _panel.get_children():
		if child.has_meta("stack_hover_box") and not child.is_queued_for_deletion():
			return str(child.get_child(0).card_data["id"])
	return ""


func test_opening_hides_the_action_buttons_and_dims_the_log() -> void:
	_open()
	assert_bool(_shown().is_visible_in_tree()).is_true()
	assert_array(_buttons().map(func(b: Button) -> String: return b.text)).is_equal(["<one>", "<two>"])
	assert_str((_shown().get_node("ChoiceInner/ChoiceHeader") as Label).text).is_equal("<Pick>")
	assert_bool(_board.action_buttons_shown).is_false()
	assert_bool(_board.log_chat.dimmed).is_true()


func test_closing_brings_the_board_back() -> void:
	_open([CARD_A, CARD_B])
	_board.action_prompt_panel.visible = true
	_panel.close_choice_panel()

	assert_object(_shown()).is_null()
	assert_array(_previewed()).is_empty()
	assert_bool(_board.action_prompt_panel.visible).is_false()
	assert_array(_board.highlights.calls).is_equal([[{}, false]])
	assert_bool(_board.log_chat.dimmed).is_false()
	assert_bool(_board.action_buttons_shown).is_true()


## With none up nothing is touched: the prompt row may be another ask's.
func test_closing_with_none_up_does_nothing() -> void:
	_board.action_prompt_panel.visible = true
	_board.action_buttons_shown = false
	_panel.close_choice_panel()

	assert_bool(_board.action_prompt_panel.visible).is_true()
	assert_bool(_board.action_buttons_shown).is_false()
	assert_array(_board.highlights.calls).is_empty()


## A choice opened in the frame the last one closed (or over it) starts
## clean: one panel on the board, its own options enabled.
func test_a_choice_opened_in_the_same_frame_replaces_the_last() -> void:
	_open()
	_panel.offer_choice_options([] as Array[int])
	var first := _shown()
	_open()
	assert_object(_shown()).is_not_same(first)
	assert_bool(first.is_inside_tree()).is_false()
	assert_array(_buttons().map(func(b: Button) -> bool: return b.disabled)).is_equal([false, false])
	for _i in range(3):
		await get_tree().process_frame
	assert_bool(_shown().is_visible_in_tree()).is_true()
	assert_bool(_board.action_buttons_shown).is_false()


func test_offering_enables_only_the_offered_options() -> void:
	_panel.offer_choice_options([0] as Array[int]) # none up: nothing
	_open()
	_panel.offer_choice_options([1] as Array[int])
	assert_array(_buttons().map(func(b: Button) -> bool: return b.disabled)).is_equal([true, false])


func test_a_press_is_the_routers_choice_option() -> void:
	_open()
	_buttons()[1].pressed.emit()
	assert_array(_board.input_router.pressed).is_equal([1])


## Its bottom: 12 off the screen's edge, 130 at the mobile layout, and
## always 8 above a hand button on screen.
func test_the_bottom_edge_clears_the_hand_buttons() -> void:
	var screen := _board.get_viewport_rect().size.y
	_open()
	assert_float(_shown().offset_bottom).is_equal(screen - 12.0)

	_board.mobile.is_mobile_layout = true
	_open()
	assert_float(_shown().offset_bottom).is_equal(screen - 130.0)

	_board.sort_hand_button.position = Vector2(0, 300)
	_board.sort_hand_button.visible = true
	_open()
	assert_float(_shown().offset_bottom).is_equal(292.0)


func test_a_hovered_option_pulses_its_card_on_the_board() -> void:
	_open(["", ""], [{}, LOC])
	_buttons()[0].mouse_entered.emit()
	assert_array(_board.highlights.calls).is_empty()
	_buttons()[1].mouse_entered.emit()
	_buttons()[1].mouse_exited.emit()
	assert_array(_board.highlights.calls).is_equal([[LOC, true], [LOC, false]])


# --- The preview of the card behind an option ---

func test_the_first_option_with_a_card_is_previewed_and_hover_retargets_it() -> void:
	_open(["", CARD_A])
	assert_array(_previewed()).is_equal([CARD_A])

	_open([CARD_A, CARD_B])
	var card := _panel.prompt_preview_control(0)
	_buttons()[1].mouse_entered.emit()
	assert_array(_previewed()).is_equal([CARD_B])
	assert_object(_panel.prompt_preview_control(0)).is_same(card)


func test_text_only_options_preview_nothing() -> void:
	_open()
	_buttons()[0].mouse_entered.emit()
	assert_array(_previewed()).is_empty()


## Options that are pending effects use the pending-effect preview, as
## hovering their row in the stack does.
func test_a_pending_effects_option_uses_the_pending_preview() -> void:
	_board.effect_stack.ids = [CARD_A, CARD_B]
	_open([CARD_A, CARD_B])
	assert_array(_previewed()).is_empty()
	assert_str(_pending()).is_equal(CARD_A)
	_buttons()[1].mouse_entered.emit()
	assert_str(_pending()).is_equal(CARD_B)

	_panel.close_choice_panel()
	assert_str(_pending()).is_equal(CARD_B) # it stays until it leaves the stack
