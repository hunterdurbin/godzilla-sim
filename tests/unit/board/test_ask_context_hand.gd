extends GdUnitTestSuite

## AskContext's hand lighting on the GameBoard's real CardManager: an ask
## that offers no hand card (a hand card or hand discard prompt with an
## empty offer) puts the hand in selection mode with no card selectable —
## the manager reads [] as "every card", so the context passes an index no
## card has (hunterdurbin/godzilla-sim-issue-tracker#293: that fallback once
## arrived untyped and raised a SCRIPT ERROR).


## Stands in for the GameBoard: one hand, whatever the seat.
class FakeBoard:
	extends Node

	var hand: CardManager

	func hand_for(_seat: int) -> CardManager:
		return hand


var _board: FakeBoard
var _ctx: AskContext


func before_test() -> void:
	_board = auto_free(FakeBoard.new())
	_board.hand = auto_free(CardManager.new())
	_ctx = AskContext.new(_board)


func test_an_empty_offer_lights_no_hand_card() -> void:
	var none: Array[int] = []
	_ctx.light_hand_cards(0, none)

	assert_bool(_board.hand.selection_mode).is_true()
	assert_array(_board.hand.selectable_indices).contains_exactly([-1])


func test_an_offer_lights_its_hand_cards() -> void:
	var offered: Array[int] = [0, 2]
	_ctx.light_hand_cards(0, offered)

	assert_bool(_board.hand.selection_mode).is_true()
	assert_array(_board.hand.selectable_indices).contains_exactly([0, 2])
