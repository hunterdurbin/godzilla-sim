extends Node

## A strategy card on a small All Together board takes the pointer anywhere on
## it, the rage and threat text drawn over it included
## (hunterdurbin/godzilla-sim-issue-tracker#422,
## hunterdurbin/godzilla-sim-issue-tracker#438). Real pointer events, with
## six-digit threat totals (rage 23; in a replay rage 0 too), on live boards and in the replay viewer
## at 3 and 4 seats, on an opponent's turn (the smallest boards) and yours:
##   - hover: a grid of points over each card reaches its slot;
##   - click: along the text's rows, across the card, reaches it too;
##   - pick (live): a strategy target prompt takes a click under the text;
##   - with no card there, the threat row opens its breakdown (live) from end
##     to end, over the empty slots too; beside a card it still does.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> StrategyUnderTotalsTest
## Done = STRATEGY_UNDER_TOTALS_PASS (exit 0).

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const STRATEGIES: Array[String] = ["EBP05-066", "EBP02-017"]
const RAGE := 23
const GRID := 5

var _failures: int = 0
var _clicked: Array[Slot] = []


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	var settings := SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = false
	var names := GameLog.player_names.duplicate()
	await get_tree().process_frame
	for seats: int in [3, 4]:
		await _check_live(seats)
		for rage: int in [0, RAGE]:
			await _check_replay(seats, rage)
	GameLog.player_names.assign(names)
	SettingsOverride.restore(settings)
	print("STRATEGY_UNDER_TOTALS_PASS" if _failures == 0 else "STRATEGY_UNDER_TOTALS_FAIL %d" % _failures)
	AppQuit.quit(get_tree(), 0 if _failures == 0 else 1)


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _check_live(seats: int) -> void:
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	var config := SessionConfig.from_singletons()
	config.table = GameState.Table.ALL_TOGETHER
	config.seat_count = seats
	for i in range(config.player_names.size(), seats):
		config.player_names.append("Player %d" % (i + 1))
	board.session_config_override = config
	add_child(board)
	await _tick(30)
	var tm: TurnManager = board.session.turn_manager
	var ed := BoardEditor.new(tm)
	for seat in range(seats):
		ed.set_rage(seat, RAGE)
		for i in range(STRATEGIES.size()):
			ed.set_strategy(seat, i, ed.mint_card(STRATEGIES[i]))
	board.sync_seat_boards()
	await _tick(5)
	for turn: int in [0, 2]:
		board.all_together_layout.on_turn_changed(turn)
		await _tick(3)
		for seat in range(1, seats):
			var where := "live %d seats turn %d seat %d" % [seats, turn, seat]
			var pboard: Control = board.board_for(seat)
			await _check_cards(pboard, board, where)
			await _check_row(pboard, board, where + " beside its cards")
			await _check_pick(pboard, tm, where)
	for seat in range(seats):
		for i in range(STRATEGIES.size()):
			ed.clear_strategy(seat, i)
	board.sync_seat_boards()
	board.all_together_layout.on_turn_changed(2)
	await _tick(5)
	for seat in range(1, seats):
		await _check_row(board.board_for(seat), board, "live %d seats seat %d with no cards" % [seats, seat])
	ed = null
	tm = null
	board.queue_free()
	await _tick(5)


func _check_replay(seats: int, rage: int) -> void:
	var players: Array = []
	for seat in range(seats):
		var player := PlayerState.new(seat)
		player.rage = rage
		for i in range(STRATEGIES.size()):
			player.strategy_zones[i] = GameSerializer.id_to_card("%s_%d_%d" % [STRATEGIES[i], seat, i])
		players.append(GameSerializer.serialize_player_state(player))
	var replay := ReplayData.new()
	replay.table = GameState.Table.ALL_TOGETHER
	replay.seat_count = seats
	replay.player_names.assign(range(seats).map(func(seat: int) -> String: return "P%d" % seat))
	for turn: int in [0, 2]:
		replay.snapshots.append({"turn_number": 1, "current_player_id": turn, "phase": 0,
			"is_boundary": true, "log_lines": [], "counter_opponent_id": -1, "players": players,
			"totals": range(seats).map(func(_seat: int) -> Array: return [120000, 120000])})
	ReplayData.pending_replay = replay
	var viewer: Control = load("res://scenes/replay/ReplayViewer.tscn").instantiate()
	add_child(viewer)
	await _tick(5)
	for i in range(replay.snapshots.size()):
		viewer._render_snapshot(i)
		await _tick(3)
		for seat in range(1, seats):
			await _check_cards(viewer.board_for(seat), viewer, "replay rage %d %d seats turn %d seat %d" % [
					rage, seats, replay.snapshots[i]["current_player_id"], seat])
	viewer.queue_free()
	ReplayData.pending_replay = null
	await _tick(5)


## Hover over a grid of points on each strategy card, and a click at the
## height of each text row that crosses it.
func _check_cards(pboard: Control, screen: Node, where: String) -> void:
	for i in range(STRATEGIES.size()):
		var slot: Slot = pboard.strategy_slots[i]
		var card: Rect2 = pboard.drawn_rect(slot.get_card()).abs()
		var reached := 0
		for x in range(GRID):
			for y in range(GRID):
				_move(card.position + card.size * Vector2(x + 0.5, y + 0.5) / GRID)
				await _tick(1)
				if get_viewport().gui_get_hovered_control() == slot:
					reached += 1
		var clicks := 0
		var points := _text_points(pboard, card)
		for point in points:
			clicks += int(await _click_reaches(slot, point, screen))
		var covered := _covered(pboard, card)
		print("%s (board %d wide) strategy %d: hover %d/%d, clicks under text %d/%d, text over %d%% of the card" % [
				where, pboard.size.x, i + 1, reached, GRID * GRID, clicks, points.size(), roundi(covered * 100.0)])
		if reached < GRID * GRID or clicks < points.size():
			_fail("%s: strategy %d" % [where, i + 1])


## The points on `card` where the rage box's rows are drawn over it: each
## row's middle, at the card's left, middle and right as far as the text goes.
func _text_points(pboard: Control, card: Rect2) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for row: Control in pboard.rage_display.get_children():
		var over := row.get_global_rect().intersection(card.grow(-1.0))
		if over.size.x > 0.0 and over.size.y > 0.0:
			for x: float in [0.1, 0.5, 0.9]:
				out.append(over.position + over.size * Vector2(x, 0.5))
	return out


## The share of `card` that the digits and letters of the rage box's labels
## lie over (the middle half of a line's height).
func _covered(pboard: Control, card: Rect2) -> float:
	var texts: Array[Rect2] = []
	for label: Label in pboard.rage_display.find_children("*", "Label", true, false):
		var text := label.get_global_rect()
		var width := minf(text.size.x, label.get_theme_font("font").get_string_size(label.tr(label.text),
				HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x)
		if label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
			text.position.x += (text.size.x - width) / 2.0
		text.size.x = width
		texts.append(text.grow_individual(0.0, -text.size.y * 0.25, 0.0, -text.size.y * 0.25))
	var hit := 0
	for x in range(40):
		for y in range(40):
			var at := card.position + card.size * Vector2(x + 0.5, y + 0.5) / 40.0
			hit += int(texts.any(func(text: Rect2) -> bool: return text.has_point(at)))
	return hit / 1600.0


func _click_reaches(slot: Slot, point: Vector2, screen: Node) -> bool:
	_clicked.clear()
	var note := func(_zone: int, _seat: int) -> void: _clicked.append(slot)
	slot.slot_clicked.connect(note)
	await _click(point)
	slot.slot_clicked.disconnect(note)
	# The click opened the card's stack or list: close it.
	for node: Node in screen.find_children("*", "ColorRect", true, false):
		if node is CardGridViewerUI and node.visible:
			await _escape()
	return _clicked == [slot]


## A strategy target prompt on `pboard`: a click on each card where the text
## is drawn over it (its middle when none is) answers with that card.
func _check_pick(pboard: Control, tm: TurnManager, where: String) -> void:
	for i in range(STRATEGIES.size()):
		var answer: Array[int] = [-1]
		var ask := func() -> void:
			@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
			answer[0] = await tm.player_input.select_strategy(0, pboard.player_id, [0, 1] as Array[int], "test: strategy")
		ask.call()
		await _tick(4)
		var card: Rect2 = pboard.drawn_rect((pboard.strategy_slots[i] as Slot).get_card()).abs()
		var points := _text_points(pboard, card)
		await _click(points.back() if not points.is_empty() else card.get_center())
		var picked := answer[0]
		if picked < 0:
			tm.player_input.resolve_strategy_target(0, 0)
			await _tick(4)
		print("%s: pick strategy %d answered %d" % [where, i + 1, picked])
		if picked != i:
			_fail("%s: pick of strategy %d answered %d" % [where, i + 1, picked])


## The threat row opens the threat breakdown wherever no strategy card lies
## under the pointer.
func _check_row(pboard: Control, board: Node, where: String) -> void:
	var row := (pboard.threat_label.get_parent() as Control).get_global_rect()
	var missed := 0
	var tried := 0
	for step in range(12):
		var at := row.position + Vector2(1.5, 0.0) + Vector2(row.size.x - 3.0, 0.0) * step / 11.0 \
				+ Vector2(0.0, row.size.y / 2.0)
		if pboard.strategy_slots.any(func(slot: Slot) -> bool:
				return slot.has_card() and slot.get_global_rect().has_point(at)):
			continue
		tried += 1
		_move(at)
		await _tick(2)
		var open: Dictionary = board.total_breakdown_badges.open_total()
		if open.get("board") != pboard or not open.get("threat", false):
			missed += 1
	print("%s: breakdown at %d of %d points of the threat row" % [where, tried - missed, tried])
	if missed > 0 or tried == 0:
		_fail("%s: the threat row missed %d of %d" % [where, missed, tried])
	_move(Vector2(4.0, 400.0))
	await _tick(2)


func _fail(what: String) -> void:
	_failures += 1
	print("not reached: " + what)


func _move(at: Vector2) -> void:
	_send(InputEventMouseMotion.new(), at)


func _click(at: Vector2) -> void:
	_move(at)
	await _tick(1)
	for pressed: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		_send(ev, at)
		await _tick(2)


func _send(ev: InputEventMouse, at: Vector2) -> void:
	ev.position = get_viewport().get_final_transform() * at
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _escape() -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = KEY_ESCAPE
		ev.physical_keycode = KEY_ESCAPE
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _tick(2)
