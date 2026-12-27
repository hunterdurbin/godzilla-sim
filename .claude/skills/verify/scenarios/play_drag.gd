extends RefCounted
## Dragging a hand card to play it (PlayDrag,
## hunterdurbin/godzilla-sim-issue-tracker#367) with real mouse events on the
## real board: a legal drop on a zone, a drop the rules do not allow (the
## rage display, for a battle card), a drop outside every target, and a drag
## while an ask (a zone target prompt) is open. Shots: each held over its
## target, and after. Read the RESULT line.
##
## Run: HEADFUL_FOCUS=1 .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/play_drag.gd <shots_dir>
## (without HEADFUL_FOCUS a covered window stops drawing on macOS, and every
## shot comes out the same).

const BATTLE := "ESD01-008"

var _v: Node
var _failed: Array[String] = []


func run(v: Node) -> void:
	_v = v
	# A window that loses focus mid-drag never gets the release, so that run
	# proves nothing: rerun it.
	v.get_window().focus_exited.connect(func() -> void: v.note("window lost focus: rerun on a FAIL"))
	v.ed.set_monster_zone(1, 5) # A rank-2 battle card is playable
	var card_id: String = await _stage()
	var pboard: Control = v.board.board_for(0)
	var rage: Vector2 = pboard.rage_display.get_global_rect().get_center()

	await _drag(card_id, rage, "illegal")
	_check(_in_hand(card_id), "a battle card dropped on the rage display was played")

	await _drag(card_id, Vector2(150, 640), "outside")
	_check(_in_hand(card_id), "a card dropped outside every target was played")

	var zones: Array[int] = v.board.action_offers.battle_zones(0, card_id)
	_check(not zones.is_empty(), "fixture: no zone for the battle card")
	var slot: Slot = pboard.zone_slots[zones[0]]
	var center: Vector2 = slot.get_global_rect().get_center()

	# An ask open: the card can be moved, but nothing lights or plays.
	var answer: Array[int] = [-2]
	var targets: Array[int] = [2, 4]
	var ask := func() -> void:
		answer[0] = await v.tm.player_input.select_zone(0, 1, targets, "Choose a zone", true)
	ask.call()
	await v.wait(0.3)
	_check(v.board.asks.is_open(), "fixture: the zone prompt did not open")
	await _drag(card_id, center, "ask_open")
	_check(_in_hand(card_id), "a card was played by a drag while an ask was open")
	_check(v.board.asks.is_open() and answer[0] == -2, "the drag answered or closed the open ask")
	v.board.asks.cancel_key()
	await v.wait(0.3)
	_check(not v.board.asks.is_open(), "the zone prompt did not close")
	# The engine offers the actions again after a real prompt; this one was
	# asked beside it.
	v.board.action_offers.restore_action_buttons()

	await _drag(card_id, center, "legal", true)
	_check(not _in_hand(card_id), "the legal drop did not play the card")
	_check(v.gs.players[0].get_zone_top_card(zones[0]).get("id", "") == card_id,
			"the dropped card is not in Zone %d" % (zones[0] + 1))
	v.note("RESULT %s %s" % ["PASS" if _failed.is_empty() else "FAIL", "; ".join(_failed)])


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed.append(what)


func _stage() -> String:
	var card: Dictionary = _v.ed.mint_card(BATTLE)
	_v.ed.add_to_hand(0, card)
	await _v.wait(1.0)
	return card["id"]


func _in_hand(card_id: String) -> bool:
	return _v.gs.players[0].hand.any(func(c: Dictionary) -> bool: return c["id"] == card_id)


## Drags the card to `to`, shooting it held there (`<label>_held`) and after
## the drop (`<label>_after`). `plays`: the board should offer the target.
func _drag(card_id: String, to: Vector2, label: String, plays: bool = false) -> void:
	var card: Control = null
	for c: Control in _v.board.hand_for(0).managed_cards:
		if c.card_data.get("id", "") == card_id:
			card = c
	var from: Vector2 = card.get_global_transform() * (card.size * Vector2(0.12, 0.2))
	await _move(from - Vector2(6, 0), from, false)
	await _v.wait(0.4) # The hover lift settles
	await _button(from, true)
	for step in range(1, 9):
		await _move(from.lerp(to, (step - 1) / 8.0), from.lerp(to, step / 8.0), true)
	await _v.wait(0.4)
	_check(card.is_dragging, "%s: the card is not being dragged" % label)
	_check(card.is_snap_previewing == plays, "%s: snapped=%s" % [label, card.is_snap_previewing])
	_check((_v.board.play_drag.current == null) == (label == "ask_open"), "%s: wrong play drag state" % label)
	_v.shot("%s_held" % label)
	await _button(to, false)
	await _v.wait(1.2)
	_check(_v.board.play_drag.current == null, "%s: the drag outlived its drop" % label)
	for slot: Slot in _v.board.board_for(0).zone_slots:
		_check(not slot.is_highlighted or _v.board.asks.is_open(), "%s: a zone stayed lit" % label)
	_v.shot("%s_after" % label)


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
