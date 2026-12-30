extends Node

## The mobile layout's runtime chrome by touch
## (hunterdurbin/godzilla-sim-issue-tracker#310): the order it sits in (GUI
## picking is tree order), the FAB grid opening and closing, the log / CP /
## tracker trays and the log tab's unread badge, the floating chat bar's
## field, where everything goes once the safe-area insets arrive late, and
## where the open chat bar sits, with and without an on-screen keyboard
## (hunterdurbin/godzilla-sim-issue-tracker#451).
## The controller's side of the same chrome is GamepadBoardNavMobileTest.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> MobileChromeTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
## Longer than any tray or FAB tween.
const SETTLE_SEC := 0.6
const ReportedKeyboard := preload("res://tests/ui/reported_keyboard.gd")
## Canvas size and a phone's display that shows it: 16:9 and a wide 19.5:9.
const PHONES: Dictionary[Vector2i, Vector2i] = {
	Vector2i(1280, 720): Vector2i(1920, 1080),
	Vector2i(1560, 720): Vector2i(2532, 1170),
}
const CHAT_BAR_HEIGHT := 64.0

var _settings: Dictionary = {} # SettingsOverride snapshot
var _board: Node
var _mobile: MobileLayout


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	_settings = SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = true
	await get_tree().process_frame
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	_board.get_node("MobileLayout/MobileChatBar").set_script(ReportedKeyboard)
	get_tree().root.add_child(_board)
	for i in range(40):
		await get_tree().process_frame
	_mobile = _board.mobile
	assert(_mobile.is_mobile_layout, "board did not apply the mobile layout")
	_check_tree_order()
	await _check_fab()
	await _check_log_tray()
	await _check_cp_tray()
	await _check_tracker_tray()
	_check_chat_field()
	await _check_late_safe_area()
	await _check_chat_bar_place()
	print("MOBILE_CHROME_TEST_PASS")
	AppQuit.quit(get_tree())


func _exit_tree() -> void:
	SettingsOverride.restore(_settings)


func _settle() -> void:
	await get_tree().create_timer(SETTLE_SEC).timeout


func _press_at(control: Control) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	control.gui_input.emit(press)


## A later sibling takes the press where two overlap, whatever their z: the
## Turns tab stays pressable over the open FAB grid's backdrop, the CP and
## log tabs do not; the open "..." menu comes last, over all of them. No
## chat bar: headless has no virtual keyboard.
func _check_tree_order() -> void:
	var chrome: Array[Node] = _mobile.get_children().filter(func(n: Node) -> bool: return n is Control)
	var want: Array[Control] = [
		_mobile.view_toggle_button(),
		_mobile.trays.log_toggle_button(),
		_mobile.trays._cp_panel,
		_mobile.trays.cp_toggle_button(),
		_mobile.fab._backdrop,
		_mobile.fab.container(),
		_mobile.menu_button(),
		_mobile._mobile_phase_label,
		_mobile.get_node("MobileTrackerPanel"),
		_mobile.trays.tracker_toggle_button(),
		_mobile._mobile_menu_backdrop,
		_mobile._mobile_menu_panel,
	]
	assert(chrome.size() == want.size(), "chrome pieces: %d, wanted %d" % [chrome.size(), want.size()])
	for i in range(want.size()):
		assert(chrome[i] == want[i], "chrome piece %d is %s, wanted %s" % [i, chrome[i], want[i]])


func _check_fab() -> void:
	var toggles: Array[bool] = []
	_mobile.fab.toggled.connect(func(expanded: bool) -> void: toggles.append(expanded))
	var backdrop: Control = _mobile.fab._backdrop
	var pills: Array[Button] = [_board.btn_end_main, _board.btn_confirm, _board.btn_cancel]
	var grid: Array[Button] = [_board.btn_play_battle, _board.btn_play_monster, _board.btn_play_strategy,
			_board.btn_gain_rage, _board.btn_invade]
	_expect_fab(false, backdrop, pills, grid, "at the start")

	_mobile.fab.main_button().pressed.emit()
	await _settle()
	_expect_fab(true, backdrop, pills, grid, "after a press")
	assert(toggles == [true], "opening signalled %s" % [toggles])
	# Battle, Monster, Strategy over Rage, Invade.
	assert(grid[0].position == Vector2(10, 0) and grid[1].position == Vector2(107, 0)
			and grid[2].position == Vector2(204, 0) and grid[3].position == Vector2(58.5, 113)
			and grid[4].position == Vector2(155.5, 113),
			"grid laid out at %s" % [grid.map(func(b: Button) -> Vector2: return b.position)])

	_press_at(backdrop)
	assert(not _mobile.fab.is_expanded(), "a press beside the grid did not close it")
	await _settle()
	_expect_fab(false, backdrop, pills, grid, "after a press beside it")
	assert(toggles == [true, false], "closing signalled %s" % [toggles])

	_mobile.fab.main_button().pressed.emit()
	await _settle()
	_mobile.fab.collapse_instant()
	_expect_fab(false, backdrop, pills, grid, "after collapse_instant")
	assert(toggles == [true, false, true, false], "an instant close signalled %s" % [toggles])
	_mobile.fab.collapse_instant()
	assert(toggles.size() == 4, "closing a closed grid signalled")

	_mobile.fab.main_button().pressed.emit()
	await _settle()
	_mobile.fab.set_shown(false)
	assert(not _mobile.fab.is_expanded() and not backdrop.visible, "hiding the FAB left its grid open")
	_mobile.fab.set_shown(true)

	for btn: Button in grid:
		assert(_mobile.fab.is_action_button(btn), "%s is no FAB action button" % btn.name)
	assert(not _mobile.fab.is_action_button(_board.btn_end_main), "End Main counts as a FAB action button")


func _expect_fab(open: bool, backdrop: Control, pills: Array[Button], grid: Array[Button], when: String) -> void:
	assert(_mobile.fab.is_expanded() == open, "%s: is_expanded() is not %s" % [when, open])
	assert(backdrop.visible == open, "%s: backdrop visible is not %s" % [when, open])
	for btn: Button in pills:
		assert(btn.visible != open, "%s: %s visible is not %s" % [when, btn.name, not open])
	for btn: Button in grid:
		assert(btn.visible == open, "%s: %s visible is not %s" % [when, btn.name, open])


func _check_log_tray() -> void:
	var panel: Control = _board.get_node("LogPanel")
	var tab := _mobile.trays.log_toggle_button()
	var badge: Label = _mobile.trays._log_badge
	assert(panel.position.x == -320.0 and tab.offset_left == 4.0, "the log tray does not start closed")
	assert(not badge.visible, "an unread badge with nothing unread")
	_board.log_chat.receive_chat(1, "gg")
	_board.log_chat.receive_chat(1, "wp")
	assert(badge.visible and badge.text == "2", "two unread lines show '%s'" % badge.text)

	tab.pressed.emit()
	await _settle()
	assert(_mobile.trays.is_log_open() and panel.position.x == 0.0, "the log tab did not open its tray")
	assert(tab.offset_left == 324.0 and tab.offset_right == 374.0, "the log tab did not ride its tray")
	assert(not badge.visible, "opening the log kept the badge")
	_board.log_chat.receive_chat(1, "again")
	assert(not badge.visible, "a line on the open log raised the badge")
	_mobile.trays.set_log_open(true)
	assert(_mobile.trays.is_log_open(), "opening the open log closed it")

	_mobile.trays.set_log_open(false)
	await _settle()
	assert(panel.position.x == -320.0 and tab.offset_left == 4.0 and tab.offset_right == 54.0,
			"the log tray did not close")
	_board.log_chat.receive_chat(1, "after")
	assert(badge.visible and badge.text == "1", "the count did not restart: '%s'" % badge.text)


func _check_cp_tray() -> void:
	var panel: Control = _mobile.trays._cp_panel
	var tab := _mobile.trays.cp_toggle_button()
	assert(panel.position.x == -180.0 and tab.offset_left == 4.0, "the CP tray does not start closed")
	var displays: Array[MatchView.SeatDisplay] = _board.session.match.seat_displays()
	_mobile.trays.sync_cp(displays)
	var me: MatchView.SeatDisplay = displays[0]
	var opponent: MatchView.SeatDisplay = displays[1]
	assert(_mobile.trays._cp_local_cp_label.text == NumberFormat.thousands(me.cp_total())
			and _mobile.trays._cp_local_threat_label.text == NumberFormat.thousands(me.threat_total())
			and _mobile.trays._cp_opp_cp_label.text == NumberFormat.thousands(opponent.cp_total())
			and _mobile.trays._cp_opp_threat_label.text == NumberFormat.thousands(opponent.threat_total()),
			"the CP tray does not show the seats' totals")
	# Threat is never 0 once a monster is out: the labels start at "0".
	assert(_mobile.trays._cp_local_threat_label.text != "0", "the CP tray was not synced")
	tab.pressed.emit()
	await _settle()
	assert(panel.position.x == 0.0 and tab.offset_left == 184.0 and tab.offset_right == 234.0,
			"the CP tab did not open its tray")
	tab.pressed.emit()
	await _settle()
	assert(panel.position.x == -180.0 and tab.offset_left == 4.0, "the CP tab did not close its tray")


func _check_tracker_tray() -> void:
	var panel: Control = _mobile.get_node("MobileTrackerPanel")
	var tab := _mobile.trays.tracker_toggle_button()
	assert(panel.offset_left == 0.0 and tab.offset_right == -4.0, "the tracker tray does not start closed")
	tab.pressed.emit()
	await _settle()
	assert(_mobile.trays.is_tracker_open() and panel.offset_left == -144.0 and panel.offset_right == -4.0
			and tab.offset_left == -194.0 and tab.offset_right == -144.0, "the Turns tab did not open its tray")
	_mobile.trays.set_tracker_open(false)
	await _settle()
	assert(not _mobile.trays.is_tracker_open() and panel.offset_left == 0.0 and tab.offset_left == -54.0,
			"the tracker tray did not close")


## The bar itself is built only where the OS shows a keyboard, so a stand-in
## field drives it.
func _check_chat_field() -> void:
	var field := LineEdit.new()
	field.max_length = LogChat.CHAT_MAX_LENGTH
	var count := Label.new()
	_mobile.chat_bar._field = field
	_mobile.chat_bar._char_count = count
	field.text = "hello"
	_mobile.chat_bar._on_text_changed(field.text)
	assert(count.text == str(LogChat.CHAT_MAX_LENGTH - 5), "characters left: '%s'" % count.text)
	_mobile.chat_bar._on_submitted(field.text)
	var sent: Dictionary = _board.log_chat.log_tokens.back()
	assert(sent.get("type") == "chat" and sent.get("text") == "hello", "sent %s" % sent)
	assert(field.text.is_empty() and count.text == str(LogChat.CHAT_MAX_LENGTH), "sending kept the text")
	_mobile.chat_bar._field = null
	_mobile.chat_bar._char_count = null
	field.free()
	count.free()


## A phone may report its safe area only after the layout is built: the retry
## then moves every piece of chrome clear of it, an open tray's tab included.
## (Headless reports no screen, so the insets set here stand.)
func _check_late_safe_area() -> void:
	_mobile.trays.set_log_open(true)
	await _settle()
	var prompt: Control = _board.action_prompt_panel
	assert(prompt.offset_left == 20.0 and prompt.offset_bottom == -160.0, "the action prompt starts at %s" % prompt.get_rect())
	_mobile.safe_area.left = 50.0
	_mobile.safe_area.right = 30.0
	_mobile.safe_area.top = 25.0
	_mobile.safe_area.bottom = 40.0
	_mobile._retry_safe_area_insets()
	var fab := _mobile.fab.container()
	assert(fab.offset_right == -34.0 and fab.offset_left == -333.0
			and fab.offset_bottom == -44.0 and fab.offset_top == -355.0, "the FAB at %s" % fab.get_rect())
	assert(_mobile.trays.log_toggle_button().offset_left == 370.0, "the open log's tab did not move")
	assert(_mobile.trays.cp_toggle_button().offset_left == 50.0, "the CP tab did not move")
	assert(_mobile.trays.tracker_toggle_button().offset_right == -30.0, "the Turns tab did not move")
	assert(_mobile.menu_button().offset_right == -34.0 and _mobile.menu_button().offset_top == 49.0,
			"the menu button did not move")
	assert(_mobile._mobile_menu_panel.offset_top == 112.0, "the menu panel did not move")
	assert(_mobile._mobile_phase_label.offset_right == -80.0, "the phase label did not move")
	assert(prompt.offset_left == 54.0 and prompt.offset_bottom == -184.0, "the action prompt did not move")
	_mobile.trays.set_log_open(false)
	await _settle()
	assert(_mobile.trays.log_toggle_button().offset_left == 50.0, "the closed log's tab is not clear of the inset")


## The real bar, with and without insets: along the bottom edge with no
## keyboard, on the keyboard's top while one is up, whatever its height, and
## never off the screen on the way. Its strip reaches the screen's edges; the
## field and the counter in it keep clear of the insets.
func _check_chat_bar_place() -> void:
	var chat: ReportedKeyboard = _mobile.chat_bar
	chat._build_bar()
	for canvas: Vector2i in PHONES:
		for insets: Vector4 in [Vector4.ZERO, Vector4(50, 25, 30, 40)]:
			get_window().content_scale_size = canvas
			_mobile.safe_area.left = insets.x
			_mobile.safe_area.top = insets.y
			_mobile.safe_area.right = insets.z
			_mobile.safe_area.bottom = insets.w
			chat.screen = PHONES[canvas]
			chat.keyboard = 0
			await get_tree().process_frame
			assert(not chat._bar.visible, "the chat bar starts open")
			chat.open()
			await _expect_chat_bar(0.0, "with no keyboard")
			_check_chat_bar_presses()
			# 3% is less than the bottom inset.
			for share: float in [0.4, 0.55, 0.3, 0.03, 0.0, 0.4]:
				chat.keyboard = roundi(chat.screen.y * share)
				await _expect_chat_bar(share, "with a keyboard of %d%%" % roundi(share * 100))
			_check_chat_bar_presses()
			chat.keyboard = 0
			await _expect_chat_bar(0.0, "opened again")
			# The screen changes size under the open bar.
			get_window().content_scale_size = canvas + Vector2i(0, 240)
			await get_tree().process_frame
			await _expect_chat_bar(0.0, "on a taller screen")
			chat._close()
	get_window().content_scale_size = PHONES.keys()[0]


## A press on the open bar's strip, below the field too, keeps it; one beside
## it closes it. Leaves it open.
func _check_chat_bar_presses() -> void:
	var chat := _mobile.chat_bar
	var strip := chat._bar.get_global_rect()
	for at: Vector2 in [strip.get_center(), strip.position + Vector2(2, 2), strip.end - Vector2(2, 2),
			Vector2(strip.get_center().x, strip.end.y - 2.0)]:
		_press_screen_at(at)
		assert(chat._bar.visible, "a press at %s on the chat bar %s closed it" % [at, strip])
	_press_screen_at(Vector2(strip.get_center().x, strip.position.y - 4.0))
	assert(not chat._bar.visible, "a press above the chat bar left it open")
	chat.open()


func _press_screen_at(at: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	press.global_position = at
	_mobile.chat_bar.close_on_outside_press(press)


## Waits out the bar's slide to a keyboard of `share` of the screen's height.
func _expect_chat_bar(share: float, when: String) -> void:
	var screen := _board.get_viewport().get_visible_rect() as Rect2
	var area := _mobile.safe_area
	var chat := _mobile.chat_bar
	var what := "%s at %s, insets %s" % [when, screen.size, [area.left, area.right, area.bottom]]
	for i in range(40):
		await get_tree().process_frame
		assert(screen.encloses(chat._bar.get_global_rect()),
				"%s: the chat bar at %s is off the screen" % [what, chat._bar.get_global_rect()])
	var keyboard := screen.size.y * share
	var top := screen.end.y - maxf(keyboard, area.bottom) - CHAT_BAR_HEIGHT
	_expect_rect(chat._bar, Rect2(0.0, top, screen.size.x, screen.end.y - keyboard - top), what)
	# 10 in from each side, and centred in the strip's part above the inset.
	var field := chat._field.get_global_rect()
	var count := chat._char_count.get_global_rect()
	assert(is_equal_approx(field.position.x, area.left + 10.0), "%s: the field starts at %s" % [what, field])
	assert(is_equal_approx(count.end.x, screen.end.x - area.right - 10.0), "%s: the counter ends at %s" % [what, count])
	for rect: Rect2 in [field, count]:
		assert(absf(rect.get_center().y - top - CHAT_BAR_HEIGHT / 2.0) <= 1.0,
				"%s: %s is not in the middle of the bar's row at %s" % [what, rect, top])


func _expect_rect(control: Control, want: Rect2, what: String) -> void:
	var rect := control.get_global_rect()
	assert(rect.position.distance_to(want.position) < 1.0 and rect.size.distance_to(want.size) < 1.0,
			"%s: the chat bar is at %s, not %s" % [what, rect, want])
