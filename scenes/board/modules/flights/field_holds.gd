class_name FieldHolds
extends RefCounted

## The field's flight holds on one PlayerBoard, shared by its field places
## (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#266): the cards still flying to
## each zone, strategy zone and the monster, and each place's top card and
## the cards under it in the last synced state. The board draws it on
## `changed`: a place hides its top card while that card is held there
## (or shows the card under it, for a Showcase's play), and a strategy
## card's stack badge leaves out the cards still flying under it.
##
## Shared because the state crosses places: a zone or strategy flight with
## no index (-1, the wildcard: a play from under a strategy card whose
## zone is unknown) holds every place of its area; the monster is one
## place, whatever zone a flight names (`spot_index`); the strategy badge
## counts the whole area (`ids_flying_to`); a stand-in at the whole
## area (-1: the strategy card it was under has left) stands over every
## place of the area, so stand-in depth counts across it (`depth`). The
## places are FieldPlace (a zone, a strategy zone) and MonsterPlace (the
## monster, a FieldPlace too).
##
## Held per place by id, as each lands: a card of the same id elsewhere (a
## mirror match's other monster) stays shown.

## The cards held or the synced cards changed: the board redraws the field.
signal changed


## The cards flying to a place and not landed yet, in the order held.
var _arrivals: Array[Arrival] = []
## Each place's synced cards (`note_cards`).
var _synced: Array[SyncedCards] = []
## The stand-ins the field places made and have not freed (`depth`).
var _stand_ins: Array[StandIn] = []


## The areas held here: FieldPlace's, and the monster's (MonsterPlace). A
## function, not a const: GDScript folds no array concatenation into a
## constant.
static func areas() -> Array[String]:
	var out: Array[String] = []
	out.assign(FieldPlace.AREAS)
	out.append(LogPlace.AREA_MONSTER)
	return out


## The index a place of `area` is held at: the monster is one place
## (-1), whatever zone a flight names.
static func spot_index(area: String, index: int) -> int:
	return -1 if area == LogPlace.AREA_MONSTER else index


## `card_ids` are flying to place `area` / `index` (-1: every place of the
## area): it leaves each out until it lands (`land`). `show_under` (a
## Showcase's play): the place shows the card under it meanwhile, not
## nothing. Nothing for an area not on the field.
func hold(area: String, index: int, card_ids: Array, show_under: bool) -> void:
	if not areas().has(area):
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


## Place `area` / `index`'s top card ({} for none) and the cards under it,
## top first, in the last synced state, and what the top card's badges say.
func note_cards(area: String, index: int, top: Dictionary, under: Array, marks: CardBadges.Marks) -> void:
	var synced := _synced_at(area, index)
	if synced == null:
		synced = SyncedCards.new(area, spot_index(area, index))
		_synced.append(synced)
	synced.note(top, under, marks)


## What card `card_id`'s badges said when it was last place `area` /
## `index`'s top card, kept while it is there or under it; none for a card
## no sync had on top.
func marks_of(area: String, index: int, card_id: String) -> CardBadges.Marks:
	var synced := _synced_at(area, index)
	var marks: CardBadges.Marks = synced.marks.get(card_id) if synced else null
	return marks if marks else CardBadges.Marks.new()


## Place `area` / `index`'s top card in the last synced state (a copy; {}
## for none).
func top_card(area: String, index: int) -> Dictionary:
	var synced := _synced_at(area, index)
	return synced.top.duplicate() if synced else {}


## The card place `area` / `index` shows while a Showcase's play flies onto
## it (`shows_under`): the first one under its top card, in the last synced
## state, that is no such play itself (a copy). {} for none, or while that
## card is in a flight of its own (away for its ability, or moving in): the
## place shows nothing until it lands.
func under_card(area: String, index: int) -> Dictionary:
	var synced := _synced_at(area, index)
	if synced == null:
		return {}
	for card: Dictionary in synced.under:
		var id := str(card.get("id", ""))
		if not shows_under(area, index, id):
			return {} if is_held(area, index, id) else card.duplicate()
	return {}


## Drop every card held and forget every synced card and stand-in (a
## rematch: the board starts empty, whether or not the queue was cleared).
func clear() -> void:
	_synced.clear()
	_stand_ins.clear()
	if _arrivals.is_empty():
		return
	_arrivals.clear()
	changed.emit()


## Stand-in `card` was made at place `area` / `index` (a zone's, a strategy
## zone's, the monster's), `below` stand-ins down (BoardZ.stand_in_z): it counts
## toward `depth` until it is freed or `forget_stand_ins`.
func add_stand_in(area: String, index: int, card: Control, below: int) -> void:
	_stand_ins.append(StandIn.new(area, index, card, below))


## Forget the stand-ins made at place `area` / `index` (its place reset and
## frees them).
func forget_stand_ins(area: String, index: int) -> void:
	_stand_ins = _stand_ins.filter(func(s: StandIn) -> bool: return not s.is_at(area, index))


## How far down a new stand-in at place `area` / `index` is drawn: under
## every stand-in, not freed yet, at the place or over it — its own, and
## those at the whole area (-1); for -1, every place of the area. 1 for
## none: the first stand-in is drawn one under BoardZ.FLIGHT_STAND_IN, so it
## never ties with a landed card parked there (Q321).
func depth(area: String, index: int) -> int:
	var live: Array[StandIn] = []
	var out := 1
	for s in _stand_ins:
		if not s.is_live():
			continue
		live.append(s)
		if s.area == area and (s.index == index or s.index < 0 or index < 0):
			out = maxi(out, s.below + 1)
	_stand_ins = live
	return out


func _synced_at(area: String, index: int) -> SyncedCards:
	var at := spot_index(area, index)
	for synced in _synced:
		if synced.area == area and synced.index == at:
			return synced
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


## A place's synced cards: its top card and the cards under it, top first,
## and what each one's badges said when it was last on top.
class SyncedCards:
	extends RefCounted

	var area: String
	var index: int
	var top: Dictionary
	var under: Array
	var marks: Dictionary[String, CardBadges.Marks] = {}

	func _init(at_area: String, at_index: int) -> void:
		area = at_area
		index = at_index

	func note(on_top: Dictionary, beneath: Array, top_marks: CardBadges.Marks) -> void:
		top = on_top
		under = beneath
		var kept: Dictionary[String, CardBadges.Marks] = {}
		for card: Dictionary in under:
			var id := str(card.get("id", ""))
			if marks.has(id):
				kept[id] = marks[id]
		if not top.is_empty():
			kept[str(top.get("id", ""))] = top_marks
		marks = kept


## A stand-in a field place made: its place, its card (which may be
## freed: read it only through `is_live`) and how far down it is drawn.
class StandIn:
	extends RefCounted

	var area: String
	var index: int
	var card: Control
	var below: int

	func _init(at_area: String, at_index: int, stood: Control, depth_below: int) -> void:
		area = at_area
		index = at_index
		card = stood
		below = depth_below

	## Whether it was made at place `at_area` / `at_index` itself.
	func is_at(at_area: String, at_index: int) -> bool:
		return area == at_area and index == at_index

	## Whether its card is not freed nor queued to be.
	func is_live() -> bool:
		return is_instance_valid(card) and not card.is_queued_for_deletion()
