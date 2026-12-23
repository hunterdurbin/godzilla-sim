extends Node
## A long bot game on the real GameBoard at Normal animation speed, watched
## for card-flight cards left hanging off the boards
## (hunterdurbin/godzilla-sim-issue-tracker#335; run by run.sh beside it).
## Every seat is a bot (seat 0 too: a BotPlayer the driver adds), so nothing
## waits for this screen. Every few seconds the stand-ins waiting at each
## field and hand place are checked against where their place is drawn now
## (at_standins_follow_layout.gd's `check_waiting`), and the queue's Quiet
## board safety net is heard (`FlightQueue.loose_card_freed`). At the end
## the bots are frozen and the queue drains: no flight card may be left.
##
## User args: --shots=<dir> --minutes=<n> [--mode=spectate|h2h] (an All
## Together table of bots, or Solo v Bot Head-to-head) [--seats=3|4]
## [--seed=<n>] [--decks=a|b|c|d] [--difficulty=0..3].
## Prints "[AtBotFlights] ..." lines — a `QUIET #n flight_cards_left=<n>
## loose_freed_total=<n>` line at each Quiet board; the last is `RESULT
## checks=<n> outside=<n> loose=<n> left=<n> turns=<n> max_backlog=<n>
## busy_frames=<n> backlog_frames=<n> quiet_boards=<n> quiet_left=<n>` then
## `DONE`: max_backlog, the most flight groups ever waiting behind the one
## playing, sampled every frame (the queue catching up keeps it short:
## hunterdurbin/godzilla-sim-issue-tracker#338); backlog_frames, the busy
## frames with any group waiting.

const ScenarioDriver := preload("res://.claude/skills/verify/scenario_driver.gd")
const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const FollowScenario := preload("res://.claude/skills/verify/scenarios/at_standins_follow_layout.gd")

## Seconds between waiting-stand-in checks, and between periodic shots.
const CHECK_SEC := 0.5
const SHOT_SEC := 30.0

var board: Node
var session: GameSession
var shots_dir := ""
var minutes := 10.0
var mode := "spectate"
var seats := 4
var _shot_n := 0
var _start_ms := 0
var _checks := 0
var _outside := 0
var _loose := 0
var _outside_shots := 0
var _quiet := 0
var _quiet_left := 0
var _max_backlog := 0
var _busy_frames := 0
var _backlog_frames := 0


func _ready() -> void:
	var args := ScenarioDriver.user_args()
	shots_dir = args.get("shots", "")
	minutes = float(args.get("minutes", "10"))
	mode = args.get("mode", "spectate")
	seats = int(args.get("seats", "4"))
	SettingsOverride.enter_memory_only()
	GameSettings.animation_speed = GameSettings.AnimationSpeed.NORMAL
	if args.has("seed"):
		seed(int(args["seed"]))
	var decks: PackedStringArray = args.get("decks",
			"0 - Godzilla A|0 - earth|King Ghidorah|0 - Mothra").split("|")
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_player_id = 0
	var difficulty := int(args.get("difficulty", str(BotConfig.Difficulty.NORMAL)))
	if mode == "h2h":
		NetworkManager.local_table = null
		seats = 2
	else:
		var table := LocalTableSetup.new()
		for _i in range(seats - 1):
			table.add_bot(difficulty as BotConfig.Difficulty)
		NetworkManager.local_table = table
	for i in range(seats):
		var ok := DecklistManager.select_deck_for_player(i, decks[i % decks.size()])
		note("seat %d deck %s %s" % [i, decks[i % decks.size()], "ok" if ok else "MISSING"])
	board = load("res://scenes/board/GameBoard.tscn").instantiate()
	add_child(board)
	session = board.get_node("GameSession")
	_start_ms = Time.get_ticks_msec()
	_run()


## Every frame: the flight backlog (groups waiting behind the one playing).
func _process(_delta: float) -> void:
	if board == null or not is_instance_valid(board):
		return
	var queue: FlightQueue = board.flight_queue
	if queue == null or not queue.is_busy():
		return
	_busy_frames += 1
	var waiting: int = queue._groups.size()
	if waiting > 0:
		_backlog_frames += 1
	if waiting > _max_backlog:
		_max_backlog = waiting
		note("BACKLOG %d groups waiting" % waiting)


func note(msg: String) -> void:
	print("[AtBotFlights %6.1fs] %s" % [(Time.get_ticks_msec() - _start_ms) / 1000.0, msg])


func shot(label: String) -> void:
	if shots_dir.is_empty():
		return
	_shot_n += 1
	var path := shots_dir.path_join("%03d_%s.png" % [_shot_n, label])
	get_viewport().get_texture().get_image().save_png(path)
	note("shot " + path)


func _run() -> void:
	for _i in range(200):
		if session.turn_manager != null:
			break
		await get_tree().process_frame
	var tm := session.turn_manager
	note("table=%s seats=%d" % [tm.game_state.table, tm.game_state.players.size()])
	# Seat 0 is a bot too: this screen only watches. A verify-only private
	# call: no product path puts a bot on the local person's seat, so
	# GameSession has no public seam for it (setup_bots seats only the
	# table's BOT seats).
	session.bots.append(session._make_bot(0))
	var queue: FlightQueue = board.flight_queue
	queue.loose_card_freed.connect(func(origin: String) -> void:
		_loose += 1
		note("LOOSE %s" % origin)
		shot("loose_%d" % _loose))
	queue.busy_changed.connect(_on_busy_changed)
	var end_ms := _start_ms + int(minutes * 60000.0)
	var next_shot := Time.get_ticks_msec() + int(SHOT_SEC * 1000.0)
	var last_turn := -1
	while Time.get_ticks_msec() < end_ms:
		await get_tree().create_timer(CHECK_SEC).timeout
		if not is_instance_valid(session) or session.turn_manager == null:
			break
		tm = session.turn_manager
		var gs := tm.game_state
		if gs.turn_number != last_turn:
			last_turn = gs.turn_number
			note("TURN %d seat=%d queue_busy=%s" % [gs.turn_number, gs.current_player_id, queue.is_busy()])
		_answer_first_player()
		await _check("t%02d" % gs.turn_number)
		if Time.get_ticks_msec() >= next_shot:
			next_shot += int(SHOT_SEC * 1000.0)
			shot("t%02d_seat%d" % [gs.turn_number, gs.current_player_id])
		if tm.is_game_over:
			note("GAME OVER turn=%d" % gs.turn_number)
			break
	var left := await _drain()
	note(("RESULT checks=%d outside=%d loose=%d left=%d turns=%d max_backlog=%d busy_frames=%d"
			+ " backlog_frames=%d quiet_boards=%d quiet_left=%d") % [
			_checks, _outside, _loose, left, last_turn, _max_backlog, _busy_frames,
			_backlog_frames, _quiet, _quiet_left])
	note("DONE")
	AppQuit.quit(get_tree(), 0)


## Each Quiet board (the queue drained): two frames on, after the safety
## net has run, how many flight cards are still under the board (0 expected)
## and how many it freed so far.
func _on_busy_changed(busy: bool) -> void:
	if busy:
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if board.flight_queue.is_busy():
		return # busy again: not a Quiet board any more (the next one counts)
	_quiet += 1
	var left := 0
	for node: Node in get_tree().get_nodes_in_group(FlightQueue.FLIGHT_CARD_GROUP):
		if not node.is_queued_for_deletion() and board.is_ancestor_of(node):
			left += 1
	_quiet_left += left
	note("QUIET #%d flight_cards_left=%d loose_freed_total=%d" % [_quiet, left, _loose])


## Every waiting stand-in against its place now; a shot of the first few
## found outside. A stand-in follows its place a frame behind, so one seen
## outside is looked at again once a turn change's resize is over
## (AllTogetherLayout.RESIZE_SEC): only that second look counts.
func _check(label: String) -> void:
	var outside_notes: Array[String] = []
	var collect := func(msg: String) -> void:
		if msg.contains("OUTSIDE"):
			outside_notes.append(msg)
	var result: Vector2i = FollowScenario.check_waiting(board, label, collect)
	if result.y > 0:
		await get_tree().create_timer(AllTogetherLayout.RESIZE_SEC + 0.1).timeout
		outside_notes.clear()
		var again: Vector2i = FollowScenario.check_waiting(board, label, collect)
		result.y = again.y
	_checks += result.x
	_outside += result.y
	for line in outside_notes:
		note(line)
	if result.y > 0 and _outside_shots < 5:
		_outside_shots += 1
		shot("outside_%s" % label)


## Freeze every bot (its next decision waits ~forever), let the queue drain,
## and count the flight cards still under the board a moment later.
func _drain() -> int:
	for b in session.bots:
		b.config.action_delay = 100000.0
	var queue: FlightQueue = board.flight_queue
	var t0 := Time.get_ticks_msec()
	# Quiet for a whole second (a decision already under way may still
	# queue a flight or two).
	var quiet_since := -1
	while Time.get_ticks_msec() - t0 < 600000:
		if queue.is_busy():
			quiet_since = -1
			await _check("drain")
		elif quiet_since < 0:
			quiet_since = Time.get_ticks_msec()
		elif Time.get_ticks_msec() - quiet_since >= 1000:
			break
		await get_tree().create_timer(CHECK_SEC / 2.0).timeout
	var left := 0
	for node: Node in get_tree().get_nodes_in_group(FlightQueue.FLIGHT_CARD_GROUP):
		if not node.is_queued_for_deletion() and board.is_ancestor_of(node):
			left += 1
	note("DRAIN done after %.1fs busy=%s flight_cards_left=%d" % [
			(Time.get_ticks_msec() - t0) / 1000.0, queue.is_busy(), left])
	shot("drained")
	return left


func _answer_first_player() -> void:
	var chooser: Node = board.find_child("FirstPlayerContainer", true, false)
	if chooser != null and chooser.get_child_count() > 0:
		(chooser.get_child(0) as Button).pressed.emit()
