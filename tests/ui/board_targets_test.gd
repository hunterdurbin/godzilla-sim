extends Node

## BoardTargets regression test (hunterdurbin/godzilla-sim-issue-tracker#185).
## Boots a solo GameBoard four times — desktop and mobile, each with P1 and
## with P2 local — and checks that every spotlight name
## the lesson conventions use (docs/tutorial/README.md § Conventions, plus
## every name a lesson step header spotlights) resolves to a drawn, on-screen
## rect, that `P1.*` / `P2.*` follow the seat (player id) whichever side it
## is drawn on, and that `press_target` answers the mobile "+" FAB while the
## FAB is collapsed (the #156 mobile stall).
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> BoardTargetsTest
## Prints BOARD_TARGETS_TEST_PASS on success.

## The convention names of docs/tutorial/README.md § Conventions, written
## out by hand (the independent source of truth; the scrape below adds the
## names the lesson scripts actually use).
const SEAT_NODES: Array[String] = ["Zone1", "Zone2", "Zone3", "Zone4", "Zone5",
		"Zone6", "Zone7", "Zone8", "Strategy1", "Strategy2", "MonsterInfo",
		"DeckInfo", "DiscardInfo", "RageDisplay", "CPDisplay"]
const BOARD_NAMES: Array[String] = ["Player1Hand", "Player2Hand",
		"ActionPanel", "ActionPanel/Row1/PlayBattle", "ActionPanel/Row1/PlayStrategy",
		"ActionPanel/Row1/GainRage", "ActionPanel/Row2/PlayMonster",
		"ActionPanel/Row2/Invade", "ActionPanel/Row2/EndMain", "TurnTracker",
		"LogPanel"]
const TRACKER_PHASES: Array[String] = ["P1Start", "P1StartDraw", "P1StartDiscard",
		"P1StartReset", "P1Main", "P1Counter", "P1CounterCheck", "P1End",
		"P1EndAdvance", "P1EndRefill"]
## Marks the wait part of a lesson step line; the scrape stops there.
const WAITS_FOR := "*waits for:*"
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
## Action-panel convention name -> GameBoard button property.
const BUTTONS := {
	"ActionPanel/Row1/PlayBattle": "btn_play_battle",
	"ActionPanel/Row1/PlayStrategy": "btn_play_strategy",
	"ActionPanel/Row1/GainRage": "btn_gain_rage",
	"ActionPanel/Row2/PlayMonster": "btn_play_monster",
	"ActionPanel/Row2/Invade": "btn_invade",
	"ActionPanel/Row2/EndMain": "btn_end_main",
}

var _settings_mobile_before: bool = false
var _saves_disabled_before: bool = false
var _local_pid_before: int = -1
var _failures: int = 0


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error("[BoardTargetsTest] " + message)


func _ready() -> void:
	# Card flights Off (hunterdurbin/godzilla-sim-issue-tracker#300): the test
	# ignores settings.cfg, and no input lands mid-flight (BoardInputRouter holds it).
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	_settings_mobile_before = GameSettings.use_mobile_layout
	_saves_disabled_before = GameSettings.saves_disabled
	# The layout override is in memory only: no save during the run may
	# persist it (hunterdurbin/godzilla-sim-issue-tracker#314).
	GameSettings.saves_disabled = true
	_local_pid_before = NetworkManager.local_player_id
	await get_tree().process_frame # root is busy adding this scene
	await _run_layout("desktop P1 local", false, 0)
	await _run_layout("desktop P2 local", false, 1)
	await _run_layout("mobile P1 local", true, 0)
	await _run_layout("mobile P2 local", true, 1)
	GameSettings.use_mobile_layout = _settings_mobile_before
	GameSettings.saves_disabled = _saves_disabled_before
	NetworkManager.local_player_id = _local_pid_before
	if _failures == 0:
		print("BOARD_TARGETS_TEST_PASS")
		get_tree().quit(0)
	else:
		print("BOARD_TARGETS_TEST_FAIL (%d)" % _failures)
		get_tree().quit(1)


func _run_layout(label: String, mobile: bool, local_pid: int) -> void:
	print("[BoardTargetsTest] --- %s ---" % label)
	GameSettings.use_mobile_layout = mobile
	NetworkManager.local_player_id = local_pid
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(board)
	await _tick(40) # solo game boot + (mobile) restyle settle
	_check(board.mobile.is_mobile_layout == mobile, "%s: mobile layout is %s" % [label, board.mobile.is_mobile_layout])
	var viewer: int = board.session.table.viewer()
	_check(viewer == local_pid, "%s: local seat is %d" % [label, viewer])
	var targets: BoardTargets = board.get_node_or_null("BoardTargets") as BoardTargets
	_check(targets != null, "%s: GameBoard has no BoardTargets module" % label)
	if targets != null:
		_check_names(label, board, targets)
		_check_seats(label, board, targets)
		_check_buttons(label, board, targets, mobile)
		_check_groups_and_cards(label, board, targets)
		if mobile:
			await _check_mobile_reveal(label, board, targets)
	board.queue_free()
	await _tick(5)


func _all_names() -> Array[String]:
	var names: Array[String] = []
	for seat in ["P1", "P2"]:
		for node in SEAT_NODES:
			names.append("%s.%s" % [seat, node])
	names.append_array(BOARD_NAMES)
	for phase in TRACKER_PHASES:
		names.append(phase)
		names.append("TurnTracker/" + phase)
		names.append("TurnTracker/" + phase.replace("P1", "P2"))
	for scraped in _lesson_spotlight_names():
		if scraped not in names:
			names.append(scraped)
	return names


## Every backticked name on a lesson step line (`N. **explain** · ...` /
## `N. **action** · ...`) in docs/tutorial/*.md, up to its "*waits for:*":
## what follows names a wait moment (`end_refill`), not a spotlight
## (hunterdurbin/godzilla-sim-issue-tracker#303).
func _lesson_spotlight_names() -> Array[String]:
	var out: Array[String] = []
	var step_line := RegEx.create_from_string("^\\s*\\d+\\. \\*\\*(explain|action)\\*\\*")
	var ticked := RegEx.create_from_string("`([^`]+)`")
	var dir := DirAccess.open("res://docs/tutorial")
	_check(dir != null, "docs/tutorial is not readable")
	if dir == null:
		return out
	for file_name in dir.get_files():
		if not file_name.ends_with(".md") or file_name == "README.md":
			continue
		var text := FileAccess.get_file_as_string("res://docs/tutorial/" + file_name)
		for line in text.split("\n"):
			if step_line.search(line) == null:
				continue
			var spotlight_part: String = line.get_slice(WAITS_FOR, 0)
			for m in ticked.search_all(spotlight_part):
				var token := m.get_string(1)
				if token not in out:
					out.append(token)
	_check(out.size() >= 20, "scraped only %d spotlight names from the lesson scripts" % out.size())
	return out


func _check_names(label: String, board: Node, targets: BoardTargets) -> void:
	var screen := Rect2(Vector2.ZERO, board.get_viewport().get_visible_rect().size)
	for target_name in _all_names():
		var rect := targets.rect_of(target_name)
		_check(rect.has_area(), "%s: %s has no drawn rect" % [label, target_name])
		_check(screen.intersects(rect), "%s: %s is off screen (%s)" % [label, target_name, rect])


## P1 is player id 0 whatever side it is drawn on (docs/tutorial/README.md:
## P1 = Player1Board); the local seat is the bottom board.
func _check_seats(label: String, board: Node, targets: BoardTargets) -> void:
	var mid_y: float = board.get_viewport().get_visible_rect().size.y / 2.0
	var viewer: int = board.session.table.viewer()
	for seat in [0, 1]:
		var seat_board: Control = board.board_for(seat)
		var bottom: bool = seat == viewer
		for node in SEAT_NODES:
			var target_name := "P%d.%s" % [seat + 1, node]
			var control := targets.control_of(target_name)
			_check(control != null and seat_board.is_ancestor_of(control),
				"%s: %s is not on Player%dBoard" % [label, target_name, seat + 1])
		var zone := targets.rect_of("P%d.Zone4" % (seat + 1))
		_check((zone.get_center().y > mid_y) == bottom,
			"%s: P%d.Zone4 drawn on the wrong side (%s)" % [label, seat + 1, zone])
	_check(targets.side_for_pid(viewer) == "bot",
		"%s: local seat is not the bottom side" % label)
	_check(targets.board_for_side("bot") == (board.board_for(viewer)),
		"%s: bottom board is not the local seat's" % label)


func _check_buttons(label: String, board: Node, targets: BoardTargets, mobile: bool) -> void:
	for target_name: String in BUTTONS:
		var button: Button = board.get(BUTTONS[target_name])
		_check(targets.control_of(target_name) == button,
			"%s: %s does not resolve to %s" % [label, target_name, BUTTONS[target_name]])
	var fab: Control = board.mobile.fab_main_button() if mobile else null
	# End Main is a standalone pill on mobile, never behind the FAB.
	_check(targets.press_target("ActionPanel/Row2/EndMain") == board.btn_end_main,
		"%s: End Main press target is not the End Main button" % label)
	if mobile:
		_check(not board.mobile.fab_expanded(), "%s: FAB starts expanded" % label)
		_check(targets.press_target("ActionPanel/Row1/PlayBattle") == fab,
			"%s: collapsed FAB: Play Battle press target is not the FAB" % label)
		_check(targets.rect_of("ActionPanel/Row1/PlayBattle") == PlayerBoardScript.drawn_rect(fab),
			"%s: collapsed FAB: Play Battle spotlight is not the FAB" % label)
	else:
		_check(targets.press_target("ActionPanel/Row1/PlayBattle") == board.btn_play_battle,
			"%s: Play Battle press target is not the button" % label)
	_check(targets.press_target("P1.Zone2") == targets.control_of("P1.Zone2"),
		"%s: a zone's press target is not the zone" % label)


func _check_groups_and_cards(label: String, board: Node, targets: BoardTargets) -> void:
	# A + B: the union of both rects.
	var a := targets.rect_of("P1.CPDisplay")
	var b := targets.rect_of("P2.RageDisplay")
	_check(targets.rect_of("P1.CPDisplay + P2.RageDisplay") == a.merge(b),
		"%s: A + B is not the union of A and B" % label)
	# A…B: the whole zone row.
	var row := targets.rect_of("P1.Zone1…P1.Zone8")
	for i in range(1, 9):
		_check(row.encloses(targets.rect_of("P1.Zone%d" % i)),
			"%s: the zone row misses P1.Zone%d" % [label, i])
	_check(targets.controls_of("P2.Zone1…P2.Zone8").size() == 8, "%s: the P2 zone row is not 8 zones" % label)
	_check(targets.control_of("TurnTracker/P1Main") is Label and targets.control_of("TurnTracker/P1Main").name == "P1Main",
		"%s: TurnTracker/P1Main is not the tracker label" % label)
	_check(targets.control_of("NoSuchThing") == null and not targets.rect_of("NoSuchThing").has_area(),
		"%s: an unknown name resolved" % label)
	# card <id> @ <where>: a card in P1's hand and P1's monster in its zone.
	var hand: Node = board.hand_for(0)
	_check(hand.managed_cards.size() > 0, "%s: P1 has no hand cards" % label)
	if hand.managed_cards.size() > 0:
		var card: Control = hand.managed_cards[0]
		var card_id := CardUtils.base_id(card.card_data)
		_check(targets.control_of("card %s @ Player1Hand" % card_id) == card,
			"%s: card %s @ Player1Hand did not resolve to the hand card" % [label, card_id])
	var monster_zone := int(board.session.turn_manager.game_state.players[0].monster_zone)
	var zone_card: Control = board.board_for(0).zone_slots[monster_zone - 1].get_card()
	if zone_card != null and "card_data" in zone_card:
		var monster_id := CardUtils.base_id(zone_card.card_data)
		_check(targets.control_of("card %s @ P1.Zone%d" % [monster_id, monster_zone]) == zone_card,
			"%s: card %s @ P1.Zone%d did not resolve to the zone card" % [label, monster_id, monster_zone])
	else:
		_check(false, "%s: P1's monster zone shows no card" % label)


## Opened, the FAB and the trays give way to the elements themselves.
func _check_mobile_reveal(label: String, board: Node, targets: BoardTargets) -> void:
	var mobile: MobileLayout = board.mobile
	_check(targets.press_target("TurnTracker/P1Main") == mobile.tracker_toggle_button(),
		"%s: closed tray: P1Main press target is not the tracker tab" % label)
	_check(targets.press_target("LogPanel") == mobile.log_toggle_button(),
		"%s: closed tray: LogPanel press target is not the log tab" % label)
	mobile._expand_fab()
	mobile.set_tracker_tray_open(true)
	await _tick(30)
	_check(targets.press_target("ActionPanel/Row1/PlayBattle") == board.btn_play_battle,
		"%s: expanded FAB: Play Battle press target is not the button" % label)
	var label_node := targets.control_of("TurnTracker/P1Main")
	_check(targets.press_target("TurnTracker/P1Main") == label_node,
		"%s: open tray: P1Main press target is not the label" % label)
	_check(targets.rect_of("TurnTracker/P1Main") == PlayerBoardScript.drawn_rect(label_node).abs(),
		"%s: open tray: P1Main spotlight is not the label" % label)
	mobile.set_tracker_tray_open(false)
	mobile.collapse_fab_instant()
	await _tick(5)
