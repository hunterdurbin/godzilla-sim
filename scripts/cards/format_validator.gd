class_name FormatValidator
## Validates decklists against a format's rules (GLOSSARY.md § Format:
## which cards and decks are legal) and exposes the per-format card pool used by the deck builder to show only legal cards.
##
## Each format's `card_pool` dict may contain:
##   include_sets       : Array[String] — whole sets added to the pool
##   include_cards      : Array[String] — specific card IDs added beyond `include_sets`
##   exclude_cards      : Array[String] — ban list; wins over every include above
##   restricted_0       : Array[String] — 0 copies allowed across monster + main
##   restricted_1       : Array[String] — max 1 copy across monster + main
##   choice_restricted  : Array[Array[String]] — pair lists; only one per pair allowed
##
## The restricted/choice lists are keyed by card ID, deliberately, and every
## version of a listed id counts ("+" included; _count_by_base).
## Q664 "Q: If a version of the same card without the (   ), can I put 2 or
## more copies of it in my deck? A: No, you cannot." (EBP01-077); JA
## "Q: （　）の注釈文がないバージョンのカードであれば、デッキに２枚以上入れられますか？
## A: いいえ、入れられません。" The "(   )" is the annotation (reminder) text, not
## the name: a version without it is the same card. So a REPRINT of a
## restricted card (a new number for the same card) must be added BY ID to the
## format's list. Do not key by name: names are not unique (EBP03-016
## "Godzilla(2003)" shares its name with EBP03-017, EBP04-015 and EPR-020, and
## EBP01-079 "Gravity Beam" with EPR-019, all different cards).
## Formats without a `card_pool` (e.g. unrestricted) accept every card except
## the ERRATA_REPLACED_BY ones and run no other per-pool checks — standard
## deck-building rules (DeckValidator) still apply.

const _BULKZILLA_POOL = preload("res://scripts/cards/pools/bulkzilla_card_pool.gd")

const FORMATS: Array[Dictionary] = [
	{
		"id": "rumble_west",
		"label": "STR_FORMAT_RUMBLE_WEST",
		"desc": "STR_FORMAT_RUMBLE_WEST_DESC",
		# West format tracks the Western release. Update `include_sets`
		# below as new sets reach the Western release.
		"card_pool": {
			"include_sets": ["EBP01", "EBP02", "EBP03", "EBP04", "EBP05", "EFC01", "ESD01", "ESD02",
					"ESD03", "ESD04", "ESD05", "EPR", "ESC01"],
			"include_cards": [],
			"exclude_cards": [],
			"restricted_0": ["EBP01-079", "EBP03-016"],
			"restricted_1": ["EBP01-077"],
			"choice_restricted": [["EBP02-003", "EBP03-035"]],
		},
	},
	{
		"id": "rumble_east",
		"label": "STR_FORMAT_RUMBLE_EAST",
		"desc": "STR_FORMAT_RUMBLE_EAST_DESC",
		# East format tracks the latest Japanese release. Contains every
		# currently-implemented set.
		"card_pool": {
			"include_sets": ["EBP01", "EBP02", "EBP03", "EBP04", "EBP05", "EFC01", "ESD01", "ESD02",
					"ESD03", "ESD04", "ESD05", "EPR", "ESC01"],
			"include_cards": [],
			"exclude_cards": [],
			"restricted_0": ["EBP01-079", "EBP03-016"],
			"restricted_1": ["EBP01-077"],
			"choice_restricted": [["EBP02-003", "EBP03-035"]],
		},
	},
	{
		"id": "unrestricted",
		"label": "STR_FORMAT_UNRESTRICTED",
		"desc": "STR_FORMAT_UNRESTRICTED_DESC",
		# No `card_pool` → every implemented card is legal (newly spoiled sets
		# land here first, before joining a Rumble pool) except the
		# ERRATA_REPLACED_BY ones, and no other ban/restricted lists apply.
		# Standard deck-building rules (copy limits, deck size, monster
		# lineup, invade-2 cap) are still enforced.
	},
	{
		"id": "bulkzilla",
		"label": "STR_FORMAT_BULKZILLA",
		"desc": "STR_FORMAT_BULKZILLA_DESC",
		# BULKZILLA: every starter deck card, reprints of booster cards and
		# promos included, plus any common/uncommon booster cards.
		# The individual allow list lives in `scripts/cards/pools/bulkzilla_card_pool.gd`
		# (rarity-annotated for readability) and is spliced in at runtime
		# via `_get_resolved_formats`. Keep this `include_cards` slot empty.
		"card_pool": {
			"include_sets": ["ESD01", "ESD02", "ESD03", "ESD04", "ESD05"],
			"include_cards": [],
			"exclude_cards": [],
			"restricted_0": ["EBP01-079", "EBP03-016"],
			"restricted_1": ["EBP01-077"],
			"choice_restricted": [],
		},
	},
]

## Card numbers an official errata replaced with another number: banned in
## EVERY format, Unrestricted included, ahead of any card pool; the "not
## allowed" error names the number to play instead. Official errata 2026.11.20
## (https://en.godzilla-cardgame.com/errata/982/): ESD01-016/ESD01-016+ are
## recognized as EPR-004/EPR-004+ for deck construction.
const ERRATA_REPLACED_BY: Dictionary = {"ESD01-016": "EPR-004"}

const ERR_RESTRICTED := "STR_VALIDATE_RESTRICTED_FMT"
## Restricted-list pool keys → max copies allowed across monster + main.
const RESTRICTED_LIMITS: Dictionary = {"restricted_0": 0, "restricted_1": 1}
const ERR_CHOICE_RESTRICTED := "STR_VALIDATE_CHOICE_RESTRICTED_FMT"
const ERR_NOT_IN_FORMAT := "STR_VALIDATE_NOT_IN_FORMAT_FMT"
const ERR_BANNED_USE_INSTEAD := "STR_VALIDATE_BANNED_USE_INSTEAD_FMT"


static func normalize_format_id(format_id: String) -> String:
	## Legacy ids from saved settings and server rooms:
	##   "rumble"   (pre East/West split) -> rumble_west (the new default)
	##   "no_rules" (renamed, now enforces deck rules) -> unrestricted
	if format_id == "rumble":
		return "rumble_west"
	if format_id == "no_rules":
		return "unrestricted"
	return format_id


static var _formats_resolved: Array[Dictionary] = []


static func _get_resolved_formats() -> Array[Dictionary]:
	## Returns FORMATS with any dynamic pool data injected. Currently this
	## means splicing BulkzillaCardPool's CARDS and STARTER_REPRINTS into the
	## BULKZILLA entry's `include_cards`. Cached on first access; the data files
	## are loaded at project start so cache invalidation isn't a concern.
	if _formats_resolved.is_empty():
		_formats_resolved = FORMATS.duplicate(true)
		for m in _formats_resolved:
			if m.get("id") == "bulkzilla":
				m.card_pool.include_cards = _BULKZILLA_POOL.CARDS + _BULKZILLA_POOL.STARTER_REPRINTS
	return _formats_resolved


static func get_format(format_id: String) -> Dictionary:
	var lookup := normalize_format_id(format_id)
	for m in _get_resolved_formats():
		if m.id == lookup:
			return m
	return {}


static func get_spoiled_sets(card_ids: Array) -> Array[String]:
	## Set prefixes from `card_ids` that no Rumble format includes yet —
	## newly spoiled sets, playable only in `unrestricted` until released.
	## Non-deck sets (the "RAGE" system cards) are ignored.
	var released: Dictionary = {}
	for m in _get_resolved_formats():
		if str(m.get("id", "")).begins_with("rumble"):
			for s in m.card_pool.get("include_sets", []):
				released[s] = true
	var spoiled: Array[String] = []
	for cid in card_ids:
		var prefix: String = str(cid).split("-")[0]
		if prefix == "RAGE" or released.has(prefix) or prefix in spoiled:
			continue
		spoiled.append(prefix)
	spoiled.sort()
	return spoiled


static func get_format_label(format_id: String) -> String:
	var m := get_format(format_id)
	if m.is_empty():
		return format_id
	return Loc.t(m.label)


static func is_card_valid_for_format(card_number: String, format_id: String) -> bool:
	## Valid-card engine. Priority order (first match wins):
	##   0. ERRATA_REPLACED_BY — banned in every format, even without a pool.
	##   1. `exclude_cards` ban list — wins over everything; lets you drop a
	##      single card without removing the whole set.
	##   2. `include_cards` allow list — adds specific cards even when their
	##      set isn't in `include_sets`.
	##   3. `include_sets` allow list — the card's set prefix must appear.
	## Formats without a `card_pool` entry (e.g. unrestricted) accept every card
	## except the ERRATA_REPLACED_BY ones.
	## `card_number` may include a "+" reprint suffix; we match on the base.
	var base: String = card_number.trim_suffix("+")
	if ERRATA_REPLACED_BY.has(base):
		return false
	var m := get_format(format_id)
	if m.is_empty() or not m.has("card_pool"):
		return true
	var pool: Dictionary = m["card_pool"]
	if base in pool.get("exclude_cards", []):
		return false
	if base in pool.get("include_cards", []):
		return true
	var set_prefix: String = base.split("-")[0]
	return set_prefix in pool.get("include_sets", [])


static func validate(format_id: String, monster_entries: Array, main_entries: Array) -> Array[String]:
	## Returns an array of error strings for the given format. Empty = valid.
	var errors := DeckValidator.validate(monster_entries, main_entries, CardData.printing_for_format(format_id))
	var m := get_format(format_id)
	if not m.is_empty():
		errors.append_array(_validate_pool_restrictions(m, monster_entries, main_entries))
	return errors


static func get_invalid_cards(format_id: String, monster_entries: Array, main_entries: Array) -> Dictionary:
	## Returns card_number -> true for cards with per-card errors in the given format.
	var invalid := DeckValidator.get_invalid_cards(monster_entries, main_entries, CardData.printing_for_format(format_id))
	var m := get_format(format_id)
	if not m.is_empty():
		_flag_pool_invalid(m.get("card_pool", {}), format_id, monster_entries, main_entries, invalid)
	return invalid


## How many copies of `card_id` (any printing) the format lets this deck hold
## across monster + main: {"limit": int, "partner": String}. `partner` is the
## id of the choice-restricted card already in the deck that lowers the limit
## to 0, else "". A card the format does not allow at all
## (is_card_valid_for_format) has limit 0. Reads the same lists validate()
## checks.
static func get_card_limit(format_id: String, card_id: String, monster_entries: Array, main_entries: Array) -> Dictionary:
	var base: String = card_id.trim_suffix("+")
	if not is_card_valid_for_format(card_id, format_id):
		return {"limit": 0, "partner": ""}
	var pool: Dictionary = get_format(format_id).get("card_pool", {})
	var limit := DeckValidator.copy_limit(CardData.CARD_TEMPLATES.get(card_id, {}))
	for key in RESTRICTED_LIMITS:
		if base in pool.get(key, []):
			return {"limit": mini(limit, RESTRICTED_LIMITS[key]), "partner": ""}
	var card_counts: Dictionary = _count_by_base(monster_entries + main_entries)
	for pair in pool.get("choice_restricted", []):
		if base not in pair:
			continue
		var partner: String = pair[1] if pair[0] == base else pair[0]
		if card_counts.get(partner, 0) > 0:
			return {"limit": 0, "partner": partner}
	return {"limit": limit, "partner": ""}


static func _count_by_base(entries: Array) -> Dictionary:
	var counts: Dictionary = {}
	for entry in entries:
		var base: String = entry["card_number"].trim_suffix("+")
		counts[base] = counts.get(base, 0) + entry["quantity"]
	return counts


static func _flag_pool_invalid(pool: Dictionary, format_id: String, monster_entries: Array, main_entries: Array, invalid: Dictionary) -> void:
	var all_entries: Array = monster_entries + main_entries
	var card_counts: Dictionary = _count_by_base(all_entries)

	# Cards not in the format's allow list (out-of-format / banned).
	for entry in all_entries:
		var cn: String = entry["card_number"]
		if not is_card_valid_for_format(cn, format_id):
			invalid[cn] = true

	# Restricted lists: flag every copy if the base id is over its limit.
	for key in RESTRICTED_LIMITS:
		var limit: int = RESTRICTED_LIMITS[key]
		for cn in pool.get(key, []):
			if card_counts.get(cn, 0) > limit:
				for entry in all_entries:
					if entry["card_number"].trim_suffix("+") == cn:
						invalid[entry["card_number"]] = true

	# Choice restricted: flag every copy of both cards when both appear.
	for pair in pool.get("choice_restricted", []):
		if card_counts.get(pair[0], 0) > 0 and card_counts.get(pair[1], 0) > 0:
			for entry in all_entries:
				var base: String = entry["card_number"].trim_suffix("+")
				if base == pair[0] or base == pair[1]:
					invalid[entry["card_number"]] = true


static func _validate_pool_restrictions(format_def: Dictionary, monster_entries: Array, main_entries: Array) -> Array[String]:
	var errors: Array[String] = []
	## The out-of-format check (incl. ERRATA_REPLACED_BY) runs for every format;
	## a format without a `card_pool` has no restricted lists to check.
	var pool: Dictionary = format_def.get("card_pool", {})
	var format_id: String = format_def.get("id", "")
	var format_label: String = Loc.t(format_def.get("label", ""))
	var card_counts: Dictionary = _count_by_base(monster_entries + main_entries)
	var seen_out_of_format: Dictionary = {}

	# Out-of-format check: any entry the pool's allow/exclude rules reject.
	for entry in monster_entries + main_entries:
		var cn: String = entry["card_number"]
		var base: String = cn.trim_suffix("+")
		if seen_out_of_format.has(base):
			continue
		if not is_card_valid_for_format(cn, format_id):
			seen_out_of_format[base] = true
			var card_name := CardNames.of(base)
			var replacement: String = ERRATA_REPLACED_BY.get(base, "")
			if replacement.is_empty():
				errors.append(Loc.t(ERR_NOT_IN_FORMAT) % [card_name, base, format_label])
			else:
				errors.append(Loc.t(ERR_BANNED_USE_INSTEAD) % [card_name, base, format_label, replacement])

	# Restricted lists: max N copies across monster + main decks.
	for key in RESTRICTED_LIMITS:
		var limit: int = RESTRICTED_LIMITS[key]
		for cn in pool.get(key, []):
			if card_counts.get(cn, 0) > limit:
				errors.append(Loc.t(ERR_RESTRICTED) % [cn, limit, card_counts[cn]])

	# Choice restricted: mutually exclusive pairs.
	for pair in pool.get("choice_restricted", []):
		if card_counts.get(pair[0], 0) > 0 and card_counts.get(pair[1], 0) > 0:
			errors.append(Loc.t(ERR_CHOICE_RESTRICTED) % [pair[0], pair[1]])

	return errors
