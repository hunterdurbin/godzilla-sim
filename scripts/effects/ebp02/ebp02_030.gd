extends CardEffect

## EBP02-030: Baby Godzilla - Battle Rank 1 (Blue)
## <Evolution 5> 《Little Godzilla》 (At the beginning of your main phase, you
## may search your deck for a rank 5 or lower 《Little Godzilla》 battle card
## and play it by stacking it on top of this card. Search for "Little
## Godzilla" rank 5 counter power 3000+ and you may place it on top of this
## card.)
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
