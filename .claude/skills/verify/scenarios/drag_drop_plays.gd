extends RefCounted
## Drag-and-drop plays and a card's play shown once
## (hunterdurbin/godzilla-sim-issue-tracker#252;
## hunterdurbin/godzilla-sim-issue-tracker#239 rows 23, 24). Real mouse drags
## from seat 0's hand; each step notes how many Showcases the board played
## ("showcases=N") and shoots `<step>_dropped` (just after the drop) and
## `<step>_landed`:
##   drag_battle    a battle card dragged onto Zone 3: no flight, the card
##                  stays where it was dropped (showcases=0)
##   drag_strategy  a strategy card dragged onto a strategy slot (showcases=0)
##   drag_monster   a monster with <Enter> (EBP01-015) dragged onto the
##                  monster: no Showcase at all for the dropper, not even its
##                  <Enter> (showcases=0)
##   button_monster the Play Monster action on the same monster: one
##                  Showcase, although its rage increase flies between the
##                  play and the <Enter> (showcases=1; `button_monster_hold`
##                  mid-showcase)
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/drag_drop_plays.gd <shots>

const HOLD_AT := 0.65
## Seconds a step watches the queue for Showcases.
const WATCH := 3.0

var _v: Node


func run(v: Node) -> void:
	_v = v
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	v.tm.events.card_flight.connect(func(f: Dictionary) -> void:
		v.note("flight %s %s by_play=%s" % [f[CardFlight.KEY_CAUSE], f[CardFlight.KEY_CARD_IDS],
				f.get(CardFlight.KEY_BY_PLAY, false)]))
	v.ed.set_monster_zone(1, 7) # every rank is playable
	v.ed.set_monster_zone(0, 1)
	await v.wait(0.5)

	var battle: Dictionary = v.ed.mint_card("EBP02-031")
	v.ed.add_to_hand(0, battle)
	await v.wait(0.6)
	await _drag(str(battle["id"]), v.board.board_for(0).zone_slots[2])
	await _watch("drag_battle")

	var strategy: Dictionary = v.ed.mint_card("EBP04-089")
	v.ed.add_to_hand(0, strategy)
	await v.wait(0.6)
	await _drag(str(strategy["id"]), v.board.board_for(0).strategy_slots[1])
	await _watch("drag_strategy")

	var p0: PlayerState = v.gs.players[0]
	var monster := _stage_monster()
	await v.wait(0.6)
	var at: Control = v.board.board_for(0).zone_slots[p0.monster_zone - 1]
	await _drag(str(monster["id"]), at)
	await _watch("drag_monster")

	_stage_monster()
	await v.wait(0.6)
	v.act(CardEnums.ActionType.PLAY_MONSTER, {"hand_index": p0.hand.size() - 1})
	await _watch("button_monster", true)

	await v.check_sync(0, "sync_seat0")


## A rank 4 monster (EBP01-005) on the field and EBP01-015 (rank 4,
## <Enter>) in the hand, playable on it this turn. Returns the hand card.
func _stage_monster() -> Dictionary:
	_v.ed.set_current_monster(0, _v.ed.mint_card("EBP01-005"), "remove")
	_v.ed.set_turn_flag(0, "has_played_monster_this_turn", false)
	var monster: Dictionary = _v.ed.mint_card("EBP01-015")
	_v.ed.add_to_hand(0, monster)
	return monster


## Watch the queue for WATCH seconds, counting the Showcases it plays (each
## group with a Showcase entry once), with shots.
func _watch(step: String, hold_shot: bool = false) -> void:
	var queue: FlightQueue = _v.board.flight_queue
	var seen: Array = []
	var start := Time.get_ticks_msec()
	var dropped_shot := false
	var held_shot := false
	while Time.get_ticks_msec() - start < WATCH * 1000.0:
		var group: FlightQueue.Group = queue._current
		if group != null and not seen.has(group):
			for entry: FlightQueue.Entry in group.entries:
				if entry.is_showcase():
					seen.append(group)
					break
		var t := (Time.get_ticks_msec() - start) / 1000.0
		if not dropped_shot and t >= 0.2:
			dropped_shot = true
			_v.shot(step + "_dropped")
		if hold_shot and not held_shot and t >= HOLD_AT:
			held_shot = true
			_v.shot(step + "_hold")
		await _v.get_tree().process_frame
	_v.close_overlays()
	await _v.wait(0.3)
	_v.shot(step + "_landed")
	_v.note("%s showcases=%d" % [step, seen.size()])


# --- Real mouse input (as tests/ui/intent_policy_board_test.gd drives it) ---

func _drag(card_id: String, target: Control) -> void:
	for _i in range(100): # each drag starts on a Quiet board (cards shown where they stand)
		if not _v.board.flight_queue.is_busy():
			break
		await _v.wait(0.1)
	_v.board.refresh_actions() # the editor's staging re-derives no offers
	await _tick(2)
	var card := _hand_card(card_id)
	if card == null:
		_v.note("FAIL: %s not in the hand" % card_id)
		return
	var at: Vector2 = card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)
	await _mouse_move(at - Vector2(8.0, 0.0), at, false)
	at = card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)
	await _mouse_button(at, true)
	var to: Vector2 = target.get_global_rect().get_center()
	var last := at
	for step in range(1, 7):
		var p: Vector2 = at.lerp(to, step / 6.0)
		await _mouse_move(last, p, true)
		last = p
	await _tick(2)
	await _mouse_button(to, false)


func _hand_card(card_id: String) -> Control:
	for card: Control in _v.board.hand_for(0).managed_cards:
		if "card_data" in card and str(card.card_data.get("id", "")) == card_id:
			return card
	return null


func _screen(canvas_pos: Vector2) -> Vector2:
	return _v.get_viewport().get_final_transform() * canvas_pos


func _mouse_move(from: Vector2, to: Vector2, held: bool) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = _screen(to)
	ev.global_position = ev.position
	ev.relative = _screen(to) - _screen(from)
	ev.velocity = ev.relative * 60.0
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(ev)
	await _tick(1)


func _mouse_button(at: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.position = _screen(at)
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	await _tick(2)


func _tick(frames: int) -> void:
	for _i in range(frames):
		await _v.get_tree().process_frame
