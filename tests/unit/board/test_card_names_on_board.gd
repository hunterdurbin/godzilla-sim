extends GdUnitTestSuite

## The board's surfaces that show engine text naming a card show the card's
## name in the UI's language (hunterdurbin/godzilla-sim-issue-tracker#320):
## the pending-effects panel, the ability banner, the choice buttons and the
## prompt row. The engine text itself stays as the engine built it.

const ENGLISH := "Mothra(larva)(1992) (Zone 1)"
const JAPANESE := "モスラ幼虫(1992) (エリア1)"
const LARVA := "EBP01-050"

var _saved_locale := ""


class RecordingContext:
	extends AskContext

	var row := ""
	var options: Array[String] = []
	var header := ""

	func _init() -> void:
		super(null)

	func allows(_probe: BoardIntent) -> bool:
		return true

	func disable_actions() -> void:
		pass

	func translate(text: String) -> String:
		return text

	func show_prompt_row(text: String) -> void:
		row = text

	func show_previews(_source_id: String, _placed_id: String) -> void:
		pass

	func show_choice_panel(p_options: Array[String], prompt: String, _card_ids: Array[String],
			_source_refs: Array) -> void:
		options = p_options
		header = prompt

	func offer_choice_options(_offered: Array[int]) -> void:
		pass


func before_test() -> void:
	_saved_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("ja")


func after_test() -> void:
	TranslationServer.set_locale(_saved_locale)


func test_the_pending_effects_panel_names_the_card() -> void:
	assert_str(EffectStackPanel.row_text({"base_id": LARVA, "label": ENGLISH, "status": "pending"})) \
			.is_equal(JAPANESE)
	assert_str(EffectStackPanel.row_text({"base_id": LARVA, "label": ENGLISH, "status": "resolving"})) \
			.is_equal("▶ " + JAPANESE)


func test_the_ability_banner_names_the_card() -> void:
	var banner: ActiveAbilityBanner = auto_free(ActiveAbilityBanner.new())
	add_child(banner)
	banner.show_ability(LARVA, ENGLISH)
	assert_str(banner._label.text).is_equal(JAPANESE)


func test_the_choice_buttons_name_each_options_card() -> void:
	var ctx := RecordingContext.new()
	var ask := ChoiceAsk.new(0, [ENGLISH, "エリア 3: Fire Rodan", "スキップ"], "選ぶ", [LARVA, "EBP01-059", ""])
	ask.render(ctx)
	assert_array(ctx.options).is_equal([JAPANESE, "エリア 3: ファイヤーラドン", "スキップ"])
	assert_array(ask.options).contains([ENGLISH]) # the engine's text


func test_a_choice_header_names_its_cards() -> void:
	var ctx := RecordingContext.new()
	ChoiceAsk.new(0, ["はい", "いいえ"], "Fire RodanをMothra(larva)(1992)の下に置く?", [], [],
			["EBP01-059", LARVA]).render(ctx)
	assert_str(ctx.header).is_equal("ファイヤーラドンをモスラ幼虫(1992)の下に置く?")


func test_a_zone_prompt_names_the_card_being_placed() -> void:
	var ctx := RecordingContext.new()
	AskPrompt.new("Fire Rodanを捨て札から置くエリアを選ぶ:", "", "EBP01-059").render(ctx)
	assert_str(ctx.row).is_equal("ファイヤーラドンを捨て札から置くエリアを選ぶ:")
