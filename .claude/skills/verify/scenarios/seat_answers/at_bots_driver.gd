extends Node
## An All Together table of bots on the real GameBoard at Normal animation
## speed (hunterdurbin/godzilla-sim-issue-tracker#336): seat 0 is played by a
## BotPlayer too (spectate), so every answer comes from a bot, the router's
## reveal auto-dismiss or the board. run.sh counts the PlayerInput answer
## warnings in the log ("Unsolicited resolve", "Duplicate resolve", a
## seat-mismatched "Resolve for", a board closing a prompt the engine moved
## past); this driver prints a TURN line per turn and DONE. Expect 0 of
## each (before hunterdurbin/godzilla-sim-issue-tracker#256 the router also
## dismissed a bot seat's reveal: one unsolicited 'cards_revealed' each).
##
## User args: --minutes=<n> [--seats=3|4] [--seed=<n>] [--difficulty=0..3]
## [--decks=a|b|c|d]

const ScenarioDriver := preload("res://.claude/skills/verify/scenario_driver.gd")
const SettingsOverride := preload("res://tests/ui/settings_override.gd")

var board: Node
var session: GameSession
var _start_ms := 0


func _ready() -> void:
	var args := ScenarioDriver.user_args()
	var minutes := float(args.get("minutes", "10"))
	var seats := int(args.get("seats", "4"))
	SettingsOverride.enter_memory_only()
	GameSettings.animation_speed = GameSettings.AnimationSpeed.NORMAL
	if args.has("seed"):
		seed(int(args["seed"]))
	var decks: PackedStringArray = args.get("decks",
			"0 - Godzilla A|0 - earth|King Ghidorah|0 - Mothra").split("|")
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	NetworkManager.local_player_id = 0
	var difficulty := int(args.get("difficulty", str(BotConfig.Difficulty.NORMAL)))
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
	_run(minutes)


func note(msg: String) -> void:
	print("[Seat336 %6.1fs] %s" % [(Time.get_ticks_msec() - _start_ms) / 1000.0, msg])


func _run(minutes: float) -> void:
	for _i in range(200):
		if session.turn_manager != null:
			break
		await get_tree().process_frame
	# Private access is deliberate: a diagnostic driver seats a bot the table
	# setup does not offer (seat 0 is the board's local seat).
	var extra: BotPlayer = session._make_bot(0)
	session.bots.append(extra)
	# Seat 0 stays this board's local seat, whose auto-advance settings answer
	# its draw / next-turn confirmations at once: its bot answering them too
	# (after its delay) would be a second answer only this driver makes.
	var pin: SignalPlayerInput = session.turn_manager.player_input
	pin.confirmation_requested.disconnect(extra._on_confirmation_requested)
	note("seat 0 is a bot too (automated=%s)" % session.is_automated_seat(0))
	var end_ms := _start_ms + int(minutes * 60000.0)
	var last_turn := -1
	while Time.get_ticks_msec() < end_ms:
		await get_tree().create_timer(0.25).timeout
		if not is_instance_valid(session) or session.turn_manager == null:
			break
		var tm := session.turn_manager
		var gs := tm.game_state
		if gs.turn_number != last_turn:
			last_turn = gs.turn_number
			note("TURN %d seat=%d zones=%s" % [gs.turn_number, gs.current_player_id,
					gs.players.map(func(q: PlayerState) -> int: return q.monster_zone)])
		var chooser: Node = board.find_child("FirstPlayerContainer", true, false)
		if chooser != null and chooser.get_child_count() > 0:
			(chooser.get_child(0) as Button).pressed.emit()
		if tm.is_game_over:
			note("GAME OVER turn=%d" % gs.turn_number)
			break
	note("DONE")
	AppQuit.quit(get_tree())
