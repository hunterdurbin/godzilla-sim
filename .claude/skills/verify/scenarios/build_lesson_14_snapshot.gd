extends RefCounted
## Builds Lesson 14's preset board (docs/tutorial/14-revenge.md),
## assets/tutorial/boards/lesson_14_revenge.json (lesson file:
## assets/tutorial/lessons/14_revenge.json), through the F4 board editor
## with the shared builder (../lesson_board_builder.gd: the flow, the spec).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/build_lesson_14_snapshot.gd

## Deck top → bottom: [id, copies] in card-id order.
const P1_DECK: Array = [["EBP02-045", 4], ["EBP02-046", 2], ["EBP02-047", 3], ["EBP02-048", 3],
	["EBP02-049", 4], ["EBP02-058", 2], ["EBP02-065", 2], ["EBP02-066", 3], ["EBP02-068", 2],
	["EBP02-071", 2], ["EPR-014", 2], ["ESD05-001", 2], ["ESD05-002", 2], ["ESD05-003", 3],
	["ESD05-004", 2], ["ESD05-005", 2]]
const P2_DECK: Array = [["ESD01-002", 2], ["ESD01-003", 2], ["ESD01-004", 2], ["ESD01-005", 3],
	["ESD01-006", 3], ["ESD01-007", 4], ["ESD01-008", 4], ["ESD01-009", 4], ["ESD01-010", 3],
	["ESD01-011", 4], ["ESD01-012", 3], ["ESD01-013", 3], ["ESD01-014", 2], ["ESD01-015", 3],
	["ESD01-016", 2]]
const SPEC := {
	"path": "res://assets/tutorial/boards/lesson_14_revenge.json",
	"label": "Lesson 14 - Revenge",
	"turn": 17, "turn_player": 0, "phase": CardEnums.GamePhase.MAIN,
	"deck_names": ["Starter Deck - King Ghidorah (1991)", "Starter Deck - Godzilla Minus One"],
	"players": [
		{
			# Countered twice (rank I -> II -> III), rank IV left in the monster deck.
			"stack": ["EBP02-047", "EBP02-048", "ESD05-001"], "zone": 3,
			"monster_deck": ["ESD05-002"],
			"hand": ["ESD05-004", "ESD05-004", "ESD05-003", "EBP02-071", "ESD05-005", "EBP02-058",
				"EBP02-046"],
			"discard": ["ESD05-001", "EBP02-046"],
			"deck": P1_DECK,
			"zones": {4: "EBP02-058"},  # Dorat, right in front of your monster
		},
		{
			# Countered once (rank I -> II).
			"stack": ["ESD01-001", "ESD01-002"], "zone": 6,
			"monster_deck": ["ESD01-003", "ESD01-004"],
			"hand": ["ESD01-005", "ESD01-013", "ESD01-015", "ESD01-010", "ESD01-006"],
			"deck": P2_DECK,
			"zones": {8: "ESD01-012"},  # Godzilla(2023), rank 7
		},
	],
}


func run(v: Node) -> void:
	await load("res://.claude/skills/verify/lesson_board_builder.gd").build(v, SPEC)
