extends GdUnitTestSuite

## With the Japanese UI, cards have their official Japanese names
## (`translations/ja_sources/`) wherever a name is shown: choice headers, the
## deck checks, card prompts (hunterdurbin/godzilla-sim-issue-tracker#386).
## The deck text holds card numbers; a name in it is not read.

const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const DecklistManagerScript := preload("res://scripts/cards/decklist_manager.gd")

const FROZEN := "EBP02-012"
const MFS_UNIT := "EBP04-077"
const FREEZING_MASER := "EBP05-057"

## Their official Japanese names hold no Japanese letter.
const LATIN_NAMES: Array[String] = ["EBP02-067", "EBP03-052", "EBP04-053", # M.O.G.E.R.A.
		"EBP05-041", "EBP05-042", "EBP05-048", "EPR-002"]

var _saved_locale := ""


## Notes the cards the header of each choice names, as the prompt goes out.
class NamedIdsInput:
	extends ScriptedPlayerInput

	var handler: EffectHandler
	var named: Array = []

	func choose_option(player_id: int, options: Array[String], prompt: String) -> int:
		named.append(handler.choice_named_ids.duplicate())
		return super(player_id, options, prompt)


func before_test() -> void:
	_saved_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("ja")


func after_test() -> void:
	TranslationServer.set_locale(_saved_locale)


func test_every_card_has_its_japanese_name() -> void:
	var japanese := RegEx.create_from_string("[\\x{3040}-\\x{30FF}\\x{4E00}-\\x{9FFF}]")
	var without: Array[String] = []
	for id: String in CardData.CARD_TEMPLATES:
		if japanese.search(CardNames.of(id)) == null:
			without.append(id)
	assert_array(without).contains_exactly_in_any_order(LATIN_NAMES)


func test_the_newest_sets_names(card_id: String, japanese: String, test_parameters := [
		["EBP05-022", "中央区銀座 立入禁止指定区域"], ["EBP05-048", "？"], ["EBP05-067", "八幡作戦"],
		["EPR-016", "ゼロ式機獣 Gブレイカー"], ["ESD03-008", "人類の罪と罰。"],
		["ESD04-006", "ゴジラVSデストロイア"], ["ESD05-005", "仕組まれた未来"], ["ESD01-016", "放射熱線"], ["RAGE-MARKER", "怒り"]]) -> void:
	assert_str(CardNames.of(card_id)).is_equal(japanese)


func test_the_revenge_prompt_uses_the_official_keyword() -> void:
	assert_str(Loc.t("STR_EFF_EBP05_016_PROMPT")).contains("【%s】" % Loc.t("STR_LOG_ABILITY_REVENGE"))


func test_the_place_prompt_of_super_x3_names_the_card_in_japanese() -> void:
	assert_str(Loc.t("STR_EFF_EBP05_035_PLACE")).contains("「%s」" % CardNames.of(FREEZING_MASER))


func test_the_frozen_godzilla_choice_says_which_cards_it_names() -> void:
	var frozen := Real.instance(FROZEN)
	var strategy := Real.instance("EBP01-061", 1)
	var state := States.make_state({"p0": {"zone_cards": {7: frozen}, "strategy_zones": [strategy]}})
	var input := NamedIdsInput.new()
	input.handler = States.make_session(state, input)["effect_handler"]

	var ctx := EffectContext.new()
	ctx.owner = state.players[0]
	ctx.opponent = state.players[1]
	ctx.card_data = frozen
	ctx.effect_handler = input.handler
	# Not redundant: the card's override is a coroutine.
	@warning_ignore("redundant_await")
	await input.handler.get_effect(frozen).should_intercept_strategy_discard(ctx, strategy)

	assert_array(input.named).is_equal([["EBP01-061", FROZEN]])
	assert_array(input.handler.choice_named_ids).is_empty() # the choice resolved


func test_the_mfs_unit_choice_says_which_card_it_names() -> void:
	var mfs := _first_named("Multi-purpose Fighting System-3")
	var state := States.make_state({"p0": {
		"main_deck": [Real.instance(mfs), Cards.battle(2, 2000, "D1"), Cards.battle(2, 2000, "D2")]}})
	var input := NamedIdsInput.new()
	input.handler = States.make_session(state, input)["effect_handler"]

	input.handler.dispatcher.trigger_enter(0, Real.instance(MFS_UNIT))
	await input.handler.check_timing.resolve()

	assert_array(input.named).is_equal([[mfs]])


func test_deck_errors_and_warnings_name_the_card_in_japanese() -> void:
	# A blue battle card in a red monster deck.
	var monsters := _entries(["ESD03-001", "ESD03-002", "ESD03-003", "ESD03-004"])
	var errors := "\n".join(DeckValidator.validate(monsters, _entries(["EBP05-035"])))
	assert_str(errors).contains("スーパーX3").not_contains("Super X3")
	# Destoroyah after Godzilla: no shared trait.
	var warnings := "\n".join(DeckValidator.warnings(_entries(["ESD03-001", "ESD04-002"]), []))
	assert_str(warnings).contains("デストロイア集合体").not_contains("Destoroyah")


func test_a_format_error_names_the_card_in_japanese() -> void:
	var errors := "\n".join(FormatValidator.validate("bulkzilla", _entries(["EBP05-048"]), []))
	assert_str(errors).contains("？ [EBP05-048]").not_contains("G Ghidorah")


func test_deck_text_is_read_by_card_number_whatever_name_follows(line: String, test_parameters := [
		["4 EBP05-035"], ["4 EBP05-035 Super X3"], ["4 EBP05-035 スーパーX3"], ["4 ebp05-035 冷凍 メーサー"]]) -> void:
	var parsed := DecklistManagerScript.parse_decklist_text("[monster deck]\n1 ESD03-001\n[main deck]\n" + line)
	assert_array(parsed["monster"]).is_equal([{"quantity": 1, "card_number": "ESD03-001"}])
	assert_array(parsed["main"]).is_equal([{"quantity": 4, "card_number": "EBP05-035"}])


func _entries(ids: Array) -> Array:
	return ids.map(func(id: String) -> Dictionary: return {"card_number": id, "quantity": 1})


## The first battle card (EBP04-077 looks for no other) of that raw name.
func _first_named(english: String) -> String:
	for id: String in CardData.CARD_TEMPLATES:
		if CardData.CARD_TEMPLATES[id]["name"] == english \
				and CardUtils.is_battle(CardData.CARD_TEMPLATES[id]):
			return id
	return ""
