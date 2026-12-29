extends Node

## Save Game on the real board (hunterdurbin/godzilla-sim-issue-tracker#411),
## desktop and mobile: grey from an effect's first question to its last,
## where neither a press nor the F4 editor's Save writes a file, and back
## right after. EBP01-034 and ESD02-003 hold the card they took from the
## discard pile while they ask for its zone. Also: the controller cursor on
## the button keeps its place and walks off it, a bot's effect, a match
## conceded in the middle of an effect and its rematch, and a loaded save.
## At the pauses "Main Phase", "End Phase" and "Next Turn" the button is
## enabled, conceded there too, and its save loads at the same pause with the
## same board (hunterdurbin/godzilla-sim-issue-tracker#417).
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> SaveDuringEffectTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const EDITOR := preload("res://scenes/board/overlays/BoardEditorOverlay.tscn")
const MONSTERS: Array[String] = ["EBP01-034", "ESD02-003"]
const EVOLUTION_CARD := "ESD02-007"

var _settings: Dictionary = {} # SettingsOverride snapshot
var _mode: NetworkManager.Mode
var _auto_phase_advance: bool
var _board: GameBoard
var _tm: TurnManager
var _ed: BoardEditor


func _ready() -> void:
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	_settings = SettingsOverride.enter_memory_only()
	_mode = NetworkManager.mode
	_auto_phase_advance = GameSettings.auto_phase_advance
	for mobile: bool in [false, true]:
		GameSettings.use_mobile_layout = mobile
		NetworkManager.mode = NetworkManager.Mode.SOLO
		await _boot()
		for monster in MONSTERS:
			await _check_effect(monster)
		await _check_editor()
		await _check_concede_and_rematch()
		await _check_load()
		await _drop_board()
		await _check_pauses()
		await _check_bot()
	print("SAVE_DURING_EFFECT_TEST_PASS")
	AppQuit.quit(get_tree())


func _exit_tree() -> void:
	NetworkManager.mode = _mode
	GameSettings.auto_phase_advance = _auto_phase_advance
	SettingsOverride.restore(_settings)


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _boot() -> void:
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	add_child(_board)
	await _tick(20)
	await _until_action(0)


func _drop_board() -> void:
	_ed = null
	_tm = null
	_board.queue_free()
	await _tick(5)


## Until seat `seat` awaits its action, on the board's present match.
func _until_action(seat: int) -> void:
	for i in range(600):
		_tm = _board.session.turn_manager
		if _tm and _tm.flow_state == TurnManager.FlowState.AWAITING_ACTION \
				and _tm.game_state.current_player_id == seat:
			_ed = BoardEditor.new(_tm)
			await _tick(2)
			return
		var chooser: Node = _board.find_child("FirstPlayerContainer", true, false)
		if chooser and chooser.get_child_count() > 0:
			assert(_save().disabled, "Save Game is enabled while the first player is chosen")
			(chooser.get_child(0) as Button).pressed.emit()
		elif _board.awaiting_confirmation:
			_board.btn_confirm.pressed.emit()
		await _tick(2)
	assert(false, "seat %d never awaited an action" % seat)


func _save() -> Button:
	return _board.system_menu.save_game_button


func _assert_enabled(enabled: bool, when: String) -> void:
	assert(_save().is_visible_in_tree(), "%s: Save Game is not shown" % when)
	assert(_save().disabled != enabled, "%s: Save Game is %s" % [when, "grey" if enabled else "enabled"])
	assert(_save().text == _board.tr("STR_GB_SAVE_GAME"), "%s: Save Game reads %s" % [when, _save().text])


func _newest_save() -> String:
	var saves := GameSerializer.list_saves()
	return "" if saves.is_empty() else str(saves[0]["path"])


## Seat `seat`'s `monster_id` enters with one card it can take; returns once
## the effect asks (the search it opens with).
func _start_effect(monster_id: String, seat: int = 0) -> Dictionary:
	_ed.set_monster_zone(seat, 4)
	var monster := _ed.mint_card(monster_id)
	_ed.set_current_monster(seat, monster, "")
	var player: PlayerState = _tm.game_state.players[seat]
	player.discard_pile.clear()
	var card := _ed.mint_card(EVOLUTION_CARD)
	_ed.add_to_discard(seat, card)
	_tm.effect_handler.dispatcher.trigger_enter(seat, player.current_monster)
	_tm.effect_handler.check_timing.resolve()
	await _tick(4)
	return card


func _pick(card: Dictionary) -> void:
	for shown: Node in _board.deck_search_overlay._grid.get_children():
		if "card_data" in shown and shown.card_data.get("id", "") == card["id"]:
			shown.card_clicked.emit(shown)
			break
	await _tick(4)


func _finish_effect() -> void:
	var zone := int(_board.asks.view.offered[0])
	_board.board_for(0).zone_slots[zone].slot_clicked.emit(zone + 1, 0)
	await _tick(6)
	if _board.deck_search_overlay.visible: # ESD02-003 searches again
		_assert_enabled(false, "the effect's next search")
		_board.deck_search_skip.pressed.emit()
		await _tick(6)
	assert(not _tm.player_input.has_open_decision(), "the effect did not finish")


func _check_effect(monster_id: String) -> void:
	_assert_enabled(true, "%s: before" % monster_id)
	var newest := _newest_save()
	var card := await _start_effect(monster_id)
	_assert_enabled(false, "%s: the discard pick" % monster_id)
	await _pick(card)
	assert(_board.asks.is_open(&"zone_target"), "%s did not ask for a zone" % monster_id)
	_assert_enabled(false, "%s: the zone prompt" % monster_id)
	_save().pressed.emit() # what any other caller of the handler does
	await _tick(2)
	_assert_enabled(false, "%s: after a press while grey" % monster_id)
	assert(_newest_save() == newest, "%s: a save was written in the middle of the effect" % monster_id)
	await _finish_effect()
	_assert_enabled(true, "%s: the effect finished" % monster_id)


func _tap(action: StringName) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _tick(2)


## F4's Save, Save lesson and Turn read the same answer.
func _check_editor() -> void:
	var editor: BoardEditorOverlayUI = EDITOR.instantiate()
	_board.add_child(editor)
	await _tick(2)
	var newest := _newest_save()
	var card := await _start_effect("EBP01-034")
	await _pick(card)
	editor._on_save_pressed()
	assert(editor._status.text == BoardEditorOverlayUI.EFFECT_OPEN, "F4 Save says %s" % editor._status.text)
	assert(editor._serialize_current().is_empty(), "F4 made a snapshot in the middle of an effect")
	assert(_newest_save() == newest, "F4 wrote a save in the middle of an effect")
	await _finish_effect()
	assert(not editor._serialize_current().is_empty(), "F4 makes no snapshot after the effect")
	editor.queue_free()
	await _tick(2)


func _check_concede_and_rematch() -> void:
	var card := await _start_effect("EBP01-034")
	await _pick(card)
	_tm.concede(0)
	await _tick(4)
	_assert_enabled(false, "conceded with the effect open")
	_board.btn_rematch.pressed.emit()
	await _tick(10)
	await _until_action(0)
	_assert_enabled(true, "the rematch")
	_tm.concede(0)
	await _tick(4)
	_assert_enabled(true, "conceded with no effect open")
	_board.btn_rematch.pressed.emit()
	await _tick(10)
	await _until_action(0)


## A save made by the button loads; its board saves, and greys, as any other.
func _check_load() -> void:
	_save().pressed.emit()
	await _tick(2)
	assert(_save().text == _board.tr("STR_GB_SAVED") and _save().disabled, "the save was not noted")
	var data := GameSerializer.load_save_file(_newest_save())
	await _drop_board()
	GameSerializer.pending_load = data
	await _boot()
	await _check_effect("EBP01-034")


## Seat 0's turn, phase advance not automatic: a save at each pause after a
## phase's work, before and after conceding there, loads at that pause.
func _check_pauses() -> void:
	GameSettings.auto_phase_advance = false
	await _boot()
	_ed.set_monster_zone(1, 6)
	for seat in range(2): # monsters without abilities, one to rank up to
		_ed.set_current_monster(seat, _ed.mint_card("ESD01-001"), "")
		_tm.game_state.players[seat].monster_deck.clear()
		_ed.add_to_monster_deck(seat, _ed.mint_card("EPR-008"))
	_ed.add_to_zone(0, 5, _ed.mint_card("ESD02-013"), true) # counters a rank 1 monster
	for pause: String in ["STR_PHASE_END", "STR_STEP_NEXT_TURN", "STR_PHASE_MAIN"]:
		await _to_pause(pause)
		_assert_enabled(true, pause)
		var players := _players()
		_save().pressed.emit()
		await _tick(2)
		var data := GameSerializer.load_save_file(_newest_save())
		_board.session.match_host.concede(0)
		await _tick(4)
		assert(not _board.session.save_data().is_empty(), "%s: no save once conceded there" % pause)
		assert(_board.session.save_data().get("sub_phase_done") == true, "%s: the conceded save lost the pause" % pause)
		await _drop_board()
		GameSerializer.pending_load = data
		_board = load("res://scenes/board/GameBoard.tscn").instantiate()
		add_child(_board)
		await _tick(20)
		_tm = _board.session.turn_manager
		assert(_board.awaiting_confirmation and _board.layout.confirm_text == _shown(pause),
				"%s: loaded at %s" % [pause, _board.layout.confirm_text])
		assert(_players() == players, "%s: the load changed the board" % pause)
		_assert_enabled(true, "%s: loaded" % pause)
	await _until_action(1)
	await _drop_board()
	GameSettings.auto_phase_advance = _auto_phase_advance


func _players() -> Array:
	return _tm.game_state.players.map(GameSerializer.serialize_player_state)


func _shown(pause: String) -> String:
	return PromptText.shown(pause).strip_edges()


## Confirm, passing the main phase, until the pause that reads `pause`.
func _to_pause(pause: String) -> void:
	for i in range(200):
		if _board.awaiting_confirmation and _board.layout.confirm_text == _shown(pause):
			await _tick(2)
			return
		if _board.awaiting_confirmation:
			_board.btn_confirm.pressed.emit()
		elif _tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			_tm.submit_action(CardEnums.ActionType.PASS)
		elif "monster_rankup" in _tm.player_input.pending_kinds():
			_tm.player_input.resolve_monster_rankup(1, 0)
		await _tick(2)
	assert(false, "never paused at %s: turn %d, %s, %s" % [pause, _tm.game_state.turn_number,
			_tm.player_input.pending_kinds(), _board.layout.confirm_text])


## The bot's own effect: grey while it thinks, then back. The controller
## cursor on the button keeps its place, presses nothing and walks off it.
func _check_bot() -> void:
	NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	await _boot()
	for pressed: bool in [true, false]: # wakes the cursor
		var wake := InputEventJoypadButton.new()
		wake.button_index = JOY_BUTTON_DPAD_LEFT
		wake.pressed = pressed
		Input.parse_input_event(wake)
		await _tick(2)
	var nav: GamepadBoardNav = _board.get_node("GamepadBoardNav")
	nav.place_cursor("sys_save")
	var newest := _newest_save()
	_board.session.bots[0].config.action_delay = 2.0 # time for the cursor checks
	await _start_effect("EBP01-034", 1)
	_assert_enabled(false, "the bot's effect")
	assert(nav.snapshot().element == "sys_save", "the cursor left Save Game: %s" % nav.snapshot().element)
	await _tap(&"pad_confirm")
	assert(_newest_save() == newest, "A on the grey button saved")
	await _tap(&"pad_nav_right")
	assert(nav.snapshot().element not in ["", "sys_save"], "the cursor is stuck on the grey button")
	assert(_tm.player_input.has_open_decision(), "the bot answered before the cursor check was done")
	for i in range(100000):
		if not _tm.player_input.has_open_decision():
			break
		assert(_save().disabled, "Save Game came back in the middle of the bot's effect")
		await _tick(1)
	await _tick(2)
	_assert_enabled(true, "the bot's effect finished")
	assert(get_viewport().gui_get_focus_owner() == null, "a control took the focus")
	await _drop_board()
