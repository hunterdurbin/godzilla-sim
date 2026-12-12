class_name Lesson
extends RefCounted

## A **lesson** read from its hand-editable JSON file (GLOSSARY: Lesson;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 24, 25): the preset
## board (a GameSerializer `lesson` snapshot file the lesson names), the
## scripted seat's game actions and the ordered steps. Format and an
## example: scripts/tutorial/README.md § Lesson file. `load_file` reports
## every mistake it finds (`errors`), so a hand edit fails with a line per
## problem instead of a broken lesson.

const FORMAT := 1
## The human plays P1 (player id 0, NetworkManager.LESSON_HUMAN_SEAT) and
## the script P2 (docs/tutorial/README.md § Conventions).
const HUMAN_SEAT := 0
const SCRIPTED_SEAT := 1
const SEATS := {"P1": HUMAN_SEAT, "P2": SCRIPTED_SEAT}

const _TOP_KEYS: Array[String] = ["format", "snapshot", "script", "steps"]
const _STEP_KEYS: Array[String] = [
	"kind", "text", "spotlight", "spotlight_after", "card", "dialog", "action", "answers", "wait",
]
const _CARD_KEYS: Array[String] = ["card", "at", "callouts"]
## The param a board commit of each card play always carries
## (BoardInputRouter): an action step of that play must fix it, or no
## commit could match the step (row 18: one game action, its zone included).
const _STEP_ACTION_PARAMS: Dictionary[String, String] = {"PLAY_BATTLE": "zone_index", "PLAY_STRATEGY": "strategy_index"}

## The file the lesson was read from.
var path: String = ""
## The preset board: a GameSerializer snapshot (mode `lesson`).
var snapshot: Dictionary = {}
## The snapshot's game_seed: Restart seeds the RNG with it again.
var game_seed: int = 0
## The scripted seat's game actions (LessonPlayerInput.set_seat_script).
var script_entries: Array[Dictionary] = []
var steps: Array[LessonStep] = []
## Problems found while reading; a lesson with any is not playable.
var errors: Array[String] = []


## Read the lesson at `file_path` (res:// or user://). Check `errors`.
static func load_file(file_path: String) -> Lesson:
	var lesson := Lesson.new()
	lesson.path = file_path
	var data: Variant = _read_json(file_path, lesson.errors)
	if data is Dictionary:
		lesson._parse(data, file_path.get_base_dir())
	elif lesson.errors.is_empty():
		lesson.errors.append("%s: not a JSON object" % file_path)
	lesson._report()
	return lesson


## Read a lesson from parsed JSON `data`; a relative snapshot path is
## resolved against `base_dir`. Check `errors`.
static func from_data(data: Dictionary, base_dir: String) -> Lesson:
	var lesson := Lesson.new()
	lesson._parse(data, base_dir)
	lesson._report()
	return lesson


func is_valid() -> bool:
	return errors.is_empty()


func _report() -> void:
	for e in errors:
		push_warning("[Lesson] %s%s" % ["%s: " % path if not path.is_empty() else "", e])


# --- Parsing ---

func _parse(data: Dictionary, base_dir: String) -> void:
	_unknown_keys(data, _TOP_KEYS, "lesson")
	if not LessonStep.same_value(data.get("format"), FORMAT):
		errors.append("format must be %d" % FORMAT)
	var snap_ref: Variant = data.get("snapshot")
	if snap_ref is String and not snap_ref.is_empty():
		var snap_path: String = snap_ref if snap_ref.contains("://") else base_dir.path_join(snap_ref).simplify_path()
		var snap: Variant = _read_json(snap_path, errors)
		if snap is Dictionary and snap.get("players") is Array:
			snapshot = snap
			game_seed = int(snap.get("game_seed", 0))
			if str(snap.get("mode", "")) != GameSerializer.MODE_LESSON:
				errors.append("snapshot %s: mode is '%s', not '%s' (F4 Save lesson…)" % [snap_path, snap.get("mode", ""), GameSerializer.MODE_LESSON])
		elif snap != null:
			errors.append("snapshot %s: not a GameSerializer snapshot" % snap_path)
	else:
		errors.append("snapshot: the path of the preset board's snapshot file is missing")
	var raw_script: Variant = data.get("script", [])
	if raw_script is Array:
		for i in range(raw_script.size()):
			var entry: Variant = raw_script[i]
			if entry is Dictionary and _check_entry(entry, "script entry %d" % (i + 1)):
				script_entries.append(entry)
			elif not entry is Dictionary:
				errors.append("script entry %d: not an object" % (i + 1))
	else:
		errors.append("script: not a list")
	var raw_steps: Variant = data.get("steps")
	if not raw_steps is Array or raw_steps.is_empty():
		errors.append("steps: a non-empty list is required")
		return
	for i in range(raw_steps.size()):
		var step := _parse_step(raw_steps[i], "step %d" % (i + 1))
		if step != null:
			steps.append(step)
	if steps.size() == raw_steps.size() and not steps[-1].is_explain():
		errors.append("step %d: the last step is the goal (the recap) and must be an explain step" % steps.size())


func _parse_step(raw: Variant, where: String) -> LessonStep:
	if not raw is Dictionary:
		errors.append("%s: not an object" % where)
		return null
	var data: Dictionary = raw
	var before := errors.size()
	_unknown_keys(data, _STEP_KEYS, where)
	var step := LessonStep.new()
	step.kind = str(data.get("kind", ""))
	if step.kind not in LessonStep.KINDS:
		errors.append("%s: kind must be one of %s" % [where, LessonStep.KINDS])
	step.text = str(data.get("text", ""))
	if not data.get("text") is String or step.text.is_empty():
		errors.append("%s: text (a translation key) is required" % where)
	step.spotlight = _names(data.get("spotlight", []), "%s: spotlight" % where)
	step.spotlight_after = _names(data.get("spotlight_after", []), "%s: spotlight_after" % where)
	step.dialog = str(data.get("dialog", LessonStep.DIALOG_CENTRE))
	if step.dialog not in LessonStep.DIALOG_POSITIONS:
		errors.append("%s: dialog must be one of %s" % [where, LessonStep.DIALOG_POSITIONS])
	if data.has("card"):
		step.card = _parse_card(data["card"], "%s: card" % where)
	if step.is_action():
		var act: Variant = data.get("action")
		if act is Dictionary and _check_entry(act, "%s: action" % where) \
				and _fixes_its_zone(act, "%s: action" % where):
			step.action = act
		elif not act is Dictionary:
			errors.append("%s: an action step names its game action in \"action\"" % where)
		var raw_answers: Variant = data.get("answers", [])
		if raw_answers is Array:
			for a: Variant in raw_answers:
				if a is Dictionary and a.has("choice") and _check_entry(a, "%s: answers" % where):
					step.answers.append(a)
				else:
					errors.append("%s: answers holds {\"choice\": ...} entries only" % where)
		else:
			errors.append("%s: answers is not a list" % where)
		if data.has("wait"):
			errors.append("%s: an action step cannot wait (use an explain step before it)" % where)
	elif step.is_explain():
		if data.has("action") or data.has("answers"):
			errors.append("%s: an explain step names no game action" % where)
		if data.has("wait"):
			step.wait = _parse_wait(data["wait"], "%s: wait" % where)
		if not step.spotlight_after.is_empty() and step.wait == null:
			errors.append("%s: spotlight_after needs a wait" % where)
	return step if errors.size() == before else null


func _parse_card(raw: Variant, where: String) -> Dictionary:
	if not raw is Dictionary or not raw.get("card") is String or not raw.get("at") is String:
		errors.append("%s: {\"card\": \"<id>\", \"at\": \"<board element>\", \"callouts\": [...]} expected" % where)
		return {}
	_unknown_keys(raw, _CARD_KEYS, where)
	var callouts := _names(raw.get("callouts", []), "%s callouts" % where)
	return {"card": raw["card"], "at": raw["at"], "callouts": callouts}


func _parse_wait(raw: Variant, where: String) -> LessonWait:
	if not raw is Dictionary:
		errors.append("%s: not an object" % where)
		return null
	if raw.has("moment") == raw.has("scripted_action"):
		errors.append("%s: give exactly one of \"moment\" or \"scripted_action\"" % where)
		return null
	if raw.has("scripted_action"):
		_unknown_keys(raw, ["scripted_action"] as Array[String], where)
		var n: Variant = raw["scripted_action"]
		if not (n is int or n is float) or int(n) < 1 or int(n) > script_entries.size():
			errors.append("%s: scripted_action counts the script's entries from 1 (1..%d)" % [where, script_entries.size()])
			return null
		return LessonWait.for_scripted_action(SCRIPTED_SEAT, int(n) - 1)
	_unknown_keys(raw, ["moment", "seat"] as Array[String], where)
	var moment := StringName(str(raw["moment"]))
	if moment not in LessonPlayerInput.MOMENTS:
		errors.append("%s: moment must be one of %s" % [where, LessonPlayerInput.MOMENTS])
		return null
	if moment == LessonPlayerInput.SCRIPTED_ACTION:
		errors.append("%s: wait for a scripted game action with \"scripted_action\"" % where)
		return null
	var seat := LessonPlayerInput.ANY_SEAT
	if raw.has("seat"):
		if not SEATS.has(str(raw["seat"])):
			errors.append("%s: seat must be P1 or P2" % where)
			return null
		seat = SEATS[str(raw["seat"])]
	return LessonWait.for_moment(moment, seat)


## A script-entry-shaped game action: a main-phase action by ActionType
## name, or an answer to a known engine choice.
func _check_entry(entry: Dictionary, where: String) -> bool:
	if entry.has("action") == entry.has("choice"):
		errors.append("%s: give exactly one of \"action\" or \"choice\"" % where)
		return false
	if entry.has("action") and not CardEnums.ActionType.has(str(entry["action"])):
		errors.append("%s: action must be one of %s" % [where, CardEnums.ActionType.keys()])
		return false
	if entry.has("choice") and str(entry["choice"]) not in LessonStep.CHOICE_KINDS:
		errors.append("%s: choice must be one of %s" % [where, LessonStep.CHOICE_KINDS])
		return false
	if entry.has("params") and not entry["params"] is Dictionary:
		errors.append("%s: params is not an object" % where)
		return false
	return true


## A step's card play names the zone it goes to (`_STEP_ACTION_PARAMS`).
func _fixes_its_zone(entry: Dictionary, where: String) -> bool:
	var needed: String = _STEP_ACTION_PARAMS.get(str(entry.get("action", "")), "")
	if needed.is_empty():
		return true
	var value: Variant = entry.get("params", {}).get(needed)
	if value is int or value is float:
		return true
	errors.append("%s: %s needs \"params\": {\"%s\": N} (the zone the player plays to)" % [where, entry["action"], needed])
	return false


func _names(raw: Variant, where: String) -> Array[String]:
	var out: Array[String] = []
	if not raw is Array:
		errors.append("%s: not a list of names" % where)
		return out
	for n: Variant in raw:
		if n is String and not n.is_empty():
			out.append(n)
		else:
			errors.append("%s: %s is not a name" % [where, str(n)])
	return out


func _unknown_keys(data: Dictionary, known: Array[String], where: String) -> void:
	for key: Variant in data:
		if str(key) not in known:
			errors.append("%s: unknown key \"%s\" (known: %s)" % [where, key, known])


static func _read_json(file_path: String, errs: Array[String]) -> Variant:
	if not FileAccess.file_exists(file_path):
		errs.append("%s: no such file" % file_path)
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file_path)) != OK:
		errs.append("%s:%d: %s" % [file_path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data
