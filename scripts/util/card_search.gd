class_name CardSearch
extends RefCounted

## The card search: the deck builder's pool filter and the F4 board editor's
## pool both parse and match through here.
##
## Grammar: comma-separated criteria, ANDed. Each criterion is either a
## numeric compare `[field][op][int]` (op ∈ >=, <=, !=, ==, =, >, <; field
## aliases below; no field = any numeric field) or a fuzzy substring match
## over the name and the card text, each in English and in the shown language /
## id / traits (with their search aliases) / common_names. A leading `!`
## negates the criterion. Both sides are compared as SearchText.fold gives
## them, so all of it may be typed in full-width characters too. A keyword and
## its number find each other with or without a space between them in the
## English text: "burst 1" and "burst1" both find <Burst 1> and <Burst1>.

const _FIELD_ALIASES := {
	"c": "cp", "cp": "cp", "counter": "cp", "power": "cp", "counterpower": "cp",
	"t": "threat", "threat": "threat", "level": "threat", "threatlevel": "threat",
	"r": "rank", "rank": "rank",
}

const _NUMERIC_FIELDS := ["cp", "threat", "rank"]

const _TEXT_KEY_FMT := "CARD_%s_DESC"

## Card text -> what the search compares, kept because folding every Japanese
## text again would about double a pass over all cards. Keyed by the text
## itself, so a language change needs no reset.
static var _folded_texts: Dictionary[String, String] = {}

static var _keyword_space := RegEx.create_from_string("\\b(burst|evolution|awakening|step) (?=\\d)")


static func parse(raw: String) -> Array:
	var criteria: Array = []
	for chunk in SearchText.fold(raw).split(","):
		var token: String = chunk.strip_edges()
		if token.is_empty():
			continue
		var negate: bool = token.begins_with("!")
		if negate:
			token = token.substr(1).strip_edges()
			if token.is_empty():
				continue
		var compare := _try_parse_compare(token)
		var entry: Dictionary
		if not compare.is_empty():
			entry = compare
		else:
			entry = {"type": "fuzzy", "needle": token, "keyworded": _join_keyword_numbers(token),
					"unmarked": _without_marks(token)}
		entry["negate"] = negate
		criteria.append(entry)
	return criteria


## True when `card` meets every parsed criterion. `printing` picks which
## printing's traits are searched (CardData.printing_for_format).
static func matches(card: Dictionary, criteria: Array, printing := "en") -> bool:
	for criterion in criteria:
		var matched: bool = _evaluate(card, criterion, printing)
		if criterion.get("negate", false):
			matched = not matched
		if not matched:
			return false
	return true


static func _try_parse_compare(token: String) -> Dictionary:
	var ops := [">=", "<=", "!=", "==", "=", ">", "<"]
	var op_str := ""
	var op_pos := -1
	for op in ops:
		var p := token.find(op)
		if p >= 0:
			op_str = op
			op_pos = p
			break
	if op_pos < 0:
		return {}
	var lhs := token.substr(0, op_pos).strip_edges().replace(" ", "").replace("_", "")
	var rhs := token.substr(op_pos + op_str.length()).strip_edges()
	if not rhs.is_valid_int():
		return {}
	var field := "any"
	if not lhs.is_empty():
		if not _FIELD_ALIASES.has(lhs):
			return {}
		field = _FIELD_ALIASES[lhs]
	if op_str == "==":
		op_str = "="
	return {"type": "compare", "field": field, "op": op_str, "value": rhs.to_int()}


static func _evaluate(card: Dictionary, criterion: Dictionary, printing: String) -> bool:
	match str(criterion.get("type", "")):
		"compare":
			var field: String = criterion.get("field", "any")
			var op: String = criterion.get("op", "=")
			var value: int = criterion.get("value", 0)
			if field == "any":
				for f: String in _NUMERIC_FIELDS:
					if _card_has_field(card, f) and _compare_int(_card_field(card, f), op, value):
						return true
				return false
			if not _card_has_field(card, field):
				return false
			return _compare_int(_card_field(card, field), op, value)
		"fuzzy":
			return _matches_fuzzy(card, criterion, printing)
	return false


static func _card_has_field(card: Dictionary, field: String) -> bool:
	match field:
		"cp": return card.has("counter_power")
		"threat": return card.has("threat_level")
		"rank": return card.has("rank")
	return false


static func _card_field(card: Dictionary, field: String) -> int:
	match field:
		"cp": return card.get("counter_power", 0)
		"threat": return card.get("threat_level", 0)
		"rank": return card.get("rank", 0)
	return 0


static func _compare_int(lhs: int, op: String, rhs: int) -> bool:
	match op:
		">": return lhs > rhs
		"<": return lhs < rhs
		">=": return lhs >= rhs
		"<=": return lhs <= rhs
		"=": return lhs == rhs
		"!=": return lhs != rhs
	return false


## The `criterion`'s "keyworded" is its "needle" as the English card text is
## searched for it, its "unmarked" as the translated one is; "" (a mark alone)
## finds nothing there.
static func _matches_fuzzy(card: Dictionary, criterion: Dictionary, printing: String) -> bool:
	var needle: String = criterion.get("needle", "")
	var unmarked: String = criterion.get("unmarked", "")
	var id := str(card.get("id", ""))
	var english := str(card.get("name", ""))
	if SearchText.fold(english).contains(needle):
		return true
	if SearchText.fold(CardNames.of(id, english)).contains(needle):
		return true
	if SearchText.fold(id).contains(needle):
		return true
	var english_text := str(card.get("description", ""))
	if _english_text(english_text).contains(criterion.get("keyworded", needle)):
		return true
	if not unmarked.is_empty() and _translated_text(id, english_text).contains(unmarked):
		return true
	for t in CardData.get_printed_field(card, "traits", printing, []):
		if SearchText.fold(CardEnums.trait_to_string(t)).contains(needle):
			return true
		for alias in CardEnums.trait_search_aliases(t):
			if String(alias).contains(needle):
				return true
	for cn in card.get("common_names", []):
		if SearchText.fold(String(cn)).contains(needle):
			return true
	return false


## Card `id`'s text in the shown language as the search compares it
## (_without_marks). "" where that text is `english` or there is none.
static func _translated_text(id: String, english: String) -> String:
	var key := _TEXT_KEY_FMT % id
	var text := Loc.t(key)
	if text == key or text == english:
		return ""
	if not _folded_texts.has(text):
		_folded_texts[text] = _without_marks(SearchText.fold(text))
	return _folded_texts[text]


static func _english_text(english: String) -> String:
	if not _folded_texts.has(english):
		_folded_texts[english] = _join_keyword_numbers(SearchText.fold(english))
	return _folded_texts[english]


## Folded `text` with each keyword and its number written together
## ("burst 1" -> "burst1"): the cards print both ways.
static func _join_keyword_numbers(text: String) -> String:
	return _keyword_space.sub(text, "$1", true)


## `text` without the angle brackets `cards.csv` puts around a keyword. The
## printed card has none and the game's prompts do, so in the translated text
## 破壊する, <破壊> and <破壊>する all find <破壊>する.
static func _without_marks(text: String) -> String:
	return text.replace("<", "").replace(">", "")
