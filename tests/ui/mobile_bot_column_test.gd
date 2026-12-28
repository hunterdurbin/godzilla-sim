extends Node

## The mobile layout's top-left column at a bot table
## (hunterdurbin/godzilla-sim-issue-tracker#316): the opponent hand buttons,
## the Show / Hide Bot Cards toggle and Save Game overlap neither each other
## nor any other button, board or the end screen's rematch deck pick, in
## English and Japanese, at the phone and tablet canvas shapes (the mobile
## export stretches with aspect "expand" from 1280x720), with and without a
## notch. Below 16:9 the drawn boards keep clear of the whole corner in every
## board view, the opponent hand buttons and the deck pick included, both
## boards and both hands stay centred on one line, and the slots of your
## discard pile and monster deck keep clear of the buttons beside them
## (hunterdurbin/godzilla-sim-issue-tracker#389).
## At 16:9 and wider the boards stand where they did before that change
## (WIDE_BOARDS). A controller walks down the column and A works the toggle.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> MobileBotColumnTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const ReportedScreen := preload("res://tests/ui/reported_screen.gd")

## 16:9, 16:10, 4:3, 6:5 (an unfolded phone), square, 19.5:9, 20:9, 21:9.
const CANVASES: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1280, 800), Vector2i(1280, 960),
	Vector2i(1280, 1067), Vector2i(1280, 1280),
	Vector2i(1560, 720), Vector2i(1600, 720), Vector2i(1680, 720),
]
## Safe-area insets (left, top, right, bottom) tried on the narrow canvases: a
## tablet's status and home bars, a notch at both sides and at one.
const NARROW_INSETS: Array[Vector4] = [Vector4(0, 28, 0, 23), Vector4(50, 0, 50, 23), Vector4(0, 0, 50, 23)]
## The drawn boards at 16:9 and wider without a notch, by view (the
## opponent's, yours), x counted from the canvas's middle.
const WIDE_BOARDS: Array[Array] = [
	[Rect2(-246.5, 10, 493, 227), Rect2(-402.5, 239, 805, 371)],
	[Rect2(-401.5, 10, 803, 370), Rect2(-247.5, 382, 495, 228)],
	[Rect2(-324.5, 10, 649, 299), Rect2(-324.5, 311, 649, 299)],
]
## Where both hand button stacks start there once the hands are dealt, from
## the canvas's middle, and the deck pick's width.
const WIDE_STACK_LEFT := -575.0
const WIDE_PICK_W := 240.0
## Your board's share enlarged at 16:10 and 4:3: it gives up 1.7% at most.
const ENLARGED_SHARE := 0.62
const LEAST_ENLARGED_SHARE := 0.61


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _tap(action: StringName) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _tick(2)


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map()
	var settings := SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = true
	var locale := TranslationServer.get_locale()
	for language: String in ["en", "ja"]:
		TranslationServer.set_locale(language)
		var board: Node = await _boot()
		await _check_canvases(board, language + " first-player choice")
		await _deal(board)
		for shown: bool in [false, true]:
			board.hand.bot_cards_button.button_pressed = shown
			await _check_canvases(board, "%s bot cards %s" % [language, "shown" if shown else "hidden"])
		if language == "en":
			await _walk_column(board)
		board.end_game.concede(0)
		await _tick(30)
		assert(board.end_game.rematch_deck_select.is_visible_in_tree(), "no rematch deck pick to check")
		await _check_canvases(board, language + " end screen")
		if language == "en":
			await _check_pick_without_save(board)
		board.queue_free()
		await _tick(5)
	TranslationServer.set_locale("en")
	for insets: Vector4 in [Vector4.ZERO, NARROW_INSETS[0], NARROW_INSETS[2]]:
		await _check_reported_screen(insets)
	TranslationServer.set_locale(locale)
	SettingsOverride.restore(settings)
	print("MOBILE_BOT_COLUMN_TEST_PASS")
	AppQuit.quit(get_tree())


## A 4:3 display that reports `insets` itself, as a tablet does: the boards
## stand clear once the layout has asked it again, after a resize and in every
## frame between.
func _check_reported_screen(insets: Vector4) -> void:
	get_window().content_scale_size = CANVASES[2]
	var board: Node = await _boot(insets)
	await _deal(board)
	await get_tree().create_timer(0.5).timeout # past the layout's 0.2 s retry
	var what := "a 4:3 display with insets %s" % insets
	await _check_views(board, what, false)
	board.mobile.view_toggle_button().pressed.emit() # the opponent's board enlarged
	await _tick(8)
	for canvas: Vector2i in [CANVASES[3], CANVASES[2]]:
		get_window().content_scale_size = canvas
		for frame in range(4):
			await _tick(1) # on to the next frame: what stands now is what the last one drew
			_check_narrow(board, 1, "%s, resized to %s, frame %d" % [what, canvas, frame])
	get_window().content_scale_size = CANVASES[0]
	board.queue_free()
	await _tick(5)


## `reported` (the insets of a display to stand in): none for headless's own.
func _boot(reported: Variant = null) -> Node:
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	if reported != null:
		var area: Node = board.find_child("MobileSafeArea", true, false)
		area.set_script(ReportedScreen)
		area.insets = reported
	add_child(board)
	await _tick(40)
	assert(board.mobile.is_mobile_layout, "board did not apply the mobile layout")
	return board


## Past the first-player choice, until the bot's hand is dealt.
func _deal(board: Node) -> void:
	for i in range(600):
		if not board.hand_for(1).managed_cards.is_empty():
			await _tick(10)
			return
		for button: Button in board.find_children("*", "Button", true, false):
			if button.is_visible_in_tree() and button.text == tr("STR_GB_GO_FIRST"):
				button.pressed.emit()
		await _tick(1)
	assert(false, "no hand was dealt")


func _check_canvases(board: Node, what: String) -> void:
	for canvas: Vector2i in CANVASES:
		get_window().content_scale_size = canvas
		await _tick(8)
		await _check_views(board, "%s at %s" % [what, canvas], canvas.x * 9 >= canvas.y * 16)
		if canvas.x * 9 < canvas.y * 16:
			for insets: Vector4 in NARROW_INSETS:
				await _set_insets(board, insets)
				await _check_views(board, "%s at %s, insets %s" % [what, canvas, insets], false)
			await _set_insets(board, Vector4.ZERO)
	get_window().content_scale_size = CANVASES[0]
	await _tick(8)


## The safe area as a phone reports it late (headless reports no screen, so
## the insets set here stand until the next resize).
func _set_insets(board: Node, insets: Vector4) -> void:
	var area: MobileSafeArea = board.mobile.safe_area
	area.left = insets.x
	area.top = insets.y
	area.right = insets.z
	area.bottom = insets.w
	if area.is_unset(): # the retry leaves a screen without insets alone
		board.mobile.fab.place()
		board.mobile._place_mobile_menu()
		board.mobile.place_boards()
	else:
		board.mobile._retry_safe_area_insets()
	await _tick(8)


## Each board view in turn: the toggle cycles through three, back to the default.
func _check_views(board: Node, what: String, wide: bool) -> void:
	for view in range(3):
		var here := "%s, view %d" % [what, view]
		_check(board, here)
		if wide:
			_check_unchanged(board, view, here)
		else:
			_check_narrow(board, view, here)
		board.mobile.view_toggle_button().pressed.emit()
		await _tick(8)


## An online match has no Save Game: the deck pick keeps to the column all
## the same, and goes back to its own width and place on a screen that turns
## wide again (a phone folded shut).
func _check_pick_without_save(board: Node) -> void:
	var save: Button = board.system_menu.save_game_button
	var pick: Control = board.end_game.rematch_deck_select
	board.system_menu.save_game_button = null
	save.visible = false
	board.mobile.view_toggle_button().pressed.emit() # the opponent's board enlarged
	pick.position = Vector2(10, 130) # as EndGameController builds it
	for canvas: Vector2i in [CANVASES[1], CANVASES[0], CANVASES[2], CANVASES[5], CANVASES[1]]:
		get_window().content_scale_size = canvas
		await _tick(8)
		var rect := pick.get_global_rect()
		if canvas.x * 9 >= canvas.y * 16:
			assert(rect.position == Vector2(10, 130) and rect.size.x == WIDE_PICK_W,
					"online end screen, wide again at %s: the deck pick is at %s" % [canvas, rect])
			continue
		assert(not rect.intersects(_drawn_board(board, 1)) and not rect.intersects(board.hand.bot_cards_button.get_global_rect()),
				"online end screen at %s: the deck pick is at %s" % [canvas, rect])
	board.system_menu.save_game_button = save
	get_window().content_scale_size = CANVASES[0]
	await _tick(8)


## `seat`'s playmat as drawn.
func _drawn_board(board: Node, seat: int) -> Rect2:
	var mat: Control = board.board_for(seat).get_node("BoardBg")
	return mat.get_global_rect()


func _check_unchanged(board: Node, view: int, what: String) -> void:
	var middle: float = board.get_viewport().get_visible_rect().size.x / 2.0
	for i in range(2):
		var drawn := _drawn_board(board, 1 - i)
		var expected: Rect2 = WIDE_BOARDS[view][i]
		expected.position.x += middle
		assert((drawn.position - expected.position).abs() < Vector2(1.5, 1.5)
				and (drawn.end - expected.end).abs() < Vector2(1.5, 1.5),
				"%s: seat %d's board moved from %s to %s" % [what, 1 - i, expected, drawn])
	if not board.hand_for(0).managed_cards.is_empty():
		for stack: String in ["HandButtonStack", "OpponentHandButtonStack"]:
			var left: float = board.get_node(stack).offset_left - middle
			assert(absf(left - WIDE_STACK_LEFT) < 1.5, "%s: %s moved to %s from the middle" % [what, stack, left])
	assert(board.end_game.rematch_deck_select.size.x == WIDE_PICK_W, "%s: the deck pick's width changed" % what)


## Below 16:9: the corner clear of the boards, one line through both boards
## and hands, and the cards of your board clear of the buttons beside it.
func _check_narrow(board: Node, view: int, what: String) -> void:
	var opponent := _drawn_board(board, 1)
	var own := _drawn_board(board, 0)
	var corner: Dictionary[String, Control] = {
		"opp hand buttons": board.get_node("OpponentHandButtonStack"),
		"bot cards toggle": board.hand.bot_cards_button,
		"Save Game": board.system_menu.save_game_button,
		"rematch pick": board.end_game.rematch_deck_select,
		"menu": board.mobile.menu_button(),
	}
	for id: String in corner:
		if not corner[id].is_visible_in_tree():
			continue
		var rect := corner[id].get_global_rect()
		for drawn: Rect2 in [opponent, own]:
			assert(not rect.intersects(drawn), "%s: a board at %s reaches under %s at %s" % [what, drawn, id, rect])
	var middle := own.get_center().x
	assert(absf(middle - opponent.get_center().x) < 1.5, "%s: the boards are centred on %s and %s" % [
			what, middle, opponent.get_center().x])
	for seat in range(2):
		var hand: Node2D = board.hand_for(seat)
		if hand.managed_cards.is_empty():
			continue
		var card: Control = hand.managed_cards[0]
		assert(absf(hand.global_position.x + card.size.x * card.scale.x / 2.0 - middle) < 1.5,
				"%s: seat %d's hand is not over the boards' middle %s" % [what, seat, middle])
	var share := own.size.y / (own.size.y + opponent.size.y)
	var screen: Vector2 = board.get_viewport().get_visible_rect().size
	var notched: bool = board.mobile.safe_area.right > 0.0
	if view == 0 and screen.x > screen.y * 1.3 and not notched:
		assert(share > LEAST_ENLARGED_SHARE - 0.002 and share < ENLARGED_SHARE + 0.002,
				"%s: your board enlarged has %s of the height" % [what, share])
	elif view == 1:
		assert(opponent.size.x > own.size.x * 1.05, "%s: the opponent's board is hardly enlarged: %s, yours %s" % [
				what, opponent, own])
	elif view == 2:
		assert(absf(opponent.size.x - own.size.x) < 2.5, "%s: balanced boards at %s and %s" % [what, opponent, own])
	for slot: Control in [board.board_for(0).discard_display, board.board_for(0).monster_info_display]:
		for button: Control in [board.btn_end_main, board.btn_confirm, board.btn_cancel, board.mobile.view_toggle_button()]:
			assert(not slot.get_global_rect().intersects(button.get_global_rect()), "%s: %s at %s covers your %s at %s" % [
					what, button.name, button.get_global_rect(), slot.name, slot.get_global_rect()])


func _check(board: Node, what: String) -> void:
	var column: Dictionary[String, Control] = {
		"Save Game": board.system_menu.save_game_button,
		"bot cards toggle": board.hand.bot_cards_button,
	}
	var others: Dictionary[String, Control] = {
		"opp hand toggle": board.opponent_hand_toggle_button,
		"opp sort": board.opponent_sort_hand_button,
		"hand toggle": board.hand_toggle_button,
		"sort": board.sort_hand_button,
		"menu": board.mobile.menu_button(),
		"CP tab": board.mobile.trays.cp_toggle_button(),
		"log tab": board.mobile.trays.log_toggle_button(),
		"turns tab": board.mobile.trays.tracker_toggle_button(),
		"view toggle": board.mobile.view_toggle_button(),
		"rematch pick": board.end_game.rematch_deck_select,
	}
	others["own board"] = board.board_for(0).get_node("LayoutContainer")
	others["opponent board"] = board.board_for(1).get_node("LayoutContainer")
	var screen: Rect2 = board.get_viewport().get_visible_rect()
	for id: String in column:
		var rect := column[id].get_global_rect()
		assert(screen.encloses(rect), "%s: %s off screen: %s" % [what, id, rect])
		for other: String in column:
			assert(other == id or not rect.intersects(column[other].get_global_rect()),
				"%s: %s overlaps %s: %s %s" % [what, id, other, rect, column[other].get_global_rect()])
		for other: String in others:
			if not others[other].is_visible_in_tree():
				continue
			assert(not rect.intersects(others[other].get_global_rect()),
				"%s: %s overlaps %s: %s %s" % [what, id, other, rect, others[other].get_global_rect()])


## Down the left column by controller: opp hand buttons, bot cards toggle
## (A flips it, twice), Save Game, CP tab, and back up.
func _walk_column(board: Node) -> void:
	var nav: Node = board.get_node("GamepadBoardNav")
	var press := InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_DPAD_DOWN
	press.pressed = true
	Input.parse_input_event(press)
	await _tick(3)
	press = press.duplicate()
	press.pressed = false
	Input.parse_input_event(press)
	await _tick(2)
	var toggle: Button = board.hand.bot_cards_button
	toggle.button_pressed = false
	nav.place_cursor("ap_opp_sort_hand")
	await _tick(1)
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element == "sys_bot_cards", "down from the opp stack: %s" % nav.snapshot().element)
	await _tap(&"pad_confirm")
	assert(toggle.button_pressed, "A did not show the bot's cards")
	await _tap(&"pad_confirm")
	assert(not toggle.button_pressed, "second A did not hide the bot's cards")
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element == "sys_save", "down from the toggle: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element == "sys_cp", "down from Save Game: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "sys_save", "up from the CP tab: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "sys_bot_cards", "up from Save Game: %s" % nav.snapshot().element)
