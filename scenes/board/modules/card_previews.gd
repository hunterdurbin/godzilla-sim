class_name CardPreviews
extends Node

## The prompt's mini previews (hunterdurbin/godzilla-sim-issue-tracker#368),
## public as `GameBoard.card_previews`:
##   - the prompt row: the resolving effect's source card and / or the card
##     being placed, both off-screen otherwise (`show_row`);
##   - the pending effect: a sticky card for the last hovered row of the
##     effect stack (`show_pending`). It rides in the prompt row as its last
##     slot while one is up, else stands alone in the row's place, and stays
##     until its row leaves the stack (`prune_pending`).
## A choice's options preview through them too (`show_option`,
## `follow_option`). Hover mirrors a preview to the big one on the right;
## a click zooms it.
##
## Placed above the prompt panel, or above the standings at an All Together
## table (`_place_for`). The row's cards are the controller cursor's
## hint_<i> stops (`stop_count`, `stop`, `row_changed`).
##
## The board members it may touch are capped
## (scripts/tools/check_board_member_caps.py).

## The prompt row was built or freed, or the pending effect joined or left
## it: GamepadBoardNav re-resolves the hint_<i> under its cursor (the
## indices shift with the row).
signal row_changed

const CARD_SCENE := preload("res://scenes/cards/Card.tscn")
## Small: hover mirrors the card to the big preview.
const CARD_SIZE := Vector2(72, 101)
## Space between the previews and the prompt panel under them.
const PROMPT_GAP := 6.0

var _board: Node
var _session: GameSession
## The prompt row; null with none up.
var _row: Control = null
## The row's placed card, which a hovered choice option retargets.
var _placed_card: Control = null
## The pending effect's card, in the row or in a box of its own.
var _pending_card: Control = null
## The card (base id) `_pending_card` shows, "" for none.
var _pending_id: String = ""


func _ready() -> void:
	_board = get_parent()
	_session = BoardModule.find_session(self)
	_session.match_reset.connect(_on_match_reset)
	# The board's `all_together_layout` is bound after its children's _ready.
	_connect_layout.call_deferred()


## All Together: the previews follow the left column when it re-arranges
## (a resize, the rematch pick, the preview room itself).
func _connect_layout() -> void:
	var at: AllTogetherLayout = _board.all_together_layout
	if at and not at.chrome_arranged.is_connected(_on_chrome_arranged):
		at.chrome_arranged.connect(_on_chrome_arranged)


## A rematch (the session's match_reset): no preview stays.
func _on_match_reset() -> void:
	clear()


## Takes down the row and the pending effect (the match ended, a rematch).
func clear() -> void:
	clear_row()
	clear_pending()


# --- The prompt row ---

## Shows the prompt row for the effect source `source_id` and the card being
## placed `placed_id` (base ids, "" for none), in place of the last one. With
## both, the source sits left with an "Effect source" caption, the placed
## card right; the same card twice shows once.
func show_row(source_id: String, placed_id: String) -> void:
	clear_row()
	if source_id == placed_id:
		source_id = ""
	var source_ok := not _card_dict(source_id).is_empty()
	var placed_ok := not _card_dict(placed_id).is_empty()
	if not source_ok and not placed_ok:
		return

	var row := HBoxContainer.new()
	row.name = "PromptPreviews"
	row.add_theme_constant_override("separation", 8)
	row.z_index = BoardZ.CHOICE
	# Hidden until the deferred positioner pins it (no top-left flash)
	row.visible = false
	if source_ok:
		var source_card := _make_card(source_id)
		# Caption only needed to disambiguate when the placed card also shows.
		if placed_ok:
			source_card.add_child(_make_caption("STR_GB_EFFECT_SOURCE"))
		row.add_child(source_card)
	if placed_ok:
		_placed_card = _make_card(placed_id)
		row.add_child(_placed_card)
	add_child(row)
	_row = row
	# A pending effect standing alone joins the new row as its last slot
	_mount_pending()
	_position_row.call_deferred()
	row_changed.emit()


func clear_row() -> void:
	if _row == null:
		return
	# A pending effect riding in the row dies with it; remount it afterwards
	# (deferred: a no-op if a new row re-adopted it).
	if _pending_card and _pending_card.get_parent() == _row:
		_pending_card = null
		_mount_pending.call_deferred()
	_row.queue_free()
	# A preview freed mid-hover never fires mouse_exited
	_board.look.hide_card_preview()
	_row = null
	_placed_card = null
	row_changed.emit()
	_release_room.call_deferred()


# --- The pending effect ---

## Previews the pending effect of card `base_id` (its stack row was
## hovered). Not cleared on hover-exit: `prune_pending`.
func show_pending(base_id: String) -> void:
	var dict := _card_dict(base_id)
	if dict.is_empty():
		return
	_pending_id = base_id
	# Swap the card in place when the slot is already mounted: a
	# destroy/respawn here would flash at (0,0) on every hover move.
	if _pending_in_place():
		_pending_card.set_card_data_dict(dict)
		return
	_mount_pending()


## Drops the pending effect once its card is not among `base_ids`, the cards
## of the rows still in the stack (EffectStackPanel, on every rebuild).
func prune_pending(base_ids: Array) -> void:
	if not _pending_id.is_empty() and not base_ids.has(_pending_id):
		clear_pending()


func clear_pending() -> void:
	_free_pending_card()
	_pending_id = ""


# --- A choice's options ---

## A choice opened: previews its first option's card `base_id` ("" for
## none) — as the pending effect it is, else as the card being placed.
func show_option(base_id: String) -> void:
	if _is_pending_effect(base_id):
		show_pending(base_id)
	else:
		show_row("", base_id)


## The hovered or focused option's card `base_id` takes the preview: a
## pending effect as if its stack row were hovered, else the placed card's
## slot.
func follow_option(base_id: String) -> void:
	if _is_pending_effect(base_id):
		show_pending(base_id)
		return
	var dict := _card_dict(base_id)
	if _placed_card and not dict.is_empty():
		_placed_card.set_card_data_dict(dict)


## Whether card `base_id` is a row of the effect stack now.
func _is_pending_effect(base_id: String) -> bool:
	return not base_id.is_empty() and _board.effect_stack.stack_base_ids().has(base_id)


# --- The controller cursor's stops (hint_<i>) ---

## The prompt row's cards, left to right, a pending effect riding in it
## last. Counted while the row is still hidden (the deferred positioner), so
## the nav graph gains the nodes at once; GamepadBoardNav gates usability on
## is_visible_in_tree.
func stop_count() -> int:
	return _row_cards().size()


## Stop `index`'s card control; null past the end.
func stop(index: int) -> Control:
	var cards := _row_cards()
	return cards[index] if index >= 0 and index < cards.size() else null


func _row_cards() -> Array[Control]:
	var out: Array[Control] = []
	if _row == null:
		return out
	for child: Control in _row.get_children():
		if not child.is_queued_for_deletion():
			out.append(child)
	return out


# --- Mounting the pending effect ---

## Whether the pending effect's card is where the board now wants it: in the
## prompt row when one is up, else in a box of its own.
func _pending_in_place() -> bool:
	if _pending_card == null:
		return false
	return (_pending_card.get_parent() == _row) if _row else (_pending_box() != null)


## (Re)creates the pending effect's card where the board now wants it.
## No-op when it is there already, or when nothing is previewed.
func _mount_pending() -> void:
	if _pending_in_place():
		return
	_free_pending_card()
	if _pending_id.is_empty():
		return
	var card := _make_card(_pending_id)
	card.add_child(_make_caption("STR_GB_PENDING_EFFECT"))
	_pending_card = card
	if _row:
		_row.add_child(card)
		row_changed.emit() # New last hint_<i> stop
		return
	# A bare Card control re-derives its default 150x210 size when it enters
	# the tree outside a container; a box re-forces the mini size the same
	# way the prompt row does. Hidden until the deferred positioner pins it,
	# so it never draws at (0,0).
	var box := HBoxContainer.new()
	box.name = "StackHoverBox" # May be auto-renamed; identity is the meta
	box.set_meta("stack_hover_box", true)
	box.z_index = BoardZ.CHOICE
	box.visible = false
	box.add_child(card)
	add_child(box)
	_position_pending.call_deferred()


## The box the pending effect stands alone in; null while it rides in the
## prompt row, or with none.
func _pending_box() -> Control:
	var parent: Node = _pending_card.get_parent() if _pending_card else null
	return parent as Control if parent and parent.has_meta("stack_hover_box") else null


func _free_pending_card() -> void:
	if _pending_card == null:
		return
	var box := _pending_box()
	(box if box else _pending_card).queue_free()
	_pending_card = null
	# A preview freed mid-hover never fires mouse_exited
	_board.look.hide_card_preview()
	if box:
		_release_room.call_deferred()
	else:
		row_changed.emit() # The row lost its last hint_<i> stop


# --- Placement ---

## Pins the row once it is laid out (deferred one frame, so the panel's rect
## reflects the new prompt text and any mobile re-anchoring).
func _position_row() -> void:
	await get_tree().process_frame
	_place(_row)


## As `_position_row`, for a pending effect standing alone; one riding in
## the row is placed with it.
func _position_pending() -> void:
	await get_tree().process_frame
	_place(_pending_box())


func _place(node: Control) -> void:
	if node == null:
		return
	node.global_position = _place_for(node)
	node.visible = true


## Where `node` (the prompt row, or the pending effect's box) goes: its
## bottom left just above the prompt panel, left-aligned with it. At an All
## Together table the counter-point standings fill that space, so it sits
## above them instead, the log making room
## (AllTogetherLayout.set_preview_room;
## hunterdurbin/godzilla-sim-issue-tracker#332).
func _place_for(node: Control) -> Vector2:
	var prompt: Rect2 = _board.action_prompt_panel.get_global_rect()
	var at: AllTogetherLayout = _board.all_together_layout
	if at and at.has_preview_room():
		at.set_preview_room(node.size.y)
		return Vector2(prompt.position.x, at.preview_bottom() - node.size.y)
	return Vector2(prompt.position.x, prompt.position.y - node.size.y - PROMPT_GAP)


## AllTogetherLayout placed its chrome again: the previews on screen move to
## the standings' new top (never fires at Head-to-head).
func _on_chrome_arranged() -> void:
	var node := _node_on_screen()
	if node == null or not node.visible:
		return
	var at: AllTogetherLayout = _board.all_together_layout
	if at.has_preview_room():
		node.global_position.y = at.preview_bottom() - node.size.y


## The prompt row, else the box of a pending effect standing alone; null for
## neither.
func _node_on_screen() -> Control:
	return _row if _row else _pending_box()


## Deferred after a preview goes: with none left, an All Together table's
## log takes back the room it made (`_place_for`).
func _release_room() -> void:
	# Deferred: the board may be on its way out by now.
	if not is_inside_tree() or not is_instance_valid(_board):
		return
	var at: AllTogetherLayout = _board.all_together_layout
	if is_instance_valid(at) and _node_on_screen() == null:
		at.set_preview_room(0.0)


# --- The mini cards ---

## A display-only card. Click / tap (or the gallery right-click /
## double-click wiring) opens the full-screen zoom.
func _make_card(base_id: String) -> Control:
	var card: Control = CARD_SCENE.instantiate()
	card.skip_effect_load = true
	card.drag_enabled = false
	card.click_on_release = true
	card.is_selectable = true
	card.set_card_data_dict(_card_dict(base_id))
	card.custom_minimum_size = CARD_SIZE
	card.size = CARD_SIZE
	OverlayGridUtil.set_gallery_hover(card, _board.look.show_card_zoom)
	card.card_clicked.connect(func(c: Control) -> void:
		_board.look.show_card_zoom(c.card_data, 0))
	# Hover mirrors the card to the big right-side preview panel (no-op on
	# mobile, which uses tap-to-zoom instead).
	card.mouse_entered.connect(func() -> void:
		_board.look.show_card_preview(card.card_data, 0))
	card.mouse_exited.connect(_board.look.hide_card_preview)
	return card


## A caption in a full-width strip across the top of a mini card.
func _make_caption(text_key: String) -> Label:
	var caption := Label.new()
	caption.text = tr(text_key)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 10)
	caption.add_theme_color_override("font_color", Color.WHITE)
	caption.add_theme_color_override("font_outline_color", Color.BLACK)
	caption.add_theme_constant_override("outline_size", 4)
	caption.anchor_left = 0.0
	caption.anchor_right = 1.0
	caption.offset_top = 2.0
	caption.z_index = BoardZ.CAPTION
	return caption


## Card `base_id`'s dict, a copy (CardData's templates are shared); {} when
## there is no such card.
func _card_dict(base_id: String) -> Dictionary:
	return CardData.get_card_by_id(base_id).duplicate(true)
