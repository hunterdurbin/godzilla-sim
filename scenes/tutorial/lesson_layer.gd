class_name LessonLayer
extends CanvasLayer

## The lesson's presentation over the real GameBoard
## (hunterdurbin/godzilla-sim-issue-tracker#190;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 11, 18, 19, 21, 22 as
## amended; ADR 0009). A sibling CanvasLayer of the board (LessonScene puts
## it after the board, so its `_input` runs first); it never reaches into
## the board's input: the board's own IntentPolicy (LessonPolicy) refuses
## what a step does not name.
##
## - **Step dialog:** "Lesson N of M", the step counter, Exit, minimize,
##   the step's text, Back and Next (explain steps; an action step has a
##   hint line instead). Its position is the step's preference, moved off
##   the spotlights (LessonDialogPlacement).
## - **Dim and spotlight:** the board dimmed but for the step's named
##   elements (BoardTargets.rect_of, re-resolved every frame; an empty
##   Rect2 — a hidden element — lights nothing), which glow. A board
##   overlay open (a viewer, the zoom, a gallery prompt) lifts the dim.
## - **Card callouts:** a step's `card`, enlarged with labelled callouts
##   anchored per card frame (CardCalloutView, CardAnatomy).
## - **Refusal pulse** (maintainer decision 2026-12-11, option (a)): the
##   dialog pulses on the router's `intent_refused`, and during an action
##   step on a pointer press or pad A outside the step's targets
##   (LessonTargets; narrowed controls make no intent). One pulse per
##   gesture (PULSE_DEDUPE_MSEC); looking (zoom, viewers, log, tracker,
##   hand sort, chrome) never pulses: a press on a hand card waits for its
##   release, since a drag that ends in the hand only reorders it.
## - **Lesson complete** (the goal reached): replaces the dialog and the
##   end-game panel (EndGameController skips it in a lesson) with the goal
##   step's recap, Continue and Lessons.
## - **Controller** (row 22): on an explain step the layer is the top focus
##   context (the board's cursor sleeps): A = Next, B = Back, Y = minimize;
##   keyboard Enter = Next, Esc = Back. An action step pops the context, so
##   the normal board navigation plays the step. Pad A arrives twice
##   (`pad_confirm` + the mirrored `ui_accept`): only `pad_confirm` and a
##   real key count, and the dialog's buttons never take focus.

## Exit pressed on the dialog.
signal exit_requested
## Lesson complete: Continue (the next lesson) pressed.
signal continue_requested
## Lesson complete: Lessons (back to the lesson list) pressed.
signal lessons_requested
## The dialog pulsed (a refused or off-target attempt). Tests count it.
signal pulsed

## Two pulse requests closer than this are one gesture (a press and the
## refusal it causes, the touch and its emulated click).
const PULSE_DEDUPE_MSEC := 300
const DIALOG_WIDTH := 620.0
const MARGIN := 10.0
## Grown around a lit rect, for the hole, the glow and the press test.
const HOLE_GROW := 6.0
## The step texts' and the complete screen's font size.
const TEXT_SIZE := 18
const MAX_HOLES := 16
## A release this close to its press on a hand card is a click.
const CLICK_SLOP := 12.0
const GOLD := Color(0.95, 0.75, 0.25)
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

var runner: LessonRunner
var board: GameBoard
## Course position for the counter ("Lesson N of M"); 0 hides it.
var lesson_number: int = 0
var lesson_count: int = 0
## Lesson complete shows Continue (to the next lesson); false on the last
## lesson (hunterdurbin/godzilla-sim-issue-tracker#152 row 12).
var has_next: bool = true
var minimized: bool = false
var pulse_count: int = 0

var dialog: PanelContainer
var next_button: Button
var back_button: Button
var exit_button: Button
var minimize_button: Button
var complete_panel: PanelContainer
var continue_button: Button
var lessons_button: Button
var _counter_label: Label
var _step_label: Label
var _body: RichTextLabel
var _hint: Label
var _body_box: Control
var _footer: Control
var _back_glyph: Control
var _next_glyph: Control
var _recap: RichTextLabel
var _pulse_tween: Tween
var _last_pulse_msec: int = -100000
var _spot_rects: Array[Rect2] = []
var _glow_phase: float = 0.0
var _complete: bool = false
## Whether this layer holds a focus context (explain steps, the complete
## screen).
var _context: bool = false
## Where an off-target press on a hand card began (-INF: none).
var _hand_press_at := Vector2(-INF, -INF)
## The player's hand as it was drawn at the last press.
var _hand_rect := Rect2()
## The router refused a drag pickup since the last press.
var _drag_refused: bool = false
## The dialog collapsed itself while a board overlay is open.
var _overlay_collapsed: bool = false
## An answer prompt that opened on an explain step waits on the board's
## minimize chip (`_park_prompt`).
var _prompt_parked: bool = false

@onready var _dim: ColorRect = $Dim
@onready var _glow: Control = $Glow
@onready var _callouts: CardCalloutView = $Callouts


func _ready() -> void:
	_build_dialog()
	_build_complete_panel()
	_glow.draw.connect(_draw_glow)
	_callouts.clear()
	_hide_visuals()


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(self)


## Follow `the_runner`'s steps. Called once: the runner outlives restarts.
func bind_runner(the_runner: LessonRunner) -> void:
	runner = the_runner
	runner.step_changed.connect(_on_step_changed)
	runner.step_ready.connect(_on_step_ready)
	runner.completed.connect(_on_completed)
	runner.script_diverged.connect(_on_script_diverged)


## Light and gate `the_board` (a new one after every restart).
func bind_board(the_board: GameBoard) -> void:
	board = the_board
	board.input_router.intent_refused.connect(_on_intent_refused)
	_prompt_parked = false
	# The new board's pad navigation pushed its focus context as it mounted,
	# above ours: drop ours so the next step's `_set_context` pushes it back
	# on top (an explain step would otherwise leave the board's cursor live).
	GamepadHelper.pop_focus_context(self)
	_context = false


# --- Steps ---

func _on_step_changed(_index: int, step: LessonStep) -> void:
	_complete = false
	complete_panel.visible = false
	dialog.visible = true
	_refresh_dialog()
	if step.card.is_empty():
		_callouts.clear()
	else:
		var callouts: Array[String] = []
		callouts.assign(step.card.get("callouts", []))
		_callouts.show_card(str(step.card.get("card", "")), callouts)
	_set_context(step.is_explain())
	_refresh_board()


func _on_step_ready(_index: int, _step: LessonStep) -> void:
	_refresh_dialog()
	_refresh_board()


func _on_completed() -> void:
	_complete = true
	var step := runner.current_step()
	_recap.text = tr(step.text) if step != null else ""
	dialog.visible = false
	_callouts.clear()
	continue_button.visible = has_next
	var right := continue_button if has_next else lessons_button
	lessons_button.focus_neighbor_right = lessons_button.get_path_to(right)
	complete_panel.visible = true
	_set_context(true)
	_refresh_board()


func _on_script_diverged(reason: String) -> void:
	push_error("[LessonLayer] the lesson script no longer fits the game: %s" % reason)


func _refresh_dialog() -> void:
	var step := runner.current_step() if runner != null else null
	if step == null:
		return
	_counter_label.visible = lesson_number > 0
	_counter_label.text = tr("STR_LESSON_COUNTER_FMT").replace("{N}", str(lesson_number)).replace("{M}", str(lesson_count))
	_step_label.text = tr("STR_LESSON_STEP_FMT").replace("{N}", str(runner.current_index() + 1)).replace(
			"{M}", str(runner.step_count()))
	_body.text = tr(step.text)
	var hint := ""
	if step.is_action():
		hint = tr("STR_LESSON_HINT_ACTION")
	elif runner.is_waiting():
		hint = tr("STR_LESSON_HINT_WAITING")
	_hint.text = hint
	_hint.visible = not hint.is_empty()
	next_button.visible = step.is_explain()
	_next_glyph.visible = step.is_explain()
	_back_glyph.visible = step.is_explain()
	next_button.disabled = not runner.can_next()
	back_button.disabled = not runner.can_back()


## Re-ask the board's offers: the policy's answers follow the step.
func _refresh_board() -> void:
	if _board_alive():
		board.input_router.policy_answers_changed()


## Explain steps and the complete screen own the pad (the board's cursor
## sleeps); action steps hand it back to the board's navigation.
func _set_context(own: bool) -> void:
	if own == _context:
		if own:
			GamepadHelper.refocus()
		return
	_context = own
	if own:
		GamepadHelper.push_focus_context(self, _focus_target)
	else:
		GamepadHelper.pop_focus_context(self)


func _focus_target() -> Control:
	if not _complete:
		return null
	return continue_button if has_next else lessons_button


# --- Commands ---

func next() -> void:
	if runner != null and not _complete:
		runner.next()


func back() -> void:
	if runner != null and not _complete:
		runner.back()


func toggle_minimize() -> void:
	minimized = not minimized
	_body_box.visible = not minimized
	_footer.visible = not minimized
	minimize_button.text = "+" if minimized else "–"
	dialog.reset_size()


## The current step's card is shown enlarged with its callouts.
func shows_enlarged_card() -> bool:
	return _callouts.has_card()


## Pulse the step dialog (a refused or off-target attempt). A second
## request within PULSE_DEDUPE_MSEC is the same gesture and is dropped. A
## minimized dialog opens again: the player needs the instructions.
func pulse() -> void:
	if _complete or not dialog.visible:
		return
	var now := Time.get_ticks_msec()
	if now - _last_pulse_msec < PULSE_DEDUPE_MSEC:
		return
	_last_pulse_msec = now
	pulse_count += 1
	if minimized:
		toggle_minimize()
	if _pulse_tween and _pulse_tween.is_valid():
		_pulse_tween.kill()
	dialog.pivot_offset = dialog.size * 0.5
	dialog.scale = Vector2.ONE
	_pulse_tween = create_tween()
	_pulse_tween.tween_property(dialog, "scale", Vector2(1.06, 1.06), 0.09)
	_pulse_tween.parallel().tween_property(dialog, "modulate", Color(1.6, 1.3, 0.6), 0.09)
	_pulse_tween.tween_property(dialog, "scale", Vector2.ONE, 0.18)
	_pulse_tween.parallel().tween_property(dialog, "modulate", Color.WHITE, 0.25)
	pulsed.emit()


func _on_intent_refused(intent: BoardIntent) -> void:
	if intent.is_drag_pickup():
		# A refused pickup still drags to reorder the hand (hand sort is
		# looking): the release decides (`_on_pointer_release`).
		_drag_refused = true
		return
	pulse()


# --- Input ---

func _input(event: InputEvent) -> void:
	if runner == null or not _board_alive() or _complete:
		return
	var step := runner.current_step()
	if step == null:
		return
	var press := _pointer_point(event, true)
	if press.x > -INF:
		_hand_press_at = Vector2(-INF, -INF)
		_drag_refused = false
		# Taken at the press: a dragged card follows the pointer, so the
		# hand's rect at the release would contain the drop.
		_hand_rect = _own_hand_rect()
		if dialog.visible and dialog.get_global_rect().has_point(press):
			return # the dialog's own buttons
		if step.is_action() and _press_pulses(press):
			if _hand_rect.has_point(press):
				_hand_press_at = press # a click or a reorder drag: the release decides
			else:
				pulse()
		return
	var release := _pointer_point(event, false)
	if release.x > -INF:
		_on_pointer_release(release)
		return
	if event.is_echo() or not event.is_pressed():
		return
	if step.is_explain():
		_explain_key(event)
	elif event.is_action_pressed("pad_confirm"):
		var cursor: Control = board.nav.cursor_control()
		if cursor != null and cursor.is_visible_in_tree() \
				and _press_pulses(PlayerBoardScript.drawn_rect(cursor).abs().get_center()):
			pulse()


## Explain steps: A / Enter = Next, B / Esc = Back, Y = minimize, while the
## layer is the top focus context (a board modal above it keeps its keys).
func _explain_key(event: InputEvent) -> void:
	if not GamepadHelper.is_top_context(self):
		return
	if event.is_action_pressed("pad_confirm") or (event is InputEventKey and event.is_action_pressed("ui_accept")):
		get_viewport().set_input_as_handled()
		next()
	elif GamepadHelper.is_swallowed_cancel(event):
		get_viewport().set_input_as_handled()
	elif GamepadHelper.is_cancel_press(event):
		GamepadHelper.swallow_cancel_twins()
		get_viewport().set_input_as_handled()
		back()
	elif event.is_action_pressed("pad_inspect"):
		get_viewport().set_input_as_handled()
		toggle_minimize()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled() # A's mirrored twin


## The point of a left press or a touch, else Vector2(-INF, -INF).
## A press off the step's targets on one of the player's hand cards (or a
## refused drag pickup) pulses only once released: a click, or a drop
## outside the hand. A drag that ends in the hand reorders it (hand sort is
## looking, never a pulse).
func _on_pointer_release(at: Vector2) -> void:
	var pending := _hand_press_at.x > -INF or _drag_refused
	var clicked := _hand_press_at.x > -INF and at.distance_to(_hand_press_at) <= CLICK_SLOP
	_hand_press_at = Vector2(-INF, -INF)
	_drag_refused = false
	if pending and (clicked or not _hand_rect.has_point(at)):
		pulse()


func _own_hand_rect() -> Rect2:
	var hand := board.board_targets.rect_of("Player%dHand" % (Lesson.HUMAN_SEAT + 1))
	return hand.grow(HOLE_GROW) if hand.has_area() else Rect2()


## The point of a left press (`pressed`) or release, or a touch's, else
## Vector2(-INF, -INF).
static func _pointer_point(event: InputEvent, pressed: bool) -> Vector2:
	var mouse := event as InputEventMouseButton
	if mouse != null and mouse.pressed == pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
		return mouse.position
	var touch := event as InputEventScreenTouch
	if touch != null and touch.pressed == pressed:
		return touch.position
	return Vector2(-INF, -INF)


## True when a press at `point` during the action step is off its targets
## and is not looking: the dialog pulses (the hunterdurbin/godzilla-sim-issue-tracker#190 decision).
func _press_pulses(point: Vector2) -> bool:
	if not GamepadHelper.is_top_context(board) or board.nav.any_overlay_open():
		return false # a modal or viewer has the press
	var targets := board.board_targets
	var names := LessonTargets.step_targets(runner.current_step(), _spot_names())
	names.append_array(LessonTargets.LOOKING)
	for target_name in names:
		var rect := targets.rect_of(target_name)
		if rect.has_area() and rect.grow(HOLE_GROW).has_point(point):
			return false
	for id in LessonTargets.CHROME_IDS:
		var chrome := targets.ui_button(id)
		if chrome != null and chrome.is_visible_in_tree() \
				and PlayerBoardScript.drawn_rect(chrome).abs().has_point(point):
			return false
	# A zone or strategy slot holding cards opens its stack (looking).
	for seat: String in ["P1", "P2"]:
		for run_name in ["%s.Zone1…%s.Zone8" % [seat, seat], "%s.Strategy1…%s.Strategy3" % [seat, seat]]:
			for slot in targets.controls_of(run_name):
				if slot.has_method("get_card") and slot.get_card() != null and slot.is_visible_in_tree() \
						and PlayerBoardScript.drawn_rect(slot).abs().has_point(point):
					return false
	return true


## An answer prompt (a rank-up pick, a deck search, …) that opens on an
## explain step waits on the board's minimize chip, so the step's text and
## the board it narrates stay readable, and comes back when the action step
## that answers it is reached (Lesson 07: the counter is narrated, then the
## rank-up is picked). A chip opened on an explain step is parked again.
func _park_prompt(step: LessonStep) -> void:
	if step.is_explain():
		if not _complete and board.look.park_answer_prompt():
			_prompt_parked = true
	elif _prompt_parked:
		_prompt_parked = false
		board.look.unpark_answer_prompt()


# --- Drawing (every frame: hand fans, hover tweens and reflows move targets) ---

func _process(delta: float) -> void:
	if runner == null or not _board_alive() or runner.current_step() == null:
		_hide_visuals()
		return
	var view := get_viewport().get_visible_rect()
	var step := runner.current_step()
	_park_prompt(step)
	_spot_rects.clear()
	if not _complete:
		for target_name in _spot_names():
			var rect := board.board_targets.rect_of(target_name)
			if rect.has_area():
				_spot_rects.append(rect.grow(HOLE_GROW))
	var holes: Array[Rect2] = _spot_rects.duplicate()
	if step.is_action():
		# The open prompt is part of the step: never dimmed.
		for prompt_name in ["ActionPrompt", "ChoicePanel"]:
			var prompt_control := board.board_targets.control_of(prompt_name)
			if prompt_control != null and prompt_control.is_visible_in_tree():
				holes.append(PlayerBoardScript.drawn_rect(prompt_control).abs().grow(HOLE_GROW))
	var card_step := _callouts.has_card()
	if card_step:
		holes.clear()
		_spot_rects.clear()
	var overlay_open := board.nav.any_overlay_open()
	_dim.visible = not overlay_open
	# A board overlay (a viewer, the zoom, a gallery prompt) is drawn below
	# this layer: the dialog shrinks to its header so it covers little of it.
	if overlay_open and not minimized and not _complete:
		toggle_minimize()
		_overlay_collapsed = true
	elif not overlay_open and _overlay_collapsed:
		_overlay_collapsed = false
		if minimized:
			toggle_minimize()
	_glow.visible = _dim.visible
	var mat := _dim.material as ShaderMaterial
	var packed: Array[Vector4] = []
	for i in range(MAX_HOLES):
		var r: Rect2 = holes[i] if i < holes.size() else Rect2()
		packed.append(Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
	mat.set_shader_parameter("holes", packed)
	mat.set_shader_parameter("hole_count", mini(holes.size(), MAX_HOLES))
	mat.set_shader_parameter("screen_size", view.size)
	mat.set_shader_parameter("dim_alpha", 0.75 if card_step or _complete else 0.58)
	_glow_phase += delta
	_glow.queue_redraw()
	if _complete:
		_layout_complete(view)
		return
	# The dialog stays off the lit elements and the open prompt alike.
	_layout_dialog(view, step, card_step, holes)


func _layout_dialog(view: Rect2, step: LessonStep, card_step: bool, avoid: Array[Rect2]) -> void:
	var width := minf(DIALOG_WIDTH, view.size.x - 2.0 * MARGIN)
	dialog.custom_minimum_size = Vector2(width, 0)
	_body.custom_minimum_size = Vector2(width - 32.0, 0)
	dialog.reset_size()
	var placed := LessonDialogPlacement.place(step.dialog, dialog.size, view, avoid, MARGIN)
	dialog.position = placed.position
	if not card_step:
		return
	# The enlarged card fills the larger band the dialog leaves free.
	var above := placed.position.y - view.position.y
	var below := view.end.y - placed.end.y
	var band := Rect2(view.position.x, placed.end.y, view.size.x, below) if below >= above \
			else Rect2(view.position.x, view.position.y, view.size.x, above)
	band = band.grow(-2.0 * MARGIN)
	var height := minf(band.size.y, view.size.y * 0.62)
	var shown := _callouts.shown_size(height)
	if shown.x > band.size.x * 0.5:
		shown *= band.size.x * 0.5 / shown.x
	var card_rect := Rect2(band.position + (band.size - shown) * 0.5, shown)
	_callouts.layout(card_rect)


func _layout_complete(view: Rect2) -> void:
	var width := minf(DIALOG_WIDTH, view.size.x - 2.0 * MARGIN)
	complete_panel.custom_minimum_size = Vector2(width, 0)
	_recap.custom_minimum_size = Vector2(width - 32.0, 0)
	complete_panel.reset_size()
	complete_panel.position = view.position + (view.size - complete_panel.size) * 0.5


## The names lit now: the step's spotlight, or `spotlight_after` once its
## wait is met (the scripts' A → B).
func _spot_names() -> Array[String]:
	var step := runner.current_step()
	if step == null:
		return [] as Array[String]
	if step.wait != null and not step.spotlight_after.is_empty() and not runner.is_waiting():
		return step.spotlight_after
	return step.spotlight


func _draw_glow() -> void:
	var a := 0.55 + 0.45 * sin(_glow_phase * 4.0)
	for r in _spot_rects:
		_glow.draw_rect(r, Color(GOLD, a), false, 3.0)
		_glow.draw_rect(r.grow(4.0), Color(GOLD, a * 0.35), false, 4.0)


func _hide_visuals() -> void:
	if _dim == null:
		return
	_dim.visible = false
	_glow.visible = false
	if dialog:
		dialog.visible = false
	if complete_panel:
		complete_panel.visible = false


func _board_alive() -> bool:
	return board != null and is_instance_valid(board) and board.is_inside_tree()


# --- UI ---


func _build_dialog() -> void:
	dialog = _panel("Dialog")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	dialog.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	_counter_label = Label.new()
	_counter_label.add_theme_color_override("font_color", GOLD)
	head.add_child(_counter_label)
	head.add_child(_spacer())
	_step_label = Label.new()
	_step_label.modulate = Color(1, 1, 1, 0.65)
	head.add_child(_step_label)
	minimize_button = _button("–", toggle_minimize)
	minimize_button.name = "Minimize"
	head.add_child(minimize_button)
	exit_button = _button("STR_LESSON_EXIT", func() -> void: exit_requested.emit())
	exit_button.name = "Exit"
	head.add_child(exit_button)
	_body_box = VBoxContainer.new()
	v.add_child(_body_box)
	_body = _rich_text()
	_body_box.add_child(_body)
	_embolden(_body)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_color_override("font_color", Color(0.55, 0.9, 1.0))
	_body_box.add_child(_hint)
	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override("separation", 6)
	v.add_child(_footer)
	_back_glyph = _glyph(&"pad_cancel")
	_footer.add_child(_back_glyph)
	back_button = _button("STR_LESSON_BACK", back)
	back_button.name = "Back"
	_footer.add_child(back_button)
	_footer.add_child(_spacer())
	_next_glyph = _glyph(&"pad_confirm")
	_footer.add_child(_next_glyph)
	next_button = _button("STR_LESSON_NEXT", next)
	next_button.name = "Next"
	_footer.add_child(next_button)
	add_child(dialog)


func _build_complete_panel() -> void:
	complete_panel = _panel("CompletePanel")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	complete_panel.add_child(v)
	var title := Label.new()
	title.text = "STR_LESSON_COMPLETE" # auto-translated: follows a locale change
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", GOLD)
	v.add_child(title)
	_recap = _rich_text()
	v.add_child(_recap)
	_embolden(_recap)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	lessons_button = _button("STR_LESSON_LESSONS", func() -> void: lessons_requested.emit())
	lessons_button.name = "Lessons"
	continue_button = _button("STR_LESSON_CONTINUE", func() -> void: continue_requested.emit())
	continue_button.name = "Continue"
	for b: Button in [lessons_button, continue_button]:
		# The complete screen is a focus context: the pad walks its buttons.
		b.focus_mode = Control.FOCUS_ALL
		b.custom_minimum_size = Vector2(150, 44)
		row.add_child(b)
	lessons_button.focus_neighbor_right = lessons_button.get_path_to(continue_button)
	continue_button.focus_neighbor_left = continue_button.get_path_to(lessons_button)
	add_child(complete_panel)


## A step text's label: every style it can use at TEXT_SIZE (a style with no
## size of its own takes the theme's).
func _rich_text() -> RichTextLabel:
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.scroll_active = false
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for style: String in ["normal", "bold", "italics", "bold_italics"]:
		text.add_theme_font_size_override(style + "_font_size", TEXT_SIZE)
	return text


## The theme ships one regular face: the step texts' [b] emphasis needs an
## emboldened variation of it, or it renders as plain text.
func _embolden(text: RichTextLabel) -> void:
	text.add_theme_font_override("bold_font", UiFont.emboldened(text.get_theme_font("normal_font"), 0.9))


func _panel(panel_name: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = panel_name
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.13, 0.97)
	sb.border_color = GOLD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 8
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	return panel


## A dialog button: never focusable (A is the layer's; a focused button
## would take the mirrored ui_accept twin as a second press).
func _button(text: String, on_pressed: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 36)
	b.pressed.connect(on_pressed)
	return b


## A button's pad glyph, in a box the dialog hides when the pad button
## does something else (an action step: the board has A and B).
func _glyph(action: StringName) -> Control:
	var box := CenterContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glyph := ControllerGlyph.new()
	glyph.action = action
	glyph.custom_minimum_size = Vector2(28, 28)
	box.add_child(glyph)
	return box


static func _spacer() -> Control:
	var s := Control.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s
