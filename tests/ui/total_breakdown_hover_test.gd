extends Node

## A CP / threat Total breakdown follows the pointer frame by frame
## (hunterdurbin/godzilla-sim-issue-tracker#401). Boots a real solo
## GameBoard, moves the pointer with real motion events and looks at the
## breakdown after every frame, with animations on and off:
##   - reaching a total shows the whole breakdown in the next frame;
##   - leaving takes all of it away in the next frame, and the cards' own
##     badges and the rage text are back;
##   - total to total, on the same board and across boards, every frame shows
##     either the old breakdown or the whole new one;
##   - a brush over a total leaves nothing behind;
##   - a total's title and the gap beside it count as the total, and the
##     breakdown holds steady while the pointer moves within them;
##   - no badge takes the pointer: over a "can't engage" badge it is closed;
##   - a card played while it is open updates it in place, and a match reset
##     closes it.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> TotalBreakdownHoverTest
## Done = TOTAL_BREAKDOWN_HOVER_PASS (exit 0).

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const CLOSED := "closed"


## Reads the breakdown after the board's own _process, once per frame.
class Sampler extends Node:
	var read: Callable
	var seen: Array[String] = []

	func _init(p_read: Callable) -> void:
		read = p_read
		process_priority = 1000

	func _process(_delta: float) -> void:
		seen.append(read.call())


var _board: Node
var _badges: TotalBreakdownBadges
var _sampler: Sampler
var _ed: BoardEditor
var _failed: bool = false
var _settings: Dictionary = {} # SettingsOverride snapshot


func _ready() -> void:
	_settings = SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = false
	GameSettings.total_breakdown_order = GameSettings.TotalBreakdownOrder.BATTLE_FIRST
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	await get_tree().process_frame
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(_board)
	await _tick(30)
	_badges = _board.total_breakdown_badges
	_ed = BoardEditor.new(_board.session.turn_manager)
	_sampler = Sampler.new(_state)
	add_child(_sampler)
	await _stage()
	for speed: int in [GameSettings.AnimationSpeed.NORMAL, GameSettings.AnimationSpeed.OFF]:
		GameSettings.animation_speed = speed as GameSettings.AnimationSpeed
		await _run("animations %s" % ("on" if speed == GameSettings.AnimationSpeed.NORMAL else "off"))
	await _live_update_and_reset()
	if not _failed:
		print("TOTAL_BREAKDOWN_HOVER_PASS")
	SettingsOverride.restore(_settings)
	_ed = null
	_sampler.free() # It reads the board
	_board.queue_free()
	await _tick(3)
	AppQuit.quit(get_tree(), 1 if _failed else 0)


## Seat 0: two engaging cards, one that seat 1's EBP01-014 keeps from
## engaging, a strategy that adds to the total. Seat 1: rage 2.
func _stage() -> void:
	_ed.set_monster_zone(0, 4)
	_ed.add_to_zone(0, 0, _ed.mint_card("EBP01-055"), true)
	_ed.add_to_zone(0, 1, _ed.mint_card("EBP01-017"), true)
	_ed.add_to_zone(0, 5, _ed.mint_card("EBP02-016"), true)
	_ed.add_to_zone(0, 6, _ed.mint_card("EBP05-022"), true)
	_ed.set_strategy(0, 1, _ed.mint_card("EBP02-017"))
	_ed.set_current_monster(1, _ed.mint_card("EBP01-014"), "discard")
	_ed.set_monster_zone(1, 4)
	_ed.add_to_zone(1, 0, _ed.mint_card("EBP01-017"), true)
	_ed.add_to_zone(1, 1, _ed.mint_card("EBP02-033"), true)
	_ed.set_rage(1, 2)
	_board.sync_seat_boards()
	await _tick(10)


func _run(mode: String) -> void:
	await _leave()
	_check(_state() == CLOSED, "%s fixture: open with the pointer away" % mode)
	# Open, then leave, each total.
	for total: String in ["p0 cp", "p0 threat", "p1 cp", "p1 threat"]:
		await _move_and_expect(_center(total), [total], "%s: reaching %s" % [mode, total])
		await _move_and_expect(_away(), [CLOSED], "%s: leaving %s" % [mode, total])
		_check_uncovered("%s: after %s" % [mode, total])
	# Total to total: both on a board, both ways, then across.
	await _move_and_expect(_center("p0 cp"), ["p0 cp"], mode)
	for total: String in ["p0 threat", "p0 cp", "p1 cp", "p1 threat", "p0 threat", "p1 threat", "p1 cp", "p0 cp"]:
		var from := _state()
		await _move_and_expect(_center(total), [total], "%s: %s to %s" % [mode, from, total])
	# A brush: on the total for one frame.
	await _leave()
	_sampler.seen.clear()
	_move(_center("p0 cp"))
	await _tick(1)
	_move(_away())
	await _tick(6)
	_check(_sampler.seen.count("p0 cp") <= 1 and _sampler.seen.back() == CLOSED
			and _sampler.seen.all(func(s: String) -> bool: return s in [CLOSED, "p0 cp"]),
			"%s: a brush over a total showed %s" % [mode, _sampler.seen])
	_check_uncovered("%s: after a brush" % mode)
	# The whole row (title, gap, value) is the total, and holds steady.
	for total: String in ["p0 cp", "p1 threat"]:
		var row := (_label(total).get_parent() as Control).get_global_rect()
		await _move_and_expect(Vector2(row.position.x + 3.0, row.get_center().y), [total],
				"%s: reaching the title of %s" % [mode, total])
		for step in range(12):
			await _move_and_expect(row.position + Vector2(2.0, 2.0) + (row.size - Vector2(4.0, 4.0)) * step / 11.0,
					[total], "%s: moving within %s" % [mode, total])
	# No badge takes the pointer.
	await _move_and_expect(_center("p0 cp"), ["p0 cp"], mode)
	var struck := Vector2.INF
	for i in range(_badges.badge_specs().size()):
		var badge := _badges.badge_controls()[i]
		_check(badge.mouse_filter == Control.MOUSE_FILTER_IGNORE and badge.tooltip_text.is_empty(),
				"%s: badge %d takes the pointer" % [mode, i])
		if _badges.badge_specs()[i]["style"] == TotalBreakdownBadges.STYLE_STRUCK:
			struck = badge.get_global_rect().get_center()
			_check(tr("STR_TB_CANT_ENGAGE") in _badges.caption_texts(i), "%s: no can't engage caption" % mode)
	_check(struck != Vector2.INF, "%s fixture: no struck badge" % mode)
	await _move_and_expect(struck, [CLOSED], "%s: over the struck badge" % mode)


func _live_update_and_reset() -> void:
	await _move_and_expect(_center("p0 cp"), ["p0 cp"], "before the live update")
	var before := _badges.badge_specs().size()
	_sampler.seen.clear()
	_ed.add_to_zone(0, 4, _ed.mint_card("EBP01-055"), true)
	_board.sync_seat_boards()
	await _tick(4)
	_check(_badges.badge_specs().size() == before + 1, "the played card got no badge")
	_check(_sampler.seen.all(func(s: String) -> bool: return s == "p0 cp"),
			"the live update showed %s" % [_sampler.seen])
	_move(_away())
	_board.session.match_reset.emit()
	_check(_state() == CLOSED, "a match reset left the breakdown open")
	_check_uncovered("after a match reset")


## Moves the pointer to `at`; every frame from the next one on must read one
## of `want`.
func _move_and_expect(at: Vector2, want: Array, what: String) -> void:
	_sampler.seen.clear()
	_move(at)
	await _tick(4)
	_check(_sampler.seen.size() >= 3 and _sampler.seen.all(func(s: String) -> bool: return s in want),
			"%s: frame by frame %s, want %s" % [what, _sampler.seen, want])


## What the breakdown shows now: CLOSED, "p0 cp" (whole, with its scrim,
## pill and every badge), or what is wrong with it.
func _state() -> String:
	if not _badges.is_open():
		if _badges.scrim_rect().has_area() or not _badges.pill_text().is_empty() or not _badges.badge_controls().is_empty():
			return "closed with parts left"
		return CLOSED
	var open := _badges.open_total()
	var total := "p%d %s" % [_board.player_boards.find(open["board"]), "threat" if open["threat"] else "cp"]
	var specs := _badges.badge_specs()
	var shown := 0
	for badge: Control in _badges.badge_controls():
		if badge.is_visible_in_tree() and is_equal_approx((badge.get_parent() as Control).modulate.a, 1.0):
			shown += 1
	if specs.is_empty() or shown != specs.size():
		return "%s with %d of %d badges" % [total, shown, specs.size()]
	if not _badges.pill_text().ends_with(_label(total).text):
		return "%s with pill '%s'" % [total, _badges.pill_text()]
	if not _badges.scrim_rect().is_equal_approx(open["board"].playmat_global_rect()):
		return "%s with scrim %s" % [total, _badges.scrim_rect()]
	return total


## Every card's own badges and each seat's rage text show.
func _check_uncovered(when: String) -> void:
	for board: Control in _board.player_boards:
		_check(is_equal_approx(board.rage_threat_label.modulate.a, 1.0), "%s: the rage text is hidden" % when)
		for slot: Slot in board.zone_slots + board.strategy_slots:
			if not slot.has_card():
				continue
			for badge_name: String in CardBadges.NAMES:
				var badge := slot.get_card().get_node_or_null(badge_name) as CanvasItem
				_check(badge == null or is_equal_approx(badge.modulate.a, 1.0), "%s: a card's %s is hidden" % [when, badge_name])


func _label(total: String) -> Label:
	var board: Control = _board.player_boards[int(total[1])]
	return board.threat_label if total.ends_with("threat") else board.cp_label


func _center(total: String) -> Vector2:
	return _label(total).get_global_rect().get_center()


func _away() -> Vector2:
	return Vector2(4.0, 4.0)


## The pointer off every total, whatever was open gone.
func _leave() -> void:
	_move(_away())
	for i in range(200):
		await _tick(1)
		if not _badges.is_open():
			return
	await get_tree().create_timer(0.6).timeout


func _move(at: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * at
	ev.global_position = ev.position
	ev.relative = Vector2(4.0, 0.0)
	Input.parse_input_event(ev)
	Input.flush_buffered_events() # Delivered now, not at the next frame


func _check(ok: bool, what: String) -> void:
	if ok:
		return
	_failed = true
	print("TOTAL_BREAKDOWN_HOVER_FAIL: " + what)


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame
