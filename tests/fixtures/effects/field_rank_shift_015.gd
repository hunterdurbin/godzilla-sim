extends "res://scripts/effects/ebp05/ebp05_015.gd"

## Test-only EBP05-015 whose monster also lowers the opponent's battle cards'
## field rank by 2 (CardEffect.get_opponent_field_rank_modifier). No printed
## card combines the two; it separates field rank from printed rank so a
## bot hint reading the printed rank shows up.


func get_opponent_field_rank_modifier(_ctx: EffectContext) -> int:
	return -2
