extends CardEffect

## EBP05-045: Gigan(1972) - Battle Rank 5 (Green)
## If there is a 「Godzilla Tower」 in your zones, this card gains +3,000
## counter power.
## <Opponent's Turn> If your opponent has no strategy cards in play, your
## opponent cannot play strategy cards from their hand whose original rank
## equals the number of the zone this card is in. (For example, if this card
## is in zone 3, they cannot play strategy cards with an original rank of 3.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Original rank = the printed rank, before any modifier. Effect
##   plays from the hand are blocked too; plays from elsewhere are not.
## Rules: Engine-enforced through blocks_opponent_strategy_card (RulesEngine
##   and CardMover.play_strategy_from_effect).
## Interactions: EBP05-044 Godzilla Tower.
## Implementation notes: No official EBP05 rulings yet.


const TOWER_NAME := "Godzilla Tower"


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func bot_prefers_zone(_owner: PlayerState, opponent: PlayerState, zone_idx: int) -> bool:
	# Nothing to lock while they have a strategy in play.
	return not opponent.has_any_strategy_in_play() and zone_idx + 1 == _bot_lock_rank(opponent)


static func _bot_lock_rank(opponent: PlayerState) -> int:
	# The strategy rank to lock, from public information only: the highest
	# rank they can play next turn (rank <= their monster's zone) among the
	# strategies their discard pile shows the deck runs; else their zone's
	# own number — the rank it just reached, so a strategy held for it.
	var best: int = 0
	for card in opponent.discard_pile:
		if card.get("card_type") != CardEnums.CardType.STRATEGY:
			continue
		var rank: int = int(card.get("rank", 0))
		if rank <= opponent.monster_zone and rank > best:
			best = rank
	return best if best > 0 else opponent.monster_zone


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 3000 if ctx.owner.has_battle_card_matching(_is_tower) else 0


func blocks_opponent_strategy_card(ctx: EffectContext, card: Dictionary) -> bool:
	if not ctx.is_opponent_turn() or ctx.opponent.has_any_strategy_in_play():
		return false
	var zone_idx := find_zone_of_card(ctx)
	return zone_idx >= 0 and int(card.get("rank", 0)) == zone_idx + 1


static func _is_tower(card: Dictionary) -> bool:
	return card.get("name", "") == TOWER_NAME
