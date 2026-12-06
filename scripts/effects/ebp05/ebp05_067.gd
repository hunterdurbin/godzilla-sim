extends CardEffect

## EBP05-067: Operation Hachiman - Strategy Rank 8 (White)
## Advance your opponent's monster card to zone 8.
##
## Tested: Yes
## Known issues: None
## Edge cases: It advances zone by zone (Crush per step) and stops at zone 8.
## Rules: None
## Interactions: EBP05-012 cannot be advanced by its opponent's effects;
##   EBP04-076 blocks moves by the opponent's effects.
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["advances_opponent"]


func get_bot_max_advance_zone(_owner: PlayerState, _opponent: PlayerState) -> int:
	return 8


func bot_can_fulfill_on_enter(_owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return opponent.monster_zone < 8


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func on_enter(ctx: EffectContext) -> void:
	if ctx.opponent.monster_zone < 8:
		ctx.effect_handler.advance_monster_to_zone(ctx.opponent.player_id, 8)
