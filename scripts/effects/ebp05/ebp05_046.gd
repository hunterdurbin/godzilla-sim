extends CardEffect

## EBP05-046: King Ghidorah(2026) - Battle Rank 5 (Green)
## If this card is in zone 8, each time your opponent draws cards with a
## battle card effect, increase your monster card's <Rage> by 1 for each card
## drawn. (For example, if they draw 2 and discard 2, increase <Rage> by 2.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Any battle card's effect counts (the effect that drew:
##   EffectHandler.draw_cards names it); rule draws and strategy or monster
##   effects do not. Counts the cards actually drawn. Zone 8 and the battle
##   card source are the trigger condition, checked when the opponent draws
##   (ON_OPPONENT_DRAW_ABILITIES); the Rage increase follows even if this
##   card has left zone 8 by the time it resolves (10.6.7).
## Rules: Q722 "Q: Does this ability activate from effects such as “look at
##   your deck and add a card to your hand”? A: No, it does not."
## Interactions: EBP01-032 / EBP01-047 / EBP03-049 and the other battle card
##   draws.
## Implementation notes: on_opponent_draw is
##   the engine's draw watcher (TriggerDispatcher.trigger_cards_drawn).


func get_bot_tags() -> Array[String]:
	return ["boosts_threat", "zone_dependent"]


func get_bot_preferred_zones() -> Array[int]:
	return [7]


const ON_OPPONENT_DRAW_ABILITIES := [{"source_card_type": "battle", "zone": 8}]
func on_opponent_draw(ctx: EffectContext, count: int, _source_card: Dictionary) -> void:
	ctx.effect_handler.gain_rage(ctx.owner.player_id, count, ctx.card_data.get("id", ""))
