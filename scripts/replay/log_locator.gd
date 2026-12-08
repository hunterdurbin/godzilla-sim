class_name LogLocator
extends RefCounted

## What hovering a log entry or card chip outlines on the board
## (hunterdurbin/godzilla-sim-issue-tracker#131). Pure: reads a token's
## places (LogPlace) and the PlayerStates shown — the live board's, or the
## replay snapshot on screen (row H8).
##
## A **target** is `{"role": ROLE_*, "loc": location, "id": instance id}`
## ("" for a card the viewer does not know, or a location with no card).
## `resolve` turns it into what to draw (rows H1, H2, H5):
##   - MODE_CARD  — that copy is still the visible card at the recorded
##                  location: outline the card;
##   - MODE_BADGE — it is still there but not visible (inside the discard
##                  pile, under a monster, a strategy card or a zone card):
##                  outline the area and badge "❰X❱ is in here" (all public
##                  areas, so the badge reveals nothing);
##   - MODE_AREA  — anything else: the card left (row H9: the origin still
##                  shows), a hidden area (row H5: the area widget, never a
##                  card, for either seat), no card, or a location the
##                  snapshot does not have (row H8).
## Never where the copy is now if that is somewhere else (row H1).

## A moved card's origin (dashed), its destination (solid), and the place
## of a card that did not move (solid) (row H3).
const ROLE_ORIGIN := LogPlace.KEY_ORIGIN
const ROLE_DEST := LogPlace.KEY_DEST
const ROLE_AT := LogPlace.KEY_AT

const MODE_CARD := "card"
const MODE_AREA := "area"
const MODE_BADGE := "badge"


## The targets of chip `instance_id` in `token`: that card's places
## (row H4: hovering a chip narrows the outline to that card).
static func chip_targets(token: Dictionary, instance_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if instance_id.is_empty():
		return out
	var places: Dictionary = token.get(LogPlace.KEY_PLACES, {})
	for field: String in LogPlace.CARD_FIELDS:
		if not token.has(field) or not places.has(field):
			continue
		var value: Variant = token[field]
		if typeof(value) == TYPE_ARRAY:
			var ids: Array = value
			var list: Array = places[field] if typeof(places[field]) == TYPE_ARRAY else []
			for i in range(mini(ids.size(), list.size())):
				if str(ids[i]) == instance_id:
					_append_place(out, list[i], instance_id)
		elif str(value) == instance_id:
			_append_place(out, places[field], instance_id)
	return out


## The targets of a whole row (row H4): an ability resolution entry, its
## Source card where it resolved; any other entry, every card it names
## (hidden ones by area only, their ids blanked on the live wire) plus the
## areas a count or a monster move names.
static func row_targets(token: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var places: Dictionary = token.get(LogPlace.KEY_PLACES, {})
	for field: String in LogPlace.CARD_FIELDS:
		if not token.has(field) or not places.has(field):
			continue
		var value: Variant = token[field]
		if typeof(value) == TYPE_ARRAY:
			var ids: Array = value
			var list: Array = places[field] if typeof(places[field]) == TYPE_ARRAY else []
			for i in range(mini(ids.size(), list.size())):
				_append_place(out, list[i], str(ids[i]))
		else:
			_append_place(out, places[field], str(value))
	_append_area_moves(out, token)
	return _dedup(out)


static func _append_place(out: Array[Dictionary], place: Variant, instance_id: String) -> void:
	if typeof(place) != TYPE_DICTIONARY:
		return
	for role: String in [ROLE_ORIGIN, ROLE_DEST, ROLE_AT]:
		var loc: Variant = (place as Dictionary).get(role, {})
		if typeof(loc) == TYPE_DICTIONARY and not (loc as Dictionary).is_empty():
			out.append(target(role, loc, instance_id))


static func target(role: String, loc: Dictionary, instance_id: String = "") -> Dictionary:
	return {"role": role, "loc": loc, "id": instance_id}


## Rows whose cards are only counted, and monster moves: their areas.
static func _append_area_moves(out: Array[Dictionary], token: Dictionary) -> void:
	var side := int(token.get("player_id", -1))
	if side < 0:
		return
	var moves: Array = []
	match str(token.get("type", "")):
		"cards_drawn":
			moves = [LogPlace.AREA_DECK, LogPlace.AREA_HAND]
		"effect_shuffled_hand_into_deck":
			moves = [LogPlace.AREA_HAND, LogPlace.AREA_DECK]
		"effect_shuffled_discard_into_deck":
			moves = [LogPlace.AREA_DISCARD, LogPlace.AREA_DECK]
		"monster_moved":
			# Zones 1-8; 9 is past zone 8, drawn at zone 8.
			var from_zone := clampi(int(token.get("from_zone", 1)) - 1, 0, 7)
			var to_zone := clampi(int(token.get("to_zone", 1)) - 1, 0, 7)
			out.append(target(ROLE_ORIGIN, LogPlace.location(side, LogPlace.AREA_ZONE, from_zone)))
			out.append(target(ROLE_DEST, LogPlace.location(side, LogPlace.AREA_ZONE, to_zone)))
			return
	if moves.size() == 2:
		out.append(target(ROLE_ORIGIN, LogPlace.location(side, moves[0])))
		out.append(target(ROLE_DEST, LogPlace.location(side, moves[1])))


## One target per role + location + card (two hidden cards drawn from the
## same deck outline it once).
static func _dedup(targets: Array[Dictionary]) -> Array[Dictionary]:
	var seen: Dictionary[String, bool] = {}
	var out: Array[Dictionary] = []
	for t: Dictionary in targets:
		var loc: Dictionary = t["loc"]
		var key := "%s|%d|%s|%d|%s" % [t["role"], LogPlace.side_of(loc), LogPlace.area_of(loc),
				LogPlace.index_of(loc), t["id"]]
		if not seen.has(key):
			seen[key] = true
			out.append(t)
	return out


## What to draw for `t` against `players` (PlayerStates by seat): a
## Dictionary {"mode": MODE_*, "role", "loc", "id"}.
static func resolve(t: Dictionary, players: Array) -> Dictionary:
	var loc: Dictionary = t.get("loc", {})
	var out := {"mode": MODE_AREA, "role": str(t.get("role", ROLE_AT)), "loc": loc, "id": str(t.get("id", ""))}
	var id: String = out["id"]
	if id.is_empty() or LogPlace.is_hidden_area(loc):
		return out
	var player := _player(players, LogPlace.side_of(loc))
	if player == null:
		return out
	var stack := _stack_at(player, loc)
	if stack.is_empty():
		return out
	if str((stack[0] as Dictionary).get("id", "")) == id:
		out["mode"] = MODE_CARD
		return out
	for i in range(1, stack.size()):
		if str((stack[i] as Dictionary).get("id", "")) == id:
			out["mode"] = MODE_BADGE
			return out
	return out


static func _player(players: Array, side: int) -> PlayerState:
	for p: Variant in players:
		if p is PlayerState and (p as PlayerState).player_id == side:
			return p
	return null


## The cards at `loc`, visible card first; [] for an empty or missing
## location.
static func _stack_at(player: PlayerState, loc: Dictionary) -> Array:
	var i := LogPlace.index_of(loc)
	match LogPlace.area_of(loc):
		LogPlace.AREA_ZONE:
			if i < 0 or i >= player.zones.size():
				return []
			# The monster stands in its zone: it is the card shown there.
			if not player.current_monster.is_empty() and mini(player.monster_zone - 1, 7) == i:
				return LogPlace.monster_stack(player)
			return player.zones[i]
		LogPlace.AREA_MONSTER:
			return LogPlace.monster_stack(player)
		LogPlace.AREA_STRATEGY:
			return LogPlace.strategy_stack(player, i)
		LogPlace.AREA_DISCARD:
			var pile: Array = player.discard_pile.duplicate()
			pile.reverse() # the top card is the last one in
			return pile
	return []
