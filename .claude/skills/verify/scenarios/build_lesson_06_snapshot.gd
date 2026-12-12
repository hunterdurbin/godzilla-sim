extends RefCounted
## Builds Lesson 06's preset board (docs/tutorial/06-strategy-card.md),
## assets/tutorial/boards/lesson_06_strategy_card.json (lesson file:
## assets/tutorial/lessons/06_strategy_card.json), through the F4 board
## editor with the shared builder (../lesson_board_builder.gd: the flow, the
## spec).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_06_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 3], ["ESD02-005", 3],
	["ESD02-006", 3], ["ESD02-007", 4], ["ESD02-008", 3], ["ESD02-009", 3], ["ESD02-010", 4],
	["ESD02-011", 4], ["ESD02-012", 4], ["ESD02-013", 2], ["ESD02-014", 3], ["ESD02-015", 3]]
const P2_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 3], ["ESD01-007", 4], ["ESD01-008", 2], ["ESD01-009", 4], ["ESD01-010", 3],
	["ESD01-011", 4], ["ESD01-012", 4], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 3],
	["ESD01-016", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_06_strategy_card.json",
	"label": "Lesson 06 - Strategy card",
	"turn": 5, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"players": [
		{
			"stack": ["ESD02-001"], "zone": 3,
			"monster_deck": ["ESD02-002", "ESD02-003", "ESD02-004"],
			"hand": ["ESD01-016", "ESD02-015", "ESD02-014", "ESD02-009", "ESD02-005", "ESD02-008"],
			"discard": ["ESD02-006"],
			"deck": P1_DECK,
		},
		{
			"stack": ["ESD01-001"], "zone": 3,
			"monster_deck": ["ESD01-002", "ESD01-003", "ESD01-004"],
			"hand": ["ESD01-005", "ESD01-013", "ESD01-015", "ESD01-010", "ESD01-006"],
			"deck": P2_DECK,
			"zones": {4: "ESD01-008", 8: "ESD01-008"},  # Shinseimaru
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
