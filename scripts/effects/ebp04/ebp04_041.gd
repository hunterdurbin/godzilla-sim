extends CardEffect
## EBP04-041: The New Gotengo - Battle Rank 5 (Red)
## At the beginning of your counter phase, if this card is in zone 8, trigger all
## <Enter> abilities of your monster card.
## <Awakening 6> This card gains +3000 counter power. (Active if your monster card is in
## zone 6 or beyond.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q596 "Q: Is this effect mandatory? A: Yes." — no prompt: the <Enter>
##   abilities are always triggered when the condition holds. Q528 (the monster card
##   is the source); Q529 (the triggered <Enter> abilities keep their conditions).
## Interactions: None
## Implementation notes: None


## CP modifier is placement-independent — safe to preview while in hand.
const HAND_CP_PREVIEW := true


func get_bot_tags() -> Array[String]:
	return ["boosts_cp", "zone_dependent"]


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx != 7: # Must be zone 8 (index 7)
		return

	ctx.effect_handler.trigger_all_monster_enter_abilities(ctx.owner.player_id)


func get_counter_power_modifier(ctx: EffectContext) -> int:
	if ctx.is_awakening(6):
		return 3000
	return 0
