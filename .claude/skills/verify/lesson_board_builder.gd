extends RefCounted
## Builds a lesson's preset board from a declarative board spec through the
## F4 board editor, the way docs/tutorial/README.md § Building a preset in
## the F4 board editor describes, and writes it to the shipped preset board.
## The build_lesson_NN_snapshot.gd scenarios are a spec plus one call:
##
##   const SPEC := { ... }
##   func run(v: Node) -> void:
##       await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
##
## (scenarios are compiled from source at runtime, so `load`, not preload)
##
## The flow, end to end:
##   1. clear the solo match's board and build the spec with BoardEditor (the
##      overlay's mutation engine) in the editor README's build order; shot
##      01_built_editor_open
##   2. MAIN preset: Turn… (turn, turn player, phase, sub-phase, first
##      player), its reload replayed on a fresh GameBoard (a scene change
##      would restart the driver); then Save lesson… with the sub-phase set
##      back (the reload ran MAIN's effect timing). Shots 02_turn_dialog,
##      03_save_lesson_dialog, 03b_save_lesson_dialog_sub0.
##      START preset: Save lesson… straight from the built board, every field
##      set in the dialog (a reload would run the start phase the lesson
##      narrates). Shot 02_save_lesson_dialog.
##   3. write the saved snapshot to spec.path with neutral player and
##      starter-deck names and spec.label, and delete it from user://saves
##   4. load it in LESSON mode on a fresh GameBoard (P2 scripted), print the
##      loaded board and take the last shot (03/04_loaded_lesson_snapshot)
##
## A rebuild differs from the shipped file only in its `timestamp`: card
## instance ids (`<id>_ed_<n>`) count up in the order cards are minted, and
## the build mints them in one fixed order (below), so keep a spec's lists in
## the order they were first built.
##
## Board spec (Dictionary):
##   path: String          res:// path of the preset board to write
##   label: String         the snapshot's label
##   turn: int, turn_player: int (0 = P1), phase: CardEnums.GamePhase,
##   sub_phase: int (default 0), first_player: int (default 0),
##   seed: int (default 1; the Save lesson… dialog's default)
##   deck_names: Array (default the two starter decks, ESD02 vs ESD01)
##   players: [P1 spec, P2 spec], each:
##     stack: Array        the invading monster stack, bottom → top (rank I
##                         first; the last entry is the monster on top)
##     zone: int           the monster's zone (1-8)
##     monster_deck, hand, discard: Array of card ids
##     deck: Array         top → bottom, [card id, copies] entries
##     zones: Dictionary   zone number (1-8) → battle card id
##     strategy: Dictionary  strategy zone number (1-3) →
##                         [card id, placed turn] (7.2.3 discards cards
##                         placed before the current turn)
##     rage: int           (default 0; set last)
##   stack_tops_after_piles: bool (default false) — mint the stack's upper
##     ranks after both players' piles instead of with their monster (only
##     the instance ids change; Lesson 09's board was built this way)
##
## Mint order: per player (P1, then P2) the stack (unless
## stack_tops_after_piles), monster deck, hand, discard pile, deck; then the
## upper stack ranks (with stack_tops_after_piles); then every zone card (P1's
## zones in zone order, then P2's); then every strategy card likewise.

const SPEC_KEYS: Array[String] = ["path", "label", "turn", "turn_player", "phase", "sub_phase",
	"first_player", "seed", "deck_names", "players", "stack_tops_after_piles"]
const PLAYER_KEYS: Array[String] = ["stack", "zone", "monster_deck", "hand", "discard", "deck",
	"zones", "strategy", "rage"]
const DEFAULT_DECK_NAMES: Array[String] = ["Starter Deck - Heisei Series Godzilla",
	"Starter Deck - Godzilla Minus One"]


## Build `spec` on the driver's board (`v`: scenario_driver.gd), save it as
## a lesson and write it to spec.path. See the header for the spec.
static func build(v: Node, spec: Dictionary) -> void:
	var spec_errors := _spec_errors(spec)
	if not spec_errors.is_empty():
		# A misspelt key would otherwise be ignored silently.
		v.note("FAIL board spec: %s" % ", ".join(spec_errors))
		return
	var ed: BoardEditor = v.ed
	_place_cards(ed, v.gs, spec)
	await v.wait(1.0)
	var ov: BoardEditorOverlayUI = v.board.board_editor_overlay
	ov.toggle()
	await v.wait(0.5)
	v.shot("01_built_editor_open")

	var starts_at_start := int(spec["phase"]) == CardEnums.GamePhase.START
	var save_dialog: AcceptDialog
	var missing_rows: Array[String] = []
	if starts_at_start:
		save_dialog = await _open_save_dialog(v, ov)
		missing_rows = _fill_rows(save_dialog, [["Phase", int(spec["phase"])],
			["Sub-phase", int(spec.get("sub_phase", 0))], ["Current player", int(spec["turn_player"])],
			["Turn", int(spec["turn"])], ["First player", int(spec.get("first_player", 0))],
			["Game seed", int(spec.get("seed", 1))]])
		v.note("save dialog set: phase %d, sub-phase %d, P%d, turn %d, first P%d, seed %d" % [
			int(spec["phase"]), int(spec.get("sub_phase", 0)), int(spec["turn_player"]) + 1,
			int(spec["turn"]), int(spec.get("first_player", 0)) + 1, int(spec.get("seed", 1))])
		await v.wait(0.3)
		v.shot("02_save_lesson_dialog")
	else:
		# Turn… dialog (shown for the screenshot; its confirm reloads the scene).
		ov._on_turn_pressed()
		await v.wait(0.5)
		v.shot("02_turn_dialog")
		var turn_dialog: AcceptDialog = _last_dialog(ov)
		if turn_dialog:
			turn_dialog.hide()
		var patched := BoardEditor.patch_snapshot(ov._serialize_current(), {
			"current_phase": int(spec["phase"]), "current_player_id": int(spec["turn_player"]),
			"turn_number": int(spec["turn"]), "current_sub_phase": int(spec.get("sub_phase", 0)),
			"first_player_id": int(spec.get("first_player", 0)),
		})
		var reloaded: Node = await _fresh_board(v, patched)
		var ov2: BoardEditorOverlayUI = reloaded.board_editor_overlay
		ov2.toggle()
		await v.wait(0.5)
		save_dialog = await _open_save_dialog(v, ov2)
		v.shot("03_save_lesson_dialog")
		# The reload ran MAIN's effect timing (now sub-phase 1); the preset
		# starts at the spec's sub-phase, so set it in the dialog.
		missing_rows = _fill_rows(save_dialog, [["Sub-phase", int(spec.get("sub_phase", 0))],
			["Game seed", int(spec.get("seed", 1))]])
		v.note("save dialog sub-phase row set to %d" % int(spec.get("sub_phase", 0)))
		await v.wait(0.3)
		v.shot("03b_save_lesson_dialog_sub0")
	if not missing_rows.is_empty():
		v.note("FAIL save dialog: no row labelled %s" % ", ".join(missing_rows))
		return
	var saves_before := _save_paths()
	save_dialog.confirmed.emit()
	save_dialog.hide()

	var data := _take_new_save(v, saves_before)
	if data.is_empty():
		return
	_write_board(v, spec, data)
	await _load_as_lesson(v, data, "03_loaded_lesson_snapshot" if starts_at_start
			else "04_loaded_lesson_snapshot")


# --- Building ---

## What is wrong with the spec's shape: keys (top level and per player) the
## header does not list, and zones / strategy keys that are not int numbers.
static func _spec_errors(spec: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for key: Variant in spec:
		if str(key) not in SPEC_KEYS:
			out.append("unknown key %s" % key)
	for player: Dictionary in spec.get("players", []):
		for key: Variant in player:
			if str(key) not in PLAYER_KEYS:
				out.append("unknown key players[].%s" % key)
		for area: String in ["zones", "strategy"]:
			for key: Variant in player.get(area, {}):
				if typeof(key) != TYPE_INT:
					out.append("players[].%s key %s is not an int" % [area, var_to_str(key)])
	return out


static func _place_cards(ed: BoardEditor, gs: GameState, spec: Dictionary) -> void:
	var players: Array = spec["players"]
	var tops_late := bool(spec.get("stack_tops_after_piles", false))
	for pid in range(2):
		_clear(ed, gs.players[pid])
	for pid in range(2):
		_build_player(ed, pid, players[pid], tops_late)
	if tops_late:
		for pid in range(2):
			_push_stack_tops(ed, pid, players[pid]["stack"])
	for pid in range(2):
		for zone: int in _sorted_keys(players[pid].get("zones", {})):
			ed.add_to_zone(pid, zone - 1, ed.mint_card(str(players[pid]["zones"][zone])), true)
	for pid in range(2):
		var strategy: Dictionary = players[pid].get("strategy", {})
		for slot: int in _sorted_keys(strategy):
			var entry: Array = strategy[slot]
			# The "Strategy placed turn" stamp, then back to Now.
			ed.strategy_turn = int(entry[1])
			ed.set_strategy(pid, slot - 1, ed.mint_card(str(entry[0])))
			ed.strategy_turn = BoardEditor.CURRENT_TURN
	for pid in range(2):
		ed.set_rage(pid, int(players[pid].get("rage", 0)))  # rage last


static func _clear(ed: BoardEditor, p: PlayerState) -> void:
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


static func _build_player(ed: BoardEditor, pid: int, player: Dictionary, tops_late: bool) -> void:
	var stack: Array = player["stack"]
	ed.set_current_monster(pid, ed.mint_card(str(stack[0])), "remove")
	ed.set_monster_zone(pid, int(player["zone"]))  # first: the move crushes battle cards at the destination
	if not tops_late:
		_push_stack_tops(ed, pid, stack)
	for id: Variant in player.get("monster_deck", []):
		ed.add_to_monster_deck(pid, ed.mint_card(str(id)))
	for id: Variant in player.get("hand", []):
		ed.add_to_hand(pid, ed.mint_card(str(id)))
	for id: Variant in player.get("discard", []):
		ed.add_to_discard(pid, ed.mint_card(str(id)))
	for entry: Variant in player.get("deck", []):
		for i in range(int(entry[1])):
			ed.add_to_deck(pid, ed.mint_card(str(entry[0])), -1)


## Each rank above the bottom becomes the new top, pushing the previous one
## directly below it.
static func _push_stack_tops(ed: BoardEditor, pid: int, stack: Array) -> void:
	for i in range(1, stack.size()):
		ed.set_current_monster(pid, ed.mint_card(str(stack[i])), "stack_top")


static func _sorted_keys(d: Dictionary) -> Array[int]:
	var keys: Array[int] = []
	for key: Variant in d:
		keys.append(int(key))
	keys.sort()
	return keys


# --- Saving and loading ---

static func _open_save_dialog(v: Node, ov: BoardEditorOverlayUI) -> AcceptDialog:
	ov._on_save_lesson_pressed()
	await v.wait(0.5)
	return _last_dialog(ov)


static func _save_paths() -> Array[String]:
	var out: Array[String] = []
	for entry in GameSerializer.list_saves():
		out.append(str(entry["path"]))
	return out


## The snapshot Save lesson… just wrote (the one save not in `before`),
## removed from user://saves; {} (and a FAIL note) when there is not exactly
## one new save, so no other save is ever shipped or deleted.
static func _take_new_save(v: Node, before: Array[String]) -> Dictionary:
	var added: Array[String] = []
	for path in _save_paths():
		if path not in before:
			added.append(path)
	if added.size() != 1:
		v.note("FAIL Save lesson… wrote %d new saves (expected 1): %s" % [added.size(), added])
		return {}
	var path := added[0]
	v.note("saved lesson snapshot: %s" % ProjectSettings.globalize_path(path))
	var data := GameSerializer.load_save_file(path)
	DirAccess.remove_absolute(path)
	return data


static func _write_board(v: Node, spec: Dictionary, data: Dictionary) -> void:
	var board_data: Dictionary = _ints(data)
	board_data["player_names"] = ["Player 1", "Player 2"]
	board_data["deck_names"] = spec.get("deck_names", DEFAULT_DECK_NAMES).duplicate()
	board_data["label"] = str(spec["label"])
	var out := FileAccess.open(str(spec["path"]), FileAccess.WRITE)
	out.store_string(JSON.stringify(board_data, "\t") + "\n")
	out.close()
	v.note("preset board written: %s" % spec["path"])
	v.note("snapshot mode=%s first=%s turn=%s phase=%s sub=%s seed=%s" % [data.get("mode"),
		data.get("first_player_id"), data.get("turn_number"), data.get("current_phase"),
		data.get("current_sub_phase"), data.get("game_seed")])


## Load the snapshot the way a lesson will: LESSON mode, P2 scripted.
static func _load_as_lesson(v: Node, data: Dictionary, shot_label: String) -> void:
	NetworkManager.mode = NetworkManager.Mode.LESSON
	var board: Node = await _fresh_board(v, data)
	await v.wait(1.5)
	var gs: GameState = board.session.turn_manager.game_state
	v.note("loaded: lesson=%s scripted=%s turn=%d cur=%d phase=%d sub=%d first=%d" % [
		board.session.table.is_lesson(), board.session.turn_manager.session_config.scripted_seats,
		gs.turn_number, gs.current_player_id, gs.current_phase, gs.current_sub_phase,
		board.session.first_player_id])
	for p: PlayerState in gs.players:
		var zones: Array[int] = []
		for z in range(p.zones.size()):
			if not p.zones[z].is_empty():
				zones.append(z + 1)
		var strategies: Array[int] = []
		for slot in range(p.strategy_zones.size()):
			if not p.strategy_zones[slot].is_empty():
				strategies.append(slot + 1)
		v.note("P%d zone=%d rank=%d stack=%d rage=%d hand=%d deck=%d discard=%d mdeck=%d zones=%s strategy=%s cp=%d threat=%d" % [
			p.player_id + 1, p.monster_zone, p.get_monster_rank(), p.monster_stack.size(), p.rage,
			p.hand.size(), p.main_deck.size(), p.discard_pile.size(), p.monster_deck.size(),
			zones, strategies, p.get_total_counter_power(), p.get_threat_level()])
	v.shot(shot_label)
	NetworkManager.mode = NetworkManager.Mode.SOLO


## Replace the running GameBoard with one loaded from `data` (what
## GameSerializer.pending_load + a change to GameBoard.tscn do in the game).
static func _fresh_board(v: Node, data: Dictionary) -> Node:
	var old: Node = v.board
	old.queue_free()
	await v.wait(0.3)
	GameSerializer.pending_load = data
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	v.add_child(board)
	v.board = board
	await v.wait(2.0)
	return board


# --- Dialog rows ---

static func _last_dialog(ov: Node) -> AcceptDialog:
	for i in range(ov.get_child_count() - 1, -1, -1):
		if ov.get_child(i) is AcceptDialog:
			return ov.get_child(i)
	return null


## Fill the dialog rows (_labeled rows), in order: each [label, value] sets
## the row's SpinBox to value, or picks item value of its OptionButton as a
## click would (item_selected fires). Returns the labels no row matched.
static func _fill_rows(dialog: Node, rows: Array) -> Array[String]:
	var missing: Array[String] = []
	for entry: Array in rows:
		if not _fill_row(dialog, str(entry[0]), int(entry[1])):
			missing.append(str(entry[0]))
	return missing


static func _fill_row(dialog: Node, label: String, value: int) -> bool:
	for row in dialog.find_children("*", "HBoxContainer", true, false):
		var lbl := row.get_child(0) as Label
		if lbl == null or lbl.text != label:
			continue
		if row.get_child(1) is SpinBox:
			(row.get_child(1) as SpinBox).value = value
			return true
		if row.get_child(1) is OptionButton:
			var opt := row.get_child(1) as OptionButton
			opt.select(value)
			opt.item_selected.emit(value)
			return true
	return false


## JSON parsing reads every number as a float; write them back as the save
## did (all of a snapshot's numbers are integers).
static func _ints(value: Variant) -> Variant:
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
