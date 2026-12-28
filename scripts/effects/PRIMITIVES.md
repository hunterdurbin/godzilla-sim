# scripts/effects/ — primitives by card text

The primitive a card script uses for each card-text intent: an EffectHandler
method, or where a row says so a CardEffect virtual or a declaration key
(`<METHOD>_ABILITIES`, README.md § Per-card scripts).
The rules a card script follows are in [README.md](README.md) § Per-card
scripts. A new primitive gets a row here (`CODING_STANDARDS.md`).

Primitives for the common intents:

| Card text | Primitive |
|---|---|
| "<Destroy> this card / that card" | `destroy_zones` (+ the `destroy_zone_target(s)` prompt variants; a prompt offers cards that cannot be destroyed too and the destroy stops at their protection, Q804 — never pre-filter by `can_destroy_card`) |
| "<Destroy> N of your opponent's battle cards" on a `PICK_ANY` card (each card picked may belong to any opponent in the pool, AT-6.2.3; README.md § "Your opponent" at an All Together table) | `destroy_zone_target_among` / `destroy_zone_targets_among(pid, ctx.opponents, filter, count, prompt, up_to)`: `filter` takes (card, owner_id); per pick the board (`choose_opponent`, while more than one has a valid card), then the zone. One target (Head-to-head) = `destroy_zone_target(s)` |
| "both players" / "each player" on an `EACH` card (AT-6.2.1) | `ctx.you_and_opponents()` (the owner and the opponent pool, seat order); "each of your opponents": `ctx.opponents` |
| "up to X" where the card fixes which ones (e.g. "starting with the lowest-numbered zone") — rule 1.3.6, 0 is legal | `choose_up_to_count` (a `select_choice` of "N" … "0"; the bot takes the most), then act on that many. Up to X *chosen* targets: the `up_to` of `destroy_zone_targets` |
| "play ... from your discard pile / hand / deck" (overloads, fires <Enter>) | `play_from_discard`, `play_battle_card_from_hand`, `play_battle_card_from_deck` (`stack_on_top` for "play it on top of") |
| "choose a card in your hand" (card stays put) / take it / discard it | `choose_hand_card` / `take_hand_card` / `select_hand_card` |
| "choose a card in your discard pile" (card stays put) / take it out | `choose_discard_card` / `search_discard` |
| "move this card / a battle card to a zone" | `move_zone_stack` (overloads), `swap_zones` |
| "place <card> under this card" (from the discard pile too: "if you sent …, place it underneath this card") | `place_card_under_zone` |
| "place <cards> from your discard pile / monster deck under your monster card" / "underneath this card" (the monster) | `place_cards_under_monster` (bottom of the invading monster's stack; no Leave, fires nothing, logs one line; the stack survives a monster play on top) |
| "add <card> to your hand" / "return it from your discard pile to your hand" | `add_card_to_hand(s)` / `return_discard_to_hand` (fires on_card_returned_from_discard) |
| "send it to your discard pile" (already out of the deck, e.g. revealed) / "discard your (entire) hand" | `discard_cards` / `discard_hand_to(pid, 0)`. Both log one line. Every discard from hand (Gain Rage, invasion cost, effects) goes through the engine-internal `CardMover.discard_from_hand(pid, cards, cause)`, which fires all discard watchers in one batch; card scripts reach it through `select_hand_card` / `discard_hand_to`, never `take_hand_card` + `discard_cards` |
| "search your deck for …, then shuffle your deck" / "you may search your deck for …" | `search_deck` / `may_search_deck` (asks "Search your deck?" first; declined, there is no search and no shuffle). Both return the card taken out of the shuffled deck, {} for none |
| "look at the top N cards, put any number on top in any order, send the rest to your discard pile" | `arrange_deck_top` |
| "reveal the top N cards of your deck" (the card's own select prompt shows them) / with a reveal overlay | `take_deck_top` / `reveal_deck_top` |
| "reveal it / them" (a searched or hand card: "search your deck for X, reveal it, add it to your hand", "reveal 1 card from your hand and place it on the bottom of your deck") | `reveal(cards)` before the move. The log names a card moving hidden → hidden (deck / hand ↔ hand / deck) only when it was revealed or came from a public area; otherwise it only counts it, for both players (GLOSSARY "Log entry"). `take_deck_top`, `reveal_deck_top`, `search_and_discard_deck_top`, `reveal_deck_top_add_to_hand` and `reveal_cards` reveal already; a search with no "reveal" in its text calls no `reveal` |
| "add up to 1 red battle card and up to 1 blue battle card among them" (a limit per colour on one pick) | `select_cards_from_pool` with `const PICK_COLOR_LIMITS := {CardEnums.CardColor.RED: 1, CardEnums.CardColor.BLUE: 1}` in the card's script (`PickLimits`: the overlay offers by it, the host judges a remote player's pick by it) |
| "reveal the top N cards, add 1 <card> from among them to your hand, return the rest and shuffle" | `reveal_deck_top_add_to_hand` |
| "a battle card with <Revenge>" | `card_has_revenge` |
| "if you have a <Base> in play" / "a rank 1 strategy card in play" | `ctx.owner.has_strategy_in_play_matching(CardUtils.is_base)` / `ctx.owner.has_strategy_in_play_matching(CardUtils.rank_is.bind(1))` (PlayerState: works in `bot_can_fulfill_*` too, which get no EffectHandler) |
| "a card with <Base>" (any zone, e.g. the discard pile) / "this card has <Base>" (12.9) | `CardUtils.is_base(card)`, the template's `is_base` flag; never read the flag directly, never override `is_base_strategy` (`check_card_base_source.py`) |
| "rank 1 strategy cards in your discard pile" (count) | `CardUtils.count(pile, CardUtils.is_strategy_of_rank.bind(1))` |
| "if this card is in the same column as your opponent's monster card" (4.4.5.4) | `is_in_opponent_monster_column(ctx)` (CardEffect helper over `find_zone_of_card` + `get_opponent_column_zones`) |
| "zones adjacent to this card / that zone" (4.4.5.2: your zone 8 and your opponent's zone 8 are adjacent too) | `get_adjacent_zone_refs(player_id, zone_idx, opponent_ids)`, a list of (player, zone) pairs (`Vector2i(player_id, zone_idx)`), when the text names no side ("all green battle cards", EBP05-041); `opponent_ids` are the opponents the effect resolves against — `[ctx.opponent.player_id]`, or the pool's ids for an `EACH` effect — and zone 8 reaches each one's zone 8 (pairwise geometry, hunterdurbin/godzilla-sim-issue-tracker#211 row 9). Use `get_adjacent_zones(zone_idx)` (the same player's zones only) when it reads "your …" or "your opponent's …" (Japanese text by default, `comprehensive_rules/README.md`). A counter-power bonus to another player's zone is a `Vector2i` key in `get_field_cp_modifiers` |
| "choose 1 of your opponent's zones. <Destroy> all of your opponent's / all battle cards in that zone and zones adjacent to it" | `destroy_zone_and_adjacent(pid, opponent, zones, prompt, whose, max_rank)`. `whose` is required: `CardEnums.Whose.OPPONENTS` / `YOURS` / `ANY` (EBP01-064: ANY also reaches your zone 8). A card using ANY also overrides `get_bot_destroy_whose` |
| "<Destroy> 1 of your opponent's lowest-rank battle cards" | `get_lowest_field_rank` (-1: none), then `destroy_zone_target` filtered to `ctx.field_rank(card, pid) == lowest` |
| "the number of different colors among battle cards in your zones / discard pile" | `CardUtils.count_distinct_colors(ctx.owner.get_battle_cards_matching(CardUtils.is_battle))` / `(ctx.owner.discard_pile, CardUtils.is_battle)` |
| "add the counter power of <that battle card>" | `zone_counter_power` |
| "return the rest to your deck and shuffle it" / "then shuffle your deck" | `shuffle_cards_into_deck` |
| "put this card under <card> in your zones" | `move_zone_card_under_zone` (a Move: fires on_zone_changed) |
| "add all cards under this card to your hand" | `return_cards_under_top_to_hand` (sync — safe in replacement hooks) |
| "play / put into play / place … and activate a strategy card" (from deck, discard or hand; 5.9.1 activate = play) | `play_strategy_from_effect` (refuses while the opponent locks strategy plays, EBP02-070 / Q354, and the card remains where it was: choose a hand or discard card with `choose_hand_card` / `choose_discard_card`, not `take_hand_card` / `search_discard`; a `search_deck` card goes back into the deck) |
| "place a card from your strategy zone under <card>" | `move_strategy_card_under_zone` |
| "place <battle cards in your zones> underneath this card, keeping them stacked" (a strategy card; neither a Move nor a Leave — GLOSSARY: Place under a strategy card) | `place_battle_cards_under_strategy` (stacks kept in `PlayerState.stacks_under_strategy`, keyed by the strategy card's instance id; public, saved and synced) |
| "play each battle card underneath it, keeping them stacked (you choose the zones)" | `play_stacks_under_strategy` (`EnterZone.enter_stack`: rule legality only, the top card's own play condition and required zones included; its <Enter> fires; a stack with no legal zone goes to the discard pile) |
| "you have N strategy zones" | `ensure_strategy_zone_count` |
| "move your monster" | `advance_monster_to_zone`, `retreat_monster_to_zone`, `teleport_monster` |
| "reduce <player>'s <Rage> by N" (the effect controller is the reducer — prevention judges it, docs/adr/0008; a Rage floor stops it) | `reduce_rage` |
| "halve <player>'s <Rage>, rounding up" (5.19.2: a decrease by half the Rage now, rounded down; 5.19.2.1: a Rage floor stops it there, prevention applies) | `reduce_rage_by_half` |
| "set <player>'s <Rage> to 0" (5.19.3: a decrease by the Rage now — floors and prevention apply) | `set_rage_to_zero` |
| "for the rest of the turn, double the counter power of <battle cards>" (5.19.1: a fixed increase equal to the counter power when it resolves; later modifiers add, not double) | `double_counter_power_for_turn` |
| "this card gains +N counter power for the rest of the turn" / "this card cannot be countered by N or lower counter power this turn" (any "until end of turn" modifier an ability applies) | `apply_lasting_modifier(pid, card, LastingModifier.Stat.X, amount, LastingModifier.Duration.END_OF_TURN)` — the engine stores it on the card, logs it, ends it at the end of the turn (7.5.6) or when a battle card leaves the zones (10.8.2). A new modifier kind is a new `Stat` with its read in EffectQueries, never a member var (`check_card_lasting_state.py`) |
| "each player returns all cards in their hand to their deck and shuffles it" (not a discard) | `shuffle_hand_into_deck` (one log line with the count) |
| "draw N cards" | `draw_cards` (the opponent's `on_opponent_draw` watchers enter standby with the drawing effect's card, EBP05-046; `check_card_mutations.py` flags `ctx.owner.draw_cards(`) |
| "send all cards underneath this card to your discard pile" | `send_cards_under_top_to_discard` (no Leave, fires nothing) |
| "add +N counter power to your total" (a battle card) | `get_total_cp_modifier` on the card — the total's, not the card's counter power (EffectQueries.get_zone_total_cp_modifiers; its own `TotalBreakdown` Share: the board badges and chips it, Max Counter reads `zone_total_mods`) |
| "This ability can only activate once per turn" | `"once_per_turn": true` in the method's `<METHOD>_ABILITIES` (any automatic method; TriggerGate): CheckTiming records the activation (`CheckTiming.note_ability_activated`, also on the on-the-spot Rage-reset and on_destroy paths) |
| "… Then, …" (5.20.1.1: rule actions are performed when the effect reaches "Then,") | `reach_then()` at that point — sync, never prompts; the crush and illegal cards run, their abilities wait in standby for the check timing after the effect. `check_card_then_rule.py` holds every scripted card with "Then," in its text to it |
| "you win the game" / "you lose the game" (1.2.4) | `win_game(pid, reason_key)` / `lose_game(pid, reason_key)`: the game ends while the effect resolves. Who wins a loss is the engine's (`RulesEngine.winner_when_player_loses`): the opponent at Head-to-head, the turn player at an All Together table, where nobody is eliminated (hunterdurbin/godzilla-sim-issue-tracker#211 row 18). Never emit `game_state.game_over` from a card script |
