extends Node
## Autoload singleton: manages deck list files and selected deck state.
##
## Decks live under DECKLIST_DIR as <DeckName>.deck files. Folders are real
## subdirectories under DECKLIST_DIR (e.g. user://decklists/Iterations/Foo.deck).
## Deck names remain globally unique across folders so existing call sites that
## key by bare deck name (bot_deck_weights, last_selected_deck, replay metadata,
## lobby code paths) keep working unchanged.

const DECKLIST_DIR := "user://decklists/"
const DECK_EXTENSION := ".deck"

## Seats a selection can be made for: the largest table the product seats
## (All Together, hunterdurbin/godzilla-sim-issue-tracker#211 row 4).
const SEATS := 4

## Per-seat deck selections, index = seat. Each entry is either null or
## {"deck_name": String, "monster_deck": Array, "main_entries": Array}.
var _player_decks: Array = _empty_selections()

const LINE_DELIMITER_MONSTER_DECK := '[monster deck]'
const LINE_DELIMITER_MAIN_DECK := '[main deck]'

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DECKLIST_DIR)
	if get_all_decklists().is_empty():
		_create_default_decklist()


# --- Public API ---

func get_all_decklists() -> Array[String]:
	## Recursive scan: returns all deck names (sorted), regardless of folder.
	var names: Array[String] = []
	var seen: Dictionary = {}
	_collect_decklist_names(DECKLIST_DIR, names, seen)
	names.sort()
	return names


func get_all_deck_entries() -> Array[Dictionary]:
	## Returns [{"name": <deck_name>, "folder": <relative folder path or "">}, ...].
	## Folder paths use "/" as separator and never have a trailing slash.
	var entries: Array[Dictionary] = []
	var seen: Dictionary = {}
	_collect_decklist_entries(DECKLIST_DIR, "", entries, seen)
	entries.sort_custom(func(a, b): return a["name"].naturalnocasecmp_to(b["name"]) < 0)
	return entries


func get_all_folders() -> Array[String]:
	## Returns sorted list of folder paths (relative to DECKLIST_DIR).
	## Excludes the root "".
	var folders: Array[String] = []
	_collect_folder_paths(DECKLIST_DIR, "", folders)
	folders.sort()
	return folders


func get_deck_folder(deck_name: String) -> String:
	## Returns the folder a deck lives in, or "" if at the root / not found.
	var path := _find_decklist_path(deck_name)
	if path.is_empty():
		return ""
	# Strip DECKLIST_DIR prefix + filename suffix → leaves "" or "Foo/Bar".
	var rel := path.trim_prefix(DECKLIST_DIR)
	var slash := rel.rfind("/")
	if slash < 0:
		return ""
	return rel.substr(0, slash)


func load_decklist(deck_name: String) -> Dictionary:
	var path := _find_decklist_path(deck_name)
	if path.is_empty():
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	var content := file.get_as_text()
	file.close()
	return parse_decklist_text(content)


func select_deck_for_player(player_id: int, deck_name: String) -> bool:
	var data := load_decklist(deck_name)
	if data.is_empty():
		return false
	_player_decks[player_id] = {
		"deck_name": deck_name,
		"monster_deck": _build_monster_deck(data["monster"]),
		"main_entries": data["main"],
	}
	return true


func set_player_deck_from_entries(player_id: int, deck_name: String, monster_entries: Array, main_entries: Array) -> void:
	_player_decks[player_id] = {
		"deck_name": deck_name,
		"monster_deck": _build_monster_deck(monster_entries),
		"main_entries": main_entries,
	}


func has_player_deck(player_id: int) -> bool:
	return _player_decks[player_id] != null


func get_player_deck_name(player_id: int) -> String:
	if _player_decks[player_id] == null:
		return ""
	return _player_decks[player_id]["deck_name"]


## The deck name of each of a table's `seat_count` seats, in seat order
## ("" for a seat with no selection): what a save records
## (hunterdurbin/godzilla-sim-issue-tracker#268).
func get_player_deck_names(seat_count: int) -> Array[String]:
	var names: Array[String] = []
	for seat in range(seat_count):
		names.append(get_player_deck_name(seat) if seat < SEATS else "")
	return names


## A seat's selected deck as plain data a save can keep and
## set_player_deck_from_entries replays: {"deck_name", "monster_entries",
## "main_entries"} (entries are {"card_number", "quantity"}), {} for a seat
## with no selection (hunterdurbin/godzilla-sim-issue-tracker#342).
func get_player_deck_entries(player_id: int) -> Dictionary:
	if player_id < 0 or player_id >= SEATS or _player_decks[player_id] == null:
		return {}
	var counts: Dictionary = {}
	for card: Dictionary in _player_decks[player_id]["monster_deck"]:
		counts[card["id"]] = int(counts.get(card["id"], 0)) + 1
	var monster_entries: Array = []
	for card_number: String in counts:
		monster_entries.append({"card_number": card_number, "quantity": counts[card_number]})
	var main_entries: Array = []
	for entry: Dictionary in _player_decks[player_id]["main_entries"]:
		main_entries.append({"card_number": str(entry["card_number"]), "quantity": int(entry["quantity"])})
	return {
		"deck_name": _player_decks[player_id]["deck_name"],
		"monster_entries": monster_entries,
		"main_entries": main_entries,
	}


## Whether a seat's selection holds the same cards as the deck of its name on
## disk (false when there is none). A loaded save's picks may not
## (hunterdurbin/godzilla-sim-issue-tracker#356).
func selection_matches_disk(player_id: int) -> bool:
	var picked := get_player_deck_entries(player_id)
	if picked.is_empty():
		return false
	var data := load_decklist(picked["deck_name"])
	if data.is_empty():
		return false
	var disk_monsters: Array = []
	for card: Dictionary in _build_monster_deck(data["monster"]):
		disk_monsters.append({"card_number": card["id"], "quantity": 1})
	return _card_counts(picked["monster_entries"]) == _card_counts(disk_monsters) \
			and _card_counts(picked["main_entries"]) == _card_counts(data["main"])


static func _card_counts(entries: Array) -> Dictionary:
	var counts: Dictionary = {}
	for entry: Dictionary in entries:
		var card_number := str(entry["card_number"])
		counts[card_number] = int(counts.get(card_number, 0)) + int(entry["quantity"])
	return counts


func get_player_monster_deck(player_id: int) -> Array[Dictionary]:
	if _player_decks[player_id] == null:
		return []
	return _player_decks[player_id]["monster_deck"]


func build_main_deck_for_player(deck_id: int) -> Array[Dictionary]:
	var entries: Array = []
	if _player_decks[deck_id] != null:
		entries = _player_decks[deck_id]["main_entries"]
	var deck: Array[Dictionary] = []
	for entry in entries:
		var template: Dictionary = CardData.CARD_TEMPLATES.get(entry["card_number"], {})
		if template.is_empty():
			push_warning("DecklistManager: card not found in registry: %s" % entry["card_number"])
			continue
		for i in range(entry["quantity"]):
			var card := template.duplicate()
			card["id"] = "%s_%d_%d" % [entry["card_number"], deck_id, i]
			deck.append(card)
	return deck


func clear_selections() -> void:
	_player_decks = _empty_selections()


static func _empty_selections() -> Array:
	var out: Array = []
	out.resize(SEATS)
	return out


func validate_decklist(deck_name: String) -> Array[String]:
	## Returns an array of error strings. Empty array = valid deck.
	var data := load_decklist(deck_name)
	if data.is_empty():
		return ["Could not load decklist."]
	return DeckValidator.validate(data["monster"], data["main"])


func is_decklist_valid_for_format(deck_name: String, format_id: String) -> bool:
	## Empty format_id = "Any" → always true. Otherwise loads the deck and runs
	## FormatValidator.validate; missing/unloadable decks count as ineligible.
	if format_id.is_empty():
		return true
	var data := load_decklist(deck_name)
	if data.is_empty():
		return false
	return FormatValidator.validate(format_id, data["monster"], data["main"]).is_empty()


func get_decklist_warnings(deck_name: String) -> Array[String]:
	## Returns an array of warning strings (e.g. no valid rank-up path).
	var data := load_decklist(deck_name)
	if data.is_empty():
		return []
	return DeckValidator.warnings(data["monster"], data["main"])


func get_decklist_preview(deck_name: String) -> String:
	var data := load_decklist(deck_name)
	if data.is_empty():
		return "Could not load decklist."

	var text := ""
	text += "[b]Monster Deck[/b]\n"
	for entry in data["monster"]:
		var template: Dictionary = CardData.CARD_TEMPLATES.get(entry["card_number"], {})
		var card_name: String = template.get("name", entry["card_number"])
		text += "  %dx %s [%s]\n" % [entry["quantity"], card_name, entry["card_number"]]

	text += "\n[b]Main Deck[/b]\n"
	var total := 0
	for entry in data["main"]:
		var template: Dictionary = CardData.CARD_TEMPLATES.get(entry["card_number"], {})
		var card_name: String = template.get("name", entry["card_number"])
		var card_type_str := ""
		match template.get("card_type", -1):
			CardEnums.CardType.MONSTER:
				card_type_str = "Monster"
			CardEnums.CardType.BATTLE:
				card_type_str = "Battle"
			CardEnums.CardType.STRATEGY:
				card_type_str = "Strategy"
		text += "  %dx %s [%s] %s\n" % [entry["quantity"], card_name, entry["card_number"], card_type_str]
		total += entry["quantity"]
	text += "\nTotal: %d cards" % total

	# Append validation errors if any
	var errors := validate_decklist(deck_name)
	if not errors.is_empty():
		text += "\n\n[color=red][b]Invalid Deck[/b][/color]\n"
		for err in errors:
			text += "[color=red]- %s[/color]\n" % err

	# Append warnings if any
	var warnings := get_decklist_warnings(deck_name)
	if not warnings.is_empty():
		text += "\n\n[color=yellow][b]Warnings[/b][/color]\n"
		for warn in warnings:
			text += "[color=yellow]- %s[/color]\n" % warn

	return text


func save_decklist(deck_name: String, monster_entries: Array, main_entries: Array, folder: String = "") -> bool:
	## Save deck to the given folder (relative to DECKLIST_DIR; "" = root).
	## Backward compat: if a deck with the same name already exists somewhere
	## else and no explicit folder was passed, save it where it currently lives.
	var sanitized_name := sanitize_filename(deck_name)
	if sanitized_name.is_empty():
		return false

	var target_folder := _sanitize_folder_path(folder)
	if folder.is_empty():
		# No explicit folder — preserve the existing deck's location if any.
		var existing := _find_decklist_path(deck_name)
		if not existing.is_empty():
			var rel := existing.trim_prefix(DECKLIST_DIR)
			var slash := rel.rfind("/")
			if slash >= 0:
				target_folder = rel.substr(0, slash)

	# Collision check: same deck name in a different folder.
	var existing_path := _find_decklist_path(deck_name)
	var target_path := _build_deck_path(deck_name, target_folder)
	if not existing_path.is_empty() and existing_path != target_path:
		# Remove the stale copy before writing the new one.
		DirAccess.remove_absolute(existing_path)

	if not target_folder.is_empty():
		DirAccess.make_dir_recursive_absolute(DECKLIST_DIR + target_folder)

	var file := FileAccess.open(target_path, FileAccess.WRITE)
	if not file:
		return false

	file.store_line(LINE_DELIMITER_MONSTER_DECK)
	for entry in monster_entries:
		file.store_line("%d %s" % [entry["quantity"], entry["card_number"]])
	file.store_line("")
	file.store_line(LINE_DELIMITER_MAIN_DECK)
	for entry in main_entries:
		file.store_line("%d %s" % [entry["quantity"], entry["card_number"]])

	file.close()
	return true


func delete_decklist(deck_name: String) -> bool:
	var path := _find_decklist_path(deck_name)
	if path.is_empty():
		return false
	var folder := get_deck_folder(deck_name)
	DirAccess.remove_absolute(path)
	_cleanup_empty_folder_chain(folder)
	for i in range(SEATS):
		if _player_decks[i] != null and _player_decks[i]["deck_name"] == deck_name:
			_player_decks[i] = null
	# Drop any bot-deck weight entry so the random-pool list stays in sync
	if GameSettings.bot_deck_weights.has(deck_name):
		GameSettings.bot_deck_weights.erase(deck_name)
		GameSettings.save()
	return true


func move_decklist(deck_name: String, target_folder: String) -> bool:
	## Move a deck file to a new folder. Returns false on collision or I/O failure.
	var src := _find_decklist_path(deck_name)
	if src.is_empty():
		return false
	var source_folder := get_deck_folder(deck_name)
	var sanitized_folder := _sanitize_folder_path(target_folder)
	var dst := _build_deck_path(deck_name, sanitized_folder)
	if src == dst:
		return true
	if FileAccess.file_exists(dst):
		# Different file already at destination — refuse to overwrite.
		return false
	if not sanitized_folder.is_empty():
		DirAccess.make_dir_recursive_absolute(DECKLIST_DIR + sanitized_folder)
	var err := DirAccess.rename_absolute(src, dst)
	if err == OK and source_folder != sanitized_folder:
		_cleanup_empty_folder_chain(source_folder)
	return err == OK


func _cleanup_empty_folder_chain(folder_path: String) -> void:
	## Walks up from folder_path toward DECKLIST_DIR removing any empty
	## directories. Stops at the first non-empty parent.
	var current := folder_path
	while not current.is_empty():
		var full := DECKLIST_DIR + current
		if not DirAccess.dir_exists_absolute(full):
			break
		if not _is_dir_empty(full):
			break
		DirAccess.remove_absolute(full)
		# Also drop any bot folder weight pinned to this folder.
		if GameSettings.bot_folder_weights.has(current):
			GameSettings.bot_folder_weights.erase(current)
			GameSettings.save()
		var slash := current.rfind("/")
		if slash < 0:
			break
		current = current.substr(0, slash)


static func _is_dir_empty(dir_path: String) -> bool:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return true
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f != "." and f != "..":
			return false
		f = dir.get_next()
	return true


func rename_folder(old_path: String, new_path: String) -> bool:
	var old_full := DECKLIST_DIR + _sanitize_folder_path(old_path)
	var new_full := DECKLIST_DIR + _sanitize_folder_path(new_path)
	if not DirAccess.dir_exists_absolute(old_full):
		return false
	if DirAccess.dir_exists_absolute(new_full):
		return false
	var err := DirAccess.rename_absolute(old_full, new_full)
	return err == OK


func delete_folder(folder_path: String, recursive: bool) -> bool:
	var sanitized := _sanitize_folder_path(folder_path)
	if sanitized.is_empty():
		return false
	var full := DECKLIST_DIR + sanitized
	if not DirAccess.dir_exists_absolute(full):
		return false
	if recursive:
		_remove_dir_recursive(full)
		return true
	# Non-recursive: only allow when empty.
	var dir := DirAccess.open(full)
	if dir == null:
		return false
	dir.list_dir_begin()
	var any := false
	var f := dir.get_next()
	while f != "":
		if f != "." and f != "..":
			any = true
			break
		f = dir.get_next()
	if any:
		return false
	DirAccess.remove_absolute(full)
	return true


func get_decklist_thumbnail_card_id(deck_name: String) -> String:
	## Returns the card id of the highest-rank monster in the deck, or "" if none.
	var data := load_decklist(deck_name)
	if data.is_empty():
		return ""
	var best_rank := -1
	var best_id := ""
	for entry in data["monster"]:
		var tpl: Dictionary = CardData.CARD_TEMPLATES.get(entry["card_number"], {})
		var rank: int = tpl.get("rank", -1)
		if rank > best_rank:
			best_rank = rank
			best_id = entry["card_number"]
	return best_id


# --- All-decks clipboard bundle ---
#
# Every deck as one paste-able text block — the way to move decks between
# apps that don't share user:// (stable vs unstable on Android/iOS/Flatpak):
#
#   [deck] Iterations/Foo        <- folder path + deck name ("" folder = root)
#   [monster deck]
#   1 EBP01-001
#   [main deck]
#   4 EBP01-010
#
# Each deck body is the single-deck clipboard format, so one block also
# pastes into the deck builder's single-deck import.

const LINE_DELIMITER_DECK := "[deck]"


## Every saved deck as one bundle text (see above).
func export_all_decks_text() -> String:
	var decks: Array[Dictionary] = []
	for entry in get_all_deck_entries():
		var data := load_decklist(entry["name"])
		if data.is_empty():
			continue
		decks.append({"name": entry["name"], "folder": entry["folder"],
				"monster": data["monster"], "main": data["main"]})
	return build_deck_bundle(decks)


## What importing a bundle would do, without writing anything — one step
## per deck: {deck, save_as, action}. A deck whose name is free is "new"
## (saved as-is, in its folder); one identical to a saved deck is "skipped";
## one that differs from a saved deck is "renamed" to "<name> (imported)".
## Saved decks are never overwritten. Empty when `text` holds no bundle.
func plan_import(text: String) -> Array[Dictionary]:
	var taken := {}
	for deck_name in get_all_decklists():
		taken[deck_name] = true
	var plan: Array[Dictionary] = []
	for deck in parse_deck_bundle(text):
		var deck_name: String = deck["name"]
		var action := "new"
		if taken.has(deck_name):
			if same_deck_contents(load_decklist(deck_name), deck):
				action = "skipped"
			else:
				deck_name = unique_import_name(deck_name, taken)
				action = "renamed"
		taken[deck_name] = true
		plan.append({"deck": deck, "save_as": deck_name, "action": action})
	return plan


## Saves a plan from plan_import. Returns {imported, renamed, skipped, failed}
## (imported includes renamed).
func apply_import(plan: Array[Dictionary]) -> Dictionary:
	var result := {"imported": 0, "renamed": 0, "skipped": 0, "failed": 0}
	for step in plan:
		if step["action"] == "skipped":
			result["skipped"] += 1
			continue
		var deck: Dictionary = step["deck"]
		if save_decklist(step["save_as"], deck["monster"], deck["main"], deck["folder"]):
			result["imported"] += 1
			if step["action"] == "renamed":
				result["renamed"] += 1
		else:
			result["failed"] += 1
	return result


## {new, renamed, skipped} counts of a plan — for the confirm prompt.
static func summarize_import_plan(plan: Array[Dictionary]) -> Dictionary:
	var counts := {"new": 0, "renamed": 0, "skipped": 0}
	for step in plan:
		counts[step["action"]] += 1
	return counts


## decks: [{name, folder, monster: [{quantity, card_number}], main: [...]}].
static func build_deck_bundle(decks: Array) -> String:
	var lines: PackedStringArray = ["# Unofficial Godzilla Sim decks (%d)" % decks.size()]
	for deck in decks:
		var folder: String = deck.get("folder", "")
		lines.append("")
		lines.append("%s %s" % [LINE_DELIMITER_DECK, deck["name"] if folder.is_empty() else folder + "/" + deck["name"]])
		lines.append(LINE_DELIMITER_MONSTER_DECK)
		for entry in deck["monster"]:
			lines.append("%d %s" % [entry["quantity"], entry["card_number"]])
		lines.append(LINE_DELIMITER_MAIN_DECK)
		for entry in deck["main"]:
			lines.append("%d %s" % [entry["quantity"], entry["card_number"]])
	return "\n".join(lines) + "\n"


## Inverse of build_deck_bundle. Blocks with no cards, or text with no
## `[deck]` lines at all (e.g. a single-deck paste), yield nothing.
static func parse_deck_bundle(text: String) -> Array[Dictionary]:
	var decks: Array[Dictionary] = []
	var header := ""
	var body: PackedStringArray = []
	for raw_line in (text + "\n" + LINE_DELIMITER_DECK).split("\n"):
		var line := raw_line.strip_edges()
		if not line.to_lower().begins_with(LINE_DELIMITER_DECK):
			body.append(line)
			continue
		if not header.is_empty():
			var data := parse_decklist_text("\n".join(body))
			if not (data["monster"].is_empty() and data["main"].is_empty()):
				var path := _sanitize_folder_path(header)
				var slash := path.rfind("/")
				decks.append({
					"name": path.substr(slash + 1),
					"folder": path.substr(0, slash) if slash >= 0 else "",
					"monster": data["monster"], "main": data["main"],
				})
		header = line.substr(LINE_DELIMITER_DECK.length()).strip_edges()
		body = []
	return decks


## Order-insensitive comparison of two parsed decks' card lists.
static func same_deck_contents(a: Dictionary, b: Dictionary) -> bool:
	for section in ["monster", "main"]:
		if _entry_counts(a.get(section, [])) != _entry_counts(b.get(section, [])):
			return false
	return true


static func _entry_counts(entries: Array) -> Dictionary:
	var counts := {}
	for entry in entries:
		var card: String = String(entry["card_number"]).to_upper()
		counts[card] = int(counts.get(card, 0)) + int(entry["quantity"])
	return counts


## "<name> (imported)", then "(imported 2)", ... — the first not in `taken`.
static func unique_import_name(deck_name: String, taken: Dictionary) -> String:
	var candidate := "%s (imported)" % deck_name
	var n := 2
	while taken.has(candidate):
		candidate = "%s (imported %d)" % [deck_name, n]
		n += 1
	return candidate


static func sanitize_filename(file_name: String) -> String:
	## Remove characters illegal in Windows filenames: \ / : * ? " < > |
	return file_name.replace("\\", "_").replace("/", "_").replace(":", "-") \
		.replace("*", "_").replace("?", "_").replace("\"", "'") \
		.replace("<", "_").replace(">", "_").replace("|", "_")


# --- Internal ---

static func _sanitize_folder_path(folder: String) -> String:
	## Splits on "/", sanitizes each segment, strips empties.
	var raw := folder.strip_edges()
	if raw.is_empty():
		return ""
	var parts: Array[String] = []
	for seg in raw.split("/", false):
		var trimmed := seg.strip_edges()
		if trimmed.is_empty():
			continue
		parts.append(sanitize_filename(trimmed))
	return "/".join(parts)


func _build_deck_path(deck_name: String, folder: String) -> String:
	var sanitized := sanitize_filename(deck_name)
	if folder.is_empty():
		return DECKLIST_DIR + sanitized + DECK_EXTENSION
	return DECKLIST_DIR + folder + "/" + sanitized + DECK_EXTENSION


func _find_decklist_path(deck_name: String) -> String:
	## Locates <deck_name>.deck anywhere under DECKLIST_DIR.
	## Prefers root, then alphabetical-first folder match.
	var sanitized := sanitize_filename(deck_name)
	var root_path := DECKLIST_DIR + sanitized + DECK_EXTENSION
	if FileAccess.file_exists(root_path):
		return root_path
	var folders := get_all_folders()
	for folder in folders:
		var p := DECKLIST_DIR + folder + "/" + sanitized + DECK_EXTENSION
		if FileAccess.file_exists(p):
			return p
	return ""


func _collect_decklist_names(dir_path: String, out: Array[String], seen: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f == "." or f == "..":
			f = dir.get_next()
			continue
		var full := dir_path.path_join(f)
		if dir.current_is_dir():
			_collect_decklist_names(full, out, seen)
		elif f.ends_with(DECK_EXTENSION):
			var deck_name := f.trim_suffix(DECK_EXTENSION)
			if not seen.has(deck_name):
				seen[deck_name] = true
				out.append(deck_name)
		f = dir.get_next()


func _collect_decklist_entries(dir_path: String, rel_folder: String, out: Array[Dictionary], seen: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f == "." or f == "..":
			f = dir.get_next()
			continue
		var full := dir_path.path_join(f)
		if dir.current_is_dir():
			var sub := f if rel_folder.is_empty() else (rel_folder + "/" + f)
			_collect_decklist_entries(full, sub, out, seen)
		elif f.ends_with(DECK_EXTENSION):
			var deck_name := f.trim_suffix(DECK_EXTENSION)
			if not seen.has(deck_name):
				seen[deck_name] = true
				out.append({"name": deck_name, "folder": rel_folder})
		f = dir.get_next()


func _collect_folder_paths(dir_path: String, rel: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f == "." or f == "..":
			f = dir.get_next()
			continue
		if dir.current_is_dir():
			var sub := f if rel.is_empty() else (rel + "/" + f)
			out.append(sub)
			_collect_folder_paths(dir_path.path_join(f), sub, out)
		f = dir.get_next()


func _remove_dir_recursive(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f == "." or f == "..":
			f = dir.get_next()
			continue
		var full := dir_path.path_join(f)
		if dir.current_is_dir():
			_remove_dir_recursive(full)
		else:
			DirAccess.remove_absolute(full)
		f = dir.get_next()
	DirAccess.remove_absolute(dir_path)


static func parse_decklist_text(content: String) -> Dictionary:
	var result := {"monster": [], "main": []}
	var current_section := ""

	for line in content.split("\n"):
		line = line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var line_lower := line.to_lower()
		if line_lower == LINE_DELIMITER_MONSTER_DECK or line_lower == "monster deck:":
			current_section = "monster"
			continue
		if line_lower == LINE_DELIMITER_MAIN_DECK or line_lower == "main deck:":
			current_section = "main"
			continue
		if current_section.is_empty():
			continue

		var parts := line.split(" ", false)
		if parts.size() >= 2:
			var qty := int(parts[0])
			var card_number := parts[1].strip_edges().to_upper()
			if qty > 0 and not card_number.is_empty():
				result[current_section].append({"quantity": qty, "card_number": card_number})

	return result


## Build deck card arrays straight from wire entries without touching the
## per-process _player_decks slots. Used by the dedicated server, where each
## room carries its own decks (player_id only seeds the per-copy instance-id
## suffix). Returns {"monster_deck": Array, "main_deck": Array}.
func build_deck_from_entries(player_id: int, monster_entries: Array, main_entries: Array) -> Dictionary:
	var main_deck: Array[Dictionary] = []
	for entry in main_entries:
		var template: Dictionary = CardData.CARD_TEMPLATES.get(entry["card_number"], {})
		if template.is_empty():
			push_warning("DecklistManager: card not found in registry: %s" % entry["card_number"])
			continue
		for i in range(entry["quantity"]):
			var card := template.duplicate()
			card["id"] = "%s_%d_%d" % [entry["card_number"], player_id, i]
			main_deck.append(card)
	return {
		"monster_deck": _build_monster_deck(monster_entries),
		"main_deck": main_deck,
	}


func _build_monster_deck(entries: Array) -> Array[Dictionary]:
	var deck: Array[Dictionary] = []
	for entry in entries:
		var template: Dictionary = CardData.CARD_TEMPLATES.get(entry["card_number"], {})
		if template.is_empty():
			push_warning("DecklistManager: monster card not found: %s" % entry["card_number"])
			continue
		for i in range(entry["quantity"]):
			var card := template.duplicate()
			card["id"] = entry["card_number"]
			deck.append(card)
	# Sort by rank so monster progression works correctly
	deck.sort_custom(func(a, b): return a.get("rank", 0) < b.get("rank", 0))
	return deck


## Seed table for the ready-made starter decks: deck name -> decklist text.
## Reprints inside each list are the printing whose card text matches the
## official starter list (art differs per printing; see tests/unit/test_starter_decks.gd).
static func default_decklist_texts() -> Dictionary:
	var godzilla_minus_one := LINE_DELIMITER_MONSTER_DECK + """
1 ESD01-001
1 ESD01-002
1 ESD01-003
1 ESD01-004

""" + LINE_DELIMITER_MAIN_DECK + """
2 ESD01-002
4 ESD01-005
2 ESD01-003
4 ESD01-006
2 ESD01-004
4 ESD01-007
4 ESD01-008
4 ESD01-009
4 ESD01-011
4 ESD01-010
4 ESD01-012
2 EPR-004
4 ESD01-013
2 ESD01-014
4 ESD01-015"""

	var heisei_godzilla := LINE_DELIMITER_MONSTER_DECK + """
1 ESD02-001
1 ESD02-002
1 ESD02-003
1 ESD02-004

""" + LINE_DELIMITER_MAIN_DECK + """
3 ESD02-003
4 ESD02-005
3 ESD02-004
4 ESD02-006
4 ESD02-007
4 ESD02-008
4 ESD02-009
4 ESD02-010
4 ESD02-011
4 ESD02-012
2 ESD02-013
2 EPR-004
4 ESD02-014
4 ESD02-015"""

	var godzilla_2026 := LINE_DELIMITER_MONSTER_DECK + """
1 ESD03-001
1 ESD03-002
1 ESD03-003
1 ESD03-004

""" + LINE_DELIMITER_MAIN_DECK + """
4 EBP01-002
3 ESD01-005
3 ESD03-002
3 EBP01-003
3 EBP01-009
3 ESD03-003
3 ESD03-004
3 ESD03-005
4 ESD03-006
2 EBP01-075
4 ESD01-012
3 ESD03-007
4 EPR-004
2 EBP01-029
3 EBP01-030
3 ESD03-008"""

	var destoroyah := LINE_DELIMITER_MONSTER_DECK + """
1 ESD04-001
1 ESD04-002
1 ESD04-003
1 ESD04-004

""" + LINE_DELIMITER_MAIN_DECK + """
3 ESD04-002
3 ESD04-003
2 ESD04-004
4 EBP02-030
4 EBP01-049
4 EBP01-054
2 EBP01-059
2 EBP01-060
4 EBP02-033
4 EBP02-034
4 EBP02-037
2 ESD04-005
4 EBP01-062
1 EBP01-077
3 EBP01-064
2 EBP01-065
2 ESD04-006"""

	var king_ghidorah_1991 := LINE_DELIMITER_MONSTER_DECK + """
1 EBP02-047
1 EBP02-048
1 ESD05-001
1 ESD05-002

""" + LINE_DELIMITER_MAIN_DECK + """
3 EBP02-047
4 EBP02-045
3 EBP02-048
4 EBP02-046
4 EBP02-049
3 ESD05-001
2 ESD05-002
4 EBP02-058
4 ESD05-003
2 EBP02-065
3 EBP02-066
2 EBP02-068
4 ESD05-004
2 EPR-014
3 EBP02-071
3 ESD05-005"""

	return {
		"Starter Deck - Godzilla Minus One": godzilla_minus_one,
		"Starter Deck - Heisei Series Godzilla": heisei_godzilla,
		"Starter Deck - Godzilla (2026)": godzilla_2026,
		"Starter Deck - Destoroyah": destoroyah,
		"Starter Deck - King Ghidorah (1991)": king_ghidorah_1991,
	}


func _create_default_decklist() -> void:
	var defaults := default_decklist_texts()
	for deck_name: String in defaults:
		var path: String = DECKLIST_DIR + sanitize_filename(deck_name) + DECK_EXTENSION
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file:
			file.store_string(defaults[deck_name])
			file.close()
