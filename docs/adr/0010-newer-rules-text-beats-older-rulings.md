---
status: accepted
---

# Newer comprehensive-rules text beats an older official Q&A ruling

Until now the project let every official Q&A ruling override the rules text. Then a rules update contradicted rulings that were already published. Comprehensive rules v1.3 (English, 2026-12-01) and ver. 1.06 (Japanese, 2026-11-02) define adjacency in 4.4.5.2: "Zones that are “adjacent” means that they are either a player’s pair of zones that have zone numbers that differ by 1, a player’s pair of zones that are in front of or behind each other (4.4.5.1), or a player’s zone 8 and their opponent’s zone 8." Two older rulings say the two boards never touch:

- Q128 (2025/06/13): "Q: Are the opponent's zones considered as adjacent zones? A: No, they are not. However, zone 8 is adjacent to the opponent's side, so a Monster Card in zone 8 can reach the opponent's zones by advancing."
- Q565 (2026/07/04) [EBP04-012, EBP04-082]: "Q: What exactly are “all adjacent zones”? A: For example, if this card is in Zone 8, it refers to both Zones 3 and 7. If it is in Zone 1, it refers only to Zone 2."

We decided that when a newer comprehensive-rules version contradicts an older ruling, the newer rules text wins. A ruling still beats the rules text it was written against, and any ruling newer than the rule it contradicts. Wherever code depends on such a conflict, it cites the rule number and the Q number, both verbatim. A rules revision is the publisher's latest statement of the game, and its rulings page is not always updated to match. Siding with the older ruling would lock in text the publisher has since rewritten. So the engine now treats your zone 8 and the opponent's zone 8 as adjacent: `CardEffect.get_adjacent_zone_refs` returns (player, zone) pairs (hunterdurbin/godzilla-sim-issue-tracker#193).

**Consequences:** each card still decides whose cards an "adjacent" effect reaches. "Your opponent's battle cards" never reaches your own zone 8, even when it is adjacent. A ruling that only reads the card text, such as Q356 for FC01-001 ("if this card is in Zone 8, it refers to Zones 3 and 7"), is not overridden by this decision when the card's text already limits it to your own zones. When a rules update lands, check its changed rules against the rulings that cite them (`comprehensive_rules/qa.txt`, `qa-ja.txt`).
