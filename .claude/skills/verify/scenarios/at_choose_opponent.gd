extends RefCounted
## The All Together choose-opponent prompt on the real board
## (hunterdurbin/godzilla-sim-issue-tracker#232), at four seats, seat 0's turn
## (the turns before it, from the drawn first player, passed):
##   A  Godzilla vs. King Ghidorah (EBP02-071, PICK_ANY): three rank-1 battle
##      cards on each opponent's board; the pick lights them on every board
##      at once and takes one card from each of the three opponents with the
##      MOUSE (hover rings the board bold, a click on a lit card takes it);
##   B  the same with the CONTROLLER: the cursor lands on the first lit card,
##      dpad right walks across the row's boards, A takes the card;
##   C  a SINGLE prompt (EBP01-030 "Advance the opponent's monster card by 1
##      zone"): the player is picked by a click on their board;
##   D  a counter tie (AT-5.4.1): seats 1 and 2 share the most advanced zone;
##      seat 0's counter phase asks which, answered with the controller.
## Run: SCENARIO_SEATS=4 SCENARIO_SEED=7 SCENARIO_RES=1920x1080 \
##   .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/at_choose_opponent.gd <shots>

const RANK_1_BATTLE := "EBP01-016"


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GameSettings.turn_outline_effect = 6 # solid (in memory only)
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	if v.gs.seat_count() != 4:
		v.note("FAIL needs SCENARIO_SEATS=4")
		return
	await _until_main(v, 0)
	var asks: BoardAsks = v.board.asks
	var nav: Node = v.board.get_node("GamepadBoardNav")

	# --- A: GvKG with the mouse ---
	_stage_targets(v, [1, 2])
	await v.wait(0.5)
	v.h.play_strategy_from_effect(0, v.ed.mint_card("EBP02-071"))
	v.h.check_timing.resolve() # not awaited: its <Enter> prompts
	if not await _until_open(v, asks):
		return
	v.note("A kind=%s candidates=%s lit=%s" % [asks.view.kind, asks.view.offered, asks.view.lit])
	v.shot("a1_gvkg_prompt")
	_hover(v, _board_center(v, 2))
	await v.wait(0.3)
	v.shot("a2_gvkg_hover_seat2")
	for seat in [1, 2, 3]:
		if not await _until_open(v, asks):
			return
		var zone: int = (asks.view.lit[seat] as Array)[0]
		_click(v, _zone_center(v, seat, zone))
		await v.wait(0.6)
		v.note("A picked seat %d zone %d -> open=%s" % [seat, zone + 1, asks.is_open(&"opponent_choice")])
		v.shot("a3_gvkg_after_seat%d" % seat)
	await v.wait(1.0)
	v.close_overlays()
	await v.wait(0.5)
	v.note("A field after: %s" % _field_summary(v, [1, 2]))
	v.shot("a4_gvkg_destroyed")

	# --- B: GvKG with the controller ---
	_stage_targets(v, [2, 3])
	await v.wait(0.5)
	v.h.play_strategy_from_effect(0, v.ed.mint_card("EBP02-071"))
	v.h.check_timing.resolve()
	if not await _until_open(v, asks):
		return
	await _pad(v, JOY_BUTTON_A) # takes the pad over: wakes the cursor only
	await v.wait(0.3)
	v.note("B cursor=%s mode=%s" % [nav._element, nav._mode])
	v.shot("b1_pad_landing")
	await _pad(v, JOY_BUTTON_A) # the lit card under the cursor (seat 1)
	await v.wait(0.6)
	v.note("B after A: open=%s" % [asks.is_open(&"opponent_choice")])
	for seat in [2, 3]:
		if not await _until_open(v, asks):
			return
		var steps := 0
		while not _on_lit_card(v, nav, asks, seat) and steps < 30:
			await _pad(v, JOY_BUTTON_DPAD_RIGHT)
			steps += 1
		v.note("B walked right %d steps to %s" % [steps, nav._element])
		v.shot("b2_pad_on_seat%d" % seat)
		await _pad(v, JOY_BUTTON_A)
		await v.wait(0.6)
		v.note("B picked on seat %d -> open=%s" % [seat, asks.is_open(&"opponent_choice")])
	await v.wait(1.0)
	v.close_overlays()
	await v.wait(0.5)
	v.note("B field after: %s" % _field_summary(v, [2, 3]))
	v.shot("b3_pad_destroyed")

	# --- C: a SINGLE prompt with the mouse ---
	v.ed.clear_strategy(0, 0) # room for the strategy (the two GvKGs fill the zones)
	v.ed.clear_strategy(0, 1)
	await v.wait(0.3)
	var zones_before := _monster_zones(v)
	_hover(v, Vector2(640, 600)) # back to the pointer
	v.h.play_strategy_from_effect(0, v.ed.mint_card("EBP01-030"))
	v.h.check_timing.resolve()
	if not await _until_open(v, asks):
		return
	v.note("C kind=%s candidates=%s prompt=%s" % [asks.view.kind, asks.view.offered,
			v.board.card_select_prompt.text.replace("\n", " / ")])
	_hover(v, _board_center(v, 3))
	await v.wait(0.3)
	v.shot("c1_single_prompt_hover_seat3")
	_click(v, _board_center(v, 3))
	await v.wait(1.0)
	v.close_overlays()
	v.note("C monster zones %s -> %s (open=%s)" % [zones_before, _monster_zones(v), asks.is_open(&"opponent_choice")])
	v.shot("c2_single_answered")

	# --- D: a counter tie, with the controller ---
	var chosen: Array[int] = [-1]
	v.tm.events.counter_opponent_chosen.connect(func(_turn_player: int, opponent: int) -> void:
		chosen[0] = opponent)
	v.board.input_router.intent_committed.connect(func(intent: BoardIntent) -> void:
		v.note("committed %s" % intent))
	v.ed.set_monster_zone(1, 4)
	v.ed.set_monster_zone(2, 4)
	v.ed.set_monster_zone(3, 2)
	await v.wait(0.5)
	v.board.btn_end_main.pressed.emit()
	for _i in range(80):
		if asks.is_open(&"opponent_choice"):
			break
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		v.close_overlays()
		await v.wait(0.25)
	if not asks.is_open(&"opponent_choice"):
		v.note("FAIL no counter tie prompt (phase=%s)" % v.gs.current_phase)
		return
	v.note("D candidates=%s prompt=%s" % [asks.view.offered, v.board.card_select_prompt.text.replace("\n", " / ")])
	_hover(v, _board_center(v, 0)) # the pointer last…
	await v.wait(0.3)
	await _pad(v, JOY_BUTTON_A) # …so this press takes the pad over (wakes the cursor only)
	await v.wait(0.3)
	v.note("D cursor=%s open=%s" % [nav._element, asks.is_open(&"opponent_choice")])
	v.shot("d1_counter_tie_prompt")
	var walked := 0
	while _element_seat(nav) != 2 and walked < 30:
		await _pad(v, JOY_BUTTON_DPAD_RIGHT)
		walked += 1
	v.note("D cursor=%s after %d steps" % [nav._element, walked])
	v.shot("d2_counter_tie_on_seat2")
	await _pad(v, JOY_BUTTON_A)
	await v.wait(0.5)
	v.note("D counter opponent=%d open=%s" % [chosen[0], asks.is_open(&"opponent_choice")])
	v.shot("d3_counter_tie_answered")


## A rank-1 battle card on each opponent's board in each of `zones`
## (0-based; clear of the monster in zone 1) where none is.
func _stage_targets(v: Node, zones: Array) -> void:
	for seat in [1, 2, 3]:
		for zone: int in zones:
			if v.gs.players[seat].get_zone_top_card(zone).is_empty():
				v.ed.add_to_zone(seat, zone, v.ed.mint_card(RANK_1_BATTLE), true)


## All Together draws the first player (AT-4.2.1), so the turns before
## `seat`'s are passed: their main phases ended, a counter tie on the way
## answered with the first opponent offered.
func _until_main(v: Node, seat: int) -> void:
	var asks: BoardAsks = v.board.asks
	for _i in range(160):
		if v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			if v.gs.current_player_id == seat:
				return
			v.board.btn_end_main.pressed.emit()
		v.close_overlays()
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		if asks.is_open(&"opponent_choice") and not asks.view.offered.is_empty():
			v.board.input_router.ask_gesture(BoardGesture.board(asks.view.offered[0], &"verify"))
		await v.wait(0.25)
	v.note("WARN seat %d never awaited an action (current=%d flow=%d)" % [seat, v.gs.current_player_id, v.tm.flow_state])


func _until_open(v: Node, asks: BoardAsks) -> bool:
	for _i in range(40):
		if asks.is_open(&"opponent_choice"):
			await v.wait(0.3)
			return true
		await v.wait(0.1)
	v.note("FAIL the choose-opponent prompt did not open")
	v.shot("fail_no_prompt")
	for line in v.log_tail(8):
		v.note("log: " + line)
	return false


func _on_lit_card(_v: Node, nav: Node, asks: BoardAsks, seat: int) -> bool:
	var entry: Dictionary = nav._resolve(nav._element)
	return int(entry.get("pid", -1)) == seat and entry.get("kind", "") == "zone" \
			and int(entry["idx"]) in (asks.view.lit.get(seat, []) as Array)


func _element_seat(nav: Node) -> int:
	return int(nav._resolve(nav._element).get("pid", -1))


func _zone_center(v: Node, seat: int, zone: int) -> Vector2:
	var slot: Control = v.board.board_for(seat).zone_slots[zone]
	return (slot.get_global_transform() * Rect2(Vector2.ZERO, slot.size)).abs().get_center()


func _board_center(v: Node, seat: int) -> Vector2:
	return v.board.board_for(seat).playmat_global_rect().get_center()


func _field_summary(v: Node, zones: Array) -> String:
	var parts: PackedStringArray = []
	for seat in [1, 2, 3]:
		var held: Array = []
		for zone: int in zones:
			held.append(0 if v.gs.players[seat].get_zone_top_card(zone).is_empty() else 1)
		parts.append("seat %d %s" % [seat, held])
	return ", ".join(parts)


func _monster_zones(v: Node) -> Array:
	var out: Array = []
	for player: PlayerState in v.gs.players:
		out.append(player.monster_zone)
	return out


func _hover(v: Node, point: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = point
	ev.global_position = point
	# A real hand's motion: flips GamepadHelper to the pointer.
	ev.velocity = Vector2(300.0, 0.0)
	ev.relative = Vector2(4.0, 0.0)
	v.get_viewport().push_input(ev, true)


func _click(v: Node, point: Vector2) -> void:
	_hover(v, point)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = point
		ev.global_position = point
		v.get_viewport().push_input(ev, true)


func _pad(v: Node, button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await v.wait(0.12)
