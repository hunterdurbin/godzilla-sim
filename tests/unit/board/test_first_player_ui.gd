extends GdUnitTestSuite

## A client's go-first choice or wait when the host sends it again
## (hunterdurbin/godzilla-sim-issue-tracker#420): the host repeats it on every
## resync, so it can reach a board that still shows it.

const SessionTree := preload("res://tests/fixtures/session_tree.gd")


## The board fields FirstPlayerUI touches.
class StubBoard extends Node:
	var action_panel := VBoxContainer.new()
	var action_prompt_panel := Control.new()
	var card_select_prompt := Label.new()
	var btn_concede := Button.new()
	var action_offers := StubOffers.new()
	var mobile := StubMobile.new()
	var input_router := StubRouter.new()
	var action_buttons_shown := true

	func _init() -> void:
		for node: Node in [action_panel, action_prompt_panel, card_select_prompt, btn_concede]:
			add_child(node)
		action_prompt_panel.visible = false

	func set_action_buttons_visible(vis: bool) -> void:
		action_buttons_shown = vis

	func board_for(_seat: int) -> Control:
		return null


class StubOffers extends RefCounted:
	func disable_action_buttons() -> void:
		pass


class StubMobile extends RefCounted:
	var is_mobile_layout := false


## Takes every intent, as the board's router does for an allowed one.
class StubRouter extends RefCounted:
	var submitted: Array[int] = []

	func submit(intent: BoardIntent, before_run: Callable) -> void:
		submitted.append(intent.value)
		before_run.call()


var _board: StubBoard
var _ui: FirstPlayerUI


func before_test() -> void:
	var tree := SessionTree.new(self, false, StubBoard)
	_board = tree.board as StubBoard
	tree.session.bind_seated_table(1)
	_ui = FirstPlayerUI.new()
	_board.add_child(_ui)


func after_test() -> void:
	_board.free()


## The go first / go second button rows on screen.
func _rows() -> Array[Node]:
	return _board.action_panel.get_children().filter(func(n: Node) -> bool: return not n.is_queued_for_deletion())


func _press_go_first() -> void:
	(_rows()[0].get_child(0) as Button).pressed.emit()


func test_a_choice_sent_again_keeps_the_open_one() -> void:
	_ui.rpc_choice_requested()
	var row := _rows()[0]

	_ui.rpc_choice_requested()

	assert_array(_rows()).is_equal([row])
	_press_go_first()
	assert_array(_board.input_router.submitted).is_equal([1])
	_ui.rpc_cleanup()
	assert_array(_rows()).is_empty()
	assert_bool(_board.action_prompt_panel.visible).is_false()


## The answer went down with the link: the player is asked again.
func test_a_choice_sent_again_after_the_press_is_shown_again() -> void:
	_ui.rpc_choice_requested()
	_press_go_first()
	assert_array(_rows()).is_empty()

	_ui.rpc_choice_requested()
	assert_array(_rows()).has_size(1)

	_ui.rpc_cleanup()
	assert_array(_rows()).is_empty()
	assert_bool(_ui.choosing).is_false()


## The wait's end can come again once the match runs.
func test_an_end_of_the_choice_with_none_open_changes_nothing() -> void:
	_ui.rpc_waiting()
	_ui.rpc_cleanup()
	assert_bool(_board.btn_concede.disabled).is_false()
	_board.action_prompt_panel.visible = true
	_board.action_buttons_shown = false

	_ui.rpc_cleanup()

	assert_bool(_board.action_prompt_panel.visible).is_true()
	assert_bool(_board.action_buttons_shown).is_false()
