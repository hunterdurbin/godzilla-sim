extends RefCounted
## Builds Lesson 09's preset board (docs/tutorial/09-advance-and-invasion-win.md)
## with the
## F4 board editor, then follows the editor's flow end to end:
##   1. build the board (BoardEditor, the overlay's mutation engine), in the
##      build order the editor README gives (monster zone first)
##   2. Turn… : turn 13, P1, MAIN, sub-phase 0, first player P1 — the reload
##      the dialog does is replayed on a fresh GameBoard (reload_current_scene
##      would restart this driver)
##   3. Save lesson… (sub-phase 0, seed 1) through the dialog's confirm
##   4. load the saved snapshot in LESSON mode on a fresh GameBoard
## Writes the saved snapshot to the shipped preset board
## assets/tutorial/boards/lesson_09_advance_and_invasion_win.json (lesson file:
## assets/tutorial/lessons/09_advance_and_invasion_win.json), with neutral player and
## starter-deck names (the match's come from the local settings and decks),
## and deletes it from user://saves.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_09_snapshot.gd

const BOARD_PATH := "res://assets/tutorial/boards/lesson_09_advance_and_invasion_win.json"
const P1_HAND: Array[String] = ["ESD02-015", "ESD02-013", "ESD02-005", "ESD02-011", "ESD01-016",
	"ESD02-007", "ESD02-014"]
const P2_HAND: Array[String] = ["ESD01-005", "ESD01-013", "ESD01-015", "ESD01-010", "ESD01-006"]
## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 3], ["ESD02-005", 3],
	["ESD02-006", 3], ["ESD02-007", 3], ["ESD02-008", 4], ["ESD02-009", 3], ["ESD02-010", 3],
	["ESD02-011", 3], ["ESD02-012", 3], ["ESD02-013", 1], ["ESD02-014", 3], ["ESD02-015", 3]]
const P2_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 3], ["ESD01-007", 3], ["ESD01-008", 3], ["ESD01-009", 3], ["ESD01-010", 3],
	["ESD01-011", 3], ["ESD01-012", 3], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 3],
	["ESD01-016", 2]]


func run(v: Node) -> void:
	var ed: BoardEditor = v.ed
	_clear(ed, v.gs.players[0])
	_clear(ed, v.gs.players[1])
	_build_player(ed, 0, "ESD02-001", 7, ["ESD02-002", "ESD02-003", "ESD02-004"],
			P1_HAND, ["ESD02-006", "ESD02-012", "ESD02-010"], P1_DECK)
	_build_player(ed, 1, "ESD01-001", 4, ["ESD01-003", "ESD01-004"],
			P2_HAND, ["ESD01-007", "ESD01-012"], P2_DECK)
	# P2's stack, bottom → top: Godzilla(2023) I under II (countered once).
	ed.set_current_monster(1, ed.mint_card("ESD01-002"), "stack_top")
	ed.add_to_zone(0, 7, ed.mint_card("ESD02-009"), true)  # P1 Zone 8: Super-X
	ed.add_to_zone(1, 0, ed.mint_card("ESD01-011"), true)  # P2 Zone 1: Godzilla(2023)
	ed.add_to_zone(1, 6, ed.mint_card("ESD01-008"), true)  # P2 Zone 7: Shinseimaru
	ed.add_to_zone(1, 7, ed.mint_card("ESD01-009"), true)  # P2 Zone 8: Reinforcements
	await v.wait(1.0)
	var ov: BoardEditorOverlayUI = v.board.board_editor_overlay
	ov.toggle()
	await v.wait(0.5)
	v.shot("01_built_editor_open")

	# Turn… dialog (shown for the screenshot; its confirm reloads the scene).
	ov._on_turn_pressed()
	await v.wait(0.5)
	v.shot("02_turn_dialog")
	var turn_dialog: AcceptDialog = _last_dialog(ov)
	if turn_dialog:
		turn_dialog.hide()
	var patched := BoardEditor.patch_snapshot(ov._serialize_current(), {
		"current_phase": CardEnums.GamePhase.MAIN, "current_player_id": 0, "turn_number": 13,
		"current_sub_phase": 0, "first_player_id": 0,
	})
	var board2: Node = await _fresh_board(v, patched)
	var ov2: BoardEditorOverlayUI = board2.board_editor_overlay
	ov2.toggle()
	await v.wait(0.5)
	ov2._on_save_lesson_pressed()
	await v.wait(0.5)
	v.shot("03_save_lesson_dialog")
	var save_dialog: AcceptDialog = _last_dialog(ov2)
	# The reload ran MAIN's effect timing (now sub-phase 1); the preset starts
	# at sub-phase 0, so set it in the dialog.
	_set_row(save_dialog, "Sub-phase", 0)
	v.note("save dialog sub-phase row set to 0")
	await v.wait(0.3)
	v.shot("03b_save_lesson_dialog_sub0")
	save_dialog.confirmed.emit()
	save_dialog.hide()
	var newest: Dictionary = GameSerializer.list_saves()[0]
	var path: String = str(newest["path"])
	v.note("saved lesson snapshot: %s" % ProjectSettings.globalize_path(path))
	var data := GameSerializer.load_save_file(path)
	DirAccess.remove_absolute(path)
	var board_data: Dictionary = _ints(data)
	board_data["player_names"] = ["Player 1", "Player 2"]
	board_data["deck_names"] = ["Starter Deck - Heisei Series Godzilla", "Starter Deck - Godzilla Minus One"]
	board_data["label"] = "Lesson 09 - Advance, retreat and the invasion win"
	var out := FileAccess.open(BOARD_PATH, FileAccess.WRITE)
	out.store_string(JSON.stringify(board_data, "\t") + "\n")
	out.close()
	v.note("preset board written: %s" % BOARD_PATH)
	v.note("snapshot mode=%s first=%s turn=%s phase=%s sub=%s seed=%s" % [data.get("mode"),
		data.get("first_player_id"), data.get("turn_number"), data.get("current_phase"),
		data.get("current_sub_phase"), data.get("game_seed")])

	# Load it the way a lesson will: LESSON mode, P2 scripted.
	NetworkManager.mode = NetworkManager.Mode.LESSON
	var board3: Node = await _fresh_board(v, data)
	await v.wait(1.5)
	var gs3: GameState = board3.turn_manager.game_state
	var p0: PlayerState = gs3.players[0]
	var p1: PlayerState = gs3.players[1]
	v.note("loaded: lesson=%s scripted=%s turn=%d cur=%d phase=%d sub=%d first=%d" % [
		board3.is_lesson_game, board3.turn_manager.session_config.scripted_seats,
		gs3.turn_number, gs3.current_player_id, gs3.current_phase, gs3.current_sub_phase,
		board3._first_player_id])
	v.note("P1 zone=%d hand=%d deck=%d discard=%d mdeck=%d zone8=%d | P2 zone=%d rank=%d stack=%d hand=%d deck=%d discard=%d mdeck=%d zones1/7/8=%d/%d/%d" % [
		p0.monster_zone, p0.hand.size(), p0.main_deck.size(), p0.discard_pile.size(),
		p0.monster_deck.size(), p0.zones[7].size(), p1.monster_zone, p1.get_monster_rank(),
		p1.monster_stack.size(), p1.hand.size(), p1.main_deck.size(), p1.discard_pile.size(),
		p1.monster_deck.size(), p1.zones[0].size(), p1.zones[6].size(), p1.zones[7].size()])
	v.shot("04_loaded_lesson_snapshot")
	NetworkManager.mode = NetworkManager.Mode.SOLO


func _clear(ed: BoardEditor, p: PlayerState) -> void:
	var pid: int = p.player_id
	while not p.hand.is_empty():
		ed.remove_from_hand(pid, 0)
	while not p.main_deck.is_empty():
		ed.remove_from_deck(pid, 0)
	while not p.discard_pile.is_empty():
		ed.remove_from_discard(pid, 0)
	while not p.monster_deck.is_empty():
		ed.remove_from_monster_deck(pid, 0)
	while not p.monster_stack.is_empty():
		ed.remove_from_monster_stack(pid, 0)
	for z in range(p.zones.size()):
		while not p.zones[z].is_empty():
			ed.remove_from_zone(pid, z, 0)
	for slot in range(p.strategy_zones.size()):
		ed.clear_strategy(pid, slot)
	ed.set_rage(pid, 0)
	ed.set_turn_flag(pid, "has_invaded_this_turn", false)
	ed.set_turn_flag(pid, "has_played_monster_this_turn", false)


func _build_player(ed: BoardEditor, pid: int, monster_id: String, zone: int,
		monster_deck: Array, hand: Array[String], discard: Array, deck: Array) -> void:
	ed.set_current_monster(pid, ed.mint_card(monster_id), "remove")
	ed.set_monster_zone(pid, zone)  # first: the move crushes battle cards at the destination
	for id in monster_deck:
		ed.add_to_monster_deck(pid, ed.mint_card(id))
	for id in hand:
		ed.add_to_hand(pid, ed.mint_card(id))
	for id in discard:
		ed.add_to_discard(pid, ed.mint_card(id))
	for entry in deck:
		for i in range(int(entry[1])):
			ed.add_to_deck(pid, ed.mint_card(entry[0]), -1)


func _last_dialog(ov: Node) -> AcceptDialog:
	for i in range(ov.get_child_count() - 1, -1, -1):
		if ov.get_child(i) is AcceptDialog:
			return ov.get_child(i)
	return null


## Replace the running GameBoard with one loaded from `data` (what
## GameSerializer.pending_load + reload_current_scene do in the game).
func _fresh_board(v: Node, data: Dictionary) -> Node:
	var old: Node = v.board
	old.queue_free()
	await v.wait(0.3)
	GameSerializer.pending_load = data
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	v.add_child(board)
	v.board = board
	await v.wait(2.0)
	return board


## Set the SpinBox in the dialog row labelled `label` (_labeled rows).
func _set_row(dialog: Node, label: String, value: float) -> void:
	for row in dialog.find_children("*", "HBoxContainer", true, false):
		var lbl := row.get_child(0) as Label
		if lbl and lbl.text == label and row.get_child(1) is SpinBox:
			(row.get_child(1) as SpinBox).value = value


## JSON parsing reads every number as a float; write them back as the save
## did (all of a snapshot's numbers are integers).
func _ints(value: Variant) -> Variant:
	if value is float:
		return int(value)
	if value is Array:
		var out: Array = []
		for item: Variant in value:
			out.append(_ints(item))
		return out
	if value is Dictionary:
		var out_d: Dictionary = {}
		for key: Variant in value:
			out_d[key] = _ints(value[key])
		return out_d
	return value
