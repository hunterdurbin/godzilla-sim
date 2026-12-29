extends CardEffect
## EBP04-072: Sanda - Battle Rank 5 (White)
## <Opponent’s Turn> Whenever your opponent plays a battle card from their deck, if this
## card is in zone 5, you may search your deck for up to 1 card, add it to your hand,
## then shuffle your deck.
##
## Tested: Yes
## Known issues: None
## Edge cases: You are asked before you search, as the English text says "you
##   may search your deck". The Japanese has no "may": 「相手が山札から交戦カード
##   を出現させるたび、これがエリア５にいるなら、あなたは自分の山札からカードを
##   １枚まで探して手札に加え、山札をシャッフルする。」 For this card the English
##   text is followed, a named exception to the rule that the Japanese card text
##   wins. If you decline, the deck is not shuffled: assumed, no ruling says so
##   (EC-7, comprehensive_rules/edge-cases.md).
## Rules: Q560 "Q: If a valid card exists in the deck when searching, can you
##   choose not to find it? A: Yes, you may." The deck is shuffled then.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["draws_cards"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


const ON_BATTLE_CARD_PLAYED_ABILITIES := [
	{"own_turn": false, "played_by_opponent": true, "played_from_deck": true},
]
func on_battle_card_played(ctx: EffectContext, _zone_index: int, _played_from_deck: bool = false) -> void:
	# Location check (zone 5 = index 4) stays inline — the declaration
	# above handles turn ownership and the from-deck condition.
	var my_zone: int = find_zone_of_card(ctx)
	if my_zone != 4:
		return
	var found := await ctx.effect_handler.may_search_deck(
		ctx.owner.player_id,
		func(_card): return true,
		"STR_EFF_SEARCH_DECK_OR_SKIP")
	if not found.is_empty():
		ctx.effect_handler.add_card_to_hand(ctx.owner.player_id, found)
