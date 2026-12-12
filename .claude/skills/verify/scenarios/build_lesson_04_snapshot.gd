extends RefCounted
## Builds Lesson 04's preset board (docs/tutorial/04-gain-rage.md),
## assets/tutorial/boards/lesson_04_gain_rage.json (lesson file:
## assets/tutorial/lessons/04_gain_rage.json), through the F4 board editor
## with the shared builder (../lesson_board_builder.gd: the flow, the spec).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_04_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order (P2: ESD01-007 on top,
## the card P2 draws on turn 8).
const P1_DECK: Array = [["ESD01-016", 1], ["ESD02-003", 3], ["ESD02-004", 3], ["ESD02-005", 3],
	["ESD02-006", 3], ["ESD02-007", 4], ["ESD02-008", 4], ["ESD02-009", 3], ["ESD02-010", 4],
	["ESD02-011", 3], ["ESD02-012", 3], ["ESD02-013", 1], ["ESD02-014", 3], ["ESD02-015", 4]]
const P2_DECK: Array = [["ESD01-007", 1], ["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2],
	["ESD01-005", 3], ["ESD01-006", 3], ["ESD01-007", 3], ["ESD01-008", 3], ["ESD01-009", 4],
	["ESD01-010", 3], ["ESD01-011", 2], ["ESD01-012", 4], ["ESD01-013", 3], ["ESD01-014", 2],
	["ESD01-015", 3], ["ESD01-016", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_04_gain_rage.json",
	"label": "Lesson 04 - Gain rage",
	"turn": 7, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"players": [
		{
			"stack": ["ESD02-001"], "zone": 6,
			"monster_deck": ["ESD02-002", "ESD02-003", "ESD02-004"],
			"hand": ["ESD02-006", "ESD02-009", "ESD02-014", "ESD02-012", "ESD02-011", "ESD01-016"],
			"discard": ["ESD02-013", "ESD02-005"],
			"deck": P1_DECK,
		},
		{
			"stack": ["ESD01-001"], "zone": 4,
			"monster_deck": ["ESD01-002", "ESD01-003", "ESD01-004"],
			"hand": ["ESD01-005", "ESD01-013", "ESD01-015", "ESD01-010", "ESD01-006"],
			"deck": P2_DECK,
			# Godzilla(2023) in zones 1 and 7, Shinseimaru in zone 8.
			"zones": {1: "ESD01-011", 7: "ESD01-011", 8: "ESD01-008"},
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
