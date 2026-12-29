class_name GameSerializer
extends RefCounted

## Shared serialization helpers for replay recording, save/load, and replay viewer.
## Converts between PlayerState objects and plain Dictionaries using card IDs.


static func card_to_id(card: Dictionary) -> String:
	return card.get("id", "")


static func cards_to_ids(cards: Array) -> Array:
	var ids: Array = []
	for c in cards:
		ids.append(c.get("id", "") if c is Dictionary else "")
	return ids


static func id_to_card(instance_id: String) -> Dictionary:
	if instance_id.is_empty():
		return {}
	var base_id := instance_id
	var underscore_pos := instance_id.find("_")
	if underscore_pos != -1:
		base_id = instance_id.substr(0, underscore_pos)
	var template := CardData.get_card_by_id(base_id)
	if template.is_empty():
		return {}
	var card := template.duplicate()
	card["id"] = instance_id
	return card


static func ids_to_cards(ids: Array) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for id in ids:
		var card := id_to_card(str(id))
		if not card.is_empty():
			cards.append(card)
	return cards

static func stacks_under_strategy_to_ids(ps: PlayerState) -> Dictionary:
	## PlayerState.stacks_under_strategy as {strategy id: [[card ids, top first], …]}.
	var out: Dictionary = {}
	for strategy_id: String in ps.stacks_under_strategy:
		var stacks: Array = []
		for stack: Array in ps.stacks_under_strategy[strategy_id]:
			stacks.append(cards_to_ids(stack))
		out[strategy_id] = stacks
	return out


static func stacks_under_strategy_from_ids(data: Dictionary) -> Dictionary:
	## The inverse of stacks_under_strategy_to_ids (JSON-safe input).
	var out: Dictionary = {}
	for strategy_id in data:
		var stacks: Array = []
		for ids in data[strategy_id]:
			var stack: Array = Array(ids_to_cards(ids))
			if not stack.is_empty():
				stacks.append(stack)
		if not stacks.is_empty():
			out[str(strategy_id)] = stacks
	return out


static func serialize_player_state(ps: PlayerState) -> Dictionary:
	var zone_ids: Array = []
	for zone_stack in ps.zones:
		zone_ids.append(cards_to_ids(zone_stack))
	var strat_ids: Array = []
	for s in ps.strategy_zones:
		strat_ids.append(card_to_id(s) if s is Dictionary else "")
	# Cards stacked under each strategy (e.g. EBP04-089 RAGE markers).
	var strat_stack_ids: Array = []
	for stack in ps.strategy_zone_stacks:
		strat_stack_ids.append(cards_to_ids(stack) if stack is Array else [])
	var data := {
		"player_id": ps.player_id,
		"monster_zone": ps.monster_zone,
		"rage": ps.rage,
		"current_monster": card_to_id(ps.current_monster),
		"zones": zone_ids,
		"strategy_zones": strat_ids,
		"strategy_zone_stacks": strat_stack_ids,
		"stacks_under_strategy": stacks_under_strategy_to_ids(ps),
		"hand": cards_to_ids(ps.hand),
		"hand_count": ps.hand.size(),
		"main_deck": cards_to_ids(ps.main_deck),
		"main_deck_count": ps.main_deck.size(),
		"discard_pile": cards_to_ids(ps.discard_pile),
		"discard_pile_count": ps.discard_pile.size(),
		"has_invaded_this_turn": ps.has_invaded_this_turn,
		"has_played_monster_this_turn": ps.has_played_monster_this_turn,
		"monster_stack": cards_to_ids(ps.monster_stack),
		"burst_monster": card_to_id(ps.burst_monster),
		"pre_burst_monster": card_to_id(ps.pre_burst_monster),
		"monster_deck": cards_to_ids(ps.monster_deck),
		"strategy_zone_turn_placed": ps.strategy_zone_turn_placed.duplicate(),
		"invasion_zones_crossed": ps.invasion_zones_crossed,
		"last_invasion_card": card_to_id(ps.last_invasion_card),
		"cards_destroyed_this_turn": cards_to_ids(ps.cards_destroyed_this_turn),
		"abilities_activated": ps.abilities_activated.duplicate(),
	}
	# All Together counter points (AT-5.4.3); a Head-to-head seat never
	# scores any, so its save stays as before
	# (hunterdurbin/godzilla-sim-issue-tracker#268).
	if ps.counter_points != 0:
		data["counter_points"] = ps.counter_points
	data.merge(per_copy_state_to_dict(ps))
	return data


## Card-dict keys of per-copy state an effect put on a card in play, saved
## with its instance id (ids alone rebuild a bare card): rule 5.19.1
## counter-power increases (ValueChange) and lasting modifiers
## (LastingModifier). StateCodec sends the same.
const PER_COPY_KEYS: Array[String] = [ValueChange.TURN_CP_INCREASES_KEY, LastingModifier.KEY]


static func per_copy_state_to_dict(ps: PlayerState) -> Dictionary:
	## {key: {instance id: value}} for each PER_COPY_KEYS key some card in
	## play carries.
	var out: Dictionary = {}
	for key: String in PER_COPY_KEYS:
		var by_id: Dictionary = {}
		for card in ps.get_cards_in_play():
			if card.has(key):
				by_id[card.get("id", "")] = (card[key] as Array).duplicate(true)
		if not by_id.is_empty():
			out[key] = by_id
	return out


static func per_copy_state_from_dict(ps: PlayerState, data: Dictionary) -> void:
	## Put per_copy_state_to_dict's values back on the restored cards in play.
	for key: String in PER_COPY_KEYS:
		var by_id: Dictionary = data.get(key, {})
		if by_id.is_empty():
			continue
		for card in ps.get_cards_in_play():
			if by_id.has(card.get("id", "")):
				card[key] = (by_id[card["id"]] as Array).duplicate(true)


static func deserialize_to_player_state(data: Dictionary) -> PlayerState:
	var ps := PlayerState.new(data.get("player_id", 0))

	ps.monster_zone = data.get("monster_zone", 1)
	ps.rage = data.get("rage", 0)
	ps.has_invaded_this_turn = data.get("has_invaded_this_turn", false)
	ps.has_played_monster_this_turn = data.get("has_played_monster_this_turn", false)
	ps.invasion_zones_crossed = data.get("invasion_zones_crossed", 0)
	# All Together counter points (AT-5.4.3); absent in saves before
	# hunterdurbin/godzilla-sim-issue-tracker#268.
	ps.counter_points = int(data.get("counter_points", 0))

	# Reconstruct card dictionaries from IDs
	ps.current_monster = id_to_card(data.get("current_monster", ""))
	ps.burst_monster = id_to_card(data.get("burst_monster", ""))
	ps.pre_burst_monster = id_to_card(data.get("pre_burst_monster", ""))
	ps.hand = Array(ids_to_cards(data.get("hand", [])), TYPE_DICTIONARY, "", null)
	ps.main_deck = Array(ids_to_cards(data.get("main_deck", [])), TYPE_DICTIONARY, "", null)
	ps.discard_pile = Array(ids_to_cards(data.get("discard_pile", [])), TYPE_DICTIONARY, "", null)
	ps.monster_deck = Array(ids_to_cards(data.get("monster_deck", [])), TYPE_DICTIONARY, "", null)
	ps.monster_stack = Array(ids_to_cards(data.get("monster_stack", [])), TYPE_DICTIONARY, "", null)
	ps.last_invasion_card = id_to_card(str(data.get("last_invasion_card", "")))
	ps.cards_destroyed_this_turn = Array(ids_to_cards(data.get("cards_destroyed_this_turn", [])), TYPE_DICTIONARY, "", null)
	# JSON round trips turn ints into floats; ability_activated_in_turn compares ints.
	var activated: Dictionary = data.get("abilities_activated", {})
	for ability_key in activated:
		ps.note_ability_activated(str(ability_key), int(activated[ability_key]))

	# Zones: array of 8 zone stacks
	var zone_ids: Array = data.get("zones", [])
	for i in range(8):
		if i < zone_ids.size():
			ps.zones[i] = Array(ids_to_cards(zone_ids[i]))
		else:
			ps.zones[i] = []

	# Strategy zones
	var strat_ids: Array = data.get("strategy_zones", [])
	var strat_count := maxi(strat_ids.size(), 2)
	ps.strategy_zones.resize(strat_count)
	for i in range(strat_count):
		if i < strat_ids.size() and not str(strat_ids[i]).is_empty():
			ps.strategy_zones[i] = id_to_card(str(strat_ids[i]))
		else:
			ps.strategy_zones[i] = {}

	# Strategy zone turn placed
	var sztp: Array = data.get("strategy_zone_turn_placed", [0, 0])
	ps.strategy_zone_turn_placed.resize(strat_count)
	for i in range(strat_count):
		ps.strategy_zone_turn_placed[i] = sztp[i] if i < sztp.size() else 0

	# Cards stacked under each strategy (EBP04-089 RAGE markers)
	var szs_data: Array = data.get("strategy_zone_stacks", [])
	ps.strategy_zone_stacks.resize(strat_count)
	for i in range(strat_count):
		ps.strategy_zone_stacks[i] = Array(ids_to_cards(szs_data[i])) if i < szs_data.size() else []
	ps.stacks_under_strategy = stacks_under_strategy_from_ids(data.get("stacks_under_strategy", {}))
	per_copy_state_from_dict(ps, data)

	return ps


# --- Save/Load game helpers ---

const SAVE_DIR := "user://saves/"
const MAX_RECENT_SAVES := 50

## Snapshot `mode` of a lesson's preset board (NetworkManager.Mode.LESSON:
## the human at NetworkManager.LESSON_HUMAN_SEAT, the other seat scripted).
## Written by the F4 board editor's Save lesson (BoardEditor.lesson_snapshot).
const MODE_LESSON := "lesson"

## Static var for passing loaded save data to GameBoard.
static var pending_load: Dictionary = {}


## The match mode a snapshot whose `mode` is `mode_str` plays in when loaded
## from a save list (Extras → Load Game, the F4 board editor's Load); an
## unknown mode plays in `fallback`. Never LESSON: only LessonScene runs a
## LESSON match (its LessonRunner resumes and scripts it), so a LESSON board
## opened anywhere else would never start: a lesson's preset board (or a
## LESSON fallback, F4 Load on a lesson's board) plays as SOLO.
static func load_mode(mode_str: String, fallback: NetworkManager.Mode) -> NetworkManager.Mode:
	match mode_str:
		"solo", MODE_LESSON:
			return NetworkManager.Mode.SOLO
		"solo_bot":
			return NetworkManager.Mode.SOLO_BOT
	if fallback == NetworkManager.Mode.LESSON:
		return NetworkManager.Mode.SOLO
	return fallback


## A save of `gs`: every seat and, at an All Together table, the table, the
## counter opponent (hunterdurbin/godzilla-sim-issue-tracker#268), which
## MatchFactory.setup_from_save restores, and the table's per-seat bot
## difficulties and format from `config` (the match's SessionConfig), which
## local_table_from_save rebuilds, and each seat's `deck_picks`, which
## LocalTableSetup.apply_save replays, and `human_seat` (the screen's seat,
## TableView.viewer(); hunterdurbin/godzilla-sim-issue-tracker#346, Q292),
## which human_seat_of_save reads. A Head-to-head save carries none of them:
## it is the save written before them, read as Head-to-head. `deck_names`
## holds one per seat. `sub_phase_done` (true) is there only for a match at
## the pause after a phase's work (GameState.sub_phase_done), which the load
## goes on from; an older build ignores it and runs the sub-phase again.
static func serialize_game_state(gs: GameState, first_player_id: int, mode: String, bot_difficulty: String, deck_names: Array[String], game_seed: int = 0, config: SessionConfig = null, human_seat: int = -1) -> Dictionary:
	var players: Array = []
	for player in gs.players:
		players.append(serialize_player_state(player))
	var data: Dictionary = {
		"version": 1,
		"game_version": ProjectSettings.get_setting("application/config/version", ""),
		"timestamp": Time.get_datetime_string_from_system(false, true).replace("T", " "),
		"turn_number": gs.turn_number,
		"current_player_id": gs.current_player_id,
		"current_phase": int(gs.current_phase),
		"current_sub_phase": gs.current_sub_phase,
		"player_names": Array(gs.player_names),
		"first_player_id": first_player_id,
		"mode": mode,
		"bot_difficulty": bot_difficulty,
		"deck_names": Array(deck_names),
		"game_seed": game_seed,
		"label": "",
		"players": players,
	}
	# Only at a pause after a phase's work, so any other save stays as before.
	if gs.sub_phase_done:
		data["sub_phase_done"] = true
	if gs.is_all_together():
		data["table"] = int(gs.table)
		# Set from the counter-opponent choice to the counter phase's end
		# (AT-5.4.1, 5.4.2): a save in between resumes against it, unasked
		# (hunterdurbin/godzilla-sim-issue-tracker#272).
		data["counter_opponent_id"] = gs.counter_opponent_id
		# Each seat's deck pick, as plain entries so a deck edited or deleted
		# since still replays (hunterdurbin/godzilla-sim-issue-tracker#342).
		var deck_picks: Array = []
		for seat in range(gs.seat_count()):
			deck_picks.append(DecklistManager.get_player_deck_entries(seat))
		data["deck_picks"] = deck_picks
		if config != null:
			data["bot_difficulties"] = Array(config.bot_difficulties)
			data["format"] = config.format
		if human_seat >= 0 and human_seat < gs.seat_count():
			data["human_seat"] = human_seat
	return data


## True when `data` (a save) was taken at an All Together table: it names
## one. A save that names none is Head-to-head.
static func is_all_together_save(data: Dictionary) -> bool:
	return int(data.get("table", GameState.Table.HEAD_TO_HEAD)) == GameState.Table.ALL_TOGETHER


## The local All Together table an All Together save was taken at, for
## NetworkManager.local_table (as the setup screen leaves it,
## all_together_setup.gd): one seat per saved player, each with its saved
## bot difficulty (LocalTableSetup.NO_BOT, the session's bot config, where
## the save names none), the human's seat (human_seat_of_save) no bot's, and
## the saved format. Null for a Head-to-head save.
static func local_table_from_save(data: Dictionary) -> LocalTableSetup:
	if not is_all_together_save(data):
		return null
	var setup := LocalTableSetup.new()
	setup.format = str(data.get("format", ""))
	var saved: Array = data.get("bot_difficulties", [])
	var difficulties: Array[int] = []
	for seat in range((data.get("players", []) as Array).size()):
		difficulties.append(int(saved[seat]) if seat < saved.size() else LocalTableSetup.NO_BOT)
	var human := human_seat_of_save(data)
	if human < difficulties.size():
		difficulties[human] = LocalTableSetup.NO_BOT
	setup.difficulties = difficulties
	return setup


## The seat the human sits in when an All Together save loads: its
## `human_seat` (hunterdurbin/godzilla-sim-issue-tracker#346, Q292), else
## the first seat no bot played (`bot_difficulties`, LocalTableSetup.NO_BOT),
## else LocalTableSetup.HUMAN_SEAT, as every save before the key seated it.
## HUMAN_SEAT for a Head-to-head save.
static func human_seat_of_save(data: Dictionary) -> int:
	if not is_all_together_save(data):
		return LocalTableSetup.HUMAN_SEAT
	var seats := (data.get("players", []) as Array).size()
	var key := int(data.get("human_seat", -1))
	if key >= 0 and key < seats:
		return key
	var saved: Array = data.get("bot_difficulties", [])
	for seat in range(mini(seats, saved.size())):
		if int(saved[seat]) == LocalTableSetup.NO_BOT:
			return seat
	return LocalTableSetup.HUMAN_SEAT


## The per-seat deck picks an All Together save carries
## (hunterdurbin/godzilla-sim-issue-tracker#342), one per saved seat in seat
## order: {"deck_name", "monster_entries", "main_entries"} (entries rebuilt as
## {"card_number": String, "quantity": int}), {} for a seat with no pick or a
## malformed one. [] for a Head-to-head save or one written before them. Pure:
## LocalTableSetup.apply_save puts them back into DecklistManager.
## Note: an All Together save from before deck_picks, loaded and saved again,
## records whatever the menu selections are at that moment.
static func deck_picks_from_save(data: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not is_all_together_save(data) or not data.get("deck_picks") is Array:
		return out
	for pick: Variant in data["deck_picks"]:
		out.append(_clean_deck_pick(pick))
	return out


static func _clean_deck_pick(pick: Variant) -> Dictionary:
	if not pick is Dictionary or not (pick as Dictionary).get("deck_name") is String:
		return {}
	var monster: Variant = _clean_entries((pick as Dictionary).get("monster_entries"))
	var main: Variant = _clean_entries((pick as Dictionary).get("main_entries"))
	if monster == null or main == null:
		return {}
	return {"deck_name": pick["deck_name"], "monster_entries": monster, "main_entries": main}


## `entries` as [{"card_number": String, "quantity": int}], null when it is not
## a list of well-formed entries.
static func _clean_entries(entries: Variant) -> Variant:
	if not entries is Array:
		return null
	var out: Array = []
	for entry: Variant in entries:
		if not entry is Dictionary or not entry.get("card_number") is String \
				or not (entry.get("quantity") is float or entry.get("quantity") is int):
			return null
		out.append({"card_number": str(entry["card_number"]), "quantity": int(entry["quantity"])})
	return out


# -- Versioned directory helpers --

static func _get_game_version() -> String:
	var ver: String = ProjectSettings.get_setting("application/config/version", "")
	ver = ver.replace("/", "_").replace("\\", "_").replace(":", "_") \
		.replace(" ", "_").replace("*", "_").replace("?", "_")
	return ver if not ver.is_empty() else "unknown"


static func get_version_recent_dir(ver: String) -> String:
	return SAVE_DIR + ver + "/recent/"


static func get_version_favorites_dir(ver: String) -> String:
	return SAVE_DIR + ver + "/favorites/"


static func _ensure_save_dirs() -> void:
	var ver := _get_game_version()
	DirAccess.make_dir_recursive_absolute(get_version_recent_dir(ver))
	DirAccess.make_dir_recursive_absolute(get_version_favorites_dir(ver))
	_migrate_flat_saves()


static func _migrate_flat_saves() -> void:
	var dir := DirAccess.open(SAVE_DIR)
	if not dir:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	var files_to_migrate: Array[String] = []
	while not fname.is_empty():
		if fname.ends_with(".json"):
			files_to_migrate.append(fname)
		fname = dir.get_next()
	dir.list_dir_end()

	for f in files_to_migrate:
		var path := SAVE_DIR + f
		var data := load_save_file(path)
		if data.is_empty():
			continue
		var ver: String = data.get("game_version", "")
		ver = ver.replace("/", "_").replace("\\", "_").replace(":", "_") \
			.replace(" ", "_").replace("*", "_").replace("?", "_")
		if ver.is_empty():
			ver = "unknown"
		var dest_dir := get_version_recent_dir(ver)
		DirAccess.make_dir_recursive_absolute(dest_dir)
		DirAccess.rename_absolute(path, dest_dir + f)


# -- File operations --

static func save_game_to_file(data: Dictionary) -> String:
	var ver := _get_game_version()
	var ts: String = data.get("timestamp", "").replace(" ", "_").replace(":", "").replace("-", "")
	var fname := "save_%s.json" % ts
	var path := get_version_recent_dir(ver) + fname
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		push_warning("GameSerializer: Failed to save game to %s" % path)
		return ""
	file.store_string(JSON.stringify(data, "\t"))
	print("[Save] Game saved to %s" % path)
	prune_recent_saves(ver)
	return path


static func load_save_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {}
	return json.data


static func _load_save_metadata(path: String) -> Dictionary:
	## Reads JSON and returns metadata dict without full deserialization.
	var data := load_save_file(path)
	if data.is_empty():
		return {}
	return save_metadata(data)


## A save list row's metadata of `data` (a save): every seat's player and
## deck name (at least two, "?" and "" where the save names none), the table
## (Head-to-head where the save names none) and its seat count.
static func save_metadata(data: Dictionary) -> Dictionary:
	var seats := maxi(2, (data.get("players", []) as Array).size())
	var pn: Array = data.get("player_names", [])
	var dn: Array = data.get("deck_names", [])
	var names: Array = []
	var decks: Array = []
	for seat in range(seats):
		names.append(str(pn[seat]) if seat < pn.size() else "?")
		decks.append(str(dn[seat]) if seat < dn.size() else "")
	return {
		"timestamp": data.get("timestamp", ""),
		"player_names": names,
		"turn_number": int(data.get("turn_number", 0)),
		"mode": data.get("mode", ""),
		"deck_names": decks,
		"game_version": data.get("game_version", ""),
		"label": data.get("label", ""),
		"table": int(data.get("table", GameState.Table.HEAD_TO_HEAD)),
		"seat_count": seats,
		"human_seat": human_seat_of_save(data),
	}


## Every seat's `values` (names or deck names) for a list row, " vs "
## between them; "" when every one is empty.
static func seats_line(values: Array) -> String:
	var parts := PackedStringArray()
	var any := false
	for value in values:
		parts.append(str(value))
		any = any or not str(value).is_empty()
	return " vs ".join(parts) if any else ""


static func list_saves() -> Array[Dictionary]:
	## Returns [{path, timestamp, player_names, turn_number, mode, deck_names,
	##   game_version, label, is_favorite}] sorted newest first.
	_ensure_save_dirs()
	var dir := DirAccess.open(SAVE_DIR)
	if not dir:
		return []

	var entries: Array[Dictionary] = []

	dir.list_dir_begin()
	var ver_name := dir.get_next()
	while not ver_name.is_empty():
		if dir.current_is_dir() and not ver_name.begins_with("."):
			_scan_save_subdir(SAVE_DIR + ver_name + "/recent/", false, entries)
			_scan_save_subdir(SAVE_DIR + ver_name + "/favorites/", true, entries)
		ver_name = dir.get_next()
	dir.list_dir_end()

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["timestamp"] > b["timestamp"]
	)
	return entries


static func _scan_save_subdir(dir_path: String, is_favorite: bool, entries: Array[Dictionary]) -> void:
	var sub := DirAccess.open(dir_path)
	if not sub:
		return
	sub.list_dir_begin()
	var fname := sub.get_next()
	while not fname.is_empty():
		if fname.ends_with(".json"):
			var path := dir_path + fname
			var meta := _load_save_metadata(path)
			if not meta.is_empty():
				meta["path"] = path
				meta["is_favorite"] = is_favorite
				entries.append(meta)
		fname = sub.get_next()
	sub.list_dir_end()


# -- Management methods --

static func toggle_save_favorite(path: String) -> String:
	## Moves file between recent/ and favorites/. Returns the new path.
	var fname := path.get_file()
	var dir_part := path.get_base_dir()
	var parent := dir_part.get_base_dir()

	var new_dir: String
	if "/favorites/" in path or dir_part.ends_with("/favorites"):
		new_dir = parent + "/recent/"
	else:
		new_dir = parent + "/favorites/"
	DirAccess.make_dir_recursive_absolute(new_dir)
	var new_path := new_dir + fname
	DirAccess.rename_absolute(path, new_path)
	return new_path


static func update_save_label(path: String, new_label: String) -> void:
	var data := load_save_file(path)
	if data.is_empty():
		return
	data["label"] = new_label
	var wf := FileAccess.open(path, FileAccess.WRITE)
	if wf:
		wf.store_string(JSON.stringify(data, "\t"))


static func delete_save(path: String) -> void:
	DirAccess.remove_absolute(path)


static func delete_all_recent_saves() -> int:
	## Deletes all .json in recent/ folders across all versions. Returns count.
	var dir := DirAccess.open(SAVE_DIR)
	if not dir:
		return 0
	var count := 0
	dir.list_dir_begin()
	var ver_name := dir.get_next()
	while not ver_name.is_empty():
		if dir.current_is_dir() and not ver_name.begins_with("."):
			var recent_dir := SAVE_DIR + ver_name + "/recent/"
			var sub := DirAccess.open(recent_dir)
			if sub:
				sub.list_dir_begin()
				var fname := sub.get_next()
				while not fname.is_empty():
					if fname.ends_with(".json"):
						DirAccess.remove_absolute(recent_dir + fname)
						count += 1
					fname = sub.get_next()
				sub.list_dir_end()
		ver_name = dir.get_next()
	dir.list_dir_end()
	return count


static func prune_recent_saves(ver: String, max_count: int = MAX_RECENT_SAVES) -> void:
	## Deletes oldest recent saves beyond max_count for a given version.
	var recent_dir := get_version_recent_dir(ver)
	var sub := DirAccess.open(recent_dir)
	if not sub:
		return
	var files: Array[String] = []
	sub.list_dir_begin()
	var fname := sub.get_next()
	while not fname.is_empty():
		if fname.ends_with(".json"):
			files.append(fname)
		fname = sub.get_next()
	sub.list_dir_end()

	if files.size() <= max_count:
		return
	files.sort()
	var to_remove := files.size() - max_count
	for i in to_remove:
		DirAccess.remove_absolute(recent_dir + files[i])


static func get_save_base_dir() -> String:
	return ProjectSettings.globalize_path(SAVE_DIR)
