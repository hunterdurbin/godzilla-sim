extends CardEffect

## EBP01-045: Meganula - Battle Rank 2 (Blue)
## <Enter> If this card is in the same column as your opponent's monster card and you
## have 2 or more battle cards in your zones, reduce your opponent's <Rage> by 1.
## Japanese: 「<出現時>これが相手の怪獣カードと同じ縦列にいて、あなたのエリアに他の交戦カードが２枚以上いるなら、相手の<怒り>を１減らす。」
## The English leaves out "other" (他の); the Japanese counts 2 or more OTHER
## battle cards.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q173 "Q: Does “other battle cards” mean battle cards with a different
##   name from this card? A: No. It refers to “other battle cards” excluding this
##   card. Even if two cards share the same name, they are treated as separate
##   cards, so each considers the other as “another battle card.”"
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["column_dependent_monster", "weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## No zone is picked yet: a legal one in the column is enough, and
	## "column_dependent_monster" steers the zone pick there.
	## 2 or more other battle cards: the Japanese text counts "他の交戦カード"
	## (Q173), and this card is still in the hand here.
	return owner.get_battle_card_zone_indices().size() >= 2 \
			and has_legal_zone_facing_opponent_monster(owner, opponent, effect_handler) \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_enter(ctx: EffectContext) -> void:
	if not is_in_opponent_monster_column(ctx):
		return

	# Q173: every battle card but this one; a second Meganula counts.
	var others: Array[int] = ctx.owner.get_battle_card_zone_indices()
	others.erase(find_zone_of_card(ctx))
	if others.size() < 2:
		return

	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
