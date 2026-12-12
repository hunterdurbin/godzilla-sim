extends RefCounted
## Builds Lesson 03's preset board (docs/tutorial/03-turn-flow.md),
## assets/tutorial/boards/lesson_03_turn_flow.json (lesson file:
## assets/tutorial/lessons/03_turn_flow.json), through the F4 board editor
## with the shared builder (../lesson_board_builder.gd: the flow, the spec).
## Heat Ray sits in Strategy1 stamped as placed on turn 1. The preset starts
## at the very start of P1's turn 3 (START), so the builder saves it straight
## from the built board, every field set in the Save lesson… dialog: a
## Turn… reload would run the start phase the lesson narrates (the draw,
## the strategy discard, the rage reset) before the save.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_03_snapshot.gd

## Deck top → bottom: [id, copies]. P1's top card is the Battra(larva) the
## start-phase draw takes; the rest in card-id order.
const P1_DECK: Array = [["ESD02-008", 1], ["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 3],
	["ESD02-005", 3], ["ESD02-006", 4], ["ESD02-007", 3], ["ESD02-008", 3], ["ESD02-009", 3],
	["ESD02-010", 3], ["ESD02-011", 4], ["ESD02-012", 4], ["ESD02-013", 1], ["ESD02-014", 4],
	["ESD02-015", 3]]
const P2_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 4], ["ESD01-007", 4], ["ESD01-008", 3], ["ESD01-009", 3], ["ESD01-010", 4],
	["ESD01-011", 3], ["ESD01-012", 3], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 4],
	["ESD01-016", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_03_turn_flow.json",
	"label": "Lesson 03 - Turn flow",
	"turn": 3, "turn_player": 0, "phase": CardEnums.GamePhase.START,
	"players": [
		{
			"stack": ["ESD02-001"], "zone": 2,
			"monster_deck": ["ESD02-002", "ESD02-003", "ESD02-004"],
			"hand": ["ESD02-009", "ESD02-007", "ESD02-013", "ESD02-015", "ESD02-010"],
			"discard": ["ESD02-005"],
			"deck": P1_DECK,
			"strategy": {1: ["ESD01-016", 1]},  # Heat Ray, activated on turn 1
			"rage": 1,
		},
		{
			"stack": ["ESD01-001"], "zone": 2,
			"monster_deck": ["ESD01-002", "ESD01-003", "ESD01-004"],
			"hand": ["ESD01-008", "ESD01-005", "ESD01-011", "ESD01-013", "ESD01-012", "ESD01-009"],
			"deck": P2_DECK,
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
