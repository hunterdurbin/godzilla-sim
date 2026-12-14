extends RefCounted
## Builds Lesson 10's preset board (docs/tutorial/10-enter.md),
## assets/tutorial/boards/lesson_10_enter.json (lesson file:
## assets/tutorial/lessons/10_enter.json), through the F4 board editor with
## the shared builder (../lesson_board_builder.gd: the flow, the spec).
## A keyword lesson: you play ESD01, the opponent ESD02.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_10_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 3], ["ESD01-007", 3], ["ESD01-008", 2], ["ESD01-009", 3], ["ESD01-010", 3],
	["ESD01-011", 3], ["ESD01-012", 3], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 3],
	["ESD01-016", 2]]
const P2_DECK: Array = [["ESD01-016", 2], ["ESD02-003", 2], ["ESD02-004", 3], ["ESD02-005", 3],
	["ESD02-006", 3], ["ESD02-007", 4], ["ESD02-008", 4], ["ESD02-009", 3], ["ESD02-010", 3],
	["ESD02-011", 4], ["ESD02-012", 3], ["ESD02-013", 1], ["ESD02-014", 3], ["ESD02-015", 3]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_10_enter.json",
	"label": "Lesson 10 - Enter",
	"turn": 15, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"deck_names": ["Starter Deck - Godzilla Minus One", "Starter Deck - Heisei Series Godzilla"],
	"players": [
		{
			# Countered twice (rank I -> II -> III), rank IV left in the monster deck.
			"stack": ["ESD01-001", "ESD01-002", "ESD01-003"], "zone": 4,
			"monster_deck": ["ESD01-004"],
			"hand": ["ESD01-006", "ESD01-007", "ESD01-008", "ESD01-013", "ESD01-015", "ESD01-010",
				"ESD01-012"],
			"discard": ["ESD01-005", "ESD01-009", "ESD01-011", "ESD01-008"],
			"deck": P1_DECK,
		},
		{
			# Countered once (rank I -> II).
			"stack": ["ESD02-001", "ESD02-002"], "zone": 5,
			"monster_deck": ["ESD02-003", "ESD02-004"],
			"hand": ["ESD02-005", "ESD02-006", "ESD02-014", "ESD02-015", "ESD02-003"],
			"discard": ["ESD02-013", "ESD02-010"],
			"deck": P2_DECK,
			"zones": {7: "ESD02-012", 8: "ESD02-009"},  # Mechagodzilla(1993), Super-X
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
