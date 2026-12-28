class_name PromptText
## The text of an engine prompt, as the engine writes it and as a player reads
## it (GLOSSARY: Prompt text; hunterdurbin/godzilla-sim-issue-tracker#403).
##
## The engine never writes a finished sentence: the player asked may sit at
## another machine and read another language. It passes a `STR_` key of
## `strings.csv`, alone or packed by `of` with the values its `%s` / `%d` take:
##   STR_EFF_DESTROY_OPP_RANK_LOWER_FMT[6]
##   STR_EFF_PLAY_ZONES_FMT[{"card":"EBP01-050"}]
## That is what a prompt, a choice's options and a reveal's title are in every
## PlayerInput call and on the wire. Compare it with keys, never with
## translated text. The screen that shows it calls `shown`.

## `%s`, `%d` and the literal `%%`: all a prompt's translation may hold.
static var _placeholder := RegEx.create_from_string("%[sd%]")


## `key` with the `values` of its placeholders, in their order. A value is a
## whole number, a String (read by `shown` in turn when it is a prompt text
## itself) or a `card`.
static func of(key: String, values: Array) -> String:
	return key + JSON.stringify(values)


## A card as a value of `of`: the reader sees its name in their language.
static func card(card_data: Dictionary) -> Dictionary:
	return {"card": CardUtils.base_id(card_data)}


## The `STR_` key of a prompt text, without its values.
static func key_of(text: String) -> String:
	return text.get_slice("[", 0)


## `text` in this player's language. Text that is no prompt text, names a key
## this game lacks or brings values that don't fit it is returned as it is:
## it may come from a peer.
static func shown(text: String) -> String:
	if not text.begins_with("STR_"):
		return text
	var packed := text.strip_edges()
	var read: Variant = _read(packed)
	if read == null:
		return text
	return text.replace(packed, read)


## A packed text read; null when it can't be.
static func _read(packed: String) -> Variant:
	var key := key_of(packed)
	var translated := Loc.t(key)
	if translated == key:
		return null
	if key == packed:
		return translated
	var json := JSON.new() # its parse() reports no engine error, parse_string does
	if json.parse(packed.substr(key.length())) != OK or not json.data is Array:
		return null
	return _fill(translated, json.data)


## `translated` with its placeholders filled from `values`; null unless each
## placeholder has a value it can show and none is left over.
static func _fill(translated: String, values: Array) -> Variant:
	var filled := ""
	var from := 0
	var used := 0
	for found in _placeholder.search_all(translated):
		filled += translated.substr(from, found.get_start() - from)
		from = found.get_end()
		if found.get_string() == "%%":
			filled += "%"
			continue
		if used == values.size():
			return null
		var value: Variant = _value_text(values[used])
		if value == null or (found.get_string() == "%d" and not value.is_valid_int()):
			return null
		filled += value
		used += 1
	if used != values.size():
		return null
	return filled + translated.substr(from)


## One value as text; null for one `of` never packs.
static func _value_text(value: Variant) -> Variant:
	if value is String:
		return shown(value)
	if value is float or value is int:
		# JSON has only floats; a NaN or an infinity is no whole number.
		if not is_finite(value) or value != floorf(value):
			return null
		return str(int(value))
	if value is Dictionary and value.get("card") is String:
		return CardNames.of(value["card"])
	return null
