extends Node

## Headful online-match smoke pilot. Parked under /root by OnlinePilot.tscn's
## boot scene so it survives the START scene change into the real GameBoard,
## then plays the match THROUGH the real UI: it presses the actual buttons,
## clicks the actual overlay cards and board slots, so every modal is exercised
## exactly as a mouse player would. Screenshots each modal kind on first
## appearance (SMOKE_SHOT_DIR or --shots=DIR).
##
## Flags (after --):
##   --create | --join          seat role (room code handed off via --codefile)
##   --port=N                   dedicated-server port (default 12191); with
##                              --listen, the creator's ENet listen port
##   --listen                   no dedicated server: the creator HOSTS through
##                              the real LanLobby (a listen-server GameBoard,
##                              Mode.HOST) and the joiner joins it on
##                              127.0.0.1 (Mode.CLIENT). Rematches alternate
##                              who asks first, each side changes its deck
##                              once (see _handle_end_game), and the host
##                              seeds each coin flip (_seed_coin_flip)
##   --seed=N                   RNG seed (joiner offsets by +1)
##   --rematches=N              rematch count after game 1 (default 2)
##   --relay-port=N             with --listen: the creator hosts a private room
##                              through the real OnlineLobby and a WebSocket
##                              relay on 127.0.0.1:N (Mode.ONLINE_HOST), and
##                              the joiner joins it by its code (--codefile);
##                              the host's match report is not sent
##   --public-room              with --relay-port: a public room through the
##                              real PublicLobby instead; the joiner joins it
##                              from the room list
##   --settings=FILE            this pilot's settings file. A joiner that dies
##                              leaves its reconnect session there, and with
##                              load-rejoin it dies once START is read, not
##                              before (hunterdurbin/godzilla-sim-issue-tracker#419)
##   --reconnect                a new joiner process, with the lost one's
##                              --settings: it presses the main menu's
##                              Reconnect in place of a lobby
##   --freeze=S                 --listen joiner: right after it sent its deck
##                              its main thread stops for S seconds, so the
##                              host starts the match and opens its board long
##                              before the joiner's board loads
##                              (hunterdurbin/godzilla-sim-issue-tracker#397)
##   --first-chooser=host|client  --listen host: who wins match 1's coin flip
##                              (default client); it alternates from there
##   --creator-leaves           after the last match the creator presses Main
##                              Menu first (default: the joiner does)
##   --codefile=PATH            room-code handoff file (default /tmp/gz_pilot_code.txt);
##                              claimwin-return also hands off PATH.claimed
##   --drill=claimwin           joiner quits abruptly mid-game; creator claims win
##   --drill=claimwin-return    joiner drops its link mid-game and holds off
##                              reconnecting; creator claims the win, then
##                              waits for the joiner's return; the joiner
##                              reconnects and must see the end panel with
##                              the result (hunterdurbin/godzilla-sim-issue-tracker#297)
##   --drill=drop               with --listen: one side's process dies mid-match
##                              (the joiner, or with --creator-leaves the
##                              creator). The other must see the disconnect's
##                              end panel with no Rematch; a host must have
##                              saved one replay, with itself the winner, and
##                              steps it to its end in the replay viewer
##                              (hunterdurbin/godzilla-sim-issue-tracker#396)
##   --drill=load-drop          --listen with --freeze: the joiner's process
##                              dies in place of loading its board; the host
##                              must see the match end (LAN) or claim the win
##                              (relay)
##   --drill=load-return        --listen over the relay with --freeze: the
##                              joiner's link drops while its board loads; it
##                              reconnects and the match is played
##   --drill=link-return        --listen over the relay: twice, right after an
##                              action, the joiner stands still for
##                              DRILL_STANDSTILL_MS and its link closes with
##                              what came meanwhile unread; it reconnects and
##                              the match is played
##                              (hunterdurbin/godzilla-sim-issue-tracker#448)
##   --drill=load-rejoin        as load-drop over the relay, but another joiner
##                              (a new process, run without the drill) comes
##                              back by the room code, or with --reconnect by
##                              the main menu, and plays the match
##   --drill=rejoin             the same with the joiner dying mid-match
##   --drill=choice-rejoin      the same with the joiner dying while the first
##                              player is chosen, by it or (--first-chooser=host)
##                              by the creator, who chooses a little after
##                              its return
##   --drill=nodraw             simulates a window that stops drawing: the
##                              first board screenshot's frame_post_draw is
##                              withheld; _shot must time out, log
##                              "shot skipped: window not drawing" and play on
##   --lang=en|ja               this player's language (this run only, never
##                              saved): every prompt shown must read in it,
##                              or the pilot FAILs at the end
##                              (_check_prompt_language)
##   --shots=DIR                screenshot dir (fallback: SMOKE_SHOT_DIR env)
##
## A drill that drops a side mid-match drops it after its first action, and
## FAILs at once when the match ended before that (_match_ended_before_drop).
##
## Once, on its first turn, each pilot runs the viewers drill
## (`_viewers_drill`, hunterdurbin/godzilla-sim-issue-tracker#279): its own
## discard pile, its own monster deck and the opponent's discard pile open
## their viewers, the opponent's monster deck (a remote seat's) does not.
##
## On every turn change it reads the turn tracker's announcement for the
## turn seat (`_check_turn_announcement`,
## hunterdurbin/godzilla-sim-issue-tracker#284): its own seat's turn is
## "YOUR TURN" and gets the own-turn indicator, the remote seat's is the
## opponent's; a wrong one FAILs. Read from the tracker, not the toast, so
## the user's turn-alert setting (GameSettings, never touched here) does not
## matter. The PASS line counts both.
##
## A screenshot waits at most SHOT_DRAW_TIMEOUT_S for a drawn frame (macOS
## stops drawing while the display is off); a ladder step blocked longer than
## STALL_TIMEOUT_S fails from _tick as "blocked in <step> Ns"
## (hunterdurbin/godzilla-sim-issue-tracker#296).
##
## Every exit path prints a grep-able "[Pilot] PASS"/"[Pilot] FAIL" line BEFORE
## quitting — the orchestrator keys off the log line, never the exit code
## (macOS exit can wedge).

const DEFAULT_PORT := 12191
const DEFAULT_CODE_FILE := "/tmp/gz_pilot_code.txt"
const TICK_S := 0.25
const STALL_TIMEOUT_S := 90.0
const SHOT_DRAW_TIMEOUT_S := 10.0
const TURN_CAP := 100
## claimwin, claimwin-return, drop, rejoin: the dropping side's actions before
## it goes (hunterdurbin/godzilla-sim-issue-tracker#405). One, so the match
## cannot end first: the joiner acts by turn 2, long before any monster can
## have invaded across all eight zones.
const DRILL_DROP_ACTIONS := 1
const DRILL_DROP_TIMEOUT_S := 120.0
## link-return: the joiner's action counts after which its link drops, and how
## long it stands still before that.
const DRILL_LINK_DROPS: Array[int] = [1, 3]
const DRILL_STANDSTILL_MS := 3000
const MatchLogFile := preload("res://tests/harness/match_log_file.gd")
## claimwin-return: how long the dropped joiner waits for the creator's
## claim, and the creator for the joiner's return.
const DRILL_RETURN_TIMEOUT_S := 80.0
## claimwin-return: how long the creator stays after the joiner is back, so
## the joiner's resync lands before the creator's leaving reaches it.
const DRILL_RETURN_LINGER_S := 5.0
## choice-rejoin with the creator choosing: how long it holds the choice once
## the joiner's board is back, so the ladder there (every TICK_S) sees the wait.
const DRILL_CHOICE_HOLD_S := 5.0
## --reconnect: how long the main menu may take to offer Reconnect.
const RECONNECT_OFFER_TIMEOUT_MS := 20000
# --listen coin-flip seeding (_seed_coin_flip): candidate seeds per match.
const FLIP_SEED_STRIDE := 1000
const FLIP_SEED_TRIES := 64

## --listen lobby progress: LanLobby is driven once per step. ENTER hosts
## (the creator, which then sends its deck) or joins; SEND_DECK is the
## joiner waiting for the connection to send its deck; PRESS_START is the
## creator waiting for the lobby to offer Start.
## Over a relay, AWAIT_ROOM is the creator waiting for its room code.
enum LobbyStep { ENTER, AWAIT_ROOM, SEND_DECK, PRESS_START, DONE }

var is_creator := false
var server_port := DEFAULT_PORT
var rematches_target := 2
var creator_leaves := false
var code_file := DEFAULT_CODE_FILE
var drill := "" # --drill=: "claimwin", "claimwin-return", "drop", "load-drop", "load-rejoin", "load-return", "link-return", "nodraw", "rejoin", "choice-rejoin" or none
var lang := "" # --lang=: the language every prompt must read in
var listen_mode := false
var relay_port := 0 # --relay-port=: 0 = LAN
var public_room := false
var settings_file := "" # --settings=: "" = the user dir's settings.cfg
var by_reconnect := false # --reconnect
var freeze_s := 0.0
var host_chooses_first := false
var seed_base := 42
var shot_dir := ""
var global_timeout_s := 1200.0
var rng := RandomNumberGenerator.new()

var board: Node = null
var end_game: Node = null
var session: GameSession = null

var matches_done := 0
var _busy := false
var _step := "" # what the ladder is awaiting, for the "blocked in" verdict
var _step_since_ms := 0
var _finished := false
var _japanese := RegEx.create_from_string("[\\x{3040}-\\x{30FF}\\x{4E00}-\\x{9FFF}]")
var _exiting := false
var _end_panel_seen := false
var _leave_drill_done := false
var _deck_change_done := false
var _claim_pressed := false
var _actions_this_match := 0
var _actions_total := 0
var _fallbacks := 0
var _shots_taken := {}
var _shot_counter := 0
var _start_ms := 0
var _board_hook_ms := 0
var _last_fingerprint := ""
var _last_progress_ms := 0
var _settings_shaped := false
var _viewers_drill_done := false
var _final_wait_ticks := 0
var _nodraw_done := false
var _lobby_step := LobbyStep.ENTER
var _lobby_deck := ""
var _load_drop_done := false
var _link_drops := 0 # link-return: how many the joiner has had
var _rematch_wait_logged := 0 # the match whose "asks second" line is out
var _awaiting_rematch_state := false # a client's reset seen, its next state not yet
var _decks_logged_for := 0 # the TurnManager whose seats' decks are logged
# Counted for the PASS line, so a runner can tell what a run reached.
var _first_player_choices := 0
var _first_player_pending_seen := false # this board has shown the choice or the wait
var _opponent_dropped := false # the reconnect overlay has been up
var _confirmations := 0
var _prompts_read := {} # --lang: each prompt text checked, once
var _prompts_misread := 0 # --lang: those in another language
var _own_turn_announcements := 0
var _opponent_turn_announcements := 0
var _announced_seat := -1 # the turn seat last checked by _check_turn_announcement
# claimwin-return: the joiner's drop and return, and the creator's wait.
enum ReturnStep { PLAYING, DROPPED, RECONNECTING }
var _return_step := ReturnStep.PLAYING
var _dropped_at_ms := 0 # joiner: when it closed its link
var _claim_handed_off := false # creator: the .claimed file is written
var _handoff_at_ms := 0 # creator: when it wrote it
var _joiner_back_at_ms := 0 # creator: when the joiner's return was seen (also choice-rejoin)
var _return_panel_checked := false # joiner: its end panel was checked
# drop
var _replays_before: Array[String] = [] # the replay files there were at the start
var _drop_panel_checked := false


func _ready() -> void:
	_start_ms = Time.get_ticks_msec()
	# Card flights Off whatever the user's settings.cfg says
	# (hunterdurbin/godzilla-sim-issue-tracker#239 row 6).
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	var args := OS.get_cmdline_user_args()
	is_creator = "--create" in args
	var seed_val := 42
	for arg in args:
		if arg.begins_with("--port="):
			server_port = int(arg.get_slice("=", 1))
		elif arg.begins_with("--seed="):
			seed_val = int(arg.get_slice("=", 1))
		elif arg.begins_with("--rematches="):
			rematches_target = maxi(0, int(arg.get_slice("=", 1)))
		elif arg.begins_with("--codefile="):
			code_file = arg.get_slice("=", 1)
		elif arg.begins_with("--drill="):
			drill = arg.get_slice("=", 1)
		elif arg.begins_with("--lang="):
			lang = arg.get_slice("=", 1)
		elif arg.begins_with("--shots="):
			shot_dir = arg.get_slice("=", 1)
		elif arg == "--listen":
			listen_mode = true
		elif arg.begins_with("--relay-port="):
			relay_port = int(arg.get_slice("=", 1))
		elif arg == "--public-room":
			public_room = true
		elif arg.begins_with("--settings="):
			settings_file = arg.get_slice("=", 1)
		elif arg == "--reconnect":
			by_reconnect = true
		elif arg.begins_with("--freeze="):
			freeze_s = float(arg.get_slice("=", 1))
		elif arg == "--first-chooser=host":
			host_chooses_first = true
		elif arg == "--creator-leaves":
			creator_leaves = true
	if not lang.is_empty():
		TranslationServer.set_locale(lang) # not GameSettings.set_locale: it saves
	if shot_dir.is_empty():
		shot_dir = OS.get_environment("SMOKE_SHOT_DIR")
	if not shot_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(shot_dir)
	seed_base = seed_val
	rng.seed = seed_val + (0 if is_creator else 1)
	if drill.begins_with("claimwin") or drill == "drop":
		rematches_target = 0
		global_timeout_s = 600.0
	if drill == "drop":
		_replays_before = _replay_paths()

	# Runtime-only quiet: bus mute is never persisted (GameSettings fields are
	# deliberately NOT touched — save_reconnect_session() writes the whole cfg).
	AudioServer.set_bus_mute(0, true)
	if GameSettings.use_mobile_layout:
		_log("WARNING: mobile layout is on in settings — board drive assumes desktop")

	if not settings_file.is_empty():
		GameSettings.settings_path = settings_file
		if by_reconnect:
			GameSettings._load()

	if listen_mode:
		# The lobby replaces the boot scene; the tick loop drives it.
		if relay_port > 0:
			NetworkManager.relay_host = "127.0.0.1"
			NetworkManager.relay_port = relay_port
			if is_creator and FileAccess.file_exists(code_file):
				DirAccess.remove_absolute(code_file)
		get_tree().change_scene_to_file.call_deferred(_first_scene())
		_start_tick()
		return

	if is_creator:
		for path: String in [code_file, _claimed_file()]:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)

	NetworkManager.server_host = "127.0.0.1"
	NetworkManager.server_port = server_port
	NetworkManager.server_room_created.connect(_on_room_created)
	NetworkManager.server_seated.connect(_on_seated)
	NetworkManager.server_error.connect(_on_server_error)

	var err: Error = await NetworkManager.connect_to_server()
	if err != OK:
		_fail("connect_to_server failed: %d" % err)
		return
	_log("connected (%s)" % ("creator" if is_creator else "joiner"))

	if is_creator:
		NetworkManager.create_room(false, "")
	else:
		var code := await _wait_for_code_file()
		if code.is_empty():
			_fail("no room code file after timeout")
			return
		NetworkManager.join_room(code)

	_start_tick()


func _first_scene() -> String:
	if by_reconnect:
		return "res://scenes/menus/MainMenu.tscn"
	if public_room:
		return "res://scenes/lobby/PublicLobby.tscn"
	return "res://scenes/lobby/OnlineLobby.tscn" if relay_port > 0 else "res://scenes/lobby/LanLobby.tscn"


func _start_tick() -> void:
	var tick := Timer.new()
	tick.wait_time = TICK_S
	tick.timeout.connect(_tick)
	add_child(tick)
	tick.start()


## Name the step the ladder is about to await, for _tick's "blocked in".
func _at(step: String) -> void:
	_step = step
	_step_since_ms = Time.get_ticks_msec()


func _log(msg: String) -> void:
	print("[Pilot %s] %s" % ["creator" if is_creator else "joiner", msg])


func _on_room_created(code: String) -> void:
	_log("room created: %s" % code)
	var f := FileAccess.open(code_file, FileAccess.WRITE)
	f.store_string(code)
	f.close()


func _on_server_error(code: String) -> void:
	if _finished or _exiting:
		return
	_fail("server error: %s" % code)


func _wait_for_code_file() -> String:
	for i in range(120):
		if FileAccess.file_exists(code_file):
			var f := FileAccess.open(code_file, FileAccess.READ)
			var code := f.get_as_text().strip_edges()
			f.close()
			if not code.is_empty():
				return code
		await get_tree().create_timer(0.25).timeout
	return ""


## Seat granted: submit a seeded-random VALIDATED deck (user decklists vary in
## legality — the server rejects invalid ones, so filter locally first).
func _on_seated(_room: String, pid: int) -> void:
	if board != null:
		return # a mid-match reconnect's re-seat (claimwin-return): no deck
	var deck := _pick_valid_deck("")
	if deck.is_empty():
		_fail("no valid decklist available")
		return
	DecklistManager.select_deck_for_player(pid, deck)
	NetworkManager.send_deck_to_server(deck)
	_log("seated as player %d, sent deck '%s'" % [pid, deck])


## Random decklist that passes FormatValidator for `format`,
## excluding `exclude`; "" when none passes. A fresh machine has the
## decklists DecklistManager seeds, which this loop validates like any other
## (hunterdurbin/godzilla-sim-issue-tracker#105): no fallback, since any
## deck it could name has just failed validation and the server would
## reject it.
func _pick_valid_deck(exclude: String, format: String = NetworkManager.format) -> String:
	var valid: Array[String] = []
	for deck_name in DecklistManager.get_all_decklists():
		if deck_name == exclude:
			continue
		var data := DecklistManager.load_decklist(deck_name)
		if data.is_empty():
			continue
		var errors := FormatValidator.validate(
			format, data.get("monster", []), data.get("main", []))
		if errors.is_empty():
			valid.append(deck_name)
	if valid.is_empty():
		return ""
	return valid[rng.randi() % valid.size()]


## --listen: drive the real LanLobby. The creator hosts on server_port
## (ENet, seat 0), sends its deck, and presses Start once the lobby offers
## it (the joiner connected, versions agreed, the joiner's deck in); the
## joiner joins 127.0.0.1 and sends its deck once connected. A deck is
## "clicked" by emitting deck_selected, as a row click does, so the user's
## remembered lobby deck (deck_select.cfg) is neither used nor overwritten.
## Over a relay the same steps drive OnlineLobby: the creator's room code
## goes to the joiner through the code file.
func _drive_lobby() -> void:
	if by_reconnect:
		_press_reconnect()
		return
	if public_room:
		_drive_public_lobby()
		return
	var lobby: Node = get_node_or_null("/root/OnlineLobby" if relay_port > 0 else "/root/LanLobby")
	if lobby == null:
		return
	match _lobby_step:
		LobbyStep.ENTER:
			# A remembered selection would go out before the pilot's own pick.
			lobby.deck_select.clear_selection()
			if relay_port > 0:
				await _enter_relay_lobby(lobby)
			elif is_creator:
				_lobby_step = LobbyStep.PRESS_START
				lobby.port_edit.text = str(server_port)
				lobby.host_button.pressed.emit()
				if not NetworkManager.is_host():
					_fail("LAN host on port %d failed" % server_port)
					return
				_log("lobby: hosting on port %d" % server_port)
				_send_lobby_deck(lobby)
			else:
				_lobby_step = LobbyStep.SEND_DECK
				lobby.ip_edit.text = "127.0.0.1"
				lobby.join_port_edit.text = str(server_port)
				lobby.join_button.pressed.emit()
				_log("lobby: joining 127.0.0.1:%d" % server_port)
		LobbyStep.AWAIT_ROOM:
			if NetworkManager.is_host():
				_lobby_step = LobbyStep.PRESS_START
				_send_lobby_deck(lobby)
				_log("lobby: hosting on relay port %d" % relay_port)
				_on_room_created(NetworkManager.get_game_code())
		LobbyStep.SEND_DECK:
			if NetworkManager.opponent_connected:
				_lobby_step = LobbyStep.DONE
				_send_lobby_deck(lobby)
				if freeze_s > 0.0:
					await get_tree().create_timer(0.05).timeout
					_freeze()
		LobbyStep.PRESS_START:
			if lobby.start_button.visible and not lobby.start_button.disabled:
				_lobby_step = LobbyStep.DONE
				_seed_coin_flip()
				_log("lobby: starting the match")
				lobby.start_button.pressed.emit()


## Over a relay: the creator presses Host, the joiner enters the code from
## the code file and presses Join.
func _enter_relay_lobby(lobby: Node) -> void:
	if is_creator:
		_lobby_step = LobbyStep.AWAIT_ROOM
		lobby.host_button.pressed.emit()
		return
	_lobby_step = LobbyStep.SEND_DECK
	var code := await _wait_for_code_file()
	if code.is_empty():
		_fail("no room code file after timeout")
		return
	lobby.code_edit.text = code
	lobby.join_button.pressed.emit()
	_log("lobby: joining room %s" % code)


## A public room through the real PublicLobby: the creator presses Create, the
## joiner Join on the listed room. The lobbies exchange the decks and start the
## match themselves.
func _drive_public_lobby() -> void:
	var lobby: Node = get_node_or_null("/root/PublicLobby")
	if lobby == null:
		return
	match _lobby_step:
		LobbyStep.ENTER:
			if _lobby_deck.is_empty() and not _pick_public_deck(lobby):
				return
			if is_creator:
				_lobby_step = LobbyStep.AWAIT_ROOM
				NetworkManager.game_starting.connect(_seed_coin_flip, CONNECT_ONE_SHOT)
				lobby.create_button.pressed.emit()
				return
			for button: Button in lobby.room_list.find_children("*", "Button", true, false):
				if not button.disabled and not button.is_queued_for_deletion():
					_lobby_step = LobbyStep.SEND_DECK
					lobby.decks.changed.connect(_on_public_deck_picked.bind(lobby.decks))
					_log("lobby: joining a public room")
					button.pressed.emit()
					return
			if not lobby.refresh_button.disabled:
				lobby.refresh_button.pressed.emit()
		LobbyStep.AWAIT_ROOM:
			if NetworkManager.is_host():
				_lobby_step = LobbyStep.DONE
				_log("lobby: hosting on relay port %d (public)" % relay_port)


## A public room's joiner sends its deck when the host asks, and START comes a
## few frames later: freeze as soon as the deck is on the wire.
func _on_public_deck_picked(decks: LobbyDecks) -> void:
	if _lobby_step != LobbyStep.SEND_DECK or decks.own_state() != DeckCheck.State.LEGAL:
		return
	_lobby_step = LobbyStep.DONE
	if freeze_s > 0.0:
		await get_tree().process_frame
		await get_tree().process_frame
		_freeze()


func _pick_public_deck(lobby: Node) -> bool:
	const FORMAT := "unrestricted"
	for i in FormatValidator.FORMATS.size():
		if FormatValidator.FORMATS[i]["id"] == FORMAT:
			lobby.mode_dropdown.select(i)
	_lobby_deck = _pick_valid_deck("", FORMAT)
	if _lobby_deck.is_empty():
		_fail("no valid decklist available")
		return false
	lobby.deck_select.persist_key = "" # the user's remembered pick stays
	lobby.deck_select.select_deck(_lobby_deck)
	lobby.deck_select.deck_selected.emit(_lobby_deck)
	return true


## --reconnect: the main menu offers the lost process's match; press
## Reconnect, and Retry after a failure (someone else may hold the seat).
func _press_reconnect() -> void:
	var menu: Node = get_node_or_null("/root/MainMenu")
	if menu == null:
		return
	for button: Button in menu.find_children("*", "Button", true, false):
		if button.text == tr("STR_MENU_RETRY") and not button.disabled:
			var status: Label = button.get_parent().get_parent().get_child(-2)
			_log("menu: '%s'; retrying" % status.text)
		elif button.text != tr("STR_MENU_RECONNECT") or button.disabled:
			continue
		# The menu's own pick for a solo game is not this match's deck.
		DecklistManager.select_deck_for_player(1, _pick_valid_deck(""))
		_lobby_step = LobbyStep.DONE
		_log("menu: pressing Reconnect")
		button.pressed.emit()
		return
	if _lobby_step == LobbyStep.ENTER and Time.get_ticks_msec() - _start_ms > RECONNECT_OFFER_TIMEOUT_MS:
		_fail("the main menu offers no Reconnect")


## --freeze: once the deck is on the wire, stop the main thread, as a slow
## load does. The host's START waits unread meanwhile. load-drop, load-rejoin:
## the process dies there, with no goodbye to the host (with --settings,
## load-rejoin dies in _drop_while_loading).
func _freeze() -> void:
	_log("lobby: frozen for %.1fs" % freeze_s)
	OS.delay_msec(int(freeze_s * 1000.0))
	if drill == "load-drop" or drill == "load-rejoin" and settings_file.is_empty():
		_log("PASS (drill: died while the match started)")
		OS.kill(OS.get_process_id())
	_log("lobby: running again")


## load-return, load-rejoin: START is in (the lobby is gone and the board not
## there yet): close the relay link as a lost connection does, or die.
func _drop_while_loading() -> void:
	if _load_drop_done or freeze_s <= 0.0 or _lobby_step != LobbyStep.DONE \
			or get_tree().current_scene != null:
		return
	_load_drop_done = true
	if drill == "load-rejoin":
		_log("PASS (drill: died while the board loads)")
		OS.kill(OS.get_process_id())
	_log("drill: dropping the link while the board loads")
	(multiplayer.multiplayer_peer as RelayMultiplayerPeer)._ws.close()


## link-return, joiner side, just after an action of DRILL_LINK_DROPS: the
## process stands still while the host's messages come in, then the link closes
## with them unread, as when an app hangs or sleeps. The board's own loop
## reconnects.
func _drop_link_unread() -> void:
	if _link_drops >= DRILL_LINK_DROPS.size() or _actions_total < DRILL_LINK_DROPS[_link_drops]:
		return
	_link_drops += 1
	_log("drill: the link drops after %d actions, the log at %d entries" % [
			_actions_total, board.log_chat.log_tokens.size()])
	OS.delay_msec(DRILL_STANDSTILL_MS)
	(multiplayer.multiplayer_peer as RelayMultiplayerPeer)._ws.close(-1)


func _send_lobby_deck(lobby: Node) -> void:
	var deck := _pick_valid_deck("")
	if deck.is_empty():
		_fail("no valid decklist available")
		return
	_lobby_deck = deck
	lobby.deck_select.deck_selected.emit(deck)
	_log("lobby: sent deck '%s'" % deck)


## --listen host: seed the global RNG just before a match's coin flip
## (MatchHost.begin's `randi() % 2`; 0 = seat 0, the host) so a run
## reaches both first-player branches: the client wins the flip on odd
## matches, the host on even ones (--first-chooser=host: the reverse). Between this seed and the flip only
## MatchFactory's two main-deck shuffles draw from the global RNG
## (Array.shuffle: size - 1 draws, decks of the format's fixed size), so
## each candidate from ($SEED + the match index) * FLIP_SEED_STRIDE up is
## replayed — seed, the two shuffles, the flip — until one lands on the
## wanted side; the runner checks both sides chose.
func _seed_coin_flip() -> void:
	if not (listen_mode and is_creator):
		return
	var match_index := matches_done + 1
	var host_wanted := (match_index % 2 == 0) != host_chooses_first
	var shuffle_size := _main_deck_size(_lobby_deck)
	for k in range(FLIP_SEED_TRIES):
		var candidate := (seed_base + match_index) * FLIP_SEED_STRIDE + k
		seed(candidate)
		for _seat in range(2):
			var deck := range(shuffle_size)
			deck.shuffle()
		if (randi() % 2 == 0) == host_wanted:
			seed(candidate)
			_log("coin flip: seed %d, the %s should choose (match %d)" % [
				candidate, "host" if host_wanted else "client", match_index])
			return
	_log("coin flip: no seed of %d tries lands it, left unseeded (match %d)" % [
		FLIP_SEED_TRIES, match_index])


## The card count of decklist `deck_name`'s main deck.
func _main_deck_size(deck_name: String) -> int:
	var count := 0
	for entry in DecklistManager.load_decklist(deck_name).get("main", []):
		count += int(entry.get("quantity", 0))
	return count


## --listen host: once per match (each new TurnManager), log the deck each
## seat's PlayerState starts with, so the runner can check a rematch's
## changed deck is the one its seat plays. Polled every frame: no play has
## moved a card out of the deck + hand or ranked the monster up yet.
func _log_match_decks() -> void:
	if not is_instance_valid(session) or session.turn_manager == null:
		return
	var tm_id := session.turn_manager.get_instance_id()
	if tm_id == _decks_logged_for:
		return
	_decks_logged_for = tm_id
	for player in session.turn_manager.game_state.players:
		_log("match %d seat %d starts with '%s' cards=%s" % [
			matches_done + 1, player.player_id,
			DecklistManager.get_player_deck_name(player.player_id), _player_deck_token(player)])


## A seat's starting deck as a token: its monster card and monster deck, its
## main deck and hand (_deck_token).
func _player_deck_token(player: PlayerState) -> String:
	var monster_ids: Array[String] = []
	if not player.current_monster.is_empty():
		monster_ids.append(CardUtils.base_id(player.current_monster))
	for card in player.monster_deck:
		monster_ids.append(CardUtils.base_id(card))
	var main_ids: Array[String] = []
	for card in player.main_deck + player.hand:
		main_ids.append(CardUtils.base_id(card))
	return _deck_token(monster_ids, main_ids)


## Decklist `deck_name` as a token (_deck_token).
func _decklist_token(deck_name: String) -> String:
	var data := DecklistManager.load_decklist(deck_name)
	return _deck_token(_entry_ids(data.get("monster", [])), _entry_ids(data.get("main", [])))


## A decklist section's card numbers, one per copy.
func _entry_ids(entries: Array) -> Array[String]:
	var ids: Array[String] = []
	for entry in entries:
		for _copy in range(int(entry.get("quantity", 0))):
			ids.append(str(entry.get("card_number", "")))
	return ids


## A deck as one comparable token: its sorted monster and main card ids,
## hashed. Copies of a card share an id (CardUtils.base_id).
func _deck_token(monster_ids: Array[String], main_ids: Array[String]) -> String:
	monster_ids.sort()
	main_ids.sort()
	var joined := "%s|%s" % [
			",".join(PackedStringArray(monster_ids)), ",".join(PackedStringArray(main_ids))]
	return joined.md5_text().left(12)


## The match's turn number, asked of the session's MatchView: the engine's
## on a host, the broadcast one on a client.
func _turn_number() -> int:
	return session.match.turn_number()


# --- Tick loop -------------------------------------------------------------

func _process(_delta: float) -> void:
	if drill in ["load-return", "load-rejoin"] and not is_creator:
		_drop_while_loading()
	if listen_mode and is_creator:
		_log_match_decks()
	# Every frame: the ladder, parked on an await, can miss a quick return.
	if board != null and is_instance_valid(board) and board.reconnect \
			and board.reconnect.is_overlay_active():
		_opponent_dropped = true


func _tick() -> void:
	if _finished:
		return
	if _busy:
		# The ladder is parked on an await: its own watchdog cannot run.
		var blocked_s := (Time.get_ticks_msec() - _step_since_ms) / 1000.0
		if blocked_s > STALL_TIMEOUT_S:
			_fail("blocked in %s %ds" % [_step, int(blocked_s)])
		return
	if Time.get_ticks_msec() - _start_ms > global_timeout_s * 1000.0:
		_fail("global timeout (%ds)" % int(global_timeout_s))
		return

	if board == null or not is_instance_valid(board):
		if _exiting:
			_busy = true
			_at("exit")
			await _check_exit_landed()
			_busy = false
			return
		if listen_mode:
			_drive_lobby()
		var b := get_node_or_null("/root/GameBoard")
		if b != null:
			board = b
			_hook_board()
		return

	_check_turn_announcement()
	_busy = true
	_at("ladder")
	await _ladder()
	_busy = false


## On a turn change: the tracker calls the pilot's own seat's turn "YOUR
## TURN" (own-turn indicator on) and the remote seat's the opponent's
## (opponent's-turn indicator on), whatever the user's settings.
func _check_turn_announcement() -> void:
	if session == null or session.match == null or _turn_number() < 1:
		return
	var seat: int = session.match.current_seat()
	if seat < 0 or seat == _announced_seat:
		return
	_announced_seat = seat
	var tracker: TurnTrackerModule = board.turn_tracker
	var own: bool = seat == session.table.viewer()
	var text: String = tracker.turn_toast_text(seat)
	var expected: String = tr("STR_GB_YOUR_TURN") if own else tr("STR_GB_OPPONENT_TURN")
	var own_mode: bool = tracker.indicator_applies(seat, GameSettings.IndicatorMode.OWN_TURN)
	var opponent_mode: bool = tracker.indicator_applies(
			seat, GameSettings.IndicatorMode.OPPONENT_TURN)
	if text != expected or own_mode != own or opponent_mode == own:
		_fail("turn of seat %d (viewer %d) announced '%s', expected '%s'" % [
				seat, session.table.viewer(), text, expected])
		return
	if own:
		_own_turn_announcements += 1
	else:
		_opponent_turn_announcements += 1


func _hook_board() -> void:
	end_game = board.end_game
	session = board.get_node("GameSession")
	_board_hook_ms = Time.get_ticks_msec()
	_last_progress_ms = Time.get_ticks_msec()
	_shape_settings()
	_log("hooked GameBoard (local pid %d)" % session.table.viewer())
	if relay_port > 0 and is_creator:
		# A relay host reports its match to the live stats service: not a pilot's.
		session.match_host.upload_stats = _drop_stats_report
	if not NetworkManager.is_host():
		session.match_reset.connect(_on_client_match_reset)
		session.client_state_applied.connect(_on_client_state_applied)


## Choice-rejoin drill, the creator's own choice: the joiner died, is back
## (the reconnect overlay went) and has had time to show the wait.
func _joiner_has_seen_the_wait() -> bool:
	if not _opponent_dropped:
		return false
	if _joiner_back_at_ms == 0:
		_joiner_back_at_ms = Time.get_ticks_msec()
	return (Time.get_ticks_msec() - _joiner_back_at_ms) / 1000.0 >= DRILL_CHOICE_HOLD_S


func _drop_stats_report(_state: GameState, _winner_id: int, reason: String, _first: int, _elapsed: Array[int],
		_total_ms: int, _is_disconnect: bool, _details: Dictionary) -> void:
	_log("match report kept here (%s)" % reason)


## A client's rematch, seen through its turn label: before the reset (the
## end panel), just after it, and on the next match's first state. The
## label keeps the finished match's turn until that state lands
## (ClientMatchView, hunterdurbin/godzilla-sim-issue-tracker#277): a
## "Turn 0" in the after-reset line is the flash it must not show.
func _on_client_match_reset() -> void:
	_log("rematch %d reset: turn label '%s'" % [matches_done, _turn_label_text()])
	_awaiting_rematch_state = true
	_shot.call_deferred("rematch%d_after_reset" % matches_done)


func _on_client_state_applied() -> void:
	if not _awaiting_rematch_state:
		return
	_awaiting_rematch_state = false
	_log("rematch %d first state: turn label '%s'" % [matches_done, _turn_label_text()])
	_shot.call_deferred("rematch%d_first_state" % matches_done)


func _turn_label_text() -> String:
	return board.turn_tracker.turn_label_text()


## In-memory prompt-settings shaping (tracker dicts are never persisted):
## autos ON so games move; creator keeps draw confirmations OFF-auto so the
## confirmation modal is guaranteed to appear at least once per turn (with
## --listen the joiner too, so the host's confirmation RPC reaches a
## client). Retried from the ladder until the tracker has seeded its
## per-player dicts.
func _shape_settings() -> void:
	if _settings_shaped:
		return
	var settings: Array = board.turn_tracker.player_settings
	var pid: int = session.table.viewer()
	if pid < 0 or pid >= settings.size():
		return
	for key in settings[pid].keys():
		settings[pid][key] = true
	settings[pid]["confirm_main_phase_pass"] = false
	if is_creator or listen_mode:
		settings[pid]["auto_draw"] = false
	_settings_shaped = true


## Post-exit: wait for MainMenu to land (drop: then check the replays), then
## PASS.
func _check_exit_landed() -> void:
	if get_node_or_null("/root/MainMenu") != null:
		if drill == "drop" and is_creator and not await _drop_replay_plays():
			return
		_pass_and_quit()
	elif Time.get_ticks_msec() - _start_ms > global_timeout_s * 1000.0:
		_fail("never reached MainMenu after leaving the board")


# --- Priority ladder -------------------------------------------------------

func _ladder() -> void:
	# Rematch executed: panel hidden while we'd flagged it seen — reset per-match.
	if _end_panel_seen and not board.end_game_panel.visible and not _exiting:
		_end_panel_seen = false
		_actions_this_match = 0
		_log("rematch executing (starting match %d)" % (matches_done + 1))

	_shape_settings()
	_at("watchdog")
	await _watchdog()
	if _finished:
		return

	if _match_ended_before_drop():
		_fail("drill: the match ended before the mid-match drop")
		return

	# Claim-win drill, joiner side: die abruptly mid-game (simulated crash).
	if drill == "claimwin" and not is_creator:
		var alive_s := (Time.get_ticks_msec() - _board_hook_ms) / 1000.0
		if _actions_total >= DRILL_DROP_ACTIONS or alive_s > DRILL_DROP_TIMEOUT_S:
			_log("PASS (drill: dropping abruptly after %d actions)" % _actions_total)
			_finished = true
			AppQuit.quit(get_tree(), 0)
			return

	# Drop drill, the dropping side: the process dies, nothing said first.
	if (drill == "drop" and is_creator == creator_leaves or drill == "rejoin" and not is_creator) \
			and _actions_total >= DRILL_DROP_ACTIONS:
		_log("PASS (drill: dying after %d actions)" % _actions_total)
		_finished = true
		OS.kill(OS.get_process_id())
		return

	# Choice-rejoin drill: the joiner's process dies while its board shows the
	# choice or the wait for the creator's.
	if drill == "choice-rejoin" and not is_creator and board.first_player.choosing:
		await _shot("first_player")
		_log("PASS (drill: dying while the first player is chosen, chooser here=%s)" % (board.first_player.chooser_id >= 0))
		_finished = true
		OS.kill(OS.get_process_id())
		return

	# Claim-win-return drill, joiner side: drop the link, hold off, return.
	if drill == "claimwin-return" and not is_creator and _claimwin_return_joiner():
		return

	# 1. Reconnect overlay (drill: claim the win once the grace elapses)
	var reconnect: Node = board.reconnect
	if reconnect and reconnect.is_overlay_active():
		await _shot("reconnect_overlay")
		if reconnect._claim_btn and reconnect._claim_btn.visible and not _claim_pressed \
				and not drill.ends_with("rejoin") and drill != "link-return":
			_claim_pressed = true
			_log("pressing Claim Win")
			reconnect._claim_btn.pressed.emit()
		return

	# 2. End-game panel / rematch machine
	if board.end_game_panel.visible:
		_at("handle_end_game")
		await _handle_end_game()
		return

	# The host's screen while the frozen client's board loads.
	if freeze_s > 0.0 and is_creator and matches_done == 0 and session.match_host.chooser() < 0 \
			and not session.match_host.has_first_player():
		await _shot("client_loading")
		return

	# 3. First-player (coin flip) choice
	if board.first_player.choosing and not _first_player_pending_seen:
		_first_player_pending_seen = true
		_log("first player: this board %s" % ("chooses" if session.table.viewer() == board.first_player.chooser_id else "waits"))
	var fp_container: Node = board.action_panel.get_node_or_null("FirstPlayerContainer")
	if fp_container != null and board.first_player.choosing:
		if drill == "choice-rejoin" and is_creator and not _joiner_has_seen_the_wait():
			return
		var buttons: Array = []
		for child in fp_container.get_children():
			if child is Button:
				buttons.append(child)
		if buttons.size() >= 2:
			await _shot("first_player")
			var pick: int = rng.randi() % 2
			_first_player_choices += 1
			_log("first-player choice: %s" % ("go first" if pick == 0 else "go second"))
			buttons[pick].pressed.emit()
		return

	_check_prompt_language()

	# 4. Deck search overlay
	if board.deck_search_overlay.visible:
		await _shot("deck_search")
		_drive_deck_search()
		return

	# 5. Deck arrange overlay (keep the given order — confirm)
	if board.deck_arrange_overlay.visible:
		await _shot("deck_arrange")
		if not board.deck_arrange_confirm.disabled:
			board.deck_arrange_confirm.pressed.emit()
		return

	# 6. Card select overlay
	if board.card_pool_select_overlay.visible:
		await _shot("card_select")
		_at("drive_card_select")
		await _drive_card_select()
		return

	# 7. Monster rank-up (mandatory pick inside the monster-deck viewer)
	if board.monster_deck_view_overlay.rankup_selecting:
		await _shot("monster_rankup")
		_drive_rankup()
		return

	# 8. Cards revealed (dismiss resolves the effect)
	if board.zone_stack_view_overlay.visible and board.zone_stack_view_overlay._revealed_active:
		await _shot("cards_revealed")
		board.zone_stack_view_overlay.try_close()
		return

	# 9. Choice buttons
	if board.asks.is_open(ChoiceAsk.KIND):
		var offered: Array[int] = board.asks.view.offered
		if offered.is_empty():
			return # Card flights playing: the options come back when they land
		await _shot("choice")
		var idx: int = offered[rng.randi() % offered.size()]
		var buttons: Array[Button] = board.choice_panel.buttons
		_log("choice: option %d of %d" % [idx, buttons.size()])
		buttons[idx].pressed.emit()
		return

	# 10. Hand discard (multi-select then confirm)
	if board.asks.is_open(HandDiscardAsk.KIND):
		await _shot("hand_discard")
		_at("drive_hand_discard")
		await _drive_hand_discard()
		return

	# 11. Hand card selection (single click resolves; sometimes skip)
	if board.asks.is_open(HandCardAsk.KIND):
		await _shot("hand_card_select")
		_drive_hand_card_select()
		return

	# 12. Zone target
	if board.asks.is_open(&"zone_target"):
		await _shot("zone_target")
		_drive_zone_target()
		return

	# 13. Multi-zone target (toggle zones then confirm)
	if board.asks.is_open(&"zones_target"):
		await _shot("zones_target")
		_at("drive_zones_target")
		await _drive_zones_target()
		return

	# 14. Strategy target
	if board.asks.is_open(StrategyTargetAsk.KIND):
		await _shot("strategy_target")
		_drive_strategy_target()
		return

	# 15. Confirmation (draw / next turn) — the board awaits btn_confirm
	if board.awaiting_confirmation and not board.btn_confirm.disabled:
		await _shot("confirmation")
		_confirmations += 1
		board.btn_confirm.pressed.emit()
		return

	# 16. End Main confirmation (only if the user's settings enable it)
	if board.asks.is_open(EndMainConfirmStage.KIND) and not board.btn_confirm.disabled:
		board.btn_confirm.pressed.emit()
		return

	# 17. Mid-action leftovers from a previous tick (an open play stage)
	if board.asks.is_open(ZoneSlotStage.KIND) or board.asks.is_open(StrategySlotStage.KIND):
		_finish_zone_placement()
		return
	if board.asks.is_open(CardPickStage.KIND):
		_at("pick_action_card")
		await _pick_action_card()
		return

	# 18. Main/counter action context
	if board.btn_end_main.visible and not board.btn_end_main.disabled \
			and not board.action_pending \
			and NetworkManager.is_local_player_turn(session.match.current_seat()):
		if not board.action_offers.awaits_action():
			_fail("End Main is offered, but no hand card could be dragged to play it")
			return
		_at("take_action")
		await _take_action()
		if drill == "link-return" and not is_creator:
			_drop_link_unread()
		return


## --lang: every text of the prompt on screen reads in this player's language,
## whichever language the host plays in
## (hunterdurbin/godzilla-sim-issue-tracker#403). The match plays on past one
## that does not, so a run lists them all.
func _check_prompt_language() -> void:
	if lang.is_empty():
		return
	for text: String in _shown_prompt_texts():
		if text.is_empty() or _prompts_read.has(text):
			continue
		_prompts_read[text] = true
		var is_japanese := _japanese.search(text) != null
		var misread := text.contains("STR_") or is_japanese != (lang == "ja")
		if misread:
			_prompts_misread += 1
		_log("prompt %s: '%s'" % ["NOT IN %s" % lang if misread else "reads", text.replace("\n", " / ")])


## What the prompt on screen says: a gallery's title, the choice panel's
## header and buttons, the prompt row, the advance confirmation's button.
func _shown_prompt_texts() -> Array[String]:
	var texts: Array[String] = []
	for overlay: Control in [board.deck_search_overlay, board.deck_arrange_overlay,
			board.card_pool_select_overlay]:
		if overlay.visible:
			texts.append(overlay._prompt.text)
	if board.monster_deck_view_overlay.rankup_selecting:
		texts.append(board.monster_deck_view_overlay._title.text)
	if board.zone_stack_view_overlay.visible and board.zone_stack_view_overlay._revealed_active:
		texts.append(board.zone_stack_view_overlay._title.text)
	if board.asks.is_open(ChoiceAsk.KIND):
		texts.append((board.choice_panel.control().get_node("ChoiceInner/ChoiceHeader") as Label).text)
		for button: Button in board.choice_panel.buttons:
			texts.append(button.text)
	for kind: StringName in [HandDiscardAsk.KIND, HandCardAsk.KIND, &"zone_target", &"zones_target",
			StrategyTargetAsk.KIND]:
		if board.asks.is_open(kind):
			texts.append(board.card_select_prompt.text)
	if board.awaiting_confirmation:
		texts.append(board.layout.confirm_text)
	return texts


## Stall watchdog: any observable progress resets the clock.
func _watchdog() -> void:
	var log_len: int = board.log_view.entry_count() if board.log_view else 0
	var fingerprint := "%d|%d|%d|%d|%s%s%s%s%s|%s|%d" % [
		matches_done, _actions_total, _turn_number(), session.match.current_seat(),
		str(board.deck_search_overlay.visible), str(board.deck_arrange_overlay.visible),
		str(board.card_pool_select_overlay.visible), str(board.end_game_panel.visible),
		str(board.action_prompt_panel.visible),
		str(board.btn_end_main.disabled), log_len,
	]
	var now := Time.get_ticks_msec()
	if fingerprint != _last_fingerprint:
		_last_fingerprint = fingerprint
		_last_progress_ms = now
		return
	if now - _last_progress_ms > STALL_TIMEOUT_S * 1000.0:
		await _shot("stall_%d" % matches_done)
		_fail("stalled %ds; fingerprint=%s busy=%s ask=%s conf=%s" % [
			int(STALL_TIMEOUT_S), fingerprint, str(_busy), str(board.asks.view),
			str(board.awaiting_confirmation),
		])


# --- Prompt drivers ---------------------------------------------------------

func _selectable_grid_cards(grid: Node) -> Array:
	var out: Array = []
	if grid == null:
		return out
	for child in grid.get_children():
		if "is_selectable" in child and child.is_selectable and not child.is_queued_for_deletion():
			out.append(child)
	return out


func _drive_deck_search() -> void:
	var overlay: Node = board.deck_search_overlay
	var selectable := _selectable_grid_cards(overlay._grid)
	var can_skip: bool = board.deck_search_skip.visible
	if selectable.is_empty() or (can_skip and rng.randf() < 0.2):
		if can_skip:
			_log("deck search: skip")
			board.deck_search_skip.pressed.emit()
			return
	if selectable.is_empty():
		_log("deck search: nothing selectable and no skip — waiting")
		return
	var card: Control = selectable[rng.randi() % selectable.size()]
	_log("deck search: picking %s" % str(card.card_data.get("id", "?")))
	card.card_clicked.emit(card)


func _drive_card_select() -> void:
	var overlay: Node = board.card_pool_select_overlay
	var confirm: Button = board.card_pool_select_confirm
	var iterations := 0
	# The pool grid REBUILDS after every click — re-query children each pass.
	while overlay.visible and confirm.disabled and iterations < 24:
		iterations += 1
		var selectable := _selectable_grid_cards(overlay._pool_grid)
		if selectable.is_empty():
			break
		var card: Control = selectable[rng.randi() % selectable.size()]
		card.card_clicked.emit(card)
		await get_tree().process_frame
		await get_tree().process_frame
	if not overlay.visible:
		return
	if not confirm.disabled:
		_log("card select: confirm after %d picks" % iterations)
		confirm.pressed.emit()
	elif board.card_pool_select_skip.visible:
		_log("card select: skip (confirm never enabled)")
		board.card_pool_select_skip.pressed.emit()


func _drive_rankup() -> void:
	var selectable := _selectable_grid_cards(board.monster_deck_view_overlay._grid)
	if selectable.is_empty():
		return
	var card: Control = selectable[rng.randi() % selectable.size()]
	_log("rank-up: picking %s" % str(card.card_data.get("id", "?")))
	card.card_clicked.emit(card)


## Picks offered cards at random until the view's count is met, then
## confirms. The picks are re-read from the view after each press.
func _drive_hand_discard() -> void:
	var view: AskView = board.asks.view
	var hand_mgr: CardManager = board.hand_for(view.hand_pid)
	var guard := 0
	while board.asks.is_open(HandDiscardAsk.KIND) and board.asks.view.picked.size() < view.count \
			and guard < view.count + 8:
		guard += 1
		view = board.asks.view
		var candidates: Array[int] = []
		for i in view.offered:
			if i not in view.picked:
				candidates.append(i)
		if candidates.is_empty():
			break
		hand_mgr.select_card_at(candidates[rng.randi() % candidates.size()])
		await get_tree().process_frame
	if not board.asks.is_open(HandDiscardAsk.KIND):
		return
	view = board.asks.view
	if view.picked.size() == view.count:
		_log("hand discard: confirming %d cards" % view.picked.size())
		board.btn_confirm.pressed.emit()
	else:
		_log("hand discard: could not fill %d picks (offered %s) — waiting" % [
				view.count, str(view.offered)])


func _drive_hand_card_select() -> void:
	var view: AskView = board.asks.view
	if view.can_skip and rng.randf() < 0.25:
		_log("hand card select: skip")
		board.btn_confirm.pressed.emit()
		return
	var cards: Array = view.offered
	if cards.is_empty():
		if view.can_skip:
			board.btn_confirm.pressed.emit()
		return
	var hand_mgr: CardManager = board.hand_for(view.hand_pid)
	var idx: int = cards[rng.randi() % cards.size()]
	_log("hand card select: card %d of hand %d" % [idx, view.hand_pid])
	hand_mgr.select_card_at(idx)


func _drive_zone_target() -> void:
	var view: AskView = board.asks.view
	if view.can_skip and rng.randf() < 0.2:
		_log("zone target: skip")
		board.btn_confirm.pressed.emit()
		return
	var zones: Array = view.offered
	if zones.is_empty():
		if view.can_skip:
			board.btn_confirm.pressed.emit()
		return
	var target_board: Control = board.board_for(view.board_pid)
	var idx: int = zones[rng.randi() % zones.size()]
	_log("zone target: zone %d on board %d" % [idx + 1, view.board_pid])
	target_board.zone_slots[idx].slot_clicked.emit(idx + 1, view.board_pid)


## Picks offered zones at random until the view's count is met, or, for an
## "up to" prompt, a random 0..count of them, then confirms. The picks are
## re-read from the view after each press: a press the prompt ignores (past
## a rank budget, not yet the lowest) is not retried until another pick
## lands, which may make it legal (lowest-first).
func _drive_zones_target() -> void:
	var view: AskView = board.asks.view
	var board_pid: int = view.board_pid
	var target_board: Control = board.board_for(board_pid)
	var want: int = rng.randi_range(0, view.count) if view.up_to else view.count
	var ignored: Array[int] = []
	while board.asks.is_open(&"zones_target") and board.asks.view.picked.size() < want:
		view = board.asks.view
		var candidates: Array[int] = []
		for zone in view.offered:
			if zone not in view.picked and zone not in ignored:
				candidates.append(zone)
		if candidates.is_empty():
			break
		var idx: int = candidates[rng.randi() % candidates.size()]
		var had: int = view.picked.size()
		target_board.zone_slots[idx].slot_clicked.emit(idx + 1, board_pid)
		await get_tree().process_frame
		if board.asks.view.picked.size() > had:
			ignored.clear()
		else:
			ignored.append(idx)
	if not board.asks.is_open(&"zones_target"):
		return
	view = board.asks.view
	if view.up_to or view.picked.size() == view.count:
		_log("zones target: confirming %d zones" % view.picked.size())
		board.btn_confirm.pressed.emit()
	else:
		_log("zones target: stuck at %d of %d picks (offered %s)" % [
				view.picked.size(), view.count, str(view.offered)])


func _drive_strategy_target() -> void:
	var view: AskView = board.asks.view
	var indices: Array = view.offered
	if indices.is_empty():
		return
	var target_board: Control = board.board_for(view.board_pid)
	var idx: int = indices[rng.randi() % indices.size()]
	_log("strategy target: slot %d" % idx)
	# Handler is bound with the strategy index; the two emitted args are unused.
	target_board.strategy_slots[idx].slot_clicked.emit(0, view.board_pid)


# --- Main-phase / counter actions -------------------------------------------

func _take_action() -> void:
	await _shot("board_midgame_m%d" % (matches_done + 1))
	if not _viewers_drill_done:
		_viewers_drill_done = true
		if not await _viewers_drill():
			return

	# Runaway-game valve: concede past the turn cap (creator only, so exactly
	# one side pulls the cord).
	if _turn_number() > TURN_CAP and is_creator:
		_log("turn cap reached — conceding")
		board.btn_concede.pressed.emit()
		return

	var playable: Dictionary = session.match.playable()
	var candidates: Array = []
	if not board.btn_play_battle.disabled and not playable.get("battle_cards", []).is_empty():
		candidates.append(board.btn_play_battle)
	if not board.btn_play_strategy.disabled and not playable.get("strategy_cards", []).is_empty():
		candidates.append(board.btn_play_strategy)
	if not board.btn_gain_rage.disabled and not playable.get("rage_cards", []).is_empty():
		candidates.append(board.btn_gain_rage)
	if not board.btn_play_monster.disabled and not playable.get("monster_cards", []).is_empty():
		candidates.append(board.btn_play_monster)
	if not board.btn_invade.disabled and not playable.get("invade_cards", []).is_empty():
		candidates.append(board.btn_invade)

	# Rising pass chance so games converge instead of grinding value forever.
	var pass_chance := clampf(0.15 + 0.01 * _actions_this_match, 0.15, 0.9)
	if candidates.is_empty() or rng.randf() < pass_chance:
		board.btn_end_main.pressed.emit()
		_count_action()
		return

	var btn: Button = candidates[rng.randi() % candidates.size()]
	btn.pressed.emit()
	await get_tree().process_frame
	if not board.asks.is_open(CardPickStage.KIND):
		# Gated out (turn raced away etc.) — pass next context instead of wedging.
		return
	await _pick_action_card()


## The board's looking on a client: a pile click is BoardInputRouter's
## INSPECT, which LookController opens — except a remote seat's monster
## deck (`TableView.is_remote`). False after a failure (`_fail`).
func _viewers_drill() -> bool:
	var me: int = session.table.viewer()
	var opp: int = session.table.head_to_head_opponent_seat()
	var cases: Array = [
		[board.board_for(me), "discard_clicked", me,
				board.discard_view_overlay, true, "own discard"],
		[board.board_for(me), "monster_deck_clicked", me,
				board.monster_deck_view_overlay, true, "own monster deck"],
		[board.board_for(opp), "discard_clicked", opp,
				board.discard_view_overlay, true, "opponent discard"],
		[board.board_for(opp), "monster_deck_clicked", opp,
				board.monster_deck_view_overlay, false, "opponent monster deck"],
	]
	for c: Array in cases:
		var pboard: Control = c[0]
		var viewer: CardGridViewerUI = c[3]
		pboard.emit_signal(c[1], c[2])
		await get_tree().process_frame
		var shown: bool = viewer.visible
		_log("viewers drill: %s (seat %d remote=%s) shown=%s" % [
				c[5], c[2], session.table.is_remote(c[2]), shown])
		if shown:
			await _shot("viewer_" + str(c[5]).replace(" ", "_"))
			viewer.try_close()
			await get_tree().process_frame
		if shown != c[4]:
			_fail("viewers drill: %s shown=%s, expected %s" % [c[5], shown, c[4]])
			return false
	return true


func _pick_action_card() -> void:
	var active_board: Control = board.board_for(session.match.current_seat())
	if active_board == null or active_board.hand_manager == null:
		board.btn_cancel.pressed.emit()
		return
	var hand_mgr: Node = active_board.hand_manager
	var indices: Array = hand_mgr.selectable_indices
	if indices.is_empty():
		board.btn_cancel.pressed.emit()
		return
	hand_mgr.select_card_at(indices[rng.randi() % indices.size()])
	await get_tree().process_frame
	if board.asks.is_open(ZoneSlotStage.KIND) or board.asks.is_open(StrategySlotStage.KIND):
		_finish_zone_placement()
	_count_action()


## The slot pick of an open play stage: a strategy play's slot (10.5.2.1.3)
## by a click on a free strategy slot, a battle card's zone by the pad's
## gesture on it (the router's pointer path hit-tests a real press).
func _finish_zone_placement() -> void:
	var seat: int = session.match.current_seat()
	var offered: Array[int] = board.asks.view.offered
	if offered.is_empty():
		board.btn_cancel.pressed.emit()
		return
	var pick: int = offered[rng.randi() % offered.size()]
	if board.asks.is_open(StrategySlotStage.KIND):
		_log("strategy play: slot %d" % pick)
		board.board_for(seat).strategy_slots[pick].slot_clicked.emit(0, seat)
		return
	if not board.input_router.ask_gesture(BoardGesture.zone(seat, pick, &"pad")):
		board.btn_cancel.pressed.emit()


func _count_action() -> void:
	_actions_this_match += 1
	_actions_total += 1


# --- End-game / rematch machine ----------------------------------------------

func _handle_end_game() -> void:
	if _exiting:
		return
	if not _end_panel_seen:
		_end_panel_seen = true
		matches_done += 1
		_log("match %d ended (after %d actions this match)" % [matches_done, _actions_this_match])
		if not NetworkManager.is_host():
			_log("rematch %d before reset: turn label '%s'" % [matches_done, _turn_label_text()])
		await _shot("end_game_panel")
		if not _check_rematch_pick_shows_lobby_deck():
			return
		if not NetworkManager.is_host() and GameSettings.has_valid_reconnect_session():
			_fail("a Reconnect would be offered for the match that ended")
			return

	if drill == "claimwin-return":
		if not _claimwin_return_end_panel():
			return

	if (drill == "drop" or drill == "load-drop" and relay_port == 0) and not _check_drop_end_panel():
		return

	# Leave-dialog drill: pop the confirm, screenshot, CANCEL (must not leave).
	if is_creator and not _leave_drill_done and not drill.begins_with("claimwin"):
		_leave_drill_done = true
		board._leave_dialog.popup_centered()
		await get_tree().process_frame
		await get_tree().process_frame
		await _shot("leave_dialog")
		board._leave_dialog.get_cancel_button().pressed.emit()
		await get_tree().process_frame
		_log("leave dialog: opened + cancelled")

	# Opponent already left (or disconnect-ended game): capture and exit.
	if not board.btn_rematch.visible:
		await _shot("opponent_left")
		_exit_to_menu()
		return

	if matches_done > rematches_target:
		# Final match done. One side leaves first (the joiner, or with
		# --creator-leaves the creator); the other waits for the
		# rematch-declined notice (btn_rematch hides) to screenshot it —
		# UNLESS the opponent is already gone (disconnect end / crash),
		# where no decline will ever arrive. Capped wait as a backstop.
		if is_creator != creator_leaves:
			_final_wait_ticks += 1
			if board.end_game.game_ended_by_disconnect or not NetworkManager.opponent_connected \
					or _final_wait_ticks > 120:
				_exit_to_menu()
			return
		await get_tree().create_timer(2.0).timeout
		if _finished or _exiting or board == null or not is_instance_valid(board):
			return
		_exit_to_menu()
		return

	if board.btn_rematch.disabled:
		return # Already requested — waiting for the opponent.

	if _asks_second():
		if not end_game.opponent_rematch_requested:
			if _rematch_wait_logged != matches_done:
				_rematch_wait_logged = matches_done
				_log("rematch %d: waiting for the opponent to ask first" % matches_done)
			return

	if _changes_deck() and not _deck_change_done:
		await _drive_rematch_deck_change()
		_deck_change_done = true

	_seed_coin_flip()
	_log("requesting rematch (%d/%d)" % [matches_done, rematches_target])
	board.btn_rematch.pressed.emit()


## A drill that drops a side mid-match: the end panel is up with that drop
## still to come, so the drill can no longer prove anything, and the other
## side would wait for a claim or a return that never comes. The `drop`
## drill's side left checks its panel's words instead (_check_drop_end_panel).
func _match_ended_before_drop() -> bool:
	if not board.end_game_panel.visible:
		return false
	match drill:
		"claimwin", "claimwin-return":
			# The creator's panel must be its claimed win's.
			return not _claim_pressed if is_creator else _return_step == ReturnStep.PLAYING
		"drop":
			return is_creator == creator_leaves
		"rejoin":
			# The joiner that is to die, or the host that never saw it go.
			return not is_creator or not _opponent_dropped
	return false


## claimwin-return: the file the creator writes once its claimed win shows,
## which the dropped joiner waits for before it reconnects.
func _claimed_file() -> String:
	return code_file + ".claimed"


## claimwin-return, joiner side, until it starts reconnecting. PLAYING:
## after DRILL_DROP_ACTIONS actions, drop the link to the server as a lost
## connection does (the socket closes; the server holds the seat and starts
## the creator's grace), with the reconnect loop held off (`attempting`).
## DROPPED: once the creator has claimed the win (its handoff file), run
## the board's own reconnect loop: token re-seat, then resync. True when
## it handled this tick (the ladder stops there); false while the joiner
## plays on, and from RECONNECTING on.
func _claimwin_return_joiner() -> bool:
	var reconnect: Node = board.reconnect
	match _return_step:
		ReturnStep.PLAYING:
			var alive_s := (Time.get_ticks_msec() - _board_hook_ms) / 1000.0
			if _actions_total < DRILL_DROP_ACTIONS and alive_s <= DRILL_DROP_TIMEOUT_S:
				return false
			_log("drill: dropping the link after %d actions (no reconnect yet)" % _actions_total)
			_return_step = ReturnStep.DROPPED
			_dropped_at_ms = Time.get_ticks_msec()
			reconnect.attempting = true
			NetworkManager.server_peer._ws.close()
		ReturnStep.DROPPED:
			if not FileAccess.file_exists(_claimed_file()):
				if (Time.get_ticks_msec() - _dropped_at_ms) / 1000.0 > DRILL_RETURN_TIMEOUT_S:
					_fail("drill: the creator never claimed the win")
				return true
			if not reconnect.waiting_for_reconnect:
				_fail("drill: the dropped link never reached the reconnect overlay")
				return true
			if board.end_game_panel.visible:
				_fail("drill: the end panel showed before the joiner reconnected")
				return true
			_log("drill: the creator claimed the win; reconnecting")
			_return_step = ReturnStep.RECONNECTING
			reconnect.attempting = false
			reconnect._attempt_server_reconnect()
		ReturnStep.RECONNECTING:
			return false
	return true


## claimwin-return, on the end panel. The creator (its claimed win) hands
## the claim off to the joiner, then waits for the joiner's return before
## leaving (DRILL_RETURN_LINGER_S after it); the joiner checks its panel
## reads the creator's win by disconnect. False while the creator still
## waits.
func _claimwin_return_end_panel() -> bool:
	var win_label: Label = board.end_game_panel.get_node_or_null("VBox/WinLabel")
	var text := win_label.text if win_label else ""
	if is_creator:
		if not _claim_handed_off:
			_claim_handed_off = true
			_handoff_at_ms = Time.get_ticks_msec()
			_log("drill: claimed win shows '%s'; handing off" % text.replace("\n", " / "))
			var f := FileAccess.open(_claimed_file(), FileAccess.WRITE)
			f.store_string("claimed")
			f.close()
		if _joiner_back_at_ms == 0:
			# (Once back, the joiner may leave again before the linger ends.)
			if not NetworkManager.opponent_connected:
				if (Time.get_ticks_msec() - _handoff_at_ms) / 1000.0 > DRILL_RETURN_TIMEOUT_S:
					_fail("drill: the joiner never came back")
				return false
			_joiner_back_at_ms = Time.get_ticks_msec()
			_log("drill: the joiner is back (rematch shown=%s)" % board.btn_rematch.visible)
		return (Time.get_ticks_msec() - _joiner_back_at_ms) / 1000.0 >= DRILL_RETURN_LINGER_S
	if _return_panel_checked:
		return true
	_return_panel_checked = true
	var reason := GameLog.render_reason(TurnManager.REASON_OPPONENT_DISCONNECTED)
	var winner := GameLog.player_name(session.table.head_to_head_opponent_seat())
	_log("drill: end panel after reconnect reads '%s'" % text.replace("\n", " / "))
	if not (reason in text and winner in text):
		_fail("drill: the end panel lacks the result (want '%s' and '%s')" % [winner, reason])
		return false
	return true


## drop, and load-drop on LAN, the side left: its end panel reads the disconnect alone, with no
## Rematch. False after a FAIL.
func _check_drop_end_panel() -> bool:
	if _drop_panel_checked:
		return true
	_drop_panel_checked = true
	var win_label: Label = board.end_game_panel.get_node("VBox/WinLabel")
	_log("drill: end panel reads '%s' (rematch shown=%s)" % [
			win_label.text.replace("\n", " / "), board.btn_rematch.visible])
	if win_label.text != tr("STR_GB_OPPONENT_DISCONNECTED") or board.btn_rematch.visible:
		_fail("drill: want '%s' and no Rematch" % tr("STR_GB_OPPONENT_DISCONNECTED"))
		return false
	return true


func _replay_paths() -> Array[String]:
	var paths: Array[String] = []
	for entry in ReplayData.list_replays():
		paths.append(entry["path"])
	return paths


## drop, the host left alone: the match left one replay, this seat its winner
## by the disconnect, and the replay viewer steps it from its first snapshot
## to its last, which names the winner. False after a FAIL.
func _drop_replay_plays() -> bool:
	var added := _replay_paths().filter(func(path: String) -> bool: return path not in _replays_before)
	if added.size() != 1:
		_fail("drill: %d replays saved, want 1" % added.size())
		return false
	var replay := ReplayData.load_from_file(added[0])
	if replay == null or replay.winner_id != 0 or replay.win_reason != TurnManager.REASON_OPPONENT_DISCONNECTED:
		_fail("drill: the replay does not end on the disconnect with the host as winner")
		return false
	ReplayData.pending_replay = replay
	get_tree().change_scene_to_file("res://scenes/replay/ReplayViewer.tscn")
	while get_node_or_null("/root/ReplayViewer") == null:
		await get_tree().process_frame
	var viewer: Node = get_node("/root/ReplayViewer")
	var steps := 1
	while not viewer.next_button.disabled:
		viewer.next_button.pressed.emit()
		steps += 1
		await get_tree().process_frame
	await _shot("replay_end")
	var title: String = viewer.turn_label.text
	_log("drill: replay stepped %d of %d snapshots, ends '%s'" % [steps, replay.snapshots.size(), title])
	if steps != replay.snapshots.size() or not title.ends_with(
			tr("STR_RV_GAME_OVER_FMT") % replay.player_names[0]):
		_fail("drill: the replay did not play to its end")
		return false
	return true


## --listen: whether this side asks for the coming rematch second, after
## the other side's request lands. The host starts a rematch from two
## places — on the client's request when the host asked first (rematch 1,
## 3, ...: matches_done odd), and on its own press when the client asked
## first (rematch 2, 4, ...) — so the sides take turns asking first.
func _asks_second() -> bool:
	if not listen_mode:
		return false
	var host_asks_first := matches_done % 2 == 1
	return is_creator != host_asks_first


## Whether this side changes its deck for the coming rematch, through the
## real EndGamePanel deck select: the creator on the SECOND rematch; with
## --listen the joiner on the first (the host's rematch-with-deck handler).
func _changes_deck() -> bool:
	if is_creator:
		return matches_done == 2
	return listen_mode and matches_done == 1


## --listen, the first match end: the client's rematch pick shows the deck
## it sent from the lobby, which its lobby records for its own seat
## (hunterdurbin/godzilla-sim-issue-tracker#356). False after a FAIL.
func _check_rematch_pick_shows_lobby_deck() -> bool:
	if not listen_mode or NetworkManager.is_host() or matches_done != 1:
		return true
	var rds: Control = end_game.rematch_deck_select
	if rds == null or not rds.visible:
		_log("rematch pick check: deck select not offered — skipping")
		return true
	var shown: String = rds.current_selection
	_log("rematch pick shows '%s' (lobby deck '%s')" % [shown, _lobby_deck])
	if shown != _lobby_deck:
		_fail("the client's rematch pick shows '%s', not its lobby deck '%s'" % [shown, _lobby_deck])
		return false
	return true


func _drive_rematch_deck_change() -> void:
	var rds: Control = end_game.rematch_deck_select
	if rds == null or not rds.visible:
		_log("deck change: rematch deck select not available — skipping")
		return
	var current := DecklistManager.get_player_deck_name(session.table.viewer())
	var target := _pick_valid_deck(current)
	if target.is_empty():
		_log("deck change: no alternative valid deck — skipping")
		return

	# Open the real expanded picker for the screenshot, then select through it.
	var inner: Node = null
	if rds._picker_button != null:
		rds._picker_button.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
		await _shot("rematch_deck_select")
		if rds._active_overlay != null:
			inner = _find_deck_list_view(rds._active_overlay, rds)
	if inner != null:
		_log("deck change: '%s' -> '%s' (via picker overlay)" % [current, target])
		inner.deck_selected.emit(target)
	else:
		_fallbacks += 1
		_log("FALLBACK deck change: '%s' -> '%s' (direct select_deck)" % [current, target])
		if rds._active_overlay != null:
			rds._active_overlay.queue_free()
		rds.select_deck(target)
		rds.deck_selected.emit(target)
	# The deck this seat must start the next match with (_log_match_decks).
	_log("rematch deck: seat %d match %d '%s' cards=%s" % [
		session.table.viewer(), matches_done + 1, target, _decklist_token(target)])
	await get_tree().process_frame


func _find_deck_list_view(root: Node, exclude: Node) -> Node:
	for child in root.get_children():
		if (child != exclude and child.has_method("select_deck")
				and child.has_signal("deck_selected")):
			return child
		var found := _find_deck_list_view(child, exclude)
		if found != null:
			return found
	return null


func _exit_to_menu() -> void:
	if not _check_match_log():
		return
	_exiting = true
	_log("leaving to main menu")
	board.btn_end_menu.pressed.emit()


## Before leaving: the match's log goes to the shots dir as match_log.txt, for
## the runner to compare the two sides', and the connection lines in it must be
## this screen's own, and no row may call the opponent by the name a board has
## before the host's names come. A player-hosted match's host tells only of its opponent's
## link and its client only of its own; a dedicated server's client of both.
func _check_match_log() -> bool:
	var entries: Array = board.log_chat.log_tokens
	if not shot_dir.is_empty():
		MatchLogFile.save(shot_dir.path_join("match_log.txt"), entries)
	var own := MatchLogFile.count(entries, MatchLogFile.OWN_CONNECTION_TYPES)
	var opponents := MatchLogFile.count(entries, MatchLogFile.OPPONENT_CONNECTION_TYPES)
	_log("match log: %d entries, connection lines: own %d, opponent's %d" % [entries.size(), own, opponents])
	if listen_mode and (own if is_creator else opponents) > 0:
		_fail("the log holds the other screen's connection lines")
		return false
	var opponent: int = session.table.head_to_head_opponent_seat()
	var placeholder := "Player %d" % (opponent + 1)
	for line: String in board.log_view.plain_lines():
		if placeholder in line and not placeholder in GameLog.player_name(opponent):
			_fail("a log row calls the opponent '%s', not '%s': %s" % [placeholder, GameLog.player_name(opponent), line])
			return false
	return true


# --- Screenshots / exit ------------------------------------------------------

func _shot(kind: String) -> void:
	if shot_dir.is_empty() or _shots_taken.has(kind):
		return
	_shots_taken[kind] = true
	var outer_step := _step
	var outer_since_ms := _step_since_ms
	_at("shot %s" % kind)
	# Race the drawn frame against a timer: a window that is not drawing
	# never emits frame_post_draw (#296). Both resolve one _DrawWait, so the
	# await always returns and no connection outlives it.
	var wait := _DrawWait.new()
	var wait_start_ms := Time.get_ticks_msec()
	var drill_withhold_draw := drill == "nodraw" and board != null and not _nodraw_done
	if drill_withhold_draw:
		_nodraw_done = true
		_log("drill: the draw for shot %s never comes" % kind)
	else:
		RenderingServer.frame_post_draw.connect(wait.resolve.bind(true), CONNECT_ONE_SHOT)
	get_tree().create_timer(SHOT_DRAW_TIMEOUT_S).timeout.connect(wait.resolve.bind(false))
	if not wait.fired:
		await wait.done
	for c: Dictionary in RenderingServer.frame_post_draw.get_connections():
		if c["callable"].get_object() == wait:
			RenderingServer.frame_post_draw.disconnect(c["callable"])
	_step = outer_step
	_step_since_ms = outer_since_ms
	if not wait.drawn:
		_log("shot skipped: window not drawing (%s, %.0fs)" % [kind, SHOT_DRAW_TIMEOUT_S])
		return
	var img := get_viewport().get_texture().get_image()
	_shot_counter += 1
	var role := "creator" if is_creator else "joiner"
	var path := "%s/%s_%02d_%s.png" % [shot_dir, role, _shot_counter, kind]
	img.save_png(path)
	_log("shot: %s (%dms: draw + save)" % [path.get_file(), Time.get_ticks_msec() - wait_start_ms])


func _pass_and_quit() -> void:
	if _finished:
		return
	# A drill may end its match before any prompt.
	if _prompts_misread > 0 or (not lang.is_empty() and drill.is_empty() and _prompts_read.is_empty()):
		_fail("%d of %d prompt texts are not in this player's language (%s)" % [
				_prompts_misread, _prompts_read.size(), lang])
		return
	_finished = true
	# play_cancelled RPCs: the listen host's sends, a client's receives
	# (NetworkManager has left the match by now, so ask the flags).
	var stats: Dictionary = (RpcLogger._send_stats if listen_mode and is_creator
			else RpcLogger._recv_stats)
	var play_cancels: int = int(stats.get("play_cancelled", {}).get("count", 0))
	_log(("PASS (matches=%d actions=%d shots=%d fallbacks=%d first_player_choices=%d"
			+ " confirmations=%d play_cancels=%d turn_announcements=own:%d/opponent:%d prompts_read=%d)") % [
		matches_done, _actions_total, _shot_counter, _fallbacks,
		_first_player_choices, _confirmations, play_cancels,
		_own_turn_announcements, _opponent_turn_announcements, _prompts_read.size()])
	AppQuit.quit(get_tree(), 0)


func _fail(msg: String) -> void:
	if _finished:
		return
	_finished = true
	_log("FAIL: %s" % msg)
	AppQuit.quit(get_tree(), 1)


## One screenshot's wait for a drawn frame: the first resolve() wins (the
## frame, or the timeout), later ones are ignored.
class _DrawWait extends RefCounted:
	signal done
	var fired := false
	var drawn := false

	func resolve(was_drawn: bool) -> void:
		if fired:
			return
		fired = true
		drawn = was_drawn
		done.emit()
