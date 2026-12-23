extends Node
## Leak-check driver for leak_check.sh (hunterdurbin/godzilla-sim-issue-tracker#292):
## plays a match, rematches N times, then quits with the last match still
## live, so every way a match is let go runs once: a rematch over a finished
## match (MatchHost.prepare_restart) and an abandoned one at scene exit
## (GameSession._exit_tree). Godot runs it with --verbose; leak_check.sh
## counts the `Leaked instance:` lines it prints at exit. Every TurnManager
## owner must call teardown() (scripts/core/README.md § Contracts), so a
## clean run leaks nothing besides suspended coroutines.
##
## User args: [--rematches=<n>] (default 2) [--turns=<n>] (turns played per
## match before it ends, default 2) [--bot] (seat 1 is the bot: a Solo v
## Bot game) [--seats=<n>] (3 or 4: an All Together table, every seat at
## this screen) [--headless-board] (the dedicated server's HeadlessBoard
## instead of a GameBoard: every seat remote with no client, so no turn is
## played; each match is conceded at its first prompt).
## A GameBoard match ends through the board's Concede button and restarts
## through its Rematch button; a HeadlessBoard's through MatchHost, as the
## clients' RPCs would. Prints "[LeakCheck] ..." lines; "[LeakCheck] DONE"
## (or "[LeakCheck] FAIL ...") precedes the quit.

const PREFIX := "[LeakCheck] "
const HEADLESS_BOARD := preload("res://scripts/server/headless_board.gd")
const SCENARIO_DRIVER := preload("res://.claude/skills/verify/scenario_driver.gd")

var _rematches: int = 2
var _turns: int = 2
var _seats: int = 2
var _bot: bool = false
var _headless_board: bool = false
## The GameBoard or HeadlessBoard under test.
var _board: Node
var _session: GameSession


## The dedicated server's GameRoom, as far as HeadlessBoard asks it: one
## format, two seats on their chosen decks, no stats upload, no claim win.
class StubRoom extends Node:
	var code: String = "LEAK"
	var format: String = "unrestricted"
	var is_public: bool = false
	var stats_enabled: bool = false
	var match_over: bool = false

	func can_claim_win(_seat: int) -> bool:
		return false

	func build_session_config() -> SessionConfig:
		var config := SessionConfig.from_singletons()
		config.format = format
		return config

	func update_seat_deck(_seat: int, _deck_name: String, _monster_entries: Array, _main_entries: Array) -> void:
		pass

	func on_match_ended(_winner_id: int, _reason_key: String) -> void:
		match_over = true


func _ready() -> void:
	# No sound effects (in memory; settings.cfg is never saved): a playback
	# SfxManager started is still registered with the AudioServer until a
	# mix pass after its stop(), so at quit it is reported as a leaked
	# AudioStreamWAV / AudioStreamPlaybackWAV whenever the mixer lags (the
	# dummy driver under --headless never mixes) — noise that is no match.
	GameSettings.sound_volume = 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rematches="):
			_rematches = int(arg.get_slice("=", 1))
		elif arg.begins_with("--turns="):
			_turns = int(arg.get_slice("=", 1))
		elif arg.begins_with("--seats="):
			_seats = int(arg.get_slice("=", 1))
		elif arg == "--bot":
			_bot = true
		elif arg == "--headless-board":
			_headless_board = true
	if _headless_board:
		_mount_headless_board()
	else:
		_mount_game_board()
	note("table seats=%d bot=%s headless_board=%s rematches=%d turns=%d" % [
		_seats, _bot, _headless_board, _rematches, _turns])
	_run()


func _mount_game_board() -> void:
	if _bot:
		NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	if _seats > 2:
		_board.session_config_override = SCENARIO_DRIVER.all_together_config(_seats)
	add_child(_board)
	_session = _board.get_node("GameSession")


## The tree GameRoom.setup builds, with no SceneMultiplayer branch: nothing
## is connected, so every RPC goes nowhere.
func _mount_headless_board() -> void:
	var room := StubRoom.new()
	room.name = "StubRoom"
	add_child(room)
	var net_ctx := NetContext.for_room({})
	_board = HEADLESS_BOARD.new()
	_board.name = "GameBoard"
	_board.room = room
	_session = GameSession.new()
	_session.name = "GameSession"
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	sync.net = net_ctx
	var router := EffectUIRouter.new()
	router.name = "EffectUIRouter"
	router.net = net_ctx
	router.bind_all_prompts = true
	_session.add_child(sync)
	_session.add_child(router)
	_board.add_child(_session)
	room.add_child(_board)
	_board.start_match(room.build_session_config())


func _run() -> void:
	var previous_id: int = 0
	for m in range(_rematches + 1):
		var tm_id := await _until_match_started(previous_id)
		if tm_id == 0:
			_fail("match %d never started" % (m + 1))
			return
		previous_id = tm_id
		if not _headless_board:
			await _play_turns()
		if m == _rematches:
			note("match %d left live at quit (turn=%d)" % [m + 1, _gs().turn_number])
			break
		if not await _concede():
			_fail("match %d did not end on a concede" % (m + 1))
			return
		note("match %d over (turn=%d), rematch" % [m + 1, _gs().turn_number])
		if not await _rematch():
			_fail("no rematch after match %d" % (m + 1))
			return
	note("DONE matches=%d" % (_rematches + 1))
	get_tree().quit()


func _fail(why: String) -> void:
	note("FAIL " + why)
	get_tree().quit(1)


func note(msg: String) -> void:
	print(PREFIX + msg)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _gs() -> GameState:
	return _session.turn_manager.game_state


## The instance id of the session's TurnManager once a match other than
## `previous_id`'s has started (its first turn awaits an action, or on a
## HeadlessBoard its first player is chosen), answering what stands in the
## way; 0 after 30 s without one.
func _until_match_started(previous_id: int) -> int:
	for _i in range(120):
		var tm := _session.turn_manager
		if tm != null and tm.get_instance_id() != previous_id:
			if _headless_board:
				_choose_first_player_headless()
				if tm.game_state.turn_number > 0:
					return tm.get_instance_id()
			elif tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
				return tm.get_instance_id()
			else:
				_answer_prompts()
		await wait(0.25)
	return 0


## HeadlessBoard: the coin-flip winner (MatchHost's chooser, which a client
## would answer as) goes first.
func _choose_first_player_headless() -> void:
	var chooser: int = _session.match_host.get("_chooser")
	if chooser >= 0:
		_session.match_host.first_player_chosen(chooser, chooser)


## GameBoard: `_turns` turns, each ended with End Main (the bot's by the
## bot), answering prompts on the way.
func _play_turns() -> void:
	for _t in range(_turns):
		var pid: int = _board._get_current_pid()
		var flipped := false
		for _i in range(160):
			if _board.btn_end_main.is_visible_in_tree() and not _board.btn_end_main.disabled:
				_board.btn_end_main.pressed.emit()
			_answer_prompts()
			await wait(0.25)
			if _board._get_current_pid() != pid:
				flipped = true
				break
		if not flipped:
			var tm := _session.turn_manager
			# A prompt the driver does not answer (a hand discard): the
			# match then ends with it open, an abandoned decision teardown
			# must resume (scripts/core/README.md § Contracts).
			note("turn %d (seat %d) still open after 40 s, ended with it open: flow=%s pending=%s" % [
				_gs().turn_number, pid, TurnManager.FlowState.keys()[tm.flow_state],
				str((tm.player_input as SignalPlayerInput).pending_kinds())])
			return


## One pass: close overlays, go first on an open go-first chooser, press an
## enabled Confirm (scenario_driver.gd's answer_turn_prompts), answer an
## open choose-opponent prompt.
func _answer_prompts() -> void:
	for b: Button in get_tree().root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.disabled and String(b.text).to_lower().contains("close"):
			b.pressed.emit()
	var chooser: Node = _board.find_child("FirstPlayerContainer", true, false)
	if chooser != null and chooser.get_child_count() > 0:
		(chooser.get_child(0) as Button).pressed.emit()
	if _board.btn_confirm.visible and not _board.btn_confirm.disabled:
		_board.btn_confirm.pressed.emit()
	# All Together: a choose-opponent prompt (a counter tie) takes the first
	# opponent offered (scenarios/at_choose_opponent.gd's _until_main).
	var asks: BoardAsks = _board.asks
	if asks.is_open(&"opponent_choice") and not asks.view.offered.is_empty():
		_board.input_router.ask_gesture(BoardGesture.board(asks.view.offered[0], &"leak_check"))


## End the match: the board's Concede button, or on a HeadlessBoard seat 0's
## concede as its RPC delivers it. True once the match is over.
func _concede() -> bool:
	if _headless_board:
		_session.match_host.concede(0)
	else:
		_board.btn_concede.pressed.emit()
	for _i in range(40):
		if _session.turn_manager.is_game_over:
			return true
		await wait(0.25)
	return false


## Start the next match: the end panel's Rematch button once it shows, or
## on a HeadlessBoard every seat's request, as their RPCs deliver them.
## True once asked.
func _rematch() -> bool:
	if _headless_board:
		for seat in range(_session.table.seat_count()):
			_session.match_host.rematch_requested(seat)
		return true
	for _i in range(40):
		if _board.btn_rematch.is_visible_in_tree() and not _board.btn_rematch.disabled:
			_board.btn_rematch.pressed.emit()
			return true
		await wait(0.25)
	return false
