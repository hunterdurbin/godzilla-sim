class_name CardGridViewerUI
extends ColorRect

## Shared script for the passive card-grid viewer overlays (discard pile,
## monster deck, zone stack). Shows a read-only stacked/flat card gallery
## with a title, optional stacked toggle, and close button; clicking the
## dimmed background also closes. Off the board (the replay viewer) there is
## no EffectUIRouter: the screen sets `zoom_request`, and the stacked toggle
## stays as the person left it.
##
## Two special modes layer on top for specific viewers:
##  - rank-up selection (monster deck viewer): mandatory pick of a monster,
##    registered with EffectUIRouter as the "monster_rankup" handler.
##  - cards revealed (zone stack viewer): dismissable reveal whose close
##    resolves the effect engine, registered as "cards_revealed".

const CARD_SCENE: PackedScene = preload("res://scenes/cards/Card.tscn")

## Panel child name differs per viewer scene ("DiscardViewPanel", ...).
@export var panel_name: String = "Panel"
## Shown in the grid when there are no cards to display ("" = show nothing).
@export var empty_text_key: String = ""

## func(card_data, play_cost_modifier): zooms a card of the list. Set by a
## screen with no router; the board's is the router's `card_zoom_request`.
var zoom_request: Callable = Callable()

var _router: EffectUIRouter
var _title: Label
var _grid: GridContainer
var _close: Button
var _stacked: CheckButton # null when the viewer has no stacked toggle
var _view_board: Button # Minimize; only shown for the blocking modes below
var _hints: OverlayHintRow

var cards: Array[Dictionary] = []

# Rank-up and cards-revealed resolve callbacks take the answer plus how to
# close the viewer, and close it only once the board's IntentPolicy accepts
# the answer (hunterdurbin/godzilla-sim-issue-tracker#184).
# Rank-up selection mode (monster deck viewer)
var rankup_selecting: bool = false
var _rankup_resolve: Callable = Callable()

# Cards-revealed mode (zone stack viewer)
var _revealed_resolve: Callable = Callable()
var _revealed_active: bool = false


func _ready() -> void:
	visible = false
	z_index = BoardZ.PROMPT_OVERLAY
	_router = get_node_or_null("../GameSession/EffectUIRouter")
	BoardModule.bind_match_reset(self, _on_match_reset)
	var vbox := get_node(panel_name + "/VBox")
	_title = vbox.get_node("TitleLabel")
	_grid = vbox.get_node("ScrollContainer/CardGrid")
	_close = vbox.get_node("CloseButton")
	_stacked = vbox.get_node_or_null("StackedToggle")
	_close.pressed.connect(try_close)
	gui_input.connect(_on_background_clicked)
	if _stacked:
		_stacked.toggled.connect(_on_stacked_toggled)
	# View Board (minimize) — passive viewers close freely, so it only shows
	# for the blocking modes (rank-up pick, cards revealed).
	_view_board = Button.new()
	_view_board.text = tr("STR_GB_VIEW_BOARD")
	_view_board.visible = false
	_view_board.pressed.connect(_on_view_board)
	vbox.add_child(_view_board)
	vbox.move_child(_view_board, _close.get_index())
	# Controller: take a focus context while visible (suspends the board
	# cursor, restores it on close/minimize) and keep the chrome free of
	# pointer-mode focus rings.
	GamepadHelper.register_modal(self, _pad_focus_provider)
	GamepadHelper.make_pad_focusable(_close)
	GamepadHelper.make_pad_focusable(_view_board)
	if _stacked:
		GamepadHelper.make_pad_focusable(_stacked)
	_hints = OverlayHintRow.new()
	vbox.add_child(_hints)


## A rematch (the session's match_reset): hidden, its prompt closed unanswered.
func _on_match_reset() -> void:
	hide()


## Initial pad focus: first selectable card (rank-up's valid monsters), else
## any card, else the chrome (Close on passive views).
func _pad_focus_provider() -> Control:
	var grid_cards := OverlayGridUtil.grid_cards(_grid)
	for card in grid_cards:
		if card.is_selectable:
			return card
	if not grid_cards.is_empty():
		return grid_cards[0]
	return GamepadHelper.find_first_focusable(self)


## Passive view of a card list with a pre-translated title.
## `offers_stacked` false hides the stacked toggle and lists every card (a
## stack, whose order matters).
func show_cards(p_cards: Array, title: String, offers_stacked: bool = true) -> void:
	if rankup_selecting:
		# A mandatory rank-up pick is pending (possibly minimized): never let
		# the passive viewer overwrite the blocking prompt — just restore it.
		visible = true
		return
	OverlayGridUtil.ensure_full_rect(self)
	cards.assign(p_cards)
	_title.text = title
	if _stacked:
		_stacked.visible = offers_stacked
		if _router:
			_stacked.set_pressed_no_signal(_router.match_stacked_view)
	_view_board.visible = false
	_set_close_hints()
	visible = true
	_refresh()


## Mandatory rank-up pick (monster deck viewer). Close/stacked controls are
## hidden until resolved; ESC and background clicks are refused.
func show_rankup(monsters: Array, valid_indices: Array[int], prompt: String, resolve_cb: Callable) -> void:
	rankup_selecting = true
	_rankup_resolve = resolve_cb
	_title.text = prompt
	_close.visible = false
	if _stacked:
		_stacked.visible = false
	_view_board.visible = true
	_hints.set_hints([
		{"action": &"pad_confirm", "text": tr("STR_GB_HINT_SELECT")},
		{"action": &"pad_inspect", "text": tr("STR_GB_HINT_INSPECT")},
	])
	# Present before populating: a script error while instantiating cards must
	# not strand the game behind a fully hidden blocking prompt.
	OverlayGridUtil.ensure_full_rect(self)
	visible = true

	for child in _grid.get_children():
		child.queue_free()

	var zoom := _zoom_callback()
	for i in range(monsters.size()):
		var card_data: Dictionary = monsters[i]
		var card: Control = CARD_SCENE.instantiate()
		if card.has_method("set_card_data_dict"):
			card.set_card_data_dict(card_data)
		card.drag_enabled = false
		OverlayGridUtil.set_gallery_hover(card, zoom)
		if i in valid_indices:
			card.is_selectable = true
			card.card_clicked.connect(_on_rankup_card_clicked.bind(i))
		else:
			card.is_selectable = false
			card.modulate = Color(0.5, 0.5, 0.5, 1.0)
		card.card_right_clicked.connect(_on_card_zoom)
		_grid.add_child(card)
	_wire_focus()


## Dismissable reveal (zone stack viewer): closing resolves the effect.
func show_revealed(p_cards: Array, title: String, resolve_cb: Callable) -> void:
	OverlayGridUtil.ensure_full_rect(self)
	_revealed_active = true
	_revealed_resolve = resolve_cb
	cards.assign(p_cards)
	_title.text = tr("STR_GB_TITLE_COUNT_FMT").replace("{TITLE}", title).replace("{C}", str(cards.size()))
	_view_board.visible = true
	_set_close_hints()
	visible = true
	_refresh()


## Hints for the dismissable modes (passive view, cards revealed).
func _set_close_hints() -> void:
	_hints.set_hints([
		{"action": &"pad_inspect", "text": tr("STR_GB_HINT_INSPECT")},
		{"action": &"pad_cancel", "text": tr("STR_GB_HINT_CLOSE")},
	])


## Close request (button, ESC, background click). Refused during the
## mandatory rank-up pick; resolves the cards-revealed effect if active.
func try_close() -> void:
	if rankup_selecting:
		return
	if _revealed_active and _revealed_resolve.is_valid():
		_revealed_resolve.call(_close_view)
		return
	_close_view()


## End a cards-revealed view unanswered (the engine moved past it;
## EffectUIRouter.register_closer). A passive view stays.
func close_revealed_unanswered() -> void:
	if _revealed_active:
		_close_view()


## Hide and empty the viewer, ending the cards-revealed mode.
func _close_view() -> void:
	visible = false
	_view_board.visible = false
	for child in _grid.get_children():
		child.queue_free()
	cards.clear()
	_revealed_active = false
	_revealed_resolve = Callable()


func _on_view_board() -> void:
	visible = false
	if _router and _router.on_view_board_request.is_valid():
		_router.on_view_board_request.call(self)


## Label data for the minimize chip shown while this overlay is hidden.
func get_minimize_info() -> Dictionary:
	# Rank-up mode fills _grid directly and leaves `cards` empty.
	var count: int = _grid.get_child_count() if rankup_selecting else cards.size()
	return {"title": _title.text, "count": count}


func _refresh() -> void:
	# Preserve the pad cursor across rebuilds (stacked toggle flips).
	var focus_idx := OverlayGridUtil.focused_index(_grid)
	for child in _grid.get_children():
		child.queue_free()

	if cards.is_empty():
		if not empty_text_key.is_empty():
			var empty_label := Label.new()
			empty_label.text = tr(empty_text_key)
			empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_grid.add_child(empty_label)
		_wire_focus()
		return

	var zoom := _zoom_callback()
	var stacked: bool = _stacked != null and _stacked.visible and _stacked.button_pressed
	if stacked:
		var groups := OverlayGridUtil.group_cards(cards)
		for group in groups:
			var card := _make_card(group["card_data"], zoom)
			_grid.add_child(card)
			OverlayGridUtil.add_count_badge(card, group["count"])
	else:
		for card_data in cards:
			_grid.add_child(_make_card(card_data, zoom))
	_wire_focus()
	if focus_idx >= 0:
		OverlayGridUtil.focus_index(_grid, focus_idx, _close)


## Vertical band stack matching the VBox layout: stacked toggle, grid, then
## View Board ABOVE Close (each band filtered by visibility — only the
## cards-revealed mode shows both buttons, so dpad-down must walk
## grid -> View Board -> Close, not treat them as a horizontal row).
func _wire_focus() -> void:
	var bands: Array[Dictionary] = []
	if _stacked:
		bands.append({"row": [_stacked] as Array[Control]})
	bands.append({"grid": _grid})
	bands.append({"row": [_view_board] as Array[Control]})
	bands.append({"row": [_close] as Array[Control]})
	OverlayGridUtil.wire_band_stack(bands)


func _make_card(card_data: Dictionary, zoom: Callable) -> Control:
	var card: Control = CARD_SCENE.instantiate()
	if card.has_method("set_card_data_dict"):
		card.set_card_data_dict(card_data)
	card.is_selectable = false
	card.drag_enabled = false
	OverlayGridUtil.set_gallery_hover(card, zoom)
	card.card_right_clicked.connect(_on_card_zoom)
	return card


func _zoom_callback() -> Callable:
	return _router.card_zoom_request if _router else zoom_request


func _on_card_zoom(card: Control) -> void:
	var zoom := _zoom_callback()
	if zoom.is_valid() and "card_data" in card:
		zoom.call(card.card_data, 0)


func _on_stacked_toggled(_value: bool) -> void:
	if _router:
		_router.match_stacked_view = _stacked.button_pressed
	_refresh()


func _on_background_clicked(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		try_close()


func _on_rankup_card_clicked(_card: Control, index: int) -> void:
	if not rankup_selecting:
		return
	var cb := _rankup_resolve
	if cb.is_valid():
		cb.call(index, cleanup_rankup)
	else:
		cleanup_rankup()


## Tear down rank-up mode (also called by the board's rematch reset).
func cleanup_rankup() -> void:
	rankup_selecting = false
	_rankup_resolve = Callable()
	visible = false
	_close.visible = true
	if _stacked:
		_stacked.visible = true
	_view_board.visible = false
	for child in _grid.get_children():
		child.queue_free()
