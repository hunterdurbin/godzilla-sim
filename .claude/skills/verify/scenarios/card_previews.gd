extends RefCounted
## The prompt's mini previews and the choice panel
## (hunterdurbin/godzilla-sim-issue-tracker#368) on the real board, seat 0's
## main phase:
##   a  a prompt with its effect source and the card being placed;
##   b  a pending effect hovered in the stack: it joins the row, last;
##   c  the prompt gone: the pending effect stands alone, in the same place;
##   d  a choice between two pending effects: the panel, the first option's
##      card in the pending-effect preview (the mouse on option two: e);
##   f  the stack empty: the preview goes;
##   g  a choice between cards on no stack: the first one's card previewed,
##      the mouse on option two shows the second's (h);
##   i  answered: panel and previews gone, the action buttons back.
## Head-to-head and mobile: the previews sit 6 above the prompt panel; at an
## All Together table above the standings. Read the `RESULT` line, look at
## the shots; at one SCENARIO_SEED two runs draw the same pictures.
## Run: SCENARIO_SEED=7 [SCENARIO_SEATS=4 | SCENARIO_MOBILE=1] \
##   .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/card_previews.gd <shots>

const SOURCE := "EBP01-016"
const PLACED := "EBP01-044"
const PENDING: Array[String] = ["EBP01-050", "EBP01-048"]

var _v: Node
var _bad: PackedStringArray = []


func run(v: Node) -> void:
	_v = v
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	if not await _until_main(0):
		v.note("FAIL seat 0 never reached its main phase")
		return
	if v.gs.seat_count() > 2:
		for seat in range(v.gs.seat_count()):
			v.gs.players[seat].counter_points = [9, 3, 7, 0][seat]
		v.board.turn_tracker.refresh_table()
	await v.wait(0.4)

	# --- The previews ---
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		await v.tm.player_input.choose_hand_discards(0, 1, v.gs.players[0].hand.size())
	ask.call()
	await v.wait(0.4)
	v.board.asks.ctx.show_previews(SOURCE, PLACED)
	await _look("a_source_and_placed", [SOURCE, PLACED])
	v.board.effect_stack.show_stack(_rows())
	await v.wait(0.2)
	v.board.effect_stack.nav_row_hover(0).mouse_entered.emit()
	await _look("b_pending_joins", [SOURCE, PLACED, PENDING[0]])
	v.board.asks.ctx.clear_previews()
	await _look("c_pending_alone", [PENDING[0]])
	v.tm.player_input.resolve_hand_discard(0, [0] as Array[int])
	await v.wait(0.6)
	v.close_overlays()

	# --- The choice panel ---
	var answers: Array[int] = []
	_choose(answers, PENDING)
	await _look("d_choice_pending", [PENDING[0]])
	_hover_option(1)
	await _look("e_choice_pending_hover", [PENDING[1]])
	_press_option(1)
	await v.wait(0.4)
	v.board.effect_stack.show_stack([])
	await _look("f_stack_empty", [])
	_choose(answers, [SOURCE, PLACED])
	await _look("g_choice", [SOURCE])
	_hover_option(1)
	await _look("h_choice_hover", [PLACED])
	_press_option(0)
	await _look("i_answered", [])
	if answers != [1, 0]:
		_bad.append("answers %s" % [answers])
	if not v.board.action_panel.get_node_or_null("Row1") or not v.board.action_panel.get_node("Row1").visible:
		_bad.append("action buttons still hidden")
	v.note("RESULT %s" % ("previews ok" if _bad.is_empty() else "WRONG " + "; ".join(_bad)))
	if not _bad.is_empty():
		v.note("FAIL see RESULT")


## Two pending effects of seat 0, both of its monster.
func _rows() -> Array:
	var rows: Array = []
	for id in PENDING:
		rows.append({"player_id": 0, "base_id": id, "label": "Effect of %s" % id, "status": "",
				"location": {"player_id": 0, "kind": "monster", "index": -1}})
	return rows


## A choice of seat 0 with `cards` behind its options (not awaited).
func _choose(answers: Array[int], cards: Array[String]) -> void:
	var eh: EffectHandler = _v.h
	eh.choice_card_ids = cards.duplicate()
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		answers.append(await _v.tm.player_input.choose_option(0,
				["Option one", "Option two"] as Array[String], "Choose an option"))
		eh.choice_card_ids = [] as Array[String]
	ask.call()


func _option(index: int) -> Button:
	var panel: Control = _v.board.board_targets.control_of("ChoicePanel")
	return panel.find_children("*", "Button", true, false)[index]


func _hover_option(index: int) -> void:
	_option(index).mouse_entered.emit()


func _press_option(index: int) -> void:
	_option(index).pressed.emit()


## Shoots the board once settled and checks the previews on it: `cards`,
## left to right, in their place.
func _look(label: String, cards: Array) -> void:
	await _v.wait(0.6)
	RenderingServer.force_draw() # a window macOS treats as hidden stops drawing
	_v.shot(label)
	var ids: Array = []
	var place := Rect2()
	var captions := [TranslationServer.translate("STR_GB_EFFECT_SOURCE"),
			TranslationServer.translate("STR_GB_PENDING_EFFECT")]
	var captioned: PackedStringArray = []
	for box: Node in _v.board.find_children("*", "HBoxContainer", true, false):
		if box.name != "PromptPreviews" and not box.has_meta("stack_hover_box"):
			continue
		if box.is_queued_for_deletion() or not (box as Control).is_visible_in_tree():
			continue
		place = (box as Control).get_global_rect()
		for card in box.get_children():
			ids.append(str(card.card_data["id"]))
			for child in card.get_children():
				if child is Label and child.text in captions:
					captioned.append(child.text)
	var panel: Control = _v.board.board_targets.control_of("ChoicePanel")
	_v.note("%s previews=%s captions=%s rect=%s panel=%s" % [label, ids, captioned, place,
			panel.get_global_rect() if panel else Rect2()])
	if ids != cards:
		_bad.append("%s shows %s, not %s" % [label, ids, cards])
	if cards.is_empty():
		return
	var at: AllTogetherLayout = _v.board.all_together_layout
	var bottom: float = at.preview_bottom() if at.has_preview_room() \
			else _v.board.action_prompt_panel.get_global_rect().position.y - 6.0
	if absf(place.end.y - bottom) > 0.5:
		_bad.append("%s bottom at %s, not %s" % [label, place.end.y, bottom])


## Passes the turns before `seat`'s main phase, a counter tie on the way
## answered with the first opponent offered (at_chrome_overlaps.gd's).
func _until_main(seat: int) -> bool:
	var asks: BoardAsks = _v.board.asks
	for _i in range(160):
		if _v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			if _v.gs.current_player_id == seat:
				return true
			_v.board.btn_end_main.pressed.emit()
		_v.answer_turn_prompts()
		if asks.is_open(&"opponent_choice") and not asks.view.offered.is_empty():
			_v.board.input_router.ask_gesture(BoardGesture.board(asks.view.offered[0], &"verify"))
		await _v.wait(0.25)
	return false
