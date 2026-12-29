class_name ReplayData
extends RefCounted

## Data class for a recorded game replay. Each snapshot captures the full game
## state at a turn boundary plus the log lines produced during that turn.
##
## The All Together keys (hunterdurbin/godzilla-sim-issue-tracker#344; #235
## Q248, Q249): a file recorded at an All Together table is version 2 and
## names its `table` (GameState.Table, an int as in a save), `seat_count`,
## `format` and `bot_difficulties` (per seat, the SessionConfig's
## BotConfig.Difficulty ints, LocalTableSetup.NO_BOT for a seat no bot
## plays; its `bot_difficulty` is ""), with every seat's name and deck, and
## each snapshot every seat's PlayerState and the `counter_opponent_id`; and
## `human_seat`, the seat the recorder's human played
## (hunterdurbin/godzilla-sim-issue-tracker#346, Q292; absent in a file
## recorded before it, or with no local human). A
## file that names no table is Head-to-head: a Head-to-head file is written
## as before them, version 1, key for key, and an older file loads unchanged.

const REPLAY_DIR := "user://replays/"
## The newest format: an All Together file's.
const REPLAY_VERSION := 2
## A Head-to-head file's version, the format before the All Together keys.
const HEAD_TO_HEAD_REPLAY_VERSION := 1
const MAX_RECENT_REPLAYS := 50

## The version the file was read with (a recorded replay writes its table's:
## `to_dict`).
var version: int = HEAD_TO_HEAD_REPLAY_VERSION
var game_version: String = ""
var timestamp: String = ""
var timestamp_unix: float = 0.0  # UTC unix seconds; 0 = unknown (legacy replay)
var game_seed: int = 0
var player_names: Array[String] = ["Player 1", "Player 2"]
var deck_names: Array[String] = ["", ""]
var mode: String = ""  # "solo", "solo_bot", "lan", "online"
var bot_difficulty: String = ""
var winner_id: int = -1
var win_reason: String = ""
var first_player_id: int = 0
var total_turns: int = 0
var label: String = ""
## The table the match seated; absent from the file = Head-to-head.
var table: GameState.Table = GameState.Table.HEAD_TO_HEAD
## Seats at the table (written at All Together only).
var seat_count: int = 2
## The match's format (written at All Together only).
var format: String = ""
## Per seat, the bot's BotConfig.Difficulty or LocalTableSetup.NO_BOT
## (written at All Together only, in place of `bot_difficulty`).
var bot_difficulties: Array[int] = []
## The seat the recorder's human played (written at All Together only, when
## known); -1 = not recorded (ReplaySeats.recorder_seat falls back).
var human_seat: int = -1
var snapshots: Array[Dictionary] = []
# Each snapshot: { turn_number, current_player_id, phase, players: [serialized, one per seat], log_lines: [],
#   flights: [] (CardFlight dicts, full ids; missing in replays recorded before
#   hunterdurbin/godzilla-sim-issue-tracker#241),
#   totals: [[counter power, threat level], one per seat] (the real totals, read
#   by totals_of; missing in replays recorded before
#   hunterdurbin/godzilla-sim-issue-tracker#359),
#   counter_opponent_id (All Together only: GameState.counter_opponent_id, -1
#   outside a counter phase's choice) }

## Static var for passing replay data to the viewer scene.
static var pending_replay: ReplayData = null


func is_all_together() -> bool:
	return table == GameState.Table.ALL_TOGETHER


## The file's dictionary: a Head-to-head replay's keys only, or those plus
## the All Together keys (the class comment).
func to_dict() -> Dictionary:
	var data := {
		"version": REPLAY_VERSION if is_all_together() else version,
		"game_version": game_version,
		"timestamp": timestamp,
		"timestamp_unix": timestamp_unix,
		"game_seed": game_seed,
		"player_names": Array(player_names),
		"deck_names": Array(deck_names),
		"mode": mode,
		"bot_difficulty": bot_difficulty,
		"winner_id": winner_id,
		"win_reason": win_reason,
		"first_player_id": first_player_id,
		"total_turns": total_turns,
		"label": label,
		"snapshots": snapshots,
	}
	if is_all_together():
		data["table"] = int(table)
		data["seat_count"] = seat_count
		data["format"] = format
		data["bot_difficulties"] = Array(bot_difficulties)
		if human_seat >= 0:
			data["human_seat"] = human_seat
	return data


## Read a file's dictionary (`to_dict`'s, or a JSON parse of one: ints may
## be floats). Every seat's name and deck is kept, at least two
## ("Player N" and "" where the file names none); a file that names no table
## is Head-to-head.
func from_dict(data: Dictionary) -> void:
	version = int(data.get("version", HEAD_TO_HEAD_REPLAY_VERSION))
	game_version = data.get("game_version", "")
	timestamp = data.get("timestamp", "")
	timestamp_unix = data.get("timestamp_unix", 0.0)
	game_seed = data.get("game_seed", 0)
	var seats := seats_of(data)
	table = seats["table"]
	seat_count = seats["seat_count"]
	player_names = seats["player_names"]
	deck_names = seats["deck_names"]
	format = str(data.get("format", ""))
	bot_difficulties = []
	for d: Variant in data.get("bot_difficulties", []):
		bot_difficulties.append(int(d))
	human_seat = int(data.get("human_seat", -1))
	mode = data.get("mode", "")
	bot_difficulty = data.get("bot_difficulty", "")
	winner_id = data.get("winner_id", -1)
	win_reason = data.get("win_reason", "")
	first_player_id = data.get("first_player_id", 0)
	total_turns = data.get("total_turns", 0)
	label = data.get("label", "")
	var raw_snaps: Array = data.get("snapshots", [])
	snapshots = []
	for s in raw_snaps:
		snapshots.append(s)


## Keep only the log tokens in every snapshot's `log_lines`. For a replay
## received from the host, whose recorder writes nothing else: a String there
## would reach the viewer's BBCode as written. Local files are not filtered
## (replays from before tokens hold rendered BBCode lines).
func drop_non_token_log_lines() -> void:
	for snap: Dictionary in snapshots:
		if not snap.has("log_lines"):
			continue
		var lines: Variant = snap["log_lines"]
		snap["log_lines"] = (lines as Array).filter(func(line: Variant) -> bool: return line is Dictionary) \
				if lines is Array else []


## The seats a replay file's dictionary names: `table` (Head-to-head where
## it names none), `seat_count` (2 at Head-to-head) and every seat's
## `player_names` and `deck_names`, at least two ("Player N" and "" where it
## names none). Shared by from_dict and the list's metadata_of.
static func seats_of(data: Dictionary) -> Dictionary:
	var at := int(data.get("table", GameState.Table.HEAD_TO_HEAD)) == GameState.Table.ALL_TOGETHER
	var pn: Array = data.get("player_names", [])
	var dn: Array = data.get("deck_names", [])
	var count := int(data.get("seat_count", maxi(2, pn.size()))) if at else 2
	var seats := maxi(count, maxi(2, pn.size()))
	return {
		"table": GameState.Table.ALL_TOGETHER if at else GameState.Table.HEAD_TO_HEAD,
		"seat_count": count,
		"player_names": _per_seat(pn, seats, func(seat: int) -> String: return "Player %d" % (seat + 1)),
		"deck_names": _per_seat(dn, maxi(seats, dn.size()), func(_seat: int) -> String: return ""),
	}


## `values` as `seats` strings, `fallback.call(seat)` past its end.
static func _per_seat(values: Array, seats: int, fallback: Callable) -> Array[String]:
	var out: Array[String] = []
	for seat in range(seats):
		out.append(str(values[seat]) if seat < values.size() else str(fallback.call(seat)))
	return out


## The card flights `snapshot` recorded (CardFlight dicts, full ids), decoded
## off the JSON (ints restored; anything malformed dropped). [] for a
## snapshot of a replay recorded before flights existed: those play with none
## and are never back-filled (hunterdurbin/godzilla-sim-issue-tracker#239 row 14).
static func flights_of(snapshot: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = snapshot.get("flights", [])
	if not raw is Array:
		return out
	for item: Variant in raw:
		var flight := CardFlight.from_wire(item)
		if not flight.is_empty():
			out.append(flight)
	return out


## `seat`'s real totals `snapshot` recorded, [counter power, threat level] as
## the live board's labels showed them; [] for a snapshot without them (a
## replay recorded before hunterdurbin/godzilla-sim-issue-tracker#359) or
## with anything malformed there: the viewer shows the printed totals.
static func totals_of(snapshot: Dictionary, seat: int) -> Array[int]:
	var out: Array[int] = []
	var raw: Variant = snapshot.get("totals")
	if not raw is Array or seat < 0 or seat >= (raw as Array).size():
		return out
	var pair: Variant = raw[seat]
	if not pair is Array or (pair as Array).size() != 2:
		return out
	for value: Variant in pair:
		if not (value is int or value is float):
			return [] as Array[int]
		out.append(int(value))
	return out


static func local_datetime_string_from_unix(unix: float) -> String:
	## Converts a UTC unix timestamp to a "YYYY-MM-DD HH:MM:SS" string in the
	## local timezone (matching the format used by ReplayRecorder).
	var bias_seconds: int = Time.get_time_zone_from_system().bias * 60
	return Time.get_datetime_string_from_unix_time(int(unix) + bias_seconds).replace("T", " ")


# -- Versioned directory helpers --

static func _get_game_version() -> String:
	var ver: String = ProjectSettings.get_setting("application/config/version", "")
	ver = ver.replace("/", "_").replace("\\", "_").replace(":", "_") \
		.replace(" ", "_").replace("*", "_").replace("?", "_")
	return ver if not ver.is_empty() else "unknown"


static func get_version_recent_dir(ver: String) -> String:
	return REPLAY_DIR + ver + "/recent/"


static func get_version_favorites_dir(ver: String) -> String:
	return REPLAY_DIR + ver + "/favorites/"


static func _ensure_dirs() -> void:
	var ver := _get_game_version()
	DirAccess.make_dir_recursive_absolute(get_version_recent_dir(ver))
	DirAccess.make_dir_recursive_absolute(get_version_favorites_dir(ver))
	_migrate_flat_replays()


static func _migrate_flat_replays() -> void:
	var dir := DirAccess.open(REPLAY_DIR)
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
		var path := REPLAY_DIR + f
		var meta := _load_metadata_from_file(path)
		if meta.is_empty():
			continue
		var ver: String = meta.get("game_version", "")
		ver = ver.replace("/", "_").replace("\\", "_").replace(":", "_") \
			.replace(" ", "_").replace("*", "_").replace("?", "_")
		if ver.is_empty():
			ver = "unknown"
		var dest_dir := get_version_recent_dir(ver)
		DirAccess.make_dir_recursive_absolute(dest_dir)
		DirAccess.rename_absolute(path, dest_dir + f)


# -- File operations --

static func save_to_file(replay: ReplayData, path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(replay.to_dict(), "\t"))
	return OK


static func load_from_file(path: String) -> ReplayData:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return null
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return null
	var data: Dictionary = json.data
	var replay := ReplayData.new()
	replay.from_dict(data)
	return replay


static func _load_metadata_from_file(path: String) -> Dictionary:
	## Reads JSON and returns metadata dict without deserializing snapshots.
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {}
	var data: Dictionary = json.data
	return metadata_of(data)


## A list row's metadata of a replay file's dictionary: every seat's name and
## deck (at least two), the table (Head-to-head where the file names none)
## and its seat count.
static func metadata_of(data: Dictionary) -> Dictionary:
	var seats := seats_of(data)
	return {
		"timestamp": data.get("timestamp", ""),
		"player_names": Array(seats["player_names"]),
		"winner_id": data.get("winner_id", -1),
		"turns": data.get("total_turns", 0),
		"mode": data.get("mode", ""),
		"deck_names": Array(seats["deck_names"]),
		"game_version": data.get("game_version", ""),
		"label": data.get("label", ""),
		"table": int(seats["table"]),
		"seat_count": seats["seat_count"],
	}


static func list_replays() -> Array[Dictionary]:
	## Returns [{path, timestamp, player_names, winner_id, turns, mode, deck_names,
	##   game_version, label, is_favorite}] sorted newest first.
	_ensure_dirs()
	var dir := DirAccess.open(REPLAY_DIR)
	if not dir:
		return []

	var entries: Array[Dictionary] = []

	# Scan all version subdirectories
	dir.list_dir_begin()
	var ver_name := dir.get_next()
	while not ver_name.is_empty():
		if dir.current_is_dir() and not ver_name.begins_with("."):
			_scan_subdir(REPLAY_DIR + ver_name + "/recent/", false, entries)
			_scan_subdir(REPLAY_DIR + ver_name + "/favorites/", true, entries)
		ver_name = dir.get_next()
	dir.list_dir_end()

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["timestamp"] > b["timestamp"]
	)
	return entries


static func _scan_subdir(dir_path: String, is_favorite: bool, entries: Array[Dictionary]) -> void:
	var sub := DirAccess.open(dir_path)
	if not sub:
		return
	sub.list_dir_begin()
	var fname := sub.get_next()
	while not fname.is_empty():
		if fname.ends_with(".json"):
			var path := dir_path + fname
			var meta := _load_metadata_from_file(path)
			if not meta.is_empty():
				meta["path"] = path
				meta["is_favorite"] = is_favorite
				entries.append(meta)
		fname = sub.get_next()
	sub.list_dir_end()


# -- Management methods --

static func toggle_favorite(path: String) -> String:
	## Moves file between recent/ and favorites/ in the same version dir.
	## Returns the new path.
	var fname := path.get_file()
	var dir_part := path.get_base_dir()  # e.g. user://replays/1.0/recent
	var parent := dir_part.get_base_dir()  # e.g. user://replays/1.0

	var new_dir: String
	if "/favorites/" in path or dir_part.ends_with("/favorites"):
		new_dir = parent + "/recent/"
	else:
		new_dir = parent + "/favorites/"
	DirAccess.make_dir_recursive_absolute(new_dir)
	var new_path := new_dir + fname
	DirAccess.rename_absolute(path, new_path)
	return new_path


static func update_label(path: String, new_label: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return
	var data: Dictionary = json.data
	file = null  # Close read handle
	data["label"] = new_label
	var wf := FileAccess.open(path, FileAccess.WRITE)
	if wf:
		wf.store_string(JSON.stringify(data, "\t"))


static func delete_replay(path: String) -> void:
	DirAccess.remove_absolute(path)


static func delete_all_recent() -> int:
	## Deletes all .json files in recent/ folders across all versions. Returns count.
	var dir := DirAccess.open(REPLAY_DIR)
	if not dir:
		return 0
	var count := 0
	dir.list_dir_begin()
	var ver_name := dir.get_next()
	while not ver_name.is_empty():
		if dir.current_is_dir() and not ver_name.begins_with("."):
			var recent_dir := REPLAY_DIR + ver_name + "/recent/"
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


static func prune_recent(ver: String, max_count: int = MAX_RECENT_REPLAYS) -> void:
	## Deletes oldest recent replays beyond max_count for a given version.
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
	# Filenames encode timestamp so lexicographic sort = chronological
	files.sort()
	var to_remove := files.size() - max_count
	for i in to_remove:
		DirAccess.remove_absolute(recent_dir + files[i])


static func get_replay_base_dir() -> String:
	return ProjectSettings.globalize_path(REPLAY_DIR)
