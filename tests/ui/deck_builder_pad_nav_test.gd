extends Node

## Controller navigation regression test for the deck builder — drives the
## screen with PHYSICAL joypad events (so the full GamepadInput chain runs:
## logical pad_* plus the mirrored ui_* that Godot's focus traversal uses):
##   - the pointer->gamepad flip wires the mesh and lands on the first pool
##     card without the flipping press activating anything;
##   - the dpad walks the pool grid and exits into the pool header and the
##     filter row; text boxes (search, deck name) are meshed and land idle —
##     A starts editing, the editing escape keeps the cursor on the field;
##   - after the mouse clicked a card or the search box, the first A or dpad
##     press only wakes the cursor (as on every screen), and the next A acts
##     on the focused card, once
##     (hunterdurbin/godzilla-sim-issue-tracker#358);
##   - A adds a pool card (badge-only refresh keeps focus), X removes a copy
##     from the pool side;
##   - LB/RB cycle pool / deck / left panel, remembering the grid spot;
##   - A on the last deck card empties the grid and falls back onto the
##     active tab; X on a stacked deck card removes all copies;
##   - the header band reaches the Max Counter Power button; A opens its
##     dialog as a focus context, the dpad tours the param row and OK, B
##     backs out without leaking into the builder's back handler, and every
##     modal exit (B, dropdown pick, A on OK) restores the cursor to the
##     control that opened it;
##   - B raises the unsaved-changes dialog focused on Cancel, and B again
##     backs out of it.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> DeckBuilderPadNavTest

func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _press_button(button: JoyButton) -> void:
	var down := InputEventJoypadButton.new()
	down.button_index = button
	down.pressed = true
	Input.parse_input_event(down)
	await _tick(3)
	var up := InputEventJoypadButton.new()
	up.button_index = button
	up.pressed = false
	Input.parse_input_event(up)
	await _tick(2)


func _focus_owner() -> Control:
	return get_viewport().gui_get_focus_owner()


func _is_wrapper(node: Control, grid: GridContainer) -> bool:
	return node != null and node.has_meta(OverlayGridUtil.GRID_CARD_META) \
			and node.get_parent() == grid


func _ready() -> void:
	# Hermetic bindings: a connected controller loads the USER'S persisted
	# rebinds (user://settings.cfg) — the walk assumes the default map.
	# In-memory only; never touches the saved config.
	GamepadInput._map = GlyphDB.default_map()
	await get_tree().process_frame
	var builder: Node = load("res://scenes/deck_builder/DeckBuilder.tscn").instantiate()
	get_tree().root.add_child(builder)
	await _tick(5)

	# Wait out the batched pool load.
	var deadline := 600
	while OverlayGridUtil.grid_cards(builder.pool_grid).size() < builder._filtered_pool_cards.size() \
			and deadline > 0:
		await get_tree().process_frame
		deadline -= 1
	assert(deadline > 0, "pool never finished its batched load")
	assert(OverlayGridUtil.grid_cards(builder.pool_grid).size() > 2,
		"filtered pool too small for the walk")

	# Work on the Main tab: adds are type-agnostic there, so the walk is
	# deterministic whatever card sorts first in the pool.
	builder._on_main_tab_pressed()
	await _tick(2)
	assert(builder._get_main_deck_total() == 0, "deck not empty at boot")

	# Flip to gamepad mode with a synthetic physical press. The flipping press
	# must not activate anything (focus is released before the mirrored twin
	# lands), and the flip itself wires the mesh built in pointer mode.
	await _press_button(JOY_BUTTON_A)
	assert(GamepadHelper.is_using_gamepad(), "joypad press did not enter gamepad mode")
	assert(builder._get_main_deck_total() == 0, "the mode-flipping press added a card")
	await _tick(2)

	# Provider lands on the first pool card (deck grid is empty); hints show.
	var w0 := _focus_owner()
	assert(_is_wrapper(w0, builder.pool_grid), "initial focus is not a pool card: %s" % str(w0))
	assert(w0 == OverlayGridUtil.grid_cards(builder.pool_grid)[0], "not the FIRST pool card")
	assert(builder._pad_hint_row.visible, "hint row hidden in gamepad mode")
	assert(builder._pad_hint_row.get_child_count() > 0, "hint row is empty")

	await _check_first_press_after_the_mouse(builder)

	# Grid mesh: right walks the row; up exits into the pool header, then the
	# filter row; two downs re-enter the grid.
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	assert(_focus_owner() == OverlayGridUtil.grid_cards(builder.pool_grid)[1],
		"dpad right did not reach pool card 1: %s" % str(_focus_owner()))
	await _press_button(JOY_BUTTON_DPAD_LEFT)
	await _press_button(JOY_BUTTON_DPAD_UP)
	assert(builder.pool_zoom_out_button.has_focus(),
		"dpad up did not reach the pool header: %s" % str(_focus_owner()))
	await _press_button(JOY_BUTTON_DPAD_UP)
	# The filter row now opens with the search box. Landing must leave it
	# idle (focused, NOT editing) so the dpad keeps navigating.
	assert(builder.search_edit.has_focus(),
		"second dpad up did not reach the search box: %s" % str(_focus_owner()))
	assert(not builder.search_edit.is_editing(),
		"pad focus arrival left the search box editing")
	# A starts editing (where a platform virtual keyboard would pop); the
	# next dpad press escapes IN PLACE — cursor stays on the field — and the
	# one after that moves off it.
	await _press_button(JOY_BUTTON_A)
	assert(builder.search_edit.is_editing(), "A did not start editing the search box")
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	assert(builder.search_edit.has_focus() and not builder.search_edit.is_editing(),
		"editing escape did not keep the cursor on the search box: %s" % str(_focus_owner()))
	# Filter to Battle cards from the pad (right x3, A) — keeps the rest of
	# the walk deterministic: X on a monster-type deck card means "move to
	# monster deck", not "remove all". The refresh rebuilds the pool while
	# chrome holds focus; the toggle must keep it.
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	assert(builder.type_buttons[2].has_focus(),
		"dpad right did not walk the filter row: %s" % str(_focus_owner()))
	await _press_button(JOY_BUTTON_A)
	await _tick(2)
	assert(builder.type_buttons[2].button_pressed, "A did not toggle the Battle filter")
	assert(builder.type_buttons[2].has_focus(), "pool refresh stole focus from the filter toggle")
	deadline = 600
	while OverlayGridUtil.grid_cards(builder.pool_grid).size() < builder._filtered_pool_cards.size() \
			and deadline > 0:
		await get_tree().process_frame
		deadline -= 1
	assert(deadline > 0, "filtered pool never finished reloading")

	await _press_button(JOY_BUTTON_DPAD_DOWN)
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(_is_wrapper(_focus_owner(), builder.pool_grid), "dpad down did not re-enter the pool grid")

	# A adds the focused pool card (badge-only refresh — focus must survive).
	var focused_pool := _focus_owner()
	await _press_button(JOY_BUTTON_A)
	await _tick(2)
	assert(builder._get_main_deck_total() == 1, "A did not add the pool card")
	assert(_focus_owner() == focused_pool, "adding rebuilt the pool under the cursor")
	await _press_button(JOY_BUTTON_A)
	await _tick(2)
	assert(builder._get_main_deck_total() == 2, "second A did not add another copy")

	# X on the pool card removes one copy without leaving the pool.
	await _press_button(JOY_BUTTON_X)
	await _tick(2)
	assert(builder._get_main_deck_total() == 1, "X did not remove a copy from the pool side")
	assert(_focus_owner() == focused_pool, "pool X moved focus")

	# LB jumps pool -> deck; the lone deck card holds focus.
	await _press_button(JOY_BUTTON_LEFT_SHOULDER)
	await _tick(2)
	assert(_is_wrapper(_focus_owner(), builder.deck_grid),
		"LB did not land in the deck grid: %s" % str(_focus_owner()))

	# A removes the last copy; the emptied grid falls back onto the active tab.
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	assert(builder._get_main_deck_total() == 0, "A did not remove the deck card")
	assert(builder.main_tab_button.has_focus(),
		"emptied deck grid did not fall back to the active tab: %s" % str(_focus_owner()))

	# LB again reaches the left panel; dpad-right crosses back into the deck
	# header (row wrap first, then the pinned exit on the row's last control).
	await _press_button(JOY_BUTTON_LEFT_SHOULDER)
	await _tick(2)
	var picker: Control = builder.deck_list_view.pad_focus_targets()[0]
	assert(picker.has_focus(), "LB from the deck did not reach the left panel: %s" % str(_focus_owner()))
	# The deck-name box sits above the picker in the left stack and lands
	# idle like every meshed text field.
	await _press_button(JOY_BUTTON_DPAD_UP)
	assert(builder.deck_name_edit.has_focus(),
		"dpad up did not reach the deck-name box: %s" % str(_focus_owner()))
	assert(not builder.deck_name_edit.is_editing(),
		"pad focus arrival left the deck-name box editing")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(picker.has_focus(),
		"dpad down did not return to the picker: %s" % str(_focus_owner()))
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	assert(builder.monster_tab_button.has_focus(),
		"left panel dpad-right did not cross into the deck header: %s" % str(_focus_owner()))

	# RB from the deck header returns to the pool at the remembered card.
	await _press_button(JOY_BUTTON_RIGHT_SHOULDER)
	await _tick(2)
	assert(_focus_owner() == focused_pool,
		"RB did not restore the remembered pool spot: %s" % str(_focus_owner()))

	# Re-add two copies, jump to the deck, and remove ALL with X.
	await _press_button(JOY_BUTTON_A)
	await _press_button(JOY_BUTTON_A)
	await _tick(2)
	assert(builder._get_main_deck_total() == 2, "re-adds failed")
	await _press_button(JOY_BUTTON_LEFT_SHOULDER)
	await _tick(2)
	assert(_is_wrapper(_focus_owner(), builder.deck_grid), "LB back into the deck failed")
	await _press_button(JOY_BUTTON_X)
	await _tick(3)
	assert(builder._get_main_deck_total() == 0, "deck X did not remove all copies")

	# The emptied grid fell back onto the active tab; dpad-right walks the
	# header band to the Max Counter Power button (zoom -, zoom +, Max CP).
	assert(builder.main_tab_button.has_focus(), "emptied deck did not fall back to the tab")
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	assert(builder.max_cp_button.has_focus(),
		"dpad right did not reach the Max CP button: %s" % str(_focus_owner()))
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	assert(builder.max_counter_dialog.visible, "A did not open the Max CP dialog")
	assert(GamepadHelper.is_top_context(builder.max_counter_dialog),
		"Max CP dialog did not take the focus context")
	assert(builder.max_counter_dialog.borderless,
		"Max CP dialog is not a fixed borderless window")

	# Inside the dialog (its own viewport — root _focus_owner() can't see it):
	# the provider lands on OK; up enters the param row, right walks it, down
	# returns to OK. The card previews are FOCUS_NONE and every wired control
	# pins all four directions, so the walk can never touch them.
	var max_cp_ok: Button = builder.max_counter_dialog.get_ok_button()
	assert(GamepadHelper.gui_focus_owner() == max_cp_ok,
		"Max CP dialog focus not on OK: %s" % str(GamepadHelper.gui_focus_owner()))
	await _press_button(JOY_BUTTON_DPAD_UP)
	assert(GamepadHelper.gui_focus_owner() == builder.max_counter_dialog._zone_option,
		"dpad up did not enter the param row: %s" % str(GamepadHelper.gui_focus_owner()))
	# The row is zone, monster rank, opp zone, opp rank, rage (the strategy
	# count joins it only for a deck that shows it).
	for want: OptionButton in [builder.max_counter_dialog._monster_rank_option,
			builder.max_counter_dialog._opp_zone_option,
			builder.max_counter_dialog._opp_rank_option,
			builder.max_counter_dialog._rage_option]:
		await _press_button(JOY_BUTTON_DPAD_RIGHT)
		assert(GamepadHelper.gui_focus_owner() == want,
			"dpad right did not walk the param row to %s: %s" % [want, str(GamepadHelper.gui_focus_owner())])
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(GamepadHelper.gui_focus_owner() == max_cp_ok,
		"dpad down did not return to OK: %s" % str(GamepadHelper.gui_focus_owner()))

	# B closes the dialog from anywhere inside it (leading pad_cancel); the
	# mirrored twins are swallowed, so the press must not leak into the
	# builder's back handler (which would raise the unsaved gate on top).
	await _press_button(JOY_BUTTON_B)
	await _tick(3)
	assert(not builder.max_counter_dialog.visible, "B did not close the Max CP dialog")
	assert(not builder.unsaved_dialog.visible,
		"the B that closed the Max CP dialog leaked into the back handler")
	assert(GamepadHelper.is_top_context(builder),
		"B close did not return the focus context to the builder")
	# The pop restores the control that opened the modal — the cursor stays
	# where the user left it instead of jumping to the builder's default.
	assert(builder.max_cp_button.has_focus(),
		"B close did not restore the cursor to the Max CP button: %s" % str(_focus_owner()))

	# Reopen to exercise the dropdown and A-on-OK close paths as well.
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	assert(builder.max_counter_dialog.visible, "A did not reopen the Max CP dialog")
	assert(GamepadHelper.gui_focus_owner() == max_cp_ok,
		"reopened dialog focus not on OK: %s" % str(GamepadHelper.gui_focus_owner()))

	# Dropdown popups are focus contexts too: picking an item must return the
	# cursor to the OptionButton, not yank it to the dialog's OK default.
	await _press_button(JOY_BUTTON_DPAD_UP)
	assert(GamepadHelper.gui_focus_owner() == builder.max_counter_dialog._zone_option,
		"dpad up did not re-enter the param row: %s" % str(GamepadHelper.gui_focus_owner()))
	var zone_popup: PopupMenu = builder.max_counter_dialog._zone_option.get_popup()
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	assert(zone_popup.visible, "A did not open the zone dropdown")
	assert(GamepadHelper.is_top_context(zone_popup),
		"the zone dropdown did not take the focus context")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	assert(not zone_popup.visible, "A did not pick a dropdown item")
	assert(GamepadHelper.gui_focus_owner() == builder.max_counter_dialog._zone_option,
		"the dropdown close did not restore the zone OptionButton: %s"
			% str(GamepadHelper.gui_focus_owner()))

	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(GamepadHelper.gui_focus_owner() == max_cp_ok,
		"dpad down from the zone option did not reach OK: %s"
			% str(GamepadHelper.gui_focus_owner()))
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	assert(not builder.max_counter_dialog.visible, "A on OK did not close the Max CP dialog")
	assert(GamepadHelper.is_top_context(builder),
		"closing the Max CP dialog did not return the focus context to the builder")
	assert(builder.max_cp_button.has_focus(),
		"the OK close did not restore the cursor to the Max CP button: %s" % str(_focus_owner()))

	# B raises the unsaved-changes gate; the modal lands on Cancel (never the
	# destructive Discard). A on the focused Cancel closes it — exercising
	# the window_input forwarding: a focused embedded Window swallows joypad
	# input before the root translators run, so without the register_modal
	# forwarding the pad would be dead inside every dialog. (B relies on
	# close_on_escape, which only reacts to real key events — not the
	# mirrored ui_cancel action — so A-on-Cancel is the canonical pad path.)
	await _press_button(JOY_BUTTON_B)
	await _tick(3)
	assert(builder.unsaved_dialog.visible, "B did not raise the unsaved dialog")
	assert(GamepadHelper.is_top_context(builder.unsaved_dialog),
		"dialog did not take the focus context")
	assert(GamepadHelper.gui_focus_owner() == builder.unsaved_dialog.get_cancel_button(),
		"dialog focus not on Cancel: %s" % str(GamepadHelper.gui_focus_owner()))
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	assert(not builder.unsaved_dialog.visible, "A on the focused Cancel did not close the dialog")
	assert(is_instance_valid(builder) and builder.is_inside_tree(),
		"canceling the dialog still left the deck builder")

	# --- Deck-picker expanded gallery: the mesh joins the ✕ close, the
	# search/filter row, and the deck rows; B closes on the leading pad_cancel;
	# the ⋯ menu and the folder picker are focus contexts of their own. ---
	await _press_button(JOY_BUTTON_LEFT_SHOULDER)
	await _tick(2)
	assert(picker.has_focus(), "LB did not return to the deck picker: %s" % str(_focus_owner()))
	await _press_button(JOY_BUTTON_A)
	await _tick(5)
	var overlay: Control = builder.deck_list_view._active_overlay
	assert(overlay != null, "A on the picker did not open the expanded gallery")
	assert(GamepadHelper.is_top_context(overlay), "gallery did not take the focus context")
	var inner := _find_inner_list(overlay)
	assert(inner != null, "gallery has no inner DeckListView")
	var close_btn := inner.extra_top_band[0] as Button
	assert(close_btn != null, "gallery has no ✕ close button")
	assert(_focus_owner() is DeckRow, "gallery focus did not land on a deck row: %s" % str(_focus_owner()))

	# Walk up through the list into the search box (idle, not editing), then
	# the host band with the ✕ — the buttons the geometric guesser used to miss.
	var guard := 30
	while not inner._search_edit.has_focus() and guard > 0:
		await _press_button(JOY_BUTTON_DPAD_UP)
		guard -= 1
	assert(inner._search_edit.has_focus(), "dpad up never reached the gallery search box")
	assert(not inner._search_edit.is_editing(), "pad arrival left the gallery search box editing")

	# A starts editing; B escapes the field IN PLACE instead of closing the
	# gallery (the overlay's cancel handler defers to the text-editing fence).
	await _press_button(JOY_BUTTON_A)
	assert(inner._search_edit.is_editing(), "A did not start editing the gallery search box")
	await _press_button(JOY_BUTTON_B)
	await _tick(2)
	assert(is_instance_valid(overlay) and builder.deck_list_view._active_overlay == overlay,
		"the B that escaped the search box closed the gallery")
	assert(inner._search_edit.has_focus() and not inner._search_edit.is_editing(),
		"B did not escape the search box in place: %s" % str(_focus_owner()))

	await _press_button(JOY_BUTTON_DPAD_UP)
	assert(close_btn.has_focus(), "dpad up from the search row did not reach ✕: %s" % str(_focus_owner()))
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	assert(builder.deck_list_view._active_overlay == null, "A on ✕ did not close the gallery")
	assert(GamepadHelper.is_top_context(builder), "✕ close did not return the context to the builder")
	assert(picker.has_focus(), "✕ close did not restore the cursor to the picker: %s" % str(_focus_owner()))

	# Reopen: a row's ⋯ opens the actions menu, Move to folder… opens the
	# folder picker; its checkboxes and OK/Cancel are meshed; B backs out of
	# the dialog, and one more B closes the gallery without leaking into the
	# builder's back handler.
	await _press_button(JOY_BUTTON_A)
	await _tick(5)
	overlay = builder.deck_list_view._active_overlay
	assert(overlay != null, "A on the picker did not reopen the gallery")
	inner = _find_inner_list(overlay)
	var row := _focus_owner() as DeckRow
	assert(row != null, "reopened gallery focus is not a deck row: %s" % str(_focus_owner()))
	var row_targets := row.pad_focus_targets()
	assert(row_targets.size() == 2, "gallery row does not expose its ⋯ button")
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	assert(row_targets[1].has_focus(), "dpad right did not reach the row ⋯: %s" % str(_focus_owner()))
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	var menu := _find_direct_child_popup_menu(inner)
	assert(menu != null and menu.visible, "A on ⋯ did not open the actions menu")
	assert(GamepadHelper.is_top_context(menu), "the actions menu did not take the focus context")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	var folder_dialog := _find_folder_dialog(inner)
	assert(folder_dialog != null and folder_dialog.visible,
		"Move to folder… did not open the folder picker")
	assert(GamepadHelper.is_top_context(folder_dialog),
		"the folder picker did not take the focus context")
	assert(GamepadHelper.gui_focus_owner() == folder_dialog.get_cancel_button(),
		"folder picker focus not on Cancel: %s" % str(GamepadHelper.gui_focus_owner()))
	await _press_button(JOY_BUTTON_DPAD_UP)
	assert(GamepadHelper.gui_focus_owner() is CheckBox,
		"dpad up did not enter the folder choices: %s" % str(GamepadHelper.gui_focus_owner()))
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(GamepadHelper.gui_focus_owner() == folder_dialog.get_ok_button(),
		"dpad down did not return to OK: %s" % str(GamepadHelper.gui_focus_owner()))
	await _press_button(JOY_BUTTON_B)
	await _tick(3)
	assert(not is_instance_valid(folder_dialog) or not folder_dialog.visible,
		"B did not close the folder picker")
	assert(builder.deck_list_view._active_overlay == overlay,
		"the B that closed the folder picker also closed the gallery")
	assert(GamepadHelper.is_top_context(overlay),
		"closing the folder picker did not return the context to the gallery")

	await _press_button(JOY_BUTTON_B)
	await _tick(3)
	assert(builder.deck_list_view._active_overlay == null, "B did not close the gallery")
	assert(not builder.unsaved_dialog.visible,
		"the B that closed the gallery leaked into the builder's back handler")
	assert(GamepadHelper.is_top_context(builder),
		"B close did not return the focus context to the builder")
	assert(picker.has_focus(), "B close did not restore the cursor to the picker: %s" % str(_focus_owner()))

	print("DECK_BUILDER_PAD_NAV_TEST_PASS")
	get_tree().quit(0)


## Leaves the deck empty and the cursor on the first pool card.
func _check_first_press_after_the_mouse(builder: Node) -> void:
	for wake: JoyButton in [JOY_BUTTON_A, JOY_BUTTON_DPAD_RIGHT]:
		# The search box is left focused and editing: the press is not typing.
		await _click(builder.search_edit)
		assert(not GamepadHelper.is_using_gamepad(), "a click did not leave gamepad mode")
		await _press_button(wake)
		assert(_focus_owner() == OverlayGridUtil.grid_cards(builder.pool_grid)[0],
			"waking after the search box did not land on the first pool card: %s" % str(_focus_owner()))
		assert(builder._get_main_deck_total() == 0, "the waking press added a card")
		await _press_button(JOY_BUTTON_A)
		assert(builder._get_main_deck_total() == 1, "the first A on the focused pool card did not add one copy")

		# Clicks add a second copy; the cursor then wakes on the deck's card.
		await _click(OverlayGridUtil.grid_cards(builder.pool_grid)[0])
		assert(builder._get_main_deck_total() == 2, "the click did not add one copy")
		await _press_button(wake)
		assert(_focus_owner() == OverlayGridUtil.grid_cards(builder.deck_grid)[0],
			"waking with cards in the deck did not land on the first: %s" % str(_focus_owner()))
		assert(builder._get_main_deck_total() == 2, "the waking press changed the deck")
		await _press_button(JOY_BUTTON_A)
		assert(builder._get_main_deck_total() == 1, "the first A on the focused deck card did not remove one copy")
		await _press_button(JOY_BUTTON_A)
		assert(builder._get_main_deck_total() == 0, "A did not remove the last copy")
	await _press_button(JOY_BUTTON_RIGHT_SHOULDER)
	assert(_focus_owner() == OverlayGridUtil.grid_cards(builder.pool_grid)[0],
		"RB did not return to the first pool card: %s" % str(_focus_owner()))


func _click(on: Control) -> void:
	# Window pixels, as the OS sends them (headless opens a tiny window).
	var at := get_viewport().get_final_transform() * on.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	Input.parse_input_event(motion)
	await _tick(1)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		event.global_position = at
		Input.parse_input_event(event)
		await _tick(2)


func _find_inner_list(root: Node) -> DeckListView:
	if root is DeckListView:
		return root
	for child in root.get_children():
		var found := _find_inner_list(child)
		if found != null:
			return found
	return null


func _find_direct_child_popup_menu(parent: Node) -> PopupMenu:
	for child in parent.get_children():
		if child is PopupMenu and not child.is_queued_for_deletion():
			return child
	return null


func _find_folder_dialog(parent: Node) -> FolderPickerDialog:
	for child in parent.get_children():
		if child is FolderPickerDialog and not child.is_queued_for_deletion():
			return child
	return null
