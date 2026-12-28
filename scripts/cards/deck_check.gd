class_name DeckCheck
extends RefCounted

## The check of one deck before a match starts
## (hunterdurbin/godzilla-sim-issue-tracker#383): is it readable, and is it
## legal in the match's format? The lobbies (LobbyDecks), the dedicated
## server's rooms (GameRoom.set_deck) and a rematch
## (MatchHost.rematch_with_deck) all ask it, so a deck passes everywhere or
## nowhere.
##
## `errors` name cards, so they are for the deck's owner only: another
## player hears `shown_to_others(state)`, and a host's log says no more.

## NONE = no deck yet. NOT_LEGAL: readable, `errors` say what is wrong.
## UNREADABLE: not a decklist at all.
enum State { NONE, LEGAL, NOT_LEGAL, UNREADABLE }

## A deck has at most MAX_ENTRIES entries and MAX_QUANTITY cards (counts of
## either sign added up) per section to be read; past either it is UNREADABLE.
const MAX_ENTRIES := 300
const MAX_QUANTITY := 999

var state: State = State.UNREADABLE
var errors: Array[String] = []
var deck_name: String = ""
## The entries read, {"card_number": String, "quantity": int}; empty when
## UNREADABLE.
var monster: Array = []
var main: Array = []


## Check `payload`, {deck_name, monster, main} as a peer sent it or a
## decklist was loaded, against `format_id` ("" = the deck-building rules
## only: FormatValidator with no format). Takes any value.
static func check(format_id: String, payload: Variant) -> DeckCheck:
	var result := DeckCheck.new()
	if not payload is Dictionary:
		return result
	var sent_name: Variant = payload.get("deck_name", "")
	if sent_name is String:
		result.deck_name = sent_name
	var monster_entries: Variant = _read_entries(payload.get("monster"))
	var main_entries: Variant = _read_entries(payload.get("main"))
	if monster_entries == null or main_entries == null:
		return result
	result.monster = monster_entries
	result.main = main_entries
	result.errors = FormatValidator.validate(format_id, result.monster, result.main)
	result.state = State.LEGAL if result.errors.is_empty() else State.NOT_LEGAL
	return result


## check() of a deck sent as JSON text; anything else is UNREADABLE.
static func from_json(format_id: String, text: String) -> DeckCheck:
	var json := JSON.new()  # its parse() reports no engine error, parse_string does
	return check(format_id, json.data if json.parse(text) == OK else null)


## A deck's state as another player may know it: not which kind of problem.
static func shown_to_others(deck_state: State) -> State:
	return State.NOT_LEGAL if deck_state == State.UNREADABLE else deck_state


func is_legal() -> bool:
	return state == State.LEGAL


## The deck as it is sent: {deck_name, monster, main}.
func to_payload() -> Dictionary:
	return {"deck_name": deck_name, "monster": monster, "main": main}


## The entries of one section with whole-number counts (JSON sends 4 as 4.0),
## or null when it isn't a list of {card_number, quantity} within the limits.
static func _read_entries(section: Variant) -> Variant:
	if not section is Array or section.size() > MAX_ENTRIES:
		return null
	var entries: Array = []
	var cards := 0
	for entry: Variant in section:
		if not entry is Dictionary or not entry.get("card_number") is String:
			return null
		var quantity: Variant = entry.get("quantity")
		if not (quantity is int or quantity is float):
			return null
		# A NaN fails both comparisons.
		if not (quantity >= -MAX_QUANTITY and quantity <= MAX_QUANTITY) or quantity != floorf(quantity):
			return null
		cards += absi(int(quantity))
		if cards > MAX_QUANTITY:
			return null
		entries.append({"card_number": entry["card_number"], "quantity": int(quantity)})
	return entries
