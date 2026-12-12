extends RefCounted
## Builds Lesson 09's preset board (docs/tutorial/09-advance-and-invasion-win.md),
## assets/tutorial/boards/lesson_09_advance_and_invasion_win.json (lesson
## file: assets/tutorial/lessons/09_advance_and_invasion_win.json), through
## the F4 board editor with the shared builder (../lesson_board_builder.gd:
## the flow, the spec).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_09_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 3], ["ESD02-005", 3],
	["ESD02-006", 3], ["ESD02-007", 3], ["ESD02-008", 4], ["ESD02-009", 3], ["ESD02-010", 3],
	["ESD02-011", 3], ["ESD02-012", 3], ["ESD02-013", 1], ["ESD02-014", 3], ["ESD02-015", 3]]
const P2_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 3], ["ESD01-007", 3], ["ESD01-008", 3], ["ESD01-009", 3], ["ESD01-010", 3],
	["ESD01-011", 3], ["ESD01-012", 3], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 3],
	["ESD01-016", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_09_advance_and_invasion_win.json",
	"label": "Lesson 09 - Advance, retreat and the invasion win",
	"turn": 13, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	# The board was first built with P2's rank II minted after both decks.
	"stack_tops_after_piles": true,
	"players": [
		{
			"stack": ["ESD02-001"], "zone": 7,
			"monster_deck": ["ESD02-002", "ESD02-003", "ESD02-004"],
			"hand": ["ESD02-015", "ESD02-013", "ESD02-005", "ESD02-011", "ESD01-016",
				"ESD02-007", "ESD02-014"],
			"discard": ["ESD02-006", "ESD02-012", "ESD02-010"],
			"deck": P1_DECK,
			"zones": {8: "ESD02-009"},  # Super-X
		},
		{
			# Godzilla(2023) I under II (countered once).
			"stack": ["ESD01-001", "ESD01-002"], "zone": 4,
			"monster_deck": ["ESD01-003", "ESD01-004"],
			"hand": ["ESD01-005", "ESD01-013", "ESD01-015", "ESD01-010", "ESD01-006"],
			"discard": ["ESD01-007", "ESD01-012"],
			"deck": P2_DECK,
			# Godzilla(2023), Shinseimaru, Reinforcements.
			"zones": {1: "ESD01-011", 7: "ESD01-008", 8: "ESD01-009"},
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
