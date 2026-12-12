extends RefCounted
## Builds Lesson 01's preset board (docs/tutorial/01-board-tour.md), shared
## with Lesson 02: assets/tutorial/boards/lesson_01_board_tour.json (lesson
## file: assets/tutorial/lessons/01_board_tour.json), the opening position
## (turn 1, P1's main phase), through the F4 board editor with the shared
## builder (../lesson_board_builder.gd: the flow, the spec).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_01_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 3], ["ESD02-005", 3],
	["ESD02-006", 4], ["ESD02-007", 3], ["ESD02-008", 4], ["ESD02-009", 3], ["ESD02-010", 4],
	["ESD02-011", 4], ["ESD02-012", 4], ["ESD02-013", 1], ["ESD02-014", 4], ["ESD02-015", 3]]
const P2_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 4], ["ESD01-007", 4], ["ESD01-008", 3], ["ESD01-009", 4], ["ESD01-010", 4],
	["ESD01-011", 3], ["ESD01-012", 3], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 4],
	["ESD01-016", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_01_board_tour.json",
	"label": "Lessons 01-02 - Board tour and card types",
	"turn": 1, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"players": [
		{
			"stack": ["ESD02-001"], "zone": 1,
			"monster_deck": ["ESD02-002", "ESD02-003", "ESD02-004"],
			"hand": ["ESD02-005", "ESD02-009", "ESD01-016", "ESD02-015", "ESD02-007", "ESD02-013"],
			"deck": P1_DECK,
		},
		{
			"stack": ["ESD01-001"], "zone": 1,
			"monster_deck": ["ESD01-002", "ESD01-003", "ESD01-004"],
			"hand": ["ESD01-008", "ESD01-005", "ESD01-011", "ESD01-013", "ESD01-012"],
			"deck": P2_DECK,
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
