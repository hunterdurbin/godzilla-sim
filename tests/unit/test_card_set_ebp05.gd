extends GdUnitTestSuite

## EBP05 card data (hunterdurbin/godzilla-sim-issue-tracker#53): the cards
## revealed on api.godzillatcg.com load as templates with their printed stats.
## Later reveals append to REVEALED (batch 2,
## hunterdurbin/godzilla-sim-issue-tracker#66; EBP05-018, the last one,
## hunterdurbin/godzilla-sim-issue-tracker#463).

const REVEALED := [
	"EBP05-001", "EBP05-002", "EBP05-003", "EBP05-004", "EBP05-005",
	"EBP05-006", "EBP05-007", "EBP05-008", "EBP05-009", "EBP05-010",
	"EBP05-011", "EBP05-012", "EBP05-013", "EBP05-014", "EBP05-015",
	"EBP05-016", "EBP05-017", "EBP05-018", "EBP05-019", "EBP05-020", "EBP05-021",
	"EBP05-022", "EBP05-023", "EBP05-024", "EBP05-025", "EBP05-026",
	"EBP05-027", "EBP05-028", "EBP05-029", "EBP05-030", "EBP05-031",
	"EBP05-032", "EBP05-033", "EBP05-034", "EBP05-035", "EBP05-036",
	"EBP05-037", "EBP05-038", "EBP05-039", "EBP05-040", "EBP05-041",
	"EBP05-042", "EBP05-043", "EBP05-044", "EBP05-045", "EBP05-046",
	"EBP05-047", "EBP05-048", "EBP05-049", "EBP05-050", "EBP05-051",
	"EBP05-052", "EBP05-053", "EBP05-054", "EBP05-055", "EBP05-056",
	"EBP05-057", "EBP05-058", "EBP05-059", "EBP05-060", "EBP05-061",
	"EBP05-062", "EBP05-063", "EBP05-064", "EBP05-065", "EBP05-066",
	"EBP05-067",
]


func test_set_holds_exactly_the_revealed_cards() -> void:
	var ids: Array[String] = []
	for id: String in CardData.CARD_TEMPLATES:
		if id.begins_with("EBP05-"):
			ids.append(id)
	assert_array(ids).contains_exactly_in_any_order(REVEALED)


func test_monster_stats() -> void:
	var card: Dictionary = CardData.CARD_TEMPLATES["EBP05-005"]
	assert_int(card["card_type"]).is_equal(CardEnums.CardType.MONSTER)
	assert_int(card["rank"]).is_equal(4)
	assert_int(card["threat_level"]).is_equal(35000)
	assert_array(card["colors"]).contains_exactly([CardEnums.CardColor.RED])
	assert_array(card["traits"]).contains_exactly(
		[CardEnums.CardTrait.GODZILLA, CardEnums.CardTrait.MINUS_ZERO])


func test_king_ghidorah_rank_4_stats() -> void:
	var card: Dictionary = CardData.CARD_TEMPLATES["EBP05-018"]
	assert_str(card["name"]).is_equal("King Ghidorah(2026)")
	assert_int(card["card_type"]).is_equal(CardEnums.CardType.MONSTER)
	assert_int(card["rank"]).is_equal(4)
	assert_int(card["threat_level"]).is_equal(37000)
	assert_int(card["invasion_icon"]).is_equal(1)
	assert_array(card["colors"]).contains_exactly([CardEnums.CardColor.GREEN])
	assert_array(card["traits"]).contains_exactly(
		[CardEnums.CardTrait.KING_GHIDORAH, CardEnums.CardTrait.MINUS_ZERO])


func test_battle_stats() -> void:
	var card: Dictionary = CardData.CARD_TEMPLATES["EBP05-049"]
	assert_int(card["card_type"]).is_equal(CardEnums.CardType.BATTLE)
	assert_int(card["rank"]).is_equal(23)
	assert_int(card["counter_power"]).is_equal(7000)
	assert_int(card["invasion_icon"]).is_equal(2)
	assert_array(card["traits"]).contains_exactly(
		[CardEnums.CardTrait.KING_GHIDORAH, CardEnums.CardTrait.TWENTY_THIRD_CENTURY])


func test_strategy_stats() -> void:
	var card: Dictionary = CardData.CARD_TEMPLATES["EBP05-067"]
	assert_int(card["card_type"]).is_equal(CardEnums.CardType.STRATEGY)
	assert_int(card["rank"]).is_equal(8)
	assert_array(card["colors"]).contains_exactly([CardEnums.CardColor.WHITE])
	assert_array(card["traits"]).contains_exactly([CardEnums.CardTrait.MINUS_ZERO])


func test_the_aliens_trap_has_its_official_name_and_no_trait() -> void:
	# The name is not a row below: an apostrophe breaks gdUnit's parameter parser.
	assert_str(CardData.CARD_TEMPLATES["EBP05-065"]["name"]).is_equal("M Space Hunter Nebula Aliens' Trap")
	# The English card list says MINUS ZERO; the printed cards show no trait.
	assert_array(CardData.CARD_TEMPLATES["EBP05-065"]["traits"]).is_empty()


## The official English names (hunterdurbin/godzilla-sim-issue-tracker#462).
func test_official_names(card_id: String, official: String, test_parameters := [
		["EBP05-022", "RESTRICTED ZONE GINZA, TOKYO"],
		["EBP05-023", "Mothra(larva)(1964)"],
		["EBP05-051", "Investigate the Anomaly!"],
		["EBP05-052", "Cocoon Threads Across the Sky"],
		["EBP05-053", "Pulse of Destruction"],
		["EBP05-054", "Gaze of Godzilla"],
		["EBP05-055", "Final Battle"],
		["EBP05-056", "Uranium Heat Beam"],
		["EBP05-059", "Relentless Menace"],
		["EBP05-060", "Bonds of Kinship"],
		["EBP05-061", "King Ghidorah Emerges"],
		["EBP05-067", "Operation Yahata"],
		["EBP01-080", "Godzilla and Little Godzilla on Birth Island"],
	]) -> void:
	assert_str(CardData.CARD_TEMPLATES[card_id]["name"]).is_equal(official)


func test_traitless_strategy_stats() -> void:
	var card: Dictionary = CardData.CARD_TEMPLATES["EBP05-052"]
	assert_int(card["card_type"]).is_equal(CardEnums.CardType.STRATEGY)
	assert_int(card["rank"]).is_equal(4)
	assert_array(card["colors"]).contains_exactly([CardEnums.CardColor.RED])
	assert_array(card["traits"]).is_empty()


func test_little_godzilla_evolves_into_godzilla_jr() -> void:
	var card: Dictionary = CardData.CARD_TEMPLATES["EBP05-033"]
	assert_int(card["evolution_rank"]).is_equal(7)
	assert_int(card["evolution_trait"]).is_equal(CardEnums.CardTrait.GODZILLA_JR)


## Legal in both Rumble formats since 2026-12-30
## (hunterdurbin/godzilla-sim-issue-tracker#466).
func test_ebp05_is_legal_in_rumble() -> void:
	for format_id: String in ["rumble_west", "rumble_east", "unrestricted"]:
		for id: String in REVEALED:
			assert_bool(FormatValidator.is_card_valid_for_format(id, format_id)) \
				.override_failure_message("%s is not legal in %s" % [id, format_id]).is_true()


func test_overlord_cards_carry_the_template_flag() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#54: <Overlord> is a template flag.
	for id: String in REVEALED:
		var expected := id in ["EBP05-005", "EBP05-019"]
		assert_bool(CardUtils.is_overlord(CardData.CARD_TEMPLATES[id])) \
			.override_failure_message("%s overlord flag should be %s" % [id, expected]) \
			.is_equal(expected)


## BULKZILLA takes the commons (C on the official card list; the set has no
## uncommons): hunterdurbin/godzilla-sim-issue-tracker#466.
func test_bulkzilla_takes_ebp05_commons_only() -> void:
	for id: String in ["EBP05-001", "EBP05-020", "EBP05-066"]:
		assert_bool(FormatValidator.is_card_valid_for_format(id, "bulkzilla")).override_failure_message(id).is_true()
	for id: String in ["EBP05-002", "EBP05-003", "EBP05-005"]: # R, SR, GR
		assert_bool(FormatValidator.is_card_valid_for_format(id, "bulkzilla")).override_failure_message(id).is_false()


func test_bulkzilla_lists_only_known_cards() -> void:
	for id: String in BulkzillaCardPool.CARDS + BulkzillaCardPool.STARTER_REPRINTS:
		assert_bool(CardData.CARD_TEMPLATES.has(id)).override_failure_message("unknown id %s" % id).is_true()
