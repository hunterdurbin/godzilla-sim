extends GdUnitTestSuite

## The listen host takes a client's first-player answer only from the seat it
## asked, only while it is waiting, and only for player 0 or 1 (code review of
## hunterdurbin/godzilla-sim#301, fix 2) — HeadlessBoard's rule.


var _ui: FirstPlayerUI


func before_test() -> void:
	_ui = auto_free(FirstPlayerUI.new())
	_ui.choosing = true
	_ui.chooser_id = 1


func test_the_chooser_decides() -> void:
	_ui.rpc_choice_resolved(1, 0)

	assert_int(_ui.result).is_equal(0)


func test_another_seat_cannot_decide() -> void:
	_ui.chooser_id = 0 # the host chooses

	_ui.rpc_choice_resolved(1, 1)

	assert_int(_ui.result).is_equal(-1)


func test_only_player_zero_or_one_can_go_first() -> void:
	_ui.rpc_choice_resolved(1, 5)

	assert_int(_ui.result).is_equal(-1)


func test_no_answer_outside_the_choice() -> void:
	_ui.choosing = false

	_ui.rpc_choice_resolved(1, 0)

	assert_int(_ui.result).is_equal(-1)
