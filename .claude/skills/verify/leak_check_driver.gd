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
## clients' RPCs would; every prompt on the way is answered
## (ScenarioDriver.answer_prompts_on, whose helpers this driver shares).
## Prints "[LeakCheck] ..." lines; "[LeakCheck] DONE" (or "[LeakCheck] FAIL
## ...") precedes the quit.

const ScenarioDriver := preload("res://.claude/skills/verify/scenario_driver.gd")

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
	var args := ScenarioDriver.user_args()
	_rematches = int(args.get("rematches", "2"))
	_turns = int(args.get("turns", "2"))
	_seats = int(args.get("seats", "2"))
	_bot = args.has("bot")
	_headless_board = args.has("headless-board")
	if _headless_board:
		_mount_headless_board()
	else:
		_board = ScenarioDriver.mount_board(self, _bot, _seats)
		_session = _board.get_node("GameSession")
	note("table seats=%d bot=%s headless_board=%s rematches=%d turns=%d" % [
		_seats, _bot, _headless_board, _rematches, _turns])
	_run()


## The tree GameRoom.setup builds, with no SceneMultiplayer branch: nothing
## is connected, so every RPC goes nowhere.
func _mount_headless_board() -> void:
	var room := StubRoom.new()
	room.name = "StubRoom"
	add_child(room)
	var net_ctx := NetContext.for_room({})
	var headless_board := HeadlessBoard.new()
	headless_board.name = "GameBoard"
	headless_board.room = room
	_board = headless_board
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
	headless_board.start_match(room.build_session_config())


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
	# The app's own quit path, as closing the window: SfxManager (its only
	# handler) stops its players and lets the mixer run once before quitting.
	# A playback still registered with the AudioServer at quit is reported as
	# a leaked AudioStreamWAV / AudioStreamPlaybackWAV, no match leak; a bare
	# get_tree().quit() leaks one for the last sound played, and under
	# --headless (the dummy driver never mixes) every sound does, so Godot
	# runs headful. Seen even through this path on one day
	# (hunterdurbin/godzilla-sim-issue-tracker#313, audio-at-exit leak).
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)


func _fail(why: String) -> void:
	note("FAIL " + why)
	get_tree().quit(1)


func note(msg: String) -> void:
	ScenarioDriver.note_as("LeakCheck", msg)


func wait(sec: float) -> void:
	await ScenarioDriver.wait_on(self, sec)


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
				# The coin flip's winner goes first, as its client would answer.
				var chooser := _session.match_host.chooser()
				if chooser >= 0:
					_session.match_host.first_player_chosen(chooser, chooser)
				if tm.game_state.turn_number > 0:
					return tm.get_instance_id()
			elif tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
				return tm.get_instance_id()
			else:
				ScenarioDriver.answer_prompts_on(_board, true)
		await wait(0.25)
	return 0


## GameBoard: `_turns` turns, each ended with End Main (the bot's by the
## bot), every prompt on the way answered (ScenarioDriver.answer_prompts_on,
## the asks included). A turn still open after 40 s is logged and the match
## ends with it open: an abandoned decision teardown must resume
## (scripts/core/README.md § Contracts).
func _play_turns() -> void:
	var end_main: Button = _board.btn_end_main
	for _t in range(_turns):
		var seat := _session.match.current_seat()
		var flipped := false
		for _i in range(160):
			if end_main.is_visible_in_tree() and not end_main.disabled:
				end_main.pressed.emit()
			ScenarioDriver.answer_prompts_on(_board, true)
			await wait(0.25)
			if _session.match.current_seat() != seat:
				flipped = true
				break
		if not flipped:
			var tm := _session.turn_manager
			note("turn %d (seat %d) still open after 40 s, ended with it open: flow=%s pending=%s" % [
				_gs().turn_number, seat, TurnManager.FlowState.keys()[tm.flow_state],
				str((tm.player_input as SignalPlayerInput).pending_kinds())])
			return


## End the match: the board's Concede button, or on a HeadlessBoard seat 0's
## concede as its RPC delivers it. True once the match is over.
func _concede() -> bool:
	if _headless_board:
		_session.match_host.concede(0)
	else:
		(_board.btn_concede as Button).pressed.emit()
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
	var rematch: Button = _board.btn_rematch
	for _i in range(40):
		if rematch.is_visible_in_tree() and not rematch.disabled:
			rematch.pressed.emit()
			return true
		await wait(0.25)
	return false
