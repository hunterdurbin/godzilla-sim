extends RefCounted
## Total breakdown chips (hunterdurbin/godzilla-sim-issue-tracker#238): hovers
## each seat's CP and threat labels with the mouse, then walks the pad cursor
## onto them, and checks that
##   - the chips follow the snake and the last running total equals the label;
##   - a card that does not engage (5.16.1, EBP01-014 on seat 1) gets a struck
##     0 chip with the reason as its tooltip, and EBP05-022's "+N to your
##     total" its own second chip;
##   - the chip-bearing cards' badges hide while open and come back after;
##   - a card played while open updates the chips in place (no replay);
##   - seat 1's mirrored board puts its chips at the cards' on-screen top.
## Prints `RESULT ok` or `RESULT FAIL <why>`; shots per step.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/total_breakdown_chips.gd

var _fails: Array[String] = []


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	var chips: TotalBreakdownChips = v.board.total_breakdown_chips
	var p0: Control = v.board.player_boards[0]
	var p1: Control = v.board.player_boards[1]

	# Seat 0: two battle cards, EBP05-022 (+N to the total), a strategy.
	v.ed.set_monster_zone(0, 4)
	v.ed.add_to_zone(0, 0, v.ed.mint_card("EBP02-033"), true)
	v.ed.add_to_zone(0, 1, v.ed.mint_card("EBP01-017"), true)
	v.ed.add_to_zone(0, 6, v.ed.mint_card("EBP05-022"), true)
	v.ed.set_strategy(0, 0, v.ed.mint_card("EBP05-066"))
	# Seat 1: EBP01-014 awakened with two battle cards keeps seat 0's rank
	# <=5 cards from engaging; rage 2 for the threat chips.
	v.ed.set_current_monster(1, v.ed.mint_card("EBP01-014"), "discard")
	v.ed.set_monster_zone(1, 4)
	v.ed.add_to_zone(1, 0, v.ed.mint_card("EBP01-017"), true)
	v.ed.add_to_zone(1, 1, v.ed.mint_card("EBP02-033"), true)
	v.ed.set_rage(1, 2)
	await v.wait(1.0)
	v.board._sync_boards()
	await v.wait(0.5)
	v.shot("00_board")

	await _check_hover(v, chips, p0, false, "01_p0_cp")
	_check_badges(v, p0, true, "p0 cp open")
	await _check_hover(v, chips, p0, true, "02_p0_threat")
	await _check_hover(v, chips, p1, false, "03_p1_cp")
	await _check_hover(v, chips, p1, true, "04_p1_threat")
	_check_top_edges(v, chips, p1, "p1 threat")

	# Live update: a card lands while the CP breakdown is open.
	await _check_hover(v, chips, p0, false, "05_p0_cp_again")
	var before := chips.chip_specs().size()
	v.ed.add_to_zone(0, 4, v.ed.mint_card("EBP01-017"), true)
	v.board._sync_boards()
	await v.wait(0.3)
	var after := chips.chip_specs().size()
	var all_shown := true
	for chip in chips.chip_controls():
		all_shown = all_shown and chip.visible
	v.note("live update chips %d -> %d all_shown=%s" % [before, after, all_shown])
	if after != before + 1 or not all_shown:
		_fails.append("live update %d -> %d shown=%s" % [before, after, all_shown])
	_check_total(v, chips, p0, false, "p0 cp live")
	v.shot("06_p0_cp_live")

	# Hover off: closes, badges back.
	_hover(v, Vector2(1100, 300))
	await v.wait(0.7)
	if chips.is_open():
		_fails.append("still open after hover end")
	_check_badges(v, p0, false, "p0 closed")
	v.shot("07_closed")

	# Pad: wake the cursor, walk onto the totals.
	var nav: Node = v.board.nav
	await _pad(v, JOY_BUTTON_A)
	nav._enter_element("bot_z7")
	await v.wait(0.2)
	await _pad(v, JOY_BUTTON_DPAD_UP)
	await v.wait(0.6)
	_expect_open(v, chips, p0, false, "pad bot_cp_total (%s)" % nav._element)
	v.shot("08_pad_p0_cp")
	await _pad(v, JOY_BUTTON_DPAD_UP)
	await v.wait(0.6)
	_expect_open(v, chips, p1, true, "pad top_threat_total (%s)" % nav._element)
	v.shot("09_pad_p1_threat")
	await _pad(v, JOY_BUTTON_DPAD_UP)
	await v.wait(0.7)
	if chips.is_open():
		_fails.append("pad: still open on %s" % nav._element)
	v.shot("10_pad_off")

	v.note("RESULT ok" if _fails.is_empty() else "RESULT FAIL " + "; ".join(_fails))


func _check_hover(v: Node, chips: TotalBreakdownChips, board: Control, threat: bool, label: String) -> void:
	var total_label: Label = board.threat_label if threat else board.cp_label
	_hover(v, total_label.get_global_rect().get_center())
	await v.wait(0.7)
	_expect_open(v, chips, board, threat, label)
	_check_total(v, chips, board, threat, label)
	v.shot(label)


func _expect_open(v: Node, chips: TotalBreakdownChips, board: Control, threat: bool, label: String) -> void:
	var open := chips.open_total()
	var ok: bool = not open.is_empty() and open["board"] == board and open["threat"] == threat
	var texts: Array[String] = []
	for spec in chips.chip_specs():
		texts.append("%s→%d%s" % [spec["text"], spec["running"], " (struck)" if spec["struck"] else ""])
	v.note("%s open=%s chips=[%s]" % [label, ok, ", ".join(texts)])
	for chip in chips.chip_controls():
		if not chip.tooltip_text.is_empty():
			v.note("%s tooltip: %s" % [label, chip.tooltip_text])
	if not ok:
		_fails.append("%s not open" % label)


func _check_total(v: Node, chips: TotalBreakdownChips, board: Control, threat: bool, label: String) -> void:
	var specs := chips.chip_specs()
	if specs.is_empty():
		return
	var shown: String = (board.threat_label if threat else board.cp_label).text
	var last := NumberFormat.thousands(int(specs.back()["running"]))
	v.note("%s last running %s label %s" % [label, last, shown])
	if last != shown:
		_fails.append("%s last %s != label %s" % [label, last, shown])


func _check_badges(v: Node, board: Control, hidden: bool, label: String) -> void:
	var card: Control = board.zone_slots[6].get_card()
	var badge := card.get_node_or_null("TotalCPBadge") as CanvasItem if card else null
	if badge == null:
		_fails.append("%s: no TotalCPBadge on zone 7" % label)
		return
	var alpha := badge.modulate.a
	v.note("%s TotalCPBadge alpha %.1f" % [label, alpha])
	if (alpha == 0.0) != hidden:
		_fails.append("%s badge alpha %.1f" % [label, alpha])


func _check_top_edges(v: Node, chips: TotalBreakdownChips, board: Control, label: String) -> void:
	var specs := chips.chip_specs()
	var controls := chips.chip_controls()
	for i in range(specs.size()):
		var place: Rect2 = board.share_place_rect(specs[i]["loc"])
		var centre_y := controls[i].get_global_rect().get_center().y
		if absf(centre_y - place.position.y) > 2.0:
			_fails.append("%s chip %d centre %.0f vs top %.0f" % [label, i, centre_y, place.position.y])


func _hover(v: Node, point: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = point
	ev.global_position = point
	ev.velocity = Vector2(300.0, 0.0)
	ev.relative = Vector2(4.0, 0.0)
	v.get_viewport().push_input(ev, true)


func _pad(v: Node, button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await v.wait(0.12)
