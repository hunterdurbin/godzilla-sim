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
##   may fill the column). Only a column zone whose top card is a battle
##   card is doubled: a lone strategy or monster card on top is no battle
##   card (Q163 "Cards stacked underneath are not considered to be in the
##   zone."). Counter views project the doubling until the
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
##   At an All Together table "your opponent" is the turn player, wherever
##   they sit: JA 「相手のターン中 撃退フェイズ開始時、そのターン中、これと同じ縦列にいる相手の
##   交戦カードすべての撃退力を２倍にする」 with AT-6.1.1 (on an opponent's turn, the player
##   whose turn it is). It doubles nothing while its player is not the
##   counter opponent (AT-5.4.2: their cards lose all abilities;
##   hunterdurbin/godzilla-sim-issue-tracker#421).
## Interactions: None
## Implementation notes: The engine applies the increase
##   (double_counter_power_for_turn); get_opponent_doubled_zones names the
##   zones, and EffectQueries also reads it to project the doubling in
##   counter views before the counter phase.


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": false}]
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
	return get_opponent_column_zones_with_cards(ctx.opponent, monster_zone_idx)
