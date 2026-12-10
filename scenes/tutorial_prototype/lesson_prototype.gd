extends Node

## PROTOTYPE (hunterdurbin/godzilla-sim-issue-tracker#156) — THROWAWAY, never
## merged. Question it answers: what does a lesson step UI (dialog, dim +
## spotlight, enlarged-card callouts, one-action gating) have to hook into on
## the real GameBoard / engine? Findings: docs/tutorial/prototype-findings.md.
##
## Run: godot --path . res://scenes/tutorial_prototype/LessonPrototype.tscn
##      (append `-- --mobile` for the mobile layout, in memory only).
##
## Boots a SOLO GameBoard, stages Lesson 05's preset with BoardEditor,
## serializes it (GameSerializer, Turn… patch like the F4 editor) and reloads
## a fresh GameBoard from that snapshot, then runs hardcoded steps.

signal step_shown(index: int)

const BOARD_SCENE := preload("res://scenes/board/GameBoard.tscn")
const CARD_SCENE := preload("res://scenes/cards/Card.tscn")
const GateRules := preload("res://scenes/tutorial_prototype/lesson_gate_rules.gd")
const DIM_SHADER := preload("res://scenes/tutorial_prototype/spotlight_dim.gdshader")

const LESSON_NO := 5
const LESSON_COUNT := 16
const LESSON_NAME := "Battle card"
const SUPER_X := "ESD02-009"
## Auto-settings a lesson forces on (the user's own must not change pacing).
const AUTO_KEYS: Array[String] = ["auto_draw", "auto_phase_advance",
		"auto_discard_strategies", "auto_reset_rage", "auto_counter_check", "auto_advance"]


## Runs _input before GameBoard (reverse tree order: added after the board).
class InputGate extends Node:
	var host: Node
	func _input(event: InputEvent) -> void:
		host.call("_gate_input", event)


var board: Node
var tm: TurnManager
var gate_rules: RefCounted
var steps: Array[Dictionary] = []
var step_index: int = -1
var last_action_index: int = -1
var waiting: bool = false
var minimized: bool = false
var finished: bool = false
var pulse_count: int = 0
var blocked_log: Array[String] = []

var _layer: CanvasLayer
var _dim: ColorRect
var _glow: Control
var _callouts: Control
var _big_card: Control
var _dialog: PanelContainer
var _lbl_counter: Label
var _lbl_step: Label
var _lbl_body: RichTextLabel
var _lbl_hint: Label
var _btn_back: Button
var _btn_next: Button
var _btn_min: Button
var _btn_exit: Button
var _body_box: Control
var _footer: Control
var _pulse_tween: Tween
var _spot_rects: Array[Rect2] = []
var _glow_phase: float = 0.0


func _ready() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO
	NetworkManager.local_player_id = 0
	for arg in OS.get_cmdline_user_args():
		if arg == "--mobile":
			GameSettings.use_mobile_layout = true
	_boot()


# --- Board preset ------------------------------------------------------------

func _boot() -> void:
	# 1) A throwaway SOLO match to stage on (the F4 editor's own workflow).
	board = BOARD_SCENE.instantiate()
	add_child(board)
	_force_lesson_settings()
	await _until_awaiting_action(0)
	_stage_lesson_05(BoardEditor.new(board.turn_manager))
	var names: Array[String] = ["ESD02", "ESD01"]
	var snap := GameSerializer.serialize_game_state(board.turn_manager.game_state, 0, "solo", "", names, 156)
	snap = BoardEditor.patch_snapshot(snap, {
		"turn_number": 7, "current_player_id": 0, "current_phase": CardEnums.GamePhase.MAIN})
	print("[Proto156] snapshot keys=%d turn=%s" % [snap.size(), snap.get("turn_number")])
	# 2) Reload a fresh board from the snapshot (what a lesson file would ship).
	board.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	GameSerializer.pending_load = snap
	board = BOARD_SCENE.instantiate()
	add_child(board)
	_force_lesson_settings()
	await _until_awaiting_action(0)
	tm = board.turn_manager
	_install_gate()
	_build_ui()
	_define_steps()
	_show_step(0)


func _force_lesson_settings() -> void:
	# TOUCH: TurnTrackerModule.player_settings (board._tracker) — per-player
	# auto settings live on a UI module, seeded from the user's GameSettings.
	for pid in range(2):
		for key in AUTO_KEYS:
			board._tracker.player_settings[pid][key] = true
		board._tracker.player_settings[pid]["confirm_main_phase_pass"] = false


func _until_awaiting_action(pid: int) -> void:
	for i in range(600):
		await get_tree().process_frame
		var t: TurnManager = board.turn_manager
		if t and t.flow_state == TurnManager.FlowState.AWAITING_ACTION \
				and t.game_state.current_player_id == pid:
			return
	push_warning("[Proto156] never reached AWAITING_ACTION")


func _stage_lesson_05(ed: BoardEditor) -> void:
	var specs := [
		{"pid": 0, "monster": "ESD02-001", "mdeck": ["ESD02-002", "ESD02-003", "ESD02-004"],
			"zone": 4, "hand": [SUPER_X, "ESD02-012", "ESD02-013", "ESD02-005", "ESD02-014", "ESD01-016"],
			"discard": ["ESD02-006"], "field": {0: SUPER_X}},
		{"pid": 1, "monster": "ESD01-001", "mdeck": ["ESD01-002", "ESD01-003", "ESD01-004"],
			"zone": 6, "hand": ["ESD01-005", "ESD01-013", "ESD01-015", "ESD01-010", "ESD01-006"],
			"discard": ["ESD01-007"], "field": {}},
	]
	for s: Dictionary in specs:
		var pid: int = s["pid"]
		var p: PlayerState = board.turn_manager.game_state.players[pid]
		ed.set_current_monster(pid, ed.mint_card(s["monster"]), "remove")
		while not p.monster_deck.is_empty():
			ed.remove_from_monster_deck(pid, 0)
		for id: String in s["mdeck"]:
			ed.add_to_monster_deck(pid, ed.mint_card(id))
		while not p.hand.is_empty():
			ed.remove_from_hand(pid, 0)
		for id: String in s["hand"]:
			ed.add_to_hand(pid, ed.mint_card(id))
		while not p.discard_pile.is_empty():
			ed.remove_from_discard(pid, 0)
		for id: String in s["discard"]:
			ed.add_to_discard(pid, ed.mint_card(id))
		ed.set_monster_zone(pid, s["zone"])
		var field: Dictionary = s["field"]
		for zi: int in field:
			ed.add_to_zone(pid, zi, ed.mint_card(field[zi]), true)
		# rage: left at its turn-1 value (0); BoardEditor.set_rage works too.


# --- Gate: the one allowed action -------------------------------------------

func _install_gate() -> void:
	# TOUCH: TurnManager.rules_engine, ActionHandler.rules_engine and
	# GameSession.rules_engine all hold the RulesEngine; swap all three.
	gate_rules = GateRules.new()
	gate_rules.queries = tm.rules_engine.queries
	tm.rules_engine = gate_rules
	tm.action_handler.rules_engine = gate_rules
	board._session.rules_engine = gate_rules
	tm.events.battle_card_played.connect(_on_battle_card_played)
	tm.events.counter_succeeded.connect(_on_counter_succeeded)
	tm.phase_started.connect(_on_phase_started)
	tm.awaiting_player_action.connect(_on_awaiting_action)
	tm.events.monster_countered.connect(_on_monster_countered)
	# Scripted opponent's prompts: the engine asks the hotseat UI (P2 is a
	# local human in SOLO). Answer for P2 and tear the board's overlay down.
	tm.player_input.monster_rankup_requested.connect(_on_rankup_requested)


func _set_gate(g: Dictionary) -> void:
	gate_rules.gate = g
	# TOUCH: GameBoard._update_action_buttons (private) — the buttons were
	# computed at the last awaiting_player_action; re-run with the new gate.
	if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
		board._update_action_buttons(tm.rules_engine.get_valid_actions(tm.game_state))


# --- Steps (hardcoded from docs/tutorial/05-battle-card.md) -------------------

func _define_steps() -> void:
	steps = [
		{"kind": "explain", "pos": "bottom", "spot": ["P2.Zone6"],
			"text": "Your opponent's monster is in [b]zone 6[/b]. That number is your limit: you may play battle cards of [b]rank 6 or lower[/b]. (8.2.1; Q70)"},
		{"kind": "explain", "pos": "top", "card": SUPER_X, "spot": ["hand:" + SUPER_X],
			"callouts": [
				{"text": "Rank 4", "at": Vector2(0.09, 0.065), "side": "left"},
				{"text": "Type: Battle", "at": Vector2(0.87, 0.045), "side": "right"},
				{"text": "Counter power 3000", "at": Vector2(0.86, 0.955), "side": "right"},
				{"text": "Traits", "at": Vector2(0.5, 0.945), "side": "left"},
				{"text": "Invasion icon 1", "at": Vector2(0.055, 0.945), "side": "left"},
				{"text": "Text", "at": Vector2(0.55, 0.65), "side": "right"},
			],
			"text": "Super-X is [b]rank 4[/b], so you can play it. It adds [b]3000[/b] counter power. (8.2.1, 2.7.1)"},
		{"kind": "explain", "pos": "top", "spot": ["P1.Zone1", "P1.CPDisplay"],
			"text": "You already have a Super-X in zone 1: 3000. The opponent's threat level is 6000. A second Super-X makes [b]6000[/b], and equal is enough to counter. (7.4.2, 7.4.3; Q88)"},
		{"kind": "action", "pos": "top", "spot": ["btn:play_battle", "hand:" + SUPER_X, "P1.Zone2", "btn:cancel"],
			"gate": {"action": CardEnums.ActionType.PLAY_BATTLE, "card": SUPER_X, "zone": 1},
			"hint": "Now you try: Play Battle → Super-X → zone 2 (or drag it there).",
			"text": "Play Super-X into [b]zone 2[/b], behind your monster. (10.5.2.1.2, 11.3.3; Q42, Q75)"},
		{"kind": "explain", "pos": "top", "spot": ["P1.CPDisplay"],
			"text": "Your counter power is now [b]6000[/b]. (7.4.2)"},
		{"kind": "action", "pos": "top", "spot": ["btn:end_main"],
			"gate": {"action": CardEnums.ActionType.PASS},
			"hint": "Now you try: press End Main.",
			"text": "Press [b]End Main[/b]. The counter phase comes next."},
		{"kind": "explain", "pos": "centre", "spot": ["P1.CPDisplay", "P2.RageDisplay"], "wait": "counter",
			"text": "[b]Counter![/b] 6000 counter power against 6000 threat. A counter is not optional: whenever you have enough, it happens. (7.4.3; Q88, Q92)"},
		{"kind": "explain", "pos": "bottom", "spot": ["P2.Zone5", "P2.MonsterInfo"], "wait": "countered",
			"text": "A monster countered in zone 6, 7 or 8 is pushed back to the zone behind, and their next rank comes out of their monster deck. (5.15.1.1, 5.15.1.2)"},
		{"kind": "explain", "pos": "centre", "spot": ["TurnTracker"], "wait": "opp_pass",
			"text": "Your opponent's turn: they end their main phase (a scripted move; no bot runs)."},
		{"kind": "explain", "pos": "centre", "spot": [], "final": true,
			"text": "[b]Lesson complete.[/b] Battle cards win the counter phase."},
	]


func _show_step(i: int) -> void:
	step_index = i
	var s: Dictionary = steps[i]
	waiting = s.has("wait") and not s.get("_done", false)
	var is_action: bool = s["kind"] == "action"
	_set_gate(s.get("gate", {}) if is_action else {})
	_lbl_counter.text = "Lesson %d of %d · %s" % [LESSON_NO, LESSON_COUNT, LESSON_NAME]
	_lbl_step.text = "Step %d/%d" % [i + 1, steps.size()]
	_lbl_body.text = s["text"]
	_lbl_hint.text = s.get("hint", "") if is_action else ("Watch the board…" if waiting else "")
	_lbl_hint.visible = not _lbl_hint.text.is_empty()
	_btn_next.visible = not is_action
	_btn_next.disabled = waiting
	_btn_next.text = "Continue" if s.get("final", false) else "Next  (A)"
	_btn_back.disabled = not _can_back()
	_show_card(s)
	if s.get("wait", "") == "opp_pass":
		_scripted_opponent_turn()
	print("[Proto156] step %d kind=%s" % [i + 1, s["kind"]])
	step_shown.emit(i)


func _can_back() -> bool:
	# hunterdurbin/godzilla-sim-issue-tracker#152 row 19: Back only through explain steps since the last action.
	return step_index - 1 > last_action_index and step_index > 0


func next_step() -> void:
	if finished or waiting or steps[step_index]["kind"] == "action":
		return
	if steps[step_index].get("final", false):
		finished = true
		print("[Proto156] lesson complete")
		return
	_show_step(step_index + 1)


func back_step() -> void:
	if _can_back():
		_show_step(step_index - 1)


func exit_lesson() -> void:
	print("[Proto156] exit pressed")
	get_tree().quit()


func _advance_from_action() -> void:
	last_action_index = step_index
	_show_step(step_index + 1)


# --- Engine signals (step completion + waits) ---------------------------------

func _on_battle_card_played(pid: int, card: Dictionary, zone_index: int) -> void:
	var s: Dictionary = steps[step_index] if step_index >= 0 else {}
	var g: Dictionary = s.get("gate", {})
	if s.get("kind", "") == "action" and int(g.get("action", -1)) == CardEnums.ActionType.PLAY_BATTLE \
			and pid == 0 and CardUtils.base_id(card) == g["card"] and zone_index == int(g["zone"]):
		_advance_from_action.call_deferred()


func _on_phase_started(phase: CardEnums.GamePhase) -> void:
	var s: Dictionary = steps[step_index] if step_index >= 0 else {}
	var g: Dictionary = s.get("gate", {})
	if phase == CardEnums.GamePhase.COUNTER and tm.game_state.current_player_id == 0 \
			and s.get("kind", "") == "action" and int(g.get("action", -1)) == CardEnums.ActionType.PASS:
		_advance_from_action.call_deferred()
	if phase == CardEnums.GamePhase.COUNTER and tm.game_state.current_player_id == 1:
		_finish_wait("opp_pass")


func _on_counter_succeeded(pid: int, _cp: int, _threat: int, _rage: int, _eff: int) -> void:
	if pid == 0:
		_finish_wait("counter")


func _on_monster_countered(pid: int, _old: Dictionary, _new: Dictionary) -> void:
	if pid == 1:
		_finish_wait("countered")


func _on_rankup_requested(pid: int, _monsters: Array, valid: Array, _prompt: String) -> void:
	if pid != 1:
		return
	_answer_rankup.call_deferred(int(valid[0]))


func _answer_rankup(index: int) -> void:
	# TOUCH: GameBoard.monster_deck_view_overlay (already opened by the
	# EffectUIRouter for the hotseat P2) + SignalPlayerInput.resolve_*.
	await get_tree().create_timer(0.5).timeout
	print("[Proto156] scripted opponent: rank-up pick %d" % index)
	board.monster_deck_view_overlay.cleanup_rankup()
	board.monster_deck_view_overlay.try_close()
	tm.player_input.resolve_monster_rankup(index)


func _finish_wait(kind: String) -> void:
	for s: Dictionary in steps:
		if s.get("wait", "") == kind:
			s["_done"] = true
	if step_index >= 0 and steps[step_index].get("wait", "") == kind:
		waiting = false
		_btn_next.disabled = false
		_lbl_hint.text = ""
		_lbl_hint.visible = false


## Scripted opponent: P2 acts only when the lesson asks (no bot exists in
## SOLO). The engine's awaiting_player_action is the only hook needed.
var _opp_should_pass: bool = false
func _scripted_opponent_turn() -> void:
	_opp_should_pass = true
	if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION and tm.game_state.current_player_id == 1:
		_opp_pass.call_deferred()


func _on_awaiting_action(_valid: Array) -> void:
	if tm.game_state.current_player_id == 1 and _opp_should_pass:
		_opp_pass.call_deferred()


func _opp_pass() -> void:
	if not _opp_should_pass:
		return
	_opp_should_pass = false
	await get_tree().create_timer(0.6).timeout
	print("[Proto156] scripted opponent: PASS")
	tm.submit_action(CardEnums.ActionType.PASS, {})


# --- Target resolution (lesson names → live Controls) -------------------------

func resolve_target(target: String) -> Control:
	if target.begins_with("P1.") or target.begins_with("P2."):
		var pb: Control = board.player1_board if target.begins_with("P1.") else board.player2_board
		return pb.get_node_or_null("LayoutContainer/" + target.substr(3)) as Control
	if target.begins_with("hand:"):
		var id := target.substr(5)
		for c: Control in board.player1_hand.managed_cards:
			if is_instance_valid(c) and "card_data" in c and CardUtils.base_id(c.card_data) == id:
				return c
		return null
	match target:
		"btn:play_battle": return board.btn_play_battle
		"btn:end_main": return board.btn_end_main
		"btn:cancel": return board.btn_cancel
		"TurnTracker": return board.find_child("TurnTracker", true, false) as Control
	return null


func _target_rects(names: Array) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for n: String in names:
		var c := resolve_target(n)
		if c and c.is_visible_in_tree():
			out.append((c.get_global_transform() * Rect2(Vector2.ZERO, c.size)).abs())
	return out


# --- Input gate -----------------------------------------------------------------

func _gate_input(event: InputEvent) -> void:
	if _dialog == null or finished:
		return
	var s: Dictionary = steps[step_index]
	var is_action: bool = s["kind"] == "action"
	# Pointer presses (mouse + touch).
	var press_pos := Vector2(-1, -1)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			return
		press_pos = event.position
	elif event is InputEventScreenTouch and event.pressed:
		press_pos = event.position
	if press_pos.x >= 0:
		if _dialog.get_global_rect().has_point(press_pos):
			return # dialog's own buttons
		if is_action and _point_allowed(press_pos):
			return
		_block("pointer @ %s" % press_pos)
		return
	# Keyboard / controller (pad_* actions injected by GamepadInput; raw
	# joypad events must pass so GamepadInput can translate them).
	if event is InputEventJoypadButton or event is InputEventJoypadMotion or event is InputEventMouseMotion:
		return
	if not event.is_pressed() or event.is_echo():
		if not is_action and (event is InputEventAction):
			get_viewport().set_input_as_handled()
		return
	if not is_action:
		# A injects pad_confirm AND a mirrored ui_accept twin (GamepadInput
		# UI_MIRROR): only the keyboard's ui_accept may count, or one press
		# advances two steps.
		if event.is_action_pressed("pad_confirm") or (event is InputEventKey and event.is_action_pressed("ui_accept")):
			get_viewport().set_input_as_handled()
			next_step()
		elif GamepadHelper.is_swallowed_cancel(event):
			get_viewport().set_input_as_handled()
		elif GamepadHelper.is_cancel_press(event):
			GamepadHelper.swallow_cancel_twins()
			get_viewport().set_input_as_handled()
			back_step()
		elif event.is_action_pressed("pad_inspect"):
			get_viewport().set_input_as_handled()
			_toggle_minimize()
		elif event is InputEventAction or event is InputEventKey:
			get_viewport().set_input_as_handled() # board inert during explain
		return
	# Action step: board navigation stays live; only activations are gated.
	if event.is_action_pressed("pad_confirm"):
		var ctrl := _nav_cursor_control()
		if ctrl == null or not _point_allowed((ctrl.get_global_transform() * Rect2(Vector2.ZERO, ctrl.size)).get_center()):
			_block("pad_confirm on %s" % board._nav._element)
	elif event.is_action_pressed("pad_end_main"):
		if int(s["gate"].get("action", -1)) != CardEnums.ActionType.PASS and not board.btn_confirm.visible:
			_block("pad_end_main")
	elif event.is_action_pressed("pad_play_card_rage") or event.is_action_pressed("pad_play_card_invasion"):
		_block("pad trigger play")


func _nav_cursor_control() -> Control:
	# TOUCH: GamepadBoardNav._element / _resolve_control (both private).
	var nav: Node = board._nav
	if nav == null or str(nav._element).is_empty():
		return null
	return nav._resolve_control(nav._element)


func _point_allowed(p: Vector2) -> bool:
	for r in _spot_rects:
		if r.grow(2).has_point(p):
			return true
	return false


func _block(what: String) -> void:
	get_viewport().set_input_as_handled()
	blocked_log.append(what)
	print("[Proto156] blocked %s" % what)
	pulse()


func pulse() -> void:
	pulse_count += 1
	if _pulse_tween and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_dialog.pivot_offset = _dialog.size * 0.5
	_dialog.scale = Vector2.ONE
	_pulse_tween = create_tween()
	_pulse_tween.tween_property(_dialog, "scale", Vector2(1.07, 1.07), 0.09)
	_pulse_tween.parallel().tween_property(_dialog, "modulate", Color(1.6, 1.3, 0.6), 0.09)
	_pulse_tween.tween_property(_dialog, "scale", Vector2.ONE, 0.18)
	_pulse_tween.parallel().tween_property(_dialog, "modulate", Color.WHITE, 0.25)
	if minimized:
		_toggle_minimize() # a blocked attempt re-opens the instructions


# --- UI -------------------------------------------------------------------------

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 50
	add_child(_layer)
	var gate := InputGate.new()
	gate.host = self
	add_child(gate) # after the board → its _input runs first

	_dim = ColorRect.new()
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = DIM_SHADER
	_dim.material = mat
	_layer.add_child(_dim)

	_glow = Control.new()
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	_glow.draw.connect(_draw_glow)
	_layer.add_child(_glow)

	_callouts = Control.new()
	_callouts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callouts.set_anchors_preset(Control.PRESET_FULL_RECT)
	_callouts.draw.connect(_draw_callout_lines)
	_layer.add_child(_callouts)

	_dialog = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.1, 0.14, 0.96)
	sb.border_color = Color(0.95, 0.75, 0.25)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	_dialog.add_theme_stylebox_override("panel", sb)
	_dialog.custom_minimum_size = Vector2(600, 0)
	_layer.add_child(_dialog)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_dialog.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	_lbl_counter = Label.new()
	_lbl_counter.add_theme_color_override("font_color", Color(0.95, 0.75, 0.25))
	head.add_child(_lbl_counter)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_lbl_step = Label.new()
	_lbl_step.modulate = Color(1, 1, 1, 0.6)
	head.add_child(_lbl_step)
	_btn_min = _mk_button("–", _toggle_minimize)
	head.add_child(_btn_min)
	_btn_exit = _mk_button("Exit", exit_lesson)
	head.add_child(_btn_exit)
	_body_box = VBoxContainer.new()
	v.add_child(_body_box)
	_lbl_body = RichTextLabel.new()
	_lbl_body.bbcode_enabled = true
	_lbl_body.fit_content = true
	_lbl_body.scroll_active = false
	_lbl_body.custom_minimum_size = Vector2(570, 0)
	_lbl_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_box.add_child(_lbl_body)
	_lbl_hint = Label.new()
	_lbl_hint.add_theme_color_override("font_color", Color(0.5, 0.9, 1.0))
	_body_box.add_child(_lbl_hint)
	_footer = HBoxContainer.new()
	v.add_child(_footer)
	_btn_back = _mk_button("Back  (B)", back_step)
	_footer.add_child(_btn_back)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_child(sp2)
	_btn_next = _mk_button("Next  (A)", next_step)
	_footer.add_child(_btn_next)


func _mk_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE # A/B are handled by the gate, no ui_accept twin
	b.pressed.connect(cb)
	return b


func _toggle_minimize() -> void:
	minimized = not minimized
	_body_box.visible = not minimized
	_footer.visible = not minimized
	_btn_min.text = "+" if minimized else "–"
	_dialog.reset_size()


func _show_card(s: Dictionary) -> void:
	for c in _callouts.get_children():
		c.queue_free()
	_big_card = null
	if not s.has("card"):
		_callouts.queue_redraw()
		return
	_big_card = CARD_SCENE.instantiate()
	_big_card.skip_effect_load = true
	_big_card.drag_enabled = false
	_big_card.hover_scale = 1.0
	_big_card.hover_lift = 0.0
	_big_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callouts.add_child(_big_card)
	_big_card.set_card_data_dict(CardData.get_card_by_id(s["card"]))
	for c in _big_card.find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callouts.queue_redraw()
	# Callout labels are created per frame in _layout_card (positions follow size).
	for co: Dictionary in s.get("callouts", []):
		var l := Label.new()
		l.text = co["text"]
		l.add_theme_color_override("font_color", Color(1, 0.9, 0.5))
		l.add_theme_font_size_override("font_size", 18)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0, 0, 0, 0.85)
		bg.border_color = Color(0.95, 0.75, 0.25)
		bg.set_border_width_all(1)
		bg.set_corner_radius_all(4)
		bg.set_content_margin_all(4)
		l.add_theme_stylebox_override("normal", bg)
		l.set_meta("callout", co)
		_big_card.add_sibling(l)


func _process(delta: float) -> void:
	if _dialog == null:
		return
	var vp := get_viewport().get_visible_rect().size
	# Spotlight rects are re-resolved every frame: hand fans, hover tweens and
	# zone reflows move the targets.
	var s: Dictionary = steps[step_index] if step_index >= 0 else {}
	_spot_rects = _target_rects(s.get("spot", []))
	var holes: Array[Rect2] = _spot_rects.duplicate()
	if _big_card:
		holes.clear() # the enlarged card is the spotlight
	var mat := _dim.material as ShaderMaterial
	var packed: Array = []
	for i in range(8):
		var r: Rect2 = holes[i].grow(6) if i < holes.size() else Rect2()
		packed.append(Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
	mat.set_shader_parameter("holes", packed)
	mat.set_shader_parameter("hole_count", mini(holes.size(), 8))
	mat.set_shader_parameter("screen_size", vp)
	mat.set_shader_parameter("dim_alpha", 0.72 if _big_card else 0.6)
	_glow_phase += delta
	_glow.queue_redraw()
	# Dialog position per step.
	_dialog.reset_size()
	var dsz := _dialog.size
	var y := 10.0
	match s.get("pos", "centre"):
		"centre": y = (vp.y - dsz.y) * 0.5
		"bottom": y = vp.y - dsz.y - 10.0
	if _big_card:
		y = 10.0 if s.get("pos") == "top" else y
	_dialog.position = Vector2((vp.x - dsz.x) * 0.5, y)
	if _big_card:
		_layout_card(vp)


func _layout_card(vp: Vector2) -> void:
	var sc := 2.1
	# Card.tscn scales around a centred pivot (hover tween) — zero it, or
	# the drawn card drifts away from where its rect says it is.
	_big_card.pivot_offset = Vector2.ZERO
	_big_card.scale = Vector2(sc, sc)
	var card_sz := _big_card.size * sc
	var top := _dialog.position.y + _dialog.size.y + 14.0
	if steps[step_index].get("pos", "top") != "top":
		top = 14.0
	_big_card.position = Vector2((vp.x - card_sz.x) * 0.5, top)
	var card_rect := (_big_card.get_global_transform() * Rect2(Vector2.ZERO, _big_card.size)).abs()
	# Stack labels per side by anchor y so they never overlap.
	var per_side := {"left": [], "right": []}
	for l in _callouts.get_children():
		if l.has_meta("callout"):
			per_side[(l.get_meta("callout") as Dictionary)["side"]].append(l)
	for side: String in per_side:
		var list: Array = per_side[side]
		list.sort_custom(func(a: Node, b: Node) -> bool:
			return (a.get_meta("callout")["at"] as Vector2).y < (b.get_meta("callout")["at"] as Vector2).y)
		var next_free := 0.0
		for l: Label in list:
			var co: Dictionary = l.get_meta("callout")
			var anchor: Vector2 = card_rect.position + card_rect.size * (co["at"] as Vector2)
			l.reset_size()
			var x: float = card_rect.position.x - l.size.x - 60.0 if side == "left" else card_rect.end.x + 60.0
			var yy: float = maxf(anchor.y - l.size.y * 0.5, next_free)
			l.position = Vector2(x, yy)
			next_free = yy + l.size.y + 8.0
			l.set_meta("anchor", anchor)
	_callouts.queue_redraw()


func _draw_callout_lines() -> void:
	for l in _callouts.get_children():
		if not l.has_meta("anchor"):
			continue
		var lbl := l as Label
		var anchor: Vector2 = l.get_meta("anchor")
		var from := Vector2(lbl.position.x + (lbl.size.x if lbl.position.x < anchor.x else 0.0), lbl.position.y + lbl.size.y * 0.5)
		_callouts.draw_line(from, anchor, Color(0.95, 0.75, 0.25), 2.0, true)
		_callouts.draw_circle(anchor, 5.0, Color(0.95, 0.75, 0.25))


func _draw_glow() -> void:
	if _big_card:
		return
	var a := 0.55 + 0.45 * sin(_glow_phase * 4.0)
	for r in _spot_rects:
		_glow.draw_rect(r.grow(6), Color(1.0, 0.8, 0.3, a), false, 3.0)
		_glow.draw_rect(r.grow(10), Color(1.0, 0.8, 0.3, a * 0.35), false, 4.0)
