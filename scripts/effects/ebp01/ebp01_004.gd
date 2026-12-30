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
##   player's battle cards on another player's turn too. EC-9 (the same
##   file): a card's vertical move from zone 3 to zone 8 is reaching it.
## Rules: Q158 "Q: Do abilities like “When this advances” or “When this
##   reaches” also trigger during End Phase advancement or advancement caused
##   by card effects? A: Yes, they do." Q222 "Q: If you play this card via
##   【Burst】 onto a monster in zone 8, does “When this reaches zone 8”
##   trigger? A: No, it will not."
## Interactions: EBP03-068 and EBP04-078 move it vertically to zone 8.
## Implementation notes: Zone 8 is the "reached_zone" key in
##   ON_MONSTER_REACHED_ZONE_ABILITIES: the ability triggers only there. The
##   owner's board is swept first, then each opponent's: at an All Together
##   table all of them, on anyone's turn (AT-6.2;
##   EffectContext.swept_opponents).


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_burst_rank() -> int:
	return 3


const ON_MONSTER_REACHED_ZONE_ABILITIES := [{"reached_zone": 8}]
func on_monster_reached_zone(ctx: EffectContext, _zone: int) -> void:
	var all_zones: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7]
	await ctx.effect_handler.destroy_zones(ctx.owner, all_zones)
	for player in ctx.swept_opponents():
		await ctx.effect_handler.destroy_zones(player, all_zones)
