extends Node
## Scenario driver for scenario.sh: starts a real solo GameBoard, then runs a
## scenario script's `run(v)` against it. The scenario is compiled from its
## source at runtime, so it can live anywhere (committed under scenarios/,
## or a throwaway in the scratchpad).
##
## User args: --scenario=<path to .gd> --shots=<dir> [--mobile] (the mobile
## layout) [--bot] (seat 1 is the bot: a Solo v Bot game) [--seed=<n>] (seeds the global RNG before
## the board starts: the same deals every run) [--seats=<n>] (an All Together
## table of n seats, all played at this screen; GameBoard.session_config_override)
## [--local=<seat>] (the seat drawn at the bottom; NetworkManager.local_player_id).
## [--locale=<en|ja>] (the game's language, over the one settings.cfg holds;
## the run fails when the game is not in it before or after the scenario).
## Prints "[Scenario] ..."
## lines; "[Scenario] DONE" is the completion marker.
## Settings a scenario changes stay in memory: nothing saves during the run
## (tests/ui/settings_override.gd).
##
## What a scenario gets (`v` = this node):
##   v.board  GameBoard        v.tm  TurnManager     v.gs  GameState
##   v.h      EffectHandler    v.ed  BoardEditor (stage state: mint_card,
##            set_strategy, add_to_hand / add_to_deck / add_to_discard,
##            add_to_zone, set_rage, ... — emits the change signals itself)
##   await v.wait(sec)         v.shot(label)        v.close_overlays()
##   v.log_tail(n) -> lines    v.note(msg)          (prints "[Scenario] msg")
##   await v.act(action, params)   submit a CardEnums.ActionType through
##            tm.submit_action once the engine awaits an action, close the
##            overlays it opens, and wait for the next AWAITING_ACTION.
##            Params: PLAY_BATTLE {hand_index, zone_index}; PLAY_STRATEGY
##            {hand_index[, strategy_index]} (omitted = first empty zone);
##            GAIN_RAGE / PLAY_MONSTER / INVADE {hand_index}
##            (scripts/core/action_handler.gd execute()).
##   await v.check_sync(pid, label) -> bool   rendered hand / zones vs
##            PlayerState; prints "[Scenario] <label> ... ok|MISMATCH" and
##            takes shot <label>.
##   v.first_player_chooser() -> Node   the go-first chooser, or null
##   v.answer_turn_prompts()   one pass: close overlays, go first on an open
##            chooser, press an enabled Confirm
##   await v.until_turn(seat[, ticks]) -> bool   until `seat` awaits its
##            main-phase action, answering turn prompts on the way
## Every run also writes `causes.txt` into the shots dir: the card-flight
## causes (CardFlight.CAUSES) the engine emitted during the scenario, one per
## line (animation_smoke.sh checks them against the full list).
## Answering a prompt through tm.player_input.resolve_*(seat, …) resolves
## the engine; the board closes the prompt's ask / overlay a frame later
## (decision_settled; close_overlays() only presses "close" buttons).

const SettingsOverride := preload("res://tests/ui/settings_override.gd")

var board: Node
var tm: TurnManager
var gs: GameState
var h: EffectHandler
var ed: BoardEditor
var shots_dir: String = ""
var _scenario_path: String = ""
var _causes: Dictionary[String, bool] = {}
var _seats: int = 2
var _locale: String = "" # the language asked for ("" for none)


func _ready() -> void:
	var args := user_args()
	_scenario_path = args.get("scenario", "")
	shots_dir = args.get("shots", "")
	SettingsOverride.enter_memory_only()
	_locale = args.get("locale", "")
	if not _locale.is_empty():
		GameSettings.set_locale(_locale) # before the board: it builds text once
	if args.has("mobile"):
		GameSettings.use_mobile_layout = true
	if args.has("seed"):
		seed(int(args["seed"]))
	if args.has("local"):
		NetworkManager.local_player_id = int(args["local"])
	_seats = int(args.get("seats", "2"))
	board = mount_board(self, args.has("bot"), _seats)
	_run()


## The user args (after `--`) by name: `--name=value` gives "value", a bare
## `--name` gives "". Shared with leak_check_driver.gd.
static func user_args() -> Dictionary[String, String]:
	var args: Dictionary[String, String] = {}
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var pair := arg.trim_prefix("--")
		args[pair.get_slice("=", 0)] = pair.get_slice("=", 1) if "=" in pair else ""
	return args


## A real GameBoard under `parent`: `bot` makes seat 1 the bot (a Solo v Bot
## game), `seats` > 2 an All Together table (all_together_config). Shared
## with leak_check_driver.gd.
static func mount_board(parent: Node, bot: bool, seats: int) -> Node:
	if bot:
		NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	var game_board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	if seats > 2:
		game_board.session_config_override = all_together_config(seats)
	parent.add_child(game_board)
	return game_board


## An All Together table of `seats` seats, every seat a scenario plays
## (the menus' table is scenes/menus/AllTogetherSetup,
## hunterdurbin/godzilla-sim-issue-tracker#234): the singletons' config with
## the table set and every seat past the chosen decks on the fallback deck.
static func all_together_config(seats: int) -> SessionConfig:
	var cfg := SessionConfig.from_singletons()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = seats
	for i in range(cfg.player_names.size(), seats):
		cfg.player_names.append("Player %d" % (i + 1))
	return cfg


func _run() -> void:
	await wait(2.0)
	tm = board.session.turn_manager
	gs = tm.game_state
	h = tm.effect_handler
	ed = BoardEditor.new(tm)
	tm.events.card_flight.connect(func(flight: Dictionary) -> void:
		_causes[str(flight.get(CardFlight.KEY_CAUSE, ""))] = true)
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(_scenario_path)
	if script.source_code.is_empty() or script.reload() != OK:
		print("[Scenario] FAIL cannot load scenario %s" % _scenario_path)
		AppQuit.quit(get_tree())
		return
	var scenario: Object = script.new()
	if not scenario.has_method("run"):
		print("[Scenario] FAIL scenario has no run(v)")
		AppQuit.quit(get_tree())
		return
	if not _in_asked_locale():
		AppQuit.quit(get_tree())
		return
	note("turn=%d current=%d phase=%s" % [gs.turn_number, gs.current_player_id, gs.current_phase])
	await scenario.call("run", self)
	_write_causes()
	if _in_asked_locale():
		note("DONE")
	AppQuit.quit(get_tree())


## Whether the game is in the language asked for; prints the FAIL line when
## it is not, or has no translation loaded for it (it would show English).
func _in_asked_locale() -> bool:
	if _locale.is_empty():
		return true
	var active := TranslationServer.get_locale()
	if active == _locale and _locale in TranslationServer.get_loaded_locales():
		return true
	note("FAIL asked for locale %s, the game is in %s (loaded: %s)" % [
		_locale, active, ", ".join(TranslationServer.get_loaded_locales())])
	return false


func _write_causes() -> void:
	if shots_dir.is_empty():
		return
	var file := FileAccess.open(shots_dir.path_join("causes.txt"), FileAccess.WRITE)
	if file == null:
		return
	for cause in _causes:
		file.store_line(cause)


func wait(sec: float) -> void:
	await wait_on(self, sec)


func note(msg: String) -> void:
	note_as("Scenario", msg)


## `sec` seconds of `node`'s tree. Shared with leak_check_driver.gd.
static func wait_on(node: Node, sec: float) -> void:
	await node.get_tree().create_timer(sec).timeout


## Prints "[<tag>] <msg>", the line a wrapper greps. Shared with
## leak_check_driver.gd.
static func note_as(tag: String, msg: String) -> void:
	print("[%s] %s" % [tag, msg])


func shot(label: String) -> void:
	if shots_dir.is_empty():
		return
	var path := shots_dir.path_join(label + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	note("shot " + path)


func close_overlays() -> void:
	close_overlays_in(get_tree())


## Presses every visible, enabled button reading "close" (an effect's reveal
## overlay, the raw STR_GB_CLOSE key included). Shared with
## leak_check_driver.gd.
static func close_overlays_in(tree: SceneTree) -> void:
	for b: Button in tree.root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.disabled and String(b.text).to_lower().contains("close"):
			b.pressed.emit()


func log_tail(n: int) -> PackedStringArray:
	var view: GameLogView = board.get_node_or_null("LogPanel/LogVBox/LogView")
	if view == null:
		return PackedStringArray()
	var lines := view.plain_lines()
	return lines.slice(maxi(0, lines.size() - n))


## Submits `action` once the engine awaits an action, then waits for the
## next AWAITING_ACTION, closing any overlay the action opened.
func act(action: int, params: Dictionary) -> void:
	await _until_awaiting_action()
	tm.submit_action(action, params)
	await wait(1.0)
	close_overlays()
	await _until_awaiting_action()


## True when player `pid`'s rendered hand count and zone occupancy match
## PlayerState (the monster's zone is skipped). Prints one line, takes a shot.
func check_sync(pid: int, label: String) -> bool:
	await wait(0.5)
	var ps: PlayerState = gs.players[pid]
	var pboard: Node = board.board_for(pid)
	var shown_hand: int = pboard.hand_manager.get_card_count()
	var zone_bad: Array[int] = []
	for i in range(pboard.zone_slots.size()):
		if i == ps.monster_zone - 1:
			continue
		if pboard.zone_slots[i].has_card() != ps.zone_has_cards(i):
			zone_bad.append(i + 1)
	var in_sync := shown_hand == ps.hand.size() and zone_bad.is_empty()
	note("%s hand state=%d shown=%d zone mismatches=%s %s" % [
		label, ps.hand.size(), shown_hand, zone_bad, "ok" if in_sync else "MISMATCH"])
	shot(label)
	return in_sync


## The go-first chooser the coin-flip winner gets (FirstPlayerUI), or null
## while none is open.
func first_player_chooser() -> Node:
	return board.find_child("FirstPlayerContainer", true, false)


## One pass over what stands between a scenario and the next turn: closes
## overlays, goes first on an open go-first chooser (its first button) and
## presses an enabled Confirm (a draw or phase confirmation).
func answer_turn_prompts() -> void:
	answer_prompts_on(board, false)


## answer_turn_prompts on `game_board`; with `asks`, also the asks a
## scenario would rather answer itself: a choose-opponent prompt (a counter
## tie) takes the first opponent offered, a hand discard the first cards
## offered. Shared with leak_check_driver.gd.
static func answer_prompts_on(game_board: Node, asks: bool) -> void:
	close_overlays_in(game_board.get_tree())
	var chooser: Node = game_board.find_child("FirstPlayerContainer", true, false)
	if chooser != null and chooser.get_child_count() > 0:
		(chooser.get_child(0) as Button).pressed.emit()
	var confirm: Button = game_board.btn_confirm
	if confirm.visible and not confirm.disabled:
		confirm.pressed.emit()
	if not asks:
		return
	var board_asks: BoardAsks = game_board.asks
	var router: BoardInputRouter = game_board.input_router
	if board_asks.is_open(&"opponent_choice") and not board_asks.view.offered.is_empty():
		router.ask_gesture(BoardGesture.board(board_asks.view.offered[0], &"verify"))
	elif board_asks.is_open(&"hand_discard"):
		var view: AskView = board_asks.view
		var hand: CardManager = game_board.hand_for(view.chooser)
		var need := view.count - view.picked.size()
		for slot in view.offered:
			if need <= 0:
				break
			if slot not in view.picked:
				router.ask_gesture(BoardGesture.hand_card(view.chooser, hand.managed_cards[slot].card_data["id"], &"verify"))
				need -= 1
		router.ask_gesture(BoardGesture.confirm(view.chooser, &"verify"))


## Waits until `seat` awaits its main-phase action, answering turn prompts
## every 0.25 s for up to `ticks` ticks. False, with a WARN line, if it
## never does.
func until_turn(seat: int, ticks: int = 160) -> bool:
	for _i in range(ticks):
		if gs.current_player_id == seat and tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			return true
		answer_turn_prompts()
		await wait(0.25)
	note("WARN seat %d never awaited an action (current=%d flow=%d)" % [
			seat, gs.current_player_id, tm.flow_state])
	return false


func _until_awaiting_action() -> void:
	for _i in range(40):
		if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			return
		close_overlays()
		await wait(0.25)
	note("WARN not awaiting action (flow_state=%d)" % tm.flow_state)
