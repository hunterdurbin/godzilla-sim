extends CardEffect

## ESD03-002: Godzilla(2026) - Monster Rank 2 (Red)
## <Enter> <Destroy> all rank 3 or lower battle cards of each player.
##
## Tested: Yes
## Known issues: None
## Edge cases: Rank is the effective field rank (rank modifiers apply).
## Rules: Q646 "Q: Are your own battle cards also destroyed? A: Yes, they will
##   be destroyed." Q681 "Q: Is this effect mandatory? A: Yes."
## Interactions: Revenge triggers from both boards resolve after the sweep
##   (destroy_zones defers them per 10.4.3).
## Implementation notes: Owner's board is swept first, then each opponent's
##   (same order as ESD03-008), from targets chosen before any is destroyed.
##   At an All Together table every opponent's board is, on anyone's turn
##   (AT-6.2; EffectContext.swept_opponents).

const MAX_RANK := 3


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_bot_destroy_max_rank(_owner: PlayerState, _opponent: PlayerState) -> int:
	return MAX_RANK


func on_enter(ctx: EffectContext) -> void:
	var players: Array[PlayerState] = [ctx.owner]
	players.append_array(ctx.swept_opponents())
	var targets := players.map(func(player: PlayerState) -> Array[int]: return _low_rank_zones(ctx, player))
	for i in players.size():
		if not targets[i].is_empty():
			await ctx.effect_handler.destroy_zones(players[i], targets[i])


func _low_rank_zones(ctx: EffectContext, player: PlayerState) -> Array[int]:
	var out: Array[int] = []
	for zi in player.get_battle_card_zone_indices():
		if ctx.field_rank(player.get_zone_top_card(zi), player.player_id) <= MAX_RANK:
			out.append(zi)
	return out
