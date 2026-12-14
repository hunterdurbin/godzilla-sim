extends RefCounted
## Builds Lesson 16's preset board (docs/tutorial/16-when-invading.md),
## assets/tutorial/boards/lesson_16_when_invading.json (lesson file:
## assets/tutorial/lessons/16_when_invading.json), through the F4 board
## editor with the shared builder (../lesson_board_builder.gd: the flow, the
## spec).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_16_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 3], ["ESD02-005", 3],
	["ESD02-006", 3], ["ESD02-007", 3], ["ESD02-008", 3], ["ESD02-009", 3], ["ESD02-010", 3],
	["ESD02-011", 3], ["ESD02-012", 3], ["ESD02-013", 1], ["ESD02-014", 3], ["ESD02-015", 3]]
const P2_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 3], ["ESD01-007", 3], ["ESD01-008", 4], ["ESD01-009", 4], ["ESD01-010", 3],
	["ESD01-011", 4], ["ESD01-012", 4], ["ESD01-013", 3], ["ESD01-014", 1], ["ESD01-015", 3],
	["ESD01-016", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_16_when_invading.json",
	"label": "Lesson 16 - When Invading",
	"turn": 17, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"players": [
		{
			# Countered twice; Godzilla(1993) played from hand on Godzilla(1992).
			"stack": ["ESD02-001", "ESD02-002", "ESD02-003", "ESD02-005"], "zone": 3,
			"monster_deck": ["ESD02-004"],
			"hand": ["ESD02-013", "ESD02-006", "ESD02-014", "ESD02-015", "ESD01-016",
				"ESD02-007", "ESD02-008"],
			"discard": ["ESD02-012", "ESD02-011"],
			"deck": P1_DECK,
			# Mothra(imago)(1992), Super-X.
			"zones": {1: "ESD02-010", 2: "ESD02-009"},
		},
		{
			# Godzilla(2023) I under II (countered once).
			"stack": ["ESD01-001", "ESD01-002"], "zone": 6,
			"monster_deck": ["ESD01-003", "ESD01-004"],
			"hand": ["ESD01-013", "ESD01-015", "ESD01-010", "ESD01-006", "ESD01-014"],
			"discard": ["ESD01-005", "ESD01-007"],
			"deck": P2_DECK,
			"rage": 2,
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
