extends RefCounted
## Looking in the replay viewer (hunterdurbin/godzilla-sim-issue-tracker#366)
## by real mouse events, in a Head-to-head and an All Together replay made
## from staged PlayerStates. A left click lists what a place holds, a right
## click zooms its top card, as on the board:
##   hover_*       a battle card, a strategy card and a hand card: the preview
##                 over the log;
##   zone / monster / strategy / single / discard / main_deck / monster_deck
##                 left clicks: the card list;
##   zoom_*        right clicks: the top card's zoom; zoom_in_list over a list.
## Each step notes what is open; read the `RESULT` line and look at the shots.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/replay_looking.gd <shots>

const BATTLE := "ESD01-008"
const BATTLE_2 := "ESD01-009"
const STRATEGY := "EBP05-058"

var _ok := true


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	# The board under the viewer would draw its HUD over it and take its Esc.
	v.board.visible = false
	v.board.process_mode = Node.PROCESS_MODE_DISABLED
	await _look_round(v, "h2h", _replay(2), 0)
	await _look_round(v, "at", _replay(4), 0)
	v.note("RESULT %s" % ("ok" if _ok else "FAIL"))


func _look_round(v: Node, tag: String, replay: ReplayData, seat: int) -> void:
	ReplayData.pending_replay = replay
	var viewer: Control = load("res://scenes/replay/ReplayViewer.tscn").instantiate()
	v.get_tree().root.add_child(viewer)
	await v.wait(0.8)
	var board: Control = viewer.board_for(seat)
	v.shot(tag + "_start")

	await _hover(v, board.zone_slots[4], tag + "_hover_battle")
	await _hover(v, board.strategy_slots[1], tag + "_hover_strategy")
	await _hover(v, viewer.p1_hand_grid.get_child(0), tag + "_hover_hand")
	_move(v, Vector2(5, 5))

	var left := MOUSE_BUTTON_LEFT
	var right := MOUSE_BUTTON_RIGHT
	var monster: String = _monsters()[0]
	await _look(v, viewer, board.zone_slots[4], left, tag + "_zone", [BATTLE, BATTLE_2], "")
	await _look(v, viewer, board.zone_slots[2], left, tag + "_monster", [monster, _monsters()[1]], "")
	await _look(v, viewer, board.zone_slots[6], left, tag + "_single", [BATTLE_2], "")
	await _look(v, viewer, board.strategy_slots[1], left, tag + "_strategy",
			[STRATEGY, BATTLE, BATTLE_2, BATTLE], "")
	await _look(v, viewer, board.discard_display, left, tag + "_discard",
			[BATTLE_2, BATTLE_2, BATTLE], "")
	await _look(v, viewer, board._deck_display, left, tag + "_main_deck",
			[BATTLE, BATTLE_2, STRATEGY, BATTLE], "")
	await _look(v, viewer, board.monster_info_display, left, tag + "_monster_deck",
			_monsters().slice(1, 4), "")
	await _look(v, viewer, viewer.board_for(1).discard_display, left, tag + "_empty_discard", [], "")
	await _look(v, viewer, board.zone_slots[4], right, tag + "_zoom_zone", [], BATTLE)
	await _look(v, viewer, board.zone_slots[2], right, tag + "_zoom_monster", [], monster)
	await _look(v, viewer, board.strategy_slots[1], right, tag + "_zoom_strategy", [], STRATEGY)

	# A card of a list, zoomed over it; Esc closes the zoom, then the list.
	_click(v, _center(board.discard_display), left)
	await v.wait(0.4)
	_click(v, Vector2(500, 300), right)
	await v.wait(0.4)
	v.note("%s_zoom_in_list %s" % [tag, _open(viewer)])
	v.shot(tag + "_zoom_in_list")
	await _escape(v)
	v.note("%s_after_first_esc %s" % [tag, _open(viewer)])
	await _escape(v)
	v.note("%s_after_second_esc %s" % [tag, _open(viewer)])
	viewer.queue_free()
	await v.wait(0.3)


## Click `control`, note and shoot what opened, check it, close it with Esc.
func _look(v: Node, viewer: Control, control: Control, button: MouseButton, label: String,
		list: Array, zoomed: String) -> void:
	_click(v, _center(control), button)
	await v.wait(0.4)
	var shown := _open(viewer)
	v.note("%s %s" % [label, shown])
	v.shot(label)
	var expected := {"list": list if zoomed.is_empty() else null,
			"zoom": zoomed if not zoomed.is_empty() else null}
	if str(shown) != str(expected):
		v.note("FAIL %s expected %s" % [label, expected])
		_ok = false
	if shown["list"] != null or shown["zoom"] != null:
		await _escape(v)


## What is open on the viewer: the list's base card ids and the zoomed
## card's, null for a closed one.
func _open(viewer: Control) -> Dictionary:
	var out := {"list": null, "zoom": null}
	for node: Node in viewer.find_children("*", "ColorRect", true, false):
		if node is CardGridViewerUI and node.visible:
			out["list"] = (node as CardGridViewerUI).cards.map(
					func(c: Dictionary) -> String: return CardUtils.base_id(c))
		elif node is CardZoomOverlayUI and node.visible:
			var card := (node as CardZoomOverlayUI).zoomed_card_data()
			out["zoom"] = CardUtils.base_id(card)
	return out


func _hover(v: Node, control: Control, label: String) -> void:
	_move(v, Vector2(5, 5))
	await v.wait(0.2)
	_move(v, _center(control))
	await v.wait(0.4)
	v.shot(label)


func _monsters() -> Array[String]:
	var ids: Array[String] = []
	for id: String in CardData.CARD_TEMPLATES.keys():
		if CardData.CARD_TEMPLATES[id].get("card_type", -1) == CardEnums.CardType.MONSTER:
			ids.append(id)
			if ids.size() == 4:
				break
	return ids


## One snapshot; seat 0 holds the staged board, the others are bare.
func _replay(seats: int) -> ReplayData:
	var me := PlayerState.new(0)
	var n := [0]
	var card := func(id: String) -> Dictionary:
		n[0] += 1
		return GameSerializer.id_to_card("%s_0_%d" % [id, n[0]])
	me.monster_zone = 3
	me.current_monster = GameSerializer.id_to_card(_monsters()[0])
	me.monster_stack = [GameSerializer.id_to_card(_monsters()[1])]
	me.monster_deck.assign(_monsters().slice(1, 4).map(func(id: String) -> Dictionary: return GameSerializer.id_to_card(id)))
	me.zones[4] = [card.call(BATTLE), card.call(BATTLE_2)]
	me.zones[6] = [card.call(BATTLE_2)]
	me.strategy_zones[1] = card.call(STRATEGY)
	me.strategy_zone_stacks[1] = [card.call(BATTLE)]
	me.place_stack_under_strategy(str(me.strategy_zones[1]["id"]), [card.call(BATTLE_2), card.call(BATTLE)])
	me.discard_pile.assign([card.call(BATTLE), card.call(BATTLE_2), card.call(BATTLE_2)])
	me.main_deck.assign([card.call(BATTLE), card.call(BATTLE_2), card.call(STRATEGY), card.call(BATTLE)])
	me.hand.assign([card.call(BATTLE), card.call(STRATEGY)])
	var players: Array = [GameSerializer.serialize_player_state(me)]
	for seat in range(1, seats):
		players.append(GameSerializer.serialize_player_state(PlayerState.new(seat)))
	var replay := ReplayData.new()
	replay.player_names.assign(["Alice", "Bob", "Cy", "Di"].slice(0, seats))
	replay.game_version = ProjectSettings.get_setting("application/config/version", "")
	if seats > 2:
		replay.table = GameState.Table.ALL_TOGETHER
		replay.seat_count = seats
		replay.bot_difficulties.assign([LocalTableSetup.NO_BOT, 2, 2, 2].slice(0, seats))
	replay.snapshots.append(JSON.parse_string(JSON.stringify({
		"turn_number": 1, "current_player_id": 0, "phase": 1, "is_boundary": true,
		"counter_opponent_id": -1, "players": players,
		"log_lines": [GameLog.turn_start(1, 0)],
	})))
	return replay


## A control's drawn center (strategy slots are drawn rotated).
func _center(control: Control) -> Vector2:
	return (control.get_global_transform() * Rect2(Vector2.ZERO, control.size)).abs().get_center()


func _move(v: Node, point: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = point
	ev.global_position = point
	v.get_viewport().push_input(ev, true)


func _click(v: Node, point: Vector2, button: MouseButton) -> void:
	_move(v, point)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = point
		ev.global_position = point
		v.get_viewport().push_input(ev, true)


func _escape(v: Node) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = KEY_ESCAPE
		ev.physical_keycode = KEY_ESCAPE
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await v.wait(0.1)
	await v.wait(0.2)
