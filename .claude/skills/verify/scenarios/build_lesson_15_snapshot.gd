extends RefCounted
## Builds Lesson 15's preset board (docs/tutorial/15-dominate.md),
## assets/tutorial/boards/lesson_15_dominate.json (lesson file:
## assets/tutorial/lessons/15_dominate.json), through the F4 board editor
## with the shared builder (../lesson_board_builder.gd: the flow, the spec).
## You play ESD03, the opponent ESD04 (docs/tutorial/README.md § Maintainer
## decisions 11).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_15_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["EBP01-002", 4], ["EBP01-003", 3], ["EBP01-009", 3], ["EBP01-029", 2],
	["EBP01-030", 3], ["EBP01-075", 2], ["ESD01-005", 3], ["ESD01-012", 4], ["ESD01-016", 4],
	["ESD03-002", 3], ["ESD03-003", 3], ["ESD03-004", 3], ["ESD03-005", 3], ["ESD03-006", 1],
	["ESD03-007", 1], ["ESD03-008", 1]]
const P2_DECK: Array = [["EBP01-049", 4], ["EBP01-054", 4], ["EBP01-059", 2], ["EBP01-060", 2],
	["EBP01-062", 4], ["EBP01-064", 3], ["EBP01-065", 2], ["EBP01-077", 1], ["EBP02-030", 4],
	["EBP02-033", 4], ["EBP02-034", 4], ["EBP02-037", 4], ["ESD04-002", 1], ["ESD04-003", 2],
	["ESD04-004", 1], ["ESD04-005", 1], ["ESD04-006", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_15_dominate.json",
	"label": "Lesson 15 - Dominate",
	"turn": 9, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"deck_names": ["Starter Deck - Godzilla (2026)", "Starter Deck - Destoroyah"],
	"players": [
		{
			"stack": ["ESD03-001", "ESD03-002"], "zone": 4,
			"monster_deck": ["ESD03-003", "ESD03-004"],
			"hand": ["ESD03-008", "ESD03-007", "ESD03-006", "ESD03-006", "ESD03-008", "ESD03-007"],
			"discard": [],
			"deck": P1_DECK,
			"zones": {1: "ESD03-006"},  # Godzilla(2023), 【Dominate】 +3000
		},
		{
			"stack": ["ESD04-001"], "zone": 5,
			"monster_deck": ["ESD04-002", "ESD04-003", "ESD04-004"],
			"hand": ["ESD04-002", "ESD04-003", "ESD04-004", "ESD04-005", "ESD04-002"],
			"discard": [],
			"deck": P2_DECK,
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
