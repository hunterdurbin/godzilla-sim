class_name CardNames
## The one place that turns a card into the name the UI shows
## (hunterdurbin/godzilla-sim-issue-tracker#320). Display only: names are not
## unique and card rules match the raw `name`, so nothing shown here may be
## sent, saved or compared by a rule. A typed card search and a sort by name
## (`CardSearch`, the deck builder) do compare it: they follow what is shown.
##
## The engine names a card in its own text (location labels, prompts, choice
## options) by its raw English `name`; `in_text` and `in_label` show that
## text with the card's name in the current locale. They need the card's id:
## one English name can have two Japanese ones (Multi-purpose Fighting
## System-3).

const _KEY_FMT := "CARD_%s_NAME"
## The place CheckTiming.card_location_ref puts after the name.
const _PLACE_PATTERN := "^ \\((?:(Monster)|(Discard)|Strategy (\\d+)|Zone (\\d+)(, covered)?)\\)"

static var _place_regex := RegEx.create_from_string(_PLACE_PATTERN)


## `card_id`'s name (a card number or an instance id) in the current locale;
## its English name where the locale has none. A card `cards.csv` lacks
## shows `fallback`, else its name in CardData, else its number.
static func of(card_id: String, fallback: String = "") -> String:
	var number := _number(card_id)
	var key := _KEY_FMT % number
	var translated := Loc.t(key)
	if translated != key:
		return translated
	if not fallback.is_empty():
		return fallback
	var english := _english(number)
	return english if not english.is_empty() else number


## Engine text naming the card `card_id` ("" for none), with its name in the
## current locale. Text that does not name it is returned unchanged.
static func in_text(text: String, card_id: String) -> String:
	var english := _english(_number(card_id))
	return text if english.is_empty() else text.replace(english, of(card_id))


## An engine label of the card `card_id`: "<name> (<place>)"
## (CheckTiming.card_location_label) with the name and the place in the
## current locale and what follows kept; any other text as `in_text`.
static func in_label(label: String, card_id: String) -> String:
	var english := _english(_number(card_id))
	if english.is_empty() or not label.begins_with(english):
		return in_text(label, card_id)
	var rest := label.substr(english.length())
	var place := _place_regex.search(rest)
	if place != null:
		rest = " (%s)%s" % [_place_text(place), rest.substr(place.get_end())]
	return of(card_id) + rest


## "EBP01-050_0_1" -> "EBP01-050".
static func _number(card_id: String) -> String:
	return card_id.get_slice("_", 0)


static func _place_text(place: RegExMatch) -> String:
	if not place.get_string(1).is_empty():
		return Loc.t("STR_TYPE_MONSTER")
	if not place.get_string(2).is_empty():
		return Loc.t("STR_PB_DISCARD")
	if not place.get_string(3).is_empty():
		return Loc.t("STR_GB_PLACE_STRATEGY_FMT").replace("{N}", place.get_string(3))
	var key := "STR_ZOOM_MOD_ZONE_FMT" if place.get_string(5).is_empty() else "STR_GB_PLACE_ZONE_COVERED_FMT"
	return Loc.t(key).replace("{N}", place.get_string(4))


## The raw `name` the engine writes for card number `number`; "" for a card
## CardData lacks.
static func _english(number: String) -> String:
	if number.is_empty():
		return ""
	var card_data: Node = Engine.get_main_loop().root.get_node_or_null("CardData")
	return str(card_data.get_card_by_id(number).get("name", "")) if card_data else ""
