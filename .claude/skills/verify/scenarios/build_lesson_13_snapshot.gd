extends RefCounted
## Builds Lesson 13's preset board (docs/tutorial/13-evolution.md),
## assets/tutorial/boards/lesson_13_evolution.json (lesson file:
## assets/tutorial/lessons/13_evolution.json), through the F4 board editor
## with the shared builder (../lesson_board_builder.gd: the flow, the spec).
## The board starts at the beginning of P1's main phase (sub-phase 0), so
## Mothra(larva)'s 【Evolution】 asks to search the deck as the lesson loads.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_13_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 3], ["ESD02-005", 3],
	["ESD02-006", 4], ["ESD02-007", 3], ["ESD02-008", 4], ["ESD02-009", 3], ["ESD02-010", 4],
	["ESD02-011", 4], ["ESD02-012", 3], ["ESD02-013", 1], ["ESD02-014", 3], ["ESD02-015", 4]]
const P2_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 3], ["ESD01-007", 3], ["ESD01-008", 4], ["ESD01-009", 4], ["ESD01-010", 3],
	["ESD01-011", 4], ["ESD01-012", 4], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 3],
	["ESD01-016", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_13_evolution.json",
	"label": "Lesson 13 - Evolution",
	"turn": 7, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN, "sub_phase": 0,
	"players": [
		{
			"stack": ["ESD02-001"], "zone": 4,
			"monster_deck": ["ESD02-002", "ESD02-003", "ESD02-004"],
			"hand": ["ESD02-009", "ESD02-005", "ESD02-014", "ESD02-012", "ESD01-016", "ESD02-013"],
			"deck": P1_DECK,
			"zones": {1: "ESD02-007"},  # Mothra(larva)(1992)
		},
		{
			"stack": ["ESD01-001"], "zone": 6,
			"monster_deck": ["ESD01-002", "ESD01-003", "ESD01-004"],
			"hand": ["ESD01-005", "ESD01-013", "ESD01-015", "ESD01-010", "ESD01-006"],
			"discard": ["ESD01-007"],
			"deck": P2_DECK,
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
