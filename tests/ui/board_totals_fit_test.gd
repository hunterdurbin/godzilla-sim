extends Node

## Every board's counter power and threat total reads in full
## (hunterdurbin/godzilla-sim-issue-tracker#422): on a real GameBoard and in
## the replay viewer, at 2, 3 and 4 seats, with the desktop and the mobile
## setting, in English and Japanese, on every seat's turn (an opponent's turn
## shrinks the other opponents' boards), four-, five- and six-digit totals.
## A total reads in full when its label is as wide as its text, lies inside
## its board (a PlayerBoard clips) and no zone slot, drawn over it, covers it.
## It lies over a strategy slot only when there is no free space left towards
## Zone 8 (hunterdurbin/godzilla-sim-issue-tracker#438), unless its title
## shares the row equally, as the mobile setting's "T:" does.
## The font is never under BoardTextScale.FLOOR.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> BoardTotalsFitTest
## Done = BOARD_TOTALS_FIT_PASS (exit 0).

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const TOTALS: Array[int] = [7000, 12000, 120000]
## Float slack on a rect comparison.
const SLACK := 0.5

var _failures: int = 0
var _checked: int = 0
## The smallest font a total was drawn at, and on how wide a board.
var _smallest: Dictionary = {"font": 1000, "board": 0.0}


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	var settings := SettingsOverride.enter_memory_only()
	var locale := TranslationServer.get_locale()
	var names := GameLog.player_names.duplicate()
	await get_tree().process_frame
	for mobile: bool in [false, true]:
		GameSettings.use_mobile_layout = mobile
		for language: String in ["en", "ja"]:
			TranslationServer.set_locale(language)
			for seats: int in [2, 3, 4]:
				var where := "%s %s %d seats" % ["mobile" if mobile else "desktop", language, seats]
				await _check_live(where, seats)
				await _check_replay(where, seats)
	GameLog.player_names.assign(names)
	TranslationServer.set_locale(locale)
	SettingsOverride.restore(settings)
	print("checked %d totals, smallest font %d on a board %d wide" % [_checked, _smallest["font"], _smallest["board"]])
	if _checked == 0:
		_failures += 1
	print("BOARD_TOTALS_FIT_PASS" if _failures == 0 else "BOARD_TOTALS_FIT_FAIL %d" % _failures)
	AppQuit.quit(get_tree(), 0 if _failures == 0 else 1)


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _check_live(where: String, seats: int) -> void:
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	if seats > 2:
		var config := SessionConfig.from_singletons()
		config.table = GameState.Table.ALL_TOGETHER
		config.seat_count = seats
		for i in range(config.player_names.size(), seats):
			config.player_names.append("Player %d" % (i + 1))
		board.session_config_override = config
	add_child(board)
	await _tick(20)
	var state: GameState = board.session.turn_manager.game_state
	for turn: int in (range(seats) if seats > 2 else [0]):
		board.all_together_layout.on_turn_changed(turn)
		for total in TOTALS:
			for seat in range(seats):
				board.board_for(seat).sync_to_state(state.players[seat], [total, total] as Array[int])
			await _tick(2)
			for seat in range(seats):
				_check_board(board.board_for(seat), total, "live %s turn %d seat %d" % [where, turn, seat])
	board.queue_free()
	await _tick(4)


func _check_replay(where: String, seats: int) -> void:
	var replay := ReplayData.new()
	if seats > 2:
		replay.table = GameState.Table.ALL_TOGETHER
		replay.seat_count = seats
	replay.player_names.assign(range(seats).map(func(seat: int) -> String: return "P%d" % seat))
	var players: Array = range(seats).map(func(seat: int) -> Dictionary:
		var player := PlayerState.new(seat)
		player.rage = 2
		return GameSerializer.serialize_player_state(player))
	for turn in range(seats):
		for total in TOTALS:
			replay.snapshots.append({"turn_number": 1, "current_player_id": turn, "phase": 0,
				"is_boundary": true, "log_lines": [], "counter_opponent_id": -1, "players": players,
				"totals": range(seats).map(func(_seat: int) -> Array: return [total, total])})
	ReplayData.pending_replay = replay
	var viewer: Control = load("res://scenes/replay/ReplayViewer.tscn").instantiate()
	add_child(viewer)
	await _tick(5)
	for i in range(replay.snapshots.size()):
		viewer._render_snapshot(i)
		await _tick(2)
		for seat in range(seats):
			_check_board(viewer.board_for(seat), TOTALS[i % TOTALS.size()],
					"replay %s turn %d seat %d" % [where, replay.snapshots[i]["current_player_id"], seat])
	viewer.queue_free()
	ReplayData.pending_replay = null
	await _tick(4)


func _check_board(board: Control, total: int, where: String) -> void:
	for label: Label in [board.cp_label, board.threat_label]:
		_checked += 1
		var problems: PackedStringArray = []
		var font_size := label.get_theme_font_size("font_size")
		var needed := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if font_size < _smallest["font"] or font_size == _smallest["font"] and board.size.x < _smallest["board"]:
			_smallest = {"font": font_size, "board": board.size.x}
		if label.text != NumberFormat.thousands(total):
			problems.append("reads %s" % label.text)
		if font_size < BoardTextScale.FLOOR:
			problems.append("font %d" % font_size)
		if label.size.x < needed:
			problems.append("%.1f wide, its text %.1f" % [label.size.x, needed])
		var rect := label.get_global_rect()
		# The line box is taller than the digits: they fill its middle.
		var digits := rect.grow_individual(-SLACK, -rect.size.y * 0.25, -SLACK, -rect.size.y * 0.25)
		if not board.get_global_rect().encloses(digits):
			problems.append("%s outside its board %s" % [rect, board.get_global_rect()])
		for slot: Control in board.zone_slots:
			if slot.get_global_rect().intersects(digits):
				problems.append("under %s" % slot.name)
		# From the title to the last digit (the row itself may be stretched).
		var row := (label.get_parent() as Control).get_global_rect()
		row.end.x = rect.position.x + needed
		var free := row.position.x - (board.zone_slots[7] as Control).get_global_rect().end.x
		for slot: Control in board.strategy_slots:
			var over := row.intersection(slot.get_global_rect()).size.x
			var packed := (label.get_parent().get_child(0) as Control).size_flags_horizontal == Control.SIZE_SHRINK_END
			if slot.visible and packed and over > SLACK and free > SLACK:
				problems.append("%.1f over %s, %.1f free beside it" % [over, slot.name, free])
		if not problems.is_empty():
			_failures += 1
			print("%s %s %d (board %d x %d, font %d): %s" % [where, label.name, total, board.size.x,
					board.size.y, font_size, "; ".join(problems)])
