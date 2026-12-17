class_name LogPlaces
extends RefCounted

## Stamps the places of the cards a log token names (LogPlace;
## hunterdurbin/godzilla-sim-issue-tracker#131): where each card was before
## the entry and where it is now. Like the cause scope (ADR 0007) it is
## implicit: no emit site passes a place. One per match, owned by
## EffectHandler (`log_places`); CauseScope calls `stamp` on every new
## token before it takes its eid, and on every ability resolution entry
## when it opens.
##
## - `dest` is where the card is now, when the token is emitted (every
##   primitive logs after it moved the card).
## - `origin` is where it was when the previous token was stamped: the
##   index of every card is kept from one stamp to the next, so a move
##   that logs nothing (a draw's cards, a cost) still counts as the
##   card's last place.
## - STILL_TYPES name cards that did not move: one `at` place, where the
##   card is now (an ability resolution entry: its Source card when it
##   starts resolving).
## - ZONE_ORIGIN_SIDE types say themselves which zone their card left
##   (`zone_index`): their line is written before the move
##   (illegal_card_discarded) or after other lines of the same operation
##   (a replaced destroy's replacement line, after its leave's lines),
##   when the index no longer holds the card's zone. DEST_BEFORE_MOVE and
##   LANDS_IN_ZONE name where a card logged before its move goes.
## - An emit site may put a field's place in itself (a primitive whose
##   operation logged another line first): `stamp` keeps it and fills in
##   what it lacks.
## A card on no board location (in flight in the resolution area) has no
## place on that side.

## Token types whose cards did not move.
const STILL_TYPES: Dictionary[String, bool] = {
	"ability_resolved": true, "continuous_stop": true, "counter_power_increased": true,
	"counter_prevention_granted": true, "effect_chose_zone": true,
	# Block lines naming their blocking card (hunterdurbin/godzilla-sim-issue-tracker#123 row 22).
	"counter_prevented": true, "end_phase_draw_blocked": true, "invade1_blocked": true,
	# A destroy about to be replaced (hunterdurbin/godzilla-sim-issue-tracker#123
	# row 28): logged after its card moved (its leave settles under it,
	# ChangeFinish), so DestructionEngine places it in its zone itself.
	"would_be_destroyed": true,
}

## Types whose `zone_index` is the zone their card left → the field naming
## that zone's side.
const ZONE_ORIGIN_SIDE: Dictionary[String, String] = {
	"battle_card_crushed": "player_id", "battle_card_overloaded": "player_id",
	"illegal_card_discarded": "player_id", "destroy_replaced": "player_id",
	"destroy_replacement": "player_id",
	"effect_destroyed_card": "target_player_id",
}
## Types logged before their card moves → the area it goes to.
const DEST_BEFORE_MOVE: Dictionary[String, String] = {"illegal_card_discarded": LogPlace.AREA_DISCARD}
## Types logged before their card lands in a zone → [card field, zone
## field] (Evolve announces the evolved card before it goes on top: its
## line reads the card it evolves from).
## The Play action's entry, announced before its card lands
## (CauseScope.announce_action), is emitted while the card is in flight
## when a cost or Overload logs first (hunterdurbin/godzilla-sim-issue-tracker#123 row 27).
## An effect play onto a stack is logged before its Overload, the card in
## flight too (EnterZone._overload_for_entry; hunterdurbin/godzilla-sim-issue-tracker#136).
const LANDS_IN_ZONE: Dictionary[String, Array] = {"evolution": ["to_id", "zone_idx"],
		"played_battle": ["card_id", "zone"], "effect_played_card": ["card_id", "zone"]}
## Types logged before their card becomes the invading monster (an announced
## Play Monster entry whose alternate cost logged first).
const LANDS_AS_MONSTER: Dictionary[String, bool] = {"played_monster": true, "burst_played": true}

var game_state: GameState
## Every card's location when the previous token was stamped.
var _index: Dictionary[String, Dictionary] = {}


func setup(p_game_state: GameState) -> void:
	## Start from where every card is now.
	game_state = p_game_state
	_index.clear()
	if game_state:
		_index = LogPlace.index_all(game_state.players)


func teardown() -> void:
	game_state = null
	_index.clear()


func stamp(token: Dictionary) -> void:
	## Add `token`'s places (LogPlace.KEY_PLACES) and remember where every
	## card is now. A field the emit site placed itself keeps its place,
	## completed.
	if game_state == null:
		return
	var now := LogPlace.index_all(game_state.players)
	var type := str(token.get("type", ""))
	var still := STILL_TYPES.has(type)
	var places: Dictionary = token.get(LogPlace.KEY_PLACES, {})
	for field: String in LogPlace.CARD_FIELDS:
		if not token.has(field):
			continue
		if places.has(field):
			if typeof(places[field]) == TYPE_DICTIONARY:
				_complete(places[field], str(token[field]), now)
			continue
		var value: Variant = token[field]
		if typeof(value) == TYPE_ARRAY:
			var list: Array = []
			var any := false
			for id: Variant in value:
				var place := _place(str(id), now, still)
				any = any or not place.is_empty()
				list.append(place)
			if any:
				places[field] = list
		else:
			var place := _place(str(value), now, still)
			if str(value) == _zone_origin_card(token):
				_apply_declared(place, token, type, now.get(str(value), {}))
			_apply_landing(place, token, type, field)
			if not place.is_empty():
				places[field] = place
	if not places.is_empty():
		token[LogPlace.KEY_PLACES] = places
	_index = now


func _place(id: String, now: Dictionary[String, Dictionary], still: bool) -> Dictionary:
	if id.is_empty():
		return {}
	var dest: Dictionary = now.get(id, {})
	var origin: Dictionary = _index.get(id, {})
	if still or LogPlace.same(origin, dest):
		return {LogPlace.KEY_AT: dest} if not dest.is_empty() else {}
	var place: Dictionary = {}
	if not origin.is_empty():
		place[LogPlace.KEY_ORIGIN] = origin
	if not dest.is_empty():
		place[LogPlace.KEY_DEST] = dest
	return place


func _complete(place: Dictionary, id: String, now: Dictionary[String, Dictionary]) -> void:
	## An emit site's own place: add the destination it left out.
	var dest: Dictionary = now.get(id, {})
	if not place.has(LogPlace.KEY_DEST) and not place.has(LogPlace.KEY_AT) and not dest.is_empty() \
			and not LogPlace.same(dest, place.get(LogPlace.KEY_ORIGIN, {})):
		place[LogPlace.KEY_DEST] = dest


func _zone_origin_card(token: Dictionary) -> String:
	## The card a ZONE_ORIGIN_SIDE type moved out of `zone_index` (another
	## card it names, such as a replacement's replacing card, keeps its own
	## place).
	return str(token.get("destroyed_id", token.get("card_id", "")))


func _apply_declared(place: Dictionary, token: Dictionary, type: String, now_loc: Dictionary) -> void:
	## ZONE_ORIGIN_SIDE / DEST_BEFORE_MOVE: the token's own zone fields
	## override the index.
	if not ZONE_ORIGIN_SIDE.has(type) or not token.has("zone_index"):
		return
	var side := int(token.get(ZONE_ORIGIN_SIDE[type], -1))
	var origin := LogPlace.location(side, LogPlace.AREA_ZONE, int(token["zone_index"]))
	var dest: Dictionary = now_loc
	if DEST_BEFORE_MOVE.has(type) and (dest.is_empty() or LogPlace.same(dest, origin)):
		dest = LogPlace.location(side, DEST_BEFORE_MOVE[type])
	place.clear()
	place[LogPlace.KEY_ORIGIN] = origin
	if not dest.is_empty() and not LogPlace.same(dest, origin):
		place[LogPlace.KEY_DEST] = dest


func _apply_landing(place: Dictionary, token: Dictionary, type: String, field: String) -> void:
	## LANDS_IN_ZONE: the card is still in flight, its zone is the token's.
	## LANDS_AS_MONSTER: it becomes its player's invading monster.
	if place.has(LogPlace.KEY_DEST) or place.has(LogPlace.KEY_AT):
		return
	if LANDS_AS_MONSTER.has(type) and field == "card_id":
		place[LogPlace.KEY_DEST] = LogPlace.location(int(token.get("player_id", -1)), LogPlace.AREA_MONSTER)
		return
	if not LANDS_IN_ZONE.has(type) or LANDS_IN_ZONE[type][0] != field:
		return
	var zone_field: String = LANDS_IN_ZONE[type][1]
	if token.has(zone_field):
		place[LogPlace.KEY_DEST] = LogPlace.location(int(token.get("player_id", -1)), LogPlace.AREA_ZONE,
				int(token[zone_field]))
