extends Node

## PROTOTYPE (hunterdurbin/godzilla-sim-issue-tracker#156) headful driver:
## runs LessonPrototype, drives it with real mouse + joypad events and saves
## screenshots. Prints "[ProtoVerify] ..." lines; "[ProtoVerify] DONE" ends.
##
## godot --path . res://scenes/tutorial_prototype/ProtoVerify.tscn -- --shots=<dir> [--mobile]

const PROTO := preload("res://scenes/tutorial_prototype/LessonPrototype.tscn")

var proto: Node
var shots := "user://proto156"
var mobile := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			shots = arg.get_slice("=", 1)
		elif arg == "--mobile":
			mobile = true
	DirAccess.make_dir_recursive_absolute(shots)
	proto = PROTO.instantiate()
	add_child(proto)
	_run()


func note(msg: String) -> void:
	print("[ProtoVerify] " + msg)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func shot(label: String) -> void:
	await get_tree().process_frame
	var p := shots.path_join("%s%s.png" % ["mobile_" if mobile else "", label])
	get_viewport().get_texture().get_image().save_png(p)
	note("shot " + p)


func click(pos: Vector2) -> void:
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	get_viewport().push_input(mv, true)
	await get_tree().process_frame
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		get_viewport().push_input(ev, true)
		await get_tree().process_frame
	await get_tree().process_frame


func click_control(c: Control) -> void:
	await click((c.get_global_transform() * Rect2(Vector2.ZERO, c.size)).abs().get_center())


func pad(button: JoyButton) -> void:
	var down := InputEventJoypadButton.new()
	down.button_index = button
	down.pressed = true
	Input.parse_input_event(down)
	for i in range(3):
		await get_tree().process_frame
	var up := InputEventJoypadButton.new()
	up.button_index = button
	up.pressed = false
	Input.parse_input_event(up)
	for i in range(3):
		await get_tree().process_frame


func until_step(i: int, timeout: float = 20.0) -> bool:
	var t := 0.0
	while t < timeout:
		if proto.step_index == i:
			return true
		await wait(0.1)
		t += 0.1
	note("TIMEOUT waiting for step %d (at %d)" % [i + 1, proto.step_index + 1])
	return false


func until_not_waiting(timeout: float = 20.0) -> void:
	var t := 0.0
	while proto.waiting and t < timeout:
		await wait(0.1)
		t += 0.1


func state() -> String:
	var gs: GameState = proto.tm.game_state
	return "turn=%d pid=%d phase=%d p1zone=%d p2zone=%d p1cp_zones=%s pulses=%d" % [
		gs.turn_number, gs.current_player_id, gs.current_phase,
		gs.players[0].monster_zone, gs.players[1].monster_zone,
		str(gs.players[0].zones.map(func(z: Array) -> String: return "" if z.is_empty() else CardUtils.base_id(z[0]))),
		proto.pulse_count]


func _run() -> void:
	if not await until_step(0, 40.0):
		note("FAIL lesson never started")
		note("DONE")
		get_tree().quit()
		return
	await wait(1.0)
	note("start " + state())
	await shot("01_explain_spotlight_zone")

	# Mouse Next → card callouts.
	await click_control(proto._btn_next)
	await until_step(1)
	await wait(0.6)
	await shot("02_explain_card_callouts")

	# Explain step: a click on the board is blocked + pulses.
	var p0: int = proto.pulse_count
	await click(Vector2(200, 400))
	await wait(0.05)
	await shot("03_explain_blocked_click_pulse")
	note("explain-step board click blocked: %s" % (proto.pulse_count > p0))
	await wait(0.4)

	# Controller: A = Next, B = Back, A again.
	await pad(JOY_BUTTON_A)
	await until_step(2)
	note("pad A → step %d" % (proto.step_index + 1))
	await pad(JOY_BUTTON_B)
	await wait(0.2)
	note("pad B → step %d" % (proto.step_index + 1))
	await pad(JOY_BUTTON_A)
	await until_step(2)
	await wait(0.4)
	await shot("04_explain_group_spotlight_pad")

	# Minimize toggle (mouse) and restore.
	await click_control(proto._btn_min)
	await wait(0.2)
	await shot("05_minimized")
	await click_control(proto._btn_min)
	await wait(0.2)

	# → action step (play Super-X to zone 2).
	await click_control(proto._btn_next)
	await until_step(3)
	await wait(0.6)
	await shot("06_action_step")
	note("action step valid_actions=%s back_enabled=%s" % [
		str(proto.tm.rules_engine.get_valid_actions(proto.tm.game_state)), not proto._btn_back.disabled])

	# Blocked attempts: End Main (disabled anyway), a wrong hand card, P2 zone.
	p0 = proto.pulse_count
	await click_control(proto.board.btn_end_main)
	await wait(0.06)
	await shot("07_action_blocked_pulse")
	await wait(0.3)
	var mecha: Control = proto.resolve_target("hand:ESD02-012")
	if mecha:
		await click_control(mecha)
	await click_control(proto.resolve_target("P2.Zone3"))
	await wait(0.3)
	note("blocked clicks pulsed %d times (expected 3); still step %d" % [proto.pulse_count - p0, proto.step_index + 1])

	# Allowed path: Play Battle → Super-X → (zone 3 refused) → zone 2.
	await click_control(proto.board.btn_play_battle)
	await wait(0.4)
	await click_control(proto.resolve_target("hand:ESD02-009"))
	await wait(0.5)
	await shot("08_action_zone_prompt")
	p0 = proto.pulse_count
	await click_control(proto.resolve_target("P1.Zone3"))
	await wait(0.3)
	note("zone 3 click during zone prompt pulsed: %s; zone-valid=%s" % [proto.pulse_count > p0, str(proto.board._selection._zone_select_valid)])
	# GameBoard._input's zone hit-test reads get_global_mouse_position() (the
	# real OS cursor on the root viewport), so a synthetic click can't place
	# the card: finish the placement on the controller path instead.
	await pad(JOY_BUTTON_DPAD_RIGHT) # wakes the cursor on the prompt's landing
	await wait(0.2)
	note("zone prompt pad cursor element=%s" % proto.board._nav._element)
	var guard0 := 0
	while proto.board._nav._element != "bot_z2" and guard0 < 8:
		await pad(JOY_BUTTON_DPAD_LEFT)
		guard0 += 1
	note("zone prompt pad cursor element=%s" % proto.board._nav._element)
	await shot("08b_action_zone_prompt_pad_cursor")
	await pad(JOY_BUTTON_A)
	await until_step(4)
	await wait(0.8)
	note("after play " + state())
	await shot("09_explain_after_play_cp")

	# Controller path into the End Main action step.
	await pad(JOY_BUTTON_A)
	await until_step(5)
	await wait(0.4)
	await pad(JOY_BUTTON_DPAD_LEFT) # wakes the cursor
	await wait(0.2)
	note("pad cursor element=%s" % proto.board._nav._element)
	for i in range(2):
		await pad(JOY_BUTTON_DPAD_UP)
	await wait(0.2)
	note("pad cursor moved to element=%s" % proto.board._nav._element)
	p0 = proto.pulse_count
	await pad(JOY_BUTTON_A)
	await wait(0.04)
	await shot("10_action_pad_blocked_pulse")
	note("pad A on %s blocked: %s; still step %d" % [proto.board._nav._element, proto.pulse_count > p0, proto.step_index + 1])
	await wait(0.4)
	# Walk back to End Main and press A.
	var guard := 0
	while proto.board._nav._element != "ap_end_main" and guard < 12:
		await pad(JOY_BUTTON_DPAD_DOWN if guard < 6 else JOY_BUTTON_DPAD_RIGHT)
		guard += 1
	note("pad cursor element=%s" % proto.board._nav._element)
	await shot("11_action_pad_cursor_end_main")
	await pad(JOY_BUTTON_A)
	if not await until_step(6):
		note("pad A did not end main; falling back to mouse")
		await click_control(proto.board.btn_end_main)
		await until_step(6)
	await shot("12_wait_counter")
	await until_not_waiting()
	await wait(0.6)
	note("after counter " + state())
	await shot("13_counter_narrated")
	await pad(JOY_BUTTON_A)
	await until_step(7)
	await wait(0.6)
	await shot("14_countered_zone5")
	await pad(JOY_BUTTON_A)
	await until_step(8)
	await shot("15_wait_opponent")
	await until_not_waiting(30.0)
	await wait(0.8)
	note("after scripted opp " + state())
	await shot("16_opponent_passed")
	await pad(JOY_BUTTON_A)
	await until_step(9)
	await wait(0.4)
	await shot("17_lesson_complete")
	note("blocked log: %s" % str(proto.blocked_log))
	note("DONE")
	get_tree().quit()
