## Deck payloads ({deck_name, monster, main}) as a lobby, a rematch or the
## server's DECK message carries them.

const DecklistManagerScript := preload("res://scripts/cards/decklist_manager.gd")


## A deck legal under the deck-building rules and in Unrestricted (a 50-card
## sim deck).
static func legal(deck_name: String = "Legal") -> Dictionary:
	var data: Dictionary = DecklistManagerScript.parse_decklist_text(
			FileAccess.get_file_as_string("res://tests/sim/decks/blue_mech_03.deck"))
	return {"deck_name": deck_name, "monster": data["monster"], "main": data["main"]}


## legal() short of its last main-deck entry: readable, but not 50 cards.
static func too_small(deck_name: String = "Too small") -> Dictionary:
	var payload := legal(deck_name)
	(payload["main"] as Array).pop_back()
	return payload


## legal() with the quantity of its first main-deck entry replaced.
static func with_quantity(quantity: Variant) -> Dictionary:
	var payload := legal()
	payload["main"][0]["quantity"] = quantity
	return payload


## legal() with one main-deck entry split in two that sum to its count.
static func split(more: int, less: int) -> Dictionary:
	var payload := legal()
	var entry: Dictionary = payload["main"][0]
	entry["quantity"] = more
	(payload["main"] as Array).append({"card_number": entry["card_number"], "quantity": less})
	return payload


## legal() with `section` ("monster" / "main") replaced by `count` entries of
## its first card, `quantity` copies each.
static func with_entries(section: String, count: int, quantity: int) -> Dictionary:
	var payload := legal()
	var id: String = payload[section][0]["card_number"]
	var entries: Array = []
	for i in count:
		entries.append({"card_number": id, "quantity": quantity})
	payload[section] = entries
	return payload


## What the other machine reads: JSON turns every number into a float.
static func over_the_wire(payload: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(payload))
