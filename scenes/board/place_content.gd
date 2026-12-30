class_name PlaceContent
extends RefCounted

## What a board place shows when a person looks at it: its cards, top first,
## and a header for the card list. Pure on the cards. LookController reads it
## on the live board and the replay viewer reads it for a snapshot
## (hunterdurbin/godzilla-sim-issue-tracker#360 row 21), so a place shows the
## same cards on both.

var cards: Array[Dictionary] = []
var header: String = ""


## What `place` (a BoardIntent.PLACE_*) of `player`'s board shows in its
## viewer, or null when it shows nothing (an empty zone or strategy slot, an
## index off the board). Pure on the cards: they come from `player` alone;
## the header is translated (TranslationServer) and names the seat
## (GameLog.player_name).
## - zone `index` (0-based): the monster (and the monsters stacked under
##   it) when it stands in that zone, then the zone's stack, top first;
## - strategy `index`: the strategy card, the cards stacked under it, then
##   each battle-card stack placed under it (EBP05-058), each top first;
## - discard: the pile, newest first (shown even when empty); the header
##   also gives its monster cards (CardUtils.count_monsters_in_discard);
## - monster deck: the deck in order (shown even when empty).
static func of(player: PlayerState, place: StringName, index: int = -1) -> PlaceContent:
	if player == null:
		return null
	var content := PlaceContent.new()
	match place:
		BoardIntent.PLACE_ZONE:
			if index < 0 or index >= player.zones.size():
				return null
			if not player.current_monster.is_empty() and player.monster_zone - 1 == index:
				content.cards.append(player.current_monster)
				content.cards.append_array(player.monster_stack)
			for card: Dictionary in player.get_zone_stack(index):
				content.cards.append(card)
			if content.cards.is_empty():
				return null
			content.header = _stack_header("STR_GB_ZONE_HEADER_FMT", "STR_GB_ZONE_HEADER_UNDER_FMT",
					index + 1, content.cards.size())
		BoardIntent.PLACE_STRATEGY:
			if index < 0 or index >= player.strategy_zones.size():
				return null
			var card_data: Dictionary = player.strategy_zones[index]
			if card_data.is_empty():
				return null
			content.cards.append(card_data)
			if index < player.strategy_zone_stacks.size():
				for c: Dictionary in player.strategy_zone_stacks[index]:
					content.cards.append(c)
			for held: Array in player.get_stacks_under_strategy(str(card_data.get("id", ""))):
				for c: Dictionary in held:
					content.cards.append(c)
			content.header = _stack_header("STR_GB_STRATEGY_HEADER_FMT", "STR_GB_STRATEGY_HEADER_UNDER_FMT",
					index + 1, content.cards.size())
		BoardIntent.PLACE_DISCARD:
			content.cards = player.discard_pile.duplicate(true)
			content.cards.reverse()
			content.header = TranslationServer.translate("STR_GB_DISCARD_TITLE_FMT") % [
				GameLog.player_name(player.player_id), content.cards.size(),
				CardUtils.count_monsters_in_discard(content.cards)]
		BoardIntent.PLACE_MONSTER_DECK:
			content.cards = player.monster_deck.duplicate(true)
			content.header = TranslationServer.translate("STR_GB_MONSTER_DECK_TITLE_FMT") % content.cards.size()
		_:
			return null
	return content


## A stack viewer's title: the "{U} Under" variant when cards lie under the
## top card, so the top-vs-under split is explicit.
static func _stack_header(single_key: String, under_key: String, n: int, total: int) -> String:
	var key := under_key if total > 1 else single_key
	return TranslationServer.translate(key) \
		.replace("{N}", str(n)) \
		.replace("{C}", str(total)) \
		.replace("{U}", str(total - 1))
