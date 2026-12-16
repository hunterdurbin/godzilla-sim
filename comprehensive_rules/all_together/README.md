# comprehensive_rules/all_together/ — All Together rule sheet

The rules for the **All Together** table (3+ players; see `GLOSSARY.md`)
come from one sheet: Bushiroad's 「みんなで！ゴジカ」 ルールブック β版
("All together! Godzilla Card Game Rule Book ver. β"). The images are on
`hunterdurbin/godzilla-sim-issue-tracker#211`.

- `rules-beta-ja.txt` is the Japanese original, transcribed verbatim.
- `rules-beta.txt` is the English, the unofficial translation by Zurgil
  (Feb. 2026), transcribed verbatim.

Both files number the sheet's sections the same way: `AT-1`, `AT-1.1`, … in
sheet order. Sub-points, notes (❖ / ※) and the examples ①–③ have their own
numbers. `AT-0` is the title. The numbers are ours, not Bushiroad's.

## Citing

Cite a section as `AT-n` (e.g. "AT-5.4.2: the other opponents' cards lose
all abilities"), the way engine comments cite `rule 10.4.3`. Look one up in
either language with a trailing space, so `AT-5.4` does not also match
`AT-5.4.1`:

```
grep -A3 '^AT-5\.4\.2 ' comprehensive_rules/all_together/rules-beta.txt
grep -A3 '^AT-5\.4\.2 ' comprehensive_rules/all_together/rules-beta-ja.txt
```

## Japanese wins

The Japanese wins wherever the two disagree on wording
(`hunterdurbin/godzilla-sim-issue-tracker#211 row 3`), as for the
comprehensive rules (`../README.md` § Japanese originals). The English is
left as transcribed. Where it loses something, a `[JA: …]` line under the
section quotes the Japanese and says what it means, e.g. AT-6.2.3 (Ex. ③,
「1枚ずつ合計3枚」: one card from each opponent, three in all) and
AT-4.1.1.1 (出現 = play, not "reveal").

## Gaps

The β sheet is short and predates newer keywords such as Dominate. Wherever
it is silent, the decision table on
`hunterdurbin/godzilla-sim-issue-tracker#211` rules, cited by row:
`hunterdurbin/godzilla-sim-issue-tracker#211 row 16` (who the counter
opponent is, and when they are chosen), and so on. Everything else follows
the two-player comprehensive rules (`../rules.txt`). The per-card opponent
scope is in `docs/adr/0011-all-together-opponent-scope-per-card.md`.

When Bushiroad publishes a newer sheet, add it as a new file next to these
(keep the old one until every citation has moved), and re-check the table
rows it settles.
