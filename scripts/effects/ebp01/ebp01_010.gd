extends CardEffect

## EBP01-010: Godzilla(2023) - Monster Rank 4
## Whenever this card's <Rage> is increased, <Destroy> all of your opponent’s battle
## cards in the same column as this card.
## <Opponent’s Turn> At the beginning of the counter phase, if this card has 3 or more
## <Rage> , <Destroy> all of your opponent’s battle cards in the same column as this
## card.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["destroys_zone", "column_dependent_battle"]


const ON_RAGE_CHANGED_ABILITIES := [{"direction": "increase"}]
func on_rage_changed(ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
	var monster_zone_idx: int = ctx.owner.monster_zone - 1
	await ctx.effect_handler.destroy_zones(ctx.opponent, ctx.get_opponent_column_zones_with_cards(monster_zone_idx))


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": false}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	if ctx.owner.rage < 3:
		return
	var monster_zone_idx: int = ctx.owner.monster_zone - 1
	await ctx.effect_handler.destroy_zones(ctx.opponent, ctx.get_opponent_column_zones_with_cards(monster_zone_idx))
