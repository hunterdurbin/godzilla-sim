class_name BoardLocation
extends RefCounted

## A place on one seat's board (hunterdurbin/godzilla-sim-issue-tracker#238):
##   { "seat": int, "area": "zone"|"monster"|"strategy"|"rage", "index": int }
## index is the 0-based battle zone or strategy slot, -1 for the monster and
## the rage. A plain Dictionary so it survives var_to_bytes, the state delta
## codec and JSON (read() casts the numbers back), made only by the static
## constructors below. NONE ({}) is a card that is not on the board (hand,
## the card itself, unknown).
##
## The modifier sources of ModifierBreakdown entries carry one (`src_loc`),
## and so does every Share of a Total breakdown (TotalBreakdown), so the
## card zoom and the board's chips name the same place.

const AREA_ZONE := "zone"
const AREA_MONSTER := "monster"
const AREA_STRATEGY := "strategy"
const AREA_RAGE := "rage"

const NONE := {}


static func zone(seat: int, index: int) -> Dictionary:
	return {"seat": seat, "area": AREA_ZONE, "index": index}


static func monster(seat: int) -> Dictionary:
	return {"seat": seat, "area": AREA_MONSTER, "index": -1}


static func strategy(seat: int, index: int) -> Dictionary:
	return {"seat": seat, "area": AREA_STRATEGY, "index": index}


static func rage(seat: int) -> Dictionary:
	return {"seat": seat, "area": AREA_RAGE, "index": -1}


static func of_card(state: GameState, seat: int, card: Dictionary) -> Dictionary:
	## Where `seat`'s `card` sits now (CheckTiming.card_location_ref): its
	## zone (a covered card too), the monster or its strategy slot; NONE off
	## the board (hand, discard pile, unknown).
	if card.is_empty() or seat < 0 or seat >= state.players.size():
		return NONE.duplicate()
	var ref := CheckTiming.card_location_ref(state, seat, card)
	match str(ref["kind"]):
		"monster":
			return monster(seat)
		"zone":
			return zone(seat, int(ref["index"]))
		"strategy":
			return strategy(seat, int(ref["index"]))
	return NONE.duplicate()


static func read(value: Variant) -> Dictionary:
	## `value` as a BoardLocation: the numbers back to ints (a JSON path
	## makes them floats). NONE for anything else, including the board-
	## location strings older saved states carry ("z<idx>", "monster",
	## "strategy" — no seat or slot recorded, so not placeable).
	if not value is Dictionary or not (value as Dictionary).has("area"):
		return NONE.duplicate()
	var d: Dictionary = value
	return {"seat": int(d.get("seat", -1)), "area": str(d["area"]), "index": int(d.get("index", -1))}


static func is_on_board(loc: Dictionary) -> bool:
	return loc.has("area")


static func area_of(loc: Dictionary) -> String:
	return str(loc.get("area", ""))


static func index_of(loc: Dictionary) -> int:
	return int(loc.get("index", -1))


static func seat_of(loc: Dictionary) -> int:
	return int(loc.get("seat", -1))


static func same(a: Dictionary, b: Dictionary) -> bool:
	## Whether two locations name the same place (NONE never matches).
	return is_on_board(a) and is_on_board(b) and area_of(a) == area_of(b) \
			and index_of(a) == index_of(b) and seat_of(a) == seat_of(b)
