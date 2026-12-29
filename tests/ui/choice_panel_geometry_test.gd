extends Node

## Regression test for the effect-choice panel geometry. Boots a solo
## GameBoard, shows a two-option choice with card thumbnails, and asserts
## the panel is fully on screen, sits above the hand toggle/sort buttons,
## and hugs its content height (no gap under the last button). Then a mobile
## board with a long question open before its layout applies, as a loaded
## match's can be: the "+" and its buttons stay hidden and the "Turns" tab
## covers none of the panel (hunterdurbin/godzilla-sim-issue-tracker#418).
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> ChoicePanelGeometryTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")


func _ready() -> void:
	# Card flights Off (hunterdurbin/godzilla-sim-issue-tracker#300): the test
	# ignores settings.cfg (no flights play).
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	await get_tree().process_frame
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(board)
	# Let the solo game boot + layout settle
	for i in range(30):
		await get_tree().process_frame
	var ids: Array[String] = ["EBP04-089", "EBP04-089"]
	var opts: Array[String] = ["Inherited Life (Strategy 1)", "Inherited Life (Strategy 2)"]
	board.asks.open(ChoiceAsk.new(0, opts, "Choose ability", ids))
	for i in range(5):
		await get_tree().process_frame

	var panel: Control = board.choice_panel.control()
	assert(panel != null, "no choice panel")
	var pr: Rect2 = panel.get_global_rect()
	var vp: Rect2 = board.get_viewport_rect()
	print("viewport=", vp, " panel=", pr)
	assert(pr.position.y >= 0.0, "panel top above screen: %s" % pr)
	assert(pr.end.y <= vp.size.y + 0.5, "panel bottom off screen: %s vs %s" % [pr, vp])
	assert(pr.end.x <= vp.size.x + 0.5, "panel right off screen")
	assert(pr.size.y >= 100.0, "panel collapsed: %s" % pr)

	# Above the hand toggle/sort buttons
	for hb in [board.hand_toggle_button, board.sort_hand_button]:
		if hb and hb.visible:
			var br: Rect2 = hb.get_global_rect()
			assert(pr.end.y <= br.position.y + 0.5, "panel overlaps hand button: panel=%s btn=%s" % [pr, br])

	# The prompt header lives INSIDE the panel now — the bottom-left
	# ActionPrompt must stay hidden during a choice.
	var header: Label = panel.get_node("ChoiceInner/ChoiceHeader")
	assert(header != null and header.visible, "no header inside choice panel")
	assert(header.text == "Choose ability", "header text mismatch: %s" % header.text)
	var action_prompt: Control = board.get_node("ActionPrompt")
	assert(not action_prompt.visible, "ActionPrompt visible during choice")

	# No big gap under the buttons: panel height ~= header + content + margins
	# (20 stylebox margins + 6 separation between header and scroll).
	var content_h: float = board.choice_panel.container.size.y + header.size.y + 26.0
	assert(absf(pr.size.y - content_h) <= 12.0, "gap mismatch: panel_h=%f content=%f" % [pr.size.y, content_h])

	board.free()
	await _check_mobile(opts, ids)

	print("CHOICE_GEOM_TEST_PASS")
	get_tree().quit(0)


func _check_mobile(opts: Array[String], ids: Array[String]) -> void:
	SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = true
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(board)
	# The layout applies at the end of this frame.
	board.asks.open(ChoiceAsk.new(0, opts, "A question\nof several\nlines, tall enough\nto reach the tab", ids))
	for i in range(30):
		await get_tree().process_frame

	var fab: MobileFab = board.mobile.fab
	# Not End Main: this solo match goes on to offer the turn's actions, which
	# an engine waiting on its own choice does not.
	for button: Button in [fab.main_button(), board.btn_confirm, board.btn_cancel]:
		assert(not button.is_visible_in_tree(), "'%s' shows over the choice" % button.text)
	var pr: Rect2 = board.choice_panel.control().get_global_rect()
	var tab: Rect2 = board.mobile.trays.tracker_toggle_button().get_global_rect()
	print("mobile panel=", pr, " tab=", tab)
	assert(pr.position.y < tab.end.y, "the panel is too short to test the tab: %s vs %s" % [pr, tab])
	assert(not pr.intersects(tab), "the Turns tab covers the choice: %s vs %s" % [pr, tab])
	assert(board.get_viewport_rect().encloses(pr), "mobile panel off screen: %s" % pr)

	board.choice_panel.close()
	assert(fab.main_button().is_visible_in_tree(), "the + did not come back")
