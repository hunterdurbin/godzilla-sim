extends CardEffect

## EBP02-029: Biollante Plant Beast Form - Monster Rank 4 (Blue)
## <Opponent's Turn> At the beginning of the counter phase, for the rest of the turn,
## double the counter power of all of your opponent's battle cards in the same column
## as this card. (Refer to those battle card's counter power at the ability resolution timing.)
##
## Tested: Yes
## Known issues: None
## Edge cases: The doubled cards are the ones in the column when the ability
##   resolves; Biollante moving later changes nothing, and a card arriving in
##   the column later is not doubled. A doubled card keeps the increase when
##   it moves between zones and loses it when it leaves them (10.8.2). The
##   ability triggers whatever is in the column (no condition in its text),
##   and is not gated at collection (an earlier ability of the same batch
##   may fill the column). Counter views project the doubling until the
##   counter phase begins; while the turn player's own counter-phase-start
##   abilities resolve first (10.4.3), it is neither projected nor applied.
## Rules: 5.19.1 "double" = increase by the counter power at the point in
##   time the effect is first applied — here the ability's resolution, as
##   the reminder text says — so a later +3,000 on a doubled 5,000 card
##   gives 13,000, not 16,000 (hunterdurbin/godzilla-sim-issue-tracker#74).
##   Q266: "Q: When doubling Counter Power, are increases from effects also
##   included before doubling? A: Yes. For example, if “Gorosaurus” with 1000
##   Counter Power is in the same column and meets “【Awakening 4】 this gets
##   +3000,” making it 4000, then this effect will increase it to 8000."
##   Q305: "“Same column” refers to zones aligned vertically. For example,
##   your Zones 3 and 8 correspond to your opponent’s Zones 8 and 3 as the
##   same column." (CardEffect.get_opponent_column_zones)
##   Q342: "Q: If the number of battle cards, Counter Power, or Threat Level
##   changes at the start of the Counter Phase, how is the battle resolved?
##   A: It is determined using the value after all increases and decreases
##   are applied."
## Interactions: None
## Implementation notes: The engine applies the increase
##   (double_counter_power_for_turn); get_opponent_doubled_zones names the
##   zones, and EffectQueries also reads it to project the doubling in
##   counter views before the counter phase.


const TRIGGER_FILTERS = {
	"on_phase_start": {"phase": CardEnums.GamePhase.COUNTER, "own_turn": false},
}


func get_bot_tags() -> Array[String]:
	return ["boosts_cp", "column_avoid_battle_cards"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	# Rule 5.19.1: the counter power to double is read now, at resolution.
	ctx.effect_handler.double_counter_power_for_turn(ctx.opponent.player_id,
			get_opponent_doubled_zones(ctx), ctx.card_data, ctx.owner.player_id)


func get_opponent_doubled_zones(ctx: EffectContext) -> Array[int]:
	# <Opponent's Turn>, from the beginning of the counter phase: the
	# opponent's battle cards in this card's column (Q305).
	if ctx.is_own_turn():
		return []
	if ctx.phase < CardEnums.GamePhase.COUNTER:
		return []
	var monster_zone_idx: int = ctx.owner.monster_zone - 1
	if monster_zone_idx < 0:
		return []
	var doubled: Array[int] = []
	for zi in get_opponent_column_zones(monster_zone_idx):
		if not ctx.opponent.get_zone_top_card(zi).is_empty():
			doubled.append(zi)
	return doubled
