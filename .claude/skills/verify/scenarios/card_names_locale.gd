extends RefCounted
## Card names in the UI's language (hunterdurbin/godzilla-sim-issue-tracker#320).
## Abilities of a monster, a zone, a covered, a strategy and a discarded card
## stand by together: the pending-effects panel and the order prompt's
## buttons, then the zone prompt of a play from the discard pile, the evolve
## order prompt and its deck search under the ability banner. Run it with
## SCENARIO_LOCALE=ja and =en. Read the RESULT line: every name found, on
## every surface.
## Run: SCENARIO_LOCALE=ja .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/card_names_locale.gd <shots_dir>

const ZONE_CARD := "EBP01-044" # evolves, zone 5
const COVERED_CARD := "EBP01-050" # under TOP_CARD, zone 3
const TOP_CARD := "EBP01-048" # evolves, zone 3
const STRATEGY_CARD := "EBP01-061"
const DISCARDED_CARD := "EBP01-059"

var _v: Node
var _missing: PackedStringArray = []


func run(v: Node) -> void:
	_v = v
	var locale := TranslationServer.get_locale().left(2)
	var p0: PlayerState = v.gs.players[0]
	var zone_card: Dictionary = v.ed.mint_card(ZONE_CARD)
	var covered: Dictionary = v.ed.mint_card(COVERED_CARD)
	var strategy: Dictionary = v.ed.mint_card(STRATEGY_CARD)
	var discarded: Dictionary = v.ed.mint_card(DISCARDED_CARD)
	v.ed.add_to_zone(0, 4, zone_card, true)
	v.ed.add_to_zone(0, 2, covered, true)
	v.ed.add_to_zone(0, 2, v.ed.mint_card(TOP_CARD), true)
	v.ed.set_strategy(0, 0, strategy)
	v.ed.add_to_discard(0, discarded)
	v.ed.add_to_deck(0, v.ed.mint_card(COVERED_CARD), 0)
	await v.wait(0.5)

	var idle := func() -> void: pass
	var play := func() -> void:
		await v.h.play_from_discard_or_skip(0, discarded, tr("STR_EFF_PLACE_DISCARD_FMT") % discarded["name"])
	var evolve := func() -> void:
		await v.h.evolve_zones_in_order(0, [4, 2] as Array[int])
	v.h.check_timing.submit([
		StandbyEntry.new(0, discarded, play), StandbyEntry.new(0, zone_card, evolve),
		StandbyEntry.new(0, covered, idle), StandbyEntry.new(0, strategy, idle),
		StandbyEntry.new(0, p0.current_monster, idle)])
	v.h.check_timing.resolve() # not awaited: the prompts wait
	await v.wait(1.0)
	_shot(locale + "_1_order_and_pending")
	for id: String in [DISCARDED_CARD, ZONE_CARD, COVERED_CARD, STRATEGY_CARD, p0.current_monster["id"]]:
		_expect(id, _panel_text("ChoicePanel"), "choice buttons")
		_expect(id, _panel_text("EffectStackPanel"), "pending effects")

	_choose(0)
	await v.wait(1.0)
	_shot(locale + "_2_zone_prompt")
	_expect(DISCARDED_CARD, v.board.card_select_prompt.text, "zone prompt")
	v.board.btn_confirm.pressed.emit() # Skip
	await v.wait(1.0)

	_choose(0)
	await v.wait(1.0)
	_shot(locale + "_3_evolve_order")
	_expect(ZONE_CARD, _panel_text("ChoicePanel"), "evolve order")
	_expect(TOP_CARD, _panel_text("ChoicePanel"), "evolve order")
	_choose(0)
	await v.wait(1.0)
	_shot(locale + "_4_evolve_question")
	_expect(ZONE_CARD, _panel_text("ChoicePanel"), "evolve question")
	_choose(0) # Search
	await v.wait(1.0)
	_shot(locale + "_5_search_banner")
	_expect(ZONE_CARD, _text_in(v.board.get_node("ActiveAbilityBanner")), "ability banner")
	for line in v.log_tail(4):
		v.note("log: " + line)
	v.note("RESULT locale=%s %s" % [locale, "names ok" if _missing.is_empty() else "MISSING " + "; ".join(_missing)])


## A shot of this very frame: macOS stops drawing a covered window.
func _shot(label: String) -> void:
	RenderingServer.force_draw()
	_v.shot(label)


func _expect(card_id: String, text: String, where: String) -> void:
	var number: String = card_id.get_slice("_", 0)
	var shown := String(TranslationServer.translate("CARD_%s_NAME" % number))
	if not text.contains(shown):
		_missing.append("%s in %s" % [shown, where])


func _choose(index: int) -> void:
	var panel: ChoicePanel = _v.board.choice_panel
	if panel.control() == null:
		_missing.append("choice panel")
		return
	panel.buttons[index].pressed.emit()


## The text of the panel `panel_name` ("" when it is not up).
func _panel_text(panel_name: String) -> String:
	var node: Node = _v.board.effect_stack._panel if panel_name == "EffectStackPanel" \
			else _v.board.find_child(panel_name, true, false)
	return _text_in(node)


func _text_in(node: Node) -> String:
	if node == null:
		return ""
	var texts: PackedStringArray = []
	for child in node.find_children("*", "", true, false):
		if (child is Label or child is Button) and child.is_visible_in_tree():
			texts.append(child.text)
	return "\n".join(texts)
