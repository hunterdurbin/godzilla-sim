extends CardEffect
## EBP04-028: Gigan(2004) - Monster Rank 2 (Green)
## <Opponent’s Turn> All strategy cards in your opponent’s hand gain +3 rank. (They
## return to their original rank after being played.)
## <Opponent’s Turn> Whenever your opponent plays a battle card from their deck, your
## opponent discards 1 card from their hand.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["disrupts_hand", "weakens_opponent"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


const GET_STRATEGY_HAND_RANK_MODIFIER_ABILITIES := [{"own_turn": false, "target_is_owner": false}]
func get_strategy_hand_rank_modifier(_ctx: EffectContext, _card: Dictionary, _target_player_id: int) -> int:
	# Turn ownership and target-hand-owner guards live in the declaration above.
	return 3


const ON_BATTLE_CARD_PLAYED_ABILITIES := [
	{"own_turn": false, "played_by_opponent": true, "played_from_deck": true},
]
func on_battle_card_played(ctx: EffectContext, _zone_index: int, _played_from_deck: bool = false) -> void:
	# Discard exactly 1 card from opponent's hand. discard_hand_to handles the
	# "hand smaller than target" case (no-op if hand is empty).
	await ctx.effect_handler.discard_hand_to(ctx.opponent.player_id, ctx.opponent.hand.size() - 1)
