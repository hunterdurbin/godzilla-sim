class_name HandController
extends Node

## Hand presentation concern, public as `GameBoard.hand`: expand/collapse
## toggles for the local and opponent hands, hand sorting, the bot-cards
## toggle at a bot table, and the temporary collapse/restore used while
## dragging or picking cards.
## scenes/board/modules/README.md, `hand_controller.gd` row.
##
## IMPORTANT: tweens always animate the existing hand Node2Ds in place —
## the hands are never reparented (reparenting while a hover tween runs
## corrupts positions; see project gotchas).

const HAND_EXPAND_OFFSET: float = 160.0
const OPPONENT_HAND_EXPAND_OFFSET: float = 195.0
## The local hand's raise on the mobile layout (smaller: the board stays visible).
const MOBILE_HAND_EXPAND_OFFSET: float = 120.0

const HAND_SORT_TYPE_ORDERS: Array = [
	[0, 1, 2], # Monster, Battle, Strategy
	[0, 2, 1], # Monster, Strategy, Battle
	[1, 0, 2], # Battle, Monster, Strategy
	[1, 2, 0], # Battle, Strategy, Monster
	[2, 0, 1], # Strategy, Monster, Battle
	[2, 1, 0], # Strategy, Battle, Monster
]

var _board: Node
var _session: GameSession
var _table: TableView

var hand_expanded: bool = false
var opponent_hand_expanded: bool = false
## Bot table: the Show / Hide Bot Cards toggle (null at any other table);
## BoardLayoutController places it with the hand buttons. Read-only: built
## by setup().
var bot_cards_button: Button:
	get:
		return _bot_cards_button
var _bot_cards_button: Button = null
var _hand_tween: Tween = null
var _opponent_hand_tween: Tween = null


func _ready() -> void:
	_board = get_parent()
	_session = BoardModule.find_session(self)
	_table = BoardModule.find_table(self)
	_session.match_reset.connect(_on_match_reset)


## A rematch (the session's match_reset): neither hand counts as expanded,
## as before the first match.
func _on_match_reset() -> void:
	hand_expanded = false
	opponent_hand_expanded = false


## Wire the four hand buttons, and build the bot-cards toggle at a bot
## table. Called from the board's _ready.
func setup() -> void:
	_board.hand_toggle_button.pressed.connect(_on_hand_toggle_pressed)
	_board.sort_hand_button.pressed.connect(_on_sort_hand_pressed)
	_board.opponent_hand_toggle_button.pressed.connect(_on_opponent_hand_toggle_pressed)
	_board.opponent_sort_hand_button.pressed.connect(_on_opponent_sort_hand_pressed)
	if _table.has_kind(TableView.SeatKind.BOT):
		_build_bot_cards_button()


## Bot table: whether the bot-cards toggle shows the bot's hand face up
## (false at any other table).
func bot_cards_shown() -> bool:
	return _bot_cards_button != null and _bot_cards_button.button_pressed


func _build_bot_cards_button() -> void:
	_bot_cards_button = Button.new()
	_bot_cards_button.text = tr("STR_GB_SHOW_BOT_CARDS")
	_bot_cards_button.toggle_mode = true
	_bot_cards_button.custom_minimum_size = Vector2(140, 36)
	_bot_cards_button.toggled.connect(_on_bot_cards_toggled)
	_board.add_child(_bot_cards_button)


func _on_bot_cards_toggled(toggled_on: bool) -> void:
	_bot_cards_button.text = tr("STR_GB_HIDE_BOT_CARDS") if toggled_on else tr("STR_GB_SHOW_BOT_CARDS")
	_board.layout.update_hand_visibility()


func _local_hand() -> Node2D:
	return _board.hand_for(_table.viewer())


func _local_space() -> Control:
	return _board.hand_space_for(_table.viewer())


## The other Head-to-head seat's hand (the opponent hand buttons); null at
## an All Together table, where the toggle drops every opponent's fan
## (AllTogetherLayout) and the sort button hides
## (hunterdurbin/godzilla-sim-issue-tracker#232, hunterdurbin/godzilla-sim-issue-tracker#233).
func _opponent_hand() -> Node2D:
	return _board.hand_for(_table.head_to_head_opponent_seat())


func _opponent_space() -> Control:
	return _board.hand_space_for(_table.head_to_head_opponent_seat())


func _on_hand_toggle_pressed() -> void:
	set_hand_expanded(not hand_expanded)


## Programmatic expand/collapse (controller hand browsing uses this too).
func set_hand_expanded(expanded: bool) -> void:
	hand_expanded = expanded
	_board.hand_toggle_button.text = "▼" if hand_expanded else "▲"

	var local_hand := _local_hand()
	var local_space := _local_space()
	if not local_space or not local_hand:
		return

	var rect := local_space.get_global_rect()
	var expand_offset: float = MOBILE_HAND_EXPAND_OFFSET if _board.mobile.is_mobile_layout else HAND_EXPAND_OFFSET
	var y_offset := -expand_offset if hand_expanded else 0.0
	var target_y := rect.position.y + rect.size.y / 2.0 + y_offset

	_tween_hand_to(local_hand, target_y)


func _on_opponent_hand_toggle_pressed() -> void:
	opponent_hand_expanded = not opponent_hand_expanded
	_board.opponent_hand_toggle_button.text = "▲" if opponent_hand_expanded else "▼"

	if _board.all_together_layout.active:
		# Every opponent's fan drops over its board, or goes back off the
		# top edge (AllTogetherLayout.position_opponent_hands reads
		# raise_offset; hunterdurbin/godzilla-sim-issue-tracker#233).
		_board.all_together_layout.position_opponent_hands()
		return
	var opp_hand := _opponent_hand()
	var opp_space := _opponent_space()
	if not opp_space or not opp_hand:
		return

	var rect := opp_space.get_global_rect()
	var base_y := rect.position.y - OPPONENT_HAND_EXPAND_OFFSET
	var target_y := base_y + (OPPONENT_HAND_EXPAND_OFFSET if opponent_hand_expanded else 0.0)
	_tween_opponent_hand_to(opp_hand, target_y)


func _on_sort_hand_pressed() -> void:
	sort_player_hand(_table.viewer())


func _on_opponent_sort_hand_pressed() -> void:
	sort_player_hand(_table.head_to_head_opponent_seat())


func sort_player_hand(seat: int) -> void:
	var hand_mgr: CardManager = _board.hand_for(seat)
	if not hand_mgr or hand_mgr.managed_cards.size() <= 1:
		return

	var order: Array = HAND_SORT_TYPE_ORDERS[clampi(GameSettings.hand_sort_type_order, 0, 5)]
	var type_priority := {}
	for i in range(order.size()):
		type_priority[order[i]] = i

	var rank_asc: bool = GameSettings.hand_sort_rank_ascending

	hand_mgr.managed_cards.sort_custom(func(a: Control, b: Control) -> bool:
		var ad: Dictionary = a.card_data if "card_data" in a else {}
		var bd: Dictionary = b.card_data if "card_data" in b else {}
		var pa: int = type_priority.get(int(ad.get("card_type", 0)), 0)
		var pb: int = type_priority.get(int(bd.get("card_type", 0)), 0)
		if pa != pb:
			return pa < pb
		var ra: int = int(ad.get("rank", 0))
		var rb: int = int(bd.get("rank", 0))
		if ra != rb:
			return (ra < rb) if rank_asc else (ra > rb)
		return ad.get("id", "") < bd.get("id", "")
	)

	hand_mgr.arrange_cards(true)


## The y offset of a hand from its resting place: the local hand's raise
## (negative; smaller on mobile) or the opponent fan's drop into view
## (positive), or 0 while that hand is not expanded.
func raise_offset(local: bool) -> float:
	if not local:
		return OPPONENT_HAND_EXPAND_OFFSET if opponent_hand_expanded else 0.0
	if not hand_expanded:
		return 0.0
	return -(MOBILE_HAND_EXPAND_OFFSET if _board.mobile.is_mobile_layout else HAND_EXPAND_OFFSET)


## Lowers an expanded local hand out of a placement's way, keeping it
## expanded (restore_expanded_hand raises it again); a no-op on a hand not
## expanded.
func temporarily_collapse_hand() -> void:
	if not hand_expanded:
		return
	var local_hand := _local_hand()
	var local_space := _local_space()
	if not local_space or not local_hand:
		return
	var rect := local_space.get_global_rect()
	_tween_hand_to(local_hand, rect.position.y + rect.size.y / 2.0)


## Raises an expanded local hand again after temporarily_collapse_hand; a
## no-op on a hand not expanded.
func restore_expanded_hand() -> void:
	if not hand_expanded:
		return
	var local_hand := _local_hand()
	var local_space := _local_space()
	if not local_space or not local_hand:
		return
	var rect := local_space.get_global_rect()
	_tween_hand_to(local_hand, rect.position.y + rect.size.y / 2.0 + raise_offset(true))


## Pulls an expanded opponent fan back off the top edge out of a
## placement's way, keeping it expanded; a no-op on a fan not expanded and at
## a table with remote seats.
func temporarily_collapse_opponent_hand() -> void:
	if not opponent_hand_expanded or _table.has_remote_seats():
		return
	var opp_hand := _opponent_hand()
	var opp_space := _opponent_space()
	if not opp_space or not opp_hand:
		return
	var rect := opp_space.get_global_rect()
	var base_y := rect.position.y - OPPONENT_HAND_EXPAND_OFFSET
	_tween_opponent_hand_to(opp_hand, base_y)


## Drops an expanded opponent fan into view again after
## temporarily_collapse_opponent_hand; a no-op on a fan not expanded and at a
## table with remote seats.
func restore_expanded_opponent_hand() -> void:
	if not opponent_hand_expanded or _table.has_remote_seats():
		return
	var opp_hand := _opponent_hand()
	var opp_space := _opponent_space()
	if not opp_space or not opp_hand:
		return
	var rect := opp_space.get_global_rect()
	var base_y := rect.position.y - OPPONENT_HAND_EXPAND_OFFSET
	_tween_opponent_hand_to(opp_hand, base_y + raise_offset(false))


func _tween_hand_to(hand: Node2D, target_y: float) -> void:
	if _hand_tween and _hand_tween.is_valid():
		_hand_tween.kill()
	_hand_tween = create_tween()
	_hand_tween.set_ease(Tween.EASE_OUT)
	_hand_tween.set_trans(Tween.TRANS_CUBIC)
	_hand_tween.tween_property(hand, "global_position:y", target_y, 0.2)


func _tween_opponent_hand_to(hand: Node2D, target_y: float) -> void:
	if _opponent_hand_tween and _opponent_hand_tween.is_valid():
		_opponent_hand_tween.kill()
	_opponent_hand_tween = create_tween()
	_opponent_hand_tween.set_ease(Tween.EASE_OUT)
	_opponent_hand_tween.set_trans(Tween.TRANS_CUBIC)
	_opponent_hand_tween.tween_property(hand, "global_position:y", target_y, 0.2)
