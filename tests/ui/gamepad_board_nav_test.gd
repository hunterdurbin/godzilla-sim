extends Node

## Controller board-navigation regression test — ONE graph, ONE cursor.
## Boots a solo GameBoard, flips to gamepad mode with a synthetic joypad
## press, then drives the GamepadBoardNav cursor with injected pad_* actions:
##   - zones_target prompt leaves the WHOLE board walkable (free roam:
##     invalid zones, the hand, piles and the opponent board are all cursor
##     stops; confirm anywhere off the valid set is a no-op), pad_confirm
##     toggles valid zones through Slot.slot_clicked;
##   - the prompt's "Effect source" preview cards are cursor stops (hint_<i>):
##     landing mirrors the card to the big preview, A and Y open the zoom
##     (never a selection), and prompt teardown re-homes the cursor;
##   - free browse walks the map (board rows, hand, action-panel buttons,
##     log panel, tracker labels) with NO control ever holding real focus;
##   - bumpers: LB focuses the log (dpad steps its rows), RB the tracker (A toggles
##     a setting), same bumper / B returns the cursor — including during
##     prompts, where movement stays inside the bumper region until return;
##   - sorted hand keeps the same card under the cursor; post-play return
##     lands left neighbor -> right neighbor -> Sort button (as a cursor
##     stop, not focus);
##   - the opponent fan (opp_hand_<i>) is reachable off the top row in every
##     mode and behaves like the local hand (no auto-expand, hover raise);
##     A/Y are read-only zoom, plays stay gated to hand_<i>; the rows are
##     placed GEOMETRICALLY — in a hotseat P2 turn the acting hand (top fan)
##     wires to the top board and the opponent row to the bottom board;
##   - registered modal dialogs suspend the module; text fields release on
##     any dpad press;
##   - effects area: pending-stack rows are cursor stops, the choice jail
##     spans choice+stack, Select cycles effects <-> board (read-only roam
##     during a mandatory choice: A opens the pile/stack viewers, plays and
##     End Main stay dead, B returns), the ring sits on the choice button's
##     REAL rect from the first settled frame, and the Select hint rows
##     name their destination;
##   - All Together (a second, four-seat board): the choose-opponent prompt
##     lands on the first lit card, dpad walks across the row's boards, A on
##     an unlit zone answers the board alone, the next pick stays on that
##     board, A on a lit card answers the board and remembers the card;
##   - developer tools: F3 (nav overlay) and F4 (board editor) open in a run
##     from the editor and do nothing in an exported build.
##
## Set VERIFY_SHOT_DIR to capture screenshots at the effects-area steps
## (headful runs only).
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> GamepadBoardNavTest

const BuildKind := preload("res://tests/fixtures/build_kind.gd")


func _inject_action(action: StringName, pressed: bool = true) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _tap(action: StringName) -> void:
	_inject_action(action, true)
	await _tick(2)
	_inject_action(action, false)
	await _tick(1)


## One physical keyboard press and release.
func _tap_key(keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)
		await _tick(2)


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


## Optional visual evidence for headful verification runs (no-op headless
## or without VERIFY_SHOT_DIR).
func _shot(shot_name: String) -> void:
	var dir := OS.get_environment("VERIFY_SHOT_DIR")
	if dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(dir.path_join(shot_name + ".png"))


## The single Label inside an OverlayHintRow (its glyph+label pairs).
func _hint_text(row: Control) -> String:
	for child in row.get_children():
		if child is Label:
			return (child as Label).text
	return ""


## Physical button press — unlike an injected pad_* action, this runs the
## full GamepadInput chain (logical action + any mirrored ui_* twins).
func _press_physical(button_index: JoyButton) -> void:
	var down := InputEventJoypadButton.new()
	down.button_index = button_index
	down.pressed = true
	Input.parse_input_event(down)
	await _tick(3)
	var release := InputEventJoypadButton.new()
	release.button_index = button_index
	release.pressed = false
	Input.parse_input_event(release)
	await _tick(2)


func _press_b() -> void:
	await _press_physical(JOY_BUTTON_B)


## THE FOCUS INVARIANT: while the board owns input, nothing holds real focus.
func _assert_no_focus(board: Node, context: String) -> void:
	assert(board.get_viewport().gui_get_focus_owner() == null,
		"real focus held on the board (%s): %s" % [context,
			str(board.get_viewport().gui_get_focus_owner())])


func _ready() -> void:
	# Card flights Off (hunterdurbin/godzilla-sim-issue-tracker#300): the test
	# ignores settings.cfg (no flights play).
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	# Hermetic bindings: a connected controller loads the USER'S persisted
	# rebinds (user://settings.cfg) — the walk assumes the default map.
	# In-memory only; never touches the saved config.
	GamepadInput._map = GlyphDB.default_map()
	await get_tree().process_frame
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(board)
	await _tick(30) # solo game boot + layout settle

	# Flip to gamepad mode with a synthetic physical A tap.
	# Release matters: GamepadInput edge-filters rebindable actions (#224), so an
	# unreleased A would swallow every later A.
	await _press_physical(JOY_BUTTON_A)
	assert(GamepadHelper.is_using_gamepad(), "joypad press did not enter gamepad mode")

	var offers: Node = board.get_node("ActionOffers")
	var nav: Node = board.get_node("GamepadBoardNav")
	assert(nav != null, "GamepadBoardNav module missing from GameBoard")
	assert(nav.snapshot().active, "module inactive with no overlay open")
	assert(nav._cursor != null and nav._cursor.visible, "gamepad mode did not place the cursor")
	_assert_no_focus(board, "gamepad takeover")

	# --- zones_target prompt: the whole board stays walkable (free roam),
	# only valid zones act on confirm ---
	# Valid zones Z2/Z4/Z6 on player 0's (bottom) board.
	var valid: Array[int] = [1, 3, 5]
	board.effect_router.open_board_ask("zones_target", 0, [0, valid, 3, false, "pick zones", "ESD01-016", {}])
	await _tick(2)
	assert(nav.snapshot().mode == "zones_target", "module missed selection context: %s" % nav.snapshot().mode)
	assert(nav._zone_jail_side() == "", "zone prompt sealed the graph")
	assert(nav.snapshot().element == "bot_z2", "cursor not on first valid zone: %s" % nav.snapshot().element)
	assert(nav._cursor != null and nav._cursor.visible, "no visible cursor")
	var hint_cluster: Control = board.get_node("HandHintCluster")
	assert(not hint_cluster.visible, "hand-hint cluster visible during a prompt")
	# A is consumed by the zone toggle here — the Confirm button's glyph must
	# advertise the button that actually presses it (pad_end_main / X).
	assert(board.confirm_glyph.action == &"pad_end_main",
		"Confirm glyph not context-flipped to pad_end_main: %s" % board.confirm_glyph.action)

	# --- The prompt's "Effect source" preview card is a cursor stop
	# (hint_0): landing mirrors it to the big preview; A and Y open the
	# read-only zoom and never touch the selection ---
	await _tick(3) # the deferred positioner pins the row one frame late
	assert(board.card_previews.stop_count() == 1,
		"prompt did not build the source preview: %d" % board.card_previews.stop_count())
	await _tap(&"pad_nav_left") # bot_z1
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element == "bot_monster_deck", "walk did not reach bot_monster_deck: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element == "hint_0", "left off the board did not land on the hint card: %s" % nav.snapshot().element)
	assert(nav._cursor.visible, "no cursor ring on the hint card")
	_assert_no_focus(board, "cursor on hint card")
	assert(board.look.preview_card.card_data.get("id", "") == "ESD01-016",
		"hint hover did not mirror the source card to the big preview")
	await _shot("hint_card_stop")
	await _tap(&"pad_confirm")
	assert(board.card_zoom_overlay.visible, "A on the hint card did not open the zoom")
	assert(board.asks.is_open(&"zones_target"), "A on the hint card ended the prompt")
	assert(board.asks.view.picked == [], "A on the hint card touched the selection: %s" % str(board.asks.view.picked))
	board.card_zoom_overlay.hide_zoom()
	await _tick(3)
	assert(nav.snapshot().element == "hint_0", "zoom close did not restore the cursor to the hint card: %s" % nav.snapshot().element)
	await _tap(&"pad_inspect")
	assert(board.card_zoom_overlay.visible, "Y on the hint card did not open the zoom")
	board.card_zoom_overlay.hide_zoom()
	await _tick(3)
	# Climb back out (right walks onto the board's left edge).
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "bot_monster_deck", "right off the hint card did not return: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_right") # bot_z1
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "bot_z2", "walk did not return to bot_z2: %s" % nav.snapshot().element)

	await _tap(&"pad_confirm")
	assert(board.asks.view.picked == [1], "confirm did not select zone 2: %s" % str(board.asks.view.picked))

	# Invalid Z3 is a cursor stop now, and confirm on it is a silent no-op.
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "bot_z3", "right did not stop on invalid bot_z3: %s" % nav.snapshot().element)
	await _tap(&"pad_confirm")
	assert(board.asks.view.picked == [1], "confirm on an invalid zone selected something: %s" % str(board.asks.view.picked))

	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "bot_z4", "right did not reach bot_z4: %s" % nav.snapshot().element)
	await _tap(&"pad_confirm")
	assert(board.asks.view.picked == [1, 3], "second confirm failed: %s" % str(board.asks.view.picked))

	# Free roam: the cursor leaves the zone grid mid-prompt to inspect any
	# board state — the discard, the hand, even the opponent's playmat.
	# Confirm off the valid set stays dead everywhere.
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "bot_z5", "right did not reach bot_z5: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "bot_discard", "cursor could not leave the zone grid: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element.begins_with("hand_"), "down from the discard did not reach the hand: %s" % nav.snapshot().element)
	# A on a hand card mid-prompt is dead — plays are gated while a prompt is up.
	await _tap(&"pad_confirm")
	assert(board.asks.is_open(&"zones_target"), "confirm on a hand card ended the prompt")
	assert(board.asks.view.picked == [1, 3], "confirm on a hand card changed the selection: %s" % str(board.asks.view.picked))
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "bot_discard", "history did not return the cursor to the discard: %s" % nav.snapshot().element)
	# Cross the divider onto the opponent board; A on their zone is a silent
	# no-op (the slot is not in selection mode).
	await _tap(&"pad_nav_left") # bot_z5
	await _tap(&"pad_nav_up") # bot_z6
	await _tap(&"pad_nav_left") # bot_z7
	await _tap(&"pad_nav_left") # bot_z8
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "top_z8", "up from bot_z8 did not cross to the opponent board: %s" % nav.snapshot().element)
	await _tap(&"pad_confirm")
	assert(board.asks.is_open(&"zones_target"), "confirm on an opponent zone ended the prompt")
	assert(board.asks.view.picked == [1, 3], "confirm on an opponent zone selected something: %s" % str(board.asks.view.picked))
	# Walk back to Z2 for the bumper leg below.
	await _tap(&"pad_nav_down") # bot_z8
	await _tap(&"pad_nav_down") # bot_z3
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element == "bot_z2", "walk did not return to bot_z2: %s" % nav.snapshot().element)

	# --- Bumpers work DURING the prompt: LB jumps to the log, movement is
	# restricted to the bumper region, B returns to the prompt element ---
	await _tap(&"pad_focus_log")
	assert(nav.snapshot().element == "log_panel", "LB did not focus the log panel: %s" % nav.snapshot().element)
	var log_view: GameLogView = board.log_view
	assert(log_view.has_pad_focus(), "LB did not focus the newest log row")
	var focused_before: Control = log_view.pad_focus_control()
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "log_panel", "dpad left the log during a prompt")
	assert(log_view.focus_stop_count() < 2 or log_view.pad_focus_control() != focused_before,
		"dpad up did not move the log row focus")
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "log_panel", "bumper focus let the cursor onto the board")
	await _press_b()
	assert(nav.snapshot().element == "bot_z2", "B did not return the cursor from the log: %s" % nav.snapshot().element)
	assert(nav.snapshot().mode == "zones_target", "bumper return broke the prompt context")
	assert(board.asks.is_open(&"zones_target"), "B during bumper focus leaked into the prompt-skip ladder")

	# Same bumper toggles back out too.
	await _tap(&"pad_focus_log")
	assert(nav.snapshot().element == "log_panel", "second LB did not re-focus the log")
	await _tap(&"pad_focus_log")
	assert(nav.snapshot().element == "bot_z2", "same-bumper press did not return the cursor")

	# --- X (pad_end_main) finalizes the selection from anywhere ---
	# Exact-N prompt: Confirm stays disabled at 2/3, and X falls through to
	# nothing (End Main is disabled during prompts) — the selection survives.
	assert(board.btn_confirm.disabled, "Confirm enabled below the exact count")
	await _press_physical(JOY_BUTTON_X)
	assert(board.asks.is_open(&"zones_target"), "X below the exact count ended the prompt")
	assert(board.asks.view.picked == [1, 3], "X below the exact count changed the selection")
	# Third pick: free-browse route z2 -> z3 -> z8 -> z7 -> z6 (valid).
	await _tap(&"pad_nav_right")
	await _tap(&"pad_nav_up")
	await _tap(&"pad_nav_right")
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "bot_z6", "walk did not reach bot_z6: %s" % nav.snapshot().element)
	await _tap(&"pad_confirm")
	assert(board.asks.view.picked == [1, 3, 5], "third confirm failed: %s" % str(board.asks.view.picked))
	assert(not board.btn_confirm.disabled, "Confirm still disabled at 3/3")
	await _press_physical(JOY_BUTTON_X)
	assert(not board.asks.is_open(&"zones_target"), "X at full count did not finalize the prompt")
	assert(nav.snapshot().mode == "none", "context did not clear after prompt")

	# --- Prompt teardown never strands the cursor on a freed hint card ---
	var valid_one: Array[int] = [1]
	board.effect_router.open_board_ask("zones_target", 0, [0, valid_one, 1, true, "pick", "ESD01-016", {}])
	await _tick(3)
	nav.place_cursor("bot_monster_deck")
	await _tick(1)
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element == "hint_0", "second prompt's hint card unreachable: %s" % nav.snapshot().element)
	await _press_physical(JOY_BUTTON_X) # up_to prompt: X finalizes with zero picks
	assert(not board.asks.is_open(&"zones_target"), "X did not finalize the up_to prompt")
	assert(nav.snapshot().mode == "none", "context did not clear after the up_to prompt")
	assert(not nav.snapshot().element.begins_with("hint_"),
		"cursor stranded on a freed hint card: %s" % nav.snapshot().element)
	assert(nav._cursor != null and nav._cursor.visible, "cursor hidden after hint-row teardown")

	# --- The End Main confirmation is the one jail whose cursor sits ON the
	# Confirm button — there the glyph advertises A (pad_confirm) again ---
	var turn_seat: int = board.session.match.current_seat()
	board.asks.open(EndMainConfirmStage.new(turn_seat))
	await _tick(2)
	assert(board.confirm_glyph.action == &"pad_confirm",
		"Confirm glyph not restored to pad_confirm in confirm mode: %s" % board.confirm_glyph.action)
	board.asks.stage(BoardIntent.cancel(turn_seat, &"test"))
	await _tick(2)
	assert(board.confirm_glyph.action == &"pad_end_main",
		"Confirm glyph did not flip back after leaving confirm mode: %s" % board.confirm_glyph.action)

	# --- Mixed input leaves no stray focus: a mouse click on a board button
	# grabs REAL focus (the pointer flip releases before the click lands);
	# the next pad press must clear it, or the mirrored ui_* events walk a
	# second focus ring around the panel next to the cursor ---
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(400.0, 400.0)
	motion.velocity = Vector2(60.0, 0.0)
	motion.relative = Vector2(6.0, 0.0)
	Input.parse_input_event(motion)
	await _tick(2)
	assert(not GamepadHelper.is_using_gamepad(), "mouse motion did not flip to pointer mode")
	board.btn_end_main.grab_focus() # what a real click leaves behind
	await _tick(1)
	assert(board.get_viewport().gui_get_focus_owner() == board.btn_end_main,
		"test setup: button did not take focus")
	var retake := InputEventJoypadButton.new()
	retake.button_index = JOY_BUTTON_DPAD_RIGHT
	retake.pressed = true
	Input.parse_input_event(retake)
	await _tick(3)
	var retake_up := InputEventJoypadButton.new()
	retake_up.button_index = JOY_BUTTON_DPAD_RIGHT
	retake_up.pressed = false
	Input.parse_input_event(retake_up)
	await _tick(2)
	assert(GamepadHelper.is_using_gamepad(), "dpad press did not re-enter gamepad mode")
	_assert_no_focus(board, "pad takeover after mouse click-focus")
	assert(nav._cursor != null and nav._cursor.visible, "cursor missing after retakeover")

	# --- Free browse: map round trip bottom -> top -> bottom (divider seams
	# pair true screen columns: bot_z8 sits under top_z8) ---
	nav.place_cursor("bot_z3")
	await _tick(1)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "bot_z8", "bot_z3 up should be bot_z8: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "top_z8", "bot_z8 up should be top_z8: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "top_z3", "top_z8 up should be top_z3: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element == "top_z8", "top_z3 down should be top_z8: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element == "bot_z8", "top_z8 down should be bot_z8: %s" % nav.snapshot().element)

	# Rage and deck are cursor stops.
	nav.place_cursor("bot_rage")
	await _tick(1)
	assert(nav._cursor.visible, "rage is not a cursor stop")
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "bot_threat_total", "bot_rage up should be bot_threat_total: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "top_cp_total", "bot_threat_total up should be top_cp_total: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "top_z7", "top_cp_total up should be top_z7: %s" % nav.snapshot().element)

	# --- Spatial seams: board -> log panel -> board, board -> tracker ---
	nav.place_cursor("bot_strategy_0")
	await _tick(1)
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element == "log_panel", "left off the strategy column should hit the log: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "bot_strategy_0",
		"right off the log should return (history): %s" % nav.snapshot().element)

	# --- Save button (solo/bot only): a cursor stop in the top-left corner;
	# A presses it through the same pressed path the pointer uses. Entry is
	# up from top_discard — on the log itself the dpad scrolls the text. ---
	var save_btn: Button = board.system_menu.save_game_button
	assert(save_btn != null, "solo board did not create the save button")
	nav.place_cursor("top_discard")
	await _tick(1)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "sys_save", "up off top_discard should reach Save Game: %s" % nav.snapshot().element)
	_assert_no_focus(board, "cursor on save button")
	var save_pressed := [false]
	save_btn.pressed.connect(func() -> void: save_pressed[0] = true)
	await _tap(&"pad_confirm")
	assert(save_pressed[0], "A did not press the save button")
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element == "log_panel", "save button down should reach the log: %s" % nav.snapshot().element)
	# Absent button (multiplayer) is transparent, not a wall: null the ref so
	# _ui_button resolves nothing, then walk the lane it sits on.
	board.system_menu.save_game_button = null
	nav._map.clear_history()
	nav.place_cursor("top_discard")
	await _tick(1)
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element == "log_panel", "missing save button should be skipped: %s" % nav.snapshot().element)
	board.system_menu.save_game_button = save_btn

	nav.place_cursor("bot_deck")
	await _tick(1)
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element.begins_with("trk_"),
		"right off bot_deck should reach the tracker: %s" % nav.snapshot().element)
	_assert_no_focus(board, "tracker stop")
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element == "bot_deck", "left off the tracker should return: %s" % nav.snapshot().element)

	# --- Pile stops synthesize mouse hover: count badges track the cursor ---
	var bot_pb: Control = nav._board_for_side("bot")
	assert(bot_pb._deck_count_badge.visible,
		"deck count badge hidden while the cursor sits on bot_deck")
	nav.place_cursor("bot_discard")
	await _tick(1)
	assert(not bot_pb._deck_count_badge.visible,
		"deck count badge stayed visible after the cursor left the deck")
	assert(bot_pb._discard_count_badge.visible,
		"discard count badge hidden while the cursor sits on bot_discard")
	nav.place_cursor("bot_monster_deck")
	await _tick(1)
	assert(not bot_pb._discard_count_badge.visible,
		"discard count badge stayed visible after the cursor left the discard")
	assert(bot_pb._monster_deck_count_badge.visible,
		"monster deck count badge hidden while the cursor sits on bot_monster_deck")
	nav.place_cursor("bot_z4")
	await _tick(1)
	assert(not bot_pb._monster_deck_count_badge.visible,
		"monster deck count badge stayed visible after the cursor left the pile")

	# --- RB focuses the tracker; A toggles the setting under the cursor ---
	await _tap(&"pad_focus_tracker")
	assert(nav.snapshot().element.begins_with("trk_"), "RB did not focus the tracker: %s" % nav.snapshot().element)
	var tracker: Node = board.get_node("TurnTrackerModule")
	var label: Label = tracker.interactive_labels()[nav._id_index(nav.snapshot().element)]
	var setting: String = label.get_meta("setting")
	var pid: int = label.get_meta("player_id")
	var before: bool = tracker.player_settings[pid][setting]
	await _tap(&"pad_confirm")
	assert(tracker.player_settings[pid][setting] != before, "A did not toggle the tracker setting")
	await _tap(&"pad_confirm")
	assert(tracker.player_settings[pid][setting] == before, "second A did not toggle back")
	# B returns and must NOT open the leave dialog.
	await _press_b()
	assert(not nav.snapshot().element.begins_with("trk_"), "B did not leave the tracker")
	assert(not board._leave_dialog.visible, "bumper B-return leaked into the cancel ladder")

	# --- Opposite bumper switches regions, return point survives ---
	nav.place_cursor("bot_z4")
	await _tick(1)
	await _tap(&"pad_focus_log")
	await _tap(&"pad_focus_tracker")
	assert(nav.snapshot().element.begins_with("trk_"), "RB did not switch bumper focus to the tracker")
	await _tap(&"pad_focus_tracker")
	assert(nav.snapshot().element == "bot_z4", "return point lost across bumper switch: %s" % nav.snapshot().element)

	# --- Action panel buttons are cursor stops (no real focus) ---
	nav.place_cursor("ap_end_main")
	await _tick(1)
	assert(nav._cursor.visible, "action button is not a cursor stop")
	_assert_no_focus(board, "cursor on End Main")
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element.begins_with("hand_"), "End Main down should enter the hand: %s" % nav.snapshot().element)
	# Vertical Sort/Expand stack: toggle sits above sort, left of the panel.
	nav.place_cursor("ap_sort_hand")
	await _tick(1)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "ap_hand_toggle", "Sort up should reach the hand toggle: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element.begins_with("hand_"), "hand toggle left should enter the hand: %s" % nav.snapshot().element)

	# --- Hand memory: down into the hand, up returns where you came from ---
	nav.place_cursor("bot_z4")
	await _tick(1)
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element.begins_with("hand_"), "bot_z4 down should enter the hand")
	var hand_ctl: HandController = board.hand
	assert(not hand_ctl.hand_expanded, "hand browsing must not auto-expand the hand")
	_assert_no_focus(board, "hand browsing")
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "bot_z4", "hand up should return to bot_z4 (history): %s" % nav.snapshot().element)

	# --- Sorted hand keeps the same card under the cursor ---
	var hand: CardManager = board.hand_for(0)
	if hand.managed_cards.size() >= 3:
		hand.enter_selection_mode([0, 2] as Array[int])
		nav.place_cursor("hand_0")
		await _tick(1)
		var card_under_cursor: Control = nav.snapshot().hovered_card
		assert(card_under_cursor == hand.managed_cards[0], "cursor not on first valid card")
		hand.managed_cards.reverse()
		hand.arrange_cards(false)
		await _tick(1)
		assert(nav.snapshot().hovered_card == card_under_cursor, "cursor lost its card across sort")
		assert(nav.snapshot().element == "hand_%d" % hand.managed_cards.find(card_under_cursor),
			"cursor index not rebound after sort: %s" % nav.snapshot().element)
		var last := hand.managed_cards.size() - 1
		var expected_valid: Array[int] = [last - 2, last]
		assert(hand.selectable_indices == expected_valid,
			"selectable_indices not remapped: %s" % str(hand.selectable_indices))
		hand.exit_selection_mode()

	# --- Opponent hand: wired in every mode — up off the top row enters the
	# fan exactly like the local hand (no auto-expand; the hover raise is
	# the indicator); A is a read-only zoom (solo hands are face-up), never
	# a play/selection ---
	assert(not hand_ctl.opponent_hand_expanded, "setup: opponent fan already expanded")
	nav._map.clear_history()
	nav.place_cursor("top_z3")
	await _tick(1)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element.begins_with("opp_hand_"),
		"up off top_z3 should enter the opponent fan: %s" % nav.snapshot().element)
	assert(not hand_ctl.opponent_hand_expanded,
		"fan browsing must not auto-expand the opponent hand")
	assert(nav.snapshot().hovered_card == board.hand_for(1).managed_cards[nav._id_index(nav.snapshot().element)],
		"cursor card is not the opponent card under the cursor")
	_assert_no_focus(board, "opponent hand browsing")
	await _tap(&"pad_confirm")
	await _tick(2)
	assert(board.card_zoom_overlay.visible, "A on an opponent hand card did not open the zoom")
	board.card_zoom_overlay.hide_zoom()
	await _tick(2)
	assert(nav.snapshot().element.begins_with("opp_hand_"),
		"cursor did not return to the fan after the zoom: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element == "top_z3", "fan down should return to top_z3 (history): %s" % nav.snapshot().element)
	assert(not hand_ctl.opponent_hand_expanded,
		"fan round trip must leave the expand state untouched")

	# --- Hotseat P2 turn: the fan rows swap geometric slots — the acting
	# hand (P2, physically the TOP fan) is wired to the top board and the
	# opponent row (P1, bottom fan) to the bottom board. Flip the pid
	# directly: the real End-Main flow is effect/prompt-dependent (flaky in
	# a random solo game) and the nav only reads session.match.current_seat(). Runs
	# BEFORE the post-play legs drain player1's hand. ---
	board.session.turn_manager.game_state.current_player_id = 1
	nav._map.clear_history()
	nav.place_cursor("top_z3")
	await _tick(1)
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element.begins_with("hand_"),
		"P2 turn: up off top_z3 should enter P2's acting hand: %s" % nav.snapshot().element)
	assert(nav._resolve(nav.snapshot().element).get("pid", -1) == 1,
		"P2 turn: the top fan must resolve to pid 1")
	assert(nav.snapshot().hovered_card in board.hand_for(1).managed_cards,
		"P2 turn: cursor card is not one of P2's cards")
	nav.place_cursor("bot_z4")
	await _tick(1)
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element.begins_with("opp_hand_"),
		"P2 turn: down off bot_z4 should enter P1's fan: %s" % nav.snapshot().element)
	assert(nav._resolve(nav.snapshot().element).get("pid", -1) == 0,
		"P2 turn: the bottom fan must resolve to pid 0")
	assert(nav.snapshot().hovered_card in board.hand_for(0).managed_cards,
		"P2 turn: cursor card is not one of P1's cards")
	# The F3 overlay's graph copy must match the live geometry (debug_graph
	# once built its own ctx and drifted — regression guard).
	var dbg: Dictionary = nav.debug_graph()
	assert(dbg.has("opp_hand_0"), "P2 turn: debug graph is missing the opp fan row")
	assert((dbg["hand_0"]["edges"]["up"] as Array).is_empty(),
		"P2 turn: debug graph left the hand row in the bottom slot")
	assert(dbg["hand_0"]["edges"]["down"] == BoardNavGraph.OPP_HAND_EXITS,
		"P2 turn: debug hand row not wired to the top board")
	assert(dbg["opp_hand_0"]["edges"]["up"] == BoardNavGraph.HAND_EXITS,
		"P2 turn: debug opp row not wired to the bottom board")
	board.session.turn_manager.game_state.current_player_id = 0
	nav._map.clear_history()
	nav.place_cursor("bot_z2")
	await _tick(1)

	# --- Overlays and registered modals suspend the module ---
	board.discard_view_overlay.show_cards([], "test")
	await _tick(1)
	assert(not nav.snapshot().active, "module still active with overlay open")
	assert(nav.snapshot().element == "", "cursor not parked while overlay open")
	board.discard_view_overlay.try_close()
	await _tick(1)
	assert(nav.snapshot().active, "module did not resume after overlay closed")
	assert(nav._cursor and nav._cursor.visible, "cursor did not restore after overlay closed")

	board._leave_dialog.popup_centered()
	await _tick(2)
	assert(not nav.snapshot().active, "module still active under Leave dialog")
	assert(not GamepadHelper.is_top_context(board), "board still top context under dialog")
	board._leave_dialog.hide()
	await _tick(2)
	assert(nav.snapshot().active, "module did not resume after Leave dialog closed")

	# --- Chat/LineEdit trap: any dpad press escapes a focused text field ---
	assert(board.chat_input.focus_mode == Control.FOCUS_CLICK,
		"chat must not be dpad-focusable")
	board.chat_input.grab_focus()
	await _tick(1)
	assert(board.chat_input.has_focus(), "chat did not take programmatic focus")
	var dpad := InputEventJoypadButton.new()
	dpad.button_index = JOY_BUTTON_DPAD_LEFT
	dpad.pressed = true
	Input.parse_input_event(dpad)
	await _tick(2)
	assert(not board.chat_input.has_focus(), "dpad press did not escape the chat field")
	assert(not board._leave_dialog.visible, "escaping chat must not open the leave dialog")
	var dpad_up := InputEventJoypadButton.new()
	dpad_up.button_index = JOY_BUTTON_DPAD_LEFT
	dpad_up.pressed = false
	Input.parse_input_event(dpad_up)
	await _tick(1)

	board.chat_input.grab_focus()
	await _tick(1)
	var b_btn := InputEventJoypadButton.new()
	b_btn.button_index = JOY_BUTTON_B
	b_btn.pressed = true
	Input.parse_input_event(b_btn)
	await _tick(2)
	assert(not board.chat_input.has_focus(), "B did not escape the chat field")
	assert(not board._leave_dialog.visible, "chat B-escape leaked into the ui_cancel ladder")
	var b_up := InputEventJoypadButton.new()
	b_up.button_index = JOY_BUTTON_B
	b_up.pressed = false
	Input.parse_input_event(b_up)
	await _tick(1)

	# --- Hover-raise: the cursor drives the mouse hover tween ---
	nav.place_cursor("hand_0")
	await _tick(2)
	var hovered: Control = nav.snapshot().hovered_card
	assert(hovered != null and hovered == nav.cursor_control(), "cursor did not hover its card")
	assert(hovered.z_index == BoardZ.HOVER, "hovered card not raised (z_index %d)" % hovered.z_index)

	# --- Hand-hint cluster mirrors hand_card_hint_actions() while hovering ---
	assert(hovered == nav.browse_hovered_hand_card(),
		"browse_hovered_hand_card disagrees with the hover state")
	var hints: Array[int] = offers.hand_card_hint_actions(hovered)
	assert(hint_cluster.visible == (not hints.is_empty()),
		"hint cluster visibility diverged from hint actions: %s" % str(hints))
	assert(board.get_node("HandHintCluster/VBox/RowPlay").visible == (
			hints.has(CardEnums.ActionType.PLAY_MONSTER)
			or hints.has(CardEnums.ActionType.PLAY_BATTLE)
			or hints.has(CardEnums.ActionType.PLAY_STRATEGY)),
		"Play hint row diverged from hint actions: %s" % str(hints))
	assert(board.get_node("HandHintCluster/VBox/RowRage").visible
			== hints.has(CardEnums.ActionType.GAIN_RAGE),
		"Rage hint row diverged from hint actions: %s" % str(hints))
	assert(board.get_node("HandHintCluster/VBox/RowInvade").visible
			== hints.has(CardEnums.ActionType.INVADE),
		"Invade hint row diverged from hint actions: %s" % str(hints))

	if hand.managed_cards.size() >= 2:
		await _tap(&"pad_nav_right")
		assert(nav.snapshot().hovered_card != hovered, "hover did not move with the cursor")
		assert(hovered.z_index != BoardZ.HOVER or hovered == nav.snapshot().hovered_card,
			"previous card kept its raised z_index")
	nav.place_cursor("ap_end_main")
	await _tick(1)
	assert(nav.snapshot().hovered_card == null, "leaving the hand did not unhover")
	assert(not hint_cluster.visible, "hint cluster stayed visible after leaving the hand")

	# --- Modals park the cursor and restore it to the same hand card ---
	nav.place_cursor("hand_0")
	await _tick(2)
	var parked_card: Control = nav.snapshot().hovered_card
	assert(parked_card != null, "no cursor card before the modal-park test")
	board.zone_stack_view_overlay.show_cards([], "test")
	await _tick(2)
	assert(not nav.snapshot().active, "module still active under zone stack viewer")
	assert(nav.snapshot().element == "", "cursor not parked under zone stack viewer")
	assert(nav.snapshot().hovered_card == null, "hand card stayed hovered under the modal")
	assert(parked_card.z_index != BoardZ.HOVER, "hand card stayed raised under the modal")
	assert(not nav._cursor.visible, "cursor ring stayed visible under the modal")
	assert(not hint_cluster.visible, "hint cluster stayed visible under the modal")
	board.zone_stack_view_overlay.try_close()
	await _tick(2)
	assert(nav.snapshot().active, "module did not resume after zone stack viewer closed")
	assert(nav.snapshot().element == "hand_0", "cursor did not return to hand_0: %s" % nav.snapshot().element)
	assert(nav.cursor_control() == parked_card and nav.snapshot().hovered_card == parked_card,
		"cursor did not restore onto the same hand card")
	assert(nav._cursor.visible, "cursor ring did not restore after modal close")
	_assert_no_focus(board, "after zone stack viewer close")

	# Card zoom is the one suspending overlay WITHOUT register_modal — the
	# direct visibility_changed hook must park/restore the same way.
	await _tap(&"pad_inspect")
	await _tick(2)
	assert(board.card_zoom_overlay.visible, "inspect on a hand card did not open the zoom")
	assert(nav.snapshot().element == "" and nav.snapshot().hovered_card == null,
		"cursor not parked under the card zoom")
	assert(not hint_cluster.visible, "hint cluster stayed visible under the card zoom")
	board.card_zoom_overlay.hide_zoom()
	await _tick(2)
	assert(nav.snapshot().element == "hand_0" and nav.snapshot().hovered_card == parked_card,
		"cursor did not restore after the card zoom closed")

	# Window modal (leave dialog) over a non-hand element: element-string restore.
	nav.place_cursor("bot_z2")
	await _tick(1)
	board._leave_dialog.popup_centered()
	await _tick(2)
	assert(nav.snapshot().element == "", "cursor not parked under the leave dialog")
	assert(not nav._cursor.visible, "cursor ring stayed visible under the leave dialog")
	board._leave_dialog.hide()
	await _tick(2)
	assert(nav.snapshot().element == "bot_z2", "cursor did not return to bot_z2: %s" % nav.snapshot().element)

	# --- Button churn: the element under the cursor disabling relocates the
	# cursor deterministically, with no focus stolen ---
	nav.place_cursor("bot_z2")
	await _tick(1)
	nav.place_cursor("ap_end_main")
	await _tick(1)
	offers.disable_action_buttons()
	await _tick(2)
	assert(nav.snapshot().element != "ap_end_main", "cursor stayed on a disabled button")
	assert(nav.snapshot().element == "bot_z2",
		"churn relocation should pick the history element: %s" % nav.snapshot().element)
	_assert_no_focus(board, "after button churn")
	offers.update_action_buttons(board.session.turn_manager.rules_engine.get_valid_actions(board.session.turn_manager.game_state))
	await _tick(1)

	# --- Direct play from hand browse (A dispatches by card type) ---
	# Deterministic across deck shuffles: drive A on a BATTLE card, which
	# always enters zone selection with the card preselected (never resolves
	# an effect mid-test), then cancel back out. The post-play cursor rules
	# are covered deterministically by cases A/B/C below.
	var battle_idx := -1
	for i in range(hand.managed_cards.size()):
		var candidate: Control = hand.managed_cards[i]
		if "card_data" in candidate \
				and int(candidate.card_data.get("card_type", -1)) == CardEnums.CardType.BATTLE:
			battle_idx = i
			break
	if battle_idx >= 0:
		nav.place_cursor("hand_%d" % battle_idx)
		await _tick(1)
		await _tap(&"pad_confirm")
		await _tick(3)
		assert(not board.asks.is_open(CardPickStage.KIND), "direct play left card selection dangling")
		if board.asks.is_open(ZoneSlotStage.KIND):
			var expected := "bot_z%d" % board.session.turn_manager.game_state.get_current_player().monster_zone
			assert(nav.snapshot().element == expected,
				"battle-card zone selection should park on the monster zone: %s" % nav.snapshot().element)
			await _press_b()
			assert(not board.asks.is_open(ZoneSlotStage.KIND), "cancel did not exit zone selection")
		assert(nav.snapshot().active, "module wedged after direct play")
		await _tick(2)
		if nav.snapshot().element.begins_with("hand_") and not offers.hand_card_hint_actions(
				nav.browse_hovered_hand_card()).is_empty():
			assert(hint_cluster.visible,
				"hint cluster did not re-show after cancel returned the cursor to the hand")

	# --- card_to_zone misplay gate: free roam lets the cursor reach the
	# OPPONENT's zones during zone selection, and the play call takes a
	# pid-blind zone index — A there must not misplay onto the player's own
	# zone. Synthesized prompt (the direct-play leg above skips whenever the
	# random hand has no playable battle card) with the zone index FORCED
	# valid, so a broken gate would act and clear the prompt. ---
	assert(not hand.managed_cards.is_empty(), "hand empty before the misplay-gate leg")
	var gate_card: Control = hand.managed_cards[0]
	# Fixed zone 5, NOT the monster zone: the valid index is forced anyway,
	# and top_z5 sits in no multi-target edge list, so visiting it can't
	# steer a later leg's history tie-break (top_z1 would hijack the
	# stack_0-left walk below).
	var gate_zone := 5
	board.asks.open(ZoneSlotStage.new(board.session.match.current_seat(), gate_card.card_data.get("id", ""),
			[gate_zone - 1]))
	await _tick(2)
	assert(nav.snapshot().mode == "card_to_zone", "synthesized zone select missed the nav module: %s" % nav.snapshot().mode)
	assert(nav.debug_state()["ctx"].has("bot_z%d" % gate_zone),
		"the player's own zone fell out of the prompt set")
	var opp_zone := "top_z%d" % gate_zone
	assert(nav._element_valid(opp_zone), "card_to_zone still jails the cursor off %s" % opp_zone)
	nav.place_cursor(opp_zone)
	await _tick(1)
	await _tap(&"pad_confirm")
	assert(board.asks.is_open(ZoneSlotStage.KIND),
		"A on the opponent's zone during card_to_zone acted (misplay gate broken)")
	await _press_b()
	assert(not board.asks.is_open(ZoneSlotStage.KIND), "cancel did not exit the synthesized zone selection")
	await _tick(2)

	# --- Post-play cursor rule: left neighbor -> right neighbor -> Sort ---
	# Case A: context clears while the card is still in the hand (visual
	# removal lags the submit) — cursor returns onto the origin card, then
	# the reorder rule moves it to the LEFT neighbor when the card leaves.
	if hand.managed_cards.size() >= 3:
		nav.place_cursor("hand_1")
		await _tick(1)
		var played: Control = hand.managed_cards[1]
		nav._pending_hand_return = true
		nav._play_origin_index = 1
		nav._play_origin_card = played
		nav.place_cursor("ap_end_main") # simulate the cursor being pulled away mid-play
		await _tick(1)
		offers._emit_ctx("none")
		await _tick(1)
		assert(nav.snapshot().element == "hand_1", "cursor did not return to the origin card: %s" % nav.snapshot().element)
		# The post-action button refresh must NOT steal focus or move the
		# cursor while it owns the hand.
		GamepadHelper.refocus()
		await _tick(2)
		_assert_no_focus(board, "refocus while cursor in hand")
		assert(nav.snapshot().element == "hand_1", "refocus knocked the cursor out of the hand")
		hand.remove_card(played, false)
		played.queue_free()
		hand.arrange_cards(false)
		await _tick(1)
		assert(nav.snapshot().element == "hand_0",
			"cursor should land on the LEFT neighbor after the card leaves: %s" % nav.snapshot().element)

	# Case B: context clears after the card already left (index 0 played —
	# no left neighbor, the right neighbor slid into slot 0).
	if hand.managed_cards.size() >= 2:
		var played_b: Control = hand.managed_cards[0]
		nav._pending_hand_return = true
		nav._play_origin_index = 0
		nav._play_origin_card = played_b
		nav.place_cursor("ap_end_main")
		await _tick(1)
		hand.remove_card(played_b, false)
		played_b.queue_free()
		hand.arrange_cards(false)
		await _tick(1)
		offers._emit_ctx("none")
		await _tick(1)
		assert(nav.snapshot().element == "hand_0",
			"cursor should land on the right neighbor at slot 0: %s" % nav.snapshot().element)

	# Case C: last card played -> the Sort button becomes the cursor stop
	# (a cursor stop, never real focus).
	while hand.managed_cards.size() > 1:
		var extra: Control = hand.managed_cards.back()
		hand.remove_card(extra, false)
		extra.queue_free()
	hand.arrange_cards(false)
	await _tick(1)
	nav.place_cursor("hand_0")
	await _tick(1)
	var last_card: Control = hand.managed_cards[0]
	nav._pending_hand_return = true
	nav._play_origin_index = 0
	nav._play_origin_card = last_card
	hand.remove_card(last_card, false)
	last_card.queue_free()
	hand.arrange_cards(false)
	await _tick(1)
	offers._emit_ctx("none")
	await _tick(2)
	assert(nav.snapshot().element == "ap_sort_hand",
		"empty hand should park the cursor on the Sort button: %s" % nav.snapshot().element)
	assert(nav._cursor.visible, "Sort button cursor stop not visible")
	_assert_no_focus(board, "empty-hand Sort stop")

	# --- Effects area: stack rows as cursor stops + the Select toggle ---
	var stack: EffectStackPanel = board.effect_stack
	var local_pid: int = board.session.table.viewer()
	stack.show_stack([
		{"base_id": "ESD01-016", "label": "Pending A", "player_id": local_pid, "status": "pending"},
		{"base_id": "ESD01-016", "label": "Pending B", "player_id": local_pid + 1, "status": "pending"},
	])
	await _tick(2)
	assert(stack.nav_row_count() == 2, "stack registry did not pick up the rows")

	# Free browse: Select toggles board -> stack -> board, remembering both
	# sides, and must NOT open chat while the effects area is up.
	nav.place_cursor("bot_z2")
	await _tick(1)
	await _tap(&"pad_chat")
	assert(nav.snapshot().element == "stack_0", "Select did not jump to the stack: %s" % nav.snapshot().element)
	assert(not board.chat_input.has_focus(), "Select opened chat while the effects area is up")
	await _shot("01_stack_focus")
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element == "stack_1", "down did not walk the stack column: %s" % nav.snapshot().element)
	await _tap(&"pad_chat")
	assert(nav.snapshot().element == "bot_z2", "Select did not return to the board origin: %s" % nav.snapshot().element)
	await _tap(&"pad_chat")
	assert(nav.snapshot().element == "stack_1", "Select forgot the effects element: %s" % nav.snapshot().element)

	# Y on a stack row opens the card zoom (same view as the row right-click).
	await _tap(&"pad_inspect")
	await _tick(2)
	assert(board.card_zoom_overlay.visible, "Y on a stack row did not open the card zoom")
	board.card_zoom_overlay.hide_zoom()
	await _tick(2)

	# Free-browse exit: left walks off the stack onto the top board.
	nav.place_cursor("stack_0")
	await _tick(1)
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element == "top_monster_deck",
		"left off the stack should reach the top board: %s" % nav.snapshot().element)

	# Choice prompt: the cursor jails onto choice_0 and the ring must sit on
	# the button's REAL rect once layout settles, without any cursor move —
	# regression: the ring used to keep the pre-fit rect until the first dpad
	# input (ChoicePanel._fit moves the panel a frame after the ask is announced).
	var opts: Array[String] = ["Ability A", "Ability B"]
	board.asks.open(ChoiceAsk.new(0, opts, "Choose which ability to resolve:"))
	await _tick(1)
	assert(nav.snapshot().mode == "choice", "choice ctx did not reach the nav: %s" % nav.snapshot().mode)
	assert(nav.snapshot().element == "choice_0", "cursor not jailed onto choice_0: %s" % nav.snapshot().element)
	await _tick(3) # ChoicePanel._fit repositions the panel; the ring must follow
	var btn0: Button = board.choice_panel.buttons[0]
	var ring := Rect2(nav._cursor.global_position, nav._cursor.size)
	var want: Rect2 = btn0.get_global_rect().grow(nav.CURSOR_PAD)
	assert(ring.position.distance_to(want.position) < 1.0
			and (ring.size - want.size).length() < 1.0,
		"ring not on choice_0's settled rect: ring=%s want=%s" % [ring, want])
	await _shot("02_choice_ring")

	# The jail spans choice <-> stack, and nothing else.
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "stack_1", "up from choice_0 should reach the bottom stack row: %s" % nav.snapshot().element)
	await _tap(&"pad_nav_left")
	assert(nav.snapshot().element == "stack_1", "choice jail let the cursor onto the board")
	await _tap(&"pad_nav_down")
	assert(nav.snapshot().element == "choice_0", "down did not return to the choice: %s" % nav.snapshot().element)
	assert(nav.select_toggle_target() == "board", "hint should name the board from the effects area")
	assert(_hint_text(board.choice_panel.hint_row) == tr("STR_GB_HINT_BOARD"),
		"choice hint row shows '%s'" % _hint_text(board.choice_panel.hint_row))

	# Select from the choice = read-only board roam: dpad + Y live, A opens
	# the pile/stack viewers (mouse parity), plays / X / B-skip dead, and
	# the choice stays pending throughout.
	await _tap(&"pad_chat")
	assert(nav.debug_state()["choice_roaming"], "Select from the choice did not start a roam")
	assert(not nav._in_effects_region(nav.snapshot().element), "roam left the cursor on the effects area")
	assert(board.asks.is_open(ChoiceAsk.KIND) and nav.snapshot().mode == "choice", "roam disturbed the pending choice")
	assert(nav.select_toggle_target() == "effects", "hint should name the effects area while roaming")
	assert(_hint_text(board.choice_panel.hint_row) == tr("STR_GB_HINT_EFFECTS"),
		"choice hint row shows '%s' while roaming" % _hint_text(board.choice_panel.hint_row))
	assert(_hint_text(stack._hint_row) == tr("STR_GB_HINT_EFFECTS"),
		"stack hint row shows '%s' while roaming" % _hint_text(stack._hint_row))
	await _shot("03_roam")
	var roam_origin: String = nav.snapshot().element
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element != roam_origin, "dpad frozen during the roam")

	# A on the discard opens its viewer (mouse parity), the choice stays
	# pending, and the suspend/resume round-trip keeps the roam + cursor.
	nav.place_cursor("bot_discard")
	await _tick(1)
	await _tap(&"pad_confirm")
	await _tick(2)
	assert(board.discard_view_overlay.visible, "A on the discard did not open the viewer during the roam")
	assert(board.asks.is_open(ChoiceAsk.KIND) and nav.snapshot().mode == "choice", "discard viewer disturbed the pending choice")
	await _shot("03b_roam_discard_view")
	board.discard_view_overlay.try_close()
	await _tick(2)
	assert(not board.discard_view_overlay.visible, "discard viewer did not close")
	assert(nav.debug_state()["choice_roaming"], "roam flag lost across the viewer round-trip")
	assert(nav.snapshot().element == "bot_discard",
		"cursor did not restore to the discard after the viewer: %s" % nav.snapshot().element)

	# A on a zone with cards opens the zone stack viewer, same round-trip.
	var roam_player: Variant = board.session.match.player(local_pid)
	if not roam_player.current_monster.is_empty():
		nav.place_cursor("bot_z%d" % roam_player.monster_zone)
		await _tick(1)
		await _tap(&"pad_confirm")
		await _tick(2)
		assert(board.zone_stack_view_overlay.visible, "A on the monster zone did not open the stack viewer")
		assert(board.asks.is_open(ChoiceAsk.KIND) and nav.snapshot().mode == "choice", "zone viewer disturbed the pending choice")
		board.zone_stack_view_overlay.try_close()
		await _tick(2)
		assert(nav.debug_state()["choice_roaming"], "roam flag lost across the zone-viewer round-trip")

	# Hand cards and End Main stay dead during the roam.
	nav.place_cursor("hand_0")
	await _tick(1)
	await _tap(&"pad_confirm")
	assert(board.asks.is_open(ChoiceAsk.KIND) and nav.snapshot().mode == "choice", "A on a hand card during the roam activated something")
	await _tap(&"pad_end_main")
	assert(board.asks.is_open(ChoiceAsk.KIND) and nav.snapshot().mode == "choice", "X during the roam pressed End Main")
	nav.place_cursor("bot_discard")
	await _tick(1)

	# B while roaming returns to the choice element left behind...
	await _press_b()
	assert(nav.snapshot().element == "choice_0", "B did not return the roam to the choice: %s" % nav.snapshot().element)
	assert(not nav.debug_state()["choice_roaming"], "roam flag survived the return")
	assert(board.asks.is_open(ChoiceAsk.KIND), "roam B-return leaked into the prompt ladder")
	# ...while B ON the choice stays refused (mandatory prompt).
	await _press_b()
	assert(board.asks.is_open(ChoiceAsk.KIND) and nav.snapshot().element == "choice_0",
		"B on the choice was not refused")
	await _shot("04_back_on_choice")

	# Stack rebuild under the cursor clamps to the surviving row.
	await _tap(&"pad_nav_up")
	assert(nav.snapshot().element == "stack_1", "setup: cursor not on the last stack row")
	stack.show_stack([
		{"base_id": "ESD01-016", "label": "Pending A", "player_id": local_pid, "status": "resolving"},
	])
	await _tick(2)
	assert(nav.snapshot().element == "stack_0", "cursor did not clamp after the rebuild: %s" % nav.snapshot().element)

	# Cleanup restores free browse; an empty stack relocates the cursor.
	board.asks.close()
	await _tick(2)
	assert(nav.snapshot().mode == "none", "choice close did not clear the ctx")
	stack.show_stack([])
	await _tick(2)
	assert(not nav.snapshot().element.begins_with("stack_"), "cursor stranded on an empty stack")
	assert(nav._cursor.visible, "cursor lost after the stack emptied")

	# With no effects area, Select opens chat again.
	await _tap(&"pad_chat")
	assert(board.chat_input.has_focus(), "Select should open chat with no effects area up")
	var chat_escape := InputEventJoypadButton.new()
	chat_escape.button_index = JOY_BUTTON_DPAD_LEFT
	chat_escape.pressed = true
	Input.parse_input_event(chat_escape)
	await _tick(2)
	chat_escape = InputEventJoypadButton.new()
	chat_escape.button_index = JOY_BUTTON_DPAD_LEFT
	chat_escape.pressed = false
	Input.parse_input_event(chat_escape)
	await _tick(1)
	assert(not board.chat_input.has_focus(), "could not escape chat after the Select regression check")

	# --- F3 debug overlay: paints without stealing input or focus ---
	var debug_overlay: Control = board.get_node("NavDebugOverlay")
	await _tap_key(KEY_F3)
	assert(debug_overlay.visible, "F3 did not show the nav debug overlay")
	assert(nav.snapshot().active, "debug overlay suspended the nav module")
	await _tap_key(KEY_F3)
	assert(not debug_overlay.visible, "second F3 did not hide the overlay")

	# --- F4 board editor: a run from the editor opens it ---
	var board_editor: BoardEditorOverlayUI = board.board_editor_overlay
	await _tap_key(KEY_F4)
	assert(board_editor.visible, "F4 did not open the board editor")
	await _tap_key(KEY_F4)
	assert(not board_editor.visible, "second F4 did not close the board editor")
	assert(nav.snapshot().active, "the closed board editor left the nav module suspended")

	# --- An exported build offers neither, stable or unstable
	# (hunterdurbin/godzilla-sim-issue-tracker#416) ---
	for version: String in [BuildKind.STABLE, BuildKind.UNSTABLE]:
		var build := BuildKind.enter(version)
		await _tap_key(KEY_F3)
		await _tap_key(KEY_F4)
		assert(not debug_overlay.visible, "F3 showed the nav debug overlay in an exported %s" % version)
		assert(not board_editor.visible, "F4 opened the board editor in an exported %s" % version)
		board_editor.toggle()
		assert(not board_editor.visible, "toggle() opened the board editor in an exported %s" % version)
		BuildKind.restore(build)

	# --- Rematch: every module resets itself on the session's match_reset
	# (hunterdurbin/godzilla-sim-issue-tracker#276). A match can end mid play
	# stage (card_to_zone here): the reset closes it and clears the cursor's
	# mode ---
	var stage_seat: int = board.session.match.current_seat()
	# No card needed: the battle-card zones (the hand may be empty by now).
	board.asks.open(ZoneSlotStage.new(stage_seat, "", board.action_offers.battle_zones(stage_seat, "")))
	await _tick(2)
	assert(nav.snapshot().mode == "card_to_zone" and board.asks.is_open(ZoneSlotStage.KIND),
		"setup: no card_to_zone stage for the rematch leg: %s" % nav.snapshot().mode)
	var overlays: Array[Control] = [board.deck_search_overlay, board.deck_arrange_overlay,
		board.card_pool_select_overlay, board.discard_view_overlay, board.monster_deck_view_overlay,
		board.zone_stack_view_overlay, board.card_zoom_overlay]
	board.discard_view_overlay.visible = true
	board.card_zoom_overlay.visible = true
	board.end_game_panel.visible = true
	assert(not board.log_chat.log_tokens.is_empty(), "setup: the match logged nothing")
	board.execute_rematch() # the reset runs synchronously up to its first frame wait
	assert(nav.snapshot().mode == "none", "rematch left the cursor in a stale mode: %s" % nav.snapshot().mode)
	assert(not board.asks.is_open(), "rematch left an ask open")
	for overlay in overlays:
		assert(not overlay.visible, "rematch left %s shown" % overlay.name)
	assert(not board.end_game_panel.visible, "rematch left the end panel shown")
	assert(board.log_chat.log_tokens.is_empty(), "rematch kept the finished match's log")
	assert(board.turn_tracker._tracker_queue.is_empty() and board.turn_tracker._tracker_last_phase == -1,
		"rematch kept the turn tracker's queue")
	for seat in range(board.player_boards.size()):
		assert(board.player_boards[seat].monster_card == null and board.player_hands[seat].get_card_count() == 0,
			"rematch kept seat %d's cards" % seat)
	assert(not board.first_player.choosing and not board.action_pending, "rematch kept a pending flow")
	await _tick(10) # the new match starts
	assert(nav.snapshot().active, "module wedged after the rematch")

	# --- Hiding the action rows locks the action buttons; showing them
	# leaves them locked until the next offer
	# (hunterdurbin/godzilla-sim-issue-tracker#280 step 10) ---
	board.action_offers.update_action_buttons([CardEnums.ActionType.GAIN_RAGE])
	assert(not board.btn_gain_rage.disabled, "the offer did not enable Gain Rage")
	board.set_action_buttons_visible(false)
	assert(board.btn_gain_rage.disabled and board.btn_end_main.disabled,
		"hiding the action rows left the action buttons enabled")
	board.set_action_buttons_visible(true)
	assert(board.btn_gain_rage.disabled, "showing the action rows re-offered without an offer")

	# --- All Together: the choose-opponent prompt by pad (#232) ---
	board.queue_free()
	await _tick(3)
	await _test_all_together_choose_opponent()

	print("GAMEPAD_NAV_TEST_PASS")
	get_tree().quit(0)


## hunterdurbin/godzilla-sim-issue-tracker#232: at a four-seat All Together
## table a GvKG-style board pick lands the cursor on the first lit card, dpad
## walks across the row's boards, A on a candidate's unlit zone answers the
## board alone, the next pick keeps the cursor on that board (its first lit
## card), and A on a lit card answers the board and remembers the card.
func _test_all_together_choose_opponent() -> void:
	var cfg := SessionConfig.from_singletons()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 4
	for i in range(cfg.player_names.size(), 4):
		cfg.player_names.append("Player %d" % (i + 1))
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	board.session_config_override = cfg
	get_tree().root.add_child(board)
	await _tick(30)
	var tm: TurnManager = board.session.turn_manager
	for _i in range(400):
		if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			break
		if board.btn_confirm.visible and not board.btn_confirm.disabled:
			board.btn_confirm.pressed.emit()
		await _tick(1)
	assert(tm.flow_state == TurnManager.FlowState.AWAITING_ACTION, "AT board never awaited an action")
	if not GamepadHelper.is_using_gamepad():
		await _press_physical(JOY_BUTTON_A)
	var asks: BoardAsks = board.asks
	var nav: Node = board.get_node("GamepadBoardNav")
	var pick := TargetBoardPick.new()
	pick.zones.assign({1: [1], 2: [2, 4], 3: [0]})
	pick.count = 3
	tm.effect_handler.target_board_pick = pick
	var answers: Array[int] = []
	var ask := func() -> void:
		var choices: Array[int] = [1, 2, 3]
		# Not redundant: SignalPlayerInput's override is a coroutine.
		@warning_ignore("redundant_await")
		var chosen: int = await tm.player_input.choose_opponent(0, choices, "Destroy",
				PlayerInput.OpponentChoice.TARGET_BOARD)
		answers.append(chosen)
	ask.call()
	# The prompt's offers render a few frames on.
	for _i in range(300):
		if not asks.view.offered.is_empty():
			break
		await _tick(1)
	await _tick(2)
	assert(asks.is_open(&"opponent_choice"), "the choose-opponent prompt did not open")
	assert(nav.snapshot().mode == "opponent_choice", "nav missed the prompt: %s" % nav.snapshot().mode)
	# Seat 1 is the row's first board (top0); its lit zone is Zone 2.
	assert(nav.snapshot().element == "top0_z2", "cursor did not land on the first lit card: %s" % nav.snapshot().element)
	_assert_no_focus(board, "choose-opponent landing")
	# Walk right across the row onto seat 2's board, to its unlit Zone 4.
	for _i in range(20):
		if nav.snapshot().element == "top1_z4":
			break
		await _tap(&"pad_nav_right")
	assert(nav.snapshot().element == "top1_z4", "dpad right never reached seat 2's Zone 4: %s" % nav.snapshot().element)
	assert(board.board_for(2)._choice_ring != null and board.board_for(2)._choice_ring.visible,
			"seat 2's board is not ringed under the cursor")
	await _tap(&"pad_confirm")
	assert(answers == [2], "A on an unlit zone did not answer seat 2: %s" % [answers])
	assert(not asks.is_open(), "the prompt stayed open after the answer")
	assert(asks.take_handed() == null, "an unlit zone was handed on as the card")
	# The next pick: the cursor stays on seat 2's board, on its first lit card.
	ask.call()
	await _tick(5)
	assert(nav.snapshot().element == "top1_z3", "next pick left seat 2's board: %s" % nav.snapshot().element)
	await _tap(&"pad_confirm")
	assert(answers == [2, 2], "A on a lit card did not answer seat 2: %s" % [answers])
	assert(OpponentChoiceAsk.pre_pick_zone(asks.take_handed(), 2, [2, 4] as Array[int]) == 2,
			"A on a lit card did not hand it on")
	tm.effect_handler.target_board_pick = null
	board.queue_free()
	await _tick(3)
