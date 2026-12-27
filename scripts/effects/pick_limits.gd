class_name PickLimits
extends RefCounted

## A card's own limits on the cards picked from a pool
## (EffectHandler.select_cards_from_pool), beside the prompt's count: how many
## of each colour. "Add up to 1 red battle card and up to 1 blue battle card
## among them to your hand" (EBP03-011) is, in its effect script,
##   const PICK_COLOR_LIMITS := {CardEnums.CardColor.RED: 1, CardEnums.CardColor.BLUE: 1}
##
## Read by the id of the card whose ability asks, which the host sends ahead
## of the prompt (the ability banner), so the card select overlay offers the
## same picks on every screen and the host judges a remote player's by the
## same rule (RemotePrompts).


## The limits of the card with base id `card_id`, colour -> count; {} for none.
static func of(card_id: String) -> Dictionary:
	var script_path: String = CardData.get_card_by_id(card_id).get("effect_script", "")
	var script: Script = load(script_path) if ResourceLoader.exists(script_path) else null
	return script.get_script_constant_map().get("PICK_COLOR_LIMITS", {}) if script else {}


## Whether `card` may join `picked`: with it, the picks still keep the limits.
static func can_add(limits: Dictionary, picked: Array, card: Dictionary) -> bool:
	return is_valid(limits, picked + [card])


## Whether `picks`, in any order, keep the limits: each can be counted as one of
## its limited colours with no colour over its limit. A red/blue card is taken
## as the red card or as the blue one, whichever fits (EC-4,
## comprehensive_rules/edge-cases.md).
static func is_valid(limits: Dictionary, picks: Array) -> bool:
	if limits.is_empty() or picks.is_empty():
		return true
	for color: CardEnums.CardColor in limits:
		if limits[color] > 0 and CardUtils.has_color(picks[-1], color):
			var left := limits.duplicate()
			left[color] -= 1
			if is_valid(left, picks.slice(0, -1)):
				return true
	return false
