extends Node

## The mobile layout's right edge, its open "..." menu and its touch scrolling
## (hunterdurbin/godzilla-sim-issue-tracker#394), in English and Japanese, at
## phone and tablet canvas shapes with and without a notch:
##   - End Main, Confirm and Cancel lie inside the screen and the safe area;
##   - every row of the open menu does too, takes the press at each of its
##     corners and is drawn over everything else, the open Turns tray and the
##     action buttons included;
##   - in a card overlay a tap that slips a little still picks the card
##     without scrolling, a longer drag scrolls and picks nothing, and the
##     wheel scrolls.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> MobileEdgeMenuTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const CARD := "ESD01-008"
## Longer than any tray tween.
const SETTLE_SEC := 0.6

## Canvas size and the safe area's insets in it (left, top, right, bottom):
## 16:9, a notched 19.5:9 phone, a 4:3 tablet.
const SCREENS: Dictionary[Vector2i, Vector4] = {
	Vector2i(1280, 720): Vector4.ZERO,
	Vector2i(1560, 720): Vector4(87, 0, 87, 39),
	Vector2i(1280, 960): Vector4(0, 28, 0, 23),
}

var _settings: Dictionary = {} # SettingsOverride snapshot
var _emulate_touch: bool = false
var _board: Node
var _mobile: MobileLayout
var _picked: Array = []


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	_settings = SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = true
	_emulate_touch = Input.emulate_touch_from_mouse
	var locale := TranslationServer.get_locale()
	for language: String in ["en", "ja"]:
		TranslationServer.set_locale(language)
		await _boot()
		for canvas: Vector2i in SCREENS:
			await _show_on(canvas)
			var what := "%s at %s" % [language, canvas]
			_check_pills(what)
			await _check_menu(what)
		get_window().content_scale_size = SCREENS.keys()[0]
		await _tick(8)
		if language == "en":
			await _check_sound_row_press()
			_check_scroll_deadzones()
			_act_as_phone(true)
			await _check_touch(_board.deck_search_overlay, _open_deck_search)
			await _check_touch(_board.card_pool_select_overlay, _open_card_select)
			_act_as_phone(false)
		_board.queue_free()
		await _tick(5)
	TranslationServer.set_locale(locale)
	print("MOBILE_EDGE_MENU_TEST_PASS")
	AppQuit.quit(get_tree())


func _exit_tree() -> void:
	_act_as_phone(false)
	SettingsOverride.restore(_settings)


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _boot() -> void:
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	add_child(_board)
	await _tick(40)
	_mobile = _board.mobile
	assert(_mobile.is_mobile_layout, "board did not apply the mobile layout")


## The canvas, and its safe area reported after the layout was built.
## (Headless reports no screen, so the insets set here stand.)
func _show_on(canvas: Vector2i) -> void:
	get_window().content_scale_size = canvas
	await _tick(8)
	var insets := SCREENS[canvas]
	_mobile.safe_area.left = insets.x
	_mobile.safe_area.top = insets.y
	_mobile.safe_area.right = insets.z
	_mobile.safe_area.bottom = insets.w
	_mobile._retry_safe_area_insets()
	await _tick(4)


func _safe_rect() -> Rect2:
	var screen: Rect2 = _board.get_viewport().get_visible_rect()
	var area := _mobile.safe_area
	return screen.grow_individual(-area.left, -area.top, -area.right, -area.bottom)


func _check_pills(what: String) -> void:
	for btn: Button in [_board.btn_end_main, _board.btn_confirm, _board.btn_cancel]:
		assert(_safe_rect().encloses(btn.get_global_rect()),
				"%s: %s at %s is not inside %s" % [what, btn.name, btn.get_global_rect(), _safe_rect()])


func _rows() -> Array[Button]:
	var rows: Array[Button] = []
	for child in _mobile._mobile_menu_panel.get_children():
		rows.append(child as Button)
	return rows


## With the Turns tray out, which reaches under the menu too.
func _check_menu(what: String) -> void:
	_mobile.trays.set_tracker_open(true)
	await get_tree().create_timer(SETTLE_SEC).timeout
	_mobile.menu_button().pressed.emit()
	await _tick(3)
	var rows := _rows()
	assert(rows.size() == 6, "%s: %d menu rows" % [what, rows.size()])
	for row in rows:
		var rect := row.get_global_rect()
		assert(_safe_rect().encloses(rect), "%s: menu row %s at %s is not inside %s" % [what, row.text, rect, _safe_rect()])
		var inner := rect.grow(-3.0)
		for corner: Vector2 in [Vector2.ZERO, Vector2(1, 0), Vector2(0, 1), Vector2.ONE, Vector2(0.5, 0.5)]:
			var point := inner.position + inner.size * corner
			_move_mouse(point)
			await _tick(1)
			var taker := get_viewport().gui_get_hovered_control()
			assert(taker == row, "%s: at %s %s takes menu row %s's press" % [what, point, taker, row.text])
		_check_drawn_over_all(row, what)
		assert((row.get_theme_stylebox("normal") as StyleBoxFlat).bg_color.a == 1.0,
				"%s: what lies under menu row %s shows through it" % [what, row.text])
	_mobile.menu_button().pressed.emit()
	assert(not _mobile._mobile_menu_panel.visible, "%s: the menu did not close" % what)
	_mobile.trays.set_tracker_open(false)
	await get_tree().create_timer(SETTLE_SEC).timeout


func _check_drawn_over_all(row: Button, what: String) -> void:
	var panel := _mobile._mobile_menu_panel
	var rect := row.get_global_rect()
	for node in _board.find_children("*", "Control", true, false):
		var other := node as Control
		if other == panel or panel.is_ancestor_of(other) or not other.is_visible_in_tree():
			continue
		assert(_layer(other) < _layer(row) or not other.get_global_rect().intersects(rect),
				"%s: %s (z %d) is drawn over menu row %s (z %d)" % [what, other.get_path(), _layer(other), row.text, _layer(row)])


## A canvas item's z with its relative parents' added.
func _layer(item: CanvasItem) -> int:
	var z := item.z_index
	while item.z_as_relative and item.get_parent() is CanvasItem:
		item = item.get_parent()
		z += item.z_index
	return z


func _move_mouse(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	get_viewport().push_input(motion, true)


## A real click on the right end of the Sound row, where the Turns tab is.
func _check_sound_row_press() -> void:
	_mobile.menu_button().pressed.emit()
	await _tick(3)
	var row := _mobile._mobile_sound_button
	var before := GameSettings.sound_volume
	var rect := row.get_global_rect()
	var point := Vector2(rect.end.x - 8.0, rect.get_center().y)
	assert(_mobile.trays.tracker_toggle_button().get_global_rect().has_point(point),
			"the Turns tab is not under the Sound row's end")
	_move_mouse(point)
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = point
		click.global_position = point
		get_viewport().push_input(click, true)
		await _tick(1)
	assert(GameSettings.sound_volume != before, "the Sound row did not take the press")
	assert(not _mobile.trays.is_tracker_open(), "the press opened the Turns tray")
	GameSettings.sound_volume = before
	_mobile.menu_button().pressed.emit()


# --- Touch in the card overlays ---


## What a phone has and this machine may not: a touchscreen (ScrollContainer
## drags only on one) and TouchHelper's fixed touch mode.
func _act_as_phone(on: bool) -> void:
	Input.emulate_touch_from_mouse = on or _emulate_touch
	TouchHelper._is_mobile = on
	TouchHelper._touch_mode = on


## Every card list in an overlay: the ones the board's players scroll.
func _check_scroll_deadzones() -> void:
	var count := 0
	for overlay: String in ["DeckSearchOverlay", "DiscardViewOverlay", "MonsterDeckViewOverlay",
			"ZoneStackViewOverlay", "CardSelectOverlay"]:
		for scroll: ScrollContainer in _board.get_node(overlay).find_children("*", "ScrollContainer", true, false):
			assert(scroll.scroll_deadzone == 40, "%s: scroll deadzone %d" % [scroll.get_path(), scroll.scroll_deadzone])
			count += 1
	assert(count == 6, "%d card lists, wanted 6" % count)


func _cards(count: int) -> Array:
	var cards: Array = []
	for i in range(count):
		var card: Dictionary = CardData.get_card_by_id(CARD).duplicate(true)
		card["id"] = "%s_0_%d" % [CARD, i]
		cards.append(card)
	return cards


func _open_deck_search() -> ScrollContainer:
	var cards := _cards(40)
	_board.deck_search_overlay.show_prompt(cards, cards, "Pick", true, PlayerInput.SearchDecline.NONE,
			func(card: Dictionary, _close: Callable) -> void: _picked.append(card))
	return _board.deck_search_overlay.get_node("DeckSearchPanel/VBox/ScrollContainer")


func _open_card_select() -> ScrollContainer:
	var cards := _cards(40)
	_board.card_pool_select_overlay.show_prompt(cards, cards, "Pick", 0, 40, Callable())
	return _board.card_pool_select_overlay.get_node(
			"CardSelectPanel/VBox/ContentContainer/PoolPanel/PoolVBox/ScrollContainer")


## How many cards the overlay counts as picked.
func _picks(overlay: Control) -> int:
	return _picked.size() if overlay == _board.deck_search_overlay \
			else OverlayGridUtil.grid_cards(overlay._selection_grid).size()


func _check_touch(overlay: Control, open: Callable) -> void:
	_picked.clear()
	if overlay._router:
		overlay._router.match_stacked_view = false
	var scroll: ScrollContainer = open.call()
	await _tick(6)
	var what := String(overlay.name)
	# A card of the top row (at 30 px up the finger is still on it).
	var card: Control = OverlayGridUtil.grid_cards(scroll.get_child(0))[1]
	var middle := card.get_global_rect().get_center()

	await _touch(middle, _steps(Vector2(0, -30)))
	assert(scroll.scroll_vertical == 0, "%s: a 30 px slip scrolled by %d" % [what, scroll.scroll_vertical])
	assert(_picks(overlay) == 1, "%s: a tap with a 30 px slip picked %d" % [what, _picks(overlay)])
	await _tick(4)
	await _touch(middle, [])
	assert(_picks(overlay) == 2, "%s: a still tap picked %d" % [what, _picks(overlay) - 1])
	await _tick(4)

	await _touch(middle, _steps(Vector2(0, -160)))
	assert(scroll.scroll_vertical > 60, "%s: a 160 px drag scrolled by %d" % [what, scroll.scroll_vertical])
	assert(_picks(overlay) == 2, "%s: a drag picked a card" % what)
	await get_tree().create_timer(1.5).timeout # the drag's own momentum

	var from := scroll.scroll_vertical
	for pressed: bool in [true, false]:
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_UP
		wheel.pressed = pressed
		wheel.factor = 1.0
		wheel.position = middle
		wheel.global_position = middle
		get_viewport().push_input(wheel, true)
	assert(scroll.scroll_vertical < from, "%s: the wheel did not scroll" % what)
	overlay.close_unanswered()
	await _tick(4)


## `total` in 10 px moves.
func _steps(total: Vector2) -> Array:
	var steps: Array = []
	for i in range(int(total.length() / 10.0)):
		steps.append(total.normalized() * 10.0)
	return steps


## A finger down at `point`, moved by each of `steps`, and up: the events the
## OS sends, so in the window's pixels (headless opens a tiny one).
func _touch(point: Vector2, steps: Array) -> void:
	var to_window := get_viewport().get_final_transform()
	var down := InputEventScreenTouch.new()
	down.position = to_window * point
	down.pressed = true
	Input.parse_input_event(down)
	await _tick(2)
	for step: Vector2 in steps:
		point += step
		var drag := InputEventScreenDrag.new()
		drag.position = to_window * point
		drag.relative = to_window.basis_xform(step)
		Input.parse_input_event(drag)
		await _tick(1)
	var up := InputEventScreenTouch.new()
	up.position = to_window * point
	up.pressed = false
	Input.parse_input_event(up)
	await _tick(2)
