extends RefCounted
## The choice prompt (ChoiceAsk, a BoardAsks ask;
## hunterdurbin/godzilla-sim-issue-tracker#259) on the real board, seat 0's
## main phase, three options (the first and last with a card behind them):
##   A  the choice panel shows the header and three buttons (card thumbs on
##      the first and last), the action buttons hide; a mouse click on the
##      second answers 1, the panel goes and the action buttons come back;
##   B  a policy refusing option 1: its button is disabled and a click on it
##      answers nothing; Esc is ignored (mandatory); a click on the third
##      answers 2;
##   C  the controller: the cursor lands on choice_0, the panel's Select
##      hint names the board, down moves to choice_1 and A answers 1.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/choice.gd <shots>
## (SCENARIO_MOBILE=1 for the mobile layout's panel).

const CARD := "EBP01-016"
const OPTIONS: Array[String] = ["Option one", "Option two", "Option three"]


## Refuses the choice's answer `option`; allows everything else.
class RefuseOption:
	extends IntentPolicy

	var option := -1

	func allows(intent: BoardIntent) -> bool:
		return not (intent.prompt == &"choice" and int(intent.value) == option)


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	await _until_main(v, 0)
	var asks: BoardAsks = v.board.asks
	var sel: SelectionController = v.board.selection
	var mobile: bool = v.board.mobile.is_mobile_layout
	v.note("mobile=%s" % mobile)

	# --- A: mouse ---
	var answers: Array[int] = []
	_ask(v, answers, "Choose an option")
	await v.wait(0.6)
	var panel: ChoicePanel = sel.choice_panel()
	if panel == null:
		v.note("FAIL no choice panel")
		return
	var header: Label = panel.get_node("ChoiceInner/ChoiceHeader")
	var thumbs: Array[bool] = []
	for btn in panel.buttons:
		thumbs.append(btn.icon != null)
	v.note("A open=%s view=%s options=%s header='%s' thumbs=%s action_panel=%s prompt_row=%s tracker_collapsed=%s rect=%s" % [
		asks.is_open(ChoiceAsk.KIND), asks.view, asks.view.options, header.text, thumbs,
		v.board.action_panel.visible, v.board.action_prompt_panel.visible, v.board.turn_tracker.is_collapsed(),
		panel.get_global_rect()])
	v.shot("a1_choice_panel")
	if panel.buttons.size() != 3 or thumbs != [true, false, true] or header.text != "Choose an option" \
			or asks.view.offered != [0, 1, 2] or not asks.view.mandatory:
		v.note("FAIL the panel does not show the three options as asked")
		return
	_click(v, panel.buttons[1].get_global_rect().get_center())
	await v.wait(0.5)
	v.note("A answered %s open=%s panel=%s action_panel=%s" % [
		answers, asks.is_open(), sel.choice_panel(), v.board.action_panel.visible])
	v.shot("a2_answered")
	if answers != [1] or asks.is_open() or sel.choice_panel() != null:
		v.note("FAIL the click on the second option did not answer 1")
		return

	# --- B: a policy-refused option, Esc ignored ---
	var policy := RefuseOption.new()
	policy.option = 1
	v.board.input_router.policy = policy
	_ask(v, answers, "Choose an option (two is refused)")
	await v.wait(0.6)
	panel = sel.choice_panel()
	var disabled: Array[bool] = []
	for btn in panel.buttons:
		disabled.append(btn.disabled)
	v.note("B offered=%s disabled=%s" % [asks.view.offered, disabled])
	v.shot("b1_option_refused")
	_click(v, panel.buttons[1].get_global_rect().get_center())
	await v.wait(0.4)
	_key(v, KEY_ESCAPE)
	await v.wait(0.4)
	v.note("B after click + Esc: answered %s open=%s" % [answers, asks.is_open(ChoiceAsk.KIND)])
	v.shot("b2_still_open")
	if asks.view.offered != [0, 2] or disabled != [false, true, false] or answers.size() != 1 \
			or not asks.is_open(ChoiceAsk.KIND):
		v.note("FAIL the refused option was offered or answered, or Esc closed the choice")
		return
	_click(v, sel.choice_panel().buttons[2].get_global_rect().get_center())
	await v.wait(0.5)
	v.note("B answered %s open=%s" % [answers, asks.is_open()])
	v.board.input_router.policy = null
	if answers != [1, 2] or asks.is_open():
		v.note("FAIL the click on the third option did not answer 2")
		return

	# --- C: controller ---
	_ask(v, answers, "Choose an option")
	await v.wait(0.3)
	await _pad(v, JOY_BUTTON_DPAD_LEFT) # wakes the pad
	await v.wait(0.4)
	var nav: Node = v.board.get_node("GamepadBoardNav")
	panel = sel.choice_panel()
	var hint := _hint_text(panel.hint_row)
	v.note("C cursor=%s mode=%s hint='%s' (board='%s')" % [
		nav._element, nav._mode, hint, v.board.tr("STR_GB_HINT_BOARD")])
	v.shot("c1_pad_landing")
	if nav._element == "choice_0":
		await _pad(v, JOY_BUTTON_DPAD_DOWN)
		await v.wait(0.3)
	v.note("C cursor after down=%s" % nav._element)
	v.shot("c2_pad_on_second")
	await _pad(v, JOY_BUTTON_A)
	await v.wait(0.5)
	v.note("C answered %s open=%s" % [answers, asks.is_open()])
	v.shot("c3_pad_answered")
	if nav._mode != "none" or answers != [1, 2, 1] or asks.is_open():
		v.note("FAIL the pad did not land on the choice and answer option 1")
		return
	if not mobile and hint != v.board.tr("STR_GB_HINT_BOARD"):
		v.note("FAIL the Select hint row did not name the board")
		return


## Asks seat 0 to choose one of OPTIONS (the first and last with CARD behind
## them; not awaited).
func _ask(v: Node, answers: Array[int], prompt: String) -> void:
	var eh: EffectHandler = v.h
	eh.choice_card_ids = [CARD, "", CARD] as Array[String]
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		var chosen: int = await v.tm.player_input.choose_option(0, OPTIONS, prompt)
		answers.append(chosen)
		eh.choice_card_ids = [] as Array[String]
	ask.call()


func _hint_text(row: OverlayHintRow) -> String:
	if row == null or not row.visible:
		return ""
	for child in row.get_children():
		if child is Label:
			return (child as Label).text
	return ""


func _until_main(v: Node, seat: int) -> void:
	for _i in range(160):
		if v.gs.current_player_id == seat and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			return
		v.close_overlays()
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		await v.wait(0.25)


func _click(v: Node, point: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = point
		ev.global_position = point
		v.get_viewport().push_input(ev, true)


func _key(v: Node, key: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = key
		ev.physical_keycode = key
		ev.pressed = pressed
		v.get_viewport().push_input(ev, true)


func _pad(v: Node, button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await v.wait(0.12)
