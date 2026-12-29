class_name LogPlace
extends RefCounted

## Where a card a log entry names was and went
## (hunterdurbin/godzilla-sim-issue-tracker#131): the engine stamps every
## token that names a card with its places (LogPlaces), and hovering the
## entry outlines them on the board (LogLocator, LogOutlineOverlay).
##
## A **location** is `{"side": seat, "area": AREA_*, "index": n}`; `index`
## is the zone (0-7) or strategy zone (0-2), -1 for an area without one.
## The invading monster zone (`AREA_MONSTER`) is the monster card and the
## cards under it, wherever the monster stands.
##
## A token's places sit under `KEY_PLACES`, keyed by the token field that
## names the card (CARD_FIELDS): a place for a single-card field, an Array
## of places parallel to the ids of a multi-card field. A **place** is
## `{"origin": location, "dest": location}` for a card that moved (either
## may be missing: a card in flight in the resolution area is nowhere on
## the board), or `{"at": location}` for one that did not (an ability
## resolution entry's Source card, a strategy card others went under).
## Keyed by field, not by id: the host blanks hidden ids before it
## broadcasts (GameLog.for_broadcast) and the places of a hidden card name
## only areas, so they reveal nothing.

const KEY_PLACES := "places"
const KEY_ORIGIN := "origin"
const KEY_DEST := "dest"
const KEY_AT := "at"

const AREA_ZONE := "zone"
const AREA_STRATEGY := "strategy"
const AREA_MONSTER := "monster"
const AREA_DISCARD := "discard"
const AREA_HAND := "hand"
const AREA_DECK := "deck"
const AREA_MONSTER_DECK := "monster_deck"
## The rage area (3.4.2): the stack of **Rage cards** (GLOSSARY) showing a
## seat's rage, and the seat's supply of them off the field (6.2). Rage
## cards are a game aid, not cards (3.4.2.1): only card flights name these
## two (ChangeFinish `Change.rage`), never a log token.
const AREA_RAGE := "rage"
const AREA_RAGE_SUPPLY := "rage_supply"

## Hidden areas (GLOSSARY): a hover outlines the area widget, never a card
## (hunterdurbin/godzilla-sim-issue-tracker#131 row H5).
const HIDDEN_AREAS: Dictionary[String, bool] = {AREA_HAND: true, AREA_DECK: true, AREA_MONSTER_DECK: true}

## Token fields that name a card by instance id, in the order a row lists
## their targets. `source_id` is not one: the effect's card is the ability
## resolution entry's Source card, and the entry above names it.
const CARD_FIELDS: Array[String] = ["card_id", "destroyed_id", "returned_id", "milled_id", "from_id",
		"to_id", "strategy_id", "milled_ids", "card_ids", "hidden_ids", "replacer_id"]


static func location(side: int, area: String, index: int = -1) -> Dictionary:
	return {"side": side, "area": area, "index": index}


## An emit site names the origin of `token`'s card under `field` itself
## (LogPlaces.stamp completes the place).
static func set_origin(token: Dictionary, field: String, origin: Dictionary) -> void:
	var places: Dictionary = token.get(KEY_PLACES, {})
	places[field] = {KEY_ORIGIN: origin}
	token[KEY_PLACES] = places


static func side_of(loc: Dictionary) -> int:
	return int(loc.get("side", -1))


static func area_of(loc: Dictionary) -> String:
	return str(loc.get("area", ""))


static func index_of(loc: Dictionary) -> int:
	return int(loc.get("index", -1))


static func is_hidden_area(loc: Dictionary) -> bool:
	return HIDDEN_AREAS.has(area_of(loc))


## Whether two locations name the same place (JSON-safe: a replay or the
## wire may turn ints into floats).
static func same(a: Dictionary, b: Dictionary) -> bool:
	return not a.is_empty() and not b.is_empty() and side_of(a) == side_of(b) \
			and area_of(a) == area_of(b) and index_of(a) == index_of(b)


## Every card on `players`' sides by instance id → its location. Cards in
## flight (the resolution area) and under a strategy card that left the
## strategy area are on no board location and are left out.
## A monster deck card's id is its card number alone, so two sides may hold
## the same id: the last side wins. With the card itself at hand, place_of
## tells them apart.
static func index_all(players: Array) -> Dictionary[String, Dictionary]:
	var out: Dictionary[String, Dictionary] = {}
	for player: PlayerState in players:
		if player == null:
			continue
		for area: Array in _areas(player):
			_add_all(out, area[0], area[1])
	return out


## Where `card` itself (this very Dictionary, not another card of its id) is
## on `players`' sides; {} when it is on none.
static func place_of(card: Dictionary, players: Array) -> Dictionary:
	for player: PlayerState in players:
		if player == null:
			continue
		for area: Array in _areas(player):
			for held: Variant in area[0]:
				if is_same(held, card):
					return area[1]
	return {}


## `player`'s areas, each as [its cards, its location].
static func _areas(player: PlayerState) -> Array[Array]:
	var side := player.player_id
	var out: Array[Array] = [
		[player.hand, location(side, AREA_HAND)],
		[player.main_deck, location(side, AREA_DECK)],
		[player.monster_deck, location(side, AREA_MONSTER_DECK)],
		[player.discard_pile, location(side, AREA_DISCARD)],
	]
	for i in range(player.zones.size()):
		out.append([player.zones[i], location(side, AREA_ZONE, i)])
	out.append([monster_stack(player), location(side, AREA_MONSTER)])
	for i in range(player.strategy_zones.size()):
		out.append([strategy_stack(player, i), location(side, AREA_STRATEGY, i)])
	return out


static func _add_all(out: Dictionary[String, Dictionary], cards: Array, loc: Dictionary) -> void:
	for card: Variant in cards:
		if typeof(card) == TYPE_DICTIONARY:
			var id := str((card as Dictionary).get("id", ""))
			if not id.is_empty():
				out[id] = loc


## The invading monster zone, top first: the monster card, then the cards
## under it.
static func monster_stack(player: PlayerState) -> Array:
	var out: Array = []
	if not player.current_monster.is_empty():
		out.append(player.current_monster)
	out.append_array(player.monster_stack)
	return out


## Strategy zone `i`, top first: the strategy card, the cards stacked under
## it (strategy_zone_stacks) and the battle-card stacks placed under it
## (stacks_under_strategy). Empty when the zone is empty or missing.
static func strategy_stack(player: PlayerState, i: int) -> Array:
	if i < 0 or i >= player.strategy_zones.size():
		return []
	var card: Dictionary = player.strategy_zones[i] if typeof(player.strategy_zones[i]) == TYPE_DICTIONARY else {}
	if card.is_empty():
		return []
	var out: Array = [card]
	if i < player.strategy_zone_stacks.size():
		out.append_array(player.strategy_zone_stacks[i])
	for stack: Array in player.get_stacks_under_strategy(str(card.get("id", ""))):
		out.append_array(stack)
	return out
