extends RefCounted
## Builds Lesson 08's preset board (docs/tutorial/08-counter-phase.md),
## assets/tutorial/boards/lesson_08_counter_phase.json (lesson file:
## assets/tutorial/lessons/08_counter_phase.json), through the F4 board
## editor with the shared builder (../lesson_board_builder.gd: the flow, the
## spec).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_08_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 3], ["ESD02-005", 2],
	["ESD02-006", 2], ["ESD02-007", 3], ["ESD02-008", 3], ["ESD02-009", 2], ["ESD02-010", 2],
	["ESD02-011", 2], ["ESD02-012", 2], ["ESD02-014", 3], ["ESD02-015", 3]]
const P2_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 2],
	["ESD01-006", 2], ["ESD01-007", 2], ["ESD01-008", 3], ["ESD01-009", 3], ["ESD01-010", 3],
	["ESD01-011", 2], ["ESD01-012", 3], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 3],
	["ESD01-016", 1]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_08_counter_phase.json",
	"label": "Lesson 08 - Counter phase",
	"turn": 21, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"players": [
		{
			# Rank III in zone 5, rank IV left in the monster deck.
			"stack": ["ESD02-001", "ESD02-002", "ESD02-003"], "zone": 5,
			"monster_deck": ["ESD02-004"],
			"hand": ["ESD02-012", "ESD02-005", "ESD02-006", "ESD02-014", "ESD02-015",
				"ESD01-016", "ESD02-007", "ESD02-008", "ESD02-011"],
			"discard": ["ESD02-013", "ESD02-010", "ESD02-009", "ESD02-011", "ESD02-005",
				"ESD02-006"],
			"deck": P1_DECK,
			# Destoroyah Perfect Form, Mothra(imago)(1992), Super-X, Mechagodzilla(1993).
			"zones": {1: "ESD02-013", 3: "ESD02-010", 4: "ESD02-009", 8: "ESD02-012"},
		},
		{
			# Rank IV in zone 7 (countered three times), monster deck empty.
			"stack": ["ESD01-001", "ESD01-002", "ESD01-003", "ESD01-004"], "zone": 7,
			"monster_deck": [],
			"hand": ["ESD01-005", "ESD01-013", "ESD01-015", "ESD01-010", "ESD01-006"],
			"discard": ["ESD01-007", "ESD01-007", "ESD01-006", "ESD01-005", "ESD01-011",
				"ESD01-011", "ESD01-009", "ESD01-016"],
			"deck": P2_DECK,
			"zones": {2: "ESD01-008", 8: "ESD01-012"},  # Shinseimaru, Godzilla(2023)
			"rage": 1,
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
