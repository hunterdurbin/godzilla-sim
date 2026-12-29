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
## At 3 and 4 seats every board's isolated banner too, "Not in this counter:
## no abilities" (hunterdurbin/godzilla-sim-issue-tracker#439): its border and
## its text lie inside the playmat, no word is split, and it takes two lines
## only where one does not fit.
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
var _banners_checked: int = 0
## Every "board width, language, lines" a banner was drawn at.
var _banner_kinds: Dictionary[String, bool] = {}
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
	print("checked %d banners: %s" % [_banners_checked, "; ".join(_banner_kinds.keys())])
	if _checked == 0 or _banners_checked == 0:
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
		if seats > 2:
			await _check_banners(board, seats, "live %s turn %d" % [where, turn])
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
		if seats > 2 and i % TOTALS.size() == 0:
			await _check_banners(viewer, seats, "replay %s turn %d" % [where, replay.snapshots[i]["current_player_id"]])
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


## The isolated banner on every board of `table` (the GameBoard or the replay
## viewer), greyed out for the check.
func _check_banners(table: Control, seats: int, where: String) -> void:
	for seat in range(seats):
		table.board_for(seat).set_isolated(true)
	await _tick(2)
	for seat in range(seats):
		_check_banner(table.board_for(seat), "%s seat %d" % [where, seat])
	for seat in range(seats):
		table.board_for(seat).set_isolated(false)


func _check_banner(board: Control, where: String) -> void:
	_banners_checked += 1
	var banner: Label = board.get_node("IsolatedBanner")
	var font := banner.get_theme_font("font")
	var font_size := banner.get_theme_font_size("font_size")
	var margins := banner.get_theme_stylebox("normal").get_minimum_size()
	var whole := tr("STR_PB_ISOLATED")
	var lines := tr(banner.text).split("\n")
	var widest := 0.0
	for line: String in lines:
		widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	var one_line := font.get_string_size(whole, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + margins.x
	_banner_kinds["%d wide %s %d" % [board.size.x, TranslationServer.get_locale(), lines.size()]] = true

	var problems: PackedStringArray = []
	var playmat: Rect2 = board.playmat_global_rect().intersection(board.get_global_rect())
	if not playmat.grow(SLACK).encloses(banner.get_global_rect()):
		problems.append("%s outside its playmat %s" % [banner.get_global_rect(), playmat])
	if banner.size.x < widest + margins.x or banner.get_visible_line_count() < banner.get_line_count():
		problems.append("%s cuts its text, %.1f wide" % [banner.size, widest])
	if banner.get_line_count() != lines.size() or lines.size() > 2:
		problems.append("%d lines drawn, %d meant" % [banner.get_line_count(), lines.size()])
	if (lines.size() == 1) != (one_line <= playmat.size.x - 2.0 * board.ISOLATED_EDGE):
		problems.append("%d lines, one is %.1f wide" % [lines.size(), one_line])
	# The box is as wide as its line at ISOLATED_BOX_FONT, or its text with
	# margins, where the playmat has room for that.
	var usual := maxf(one_line, ceilf(font.get_string_size(whole, HORIZONTAL_ALIGNMENT_LEFT, -1, board.ISOLATED_BOX_FONT).x))
	if usual <= playmat.size.x and absf(banner.size.x - usual) > SLACK:
		problems.append("%.1f wide, usually %.1f" % [banner.size.x, usual])
	if whole.replace(" ", "") != "".join(lines).replace(" ", ""):
		problems.append("reads %s" % " / ".join(lines))
	if lines.size() == 2 and not (whole.contains(" " + lines[1]) or lines[1].begins_with("不参加")):
		problems.append("splits a word: %s" % " / ".join(lines))
	if font_size < BoardTextScale.FLOOR:
		problems.append("font %d" % font_size)
	if not problems.is_empty():
		_failures += 1
		print("%s banner (board %d x %d, font %d): %s" % [where, board.size.x, board.size.y, font_size,
				"; ".join(problems)])
