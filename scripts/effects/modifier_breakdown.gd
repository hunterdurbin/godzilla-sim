class_name ModifierBreakdown
extends RefCounted

## Per-source modifier attribution for the card zoom overlay. Entries are
## plain Dictionaries so they survive var_to_bytes and the state delta codec:
##   { "stat": "cp"|"cp_double"|"threat"|"play_rank"|"zone_play_rank"|"field_rank"
##             |"cp_var_base"|"threat_var_base"|"cp_no_engage"|"cp_total",
##     "amount": int,          # signed contribution
##     "source": String,       # template id of the granting card ("" = none)
##     "source_name": String,  # display-name fallback when the tr key is missing
##     "zone": int,            # affected zone index for per-zone stats, -1 otherwise
##     "owner": int,           # player id controlling the source card, -1 unknown
##     "src_loc": Dictionary } # source card's BoardLocation (BoardLocation.NONE =
##                             # hand/self/unknown)
##
## "cp_var_base"/"threat_var_base" are variable printed BASE stats ("this
## card's counter power X is ..."): they count toward the same sums as
## modifiers (the card dict stores 0) but render unsigned as the base value,
## and are appended even when 0 (X = 0 is a real value, not "no modifier").
## "cp_total" is a battle card's "add … to your total" (zone_total_cp): the
## total's, not the card's counter power, so it has its own breakdown.
##
## "cp_no_engage" (amount 0, source = the zone's own card) marks a zone whose
## battle card cannot engage (EffectQueries.cannot_engage, 5.16.1): its
## counter power is unchanged but not added to the counter total.
##
## Only nonzero entries are ever created (append() skips zeros; the
## *_var_base and cp_no_engage kinds via append_base() are the exceptions), so
## sum(entries) always equals the corresponding EffectQueries aggregate.
##
## "cp_double" is a rule 5.19.1 doubling: a fixed increase equal to the
## counter power when the effect was first applied (ValueChange), so later
## modifiers add to it. The projected one a counter view shows before the
## counter phase (EffectQueries.get_zone_cp_breakdown) is base CP + the
## running total of the entries appended before it.


static func template_id(card_data: Dictionary) -> String:
	## Extract the template card number from an instance id.
	## "EBP01-001_1_0" -> "EBP01-001"; monster ids are already bare.
	var id: String = card_data.get("id", "")
	var parts := id.split("_")
	return parts[0] if not parts.is_empty() else id


static func entry(stat: String, amount: int, source_card: Dictionary, zone: int = -1, owner: int = -1, src_loc: Dictionary = {}) -> Dictionary:
	return {
		"stat": stat,
		"amount": amount,
		"source": template_id(source_card),
		"source_name": str(source_card.get("name", "")),
		"zone": zone,
		"owner": owner,
		"src_loc": src_loc,
	}


static func append(list: Array, stat: String, amount: int, source_card: Dictionary, zone: int = -1, owner: int = -1, src_loc: Dictionary = {}) -> void:
	## Append an entry unless the contribution is zero.
	if amount == 0:
		return
	list.append(entry(stat, amount, source_card, zone, owner, src_loc))


static func append_base(list: Array, stat: String, amount: int, source_card: Dictionary, zone: int = -1, owner: int = -1, src_loc: Dictionary = {}) -> void:
	## Like append() but keeps zero amounts — variable printed bases must stay
	## visible (X = 0 is a real value, not "no modifier").
	list.append(entry(stat, amount, source_card, zone, owner, src_loc))


static func variable_base(entries: Array, stat: String) -> int:
	## Amount of the first stat-matching entry; -1 = no variable base present.
	for e in entries:
		if e.get("stat", "") == stat:
			return int(e.get("amount", 0))
	return -1


static func variable_zone_bases(zone_breakdown: Array) -> Array:
	## Per-zone "cp_var_base" amounts (-1 for zones without a variable base).
	var out: Array = []
	for zone_entries in zone_breakdown:
		out.append(variable_base(zone_entries if zone_entries is Array else [], "cp_var_base"))
	return out


static func non_engaging_zones(zone_breakdown: Array) -> Array:
	## Per-zone bools: true where a "cp_no_engage" marker flags the zone's
	## battle card as not engaging (its counter power is not in the total).
	var out: Array = []
	for zone_entries in zone_breakdown:
		out.append(has_stat(zone_entries if zone_entries is Array else [], "cp_no_engage"))
	return out


static func zone_amounts(zone_breakdown: Array) -> Array:
	## Per-zone sums of a per-zone breakdown (8 entry lists -> 8 ints).
	var out: Array = []
	for zone_entries in zone_breakdown:
		out.append(sum(zone_entries if zone_entries is Array else []))
	return out


static func has_stat(entries: Array, stat: String) -> bool:
	for e in entries:
		if e.get("stat", "") == stat:
			return true
	return false


static func passive_terms(entries: Array, kind: String) -> Array:
	## The entries as passive terms {owner, source, kind} (GameEvents.passive_applied
	## through CheckTiming.note_passive_terms): every modifier with a source
	## card and a nonzero amount; the cp_no_engage marker is not a modifier.
	var out: Array = []
	for e: Dictionary in entries:
		if int(e.get("amount", 0)) != 0 and e.get("stat", "") != "cp_no_engage" \
				and not str(e.get("source", "")).is_empty():
			out.append(passive_term(int(e.get("owner", -1)), str(e["source"]), kind))
	return out


static func passive_term(owner_id: int, source_id: String, kind: String) -> Dictionary:
	return {"owner": owner_id, "source": source_id, "kind": kind}


static func sum(entries: Array) -> int:
	var total: int = 0
	for e in entries:
		total += int(e.get("amount", 0))
	return total


static func hand_entries(eh: EffectHandler, player_id: int, card: Dictionary) -> Array:
	## All entries for a card held in hand: global play-rank sources, strategy
	## hand-rank sources (strategy cards only), per-zone stacking modifiers,
	## and the placement-independent counter-power preview. The play_rank +
	## strategy portion matches GameSession.compute_hand_rank_mods and the cp
	## entry matches compute_hand_power_mods, so the panel agrees with the
	## hand badges.
	var out: Array = eh.queries.get_play_rank_breakdown(player_id, card)
	if card.get("card_type") == CardEnums.CardType.STRATEGY:
		out.append_array(eh.queries.get_strategy_hand_rank_breakdown(player_id, card))
	out.append_array(eh.queries.get_zone_play_rank_breakdown(player_id, card))
	append(out, "cp", eh.queries.get_hand_cp_preview(player_id, card), card, -1, player_id)
	var var_base_cp: int = eh.queries.get_hand_variable_base_cp(player_id, card)
	if var_base_cp >= 0:
		append_base(out, "cp_var_base", var_base_cp, card, -1, player_id)
	return out


# --- Board views (every CP / threat number the board shows) ---
#
# The board shows each player's numbers as of a counter: their CP as of
# their own counter phase (the counter they will make), their threat as of
# the opponent's (the counter it will face) — RulesEngine.counter_numbers'
# view. Labels, badges and zoom breakdowns all read through these, so they
# agree in any phase or turn.


static func in_cp_view(q: EffectQueries, pid: int, query: Callable) -> Variant:
	## Run a CP query for `pid` in the board's CP view (pid's counter phase).
	return q.in_counter_view(pid, query)


static func in_threat_view(q: EffectQueries, pid: int, query: Callable) -> Variant:
	## Run a threat query for `pid` in the board's threat view (an opponent's
	## counter phase: the next player's, at Head-to-head the opponent's).
	return q.in_counter_view(q.game_state.next_player(pid), query)


static func counter_labels(q: EffectQueries, players: Array[PlayerState]) -> Dictionary:
	## The board's counter numbers per player, one entry per seat each:
	##   "cp"     — CP label modifier over the printed total (non-engaging
	##              cards' counter power subtracted);
	##   "threat" — threat label modifier (threat_label_mod);
	##   "zone_cp", "strategy_cp", "monster_cp" — the CP badges.
	## The badges sum to the label except for a non-engaging card's counter
	## power (non_engaging_zones), which counter_numbers subtracts on top,
	## and a battle card's "add … to your total" (EffectQueries.
	## get_zone_total_cp_modifiers, EBP05-022), whose badge reads
	## zone_total_cp instead. Immunity and prevention stay out. Zeros for a
	## null `q`. Every seat of an All Together table too
	## (hunterdurbin/godzilla-sim-issue-tracker#233): a total doesn't depend
	## on whom it counters, so each player's CP is read against the next
	## player, and each threat as the next player's counter will face it
	## (in_threat_view) — at Head-to-head, the opponent both ways.
	var seats := players.size()
	var out := {"cp": [], "threat": [], "zone_cp": [], "strategy_cp": [], "monster_cp": []}
	for _seat in range(seats):
		out["cp"].append(0)
		out["threat"].append(0)
		out["zone_cp"].append([])
		out["strategy_cp"].append([])
		out["monster_cp"].append(0)
	if not q:
		return out
	for pid in seats:
		var me := players[pid]
		var our_counter := RulesEngine.counter_numbers(q, me, players[q.game_state.next_player(pid)])
		out["cp"][pid] = int(our_counter["total_cp"]) - me.get_total_counter_power()
		out["threat"][pid] = threat_label_mod(q, pid)
		var badges: Dictionary = in_cp_view(q, pid, func() -> Dictionary: return {
			"zone_cp": q.get_zone_cp_modifiers(pid),
			"strategy_cp": q.get_strategy_cp_modifiers(pid),
			"monster_cp": q.get_monster_cp_modifier(pid),
		})
		for key in badges:
			out[key][pid] = badges[key]
	return out


static func threat_label_mod(q: EffectQueries, pid: int) -> int:
	## `pid`'s threat label modifier alone — counter_labels' "threat" (the
	## effect_threat of the opponent's counter_numbers) without the CP sum.
	if not q:
		return 0
	return in_threat_view(q, pid, func() -> int: return q.get_threat_level_modifier(pid))


static func zone_total_cp(q: EffectQueries, pid: int) -> Array:
	## `pid`'s battle cards' "add … counter power to your total" (EffectQueries.
	## get_zone_total_cp_modifiers, EBP05-022) in the board's CP view, as a
	## per-zone breakdown: 8 lists, each one "cp_total" entry sourced by the
	## zone's top card, or empty. The total's, not the card's counter power,
	## so it stays out of zone_cp; the board badges it on the card.
	var mods: Array = in_cp_view(q, pid, func() -> Array: return q.get_zone_total_cp_modifiers(pid))
	var player := q.game_state.players[pid]
	var out: Array = []
	for i in range(8):
		var zone_entries: Array = []
		append(zone_entries, "cp_total", int(mods[i]), player.get_zone_top_card(i), i, pid, BoardLocation.zone(pid, i))
		out.append(zone_entries)
	return out


static func build_all(eh: EffectHandler, gs: GameState, viewer_id: int,
		board: Dictionary = {}) -> Dictionary:
	## Pack every breakdown for the multiplayer state broadcast: build_board's
	## (pass it in to share one pass across viewers) plus the hand entries,
	## which are viewer-only ([] for the opponent) — hands are stripped from
	## the state message for the same privacy reason.
	var out: Dictionary = (board if not board.is_empty() else build_board(eh, gs)).duplicate()
	var hand: Array = []
	for pid in range(2):
		var hand_cards: Array = []
		if pid == viewer_id:
			for card in gs.players[pid].hand:
				hand_cards.append(hand_entries(eh, pid, card))
		hand.append(hand_cards)
	out["hand"] = hand
	return out


static func build_board(eh: EffectHandler, gs: GameState) -> Dictionary:
	## The viewer-independent breakdowns of build_all: zone CP, zone total CP
	## bonuses (zone_total_cp), field rank, threat, monster CP and strategy
	## CP per player, in the board's views.
	var zone_cp: Array = []
	var zone_total: Array = []
	var field_rank: Array = []
	var threat: Array = []
	var monster_cp: Array = []
	var strategy_cp: Array = []
	for pid in range(2):
		var player := gs.players[pid]
		var q: EffectQueries = eh.queries
		field_rank.append(q.get_field_rank_breakdown(pid))
		threat.append(in_threat_view(q, pid, func() -> Array: return q.get_threat_level_breakdown(pid)))
		zone_cp.append(in_cp_view(q, pid, func() -> Array: return q.get_zone_cp_breakdown(pid)))
		zone_total.append(zone_total_cp(q, pid))

		var monster_entries: Array = []
		var monster_mod: int = in_cp_view(q, pid, func() -> int: return q.get_monster_cp_modifier(pid))
		append(monster_entries, "cp", monster_mod, player.current_monster, -1, pid, BoardLocation.monster(pid))
		monster_cp.append(monster_entries)

		var strategy_slots: Array = []
		var strategy_mods: Array = in_cp_view(q, pid, func() -> Array: return q.get_strategy_cp_modifiers(pid))
		for si in range(strategy_mods.size()):
			var slot_entries: Array = []
			if si < player.strategy_zones.size():
				append(slot_entries, "cp", int(strategy_mods[si]), player.strategy_zones[si], -1, pid, BoardLocation.strategy(pid, si))
			strategy_slots.append(slot_entries)
		strategy_cp.append(strategy_slots)
	return {
		"zone_cp": zone_cp,
		"zone_total_cp": zone_total,
		"field_rank": field_rank,
		"threat": threat,
		"monster_cp": monster_cp,
		"strategy_cp": strategy_cp,
	}


static func collect(breakdowns: Dictionary, player_id: int, location: String, index: int) -> Array:
	## Select the entries relevant to one zoomed card from a packed
	## breakdown dict (client path; the host builds entries directly).
	var out: Array = []
	match location:
		"zone":
			out.append_array(_indexed(breakdowns, "zone_cp", player_id, index))
			out.append_array(_indexed(breakdowns, "zone_total_cp", player_id, index))
			out.append_array(_indexed(breakdowns, "field_rank", player_id, index))
		"monster":
			out.append_array(_per_player(breakdowns, "monster_cp", player_id))
			out.append_array(_per_player(breakdowns, "threat", player_id))
		"strategy":
			out.append_array(_indexed(breakdowns, "strategy_cp", player_id, index))
		"hand":
			out.append_array(_indexed(breakdowns, "hand", player_id, index))
	return out


static func zoom_entries(eh: EffectHandler, player_id: int, location: String, index: int) -> Array:
	## The entries collect() would select for one zoomed card, built on demand
	## from the effect handler (host/solo path; clients read the broadcast).
	## Same views and order as build_board, so both list the same lines.
	var q: EffectQueries = eh.queries
	var player: PlayerState = q.game_state.players[player_id]
	var out: Array = []
	match location:
		"zone":
			if index >= 0 and index < 8:
				var zone_cp: Array = in_cp_view(q, player_id,
						func() -> Array: return q.get_zone_cp_breakdown(player_id))
				out.append_array(zone_cp[index])
				out.append_array(zone_total_cp(q, player_id)[index])
				out.append_array(q.get_field_rank_breakdown(player_id)[index])
		"monster":
			var monster_mod: int = in_cp_view(q, player_id,
					func() -> int: return q.get_monster_cp_modifier(player_id))
			append(out, "cp", monster_mod, player.current_monster, -1, player_id, BoardLocation.monster(player_id))
			out.append_array(in_threat_view(q, player_id,
					func() -> Array: return q.get_threat_level_breakdown(player_id)))
		"strategy":
			var mods: Array = in_cp_view(q, player_id,
					func() -> Array: return q.get_strategy_cp_modifiers(player_id))
			if index >= 0 and index < mods.size() and index < player.strategy_zones.size():
				append(out, "cp", int(mods[index]), player.strategy_zones[index], -1, player_id, BoardLocation.strategy(player_id, index))
		"hand":
			if index >= 0 and index < player.hand.size():
				out = hand_entries(eh, player_id, player.hand[index])
	return out


static func normalize(breakdowns: Dictionary) -> Dictionary:
	## Cast every entry's amount/zone back to int. Binary sync preserves ints,
	## but JSON-based paths (tooling, replays) coerce them to floats — same
	## armor the rest of the client state receive applies.
	for key in breakdowns:
		_normalize_value(breakdowns[key])
	return breakdowns


static func _normalize_value(value: Variant) -> void:
	if value is Array:
		for item in value:
			_normalize_value(item)
	elif value is Dictionary and value.has("amount"):
		value["amount"] = int(value.get("amount", 0))
		value["zone"] = int(value.get("zone", -1))
		value["owner"] = int(value.get("owner", -1))
		if value.has("src_loc"):
			value["src_loc"] = BoardLocation.read(value["src_loc"])


static func _per_player(breakdowns: Dictionary, key: String, player_id: int) -> Array:
	var per_player: Array = breakdowns.get(key, [])
	if player_id < 0 or player_id >= per_player.size():
		return []
	var entries: Variant = per_player[player_id]
	return entries if entries is Array else []


static func _indexed(breakdowns: Dictionary, key: String, player_id: int, index: int) -> Array:
	var per_player := _per_player(breakdowns, key, player_id)
	if index < 0 or index >= per_player.size():
		return []
	var entries: Variant = per_player[index]
	return entries if entries is Array else []
