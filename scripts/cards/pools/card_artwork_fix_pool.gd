class_name CardArtworkFixPool
extends RefCounted

## Card IDs whose cached artwork must be invalidated on the first launch
## after a release. ArtworkDownloader.apply_fix_pool() deletes the stale
## local files so start_download() re-fetches the corrected version.
##
## Add a new entry per release that ships translation/art corrections.
## Keys are arbitrary stable strings — once shipped, do NOT rename them
## (existing clients track which keys they've already applied).
##
## Entry shape:
##   "<key>": {
##       "description": String,         # for logs / human reference
##       "card_ids": Array[String],     # card numbers like "EBP04-021"
##       "locales": Array[String],      # optional; defaults to DEFAULT_LOCALES
##                                      # (["en"]). Set explicitly to ["en", "ja"]
##                                      # etc. when the corrected art was
##                                      # republished for multiple language packs.
##   }
##
## Convention for keys: "<version>_<short-summary>"

const DEFAULT_LOCALES: Array[String] = ["en"]


const ENTRIES := {
	"v0.1.12-unstable.2_ebp04_translation_fixes": {
		"description": "Corrected EBP04-013 / EBP04-021 / EBP04-028 / EBP04-082 effect translations",
		"card_ids": ["EBP04-013", "EBP04-021", "EBP04-028", "EBP04-082"],
		"locales": ["en"],
	},
	"v0.1.12-unstable.3_ebp04_moguera_trait_fix": {
		"description": "Correct EBP04-053 Weapon trait",
		"card_ids": ["EBP04-053"],
		"locales": ["en"],
	},
	"v0.1.12-unstable.5_ebp04_full_en_set": {
		"description": "EBP04 full set republished in English",
		"card_ids": [
			"EBP04-001", "EBP04-002", "EBP04-003", "EBP04-004", "EBP04-005",
			"EBP04-006", "EBP04-007", "EBP04-008", "EBP04-009", "EBP04-010",
			"EBP04-011", "EBP04-012", "EBP04-013", "EBP04-014", "EBP04-015",
			"EBP04-016", "EBP04-017", "EBP04-018", "EBP04-019", "EBP04-020",
			"EBP04-021", "EBP04-022", "EBP04-023", "EBP04-024", "EBP04-025",
			"EBP04-026", "EBP04-027", "EBP04-028", "EBP04-029", "EBP04-030",
			"EBP04-031", "EBP04-032", "EBP04-033", "EBP04-034", "EBP04-035",
			"EBP04-036", "EBP04-037", "EBP04-038", "EBP04-039", "EBP04-040",
			"EBP04-041", "EBP04-042", "EBP04-043", "EBP04-044", "EBP04-045",
			"EBP04-046", "EBP04-047", "EBP04-048", "EBP04-049", "EBP04-050",
			"EBP04-051", "EBP04-052", "EBP04-053", "EBP04-054", "EBP04-055",
			"EBP04-056", "EBP04-057", "EBP04-058", "EBP04-059", "EBP04-060",
			"EBP04-061", "EBP04-062", "EBP04-063", "EBP04-064", "EBP04-065",
			"EBP04-066", "EBP04-067", "EBP04-068", "EBP04-069", "EBP04-070",
			"EBP04-071", "EBP04-072", "EBP04-073", "EBP04-074", "EBP04-075",
			"EBP04-076", "EBP04-077", "EBP04-078", "EBP04-079", "EBP04-080",
			"EBP04-081", "EBP04-082", "EBP04-083", "EBP04-084", "EBP04-085",
			"EBP04-086", "EBP04-087", "EBP04-088", "EBP04-089", "EBP04-T01",
		],
		"locales": ["en"],
	},
	"v0.1.12-unstable.5_ebp04_ja_fix_godzilla_earth": {
		"description": "Fix orientation for EBP04-067",
		"card_ids": ["EBP04-067"],
		"locales": ["ja"]
	},
	"v0.1.12-unstable.15_efc01_overlay_refresh": {
		"description": "EFC01 artwork regenerated with updated overlay",
		"card_ids": [
			"EFC01-001", "EFC01-002", "EFC01-003", "EFC01-004", "EFC01-005",
			"EFC01-006",
		],
		"locales": ["en"],
	},
	"v0.1.12-unstable.16_esd03_minus_zero_overlay": {
		"description": "ESD03 -0.0 trait overlay relabeled MINUS ZERO (visual only)",
		"card_ids": ["ESD03-001", "ESD03-005", "ESD03-007", "ESD03-008"],
		"locales": ["en"],
	},
	"v0.1.12-unstable.17_dominate_keyword": {
		"description": "Official EN keyword <Overwhelm> renamed <Dominate>",
		"card_ids": ["ESD03-006", "ESD03-007", "ESD04-001", "ESD04-004", "ESD05-003"],
		"locales": ["en"],
	},
	"v0.1.12-unstable.17_esd03_05_art_refresh": {
		"description": "ESD03 / ESD04 / ESD05 artwork republished",
		"card_ids": [
			"ESD03-001", "ESD03-002", "ESD03-003", "ESD03-004", "ESD03-005",
			"ESD03-006", "ESD03-007", "ESD03-008",
			"ESD04-001", "ESD04-002", "ESD04-003", "ESD04-004", "ESD04-005",
			"ESD04-006",
			"ESD05-001", "ESD05-002", "ESD05-003", "ESD05-004", "ESD05-005",
		],
		"locales": ["en"],
	},
	"v0.1.12-unstable.17_ebp05_full_en_set": {
		"description": "EBP05 full set republished with the official English names and texts",
		"card_ids": [
			"EBP05-001", "EBP05-002", "EBP05-003", "EBP05-004", "EBP05-005",
			"EBP05-006", "EBP05-007", "EBP05-008", "EBP05-009", "EBP05-010",
			"EBP05-011", "EBP05-012", "EBP05-013", "EBP05-014", "EBP05-015",
			"EBP05-016", "EBP05-017", "EBP05-018", "EBP05-019", "EBP05-020",
			"EBP05-021", "EBP05-022", "EBP05-023", "EBP05-024", "EBP05-025",
			"EBP05-026", "EBP05-027", "EBP05-028", "EBP05-029", "EBP05-030",
			"EBP05-031", "EBP05-032", "EBP05-033", "EBP05-034", "EBP05-035",
			"EBP05-036", "EBP05-037", "EBP05-038", "EBP05-039", "EBP05-040",
			"EBP05-041", "EBP05-042", "EBP05-043", "EBP05-044", "EBP05-045",
			"EBP05-046", "EBP05-047", "EBP05-048", "EBP05-049", "EBP05-050",
			"EBP05-051", "EBP05-052", "EBP05-053", "EBP05-054", "EBP05-055",
			"EBP05-056", "EBP05-057", "EBP05-058", "EBP05-059", "EBP05-060",
			"EBP05-061", "EBP05-062", "EBP05-063", "EBP05-064", "EBP05-065",
			"EBP05-066", "EBP05-067",
		],
		"locales": ["en"],
	},
}


static func all_keys() -> Array[String]:
	var keys: Array[String] = []
	for k in ENTRIES.keys():
		keys.append(k)
	return keys


static func unapplied_entries(applied: Array) -> Array[Dictionary]:
	## Returns one dict per fix-pool entry whose key is NOT in `applied`.
	## Each dict has: { "key": String, "card_ids": Array[String],
	## "locales": Array[String] }. The `locales` field is the entry's
	## explicit value if set, otherwise DEFAULT_LOCALES.
	var out: Array[Dictionary] = []
	for key in ENTRIES.keys():
		if applied.has(key):
			continue
		var entry: Dictionary = ENTRIES[key]
		var card_ids: Array[String] = []
		for c in entry.get("card_ids", []):
			if c is String:
				card_ids.append(c)
		var locales: Array[String] = []
		var raw_locales: Variant = entry.get("locales", null)
		if raw_locales is Array:
			for l in raw_locales:
				if l is String and not (l as String).is_empty():
					locales.append(l)
		if locales.is_empty():
			locales = DEFAULT_LOCALES.duplicate()
		out.append({
			"key": key,
			"card_ids": card_ids,
			"locales": locales,
		})
	return out
