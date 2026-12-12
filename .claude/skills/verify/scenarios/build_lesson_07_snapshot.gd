extends RefCounted
## Builds Lesson 07's preset board (docs/tutorial/07-monster-card-and-rank-up.md),
## assets/tutorial/boards/lesson_07_monster_card_and_rank_up.json (lesson
## file: assets/tutorial/lessons/07_monster_card_and_rank_up.json), through
## the F4 board editor with the shared builder (../lesson_board_builder.gd:
## the flow, the spec).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_07_snapshot.gd

## Deck top → bottom: [id, copies] (the rest in card-id order).
const P1_DECK: Array = [["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 2], ["ESD02-005", 3],
	["ESD02-006", 3], ["ESD02-007", 3], ["ESD02-008", 3], ["ESD02-009", 3], ["ESD02-010", 3],
	["ESD02-011", 3], ["ESD02-012", 3], ["ESD02-013", 1], ["ESD02-014", 3], ["ESD02-015", 3]]
## P2 draws these three at its turn-16 start, then the rest in card-id order.
const P2_DECK: Array = [["ESD01-010", 1], ["ESD01-014", 1], ["ESD01-009", 1],
	["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3], ["ESD01-006", 3],
	["ESD01-007", 2], ["ESD01-008", 3], ["ESD01-009", 3], ["ESD01-010", 3], ["ESD01-011", 2],
	["ESD01-012", 2], ["ESD01-013", 3], ["ESD01-014", 1], ["ESD01-015", 3], ["ESD01-016", 1]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_07_monster_card_and_rank_up.json",
	"label": "Lesson 07 - Monster card and rank-up",
	"turn": 15, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"players": [
		{
			# Countered twice (rank I -> II -> III), rank IV left in the monster deck.
			"stack": ["ESD02-001", "ESD02-002", "ESD02-003"], "zone": 6,
			"monster_deck": ["ESD02-004"],
			"hand": ["ESD02-005", "ESD02-006", "ESD02-004", "ESD02-009", "ESD02-014", "ESD01-016",
				"ESD02-007"],
			"discard": ["ESD02-013", "ESD02-010", "ESD02-011", "ESD02-012", "ESD02-008", "ESD02-015"],
			"deck": P1_DECK,
		},
		{
			# Countered once (rank I -> II).
			"stack": ["ESD01-001", "ESD01-002"], "zone": 5,
			"monster_deck": ["ESD01-003", "ESD01-004"],
			"hand": ["ESD01-012", "ESD01-005", "ESD01-013", "ESD01-015", "ESD01-006"],
			"discard": ["ESD01-007", "ESD01-007", "ESD01-016"],
			"deck": P2_DECK,
			"zones": {1: "ESD01-008", 2: "ESD01-011", 6: "ESD01-011", 7: "ESD01-012"},
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
