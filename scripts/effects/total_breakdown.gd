class_name TotalBreakdown
extends EffectModule

## Total breakdown (GLOSSARY; hunterdurbin/godzilla-sim-issue-tracker#238):
## one seat's counter power or threat total as its Shares, in board order.
## The one answer to "what adds up to a seat's CP / threat total":
## RulesEngine.counter_numbers sums it (counter resolution, the bots), the
## game log names its sources (EffectQueries.get_counter_passive_terms), the
## board's labels, badges and chips read it (MatchView), and deck analysis
## (MaxCounterState) too.
##
## A Share is a plain Dictionary (it rides the state broadcast):
##   { "loc": Dictionary,      # BoardLocation of the card (or the rage)
##     "kind": String,         # KIND_*
##     "source": String,       # template id of the card at loc ("" = rage)
##     "source_name": String,
##     "printed": int,         # the card's printed counter power / threat
##                             # level, the rage's 5,000 each; 0 for a bonus
##     "modifier": int,        # sum of `entries`
##     "engages": bool,        # false: a battle card that cannot engage
##                             # (5.16.1) — its share adds 0
##     "entries": Array }      # the ModifierBreakdown entries of `modifier`
## Its part of the total is amount(): printed + modifier, or 0 when it does
## not engage. sum(cp(seat)) is the seat's counter power total, and
## sum(threat(seat)) its threat level — read in the view the caller sets
## (EffectQueries.in_counter_view: RulesEngine.counter_numbers' counter,
## ModifierBreakdown.in_cp_view / in_threat_view for the board).
##
## cp(seat): the monster card's counter power modifier (EFC01-001), then
## zones 1→8 — each battle card's counter power (KIND_CP) and, after it,
## its "add … counter power to your total" (KIND_CP_TOTAL, EBP05-022: the
## total's, not the card's, so it is added even when the card does not
## engage) — then strategy zones 1→3 (their "add … to your total").
## threat(seat): the monster card (printed or variable threat level plus its
## own modifiers), the rage (+5,000 each), then zones 1→8 and strategy zones
## 1→3 that modify the threat level.
## Empty zones, a rage of 0 and a bonus or strategy of 0 have no Share.

## A battle card's counter power (amount 0 when it does not engage).
const KIND_CP := "cp"
## Counter power added to the total, not to a card: the monster card's
## modifier, a battle card's "add … to your total", a strategy card's.
const KIND_CP_TOTAL := "cp_total"
## The monster card's threat level, or a card's threat level modifier.
const KIND_THREAT := "threat"
## The rage: +5,000 threat level each.
const KIND_RAGE := "rage"

const RAGE_THREAT := 5000


# --- Building (the engine's numbers) ---


func cp(seat: int) -> Array:
	## `seat`'s counter power total as Shares (see the header), in the
	## current view.
	var player := game_state.players[seat]
	var out: Array = []
	var monster_mod := queries.get_monster_cp_modifier(seat)
	if monster_mod != 0:
		var monster_entries: Array = []
		ModifierBreakdown.append(monster_entries, "cp", monster_mod, player.current_monster, -1, seat,
				BoardLocation.monster(seat))
		out.append(make(BoardLocation.monster(seat), KIND_CP_TOTAL, player.current_monster, 0, monster_entries))
	var zones := queries.get_zone_cp_breakdown(seat)
	var bonuses := queries.get_zone_total_cp_modifiers(seat)
	for i in range(8):
		var top := player.get_zone_top_card(i)
		if top.is_empty():
			continue
		var loc := BoardLocation.zone(seat, i)
		var zone_entries: Array = zones[i]
		out.append(make(loc, KIND_CP, top, int(top.get("counter_power", 0)), zone_entries,
				not ModifierBreakdown.has_stat(zone_entries, "cp_no_engage")))
		if bonuses[i] != 0:
			var bonus_entries: Array = []
			ModifierBreakdown.append(bonus_entries, "cp_total", bonuses[i], top, i, seat, loc)
			out.append(make(loc, KIND_CP_TOTAL, top, 0, bonus_entries))
	var strategy_mods := queries.get_strategy_cp_modifiers(seat)
	for si in range(mini(strategy_mods.size(), player.strategy_zones.size())):
		if strategy_mods[si] == 0:
			continue
		var card: Dictionary = player.strategy_zones[si]
		var loc := BoardLocation.strategy(seat, si)
		var strategy_entries: Array = []
		ModifierBreakdown.append(strategy_entries, "cp", strategy_mods[si], card, -1, seat, loc)
		out.append(make(loc, KIND_CP_TOTAL, card, 0, strategy_entries))
	return out


func threat(seat: int) -> Array:
	## `seat`'s threat level as Shares (see the header), in the current
	## view: EffectQueries.get_threat_level_breakdown grouped by the source
	## card's board location, plus the printed threat level and the rage.
	var player := game_state.players[seat]
	var monster_entries: Array = []
	var zone_entries: Array = []
	for i in range(8):
		zone_entries.append([])
	var slot_entries: Array = []
	for si in range(player.strategy_zones.size()):
		slot_entries.append([])
	for e: Dictionary in queries.get_threat_level_breakdown(seat):
		var loc: Dictionary = e.get("src_loc", {})
		var i := BoardLocation.index_of(loc)
		match BoardLocation.area_of(loc):
			BoardLocation.AREA_ZONE when i >= 0 and i < 8:
				(zone_entries[i] as Array).append(e)
			BoardLocation.AREA_STRATEGY when i >= 0 and i < slot_entries.size():
				(slot_entries[i] as Array).append(e)
			_:
				monster_entries.append(e)
	var out: Array = []
	if not player.current_monster.is_empty() or not monster_entries.is_empty():
		out.append(make(BoardLocation.monster(seat), KIND_THREAT, player.current_monster,
				int(player.current_monster.get("threat_level", 0)), monster_entries))
	if player.rage > 0:
		out.append(make(BoardLocation.rage(seat), KIND_RAGE, {}, player.rage * RAGE_THREAT, []))
	for i in range(8):
		if not (zone_entries[i] as Array).is_empty():
			out.append(make(BoardLocation.zone(seat, i), KIND_THREAT, player.get_zone_top_card(i), 0, zone_entries[i]))
	for si in range(slot_entries.size()):
		if not (slot_entries[si] as Array).is_empty():
			out.append(make(BoardLocation.strategy(seat, si), KIND_THREAT, player.strategy_zones[si], 0,
					slot_entries[si]))
	return out


func cp_passive_terms(seat: int) -> Array:
	## The passive terms ({owner, source, kind}, ModifierBreakdown.
	## passive_term) of `seat`'s counter power total, in the current view:
	## every modifier on an engaging battle card (its entries), the card
	## that keeps a battle card from engaging (EffectQueries.
	## non_engagement_source; the modifiers on it are left out with it), then
	## the monster card's modifier, the battle cards' "add … to your total"
	## and the strategy cards'.
	var shares := cp(seat)
	var terms: Array = []
	for share: Dictionary in shares:
		if share["kind"] != KIND_CP:
			continue
		if share["engages"]:
			terms.append_array(ModifierBreakdown.passive_terms(share["entries"], GameEvents.PASSIVE_COUNTER_POWER))
			continue
		var why := queries.non_engagement_source(seat, BoardLocation.index_of(share["loc"]))
		if not why.is_empty():
			terms.append(ModifierBreakdown.passive_term(int(why["owner"]),
					CardUtils.base_id(why["card"]), GameEvents.PASSIVE_CANNOT_ENGAGE))
	for area: String in [BoardLocation.AREA_MONSTER, BoardLocation.AREA_ZONE, BoardLocation.AREA_STRATEGY]:
		for share: Dictionary in shares:
			if share["kind"] == KIND_CP_TOTAL and BoardLocation.area_of(share["loc"]) == area:
				terms.append(ModifierBreakdown.passive_term(seat, str(share["source"]),
						GameEvents.PASSIVE_COUNTER_POWER))
	return terms


func threat_passive_terms(seat: int) -> Array:
	## The passive terms of `seat`'s threat level: every threat modifier with
	## a source card, in Share order.
	var terms: Array = []
	for share: Dictionary in threat(seat):
		terms.append_array(ModifierBreakdown.passive_terms(share["entries"], GameEvents.PASSIVE_THREAT))
	return terms


# --- Reading Shares (any side of the wire) ---


static func make(loc: Dictionary, kind: String, card: Dictionary, printed: int, entries: Array,
		engages: bool = true) -> Dictionary:
	return {
		"loc": loc,
		"kind": kind,
		"source": ModifierBreakdown.template_id(card),
		"source_name": str(card.get("name", "")),
		"printed": printed,
		"modifier": ModifierBreakdown.sum(entries),
		"engages": engages,
		"entries": entries,
	}


static func amount(share: Dictionary) -> int:
	## What the Share adds to its total.
	if not bool(share.get("engages", true)):
		return 0
	return int(share.get("printed", 0)) + int(share.get("modifier", 0))


static func sum(shares: Array) -> int:
	var total: int = 0
	for share: Dictionary in shares:
		total += amount(share)
	return total


static func zone_cps(cp_shares: Array) -> Array[int]:
	## What each of the 8 zones' battle card adds as its counter power
	## (KIND_CP amounts; 0 for an empty zone or a card that cannot engage) —
	## the bots' per-zone counter value.
	return _per_zone(cp_shares, KIND_CP, true)


static func zone_cp_mods(cp_shares: Array) -> Array[int]:
	## Per zone (8): the counter power modifier on its battle card, whether
	## it engages or not (the CP badge).
	return _per_zone(cp_shares, KIND_CP, false)


static func zone_bonuses(cp_shares: Array) -> Array[int]:
	## Per zone (8): its battle card's "add … counter power to your total".
	return _per_zone(cp_shares, KIND_CP_TOTAL, true)


static func non_engaging_zones(cp_shares: Array) -> Array[bool]:
	## Per zone (8): true where the battle card cannot engage (5.16.1).
	var out: Array[bool] = []
	out.resize(8)
	for share: Dictionary in cp_shares:
		if share.get("kind") == KIND_CP and not bool(share.get("engages", true)):
			var i := _zone_index(share)
			if i >= 0:
				out[i] = true
	return out


static func strategy_cp_mods(cp_shares: Array, slots: int) -> Array[int]:
	## Per strategy slot (`slots`): its card's "add … to your total".
	var out: Array[int] = []
	out.resize(slots)
	for share: Dictionary in cp_shares:
		var loc: Dictionary = share.get("loc", {})
		if BoardLocation.area_of(loc) == BoardLocation.AREA_STRATEGY:
			var si := BoardLocation.index_of(loc)
			if si >= 0 and si < slots:
				out[si] += amount(share)
	return out


static func monster_cp_mod(cp_shares: Array) -> int:
	## The monster card's counter power modifier.
	var total: int = 0
	for share: Dictionary in cp_shares:
		if BoardLocation.area_of(share.get("loc", {})) == BoardLocation.AREA_MONSTER:
			total += amount(share)
	return total


static func printed_threat(threat_shares: Array) -> int:
	## The printed part of the threat level: the monster card's printed
	## threat level plus the rage (PlayerState.get_threat_level).
	var total: int = 0
	for share: Dictionary in threat_shares:
		var kind: String = share.get("kind", "")
		var area := BoardLocation.area_of(share.get("loc", {}))
		if kind == KIND_RAGE or (kind == KIND_THREAT and area == BoardLocation.AREA_MONSTER):
			total += int(share.get("printed", 0))
	return total


static func variable_base(shares: Array, loc: Dictionary, stat: String) -> int:
	## The resolved variable printed base ("counter power / threat level X",
	## ModifierBreakdown "cp_var_base" / "threat_var_base") of the card at
	## `loc`; -1 when it is not variable.
	for share: Dictionary in shares:
		if BoardLocation.same(share.get("loc", {}), loc):
			var base := ModifierBreakdown.variable_base(share.get("entries", []), stat)
			if base >= 0:
				return base
	return -1


static func printed_cp_shares(player: PlayerState) -> Array:
	## The printed counter power total as Shares (no effects: a replay's
	## snapshot, a board with no engine numbers).
	var out: Array = []
	for i in range(8):
		var top := player.get_zone_top_card(i)
		if not top.is_empty():
			out.append(make(BoardLocation.zone(player.player_id, i), KIND_CP, top,
					int(top.get("counter_power", 0)), []))
	return out


static func printed_threat_shares(player: PlayerState) -> Array:
	## The printed threat level as Shares (see printed_cp_shares).
	var out: Array = []
	if not player.current_monster.is_empty():
		out.append(make(BoardLocation.monster(player.player_id), KIND_THREAT, player.current_monster,
				int(player.current_monster.get("threat_level", 0)), []))
	if player.rage > 0:
		out.append(make(BoardLocation.rage(player.player_id), KIND_RAGE, {}, player.rage * RAGE_THREAT, []))
	return out


static func normalize(shares: Variant) -> Array:
	## `shares` back to typed values after a JSON path (floats to ints, the
	## locations through BoardLocation.read); [] for anything but an Array.
	var out: Array = []
	if not shares is Array:
		return out
	for raw: Variant in shares:
		if not raw is Dictionary:
			continue
		var share: Dictionary = raw
		var entries: Array = share.get("entries", []) if share.get("entries") is Array else []
		ModifierBreakdown.normalize({"entries": entries})
		out.append({
			"loc": BoardLocation.read(share.get("loc")),
			"kind": str(share.get("kind", "")),
			"source": str(share.get("source", "")),
			"source_name": str(share.get("source_name", "")),
			"printed": int(share.get("printed", 0)),
			"modifier": int(share.get("modifier", 0)),
			"engages": bool(share.get("engages", true)),
			"entries": entries,
		})
	return out


static func _per_zone(cp_shares: Array, kind: String, counted: bool) -> Array[int]:
	var out: Array[int] = []
	out.resize(8)
	for share: Dictionary in cp_shares:
		if share.get("kind") != kind:
			continue
		var i := _zone_index(share)
		if i >= 0:
			out[i] += amount(share) if counted else int(share.get("modifier", 0))
	return out


static func _zone_index(share: Dictionary) -> int:
	var loc: Dictionary = share.get("loc", {})
	if BoardLocation.area_of(loc) != BoardLocation.AREA_ZONE:
		return -1
	var i := BoardLocation.index_of(loc)
	return i if i >= 0 and i < 8 else -1
