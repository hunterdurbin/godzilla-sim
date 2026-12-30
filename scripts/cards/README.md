# scripts/cards/ — card database & deck logic

## Files

| File | Role |
|---|---|
| `card_database.gd` | **Autoload `CardData`** — the card template database. Indexes the set files into `CARD_TEMPLATES`; public surface: `get_card_by_id()`, `get_main_deck()`, `get_monster_deck()`, `get_esd01_main_deck()`, printing helpers (`printing_for_format`, `get_printed_field`, `apply_printing`) |
| `sets/card_set_<set>.gd` | Per-set card data, one file per set (ebp01–05, epr, esd01–05, esc01, efc01, system) — **data only**, each exposing `CARDS: Array[Dictionary]` |
| `card_enums.gd` | `CardEnums` — all card-related enums (colors, types, traits, …) |
| `deck_validator.gd` | `DeckValidator` — static deck-legality checks (50-card main, 4-monster rank 1–4, counts of at least 1, copy limits (`copy_limit`: 4, or 50 for `unlimited_copies`), ≤10 invade-2 cards, resonance); returns translation-key errors |
| `decklist_manager.gd` | **Autoload `DecklistManager`** — `.deck` files under `user://decklists/` (subfolders = folders), per-player deck selection (`get_player_deck_entries` is a selection's serialization form, replayed by `set_player_deck_from_entries`; AT saves carry it; `selection_matches_disk(seat)` says whether a selection holds the same cards as the deck of its name on disk, false when there is none: the rematch pick marks a loaded save's edited deck "(from save)", hunterdurbin/godzilla-sim-issue-tracker#356), build/validate; all-decks clipboard bundle (`export_all_decks_text` / `plan_import` → `apply_import`, previewed in a confirm dialog: `[deck] <folder>/<name>` blocks in the single-deck format, never overwrites a saved deck: identical = skipped, different = saved as `<name> (imported)`) — how decks move between stable/unstable apps on Android/iOS/Flatpak |
| `decklog_importer.gd` | `DecklogImporter` — imports decks from Bushiroad Deck Log (EN/JP endpoints); strips `+`/`++` alt-art suffixes, prepends `E` |
| `deck_check.gd` | `DeckCheck` — the check of a deck before a match starts: readable (shape, whole-number counts, at most `MAX_ENTRIES` entries and `MAX_QUANTITY` cards per section), then legal in the format (`FormatValidator`; "" = deck-building rules only). Asked by the lobbies, the server's rooms and a rematch; its `errors` are for the deck's owner only (`shown_to_others`) |
| `format_validator.gd` | `FormatValidator` — formats (`FORMATS`: rumble_west, rumble_east, unrestricted, bulkzilla; GLOSSARY.md § Format) and per-format pool/restriction validation; `FormatValidator.get_card_limit` is the per-card copy limit (0 for a card the format bans) the deck builder shows and blocks at |
| `pools/bulkzilla_card_pool.gd` | `BulkzillaCardPool` — static allow-list spliced into the BULKZILLA format |
| `pools/card_artwork_fix_pool.gd` | `CardArtworkFixPool` — per-release artwork cache-invalidation entries consumed by `ArtworkDownloader.apply_fix_pool()` |
| `all_together/ledger.md`, `all_together/opponent_scope.gd` | The All Together opponent-scope ledger (ADR 0011, hunterdurbin/godzilla-sim-issue-tracker#215): one row per scripted card with its scope (`SINGLE` / `PICK_ANY` / `EACH` / `NONE`), status (`works` / `ruled` / `banned`) and proposed ruling. `opponent_scope.gd` (`AllTogetherOpponentScope`) is generated from the ledger by `scripts/tools/check_all_together_ledger.py --write`; `EffectModule.resolve_opponent` reads its scopes |

## Card Dictionary schema (the important keys)

Cards are plain Dictionaries, never Resources. Template keys include `id`
(base id, e.g. `EBP04-067`), `name`, `description`, `card_type`, `colors`,
`rank`, `traits`, `counter_power` (battle), `threat_level` (monster),
`invasion_icon`, `overlord` (monster, `true` for an <Overlord> card — read it via `CardUtils.is_overlord`, never a text grep), `is_base` (strategy, `true` for a <Base> card — the one source of truth: read it via `CardUtils.is_base`, and the engine's `is_base_strategy` derives from it; a script never overrides it, `check_card_base_source.py`), `effect_script` (**`res://scripts/effects/…` —
path-frozen**), `*_by_printing` variants, and mode/printing metadata.
In-game copies get per-copy instance ids (`EBP04-067_0_3`; a monster deck
card, `EBP03-011_0_m0`, in the match only: `scripts/core/README.md`) — compare
with `CardUtils.base_id(card)`.

Multiplayer JSON caveat: int enums arrive as floats on clients (deck-search
picks etc.) — re-map to the canonical dict by id, don't trust field types.

## Adding a card (checklist)

1. Add the template dict to the right `sets/card_set_<set>.gd` (new set →
   new file + add it to `_SET_SCRIPTS` in `card_database.gd` and
   `CARD_SET_FILES` in `translations/generate_card_csv.py`, and its prefix
   to `CARD_ART_SETS` in `scenes/menus/options.gd` for custom-art folders).
2. New trait? Append it to `CardTrait` in `card_enums.gd` (at the END — keeps
   existing enum ints stable), add its `trait_to_key()` case, and add the
   `STR_TRAIT_*` row to `translations/strings.csv`.
3. Read its rulings: `grep -A2 '<card id>' comprehensive_rules/qa.txt`. A
   card from a set newer than the file's `fetched` date → refresh it first
   (`comprehensive_rules/README.md`).
4. Write its effect script under `scripts/effects/<set>/` (see
   `scripts/effects/README.md`; the primitive for each card-text intent:
   `scripts/effects/PRIMITIVES.md`) and set `effect_script` in the template.
5. Check format legality in `format_validator.gd` `FORMATS` pools. A newly
   spoiled set is playable in `unrestricted` automatically (no `card_pool` =
   every card); add its prefix to a Rumble format's `include_sets` (and
   BULKZILLA's, for starter decks) only once it's released for that region.
   A starter deck's reprints that BULKZILLA lacks go in
   `BulkzillaCardPool.STARTER_REPRINTS`. A card missing from one region's pool
   goes in that format's `exclude_cards`. An errata that makes one number stand in for another
   (ESD01-016 -> EPR-004) goes in `FormatValidator.ERRATA_REPLACED_BY`
   instead: banned in every format, Unrestricted included, and the validator's
   error says which number to use instead.
   A reprint of a restricted card goes in that format's `restricted_*` lists
   by id too (Q664: a version without the annotation is the same card).
6. Regenerate trigger_map (pre-commit hook does it; never while a headless
   run is live).
7. Give it a row in `all_together/ledger.md` (scope, status, deciding
   text), then run `python3 scripts/tools/check_all_together_ledger.py --write`;
   `run_checks.sh` fails on a scripted card with no row (ADR 0011).
8. Cover it in `tests/unit/effects/cards/` (smoke picks it up automatically;
   add cluster/bespoke coverage per `classification.md`).
9. Regenerate `cards.csv` via `translations/generate_card_csv.py` (pulls
   EN name/description from card_data; JP comes from
   `translations/ja_sources/` when a source file exists).

## External parsers (update if the set-file layout changes)

- `translations/generate_card_csv.py` (regex-parses the template dicts from
  `CARD_SET_FILES`)
- `scripts/tools/check_missing_cards.sh` (greps `"id":` lines across
  `sets/card_set_*.gd`; compares vs the live API)
