extends Node

## The mobile layout's top-left column at a bot table
## (hunterdurbin/godzilla-sim-issue-tracker#316): the opponent hand buttons,
## the Show / Hide Bot Cards toggle and Save Game overlap neither each other
## nor any other button, board or the end screen's rematch deck pick, in
## English and Japanese, at the phone and tablet canvas shapes (the mobile
## export stretches with aspect "expand" from 1280x720). The playmats are
## held to it at the default board view on every shape and at the enlarged and
## balanced views from 16:9 up: at 16:10 and 4:3 an enlarged board reaches
## under the whole top-left corner, the opponent hand buttons included. A
## controller walks down the column and A works the toggle.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> MobileBotColumnTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")

## 16:9, 16:10, 4:3, 19.5:9, 20:9, 21:9.
const CANVASES: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1280, 800), Vector2i(1280, 960),
	Vector2i(1560, 720), Vector2i(1600, 720), Vector2i(1680, 720),
]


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
		board.queue_free()
		await _tick(5)
	TranslationServer.set_locale(locale)
	SettingsOverride.restore(settings)
	print("MOBILE_BOT_COLUMN_TEST_PASS")
	AppQuit.quit(get_tree())


func _boot() -> Node:
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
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
		_check(board, "%s at %s" % [what, canvas])
		var wide := canvas.x * 9 >= canvas.y * 16
		# The view toggle cycles through three views, back to the default.
		for i in range(3):
			board.mobile.view_toggle_button().pressed.emit()
			await _tick(8)
			if wide:
				_check(board, "%s at %s, view %d" % [what, canvas, (i + 1) % 3])
	get_window().content_scale_size = CANVASES[0]
	await _tick(8)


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
			# 2 px: at 16:10 Save Game's corner meets the playmat box's.
			var slack := -2.0 if other.ends_with("board") else 0.0
			assert(not rect.intersects(others[other].get_global_rect().grow(slack)),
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
