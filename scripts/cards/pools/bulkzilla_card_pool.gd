class_name BulkzillaCardPool
## Individual commons (C) and uncommons (UC) allowed in the BULKZILLA format,
## in addition to the full starter sets (ESD01 to ESD05) declared in the mode's
## `include_sets`. Rarity is noted as a trailing comment for reference.
## STARTER_REPRINTS: the other cards the starter decks play
## (DecklistManager.default_decklist_texts), allowed whatever their rarity
## (hunterdurbin/godzilla-sim-issue-tracker#466).
##
## Edit this list (add/remove lines) to update the BULKZILLA pool — the
## deck builder picks up changes the next time `_apply_filters` runs.

const CARDS: Array[String] = [
	# EBP01
	"EBP01-001", # UC
	"EBP01-002", # C
	"EBP01-005", # C
	"EBP01-006", # UC
	"EBP01-007", # C
	"EBP01-009", # C
	"EBP01-011", # UC
	"EBP01-012", # C
	"EBP01-013", # UC
	"EBP01-016", # C
	"EBP01-017", # UC
	"EBP01-018", # C
	"EBP01-019", # C
	"EBP01-021", # UC
	"EBP01-023", # UC
	"EBP01-024", # C
	"EBP01-025", # UC
	"EBP01-027", # UC
	"EBP01-028", # UC
	"EBP01-029", # C
	"EBP01-032", # C
	"EBP01-034", # C
	"EBP01-039", # C
	"EBP01-041", # UC
	"EBP01-043", # UC
	"EBP01-044", # C
	"EBP01-045", # C
	"EBP01-046", # C
	"EBP01-047", # C
	"EBP01-048", # UC
	"EBP01-049", # C
	"EBP01-050", # UC
	"EBP01-051", # UC
	"EBP01-052", # UC
	"EBP01-053", # C
	"EBP01-055", # UC
	"EBP01-056", # UC
	"EBP01-059", # UC
	"EBP01-061", # C
	"EBP01-065", # UC
	"EBP01-066", # C
	"EBP01-067", # C
	"EBP01-068", # C
	"EBP01-069", # C
	"EBP01-070", # C
	"EBP01-071", # C
	"EBP01-074", # UC
	"EBP01-076", # C
	"EBP01-079", # C
	"EBP01-080", # C
	# EBP02
	"EBP02-001", # UC
	"EBP02-002", # C
	"EBP02-004", # C
	"EBP02-005", # UC
	"EBP02-008", # C
	"EBP02-010", # C
	"EBP02-011", # C
	"EBP02-013", # C
	"EBP02-014", # UC
	"EBP02-015", # UC
	"EBP02-017", # UC
	"EBP02-019", # C
	"EBP02-021", # C
	"EBP02-022", # UC
	"EBP02-024", # UC
	"EBP02-025", # C
	"EBP02-027", # C
	"EBP02-030", # C
	"EBP02-031", # C
	"EBP02-032", # C
	"EBP02-033", # UC
	"EBP02-034", # UC
	"EBP02-039", # UC
	"EBP02-040", # C
	"EBP02-041", # UC
	"EBP02-042", # C
	"EBP02-043", # C
	"EBP02-045", # C
	"EBP02-046", # C
	"EBP02-047", # UC
	"EBP02-048", # UC
	"EBP02-052", # UC
	"EBP02-053", # C
	"EBP02-055", # C
	"EBP02-058", # C
	"EBP02-059", # UC
	"EBP02-061", # UC
	"EBP02-062", # UC
	"EBP02-063", # C
	"EBP02-064", # C
	"EBP02-066", # UC
	"EBP02-067", # C
	"EBP02-069", # C
	"EBP02-070", # UC
	"EBP02-073", # UC
	"EBP02-074", # C
	"EBP02-075", # C
	"EBP02-076", # C
	"EBP02-077", # UC
	"EBP02-079", # C
	"EBP02-080", # UC
	# EBP03
	"EBP03-001", # UC
	"EBP03-002", # C
	"EBP03-004", # UC
	"EBP03-006", # UC
	"EBP03-007", # C
	"EBP03-010", # C
	"EBP03-014", # UC
	"EBP03-015", # C
	"EBP03-016", # C
	"EBP03-018", # UC
	"EBP03-019", # UC
	"EBP03-020", # C
	"EBP03-022", # UC
	"EBP03-024", # UC
	"EBP03-025", # C
	"EBP03-027", # C
	"EBP03-028", # UC
	"EBP03-030", # C
	"EBP03-031", # C
	"EBP03-032", # UC
	"EBP03-034", # C
	"EBP03-035", # C
	"EBP03-036", # UC
	"EBP03-037", # UC
	"EBP03-040", # C
	"EBP03-042", # C
	"EBP03-043", # UC
	"EBP03-044", # UC
	"EBP03-045", # C
	"EBP03-046", # UC
	"EBP03-047", # UC
	"EBP03-048", # C
	"EBP03-050", # C
	"EBP03-051", # UC
	"EBP03-054", # UC
	"EBP03-055", # C
	"EBP03-056", # C
	"EBP03-058", # C
	"EBP03-059", # UC
	"EBP03-060", # C
	"EBP03-062", # C
	"EBP03-065", # C
	"EBP03-068", # C
	"EBP03-069", # UC
	"EBP03-071", # C
	"EBP03-072", # C
	"EBP03-073", # UC
	"EBP03-074", # C
	"EBP03-077", # C
	"EBP03-078", # C
	"EBP03-079", # UC
	# EBP04
	"EBP04-001", # C
	"EBP04-002", # C
	"EBP04-004", # C
	"EBP04-008", # C
	"EBP04-009", # C
	"EBP04-010", # C
	"EBP04-011", # C
	"EBP04-015", # C
	"EBP04-016", # C
	"EBP04-017", # C
	"EBP04-020", # C
	"EBP04-021", # C
	"EBP04-022", # C
	"EBP04-023", # C
	"EBP04-027", # C
	"EBP04-028", # C
	"EBP04-029", # C
	"EBP04-031", # C
	"EBP04-032", # C
	"EBP04-034", # C
	"EBP04-036", # C
	"EBP04-037", # C
	"EBP04-038", # C
	"EBP04-039", # C
	"EBP04-040", # C
	"EBP04-045", # C
	"EBP04-046", # C
	"EBP04-048", # C
	"EBP04-049", # C
	"EBP04-050", # C
	"EBP04-051", # C
	"EBP04-052", # C
	"EBP04-053", # C
	"EBP04-056", # C
	"EBP04-057", # C
	"EBP04-058", # C
	"EBP04-059", # C
	"EBP04-060", # C
	"EBP04-062", # C
	"EBP04-065", # C
	"EBP04-069", # C
	"EBP04-070", # C
	"EBP04-071", # C
	"EBP04-072", # C
	"EBP04-073", # C
	"EBP04-074", # C
	"EBP04-075", # C
	"EBP04-076", # C
	"EBP04-078", # C
	"EBP04-080", # C
	"EBP04-081", # C
	"EBP04-082", # C
	"EBP04-084", # C
	"EBP04-085", # C
	"EBP04-086", # C
	"EBP04-087", # C
	"EBP04-088", # C
	# EBP05
	"EBP05-001", # C
	"EBP05-006", # C
	"EBP05-007", # C
	"EBP05-008", # C
	"EBP05-011", # C
	"EBP05-013", # C
	"EBP05-015", # C
	"EBP05-017", # C
	"EBP05-020", # C
	"EBP05-021", # C
	"EBP05-022", # C
	"EBP05-023", # C
	"EBP05-026", # C
	"EBP05-027", # C
	"EBP05-028", # C
	"EBP05-029", # C
	"EBP05-031", # C
	"EBP05-032", # C
	"EBP05-034", # C
	"EBP05-035", # C
	"EBP05-038", # C
	"EBP05-041", # C
	"EBP05-042", # C
	"EBP05-044", # C
	"EBP05-045", # C
	"EBP05-046", # C
	"EBP05-049", # C
	"EBP05-051", # C
	"EBP05-052", # C
	"EBP05-056", # C
	"EBP05-057", # C
	"EBP05-058", # C
	"EBP05-059", # C
	"EBP05-061", # C
	"EBP05-063", # C
	"EBP05-066", # C
	# EPR
	"EPR-004", # Recognized as ESD01-016 (errata 2026.11.20: https://en.godzilla-cardgame.com/errata/982/)
	"EPR-005", # Reprinted as common in EBP04
]

const STARTER_REPRINTS: Array[String] = [
	# ESD03
	"EBP01-003",
	"EBP01-030",
	"EBP01-075",
	# ESD04
	"EBP01-054",
	"EBP01-060",
	"EBP01-062",
	"EBP01-064",
	"EBP01-077", # restricted to 1 copy
	"EBP02-037",
	# ESD05
	"EBP02-049",
	"EBP02-065",
	"EBP02-068",
	"EBP02-071",
	"EPR-014",
]
