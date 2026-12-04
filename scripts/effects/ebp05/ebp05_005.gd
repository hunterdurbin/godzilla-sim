extends CardEffect

## EBP05-005: Godzilla(2026) - Monster Rank 4 (Red)
## <Overlord> (This card can only be included in your monster deck. No monster
## card can be played on top of this card.)
## At the beginning of your counter phase, if you have 0 cards in your hand,
## <Destroy> all battle cards of each player that don't have <《Godzilla》>,
## and increase this card's <Rage> by 3.
## <Opponent's Turn> <Dominate> This card's <Rage> cannot be reduced below 3.
## (Active if your monster card is in the same zone as or ahead of your
## opponent's monster card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: The Rage increase does not depend on anything being
##   destroyed. Rage already at 3 or less is not reduced at all; above 3 a
##   reduction stops at 3.
## Rules: <Overlord> is engine-enforced (EnterZone.can_play_monster_on_top,
##   hunterdurbin/godzilla-sim-issue-tracker#54), not by this script. The
##   Rage floor is engine-enforced (RageMover.decrease, get_rage_floor).
## Interactions: None
## Implementation notes: No official EBP05 rulings yet. Both players' cards
##   are destroyed by one effect: the turn player's first, then the
##   opponent's.


const TRIGGER_FILTERS = {
	"on_phase_start": {"phase": CardEnums.GamePhase.COUNTER, "own_turn": true},
}


func get_bot_tags() -> Array[String]:
	return ["destroys_zone", "boosts_threat"]


func bot_can_fulfill_on_phase_start(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.hand.is_empty()


func get_rage_floor(ctx: EffectContext) -> int:
	return 3 if ctx.is_opponent_turn() and ctx.is_dominate() else 0


func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	if not ctx.owner.hand.is_empty():
		return
	for player: PlayerState in [ctx.owner, ctx.opponent]:
		var targets: Array[int] = []
		for zone_idx in player.get_battle_card_zone_indices():
			if not CardUtils.has_trait(player.get_zone_top_card(zone_idx), CardEnums.CardTrait.GODZILLA):
				targets.append(zone_idx)
		await ctx.effect_handler.destroy_zones(player, targets)
	ctx.effect_handler.gain_rage(ctx.owner.player_id, 3, ctx.card_data.get("id", ""))
