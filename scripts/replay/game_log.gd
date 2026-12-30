class_name GameLog

## Centralized log message constructors and renderer.
##
## Event methods return structured token Dictionaries. Each client renders
## them via `render()` at display time using its own locale, so hosts and
## clients in different locales see the log in their own language.
## `chat_message()` and the `_bold`/`card_link` helpers produce BBCode
## directly (used inside `render()` and by chat).

## Ability resolution entry results (CauseScope.RESULT_*) and their suffixes.
const ABILITY_RESULT_KEYS: Dictionary[String, String] = {
	CauseScope.RESULT_DECLINED: "STR_LOG_ABILITY_DECLINED",
	CauseScope.RESULT_NO_EFFECT: "STR_LOG_ABILITY_NO_EFFECT",
	CauseScope.RESULT_BLOCKED: "STR_LOG_ABILITY_BLOCKED",
}

## An ability resolution entry's `ability` for a card an effect tells to
## evolve (no CardEffect method; CardMover.perform_evolution).
const ABILITY_EVOLUTION := "evolution"

## Ability resolution entry labels by CardEffect method; others read
## STR_LOG_ABILITY_GENERIC. One standby entry that plays several methods
## names them joined by ABILITY_JOIN (a crushed card's crush ability and
## <Revenge>: "on_crush+on_revenge", read "Crush · Revenge").
const ABILITY_LABEL_KEYS: Dictionary[String, String] = {
	"on_enter": "STR_LOG_ABILITY_ENTER",
	"on_when_invading": "STR_LOG_ABILITY_WHEN_INVADING",
	"on_revenge": "STR_LOG_ABILITY_REVENGE",
	"on_burst_discard": "STR_LOG_ABILITY_BURST",
	"on_destroy": "STR_LOG_ABILITY_ON_DESTROY",
	"on_crush": "STR_LOG_ABILITY_CRUSH",
	"on_rage_changed": "STR_LOG_ABILITY_RAGE",
	"on_opponent_rage_changed": "STR_LOG_ABILITY_RAGE",
	"on_rage_reset": "STR_LOG_ABILITY_RAGE_RESET",
	"on_phase_start": "STR_LOG_ABILITY_PHASE_START",
	"on_phase_end": "STR_LOG_ABILITY_PHASE_END",
	"on_leave_play": "STR_LOG_ABILITY_LEAVE_PLAY",
	"on_discard_from_hand": "STR_LOG_ABILITY_DISCARDED",
	ABILITY_EVOLUTION: "STR_LOG_ABILITY_EVOLUTION",
}

const ABILITY_JOIN := "+"
## Condition keyword labels (TriggerEvent.CONDITION_KEYWORDS) on an ability
## resolution entry; {N} is the keyword's value (Awakening's zone).
const KEYWORD_LABEL_KEYS: Dictionary[String, String] = {
	"awakening": "STR_LOG_KEYWORD_AWAKENING_FMT",
	"dominate": "STR_LOG_KEYWORD_DOMINATE",
}
## would_be_destroyed's `by`: what was about to destroy the card (row 28).
const WOULD_BE_DESTROYED := "effect"
const WOULD_BE_CRUSHED := "crush"
const WOULD_BE_OVERLOADED := "overload"
const WOULD_BE_KEYS: Dictionary[String, String] = {
	WOULD_BE_DESTROYED: "STR_LOG_WOULD_BE_DESTROYED_FMT",
	WOULD_BE_CRUSHED: "STR_LOG_WOULD_BE_CRUSHED_FMT",
	WOULD_BE_OVERLOADED: "STR_LOG_WOULD_BE_OVERLOADED_FMT",
}
## A folded monster move's steps, [[from, to], …] (monster_moved; row 24).
const KEY_STEPS := "steps"

static var player_names: Array[String] = ["Player 1", "Player 2"]

## render()'s viewer seat for a log nobody plays in (a Head-to-head replay,
## the server): both players by name.
const NO_VIEWER := -1

## Hidden information (GLOSSARY "Log entry"; hunterdurbin/godzilla-sim-issue-tracker#123
## rows 16–18). A card that moved from one hidden area to another without
## an effect revealing it is only counted, for both seats, its owner
## included. The engine primitive that emits the token decides (CardMover,
## CauseScope.is_public); a card script never does. Single-card tokens
## carry `hidden: true` next to `card_id`; multi-card tokens keep their
## named cards in `card_ids` and the counted ones in `hidden_ids`. The host
## blanks hidden ids before broadcasting (for_broadcast, row 17); its
## replay recorder keeps them, and a replay names them as hidden chips
## (render's `names_hidden`, row 18).
const KEY_HIDDEN := "hidden"
const KEY_HIDDEN_IDS := "hidden_ids"
## A play an effect made (played_strategy): a move, not a player action.
const KEY_BY_EFFECT := "by_effect"
## On a line that says cards went into the deck: the shuffle after it has a
## line of its own (deck_shuffled). Without it (an older replay) the line
## itself says that the deck was shuffled.
const KEY_SHUFFLE_LINE := "shuffle_line"
## The card-link meta prefix GameLogRow draws as a dimmed hidden chip.
const HIDDEN_META_PREFIX := "hidden:"
## What opens an ability resolution entry and, in plain text, a `from`
## caption; the log view shows an icon for each (GameLogRow).
const ABILITY_MARK := "◆ "
const FROM_MARK := "└ "

## continuous_stop lines by GameEvents stop kind.
const STOP_KEYS: Dictionary[String, String] = {
	GameEvents.PASSIVE_DESTROY_PROTECTION: "STR_LOG_STOP_DESTROY_FMT",
	GameEvents.PASSIVE_RAGE_FLOOR: "STR_LOG_STOP_RAGE_FLOOR_FMT",
	GameEvents.PASSIVE_ADVANCE_BLOCK: "STR_LOG_STOP_ADVANCE_FMT",
	GameEvents.PASSIVE_CANNOT_MOVE: "STR_LOG_STOP_MOVE_FMT",
	GameEvents.PASSIVE_STRATEGY_LOCK: "STR_LOG_STOP_STRATEGY_FMT",
	GameEvents.PASSIVE_DISCARD_RETURN_BLOCK: "STR_LOG_STOP_DISCARD_RETURN_FMT",
	GameEvents.PASSIVE_MONSTER_MOVE_BLOCK: "STR_LOG_STOP_MONSTER_MOVE_FMT",
	GameEvents.PASSIVE_INVASION_BLOCK: "STR_LOG_STOP_INVASION_FMT",
	GameEvents.PASSIVE_RAGE_REDUCTION_BLOCK: "STR_LOG_STOP_RAGE_REDUCTION_FMT",
}
## continuous_stop lines that carry KEY_RANK (a per-card lock on one
## original rank), by stop kind; {RANK} is the rank.
const STOP_RANK_KEYS: Dictionary[String, String] = {
	GameEvents.PASSIVE_STRATEGY_LOCK: "STR_LOG_STOP_STRATEGY_RANK_FMT",
}
## A continuous_stop's locked original rank (continuous_stop).
const KEY_RANK := "rank"

## Entry kinds (hunterdurbin/godzilla-sim-issue-tracker#123 row 12): each has an
## icon and accent colour in the game log view.
enum Kind { ACTION, ABILITY, MOVE, DRAW_SEARCH, RAGE, LOOK_REVEAL, RULE_ACTION, TURN_PHASE, SYSTEM, CHAT, SHUFFLE }

## Every token type → its kind. scripts/tools/check_log_kinds.py fails when a
## constructor below returns a type that is missing here. Types not listed
## (a newer build's log) show as SYSTEM.
const KIND_BY_TYPE: Dictionary[String, Kind] = {
	# Player actions (the cause scope's ACTION_OPENERS) and Evolution.
	"player_pass": Kind.ACTION,
	"played_battle": Kind.ACTION,
	"played_strategy": Kind.ACTION,
	"played_monster": Kind.ACTION,
	"burst_played": Kind.ACTION,
	"gained_rage": Kind.ACTION,
	"invaded": Kind.ACTION,
	"invade1_blocked": Kind.ACTION,
	"play_cancelled": Kind.ACTION,
	"evolution": Kind.ACTION,
	"counter_succeeded": Kind.ACTION,
	"counter_failed": Kind.ACTION,
	"counter_immunity": Kind.ACTION,
	"counter_prevented": Kind.ACTION,
	"counter_opponent_chosen": Kind.TURN_PHASE,
	"counter_points_scored": Kind.RULE_ACTION,
	# Abilities and card notes.
	"ability_resolved": Kind.ABILITY,
	"revenge_triggered": Kind.ABILITY, # render-only: older replays
	"awakening_triggered": Kind.ABILITY, # render-only: older replays
	"inherited_life_milestone": Kind.ABILITY,
	"counter_power_increased": Kind.ABILITY,
	"counter_prevention_granted": Kind.ABILITY,
	# Cards and monsters moving.
	"effect_milled_card": Kind.MOVE,
	"effect_milled_cards": Kind.MOVE,
	"effect_destroyed_card": Kind.MOVE,
	"effect_returned_card_to_hand": Kind.MOVE,
	"effect_placed_under_monster": Kind.MOVE,
	"effect_placed_under_strategy": Kind.MOVE,
	"effect_discarded_cards": Kind.MOVE,
	"effect_played_card": Kind.MOVE,
	"effect_put_card_on_top_of_deck": Kind.MOVE,
	"effect_put_card_on_bottom_of_deck": Kind.MOVE,
	"effect_shuffled_discard_into_deck": Kind.MOVE,
	"effect_shuffled_hand_into_deck": Kind.MOVE,
	"effect_shuffled_cards_into_deck": Kind.MOVE,
	"deck_shuffled": Kind.SHUFFLE,
	"monster_moved": Kind.MOVE,
	"monster_deck_played": Kind.MOVE,
	"zone_card_moved": Kind.MOVE,
	"placed_under_zone": Kind.MOVE,
	"strategy_left": Kind.MOVE,
	"crawling_calamity_teleported": Kind.MOVE, # render-only: older replays
	# Draws and searches.
	"cards_drawn": Kind.DRAW_SEARCH,
	"start_phase_draw": Kind.DRAW_SEARCH, # render-only: older replays
	"effect_added_card_to_hand": Kind.DRAW_SEARCH,
	"effect_added_cards_to_hand": Kind.DRAW_SEARCH,
	# Rage.
	"rage_gained": Kind.RAGE,
	"rage_reduced": Kind.RAGE,
	"effect_gained_rage": Kind.RAGE, # render-only: older replays
	"effect_gained_rage_from_mill": Kind.RAGE, # render-only: older replays
	# Looks and reveals.
	"effect_chose_zone": Kind.LOOK_REVEAL,
	# Rule actions and engine notes.
	"battle_card_crushed": Kind.RULE_ACTION,
	"battle_card_overloaded": Kind.RULE_ACTION,
	"would_be_destroyed": Kind.RULE_ACTION,
	"destroy_replacement": Kind.ABILITY,
	"destroy_replaced": Kind.MOVE, # render-only: older replays
	"burst_discarded": Kind.RULE_ACTION,
	"illegal_card_discarded": Kind.RULE_ACTION,
	"continuous_stop": Kind.RULE_ACTION,
	"end_phase_draw_blocked": Kind.RULE_ACTION,
	"crawling_calamity_blocked": Kind.RULE_ACTION, # render-only: older replays
	# Turn and phase.
	"turn_start": Kind.TURN_PHASE,
	"phase_start": Kind.TURN_PHASE,
	"turn_end": Kind.TURN_PHASE,
	# Match and connection notices.
	"game_over": Kind.SYSTEM,
	"coin_flip_won": Kind.SYSTEM,
	"first_player_chose": Kind.SYSTEM,
	"first_player_drawn": Kind.SYSTEM,
	"seed": Kind.SYSTEM,
	"opponent_wants_rematch": Kind.SYSTEM,
	"opponent_disconnected_waiting": Kind.SYSTEM,
	"connection_lost_reconnecting": Kind.SYSTEM,
	"reconnected": Kind.SYSTEM,
	"opponent_reconnected": Kind.SYSTEM,
	"claimed_win_disconnect": Kind.SYSTEM,
	"log_exported": Kind.SYSTEM,
	# Chat (built by LogChat, not a constructor here).
	"chat": Kind.CHAT,
}


static func _icon_locale_dir() -> String:
	## Returns the effect-icon subfolder matching the current locale.
	## Filenames mirror between en/ and ja/ so swapping the directory is enough.
	return "ja" if TranslationServer.get_locale().begins_with("ja") else "en"


static func _icon(size: int, category: String, filename: String) -> String:
	return "[img=%d]res://assets/effects/icons/%s/%s/%s[/img]" % [size, _icon_locale_dir(), category, filename]


## The seat names as `local_id`'s screen shows them, a clash told apart:
## Head-to-head's opponent of the same name reads "<name> (2)" (seat 1 for
## a screen with no seat, NO_VIEWER: a replay or the server); at an All
## Together table every seat but `local_id`'s whose name another seat shares
## reads "<name> (<seat number>)", e.g. "Bot (2)"
## (hunterdurbin/godzilla-sim-issue-tracker#344).
static func disambiguate(names: Array[String], local_id: int) -> Array[String]:
	if names.size() == 2:
		if names[0] != names[1]:
			return names
		var result: Array[String] = names.duplicate()
		var opponent_id := 1 - local_id if local_id >= 0 else 1
		result[opponent_id] = "%s (2)" % result[opponent_id]
		return result
	var told_apart: Array[String] = names.duplicate()
	var clash := false
	for seat in range(names.size()):
		if seat != local_id and names.count(names[seat]) > 1:
			told_apart[seat] = "%s (%d)" % [names[seat], seat + 1]
			clash = true
	return told_apart if clash else names


static func player_name(player_id: int) -> String:
	if player_id >= 0 and player_id < player_names.size():
		return player_names[player_id]
	return "Player %d" % (player_id + 1)


## The kind of a log entry (a token or a legacy String line).
static func kind_of(entry: Variant) -> Kind:
	if typeof(entry) != TYPE_DICTIONARY:
		return Kind.SYSTEM
	var token := entry as Dictionary
	if bool(token.get(KEY_BY_EFFECT, false)):
		return Kind.MOVE
	return KIND_BY_TYPE.get(str(token.get("type", "")), Kind.SYSTEM)


## Whether `player_id` is the viewer (never for NO_VIEWER).
static func is_viewer(player_id: int, viewer_seat: int) -> bool:
	return viewer_seat != NO_VIEWER and player_id == viewer_seat


## Remote text (chat, player names, host or replay strings) as BBCode that
## shows it literally.
## to_plain_text reverses it.
static func escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")


## A player as `viewer_seat` reads them in BBCode: "You" for their own seat.
static func _who(player_id: int, viewer_seat: int) -> String:
	return String(TranslationServer.translate("STR_LOG_YOU")) if is_viewer(player_id, viewer_seat) \
			else escape_bbcode(player_name(player_id))


## A player's possessive as `viewer_seat` reads it, mid-sentence: "your"
## for their own seat, else "<name>'s". Names are never shortened: two
## players must stay distinguishable ("Player 1" / "Player 2").
static func _whose(player_id: int, viewer_seat: int) -> String:
	if is_viewer(player_id, viewer_seat):
		return String(TranslationServer.translate("STR_LOG_YOUR"))
	return String(TranslationServer.translate("STR_LOG_POSSESSIVE_FMT")).replace("{PLAYER}", escape_bbcode(player_name(player_id)))


## "your Zone 3" / "Bob's Zone 3" (`zone_index` 0-based).
static func _zone_of(player_id: int, zone_index: int, viewer_seat: int) -> String:
	return String(TranslationServer.translate("STR_LOG_ZONE_OF_FMT")) \
		.replace("{OWNER}", _whose(player_id, viewer_seat)) \
		.replace("{ZONE}", str(zone_index + 1))


## The effect line's source card, for a line shown outside its ability
## resolution entry only (a token with no `cause`: an older flat replay).
## Nested, the resolution entry above it already names the card
## (hunterdurbin/godzilla-sim-issue-tracker#123 row 7).
static func _source(token: Dictionary, key: String = "source_id") -> String:
	var source_id := str(token.get(key, ""))
	if source_id.is_empty() or token.has(CauseScope.KEY_CAUSE):
		return ""
	return String(TranslationServer.translate("STR_LOG_SOURCE_SUFFIX_FMT")).replace("{CARD}", card_link(source_id))


static func _bold(text: String) -> String:
	return "[b]%s[/b]" % text


static func _strip_card_id(raw_id: String) -> String:
	## Strip deck/copy suffix: "EBP01-001_0_1" -> "EBP01-001"
	var underscore_pos := raw_id.find("_")
	return raw_id.substr(0, underscore_pos) if underscore_pos != -1 else raw_id


## The card number of an instance id: "EBP01-001_0_1" -> "EBP01-001".
static func card_number(raw_id: String) -> String:
	return _strip_card_id(raw_id)


## A card's chip label: its name as the UI shows it (CardNames.of), long
## names shortened. BBCode: an unknown card's number is remote text, escaped.
static func card_label(raw_id: String) -> String:
	var label := CardNames.of(raw_id)
	if label.length() > 18:
		label = label.left(15) + "..."
	return escape_bbcode(label)


## Whether a token's card id may go inside a [url=] tag. No card id has a
## bracket or a quote, and one would end the tag.
static func _is_meta_safe(id: String) -> bool:
	return not (id.contains("[") or id.contains("]") or id.contains("\""))


static func card_link(raw_id: String, meta_prefix: String = "") -> String:
	## Build a BBCode URL link for a card. The meta is the card's instance
	## id, so a chip knows which copy it names (its places, LogLocator;
	## hunterdurbin/godzilla-sim-issue-tracker#131); the label is
	## card_label's. `meta_prefix` HIDDEN_META_PREFIX marks a replay's
	## hidden card. "" for an id that is not _is_meta_safe.
	if _strip_card_id(raw_id).is_empty() or not _is_meta_safe(raw_id):
		return ""
	return "[url=%s%s]‹%s›[/url]" % [meta_prefix, raw_id, card_label(raw_id)]


## A block line's text (hunterdurbin/godzilla-sim-issue-tracker#123 row
## 22): `named_key` with {CARD} the token's blocking card, or `older_key`
## for an older token that carries none.
static func _named_or(named_key: String, older_key: String, token: Dictionary) -> String:
	var card_id := str(token.get("card_id", ""))
	if card_id.is_empty():
		return String(TranslationServer.translate(older_key))
	return String(TranslationServer.translate(named_key)).replace("{CARD}", card_link(card_id))


## `count` cards a log entry only counts ("1 card", "2 cards").
static func hidden_count(count: int) -> String:
	if count == 1:
		return String(TranslationServer.translate("STR_LOG_HIDDEN_CARD_ONE"))
	return String(TranslationServer.translate("STR_LOG_HIDDEN_CARDS_FMT")).replace("{N}", str(count))


## The card a single-card token names under `id_key`: a chip, or — moved
## hidden → hidden (KEY_HIDDEN) — "1 card" live and a hidden chip in a
## replay (`names_hidden`) that still has its id.
static func _card_text(token: Dictionary, id_key: String, names_hidden: bool) -> String:
	var raw_id := str(token.get(id_key, ""))
	if not bool(token.get(KEY_HIDDEN, false)):
		return card_link(raw_id)
	return card_link(raw_id, HIDDEN_META_PREFIX) if names_hidden and hidden_ids_kept(token) else hidden_count(1)


## A multi-card token's cards: its named `card_ids` as chips, then its
## `hidden_ids` as one count live or as hidden chips in a replay.
static func _cards_text(token: Dictionary, names_hidden: bool) -> String:
	var parts: Array[String] = []
	for raw_id: Variant in token.get("card_ids", []):
		parts.append(card_link(str(raw_id)))
	var hidden_ids: Array = token.get(KEY_HIDDEN_IDS, [])
	if names_hidden and hidden_ids_kept(token):
		for raw_id: Variant in hidden_ids:
			parts.append(card_link(str(raw_id), HIDDEN_META_PREFIX))
	elif not hidden_ids.is_empty():
		parts.append(hidden_count(hidden_ids.size()))
	return ", ".join(parts)


## Whether `token` counts a card that moved hidden → hidden (KEY_HIDDEN /
## KEY_HIDDEN_IDS), with or without its id.
static func has_hidden(token: Dictionary) -> bool:
	return bool(token.get(KEY_HIDDEN, false)) or token.has(KEY_HIDDEN_IDS)


## Whether the ids of `token`'s hidden cards are there (the host's own copy
## and its replay recorder's), not blanked by for_broadcast.
static func hidden_ids_kept(token: Dictionary) -> bool:
	if bool(token.get(KEY_HIDDEN, false)) and str(token.get("card_id", "")).is_empty():
		return false
	return not (token.get(KEY_HIDDEN_IDS, []) as Array).has("")


## The copy of `token` the host broadcasts (hunterdurbin/godzilla-sim-issue-tracker#123
## row 17): the ids of hidden cards blanked, their count kept. `token`
## itself (the host's own log and replay recorder) is untouched; a token
## with nothing hidden is returned as is.
static func for_broadcast(token: Dictionary) -> Dictionary:
	if not has_hidden(token):
		return token
	var out := token.duplicate(true)
	if bool(token.get(KEY_HIDDEN, false)):
		out["card_id"] = ""
	if out.has(KEY_HIDDEN_IDS):
		var blanks: Array[String] = []
		blanks.resize((out[KEY_HIDDEN_IDS] as Array).size())
		blanks.fill("")
		out[KEY_HIDDEN_IDS] = blanks
	return out


# --- Token constructors ---------------------------------------------------

static func turn_start(turn_number: int, player_id: int) -> Dictionary:
	return {"type": "turn_start", "turn": turn_number, "player_id": player_id}


static func phase_start(phase: int) -> Dictionary:
	## A phase begins (CardEnums.GamePhase). Always at depth 0.
	return {"type": "phase_start", "phase": phase}


static func turn_end(turn_number: int, player_id: int) -> Dictionary:
	## The turn ends (7.5.5, after its last check timing). Always at depth 0.
	return {"type": "turn_end", "turn": turn_number, "player_id": player_id}


static func ability_resolved(player_id: int, card_id: String, ability: String,
		keywords: Dictionary = {}) -> Dictionary:
	## An ability resolution entry ("◆ A · Enter", GLOSSARY): `ability` is the
	## CardEffect method that resolves ("on_enter", "on_revenge", …; methods
	## joined by ABILITY_JOIN for one entry that plays several). `keywords`
	## are the condition keywords its declaration gated it with
	## (TriggerMatch.keywords: `awakening` N, `dominate` true), shown after the label
	## (hunterdurbin/godzilla-sim-issue-tracker#123 row 25). The cause scope
	## adds `result` ("declined" / "no_effect") when the resolution logged
	## nothing (row 4), or "blocked" for an Evolve that is not allowed.
	var token := {"type": "ability_resolved", "player_id": player_id, "card_id": card_id, "ability": ability}
	for key in TriggerEvent.CONDITION_KEYWORDS:
		if keywords.has(key):
			token[key] = keywords[key]
	return token


static func cards_drawn(player_id: int, count: int) -> Dictionary:
	## A draw: the start phase's (7.2.2), the end phase's (7.5.4) or an
	## effect's. Drawn cards go deck → hand, so they are only counted.
	return {"type": "cards_drawn", "player_id": player_id, "count": count}


static func play_cancelled(player_id: int) -> Dictionary:
	## A Play action called off before anything moved (its optional cost
	## declined). The card went back to the hand unrevealed: not named.
	return {"type": "play_cancelled", "player_id": player_id}


static func player_pass(player_id: int) -> Dictionary:
	return {"type": "player_pass", "player_id": player_id}


static func played_battle(player_id: int, card_id: String, zone: int, has_enter: bool = false) -> Dictionary:
	return {"type": "played_battle", "player_id": player_id, "card_id": card_id, "zone": zone, "has_enter": has_enter}


static func played_strategy(player_id: int, card_id: String, is_base: bool = false,
		by_effect: bool = false) -> Dictionary:
	## `by_effect`: an effect played it, not the Activate action — a move,
	## not a player action (no cause scope of its own, Kind.MOVE).
	var token := {"type": "played_strategy", "player_id": player_id, "card_id": card_id, "is_base": is_base}
	if by_effect:
		token[KEY_BY_EFFECT] = true
	return token


static func gained_rage(player_id: int, rage: int, card_id: String) -> Dictionary:
	return {"type": "gained_rage", "player_id": player_id, "rage": rage, "card_id": card_id}


static func rage_gained(player_id: int, amount: int, total: int, source_card_id: String = "") -> Dictionary:
	## Generic rage gain log emitted by EffectHandler.gain_rage. When source_card_id
	## is non-empty the log shows the source attribution; otherwise it falls back
	## to the player-only format.
	return {"type": "rage_gained", "player_id": player_id, "amount": amount, "total": total, "source_id": source_card_id}


static func rage_reduced(player_id: int, amount: int, total: int) -> Dictionary:
	## A Rage decrease (RageMover): an effect's, or the start phase reset.
	return {"type": "rage_reduced", "player_id": player_id, "amount": amount, "total": total}


static func played_monster(player_id: int, card_id: String, rage: int) -> Dictionary:
	return {"type": "played_monster", "player_id": player_id, "card_id": card_id, "rage": rage}


static func invaded(player_id: int, card_id: String, is_step2: bool = false, cost_milled: bool = false) -> Dictionary:
	## `card_id` is the card the invasion cost sent to the discard pile: the
	## discarded hand card, or with `cost_milled` the deck's top card a
	## replacement cost milled (EBP03-004) — the hand card stays unnamed.
	var token := {"type": "invaded", "player_id": player_id, "card_id": card_id, "is_step2": is_step2}
	if cost_milled:
		token["cost_milled"] = true
	return token


static func game_over(winner_id: int, reason_key: String) -> Dictionary:
	return {"type": "game_over", "winner_id": winner_id, "reason_key": reason_key}


static func burst_played(player_id: int, card_id: String, burst_rank: int, rage: int) -> Dictionary:
	return {"type": "burst_played", "player_id": player_id, "card_id": card_id, "burst_rank": burst_rank, "rage": rage}


static func evolution(player_id: int, zone_idx: int, evo_rank: int, from_id: String, to_id: String, has_enter: bool = false) -> Dictionary:
	return {"type": "evolution", "player_id": player_id, "zone_idx": zone_idx, "evo_rank": evo_rank, "from_id": from_id, "to_id": to_id, "has_enter": has_enter}


static func monster_moved(player_id: int, from_zone: int, to_zone: int, steps: Array = []) -> Dictionary:
	## The monster moved (MonsterMover): a teleport, or an advance or retreat
	## — one step, or several folded into one entry by the cause scope
	## (CauseScope.hold_move; hunterdurbin/godzilla-sim-issue-tracker#123
	## row 24) with every step, [[from, to], …], in `steps`. Zones are 1-8;
	## 9 is past zone 8.
	var token := {"type": "monster_moved", "player_id": player_id, "from_zone": from_zone, "to_zone": to_zone}
	if steps.size() > 1:
		token[KEY_STEPS] = steps
	return token


static func continuous_stop(player_id: int, card_id: String, kind: String, rank: int = 0) -> Dictionary:
	## A continuous effect stopped something: `card_id`'s (master
	## `player_id`) protection, prevention or block, `kind` one of
	## GameEvents.STOP_KINDS (hunterdurbin/godzilla-sim-issue-tracker#123
	## row 22). Logged where the engine applies the stop
	## (CheckTiming.note_passive_stopped), inside the cause it stopped.
	## `rank` > 0: the original rank a per-card lock stopped (EBP05-045's
	## strategy lock; STOP_RANK_KEYS; hunterdurbin/godzilla-sim-issue-tracker#134).
	var token := {"type": "continuous_stop", "player_id": player_id, "card_id": card_id, "kind": kind}
	if rank > 0:
		token[KEY_RANK] = rank
	return token


static func monster_deck_played(player_id: int, card_id: String) -> Dictionary:
	## A monster card played from the monster deck: the counter rank-up
	## (5.15.1.2) or an effect play. The Play action has its own lines.
	return {"type": "monster_deck_played", "player_id": player_id, "card_id": card_id}


static func zone_card_moved(player_id: int, card_id: String, from_zone: int, to_zone: int,
		under: bool = false) -> Dictionary:
	## A battle card moved between zones of its field (a Move): its stack to
	## another zone (`under` false: Overload there, or a swap), or itself to
	## the bottom of another zone's stack (`under`). Zones are 0-based.
	return {"type": "zone_card_moved", "player_id": player_id, "card_id": card_id,
			"from_zone": from_zone, "to_zone": to_zone, "under": under}


static func placed_under_zone(player_id: int, card_id: String, zone_index: int) -> Dictionary:
	## A card placed under the top card of a zone (a public area: named).
	return {"type": "placed_under_zone", "player_id": player_id, "card_id": card_id, "zone_index": zone_index}


static func strategy_left(player_id: int, card_id: String, under_zone: int = -1) -> Dictionary:
	## A strategy card left its strategy zone: to the discard pile (the start
	## phase's 7.2.3, a <Base> destroyed on invasion, an effect), or — a
	## discard interceptor (EBP02-012) — under the card in `under_zone`.
	return {"type": "strategy_left", "player_id": player_id, "card_id": card_id, "under_zone": under_zone}


static func battle_card_overloaded(card_id: String, player_id: int, zone_index: int) -> Dictionary:
	## Rule 11.5: a card played into an occupied zone sent the stack there to
	## the discard pile (its top card is <Destroy>).
	return {"type": "battle_card_overloaded", "card_id": card_id, "player_id": player_id, "zone_index": zone_index}


static func would_be_destroyed(card_id: String, player_id: int, zone_index: int, by: String) -> Dictionary:
	## The battle card in `player_id`'s zone `zone_index` would be destroyed
	## — `by` WOULD_BE_DESTROYED (an effect), WOULD_BE_CRUSHED or
	## WOULD_BE_OVERLOADED — but a replacement effect applies: the parent
	## of the destroy_replacement entry
	## (hunterdurbin/godzilla-sim-issue-tracker#123 row 28).
	return {"type": "would_be_destroyed", "card_id": card_id, "player_id": player_id,
			"zone_index": zone_index, "by": by}


static func destroy_replacement(replacer_id: String, card_id: String, player_id: int,
		zone_index: int) -> Dictionary:
	## `replacer_id`'s <Destroy> replacement effect (on_would_be_destroyed,
	## 10.2.1.3) applied: `card_id` went from `player_id`'s zone
	## `zone_index` to the deck bottom instead and was not destroyed. Under
	## its would_be_destroyed entry (row 28). (Older replays have one
	## destroy_replaced line instead.)
	return {"type": "destroy_replacement", "replacer_id": replacer_id, "card_id": card_id,
			"player_id": player_id, "zone_index": zone_index}


static func burst_discarded(player_id: int, card_id: String) -> Dictionary:
	## Rule 12.5.2: at the beginning of the end phase the Burst card went from
	## the invading monster to the discard pile.
	return {"type": "burst_discarded", "player_id": player_id, "card_id": card_id}


static func counter_power_increased(player_id: int, card_id: String, zone_index: int, amount: int) -> Dictionary:
	## A battle card's counter power went up for the rest of the turn by
	## `amount`: a rule 5.19.1 double (ValueChange, the fixed increase it
	## got) or a lasting modifier (LastingModifier, EBP03-032).
	return {"type": "counter_power_increased", "player_id": player_id, "card_id": card_id,
			"zone_index": zone_index, "amount": amount}


static func counter_prevention_granted(player_id: int, card_id: String, threshold: int) -> Dictionary:
	## A lasting modifier (LastingModifier, EBP04-014): `player_id`'s
	## monster card `card_id` cannot be countered by `threshold` or lower
	## counter power this turn.
	return {"type": "counter_prevention_granted", "player_id": player_id, "card_id": card_id,
			"threshold": threshold}


static func illegal_card_discarded(player_id: int, card_id: String, zone_index: int) -> Dictionary:
	## Rule 11.4: an illegal card on top of a zone went to the discard pile.
	return {"type": "illegal_card_discarded", "player_id": player_id, "card_id": card_id, "zone_index": zone_index}


static func effect_milled_card(player_id: int, effect_source_id: String, milled_id: String) -> Dictionary:
	return {"type": "effect_milled_card", "player_id": player_id, "source_id": effect_source_id, "milled_id": milled_id}


static func effect_milled_cards(player_id: int, effect_source_id: String, milled: Array[Dictionary]) -> Dictionary:
	var milled_ids: Array[String] = []
	for card in milled:
		milled_ids.append(card.get("id", ""))
	return {"type": "effect_milled_cards", "player_id": player_id, "source_id": effect_source_id, "milled_ids": milled_ids}


static func effect_destroyed_card(source_player_id: int, effect_source_id: String, target_player_id: int, zone_index: int, destroyed_id: String) -> Dictionary:
	return {"type": "effect_destroyed_card", "source_player_id": source_player_id, "source_id": effect_source_id, "target_player_id": target_player_id, "zone_index": zone_index, "destroyed_id": destroyed_id}


static func effect_returned_card_to_hand(player_id: int, effect_source_id: String, returned_id: String) -> Dictionary:
	return {"type": "effect_returned_card_to_hand", "player_id": player_id, "source_id": effect_source_id, "returned_id": returned_id}


static func effect_added_card_to_hand(player_id: int, effect_source_id: String, card_id: String,
		hidden: bool = false) -> Dictionary:
	## `hidden`: the card came from a hidden area unrevealed (see KEY_HIDDEN).
	return _with_hidden({"type": "effect_added_card_to_hand", "player_id": player_id, "source_id": effect_source_id,
			"card_id": card_id}, hidden)


static func effect_placed_under_monster(player_id: int, effect_source_id: String, cards: Array[Dictionary]) -> Dictionary:
	var card_ids: Array[String] = []
	for card in cards:
		card_ids.append(card.get("id", ""))
	return {"type": "effect_placed_under_monster", "player_id": player_id, "source_id": effect_source_id, "card_ids": card_ids}


static func effect_placed_under_strategy(player_id: int, effect_source_id: String, strategy_id: String, cards: Array[Dictionary]) -> Dictionary:
	## Battle-card stacks placed under a strategy card (EBP05-058): the top
	## card of each stack.
	var card_ids: Array[String] = []
	for card in cards:
		card_ids.append(card.get("id", ""))
	return {"type": "effect_placed_under_strategy", "player_id": player_id, "source_id": effect_source_id,
		"strategy_id": strategy_id, "card_ids": card_ids}


static func effect_added_cards_to_hand(player_id: int, effect_source_id: String, cards: Array[Dictionary],
		hidden_cards: Array[Dictionary] = []) -> Dictionary:
	## `cards` are named; `hidden_cards` came from a hidden area unrevealed
	## and are only counted (KEY_HIDDEN_IDS).
	var card_ids: Array[String] = []
	for card in cards:
		card_ids.append(card.get("id", ""))
	var token := {"type": "effect_added_cards_to_hand", "player_id": player_id, "source_id": effect_source_id, "card_ids": card_ids}
	if not hidden_cards.is_empty():
		var hidden_ids: Array[String] = []
		for card in hidden_cards:
			hidden_ids.append(card.get("id", ""))
		token[KEY_HIDDEN_IDS] = hidden_ids
	return token


static func effect_discarded_cards(source_player_id: int, effect_source_id: String, player_id: int, cards: Array[Dictionary], from_hand: bool) -> Dictionary:
	## One line for an effect's discard: from the hand (CardMover.discard_from_hand)
	## or of cards already out of their area, e.g. a deck reveal (discard_cards).
	## `source_player_id` controls the effect; `player_id` owns the cards. When
	## they differ (an effect makes the opponent discard) the line names both.
	var card_ids: Array[String] = []
	for card in cards:
		card_ids.append(card.get("id", ""))
	return {"type": "effect_discarded_cards", "source_player_id": source_player_id, "player_id": player_id,
			"source_id": effect_source_id, "card_ids": card_ids, "from_hand": from_hand}


static func effect_played_card(player_id: int, effect_source_id: String, card_id: String, zone: int) -> Dictionary:
	return {"type": "effect_played_card", "player_id": player_id, "source_id": effect_source_id, "card_id": card_id, "zone": zone}


static func effect_chose_zone(player_id: int, effect_source_id: String, zone: int, card_id: String) -> Dictionary:
	return {"type": "effect_chose_zone", "player_id": player_id, "source_id": effect_source_id, "zone": zone, "card_id": card_id}


static func effect_put_card_on_top_of_deck(player_id: int, effect_source_id: String, card_id: String,
		hidden: bool = false) -> Dictionary:
	return _with_hidden({"type": "effect_put_card_on_top_of_deck", "player_id": player_id, "source_id": effect_source_id,
			"card_id": card_id}, hidden)


static func effect_put_card_on_bottom_of_deck(player_id: int, effect_source_id: String, card_id: String,
		hidden: bool = false, origin: Dictionary = {}) -> Dictionary:
	## `origin`: where the card was, when the operation logged another line
	## after it moved (LogPlace.set_origin; LogPlaces).
	var token := _with_hidden({"type": "effect_put_card_on_bottom_of_deck", "player_id": player_id,
			"source_id": effect_source_id, "card_id": card_id}, hidden)
	if not origin.is_empty():
		LogPlace.set_origin(token, "card_id", origin)
	return token


static func _with_hidden(token: Dictionary, hidden: bool) -> Dictionary:
	if hidden:
		token[KEY_HIDDEN] = true
	return token


static func effect_shuffled_discard_into_deck(player_id: int, card_ids: Array) -> Dictionary:
	return {"type": "effect_shuffled_discard_into_deck", "player_id": player_id, "cards": card_ids,
			KEY_SHUFFLE_LINE: true}


## `player_id`'s deck was shuffled (hunterdurbin/godzilla-sim-issue-tracker#428):
## one per shuffle of a match, from ChangeFinish.
static func deck_shuffled(player_id: int) -> Dictionary:
	return {"type": "deck_shuffled", "player_id": player_id}


static func effect_shuffled_cards_into_deck(player_id: int, effect_source_id: String, cards: Array[Dictionary],
		hidden_cards: Array[Dictionary] = []) -> Dictionary:
	## Cards returned to the deck, which is then shuffled (deck_shuffled): `cards` named (revealed
	## or from a public area), `hidden_cards` only counted (KEY_HIDDEN_IDS).
	var card_ids: Array[String] = []
	for card in cards:
		card_ids.append(card.get("id", ""))
	var token := {"type": "effect_shuffled_cards_into_deck", "player_id": player_id, "source_id": effect_source_id,
			"card_ids": card_ids, KEY_SHUFFLE_LINE: true}
	if not hidden_cards.is_empty():
		var hidden_ids: Array[String] = []
		for card in hidden_cards:
			hidden_ids.append(card.get("id", ""))
		token[KEY_HIDDEN_IDS] = hidden_ids
	return token


static func effect_shuffled_hand_into_deck(player_id: int, effect_source_id: String, count: int) -> Dictionary:
	return {"type": "effect_shuffled_hand_into_deck", "player_id": player_id, "source_id": effect_source_id, "count": count,
			KEY_SHUFFLE_LINE: true}


static func battle_card_crushed(card_id: String, player_id: int, zone_index: int) -> Dictionary:
	return {"type": "battle_card_crushed", "card_id": card_id, "player_id": player_id, "zone_index": zone_index}


## `defender_id` >= 0 (All Together only) names the counter opponent
## (AT-5.4.1) on the rendered line; -1 leaves the token as it always was.
static func counter_succeeded(player_id: int, total_cp: int, threat: int, rage_threat: int = 0, effect_threat: int = 0, defender_id: int = -1) -> Dictionary:
	var token := {"type": "counter_succeeded", "player_id": player_id, "total_cp": total_cp, "threat": threat, "threat_rage": rage_threat, "threat_effects": effect_threat}
	return _with_defender(token, defender_id)


static func counter_failed(player_id: int, total_cp: int, threat: int, rage_threat: int = 0, effect_threat: int = 0, defender_id: int = -1) -> Dictionary:
	var token := {"type": "counter_failed", "player_id": player_id, "total_cp": total_cp, "threat": threat, "threat_rage": rage_threat, "threat_effects": effect_threat}
	return _with_defender(token, defender_id)


static func counter_immunity(player_id: int, total_cp: int, threshold: int, defender_id: int = -1) -> Dictionary:
	var token := {"type": "counter_immunity", "player_id": player_id, "total_cp": total_cp, "threshold": threshold}
	return _with_defender(token, defender_id)


static func _with_defender(token: Dictionary, defender_id: int) -> Dictionary:
	if defender_id >= 0:
		token["defender_id"] = defender_id
	return token


## All Together: `player_id`'s counter phase is against `opponent_id`, the
## counter opponent they chose (AT-5.4.1).
static func counter_opponent_chosen(player_id: int, opponent_id: int) -> Dictionary:
	return {"type": "counter_opponent_chosen", "player_id": player_id, "opponent_id": opponent_id}


## All Together: `player_id` scored `points` counter points, `total` now
## (AT-5.4.3).
static func counter_points_scored(player_id: int, points: int, total: int) -> Dictionary:
	return {"type": "counter_points_scored", "player_id": player_id, "points": points, "total": total}


# Engine and card notes. Each renders one fixed STR key; a FMT key's
# arguments are the token's fields.

## An Invade-1 card can't pay the invasion cost: `card_id`'s block
## (EBP04-029; hunterdurbin/godzilla-sim-issue-tracker#123 row 22). Older
## tokens carry no card and render the card-less text.
static func invade1_blocked(card_id: String) -> Dictionary:
	return {"type": "invade1_blocked", "card_id": card_id}


## `card_id`, the opponent's card, prevents the End Phase draw (EBP04-030;
## hunterdurbin/godzilla-sim-issue-tracker#123 row 22). Older tokens carry
## no card and render the card-less text.
static func end_phase_draw_blocked(card_id: String) -> Dictionary:
	return {"type": "end_phase_draw_blocked", "card_id": card_id}


## EBP04-089 (Inherited Life): a rage-card milestone (15, 22 or 30) was reached.
static func inherited_life_milestone(milestone: int) -> Dictionary:
	return {"type": "inherited_life_milestone", "milestone": milestone}


## `player_id`'s monster cannot be countered: `card_id` prevents it — a
## printed passive (EBP04-031/032) or the card whose ability applied a
## lasting modifier (EBP04-014; hunterdurbin/godzilla-sim-issue-tracker#123
## row 22). Older tokens carry no card and render the card-less text.
## `counterer_id` >= 0 (All Together only) names whose counter was prevented
## (`player_id` is the defender, already named).
static func counter_prevented(player_id: int, card_id: String, counterer_id: int = -1) -> Dictionary:
	var token := {"type": "counter_prevented", "player_id": player_id, "card_id": card_id}
	if counterer_id >= 0:
		token["counterer_id"] = counterer_id
	return token


static func _counterer_suffix(token: Dictionary, viewer_seat: int) -> String:
	if int(token.get("counterer_id", -1)) < 0:
		return ""
	return String(TranslationServer.translate("STR_LOG_COUNTER_PREVENTED_VS_SUFFIX_FMT")) \
		.replace("{OPPONENT}", _who(int(token["counterer_id"]), viewer_seat))


static func _vs_key(key: String, token: Dictionary) -> String:
	## The counter line's variant that names the defender (All Together:
	## the token carries `defender_id`), else the head-to-head key.
	return key.replace("_FMT", "_VS_FMT") if int(token.get("defender_id", -1)) >= 0 else key


static func _defender_name(token: Dictionary, viewer_seat: int) -> String:
	return _who(int(token.get("defender_id", 0)), viewer_seat) if int(token.get("defender_id", -1)) >= 0 else ""


static func _threat_breakdown_suffix(token: Dictionary) -> String:
	## Append a "(base X + rage Y + effects Z)" breakdown to counter logs, but only
	## when rage or effects contribute — so the common case (printed threat only)
	## stays uncluttered. int() coercion guards against JSON float round-trip on MP
	## clients. base is derived so it always reconciles with the displayed threat.
	var rage: int = int(token.get("threat_rage", 0))
	var effects: int = int(token.get("threat_effects", 0))
	if rage == 0 and effects == 0:
		return ""
	var base: int = int(token.get("threat", 0)) - rage - effects
	return TranslationServer.translate("STR_LOG_THREAT_BREAKDOWN_FMT") \
		.replace("{BASE}", str(base)) \
		.replace("{RAGE}", str(rage)) \
		.replace("{EFFECTS}", str(effects))


static func coin_flip_won(player_id: int) -> Dictionary:
	return {"type": "coin_flip_won", "player_id": player_id}


## All Together: the seat MatchFactory drew to go first (AT-4.2.1).
static func first_player_drawn(player_id: int) -> Dictionary:
	return {"type": "first_player_drawn", "player_id": player_id}


static func first_player_chose(player_id: int, went_first: bool) -> Dictionary:
	return {"type": "first_player_chose", "player_id": player_id, "went_first": went_first}


static func seed_announce(seed_value: int) -> Dictionary:
	return {"type": "seed", "seed": seed_value}


static func opponent_wants_rematch(new_deck: bool = false) -> Dictionary:
	return {"type": "opponent_wants_rematch", "new_deck": new_deck}


static func opponent_disconnected_waiting() -> Dictionary:
	return {"type": "opponent_disconnected_waiting"}


static func connection_lost_reconnecting() -> Dictionary:
	return {"type": "connection_lost_reconnecting"}


static func reconnected() -> Dictionary:
	return {"type": "reconnected"}


static func opponent_reconnected() -> Dictionary:
	return {"type": "opponent_reconnected"}


static func claimed_win_disconnect() -> Dictionary:
	return {"type": "claimed_win_disconnect"}


static func log_exported(player_id: int, filename: String) -> Dictionary:
	return {"type": "log_exported", "player_id": player_id, "file": filename}


static func concede_reason_key(loser_id: int) -> String:
	## Build a reason key with player-id parameter for concede game-over.
	## Rendered by `render_reason` via the `|player=N` suffix.
	return "STR_LOG_REASON_CONCEDED_FMT|player=%d" % loser_id


static func render_reason(reason_key: String) -> String:
	## Translate a game-over reason key, supporting pipe-separated params
	## (e.g. "STR_LOG_REASON_CONCEDED_FMT|player=0"). `player=N` is substituted
	## as `{PLAYER}` using the local player_names table. Returns plain text; a
	## BBCode caller passes it through escape_bbcode.
	if reason_key.is_empty():
		return ""
	var parts := reason_key.split("|")
	var key: String = parts[0]
	var text := TranslationServer.translate(key)
	for i in range(1, parts.size()):
		var kv := parts[i].split("=", true, 1)
		if kv.size() == 2:
			var name: String = kv[0]
			var val: String = kv[1]
			if name == "player":
				text = text.replace("{PLAYER}", player_name(int(val)))
			else:
				text = text.replace("{%s}" % name.to_upper(), val)
	return text


# --- Rendering ------------------------------------------------------------

static func _icon_or_fallback(icon_path: String, fallback_key: String, rank: int) -> String:
	if ResourceLoader.exists(icon_path):
		return "[img=40]%s[/img]" % icon_path
	return TranslationServer.translate(fallback_key).replace("{N}", str(rank))


static func render(token: Dictionary, viewer_seat: int = NO_VIEWER, names_hidden: bool = false) -> String:
	## Render a log token as BBCode in the current locale. The viewer's own
	## seat reads "You" (hunterdurbin/godzilla-sim-issue-tracker#123 row 10);
	## NO_VIEWER (a Head-to-head replay) names both players. Hidden cards (KEY_HIDDEN) are
	## counted, the same text on both seats (row 16); `names_hidden` (a
	## replay, row 18) names them as hidden chips instead.
	var t: String = token.get("type", "")
	match t:
		"turn_start":
			return TranslationServer.translate("STR_LOG_TURN_START_FMT") \
				.replace("{N}", str(int(token.get("turn", 0)))) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat))
		"phase_start":
			return TranslationServer.translate("STR_LOG_PHASE_START_FMT") \
				.replace("{PHASE}", CardEnums.phase_to_string(int(token.get("phase", -1)) as CardEnums.GamePhase))
		"ability_resolved":
			var result_key: String = ABILITY_RESULT_KEYS.get(str(token.get("result", "")), "")
			return TranslationServer.translate("STR_LOG_ABILITY_RESOLVED_FMT") \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{ABILITY}", _ability_label(token)) \
				.replace("{RESULT}", String(TranslationServer.translate(result_key)) if not result_key.is_empty() else "")
		"continuous_stop":
			var stop_kind := str(token.get("kind", ""))
			var rank := int(token.get(KEY_RANK, 0))
			var stop_key: String = STOP_RANK_KEYS.get(stop_kind, "") if rank > 0 else ""
			if stop_key.is_empty():
				stop_key = STOP_KEYS.get(stop_kind, "STR_LOG_STOP_GENERIC_FMT")
			return String(TranslationServer.translate(stop_key)) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{RANK}", str(rank))
		"start_phase_draw":
			# No longer written (draws log cards_drawn); kept so older replays
			# still render.
			return TranslationServer.translate("STR_LOG_START_PHASE_DRAW_FMT") \
				.replace("{N}", str(int(token.get("count", 0))))
		"player_pass":
			return TranslationServer.translate("STR_LOG_PLAYER_PASS_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat))
		"played_battle":
			var key := "STR_LOG_PLAYED_BATTLE_ENTER_FMT" if token.get("has_enter", false) else "STR_LOG_PLAYED_BATTLE_FMT"
			return TranslationServer.translate(key) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{ENTER_ICON}", _icon(20, "others", "Enter.png")) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{ZONE}", str(int(token.get("zone", 0)) + 1))
		"played_strategy":
			var key := "STR_LOG_PLAYED_STRATEGY_BASE_FMT" if token.get("is_base", false) else "STR_LOG_PLAYED_STRATEGY_FMT"
			return TranslationServer.translate(key) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{BASE_ICON}", _icon(40, "others", "Base.png")) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"gained_rage":
			return TranslationServer.translate("STR_LOG_GAINED_RAGE_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{RAGE_ICON}", _icon(30, "others", "Rage.png")) \
				.replace("{N}", str(int(token.get("rage", 0)))) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"rage_gained":
			return TranslationServer.translate("STR_LOG_RAGE_GAINED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{RAGE_ICON}", _icon(30, "others", "Rage.png")) \
				.replace("{AMOUNT}", str(int(token.get("amount", 0)))) \
				.replace("{N}", str(int(token.get("total", 0)))) \
				.replace("{SOURCE}", _source(token))
		"played_monster":
			return TranslationServer.translate("STR_LOG_PLAYED_MONSTER_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{RAGE_ICON}", _icon(30, "others", "Rage.png")) \
				.replace("{N}", str(int(token.get("rage", 0))))
		"invaded":
			var key := "STR_LOG_INVADED_STEP2_FMT" if token.get("is_step2", false) else "STR_LOG_INVADED_FMT"
			if token.get("cost_milled", false):
				key = "STR_LOG_INVADED_STEP2_MILLED_FMT" if token.get("is_step2", false) else "STR_LOG_INVADED_MILLED_FMT"
			return TranslationServer.translate(key) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{STEP2_ICON}", _icon(20, "others", "Step2.png")) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"game_over":
			var reason_key: String = token.get("reason_key", "")
			if int(token.get("winner_id", 0)) == TurnManager.NO_WINNER:
				# No winner: an All Together concession abandons the match
				# (TurnManager.concede; hunterdurbin/godzilla-sim-issue-tracker#211 row 18).
				return TranslationServer.translate("STR_LOG_MATCH_ABANDONED_FMT") \
					.replace("{REASON}", escape_bbcode(render_reason(reason_key)))
			# render_reason parses piped keys such as concede_reason_key's
			# "|player=N" (hunterdurbin/godzilla-sim-issue-tracker#304).
			return TranslationServer.translate("STR_LOG_GAME_OVER_FMT") \
				.replace("{PLAYER}", _who(token.get("winner_id", 0), viewer_seat)) \
				.replace("{REASON}", escape_bbcode(render_reason(reason_key)))
		"burst_played":
			var rank: int = int(token.get("burst_rank", 0))
			var prefix := _icon_or_fallback("res://assets/effects/icons/%s/bursts/Burst%d.png" % [_icon_locale_dir(), rank], "STR_LOG_BURST_FALLBACK_PREFIX_FMT", rank)
			return TranslationServer.translate("STR_LOG_BURST_PLAYED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{BURST_PREFIX}", prefix) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{RAGE_ICON}", _icon(30, "others", "Rage.png")) \
				.replace("{N}", str(int(token.get("rage", 0))))
		"revenge_triggered":
			# No longer written: the <Revenge> ability resolution entry says
			# it (hunterdurbin/godzilla-sim-issue-tracker#123 row 4); kept so
			# older replays still render. Likewise awakening_triggered.
			return TranslationServer.translate("STR_LOG_REVENGE_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{REVENGE_ICON}", _icon(40, "others", "Revenge.png")) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"awakening_triggered":
			var level: int = int(token.get("awakening_level", 0))
			var awk_prefix := _icon_or_fallback("res://assets/effects/icons/%s/awakenings/Awakening%d.png" % [_icon_locale_dir(), level], "STR_LOG_AWAKENING_FALLBACK_PREFIX_FMT", level)
			return TranslationServer.translate("STR_LOG_AWAKENING_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{AWK_PREFIX}", awk_prefix) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"evolution":
			var evo_rank: int = int(token.get("evo_rank", 0))
			var evo_prefix := _icon_or_fallback("res://assets/effects/icons/%s/evolutions/Evolution%d.png" % [_icon_locale_dir(), evo_rank], "STR_LOG_EVOLUTION_FALLBACK_PREFIX_FMT", evo_rank)
			var evo_key := "STR_LOG_EVOLUTION_ENTER_FMT" if token.get("has_enter", false) else "STR_LOG_EVOLUTION_FMT"
			return TranslationServer.translate(evo_key) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{ZONE}", str(int(token.get("zone_idx", 0)) + 1)) \
				.replace("{EVO_PREFIX}", evo_prefix) \
				.replace("{ENTER_ICON}", _icon(20, "others", "Enter.png")) \
				.replace("{FROM_CARD}", card_link(token.get("from_id", ""))) \
				.replace("{TO_CARD}", card_link(token.get("to_id", "")))
		"effect_milled_card":
			return TranslationServer.translate("STR_LOG_MILLED_CARD_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{MILLED_CARD}", card_link(token.get("milled_id", ""))) \
				.replace("{SOURCE}", _source(token))
		"effect_milled_cards":
			var milled_ids: Array = token.get("milled_ids", [])
			var links: Array[String] = []
			for mid in milled_ids:
				links.append(card_link(str(mid)))
			return TranslationServer.translate("STR_LOG_MILLED_CARD_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{MILLED_CARD}", ", ".join(links)) \
				.replace("{SOURCE}", _source(token))
		"effect_gained_rage_from_mill":
			# No longer written (EBP01-001's own line; the mill and the Rage
			# gain log themselves); kept so older replays still render.
			return TranslationServer.translate("STR_LOG_EFFECT_RAGE_FROM_MILL_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{RAGE_ICON}", _icon(30, "others", "Rage.png")) \
				.replace("{N}", str(int(token.get("rage", 0)))) \
				.replace("{MILLED_CARD}", card_link(token.get("milled_id", ""))) \
				.replace("{SOURCE}", _source(token))
		"effect_gained_rage":
			# No longer written (effect gains log rage_gained); kept so older
			# replays still render.
			return TranslationServer.translate("STR_LOG_RAGE_GAINED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{RAGE_ICON}", _icon(30, "others", "Rage.png")) \
				.replace("{AMOUNT}", str(int(token.get("amount", 0)))) \
				.replace("{N}", str(int(token.get("rage", 0)))) \
				.replace("{SOURCE}", _source(token))
		"effect_destroyed_card":
			return TranslationServer.translate("STR_LOG_EFFECT_DESTROYED_FMT") \
				.replace("{DESTROY_ICON}", _icon(40, "others", "Destroy.png")) \
				.replace("{SOURCE_PLAYER}", _who(token.get("source_player_id", 0), viewer_seat)) \
				.replace("{TARGET_ZONE}", _zone_of(int(token.get("target_player_id", 0)),
						int(token.get("zone_index", 0)), viewer_seat)) \
				.replace("{DESTROYED_CARD}", card_link(token.get("destroyed_id", ""))) \
				.replace("{SOURCE}", _source(token))
		"effect_returned_card_to_hand":
			return TranslationServer.translate("STR_LOG_EFFECT_RETURNED_TO_HAND_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{RETURNED_CARD}", card_link(token.get("returned_id", ""))) \
				.replace("{SOURCE}", _source(token))
		"effect_added_card_to_hand":
			return TranslationServer.translate("STR_LOG_EFFECT_ADDED_TO_HAND_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", _card_text(token, "card_id", names_hidden)) \
				.replace("{SOURCE}", _source(token))
		"effect_placed_under_monster":
			var placed_links: Array[String] = []
			for pid_card in token.get("card_ids", []):
				placed_links.append(card_link(str(pid_card)))
			return TranslationServer.translate("STR_LOG_EFFECT_PLACED_UNDER_MONSTER_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARDS}", ", ".join(placed_links)) \
				.replace("{SOURCE}", _source(token))
		"effect_placed_under_strategy":
			var stack_links: Array[String] = []
			for top_id in token.get("card_ids", []):
				stack_links.append(card_link(str(top_id)))
			return TranslationServer.translate("STR_LOG_EFFECT_PLACED_UNDER_STRATEGY_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{STRATEGY}", card_link(token.get("strategy_id", ""))) \
				.replace("{CARDS}", ", ".join(stack_links)) \
				.replace("{SOURCE}", _source(token))
		"effect_added_cards_to_hand":
			return TranslationServer.translate("STR_LOG_EFFECT_ADDED_TO_HAND_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", _cards_text(token, names_hidden)) \
				.replace("{SOURCE}", _source(token))
		"effect_discarded_cards":
			var discarded_links: Array[String] = []
			for did in token.get("card_ids", []):
				discarded_links.append(card_link(str(did)))
			var owner_id: int = token.get("player_id", 0)
			var controller_id: int = token.get("source_player_id", owner_id)
			# From the hand the owner discards, whoever's effect made them
			# (the resolution entry above names it); other cards are sent by
			# the effect's controller.
			var discard_key := "STR_LOG_EFFECT_DISCARDED_FROM_HAND_FMT" if token.get("from_hand", false) \
					else "STR_LOG_EFFECT_DISCARDED_FMT"
			if not token.get("from_hand", false) and controller_id >= 0 and controller_id != owner_id:
				discard_key = "STR_LOG_EFFECT_DISCARDED_OTHER_FMT"
			return TranslationServer.translate(discard_key) \
				.replace("{SOURCE_PLAYER}", _who(controller_id, viewer_seat)) \
				.replace("{TARGET_OWNER}", _whose(owner_id, viewer_seat)) \
				.replace("{PLAYER}", _who(owner_id, viewer_seat)) \
				.replace("{CARDS}", ", ".join(discarded_links)) \
				.replace("{SOURCE}", _source(token))
		"effect_played_card":
			return TranslationServer.translate("STR_LOG_EFFECT_PLAYED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{ZONE}", str(int(token.get("zone", 0)) + 1)) \
				.replace("{SOURCE}", _source(token))
		"effect_chose_zone":
			return TranslationServer.translate("STR_LOG_EFFECT_CHOSE_ZONE_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{ZONE}", str(int(token.get("zone", 0)) + 1)) \
				.replace("{SOURCE}", _source(token))
		"effect_put_card_on_top_of_deck":
			return TranslationServer.translate("STR_LOG_EFFECT_TOP_OF_DECK_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", _card_text(token, "card_id", names_hidden)) \
				.replace("{SOURCE}", _source(token))
		"effect_put_card_on_bottom_of_deck":
			return TranslationServer.translate("STR_LOG_EFFECT_BOTTOM_OF_DECK_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", _card_text(token, "card_id", names_hidden)) \
				.replace("{SOURCE}", _source(token))
		"effect_shuffled_hand_into_deck":
			return TranslationServer.translate("STR_LOG_EFFECT_RETURN_HAND_FMT" if token.has(KEY_SHUFFLE_LINE) \
					else "STR_LOG_EFFECT_SHUFFLE_HAND_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{COUNT}", str(int(token.get("count", 0)))) \
				.replace("{SOURCE}", _source(token))
		"effect_shuffled_cards_into_deck":
			return TranslationServer.translate("STR_LOG_EFFECT_RETURN_CARDS_FMT" if token.has(KEY_SHUFFLE_LINE) \
					else "STR_LOG_EFFECT_SHUFFLE_CARDS_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARDS}", _cards_text(token, names_hidden)) \
				.replace("{SOURCE}", _source(token))
		"effect_shuffled_discard_into_deck":
			var shuffled_ids: Array = token.get("cards", [])
			# Encode the card ids into the meta so the log line is clickable and shows
			# a snapshot of what was shuffled in — stateless, so it works identically
			# on host and client without a separate registry.
			var linked_ids := PackedStringArray()
			for raw_id: Variant in shuffled_ids:
				if _is_meta_safe(str(raw_id)):
					linked_ids.append(str(raw_id))
			var snapshot_meta := "reshuffle:" + ",".join(linked_ids)
			return TranslationServer.translate("STR_LOG_EFFECT_RETURN_DISCARD_FMT" if token.has(KEY_SHUFFLE_LINE) \
					else "STR_LOG_EFFECT_SHUFFLE_DISCARD_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{IDS}", snapshot_meta) \
				.replace("{N}", str(shuffled_ids.size()))
		"deck_shuffled":
			var shuffler: int = token.get("player_id", 0)
			return TranslationServer.translate("STR_LOG_DECK_SHUFFLED_OWN_FMT" if is_viewer(shuffler, viewer_seat) \
					else "STR_LOG_DECK_SHUFFLED_FMT") \
				.replace("{PLAYER}", _who(shuffler, viewer_seat))
		"battle_card_crushed":
			return TranslationServer.translate("STR_LOG_CARD_CRUSHED_FMT") \
				.replace("{DESTROY_ICON}", _icon(40, "others", "Destroy.png")) \
				.replace("{ZONE}", _zone_of(int(token.get("player_id", 0)), int(token.get("zone_index", 0)), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"battle_card_overloaded":
			return TranslationServer.translate("STR_LOG_CARD_OVERLOADED_FMT") \
				.replace("{ZONE}", _zone_of(int(token.get("player_id", 0)), int(token.get("zone_index", 0)), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"would_be_destroyed":
			return String(TranslationServer.translate(
					WOULD_BE_KEYS.get(str(token.get("by", "")), "STR_LOG_WOULD_BE_DESTROYED_FMT"))) \
				.replace("{ZONE}", _zone_of(int(token.get("player_id", 0)), int(token.get("zone_index", 0)), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"destroy_replacement":
			return TranslationServer.translate("STR_LOG_DESTROY_REPLACEMENT_FMT") \
				.replace("{CARD}", card_link(token.get("replacer_id", "")))
		"destroy_replaced":
			# No longer written (would_be_destroyed + destroy_replacement); kept
			# so older replays still render (row 7).
			return TranslationServer.translate("STR_LOG_DESTROY_REPLACED_FMT") \
				.replace("{ZONE}", _zone_of(int(token.get("player_id", 0)), int(token.get("zone_index", 0)), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"burst_discarded":
			return TranslationServer.translate("STR_LOG_BURST_DISCARDED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"counter_power_increased":
			return TranslationServer.translate("STR_LOG_CP_INCREASED_FMT") \
				.replace("{ZONE}", _zone_of(int(token.get("player_id", 0)), int(token.get("zone_index", 0)), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{AMOUNT}", str(int(token.get("amount", 0))))
		"counter_prevention_granted":
			return TranslationServer.translate("STR_LOG_COUNTER_PREVENTION_GRANTED_FMT") \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{CP}", str(int(token.get("threshold", 0))))
		"illegal_card_discarded":
			return TranslationServer.translate("STR_LOG_ILLEGAL_CARD_FMT") \
				.replace("{ZONE}", _zone_of(int(token.get("player_id", 0)), int(token.get("zone_index", 0)), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"monster_moved":
			var to_zone := int(token.get("to_zone", 0))
			var step_count := (token.get(KEY_STEPS, []) as Array).size()
			var move_key := "STR_LOG_MONSTER_MOVED_PAST_FMT" if to_zone > 8 else "STR_LOG_MONSTER_MOVED_FMT"
			if step_count > 1:
				move_key = "STR_LOG_MONSTER_MOVED_PAST_STEPS_FMT" if to_zone > 8 else "STR_LOG_MONSTER_MOVED_STEPS_FMT"
			return TranslationServer.translate(move_key) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{FROM}", str(int(token.get("from_zone", 0)))) \
				.replace("{TO}", str(to_zone)) \
				.replace("{N}", str(step_count))
		"monster_deck_played":
			return TranslationServer.translate("STR_LOG_MONSTER_DECK_PLAYED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", "")))
		"zone_card_moved":
			var moved_key := "STR_LOG_ZONE_CARD_MOVED_UNDER_FMT" if token.get("under", false) \
					else "STR_LOG_ZONE_CARD_MOVED_FMT"
			return TranslationServer.translate(moved_key) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{FROM}", str(int(token.get("from_zone", 0)) + 1)) \
				.replace("{TO}", str(int(token.get("to_zone", 0)) + 1))
		"placed_under_zone":
			return TranslationServer.translate("STR_LOG_PLACED_UNDER_ZONE_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{ZONE}", str(int(token.get("zone_index", 0)) + 1))
		"strategy_left":
			var under_zone := int(token.get("under_zone", -1))
			var strategy_key := "STR_LOG_STRATEGY_PLACED_UNDER_FMT" if under_zone >= 0 \
					else "STR_LOG_STRATEGY_DISCARDED_FMT"
			return TranslationServer.translate(strategy_key) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CARD}", card_link(token.get("card_id", ""))) \
				.replace("{ZONE}", str(under_zone + 1))
		"rage_reduced":
			return TranslationServer.translate("STR_LOG_RAGE_REDUCED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{RAGE_ICON}", _icon(30, "others", "Rage.png")) \
				.replace("{AMOUNT}", str(int(token.get("amount", 0)))) \
				.replace("{N}", str(int(token.get("total", 0))))
		"cards_drawn":
			var count := int(token.get("count", 0))
			return TranslationServer.translate("STR_LOG_DREW_ONE_FMT" if count == 1 else "STR_LOG_DREW_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{N}", str(count))
		"play_cancelled":
			return TranslationServer.translate("STR_LOG_PLAY_CANCELLED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat))
		"turn_end":
			return TranslationServer.translate("STR_LOG_TURN_END_FMT") \
				.replace("{N}", str(int(token.get("turn", 0)))) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat))
		"counter_succeeded":
			return TranslationServer.translate(_vs_key("STR_LOG_COUNTER_SUCCESS_FMT", token)) \
				.replace("{OPPONENT}", _defender_name(token, viewer_seat)) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CP}", str(int(token.get("total_cp", 0)))) \
				.replace("{THREAT}", str(int(token.get("threat", 0)))) \
				+ _threat_breakdown_suffix(token)
		"counter_failed":
			return TranslationServer.translate(_vs_key("STR_LOG_COUNTER_FAIL_FMT", token)) \
				.replace("{OPPONENT}", _defender_name(token, viewer_seat)) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CP}", str(int(token.get("total_cp", 0)))) \
				.replace("{THREAT}", str(int(token.get("threat", 0)))) \
				+ _threat_breakdown_suffix(token)
		"counter_immunity":
			return TranslationServer.translate(_vs_key("STR_LOG_COUNTER_IMMUNE_FMT", token)) \
				.replace("{OPPONENT}", _defender_name(token, viewer_seat)) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{CP}", str(int(token.get("total_cp", 0)))) \
				.replace("{THRESHOLD}", str(int(token.get("threshold", 0))))
		"counter_opponent_chosen":
			return TranslationServer.translate("STR_LOG_COUNTER_OPPONENT_CHOSEN_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{OPPONENT}", _who(int(token.get("opponent_id", 0)), viewer_seat))
		"counter_points_scored":
			return TranslationServer.translate("STR_LOG_COUNTER_POINTS_SCORED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{N}", str(int(token.get("points", 0)))) \
				.replace("{T}", str(int(token.get("total", 0))))
		"counter_prevented":
			return _named_or("STR_LOG_COUNTER_PREVENTED_BY_FMT", "STR_LOG_COUNTER_PREVENTED_FMT", token) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				+ _counterer_suffix(token, viewer_seat)
		"invade1_blocked":
			return _named_or("STR_LOG_INVADE1_BLOCKED_BY_FMT", "STR_AH_INVADE1_BLOCKED", token)
		"end_phase_draw_blocked":
			return _named_or("STR_LOG_END_PHASE_DRAW_BLOCKED_BY_FMT", "STR_AH_END_PHASE_DRAW_BLOCKED", token)
		"crawling_calamity_blocked":
			# No longer written (EBP04-078's own lines: MonsterMover logs the
			# move, a blocked one reads "no effect"); kept for older replays.
			return TranslationServer.translate("STR_EFF_EBP04_078_BLOCKED")
		"crawling_calamity_teleported":
			return TranslationServer.translate("STR_EFF_EBP04_078_TELEPORT_FMT") \
				% [int(token.get("from_zone", 0)), int(token.get("to_zone", 0))]
		"inherited_life_milestone":
			match int(token.get("milestone", 0)):
				15: return TranslationServer.translate("STR_EFF_EBP04_089_MILESTONE_15")
				22: return TranslationServer.translate("STR_EFF_EBP04_089_MILESTONE_22")
				30: return TranslationServer.translate("STR_EFF_EBP04_089_MILESTONE_30")
			return ""
		"chat":
			var sender_id: int = int(token.get("sender_id", -1))
			var pname := _who(sender_id, viewer_seat) if sender_id >= 0 else escape_bbcode(String(token.get("sender_name", "")))
			return chat_message(pname, String(token.get("text", "")))
		"coin_flip_won":
			return TranslationServer.translate("STR_LOG_COIN_FLIP_WON_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat))
		"first_player_drawn":
			return TranslationServer.translate("STR_LOG_FIRST_PLAYER_DRAWN_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat))
		"first_player_chose":
			var key := "STR_LOG_CHOSE_TO_GO_FIRST_FMT" if token.get("went_first", true) else "STR_LOG_CHOSE_TO_GO_SECOND_FMT"
			return TranslationServer.translate(key) \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat))
		"seed":
			return TranslationServer.translate("STR_LOG_SEED_FMT") \
				.replace("{N}", str(int(token.get("seed", 0))))
		"opponent_wants_rematch":
			var key := "STR_LOG_OPPONENT_WANTS_REMATCH_NEW_DECK" if token.get("new_deck", false) else "STR_LOG_OPPONENT_WANTS_REMATCH"
			return TranslationServer.translate(key)
		"opponent_disconnected_waiting":
			return TranslationServer.translate("STR_LOG_OPPONENT_DISCONNECTED_WAITING")
		"connection_lost_reconnecting":
			return TranslationServer.translate("STR_LOG_CONNECTION_LOST_RECONNECTING")
		"reconnected":
			return TranslationServer.translate("STR_LOG_RECONNECTED")
		"opponent_reconnected":
			return TranslationServer.translate("STR_LOG_OPPONENT_RECONNECTED")
		"claimed_win_disconnect":
			return TranslationServer.translate("STR_LOG_CLAIMED_WIN_DISCONNECT")
		"log_exported":
			return TranslationServer.translate("STR_LOG_EXPORTED_FMT") \
				.replace("{PLAYER}", _who(token.get("player_id", 0), viewer_seat)) \
				.replace("{FILE}", escape_bbcode(str(token.get("file", ""))))
		_:
			return ""


static func _ability_label(token: Dictionary) -> String:
	## "Enter", "Crush · Revenge", "Enter · Awakening 6" (rows 4, 25).
	var parts: Array[String] = []
	for method in str(token.get("ability", "")).split(ABILITY_JOIN):
		parts.append(String(TranslationServer.translate(ABILITY_LABEL_KEYS.get(method, "STR_LOG_ABILITY_GENERIC"))))
	for key: String in TriggerEvent.CONDITION_KEYWORDS:
		if token.has(key) and KEYWORD_LABEL_KEYS.has(key):
			parts.append(String(TranslationServer.translate(KEYWORD_LABEL_KEYS[key]))
					.replace("{N}", str(int(token[key]))))
	return String(TranslationServer.translate("STR_LOG_LABEL_SEPARATOR")).join(parts)


static func render_plain(token: Dictionary, viewer_seat: int = NO_VIEWER, names_hidden: bool = false) -> String:
	return to_plain_text(render(token, viewer_seat, names_hidden))


## The turn banner's text ("Turn 5 · You", hunterdurbin/godzilla-sim-issue-tracker#123 row 13) for a `turn_start`.
static func turn_banner_text(token: Dictionary, viewer_seat: int = NO_VIEWER) -> String:
	return TranslationServer.translate("STR_LOG_TURN_BANNER_FMT") \
		.replace("{N}", str(int(token.get("turn", 0)))) \
		.replace("{PLAYER}", to_plain_text(_who(int(token.get("player_id", 0)), viewer_seat)))


## The `from "<entry>"` caption of an automatic ability's resolution entry
## (hunterdurbin/godzilla-sim-issue-tracker#123 row 2): `from_entry` is the entry that made it trigger.
static func from_caption(from_entry: Dictionary, viewer_seat: int = NO_VIEWER, names_hidden: bool = false) -> String:
	return TranslationServer.translate("STR_LOG_FROM_FMT") \
		.replace("{ENTRY}", render_plain(from_entry, viewer_seat, names_hidden))


## The whole log as plain-text lines, laid out like the game log view
## (GameLogLayout): 2 spaces per depth, turn banners, phase dividers only
## for phases where something happened, and `from` captions after a
## FROM_MARK at the end of the line (hunterdurbin/godzilla-sim-issue-tracker#123 row 19). The shared path of the log export and the bug
## report. String entries (legacy / system lines) go through
## `string_resolver` (the board's, as in GameLogView) and lose their BBCode.
static func render_plain_lines(entries: Array, viewer_seat: int = NO_VIEWER,
		string_resolver: Callable = Callable()) -> Array[String]:
	var layout := GameLogLayout.new()
	var lines: Array[String] = []
	for entry: Variant in entries:
		for row: GameLogLayout.Row in layout.add(entry):
			lines.append(_plain_row(row, viewer_seat, string_resolver))
	return lines


static func _plain_row(row: GameLogLayout.Row, viewer_seat: int, string_resolver: Callable) -> String:
	if typeof(row.entry) != TYPE_DICTIONARY:
		var text := str(row.entry)
		return to_plain_text(OldLogMarks.replaced(str(string_resolver.call(text)) if string_resolver.is_valid() else text))
	if str((row.entry as Dictionary).get("type", "")) == "turn_start":
		return "=== %s ===" % turn_banner_text(row.entry, viewer_seat) # the view's banner wording
	var line := "  ".repeat(row.depth) + render_plain(row.entry, viewer_seat)
	if not row.from_entry.is_empty():
		line += "  " + FROM_MARK + from_caption(row.from_entry, viewer_seat)
	return line


# --- Utilities ------------------------------------------------------------

static func to_plain_text(bbcode: String) -> String:
	## Convert BBCode log text to plain text for bug reports.
	## Replaces [img] tags with text equivalents and strips remaining BBCode.
	var text := bbcode
	var regex := RegEx.new()
	# Replace evolution icon images with text: [img=40]...Evolution7.png[/img] -> Evolution 7:
	regex.compile("\\[img=\\d+\\][^\\[]*Evolution(\\d+)\\.png\\[/img\\]")
	text = regex.sub(text, "Evolution $1:", true)
	# Replace burst icon images with text: [img=40]...Burst3.png[/img] -> Burst 3:
	regex.compile("\\[img=\\d+\\][^\\[]*Burst(\\d+)\\.png\\[/img\\]")
	text = regex.sub(text, "Burst $1:", true)
	# Replace awakening icon images with text: [img=40]...Awakening6.png[/img] -> Awakening 6:
	regex.compile("\\[img=\\d+\\][^\\[]*Awakening(\\d+)\\.png\\[/img\\]")
	text = regex.sub(text, "Awakening $1:", true)
	# Replace named icons with text equivalents
	regex.compile("\\[img=\\d+\\][^\\[]*Enter\\.png\\[/img\\]")
	text = regex.sub(text, "Enter:", true)
	regex.compile("\\[img=\\d+\\][^\\[]*Destroy\\.png\\[/img\\]")
	text = regex.sub(text, "Destroy:", true)
	regex.compile("\\[img=\\d+\\][^\\[]*Revenge\\.png\\[/img\\]")
	text = regex.sub(text, "Revenge:", true)
	regex.compile("\\[img=\\d+\\][^\\[]*Step2\\.png\\[/img\\]")
	text = regex.sub(text, "Step2:", true)
	regex.compile("\\[img=\\d+\\][^\\[]*Base\\.png\\[/img\\]")
	text = regex.sub(text, "Base", true)
	regex.compile("\\[img=\\d+\\][^\\[]*Rage\\.png\\[/img\\]")
	text = regex.sub(text, "Rage", true)
	# Strip any remaining [img] tags
	regex.compile("\\[img[^\\]]*\\][^\\[]*\\[/img\\]")
	text = regex.sub(text, "", true)
	# Strip [url=...]...[/url] keeping inner text
	regex.compile("\\[url=[^\\]]*\\](.*?)\\[/url\\]")
	text = regex.sub(text, "$1", true)
	# Strip [b]...[/b] keeping inner text
	regex.compile("\\[b\\](.*?)\\[/b\\]")
	text = regex.sub(text, "$1", true)
	# Strip [i]...[/i] keeping inner text
	regex.compile("\\[i\\](.*?)\\[/i\\]")
	text = regex.sub(text, "$1", true)
	# Strip [color=...]...[/color] keeping inner text
	regex.compile("\\[color=[^\\]]*\\](.*?)\\[/color\\]")
	text = regex.sub(text, "$1", true)
	# Last, so escaped remote text is never stripped as a tag.
	return text.replace("[lb]", "[")


# --- Chat -----------------------------------------------------------------

## `pname` is BBCode (already escaped); `text` is the typed line.
static func chat_message(pname: String, text: String) -> String:
	return "[color=#e6d279]%s: %s[/color]" % [_bold(pname), escape_bbcode(text)]
