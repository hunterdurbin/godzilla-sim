extends GdUnitTestSuite

## Each player reads a prompt in their own language, whichever language the
## host plays in (hunterdurbin/godzilla-sim-issue-tracker#403): the engine
## writes prompt texts (PromptText), the wire carries them as they are, and
## the reader's screen puts them into words.

const Real := preload("res://tests/fixtures/real_cards.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const SEAT := 1
const OTHER := {"en": "ja", "ja": "en"}
const RODAN := "EBP01-059_1_2"

## Per kind: what the engine asks ({fact: value}) and what the player reads.
const ROWS := {
	&"choice": {
		"facts": {&"options": ["STR_EFF_BTN_YES", 'STR_EFF_ZONE_OPTION_FMT[3,{"card":"EBP01-059"}]'],
				&"prompt": "STR_EFF_CHOOSE_EVOLVE_ZONE", &"card_ids": ["", "EBP01-059"], &"source_refs": [],
				&"named_ids": []},
		"en": ["Choose which zone to evolve next:", "Yes", "Zone 3: Fire Rodan"],
		"ja": ["次に進化させるエリアを選ぶ:", "はい", "エリア 3: ファイヤーラドン"],
	},
	&"zone_target": {
		"facts": {&"target_player_id": 0, &"valid_zones": [2, 4],
				&"prompt": 'STR_EFF_WITH_ZONES_FMT["STR_EFF_PLAY_ZONES_FMT[{\\"card\\":\\"EBP01-059\\"}]","STR_EFF_AVAILABLE_ZONES_FMT[\\"3, 5\\"]"]',
				&"allow_skip": true, &"card_id": "EBP01-059", &"source_id": ""},
		"en": ["Play Fire Rodan — choose a zone: (available: 3, 5)"],
		"ja": ["ファイヤーラドンを置く — エリアを選ぶ: （空き: 3, 5）"],
	},
	&"deck_search": {
		"facts": {&"matching": [], &"all_cards": [], &"prompt": "STR_EFF_SEARCH_EVOLVE_FMT[4]", &"allow_skip": true,
				&"decline": PlayerInput.SearchDecline.NONE},
		"en": ["Search for a rank 4 or lower battle card to evolve into:"],
		"ja": ["進化先の等級4以下の交戦カードを探す:"],
	},
	&"monster_rankup": {
		"facts": {&"monsters": [], &"valid_indices": [], &"prompt": "STR_AH_CHOOSE_RANKUP_FMT[2]"},
		"en": ["Choose a Rank 2 monster to rank up to."],
		"ja": ["等級2の怪獣を選んで等級アップ。"],
	},
}


## The host, playing in `language`. What it sends goes straight to the
## client, which plays in the other one.
class HostSync extends MultiplayerSync:
	var client: MultiplayerSync
	var language := ""

	func send_to_seat(_seat: int, rpc_method: Callable, args: Array = []) -> void:
		TranslationServer.set_locale(OTHER[language])
		client.callv(rpc_method.get_method(), args)
		TranslationServer.set_locale(language)


## Shows each prompt with the board's own asks and router; `read` is what
## its player reads.
class ReadingPort extends ClientBoard:
	var read: Array[String] = []
	var router: EffectUIRouter

	func show_choice(options: Array[String], prompt: String, card_ids: Array[String], source_refs: Array[Dictionary],
			named_ids: Array[String]) -> void:
		ChoiceAsk.new(SEAT, options, prompt, card_ids, source_refs, named_ids).render(_context())

	func show_zone_target(_target_player_id: int, _valid_zones: Array[int], prompt: String, _allow_skip: bool,
			card_id: String, source_id: String) -> void:
		AskPrompt.new(prompt, source_id, card_id).render(_context())

	func show_deck_search(matching: Array[Dictionary], all_cards: Array[Dictionary], prompt: String, allow_skip: bool,
			decline: PlayerInput.SearchDecline) -> void:
		router.show_deck_search(matching, all_cards, prompt, allow_skip, decline)

	func show_monster_rankup(monsters: Array[Dictionary], valid_indices: Array[int], prompt: String) -> void:
		router.show_monster_rankup(monsters, valid_indices, prompt)

	func _context() -> ReadingContext:
		var context := ReadingContext.new()
		context.read = read
		return context


class ReadingContext extends AskContext:
	var read: Array[String]

	func _init() -> void:
		super(null)

	func allows(_probe: BoardIntent) -> bool:
		return true

	func disable_actions() -> void:
		pass

	func show_prompt_row(text: String) -> void:
		read.append(text)

	func show_previews(_source_id: String, _placed_id: String) -> void:
		pass

	func show_choice_panel(options: Array[String], prompt: String, _card_ids: Array[String],
			_source_refs: Array) -> void:
		read.append(prompt)
		read.append_array(options)

	func offer_choice_options(_offered: Array[int]) -> void:
		pass


var _saved_locale := ""


func before_test() -> void:
	_saved_locale = TranslationServer.get_locale()


func after_test() -> void:
	TranslationServer.set_locale(_saved_locale)


func _make_port() -> ReadingPort:
	var port := ReadingPort.new()
	port.router = auto_free(EffectUIRouter.new())
	port.router.play_cue = func() -> void: pass
	port.router.register_handler("deck_search", func(_matching: Array, _all: Array, prompt: String, _skip: bool,
			_decline: int, _answer: Callable) -> void: port.read.append(prompt))
	port.router.register_handler("monster_rankup", func(_monsters: Array, _valid: Array, prompt: String,
			_answer: Callable) -> void: port.read.append(prompt))
	port.router.register_handler("cards_revealed", func(_cards: Array, title: String, _answer: Callable) -> void:
		port.read.append(title))
	return port


func test_a_client_reads_each_prompt_in_its_own_language() -> void:
	for host_language: String in OTHER:
		for kind: StringName in ROWS:
			TranslationServer.set_locale(host_language)
			var host: HostSync = auto_free(HostSync.new())
			var port := _make_port()
			host.language = host_language
			host.client = auto_free(MultiplayerSync.new())
			host.client.client_board = port
			host.prompts.open(kind, SEAT, ROWS[kind]["facts"])
			var reader: String = OTHER[host_language]
			assert_array(port.read).override_failure_message("%s, host in %s, client in %s: read %s"
					% [kind, host_language, reader, port.read]).is_equal(ROWS[kind][reader])


func test_a_revealed_cards_title_reads_in_the_viewers_language() -> void:
	var title := PromptText.of("STR_EFF_EBP02_046_TITLE_FMT", [PromptText.card({"id": RODAN})])
	for language: String in OTHER:
		TranslationServer.set_locale(language)
		var port := _make_port()
		port.router.show_cards_revealed([], title)
		assert_array(port.read).is_equal([{"en": "Cards placed under Fire Rodan",
				"ja": "ファイヤーラドンの下に置かれたカード"}[language]])


## What the engine asks does not depend on the host's language: an evolve
## order, a zone to play a card into, the order of two abilities.
func test_the_engine_asks_the_same_in_every_language() -> void:
	var asked := {}
	for language: String in OTHER:
		TranslationServer.set_locale(language)
		var input := ScriptedPlayerInput.new()
		var state := States.make_state({"p0": {"zone_cards": {1: Cards.battle(1), 2: Cards.battle(1)}}})
		var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
		await handler.mover.evolve_zones_in_order(0, [1, 2] as Array[int])
		await handler.play_from_discard(0, Real.instance("EBP01-059"))
		for id: String in ["EBP01-024", "EBP01-013"]:
			handler.dispatcher.trigger_enter(0, Real.instance(id))
		await handler.check_timing.resolve()
		asked[language] = input.calls.map(func(ask: Dictionary) -> Array:
			return [ask["kind"], ask.get("prompt", ask.get("title", "")), ask.get("options", [])])
	assert_int(asked["en"].size()).is_greater(2)
	assert_array(asked["ja"]).is_equal(asked["en"])
	for ask: Array in asked["en"]:
		assert_str(ask[1]).starts_with("STR_")
