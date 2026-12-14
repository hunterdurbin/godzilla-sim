extends RefCounted
## Builds Lesson 11's preset board (docs/tutorial/11-awakening.md),
## assets/tutorial/boards/lesson_11_awakening.json (lesson file:
## assets/tutorial/lessons/11_awakening.json), through the F4 board editor
## with the shared builder (../lesson_board_builder.gd: the flow, the spec).
## You play ESD01, the opponent ESD04 (docs/tutorial/README.md § Maintainer
## decisions 11).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_11_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 4], ["ESD01-007", 4], ["ESD01-008", 3], ["ESD01-009", 3], ["ESD01-010", 3],
	["ESD01-011", 4], ["ESD01-012", 3], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 3],
	["ESD01-016", 2]]
const P2_DECK: Array = [["EBP01-049", 4], ["EBP01-054", 4], ["EBP01-059", 2], ["EBP01-060", 2],
	["EBP01-062", 4], ["EBP01-064", 3], ["EBP01-065", 2], ["EBP01-077", 1], ["EBP02-030", 4],
	["EBP02-033", 4], ["EBP02-034", 4], ["EBP02-037", 4], ["ESD04-002", 1], ["ESD04-003", 2],
	["ESD04-004", 1], ["ESD04-006", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_11_awakening.json",
	"label": "Lesson 11 - Awakening",
	"turn": 5, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"deck_names": ["Starter Deck - Godzilla Minus One", "Starter Deck - Destoroyah"],
	"players": [
		{
			"stack": ["ESD01-001"], "zone": 3,
			"monster_deck": ["ESD01-002", "ESD01-003", "ESD01-004"],
			"hand": ["ESD01-015", "ESD01-008", "ESD01-012", "ESD01-013", "ESD01-005", "ESD01-010"],
			"discard": [],
			"deck": P1_DECK,
			"zones": {1: "ESD01-009"},  # Reinforcements
		},
		{
			"stack": ["ESD04-001"], "zone": 5,
			"monster_deck": ["ESD04-002", "ESD04-003", "ESD04-004"],
			"hand": ["ESD04-002", "ESD04-003", "ESD04-004", "ESD04-005", "ESD04-002"],
			"discard": ["ESD04-005"],
			"deck": P2_DECK,
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
