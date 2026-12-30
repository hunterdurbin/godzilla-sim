extends CardEffect

## EBP05-036: Mechagodzilla(1993) - Battle Rank 5 (Blue)
## <Dominate> This card gains +5000 counter power. (Active if your monster
## card is in the same zone as or a zone ahead of your opponent's monster
## card.)
## At the beginning of your end phase, if this card's counter power is 5000
## or more, <Destroy> this card.
##
## Tested: Yes
## Known issues: None
## Edge cases: Its full current counter power, every modifier included, is
##   checked when the ability resolves
##   (hunterdurbin/godzilla-sim-issue-tracker#65 row 6) — not only <Dominate>.
## Rules: <Dominate> (12.10).
##   Official Q&A: Q747 "Q: When is “at the start of the End Phase”? A: This
##   timing is after the Counter Phase ends and before monster advancement in
##   the End Phase."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func bot_can_fulfill_counter_power(owner: PlayerState, opponent: PlayerState) -> bool:
	return owner.monster_zone >= opponent.monster_zone


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 5000 if ctx.is_dominate() else 0


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.END, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return
	if ctx.effect_handler.zone_counter_power(ctx.owner.player_id, zone_idx) < 5000:
		return
	await ctx.effect_handler.destroy_zones(ctx.owner, [zone_idx] as Array[int])
