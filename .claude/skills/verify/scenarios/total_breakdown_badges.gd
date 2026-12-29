extends RefCounted
## Total breakdown badges (hunterdurbin/godzilla-sim-issue-tracker#238): hovers
## each seat's CP and threat labels with the mouse, in both Options › Total
## breakdown orders, then walks the pad cursor onto them, and checks that
##   - the seat's playmat is dimmed and the label shows a pill with the total;
##   - the badges follow the order (monster, rage, battle zones / strategy
##     zones per the setting), the first counted badge has no running total,
##     every other counted one has, and the last running total equals the
##     label;
##   - a card that does not engage (5.16.1, EBP01-014 on seat 1) gets a struck
##     badge with "can't engage", and EBP05-022's "+N to your total" a bonus
##     badge with "to total"; no badge takes the pointer or has a tooltip;
##   - the rage shows as a band, its "(+N)" hidden;
##   - every badge sits at its card's on-screen bottom-right, the mirrored
##     board's too;
##   - the badge-bearing cards' badges hide while open and come back after;
##   - a card played while open updates the badges in place;
##   - reaching a total draws the whole breakdown in the next drawn frame,
##     which already looks as it does later; leaving draws none of it in the
##     next; total to total swaps in one drawn frame, both boards, with
##     animations on and off (`TIMING` lines, ms from the motion event;
##     hunterdurbin/godzilla-sim-issue-tracker#401).
## Prints `RESULT ok` or `RESULT FAIL <why>`; shots per step.
## Run: HEADFUL_FOCUS=1 .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/total_breakdown_badges.gd <dir>

const AWAY := Vector2(1100, 300)

var _fails: Array[String] = []


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	GameSettings.animation_speed = GameSettings.AnimationSpeed.NORMAL
	GameSettings.total_breakdown_order = GameSettings.TotalBreakdownOrder.BATTLE_FIRST
	var tb: TotalBreakdownBadges = v.board.total_breakdown_badges
	var p0: Control = v.board.player_boards[0]
	var p1: Control = v.board.player_boards[1]

	# Seat 0 (as the mockup): zone 1 EBP01-055 (rank 6, 5,000), zone 2
	# EBP01-017 (rank 2: struck by seat 1's EBP01-014), zone 6 EBP02-016
	# (7,000), zone 7 EBP05-022 (CP 0, struck too, so only its "+4,000 to
	# your total"), strategy 1 EBP05-066 (a trait, for EBP05-022), strategy 2
	# EBP02-017 (+5,000 with 4 battle cards).
	v.ed.set_monster_zone(0, 4)
	v.ed.add_to_zone(0, 0, v.ed.mint_card("EBP01-055"), true)
	v.ed.add_to_zone(0, 1, v.ed.mint_card("EBP01-017"), true)
	v.ed.add_to_zone(0, 5, v.ed.mint_card("EBP02-016"), true)
	v.ed.add_to_zone(0, 6, v.ed.mint_card("EBP05-022"), true)
	v.ed.set_strategy(0, 0, v.ed.mint_card("EBP05-066"))
	v.ed.set_strategy(0, 1, v.ed.mint_card("EBP02-017"))
	# Seat 1: EBP01-014 awakened with two battle cards keeps seat 0's rank
	# <=5 cards from engaging; rage 2 for the threat band.
	v.ed.set_current_monster(1, v.ed.mint_card("EBP01-014"), "discard")
	v.ed.set_monster_zone(1, 4)
	v.ed.add_to_zone(1, 0, v.ed.mint_card("EBP01-017"), true)
	v.ed.add_to_zone(1, 1, v.ed.mint_card("EBP02-033"), true)
	v.ed.set_rage(1, 2)
	await v.wait(1.0)
	v.board.sync_seat_boards()
	await v.wait(0.5)
	v.shot("00_board")

	for speed: GameSettings.AnimationSpeed in [GameSettings.AnimationSpeed.NORMAL, GameSettings.AnimationSpeed.OFF]:
		GameSettings.animation_speed = speed
		await _check_timing(v, tb, null, false, p0, false, "open p0 cp")
		await _check_timing(v, tb, p0, false, p0, true, "p0 cp to p0 threat")
		await _check_timing(v, tb, p0, true, p1, true, "p0 threat to p1 threat")
		await _check_timing(v, tb, p1, true, p1, false, "p1 threat to p1 cp")
		await _check_timing(v, tb, p1, false, null, false, "leave p1 cp")
	GameSettings.animation_speed = GameSettings.AnimationSpeed.NORMAL

	await _check_hover(v, tb, p0, false, false, "01_p0_cp")
	_check_badges(v, p0, true, "p0 cp open")
	_check_styles(v, tb, "p0 cp")
	_expect_texts(tb, ["+5,000", "1,000", "+7,000", "+4,000", "+5,000"], "p0 cp")
	await _check_hover(v, tb, p0, true, false, "03_p0_threat")
	await _check_hover(v, tb, p1, false, false, "04_p1_cp")
	await _check_hover(v, tb, p1, true, false, "05_p1_threat")
	_check_rage(v, tb, p1, true, "p1 threat")

	# Strategy zones first (local setting, read live).
	GameSettings.total_breakdown_order = GameSettings.TotalBreakdownOrder.STRATEGY_FIRST
	_hover(v, AWAY)
	await v.wait(0.1)
	await _check_hover(v, tb, p0, false, true, "06_p0_cp_strategy_first")
	_expect_texts(tb, ["+5,000", "+5,000", "1,000", "+7,000", "+4,000"], "p0 cp strategy first")
	await _check_hover(v, tb, p1, true, true, "07_p1_threat_strategy_first")
	GameSettings.total_breakdown_order = GameSettings.TotalBreakdownOrder.BATTLE_FIRST

	# Live update: a card lands while the CP breakdown is open.
	await _check_hover(v, tb, p0, false, false, "08_p0_cp_again")
	var before := tb.badge_specs().size()
	v.ed.add_to_zone(0, 4, v.ed.mint_card("EBP01-017"), true)
	v.board.sync_seat_boards()
	await v.wait(0.3)
	var after := tb.badge_specs().size()
	var all_shown := true
	for badge in tb.badge_controls():
		all_shown = all_shown and badge.is_visible_in_tree()
	v.note("live update badges %d -> %d all_shown=%s" % [before, after, all_shown])
	if after != before + 1 or not all_shown:
		_fails.append("live update %d -> %d shown=%s" % [before, after, all_shown])
	_check_total(v, tb, p0, false, "p0 cp live")
	_check_corners(v, tb, p0, "p0 cp live")
	v.shot("09_p0_cp_live")

	# Hover off: closes, badges and the rage text back.
	await _check_hover(v, tb, p1, true, false, "10_p1_threat_again")
	await RenderingServer.frame_post_draw # Hover between two frames, as real input comes
	_hover(v, AWAY)
	await RenderingServer.frame_post_draw
	if tb.is_open():
		_fails.append("still open after hover end")
	if tb.scrim_rect().has_area() or not tb.pill_text().is_empty():
		_fails.append("scrim / pill left after close")
	_check_badges(v, p0, false, "p0 closed")
	_check_rage(v, tb, p1, false, "p1 closed")
	v.shot("11_closed")

	# Pad: wake the cursor, walk onto the totals.
	var nav: Node = v.board.nav
	await _pad(v, JOY_BUTTON_A)
	nav.place_cursor("bot_z7")
	await v.wait(0.2)
	await _pad(v, JOY_BUTTON_DPAD_UP)
	await v.wait(0.6)
	_expect_open(v, tb, p0, false, "pad bot_cp_total (%s)" % nav._element)
	v.shot("12_pad_p0_cp")
	await _pad(v, JOY_BUTTON_DPAD_UP)
	await v.wait(0.6)
	_expect_open(v, tb, p1, true, "pad top_threat_total (%s)" % nav._element)
	v.shot("13_pad_p1_threat")
	await _pad(v, JOY_BUTTON_DPAD_UP)
	await v.wait(0.7)
	if tb.is_open():
		_fails.append("pad: still open on %s" % nav._element)
	v.shot("14_pad_off")

	v.note("RESULT ok" if _fails.is_empty() else "RESULT FAIL " + "; ".join(_fails))


func _check_hover(v: Node, tb: TotalBreakdownBadges, board: Control, threat: bool, strategy_first: bool,
		label: String) -> void:
	var total_label: Label = board.threat_label if threat else board.cp_label
	_hover(v, total_label.get_global_rect().get_center())
	await v.wait(0.7)
	_expect_open(v, tb, board, threat, label)
	_check_total(v, tb, board, threat, label)
	_check_order(v, tb, strategy_first, label)
	_check_running(v, tb, label)
	_check_corners(v, tb, board, label)
	var scrim: Rect2 = tb.scrim_rect()
	var mat: Rect2 = board.playmat_global_rect()
	if not scrim.is_equal_approx(mat):
		_fails.append("%s scrim %s vs playmat %s" % [label, scrim, mat])
	var pill := tb.pill_text()
	v.note("%s pill '%s'" % [label, pill])
	if not pill.ends_with(total_label.text):
		_fails.append("%s pill '%s' vs label %s" % [label, pill, total_label.text])
	v.shot(label)


func _expect_open(v: Node, tb: TotalBreakdownBadges, board: Control, threat: bool, label: String) -> void:
	var open := tb.open_total()
	var ok: bool = not open.is_empty() and open["board"] == board and open["threat"] == threat
	var texts: Array[String] = []
	var specs := tb.badge_specs()
	for i in range(specs.size()):
		var loc: Dictionary = specs[i]["loc"]
		texts.append("%s%d:%s %s [%s]" % [BoardLocation.area_of(loc), BoardLocation.index_of(loc),
				specs[i]["style"], specs[i]["text"], " | ".join(tb.caption_texts(i))])
	v.note("%s open=%s badges=[%s]" % [label, ok, ", ".join(texts)])
	if not ok:
		_fails.append("%s not open" % label)


func _expect_texts(tb: TotalBreakdownBadges, want: Array, label: String) -> void:
	var got: Array = []
	for spec in tb.badge_specs():
		got.append(spec["text"])
	if got != want:
		_fails.append("%s badges %s, want %s" % [label, got, want])


func _check_total(v: Node, tb: TotalBreakdownBadges, board: Control, threat: bool, label: String) -> void:
	var specs := tb.badge_specs()
	if specs.is_empty():
		return
	var shown: String = (board.threat_label if threat else board.cp_label).text
	var last := NumberFormat.thousands(int(specs.back()["running"]))
	v.note("%s last running %s label %s" % [label, last, shown])
	if last != shown:
		_fails.append("%s last %s != label %s" % [label, last, shown])


## Monster, rage, then the two field groups in the setting's order.
func _check_order(_v: Node, tb: TotalBreakdownBadges, strategy_first: bool, label: String) -> void:
	var keys: Array[int] = []
	for spec in tb.badge_specs():
		keys.append(TotalBreakdownBadges.order_key(spec["loc"], strategy_first))
	var sorted := keys.duplicate()
	sorted.sort()
	if keys != sorted:
		_fails.append("%s order %s" % [label, keys])
	var saw_strategy := false
	var saw_zone := false
	for spec in tb.badge_specs():
		match BoardLocation.area_of(spec["loc"]):
			BoardLocation.AREA_STRATEGY:
				saw_strategy = true
				if saw_zone and strategy_first:
					_fails.append("%s strategy after a zone" % label)
			BoardLocation.AREA_ZONE:
				saw_zone = true
				if saw_strategy and not strategy_first:
					_fails.append("%s zone after a strategy" % label)


## The running caption: on every counted badge but the first, never on a
## struck one; its text the running total.
func _check_running(_v: Node, tb: TotalBreakdownBadges, label: String) -> void:
	var specs := tb.badge_specs()
	var counted := 0
	for i in range(specs.size()):
		var struck: bool = specs[i]["style"] == TotalBreakdownBadges.STYLE_STRUCK
		if not struck:
			counted += 1
		var want := "= %s" % NumberFormat.thousands(int(specs[i]["running"]))
		var has := want in tb.caption_texts(i)
		if has != (not struck and counted > 1):
			_fails.append("%s badge %d running shown=%s" % [label, i, has])


## Every card badge's right edge on its card's on-screen right (less the
## inset), the lowest one's bottom on its card's bottom; inside the card.
func _check_corners(v: Node, tb: TotalBreakdownBadges, board: Control, label: String) -> void:
	var specs := tb.badge_specs()
	var controls := tb.badge_controls()
	var lowest := {}
	for i in range(specs.size()):
		if specs[i]["style"] == TotalBreakdownBadges.STYLE_RAGE:
			continue
		var place: Rect2 = board.share_place_rect(specs[i]["loc"])
		var r := controls[i].get_global_rect()
		if absf(r.end.x - (place.end.x - TotalBreakdownBadges.INSET)) > 1.5 or r.end.y > place.end.y + 0.5:
			_fails.append("%s badge %d %s vs card %s" % [label, i, r, place])
		var key := var_to_str(specs[i]["loc"])
		lowest[key] = maxf(float(lowest.get(key, -1.0)), r.end.y)
		if i == 0:
			v.note("%s badge 0 %s on card %s" % [label, r, place])
	for i in range(specs.size()):
		var key := var_to_str(specs[i]["loc"])
		if not lowest.has(key):
			continue
		var place: Rect2 = board.share_place_rect(specs[i]["loc"])
		if absf(float(lowest[key]) - (place.end.y - TotalBreakdownBadges.INSET)) > 1.5:
			_fails.append("%s lowest badge at %.0f vs card bottom %.0f" % [label, lowest[key], place.end.y])
		lowest.erase(key)


## p0's CP: a struck badge (can't engage) and a bonus (to total); no badge
## takes the pointer or has a tooltip.
func _check_styles(v: Node, tb: TotalBreakdownBadges, label: String) -> void:
	var specs := tb.badge_specs()
	var controls := tb.badge_controls()
	var struck := 0
	var bonus := 0
	for i in range(specs.size()):
		var style: String = specs[i]["style"]
		if controls[i].mouse_filter != Control.MOUSE_FILTER_IGNORE or not controls[i].tooltip_text.is_empty():
			_fails.append("%s badge %d (%s) takes the pointer" % [label, i, style])
		match style:
			TotalBreakdownBadges.STYLE_STRUCK:
				struck += 1
				if not tr("STR_TB_CANT_ENGAGE") in tb.caption_texts(i):
					_fails.append("%s struck badge without can't engage" % label)
			TotalBreakdownBadges.STYLE_BONUS:
				bonus += 1
				if not tr("STR_TB_TO_TOTAL") in tb.caption_texts(i):
					_fails.append("%s bonus without to total" % label)
	v.note("%s struck=%d bonus=%d" % [label, struck, bonus])
	if struck == 0 or bonus == 0:
		_fails.append("%s struck=%d bonus=%d" % [label, struck, bonus])


## From one total (null board = none) to another by one motion event: the
## next drawn frame must already show what the board shows once settled.
func _check_timing(v: Node, tb: TotalBreakdownBadges, from: Control, from_threat: bool, to: Control,
		to_threat: bool, label: String) -> void:
	_hover(v, _total_at(from, from_threat))
	await v.wait(0.5)
	var parts := _parts(tb)
	await RenderingServer.frame_post_draw
	var before: Image = v.get_viewport().get_texture().get_image()
	await RenderingServer.frame_post_draw
	var start := Time.get_ticks_usec()
	_hover(v, _total_at(to, to_threat))
	await RenderingServer.frame_post_draw
	var ms := (Time.get_ticks_usec() - start) / 1000.0
	var first: Image = v.get_viewport().get_texture().get_image()
	var open := tb.open_total()
	var right: bool = open.is_empty() if to == null else open.get("board") == to and open.get("threat") == to_threat
	await v.wait(0.5)
	parts.append_array(_parts(tb))
	await RenderingServer.frame_post_draw
	var to_window: Transform2D = v.get_viewport().get_final_transform()
	var changed := _difference(before, first, parts, to_window)
	var differs := _difference(first, v.get_viewport().get_texture().get_image(), parts, to_window)
	v.note("TIMING %s: %.1f ms to the next drawn frame, right=%s, %d px changed, differs from settled in %d px" % [
			label, ms, right, changed, differs])
	if not right or changed == 0 or differs > 0:
		_fails.append("%s: first frame right=%s, %d px changed, %d px differ from settled" % [label, right, changed, differs])


func _total_at(board: Control, threat: bool) -> Vector2:
	if board == null:
		return AWAY
	return ((board.threat_label if threat else board.cp_label) as Control).get_global_rect().get_center()


## Where the open breakdown draws: its pill, and its badges with their
## captions (canvas coordinates).
func _parts(tb: TotalBreakdownBadges) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if tb.is_open():
		out.append(tb.pill_control().get_global_rect())
		for badge in tb.badge_controls():
			out.append(badge.get_global_rect().grow(TotalBreakdownBadges.CAPTION_ROW))
	return out


## How many pixels inside `rects` the two frames draw differently.
func _difference(a: Image, b: Image, rects: Array[Rect2], to_window: Transform2D) -> int:
	var count := 0
	for rect in rects:
		var area := Rect2i(to_window * rect).intersection(Rect2i(Vector2i.ZERO, a.get_size()))
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var p := a.get_pixel(x, y)
				var q := b.get_pixel(x, y)
				if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.15:
					count += 1
	return count


func _check_rage(v: Node, tb: TotalBreakdownBadges, board: Control, open: bool, label: String) -> void:
	var alpha: float = board.rage_threat_label.modulate.a
	var bands := 0
	for spec in tb.badge_specs():
		bands += 1 if spec["style"] == TotalBreakdownBadges.STYLE_RAGE else 0
	v.note("%s rage bands=%d (+N) alpha %.1f" % [label, bands, alpha])
	if open and (bands != 1 or alpha != 0.0):
		_fails.append("%s rage bands=%d alpha %.1f" % [label, bands, alpha])
	if not open and alpha != 1.0:
		_fails.append("%s rage text alpha %.1f" % [label, alpha])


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
