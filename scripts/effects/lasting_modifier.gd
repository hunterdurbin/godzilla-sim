class_name LastingModifier
extends EffectModule

## Lasting modifiers: what an ability's effect changes on a card "until end
## of turn" / "this turn" / "for the rest of the turn" — a stat (+N counter
## power) or a restriction ("cannot be countered by N or lower counter
## power") — applied when the ability resolves and kept by the engine, not
## by the card script (hunterdurbin/godzilla-sim-issue-tracker#129;
## hunterdurbin/godzilla-sim-issue-tracker#123 row 23). Card scripts reach
## it through EffectHandler.apply_lasting_modifier.
##
## The primitive owns:
##   * storage — per copy, on the target card's dict (`KEY`): effect
##     instances are shared across copies and players, so a script's member
##     var would leak between them. GameSerializer and StateCodec carry it
##     (saves, KAIJU rollouts, the multiplayer client).
##   * the rules read — EffectQueries asks `in_effect` (the counter-power
##     breakdown, counter prevention).
##   * expiry — 7.5.6: 'All effects with "until end of turn" and "during
##     that turn" durations disappear.' `end_turn` drops them there, after
##     the 7.5.5 check timing (TurnManager's end phase), and an entry
##     stamped with another turn never applies (a counter view of a later
##     turn, a test that changes the turn player). 10.8.2: one on a battle
##     card ends when the card leaves the zones (`end_on_leaving_the_zones`,
##     LeaveZone).
##   * the log line — written when it is applied, so it sits inside the
##     ability resolution open then (ADR 0007) and that resolution no
##     longer reads "(no effect)".
##
## Rule 5.19 doubles (ValueChange) are a fixed increase computed from the
## value at first application; they keep their own record and log line.

## What the modifier changes.
enum Stat {
	## +amount counter power on a battle card in the zones.
	COUNTER_POWER,
	## The monster card cannot be countered by `amount` or lower counter
	## power (no retreat, no rank up: EffectQueries.is_counter_prevented).
	COUNTER_PREVENTION,
}

## How long it lasts.
enum Duration {
	## "until end of turn" / "this turn" / "for the rest of the turn" (7.5.6).
	END_OF_TURN,
}

## Card-dict key: an Array of {stat, amount, turn, turn_player, source_id,
## source_name, owner, src_loc (a BoardLocation)}.
const KEY := "lasting_modifiers"


func apply(player_id: int, target: Dictionary, stat: Stat, amount: int, duration: Duration) -> bool:
	## Apply `stat` `amount` to `target`, one of `player_id`'s cards, for
	## `duration`. COUNTER_POWER needs a battle card on top of a zone,
	## COUNTER_PREVENTION the invading monster card. The source is the
	## card code running now (the effect controller's card, docs/adr/0008), else the target.
	## Logs one line; never prompts, fires nothing. Returns false (nothing
	## applied, nothing logged) for a target not where the stat needs it or
	## an amount of 0.
	assert(duration == Duration.END_OF_TURN)
	if amount == 0:
		return false
	var player := game_state.players[player_id]
	var target_id := str(target.get("id", ""))
	var zone_idx := _zone_of(player, target_id)
	# The copy in play carries it (the dict the queries read).
	var in_play: Dictionary = {}
	match stat:
		Stat.COUNTER_POWER:
			if zone_idx >= 0:
				in_play = player.get_zone_top_card(zone_idx)
		Stat.COUNTER_PREVENTION:
			if not target_id.is_empty() and str(player.current_monster.get("id", "")) == target_id:
				in_play = player.current_monster
	if in_play.is_empty():
		return false
	var controlled := not check_timing.effect_controller_card.is_empty()
	var source := check_timing.effect_controller_card if controlled else target
	var source_owner: int = check_timing.effect_controller_id if controlled else player_id
	var entries: Array = in_play.get(KEY, []).filter(_is_this_turn)
	entries.append({
		"stat": stat,
		"amount": amount,
		"turn": game_state.turn_number,
		"turn_player": game_state.current_player_id,
		"source_id": str(source.get("id", "")),
		"source_name": str(source.get("name", "")),
		"owner": source_owner,
		"src_loc": BoardLocation.of_card(game_state, source_owner, source),
	})
	in_play[KEY] = entries
	match stat:
		Stat.COUNTER_POWER:
			h.log_message.emit(GameLog.counter_power_increased(player_id, target_id, zone_idx, amount))
		Stat.COUNTER_PREVENTION:
			h.log_message.emit(GameLog.counter_prevention_granted(player_id, target_id, amount))
	return true


func in_effect(card: Dictionary, stat: Stat) -> Array[Dictionary]:
	## The `stat` modifiers on `card` that apply now: stamped with the live
	## turn, and the query is not a counter view of another turn
	## (EffectQueries.view_is_live_turn).
	var out: Array[Dictionary] = []
	if not queries.view_is_live_turn():
		return out
	for entry: Dictionary in card.get(KEY, []):
		if int(entry.get("stat", -1)) == stat and _is_this_turn(entry):
			out.append(entry)
	return out


static func source_card(entry: Dictionary) -> Dictionary:
	## The card whose ability applied the modifier `entry` (one of
	## in_effect's), as {id, name}: what a breakdown or a log line names.
	return {"id": entry["source_id"], "name": entry["source_name"]}


func end_turn() -> void:
	## 7.5.6: every "until end of turn" modifier disappears. TurnManager
	## calls it after the end phase's 7.5.5 check timing.
	for player: PlayerState in game_state.players:
		for card: Dictionary in player.get_cards_in_play():
			card.erase(KEY)


static func end_on_leaving_the_zones(card: Dictionary) -> void:
	## 10.8.2: an effect of a non-continuous ability is not applied to a card
	## that moves to another area (not between zones). LeaveZone calls this
	## for each card leaving the zones.
	card.erase(KEY)


func _is_this_turn(entry: Dictionary) -> bool:
	return int(entry.get("turn", -1)) == game_state.turn_number \
			and int(entry.get("turn_player", -1)) == game_state.current_player_id


static func _zone_of(player: PlayerState, card_id: String) -> int:
	if card_id.is_empty():
		return -1
	for i in range(8):
		if str(player.get_zone_top_card(i).get("id", "")) == card_id:
			return i
	return -1
