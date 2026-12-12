class_name LessonTargets
extends RefCounted

## The board elements, by BoardTargets name, that the player may press during
## a step (hunterdurbin/godzilla-sim-issue-tracker#190). The lesson layer
## pulses the step dialog on a pointer press or pad confirm outside them
## during an action step (maintainer decision 2026-12-11, option (a); hunterdurbin/godzilla-sim-issue-tracker#152
## row 21 amendment): narrowed controls make no intent, so the router's
## `intent_refused` alone would miss them.
##
## An action step spotlights the first press of its game action (lesson 05:
## the Play Battle button, docs/tutorial/05-battle-card.md), so the rest of
## the gesture counts as a target too: the card, its zone or strategy zone,
## the answers' cards and zones, and the prompt's own controls (Cancel,
## Confirm, the action prompt and the choice panel). Pure: unit-tested in
## tests/unit/tutorial/test_lesson_targets.gd.

## The action button each main-phase action starts from.
const ACTION_BUTTONS := {
	"PLAY_BATTLE": "ActionPanel/Row1/PlayBattle",
	"PLAY_STRATEGY": "ActionPanel/Row1/PlayStrategy",
	"GAIN_RAGE": "ActionPanel/Row1/GainRage",
	"PLAY_MONSTER": "ActionPanel/Row2/PlayMonster",
	"INVADE": "ActionPanel/Row2/Invade",
	"PASS": "ActionPanel/Row2/EndMain",
}
## Where a dragged card can be dropped for an action with no zone param.
const DROP_TARGETS := {
	"GAIN_RAGE": "P1.RageDisplay",
}
## The open prompt's own controls: never a pulse during an action step.
const PROMPT_CONTROLS: Array[String] = [
	"ActionPanel/Row0/Cancel", "ActionPanel/Row0/Confirm", "ActionPrompt", "ChoicePanel",
]
## Looking (zoom, viewers, the log, the tracker; hunterdurbin/godzilla-sim-issue-tracker#152 row 21 amendment):
## a press on one of these never pulses.
const LOOKING: Array[String] = [
	"LogPanel", "TurnTracker",
	"P1.DiscardInfo", "P2.DiscardInfo", "P1.MonsterInfo", "P2.MonsterInfo",
	"P1.DeckInfo", "P2.DeckInfo",
]
## Board chrome (BoardTargets.ui_button ids): hand sort / toggle, the mobile
## menus and trays, the system menu. Pressing one never pulses.
const CHROME_IDS: Array[String] = [
	"ap_hand_toggle", "ap_sort_hand", "ap_opp_hand_toggle", "ap_opp_sort_hand", "ap_fab_main",
	"sys_bug_report", "sys_restart", "sys_main_menu", "sys_sound", "sys_music",
	"sys_menu", "sys_cp", "sys_log", "sys_turns", "sys_view",
]


## The names `step` lets the player press: `spotlight` (the names lit now),
## plus, on an action step, its gesture targets and the prompt's controls.
static func step_targets(step: LessonStep, spotlight: Array[String]) -> Array[String]:
	var out: Array[String] = spotlight.duplicate()
	if step == null or not step.is_action():
		return out
	var entries: Array[Dictionary] = [step.action]
	entries.append_array(step.answers)
	for entry in entries:
		for target_name in _entry_targets(entry):
			_add(out, target_name)
	for target_name in PROMPT_CONTROLS:
		_add(out, target_name)
	return out


## One game action's targets (script-entry shape).
static func _entry_targets(entry: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if entry.has("action"):
		var action := str(entry["action"])
		if ACTION_BUTTONS.has(action):
			out.append(ACTION_BUTTONS[action])
		if entry.has("card"):
			out.append(_hand_card(str(entry["card"])))
		if DROP_TARGETS.has(action):
			out.append(DROP_TARGETS[action])
		var params: Dictionary = entry.get("params", {})
		if params.has("zone_index"):
			out.append("P1.Zone%d" % (int(params["zone_index"]) + 1))
		if params.has("strategy_index"):
			out.append("P1.Strategy%d" % (int(params["strategy_index"]) + 1))
		return out
	if entry.has("card"):
		out.append(_hand_card(str(entry["card"])))
	for card: Variant in entry.get("cards", []):
		out.append(_hand_card(str(card)))
	# The choice names no board: a zone or strategy answer lights both seats'.
	var values: Array = entry["value"] if entry.get("value") is Array else [entry.get("value")]
	for value: Variant in values:
		if not (value is int or value is float) or int(value) < 0:
			continue
		match str(entry.get("choice", "")):
			"select_zone", "select_zones":
				out.append("P1.Zone%d" % (int(value) + 1))
				out.append("P2.Zone%d" % (int(value) + 1))
			"select_strategy":
				out.append("P1.Strategy%d" % (int(value) + 1))
				out.append("P2.Strategy%d" % (int(value) + 1))
	return out


static func _hand_card(card_id: String) -> String:
	return "card %s @ Player1Hand" % card_id


static func _add(out: Array[String], target_name: String) -> void:
	if target_name not in out:
		out.append(target_name)
