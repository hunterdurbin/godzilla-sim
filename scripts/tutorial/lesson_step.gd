class_name LessonStep
extends RefCounted

## One **step** of a lesson (GLOSSARY: Step;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 11, 18, 26, 27 as
## amended), as read from a lesson file (`Lesson`; format in
## scripts/tutorial/README.md). Plain data plus the matching rules the step
## engine and the board's lesson IntentPolicy share.

const EXPLAIN := "explain"
const ACTION := "action"
const KINDS: Array[String] = [EXPLAIN, ACTION]

const DIALOG_TOP := "top"
const DIALOG_CENTRE := "centre"
const DIALOG_BOTTOM := "bottom"
const DIALOG_POSITIONS: Array[String] = [DIALOG_TOP, DIALOG_CENTRE, DIALOG_BOTTOM]

## Engine choices a game action can answer: the PlayerInput methods, as
## named by a script entry's "choice" (LessonPlayerInput class doc).
const CHOICE_KINDS: Array[String] = [
	"choose_option", "search_cards", "select_cards", "choose_hand_discards",
	"select_hand_card", "select_zone", "select_zones", "select_strategy",
	"arrange_deck", "choose_rankup",
]

## EXPLAIN or ACTION.
var kind: String = EXPLAIN
## Translation key of the step's text (row 15).
var text: String = ""
## Named board elements lit together (BoardTargets names, seat-relative:
## `P1.Zone2`, `ActionPanel/Row2/EndMain`, runs `P1.Zone1…P1.Zone8`).
var spotlight: Array[String] = []
## Names lit instead of `spotlight` once the step's wait is met (the lesson
## scripts' `A → B`); [] keeps `spotlight`.
var spotlight_after: Array[String] = []
## The one card shown enlarged, or {}: {"card": "<base id>", "at": "<board
## element it is in>", "callouts": ["rank", ...]}.
var card: Dictionary = {}
## Where the dialog prefers to sit: one of DIALOG_POSITIONS.
var dialog: String = DIALOG_CENTRE
## ACTION: the one game action the step names, in the script-entry shape
## (`{"action": "<ActionType name>", "card": "<id>", "params": {...}}` or
## `{"choice": "<kind>", ...}`).
var action: Dictionary = {}
## ACTION: fixed answers to the engine choices the action opens (row 27),
## script-entry shaped `{"choice": ...}` entries.
var answers: Array[Dictionary] = []
## EXPLAIN: what the step waits for, or null.
var wait: LessonWait = null


func is_explain() -> bool:
	return kind == EXPLAIN


func is_action() -> bool:
	return kind == ACTION


## ACTION: the step's game action and its fixed answers, script-entry
## shaped; [] for an explain step.
func allowed_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if is_action():
		entries.append(action)
		entries.append_array(answers)
	return entries


## True when the step's game action is a main-phase action (not an answer).
func names_main_action() -> bool:
	return action.has("action")


## The named main-phase action as a CardEnums.ActionType, or -1.
func main_action_type() -> int:
	return CardEnums.ActionType.get(str(action.get("action", "")), -1)


## True if `action_type` with `card_id` (a base id, "" for none) and
## `params` (TurnManager.submit_action params; "hand_index" ignored) is the
## step's main-phase game action. A param the step fixes but `params` leaves
## out is not yet chosen and does not refuse (a board probing a staging
## gesture); a commit always carries every param, so a card play's step
## always fixes its zone (Lesson rejects one that does not).
func matches_main_action(action_type: int, card_id: String, params: Dictionary) -> bool:
	if not is_action() or not names_main_action() or action_type != main_action_type():
		return false
	if action.has("card") and str(action["card"]) != card_id:
		return false
	var fixed: Dictionary = action.get("params", {})
	for key: Variant in params:
		if str(key) == "hand_index":
			continue
		if not fixed.has(key) or not LessonStep.same_value(fixed[key], params[key]):
			return false
	return true


## True if `entry` (an answer in the script-entry shape, as
## LessonPlayerInput.choice_answered reports it) is the step's game action.
func matches_choice_action(entry: Dictionary) -> bool:
	return is_action() and not names_main_action() and LessonStep.same_answer(action, entry)


## True if `entry` answers an engine choice the way this action step allows:
## it is the step's game action, or one of its fixed answers.
func allows_answer(entry: Dictionary) -> bool:
	if matches_choice_action(entry):
		return true
	if not is_action():
		return false
	for fixed in answers:
		if LessonStep.same_answer(fixed, entry):
			return true
	return false


## Two answers in the script-entry shape are the same: same choice and the
## same value / card / cards (order-free) / keep (in order) and discard
## (order-free) / skip / decline. Numbers compare as ints (parsed data gives floats).
static func same_answer(a: Dictionary, b: Dictionary) -> bool:
	if str(a.get("choice", "")) != str(b.get("choice", "")):
		return false
	for key: String in ["card", "skip", "decline", "keep"]:
		if not same_value(a.get(key), b.get(key)):
			return false
	var unordered: Array[String] = ["cards", "discard"]
	if str(a.get("choice")) == "select_zones":
		unordered.append("value")
	elif not same_value(a.get("value"), b.get("value")):
		return false
	for key: String in unordered:
		if not same_value(_sorted(a.get(key)), _sorted(b.get(key))):
			return false
	return true


## Values equal, numbers compared as ints and arrays element-wise.
static func same_value(a: Variant, b: Variant) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return int(a) == int(b)
	if a is Array and b is Array:
		if a.size() != b.size():
			return false
		for i in range(a.size()):
			if not same_value(a[i], b[i]):
				return false
		return true
	if (a is String or a is StringName) and (b is String or b is StringName):
		return str(a) == str(b)
	return typeof(a) == typeof(b) and a == b


static func _sorted(value: Variant) -> Variant:
	if not value is Array:
		return value
	var out: Array = []
	for v: Variant in value:
		out.append(int(v) if v is float else v)
	out.sort()
	return out
