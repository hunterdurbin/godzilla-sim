extends CardEffect

## EBP01-004: Godzilla(1954) - Monster Rank 4 (Burst III)
## <Burst3> (You can play this card from rank III. If you do, send this card to your
## discard pile at the beginning of your next end phase.)
## When this card reaches zone 8, <Destroy> all battle cards in each player's zones.
##
## Tested: Yes
## Known issues: None
## Edge cases: EC-6 (comprehensive_rules/edge-cases.md, a question for a
##   judge): at an All Together table, reaching zone 8 destroys every
##   player's battle cards on another player's turn too.
## Rules: None
## Interactions: None
## Implementation notes: The owner's board is swept first, then each
##   opponent's: at an All Together table all of them, on anyone's turn
##   (AT-6.2; EffectContext.swept_opponents).


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_burst_rank() -> int:
	return 3


func on_monster_advance(ctx: EffectContext, _from_zone: int, to_zone: int) -> void:
	if to_zone != 8:
		return
	var all_zones: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7]
	await ctx.effect_handler.destroy_zones(ctx.owner, all_zones)
	for player in ctx.swept_opponents():
		await ctx.effect_handler.destroy_zones(player, all_zones)
