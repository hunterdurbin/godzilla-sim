class_name FieldHolds
extends RefCounted

## The field's flight holds on one PlayerBoard, shared by its field places
## (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#266): the cards still flying to
## each zone, strategy zone and the monster, and each place's top card and
## the card under it in the last synced state. The board draws it on
## `changed`: a place hides its top card while that card is held there
## (or shows the card under it, for a Showcase's play), and a strategy
## card's stack badge leaves out the cards still flying under it.
##
## Shared because the state crosses places: a zone or strategy flight with
## no index (-1, the wildcard: a play from under a strategy card whose
## zone is unknown) holds every place of its area; the monster is one
## place, whatever zone a flight names (`spot_index`); the strategy badge
## counts the whole area (`ids_flying_to`). The places are FieldPlace (a
## zone, a strategy zone) and, until MonsterPlace, the monster's
## LegacyPlace through PlayerBoard's `hold_arrivals` / `land_arrival`.
##
## Held per place by id, as each lands: a card of the same id elsewhere (a
## mirror match's other monster) stays shown.

## The cards held or the synced cards changed: the board redraws the field.
signal changed

## The areas held here.
const AREAS: Array[String] = [LogPlace.AREA_ZONE, LogPlace.AREA_STRATEGY, LogPlace.AREA_MONSTER]

## The cards flying to a place and not landed yet, in the order held.
var _arrivals: Array[Arrival] = []
## Each place's synced cards (`note_cards`).
var _spots: Array[Spot] = []


## The index a place of `area` is held at: the monster is one place
## (-1), whatever zone a flight names.
static func spot_index(area: String, index: int) -> int:
	return -1 if area == LogPlace.AREA_MONSTER else index


## `card_ids` are flying to place `area` / `index` (-1: every place of the
## area): it leaves each out until it lands (`land`). `show_under` (a
## Showcase's play): the place shows the card under it meanwhile, not
## nothing. Nothing for an area not on the field.
func hold(area: String, index: int, card_ids: Array, show_under: bool) -> void:
	if not AREAS.has(area):
		return
	for id: Variant in card_ids:
		_arrivals.append(Arrival.new(area, spot_index(area, index), str(id), show_under))
	changed.emit()


## Card `card_id` flying to place `area` / `index` (as held) landed: the
## place shows it again.
func land(area: String, index: int, card_id: String) -> void:
	var i := _find(area, spot_index(area, index), card_id)
	if i < 0:
		return
	_arrivals.remove_at(i)
	changed.emit()


## Drop every card held at place `area` / `index` (its place reset).
func drop(area: String, index: int) -> void:
	var at := spot_index(area, index)
	var kept: Array[Arrival] = []
	for held in _arrivals:
		if not held.is_at(area, at):
			kept.append(held)
	if kept.size() == _arrivals.size():
		return
	_arrivals = kept
	changed.emit()


## Whether `card_id` is held at place `area` / `index`: flying to it, or to
## its whole area (-1).
func is_held(area: String, index: int, card_id: String) -> bool:
	return _held_at(area, index, card_id).size() > 0


## Whether a place holding `card_id` shows the card under it meanwhile.
func shows_under(area: String, index: int, card_id: String) -> bool:
	return _held_at(area, index, card_id).any(func(held: Arrival) -> bool: return held.show_under)


## The ids flying to any place of `area` (a copy).
func ids_flying_to(area: String) -> Array[String]:
	var out: Array[String] = []
	for held in _arrivals:
		if held.area == area:
			out.append(held.id)
	return out


## Place `area` / `index`'s top card and the card right under it in the
## last synced state ({} for none).
func note_cards(area: String, index: int, top: Dictionary, under: Dictionary) -> void:
	var at := spot_index(area, index)
	for spot in _spots:
		if spot.area == area and spot.index == at:
			spot.top = top
			spot.under = under
			return
	_spots.append(Spot.new(area, at, top, under))


## Place `area` / `index`'s top card in the last synced state (a copy; {}
## for none).
func top_card(area: String, index: int) -> Dictionary:
	var spot := _spot(area, index)
	return spot.top.duplicate() if spot else {}


## The card right under place `area` / `index`'s top card in the last
## synced state (a copy; {} for none).
func under_card(area: String, index: int) -> Dictionary:
	var spot := _spot(area, index)
	return spot.under.duplicate() if spot else {}


## Forget every synced card (a rematch: the board starts empty).
func forget_cards() -> void:
	_spots.clear()


func _spot(area: String, index: int) -> Spot:
	var at := spot_index(area, index)
	for spot in _spots:
		if spot.area == area and spot.index == at:
			return spot
	return null


func _find(area: String, at: int, card_id: String) -> int:
	for i in range(_arrivals.size()):
		if _arrivals[i].is_at(area, at) and _arrivals[i].id == card_id:
			return i
	return -1


## The arrivals of `card_id` at place `area` / `index` or at its area's
## wildcard (-1).
func _held_at(area: String, index: int, card_id: String) -> Array[Arrival]:
	var at := spot_index(area, index)
	var out: Array[Arrival] = []
	if card_id.is_empty():
		return out
	for held in _arrivals:
		if held.id == card_id and held.area == area and (held.index == at or held.index < 0):
			out.append(held)
	return out


## A card flying to a place: its area, its index (-1: the whole area; the
## monster's one place), its id and whether the place shows the card under
## it meanwhile.
class Arrival:
	extends RefCounted

	var area: String
	var index: int
	var id: String
	var show_under: bool

	func _init(at_area: String, at_index: int, card_id: String, under: bool) -> void:
		area = at_area
		index = at_index
		id = card_id
		show_under = under

	## Whether it is held at place `at_area` / `at_index` itself.
	func is_at(at_area: String, at_index: int) -> bool:
		return area == at_area and index == at_index


## A place's synced cards: its top card and the card right under it.
class Spot:
	extends RefCounted

	var area: String
	var index: int
	var top: Dictionary
	var under: Dictionary

	func _init(at_area: String, at_index: int, on_top: Dictionary, beneath: Dictionary) -> void:
		area = at_area
		index = at_index
		top = on_top
		under = beneath
