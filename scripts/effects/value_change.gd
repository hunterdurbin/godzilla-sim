class_name ValueChange
extends EffectModule

## Comprehensive Rules v1.3 5.19 "Double / Reduce by Half / Set to 0" — the
## one engine primitive family for those three value changes
## (hunterdurbin/godzilla-sim-issue-tracker#74). Each one is an increase or
## decrease by an amount fixed from "the value of that information at the
## point in time this effect was first applied" — never the live value — so
## a later modifier adds to the result instead of being doubled or halved
## with it.
##
## The static functions are the arithmetic (the amount of the change, from
## the value at first application). The operations that apply it:
##   * Rage — RageMover.reduce_by_half (5.19.2 / 5.19.2.1) and
##     RageMover.set_to_zero (5.19.3; also the 7.2.4 start-phase reset,
##     RageMover.reset). They change Rage through RageMover.decrease, so
##     Rage floors (5.19.2.1) and reduction prevention apply.
##   * Counter power — `double_counter_power_for_turn` (5.19.1 / 5.19.1.1):
##     the increase is recorded on the battle card's dict for the rest of
##     the turn (`turn_cp_increases`), and EffectQueries.get_zone_cp_breakdown
##     adds it as a fixed "cp_double" term.

## Card-dict key of the 5.19.1 counter-power increases on a battle card: an
## Array of {turn, amount, source_id, source_name, owner, src_loc}. Per-copy
## state lives on the card dict (effect instances are shared across copies);
## the turn stamp makes a leftover entry inert after the turn, and LeaveZone
## drops it when the card leaves the zones (10.8.2).
const TURN_CP_INCREASES_KEY := "rule_5_19_cp_increases"


# --- Arithmetic (the amount of each change) ---


static func double_increase(value_at_first_application: int, times: int = 2) -> int:
	## 5.19.1: 'To "double" the value of a piece of information means to
	## "increase the value of that information by an amount equal to the value
	## of that information at the point in time this effect was first
	## applied".'
	## 5.19.1.1: "The same applies to "triple" and so on." — `times` 3 adds
	## twice the value at first application.
	## Returns the increase (value × (times − 1)).
	return value_at_first_application * (times - 1)


static func half_decrease(value_at_first_application: int) -> int:
	## 5.19.2: 'To "reduce" the value of a piece of information "by half" means
	## to "decrease the value of that information by an amount equal to half
	## of the value of that information at the point in time this effect was
	## first applied, with fractions rounded down".'
	## Returns the decrease (≥ 0): half the value, rounded down (3 → 1, so
	## 3 Rage becomes 2). 5.19.2.1 (a floor stops the decrease early) is the
	## applying operation's job (RageMover.decrease).
	return floori(maxi(0, value_at_first_application) / 2.0)


static func set_to_zero_change(value_at_first_application: int) -> int:
	## 5.19.3: 'To "set" the value of a piece of information "to 0" means to
	## "increase or decrease the value of that information by the difference
	## required for the value of that information at the point in time this
	## effect was first applied to become 0".'
	## Returns the signed change (−value): a decrease for a positive value, so
	## floors and reduction prevention apply to it like any decrease.
	return -value_at_first_application


# --- Counter power: 5.19.1 double for the rest of the turn ---


func double_counter_power_for_turn(player_id: int, zone_indices: Array[int], source_card: Dictionary, source_owner_id: int, times: int = 2) -> int:
	## "For the rest of the turn, double the counter power of <those battle
	## cards>" — rule 5.19.1: 'To "double" the value of a piece of information
	## means to "increase the value of that information by an amount equal to
	## the value of that information at the point in time this effect was
	## first applied".' (5.19.1.1: "The same applies to "triple" and so on."
	## — `times` 3.)
	## The effect is first applied now: each battle card on top of
	## `player_id`'s zones `zone_indices` gets a fixed increase of
	## ValueChange.double_increase(its counter power now, `times`) — the
	## counter power with every modifier applying at this moment (Q266:
	## effect increases are included). The increase stays on that card for
	## the rest of the turn, wherever it moves among the zones, and ends when
	## it leaves them (10.8.2, LeaveZone); a later modifier is added to it,
	## never doubled (5,000 doubled then +3,000 = 13,000). Empty zones and a
	## counter power of 0 change nothing. `source_card` / `source_owner_id`
	## attribute the increase (the zoom overlay's "cp_double" entry).
	## Never prompts; logs each card's increase (GameLog.counter_power_increased),
	## emits no signal (PlayerState holds no counter power) and fires no
	## trigger. Returns the total increase.
	var player := game_state.players[player_id]
	# One breakdown pass: each card's increase is its own, so stamping one
	# zone does not change another zone's value at first application.
	var modifiers := queries.get_zone_cp_modifiers(player_id)
	var src_loc := source_location(game_state, source_owner_id, source_card)
	var total: int = 0
	for zone_idx in zone_indices:
		var card := player.get_zone_top_card(zone_idx)
		if card.is_empty():
			continue
		var increase := double_increase(int(card.get("counter_power", 0)) + modifiers[zone_idx], times)
		if increase == 0:
			continue
		var increases: Array = card.get(TURN_CP_INCREASES_KEY, []).filter(_is_this_turn)
		increases.append({
			"turn": game_state.turn_number,
			"amount": increase,
			"source_id": str(source_card.get("id", "")),
			"source_name": str(source_card.get("name", "")),
			"owner": source_owner_id,
			"src_loc": src_loc,
		})
		card[TURN_CP_INCREASES_KEY] = increases
		h.log_message.emit(GameLog.counter_power_increased(player_id, str(card.get("id", "")), zone_idx, increase))
		total += increase
	return total


static func turn_cp_increases(card: Dictionary, turn_number: int) -> Array:
	## The 5.19.1 counter-power increases on this battle card that apply in
	## turn `turn_number` (EffectQueries.get_zone_cp_breakdown adds them).
	var out: Array = []
	for entry: Dictionary in card.get(TURN_CP_INCREASES_KEY, []):
		if int(entry.get("turn", -1)) == turn_number:
			out.append(entry)
	return out


static func end_on_leaving_the_zones(card: Dictionary) -> void:
	## Rule 10.8.2: "Continuous effects from abilities that are not continuous
	## abilities are not applied to cards that move to another area that is
	## not movement between zones after that ability was played." LeaveZone
	## calls this for the card leaving the zones.
	card.erase(TURN_CP_INCREASES_KEY)


func _is_this_turn(entry: Dictionary) -> bool:
	return int(entry.get("turn", -1)) == game_state.turn_number


static func source_location(state: GameState, owner_id: int, card: Dictionary) -> String:
	## The source card's board location label for ModifierBreakdown ("monster",
	## "z<idx>", "strategy", or "" when it is not on the board), from
	## CheckTiming.card_location_ref. LastingModifier records it too.
	var ref := CheckTiming.card_location_ref(state, owner_id, card)
	match str(ref["kind"]):
		"monster":
			return "monster"
		"zone":
			return "z%d" % int(ref["index"])
		"strategy":
			return "strategy"
	return ""
