# scenes/deck_builder/ — deck building & selection

| File | Role |
|---|---|
| `DeckBuilder.tscn` / `deck_builder.gd` | The full deck editor: card pool browsing/filtering (search grammar in `CardSearch`, `scripts/util/card_search.gd`, shared with the F4 board editor; it and the sort by name use the card names of the shown language, hunterdurbin/godzilla-sim-issue-tracker#404, and it the card text of the shown language too, hunterdurbin/godzilla-sim-issue-tracker#426), deck stats, validation (`DeckValidator` / `FormatValidator`), Deck Log import (`DecklogImporter`), save to `DecklistManager` |
| `DeckSelect.tscn` / `deck_select.gd` | Reusable deck picker — embedded by MainMenu and every lobby scene |
| `deck_list_view.gd` | Deck/folder listing widget (uses `folder_picker_dialog.gd` for moves); optional `from_save_deck` pinned entry (a deck not on disk as saved: its row selects as `FROM_SAVE_KEY`, not its name, so it can sit beside a disk deck of the same name; never remembered as the last pick), and `empty_text_key` for the picker button's text while nothing is selected (the rematch pick uses "(Select a deck)"; hunterdurbin/godzilla-sim-issue-tracker#356) |
| `deck_row.gd` | One row in the deck list |
| `folder_picker_dialog.gd` | Folder-choice dialog for organizing decks |
| `bot_pool_view.gd` | Bot deck-pool weighting view (feeds `GameSettings.pick_weighted_random_deck()`) |

Flow: `MainMenu → DeckBuilder` (edit) and back; `DeckSelect` is embedded,
not navigated to. Deck files live in `user://decklists/` as `.deck`
(subfolders = folders) — all persistence goes through the `DecklistManager`
autoload (`scripts/cards/README.md`).
