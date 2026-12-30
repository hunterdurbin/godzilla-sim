extends CardEffect

## EBP01-049: Destoroyah Aggregate Form - Battle Rank 4 (Blue)
## <Evolution 6> 《Destoroyah》 (At the beginning of your main phase, you may
## search your deck for a rank 6 or lower 《Destoroyah》 battle card and play
## it by stacking it on top of this card. Search for "Destoroyah Flying Form"
## rank 6 counter power 4000 and you may place it on top of this card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["evolution"]


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.MAIN, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return

	await ctx.effect_handler.perform_evolution(ctx.owner.player_id, zone_idx)
