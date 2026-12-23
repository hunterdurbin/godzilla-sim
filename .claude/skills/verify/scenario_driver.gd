extends Node
## Scenario driver for scenario.sh: starts a real solo GameBoard, then runs a
## scenario script's `run(v)` against it. The scenario is compiled from its
## source at runtime, so it can live anywhere (committed under scenarios/,
## or a throwaway in the scratchpad).
##
## User args: --scenario=<path to .gd> --shots=<dir> [--mobile] (the mobile
## layout, set in memory only: settings.cfg is never saved) [--bot] (seat 1
## is the bot: a Solo v Bot game) [--seed=<n>] (seeds the global RNG before
## the board starts: the same deals every run) [--seats=<n>] (an All Together
## table of n seats, all played at this screen; GameBoard.session_config_override)
## [--local=<seat>] (the seat drawn at the bottom; NetworkManager.local_player_id).
## Prints "[Scenario] ..."
## lines; "[Scenario] DONE" is the completion marker.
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
## Answering a prompt through tm.player_input.resolve_* resolves the engine
## but leaves its UI overlay open (close_overlays() only presses "close"
## buttons).

var board: Node
var tm: TurnManager
var gs: GameState
var h: EffectHandler
var ed: BoardEditor
var shots_dir: String = ""
var _scenario_path: String = ""
var _causes: Dictionary[String, bool] = {}
var _seats: int = 2


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario="):
			_scenario_path = arg.get_slice("=", 1)
		elif arg.begins_with("--shots="):
			shots_dir = arg.get_slice("=", 1)
		elif arg == "--mobile":
			GameSettings.use_mobile_layout = true
		elif arg == "--bot":
			NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
		elif arg.begins_with("--seed="):
			seed(int(arg.get_slice("=", 1)))
		elif arg.begins_with("--seats="):
			_seats = int(arg.get_slice("=", 1))
		elif arg.begins_with("--local="):
			NetworkManager.local_player_id = int(arg.get_slice("=", 1))
	board = load("res://scenes/board/GameBoard.tscn").instantiate()
	if _seats > 2:
		board.session_config_override = _all_together_config(_seats)
	add_child(board)
	_run()


## An All Together table of `seats` seats (hunterdurbin/godzilla-sim-issue-tracker#211
## row 25: no menu offers it yet): the singletons' config with the table set
## and every seat past the chosen decks on the fallback deck.
static func _all_together_config(seats: int) -> SessionConfig:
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
		get_tree().quit()
		return
	var scenario: Object = script.new()
	if not scenario.has_method("run"):
		print("[Scenario] FAIL scenario has no run(v)")
		get_tree().quit()
		return
	note("turn=%d current=%d phase=%s" % [gs.turn_number, gs.current_player_id, gs.current_phase])
	await scenario.call("run", self)
	_write_causes()
	note("DONE")
	get_tree().quit()


func _write_causes() -> void:
	if shots_dir.is_empty():
		return
	var file := FileAccess.open(shots_dir.path_join("causes.txt"), FileAccess.WRITE)
	if file == null:
		return
	for cause in _causes:
		file.store_line(cause)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func note(msg: String) -> void:
	print("[Scenario] " + msg)


func shot(label: String) -> void:
	if shots_dir.is_empty():
		return
	var path := shots_dir.path_join(label + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	note("shot " + path)


func close_overlays() -> void:
	for b: Button in get_tree().root.find_children("*", "Button", true, false):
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
	close_overlays()
	var chooser := first_player_chooser()
	if chooser != null and chooser.get_child_count() > 0:
		(chooser.get_child(0) as Button).pressed.emit()
	if board.btn_confirm.visible and not board.btn_confirm.disabled:
		board.btn_confirm.pressed.emit()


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
