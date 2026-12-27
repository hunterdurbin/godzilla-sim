class_name HandHintBar
extends Node
## Gamepad hint cluster for the hovered hand card (presentation-only module).
##
## While the cursor free-browses the hand on the local player's own turn (no
## prompt, confirmation or pending action), the bottom-left HandHintCluster
## panel lists the pad actions the hovered card can actually take: A = play
## (dispatched by card type), LT = rage, RT = invade. Rows the card can't use
## stay hidden; the whole panel hides in pointer mode, on mobile and whenever
## SelectionController reports no legal action — which also keeps it from
## ever overlapping ActionPrompt in the same corner (prompts imply a
## selection mode, and selection modes blank the hints).
##
## Never loaded by the harness stub or headless server board — no RPC-surface
## impact.

var _board: Node
var _cluster: Control
var _row_play: Control
var _row_rage: Control
var _row_invade: Control


func _ready() -> void:
	_board = get_parent()
	_cluster = _board.get_node("HandHintCluster")
	_row_play = _cluster.get_node("VBox/RowPlay")
	_row_rage = _cluster.get_node("VBox/RowRage")
	_row_invade = _cluster.get_node("VBox/RowInvade")
	_board.get_node("GamepadBoardNav").nav_state_changed.connect(_refresh)
	_board.get_node("SelectionController").action_buttons_changed.connect(_refresh)
	# A device flip can wake the cursor on an unchanged element without a
	# nav_state_changed, and the labels/panel don't self-hide the way
	# ControllerGlyph does — listen to the device signals directly.
	GamepadHelper.gamepad_detected.connect(_refresh)
	GamepadHelper.pointer_detected.connect(_refresh)


func _refresh() -> void:
	if _board.mobile.is_mobile_layout or not GamepadHelper.is_using_gamepad():
		_cluster.visible = false
		return
	var nav: GamepadBoardNav = _board.get_node("GamepadBoardNav")
	var card: Control = nav.browse_hovered_hand_card()
	var actions: Array[int] = []
	if card:
		actions = _board.selection.hand_card_hint_actions(card)
	_row_play.visible = actions.has(CardEnums.ActionType.PLAY_MONSTER) \
			or actions.has(CardEnums.ActionType.PLAY_BATTLE) \
			or actions.has(CardEnums.ActionType.PLAY_STRATEGY)
	_row_rage.visible = actions.has(CardEnums.ActionType.GAIN_RAGE)
	_row_invade.visible = actions.has(CardEnums.ActionType.INVADE)
	_cluster.visible = not actions.is_empty()
