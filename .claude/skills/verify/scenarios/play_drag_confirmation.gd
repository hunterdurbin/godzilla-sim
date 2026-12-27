extends RefCounted
## A hand card dragged at the player's own "Draw 1 card(s)" step of a Solo v
## Bot game (PlayDrag, hunterdurbin/godzilla-sim-issue-tracker#367), with real
## mouse events: nothing lights, the drop on the rage display plays nothing,
## and a click on the Draw button still draws and moves the turn on. Shots:
## `draw_held` (the card over the rage display), `draw_after` (dropped) and
## `draw_answered`. Read the RESULT line.
##
## Run: HEADFUL_FOCUS=1 SCENARIO_BOT=1 .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/play_drag_confirmation.gd <shots_dir>

const DRAW := "Draw"

var _v: Node
var _failed: Array[String] = []


func run(v: Node) -> void:
	_v = v
	# A window that loses focus mid-drag never gets the release, so that run
	# proves nothing: rerun it.
	v.get_window().focus_exited.connect(func() -> void: v.note("window lost focus: rerun on a FAIL"))
	var board: Node = v.board
	NetworkManager.local_player_id = 0 # As the menus set it
	for setting: String in board.turn_tracker.player_settings[0]:
		board.turn_tracker.player_settings[0][setting] = false
	if not await _until_draw_step():
		v.note("RESULT FAIL fixture: the Draw step never showed")
		return
	await v.wait(1.5) # The turn announcement leaves

	var hand: CardManager = board.hand_for(0)
	var card: Control = null
	for held: Control in hand.managed_cards:
		if held.card_data["card_type"] == CardEnums.CardType.MONSTER:
			card = held
	if card == null:
		v.note("RESULT FAIL fixture: no monster card in the opening hand; try another SCENARIO_SEED")
		return
	var card_id: String = card.card_data["id"]
	var cards: int = v.gs.players[0].hand.size()
	var from: Vector2 = card.get_global_transform() * (card.size * Vector2(0.12, 0.2))
	var to: Vector2 = board.board_for(0).rage_display.get_global_rect().get_center()
	await _move(from - Vector2(6, 0), from, false)
	await v.wait(0.4) # The hover lift settles
	await _button(from, true)
	for step in range(1, 9):
		await _move(from.lerp(to, (step - 1) / 8.0), from.lerp(to, step / 8.0), true)
	await v.wait(0.4)
	_check(card.is_dragging, "the card is not being dragged")
	_check(board.play_drag.current == null, "a play drag started")
	v.shot("draw_held")
	await _button(to, false)
	await v.wait(1.0)
	_check(v.gs.players[0].hand.any(func(c: Dictionary) -> bool: return c["id"] == card_id),
			"the drop played the card")
	_check(not card.is_dragging and card.global_position.y > board.board_for(0).get_global_rect().end.y,
			"the dropped card is not back in the hand fan (at %s)" % card.global_position)
	_check(not board.action_pending, "the drop left an action pending")
	_check(not board.btn_confirm.disabled, "the Draw button is locked after the drop")
	v.shot("draw_after")

	var draw: Vector2 = board.btn_confirm.get_global_rect().get_center()
	await _move(to, draw, false)
	await _button(draw, true)
	await _button(draw, false)
	await v.wait(1.5)
	_check(v.gs.players[0].hand.size() == cards + 1, "a click on the Draw button drew no card")
	v.shot("draw_answered")
	v.note("RESULT %s %s" % ["PASS" if _failed.is_empty() else "FAIL", "; ".join(_failed)])


func _until_draw_step() -> bool:
	for i in range(600):
		if _v.board.awaiting_confirmation:
			if _v.gs.current_player_id == 0 and _v.board.btn_confirm.text.begins_with(DRAW):
				return true
			_v.board.btn_confirm.pressed.emit()
		elif _v.board._first_player.choosing:
			_v.board._first_player._on_chosen(true)
		await _v.wait(0.1)
	return false


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed.append(what)


func _move(from: Vector2, to: Vector2, held: bool) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = _screen(to)
	ev.global_position = ev.position
	ev.relative = _screen(to) - _screen(from)
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(ev)
	await _v.wait(0.03)


func _button(at: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.position = _screen(at)
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	await _v.wait(0.05)


## A canvas point in the window coordinates Input.parse_input_event takes.
func _screen(canvas_pos: Vector2) -> Vector2:
	return _v.get_viewport().get_final_transform() * canvas_pos
