class_name LessonCourse
extends RefCounted

## The tutorial's lesson registry (hunterdurbin/godzilla-sim-issue-tracker#159;
## GLOSSARY § Learning): every lesson in the recommended order of
## docs/tutorial/README.md § Lesson order. All are open from the start
## (hunterdurbin/godzilla-sim-issue-tracker#152 row 10); the position in
## this table is the "Lesson N of M" number.
##
## One row per lesson:
## - `id`: stable key, the completion checkmark's (LessonProgress). Never
##   rename one that has shipped: the saved checkmark would be lost.
## - `title`: translation key of the title shown on lesson select
##   (translations/strings.csv, en + ja).
## - `path`: the lesson file (scripts/tutorial/README.md § Lesson file).
##
## Every row is listed before its lesson exists: a lesson ticket adds its
## file at `path` (or edits `path` in its own row) and the menu picks it
## up. A row whose file is missing shows on lesson select as "Coming soon"
## and cannot be started; Continue skips it (`next_available`).
## Lesson files ship with the game (the export takes `*.json`, but not
## `tests/`): keep them, and their snapshots, out of `tests/`.

const LESSONS: Array[Dictionary] = [
	{"id": "01_board_tour", "title": "STR_TUTORIAL_L01_TITLE", "path": "res://assets/tutorial/lessons/01_board_tour.json"},
	{"id": "02_card_types", "title": "STR_TUTORIAL_L02_TITLE", "path": "res://assets/tutorial/lessons/02_card_types.json"},
	{"id": "03_turn_flow", "title": "STR_TUTORIAL_L03_TITLE", "path": "res://assets/tutorial/lessons/03_turn_flow.json"},
	{"id": "04_gain_rage", "title": "STR_TUTORIAL_L04_TITLE", "path": "res://assets/tutorial/lessons/04_gain_rage.json"},
	{"id": "05_battle_card", "title": "STR_TUTORIAL_L05_TITLE", "path": "res://assets/tutorial/lessons/05_battle_card.json"},
	{"id": "06_strategy_card", "title": "STR_TUTORIAL_L06_TITLE", "path": "res://assets/tutorial/lessons/06_strategy_card.json"},
	{"id": "07_monster_card_and_rank_up", "title": "STR_TUTORIAL_L07_TITLE", "path": "res://assets/tutorial/lessons/07_monster_card_and_rank_up.json"},
	{"id": "08_counter_phase", "title": "STR_TUTORIAL_L08_TITLE", "path": "res://assets/tutorial/lessons/08_counter_phase.json"},
	{"id": "09_advance_and_invasion_win", "title": "STR_TUTORIAL_L09_TITLE", "path": "res://assets/tutorial/lessons/09_advance_and_invasion_win.json"},
	{"id": "10_enter", "title": "STR_TUTORIAL_L10_TITLE", "path": "res://assets/tutorial/lessons/10_enter.json"},
	{"id": "11_awakening", "title": "STR_TUTORIAL_L11_TITLE", "path": "res://assets/tutorial/lessons/11_awakening.json"},
	{"id": "12_burst", "title": "STR_TUTORIAL_L12_TITLE", "path": "res://assets/tutorial/lessons/12_burst.json"},
	{"id": "13_evolution", "title": "STR_TUTORIAL_L13_TITLE", "path": "res://assets/tutorial/lessons/13_evolution.json"},
	{"id": "14_revenge", "title": "STR_TUTORIAL_L14_TITLE", "path": "res://assets/tutorial/lessons/14_revenge.json"},
	{"id": "15_dominate", "title": "STR_TUTORIAL_L15_TITLE", "path": "res://assets/tutorial/lessons/15_dominate.json"},
	{"id": "16_when_invading", "title": "STR_TUTORIAL_L16_TITLE", "path": "res://assets/tutorial/lessons/16_when_invading.json"},
]


## True when `entry`'s lesson file exists (the lesson can be started).
static func is_available(entry: Dictionary) -> bool:
	return FileAccess.file_exists(str(entry.get("path", "")))


## The index of the first available lesson after `index` in `lessons`, or
## -1 when there is none (Continue is absent).
static func next_available(lessons: Array[Dictionary], index: int) -> int:
	for i in range(index + 1, lessons.size()):
		if is_available(lessons[i]):
			return i
	return -1
