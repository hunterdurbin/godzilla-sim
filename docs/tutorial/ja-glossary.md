# Tutorial step text — Japanese glossary

The terms used in the Japanese (`ja`) column of the `STR_TUTORIAL_LNN_STEP_MM`
rows of `translations/strings.csv`
(hunterdurbin/godzilla-sim-issue-tracker#200). **Draft for maintainer
review**: the maintainer checks the Japanese before it is final.

Sources: `comprehensive_rules/rules-ja.txt` (ver. 1.06; the line number is
where the term is defined or first used), `comprehensive_rules/qa-ja.txt`,
the Japanese card text in `translations/cards.csv` (`ja` column), and the
game's own `ja` UI strings in `translations/strings.csv` where the step
names a button the player presses. A rules term wins over an older UI
string (see "UI strings that disagree with the rules" below).

## Rules terms

| English | Japanese | Source |
|---|---|---|
| invading monster | 進攻怪獣 | rules-ja.txt:272 (3.3) |
| your monster (short form) | あなたの怪獣 | card text: あなたの怪獣カード (e.g. `CARD_ESD01-009_DESC`) |
| zone / zone N | エリア / エリアN | rules-ja.txt:385 (4.4), 4.4.4.1 |
| zone number | エリア番号 | rules-ja.txt:4.4.3 |
| zone N or beyond | エリアN以降 | rules-ja.txt:409 (4.4.5.3); card text `CARD_ESD01-009_DESC` |
| adjacent zones / zones next to it | 隣接エリア / 隣接して | rules-ja.txt:402 (4.4.5.2); `CARD_ESD02-015_DESC` |
| same column | 同じ縦列 | rules-ja.txt:423 (4.4.5.4); PR-004 放射熱線 text |
| field | フィールド | rules-ja.txt:381 (4.3) |
| strategy zone | 戦略カード置き場 | rules-ja.txt:451 (4.5) |
| monster deck | 怪獣デッキ | rules-ja.txt:457 (4.6); UI `STR_GB_MONSTER_DECK` |
| deck (the pile you draw from) | 山札（デッキ） | rules-ja.txt:471 (4.8); the board labels it デッキ (`STR_GB_DECK`), so Lesson 01 gives both |
| hand | 手札 | rules-ja.txt:478 (4.9) |
| discard pile | 捨て札 | rules-ja.txt:487 (4.10) |
| monster / battle / strategy card | 怪獣カード / 交戦カード / 戦略カード | rules-ja.txt:164 (2.2) |
| card type | カード種別 (callout: カードの種類) | rules-ja.txt:164 (2.2) |
| rank | 等級 | rules-ja.txt:172 (2.3) |
| monster rank I–V | 等級Ⅰ～Ⅴ (Roman numeral characters) | rules-ja.txt:175 (2.3.2.1); card text 等級Ⅳ以上 (`CARD_ESD02-012_DESC`) |
| trait / 《Godzilla》 | 特徴 / 《ゴジラ》 | rules-ja.txt:187 (2.5), 2.5.3 |
| colour / white | 色 / 白 | rules-ja.txt:113 (2.4) |
| threat level | 脅威度 | rules-ja.txt:199 (2.6); UI `STR_PB_THREAT` |
| counter power | 撃退力 | rules-ja.txt:201 (2.7) |
| total counter power | 合計撃退力 | rules-ja.txt:7.4.3 |
| invasion icon | 進攻アイコン | rules-ja.txt:203 (2.8) |
| (footprint) | 足跡型のアイコン | qa-ja.txt:49 |
| reminder text | 注釈文 | rules-ja.txt:211 (2.9.2) |
| rage | 怒り | rules-ja.txt:292 (3.4) |
| gain rage | 怒りの獲得 | rules-ja.txt:858 (8.4) |
| play (a battle / monster card) | 出現させる | rules-ja.txt:600 (5.11), 845 (8.2), 862 (8.5) |
| activate (a strategy card) | 発動する | rules-ja.txt:590 (5.9), 850 (8.3) |
| an ability happens / triggers | 発動する | rules-ja.txt:10.1.1.1.1; card text (…破壊されたら発動) |
| one monster play per turn | 1ターンに1回 | rules-ja.txt:870 (8.5.2) |
| invade | 進攻（する） | rules-ja.txt:871 (8.6), 5.14 (never 侵攻) |
| advance / retreat | 前進 / 後退 | rules-ja.txt:642 (5.13) |
| counter / countered | 撃退する / 撃退される | rules-ja.txt:692 (5.15) |
| pushed back (by a counter) | 後ろのエリアへ戻される | rules-ja.txt:5.15.1.1 (後のエリア) |
| destroy | 破壊する | rules-ja.txt:626 (5.12) |
| draw | 引く | rules-ja.txt:519 (5.4) |
| search the deck | 山札から探す | rules-ja.txt:578 (5.8) |
| stack on top / top card | 重ねる / 一番上のカード | rules-ja.txt:3.2, 259 (3.2.3.1) |
| replace a battle card by playing another on top | 交戦カードの上に別の交戦カードを出現させて置き換える | rules-ja.txt:1340 (11.5 重複カード処理) |
| victory through invasion | 進攻勝利 | rules-ja.txt:656 (5.13.1.1.2.1) |
| victory through countering | 撃退勝利 | rules-ja.txt:709 (5.15.1.2.2) |
| start / main / counter / end phase | スタートフェイズ / メインフェイズ / 撃退フェイズ / エンドフェイズ | rules-ja.txt:787, 799, 807, 818 (7.2–7.5) |
| ability is on / off | 有効 / 無効 | rules-ja.txt:10.3; 1376 (12.4.2) |
| same as or higher than | 以上 | rules-ja.txt:1453 (12.10.2) |
| the opponent | 相手 | rules-ja.txt passim |

## Keywords

The step text writes them as the Japanese cards print them (full-width
digits inside 【覚醒４】【進化５】, Roman numerals in 【強襲Ⅰ】), so the
dialog matches the card the step enlarges.

| English | Japanese | Source |
|---|---|---|
| 【Enter】 | 【出現時】 | rules-ja.txt:1352 (12.2) |
| 【When Invading】 | 【進攻時】 | rules-ja.txt:1360 (12.3) |
| 【Awakening 4】 | 【覚醒４】 | rules-ja.txt:1371 (12.4); `CARD_ESD01-009_DESC` <覚醒４> |
| 【Burst 1】 / 【Burst 2】 | 【強襲Ⅰ】 / 【強襲Ⅱ】 | rules-ja.txt:1383 (12.5); `CARD_ESD01-005_DESC` <強襲Ⅰ>, `CARD_ESD01-006_DESC` <強襲Ⅱ> |
| 【Evolution 5】, evolve | 【進化５】, 進化 | rules-ja.txt:1402 (12.6), 716 (5.17); `CARD_ESD02-007_DESC` <進化５> |
| 【Revenge】 | 【逆襲】 | rules-ja.txt:1416 (12.7) |
| 【Dominate】 | 【圧倒】 | rules-ja.txt:1453 (12.10) |

## Card names

From the `ja` column of `translations/cards.csv`; where that is empty, from
the card's Japanese Q&A header in `qa-ja.txt` or its Japanese source text.
The English step text shortens some names (no year); the Japanese follows it.

| English | Japanese | Source |
|---|---|---|
| Godzilla(1992) / (1993) / (1994) / (1995) / (2023) | ゴジラ(1992) / (1993) / (1994) / (1995) / (2023) | cards.csv `ESD02-003/005/004/006`, `ESD01-006` |
| Super-X | スーパーX | cards.csv `ESD02-009` |
| Mechagodzilla, Mechagodzilla(1993) | メカゴジラ, メカゴジラ(1993) | cards.csv `ESD02-012` |
| Destoroyah Perfect Form | デストロイア完全体 | cards.csv `ESD02-013` |
| Burning Godzilla's Rampage | バーニングゴジラ暴走 | cards.csv `ESD02-015` |
| The Legend of Infant Island | インファント島の伝説 | cards.csv `ESD02-014` |
| Heat Ray | 放射熱線 | ESD01-016 has no `ja`; the Japanese starter deck prints it as PR-004 放射熱線 (cards.csv `EPR-004`, `ja_sources/sd01_card_effects_ja.txt`) |
| Shinseimaru | 新生丸 | cards.csv `ESD01-008` |
| Reinforcements | 援軍 | cards.csv `ESD01-009` |
| Operation Wadatsumi | 海神作戦 | cards.csv `ESD01-015` |
| Mothra(larva) | モスラ幼虫 | cards.csv `ESD02-007` モスラ幼虫(1992) |
| Mothra(imago)(1992), Mothra(imago) | モスラ成虫(1992), モスラ成虫 | cards.csv `ESD02-010` |
| Dorat | ドラット | cards.csv `EBP02-058`; qa-ja.txt Q705 (SD05-003) |
| King Ghidorah(1991) | キングギドラ(1991) | cards.csv `EBP02-047`; qa-ja.txt Q704 (SD05-001) |
| Godzillasaurus | ゴジラザウルス | cards.csv `EBP02-059`; qa-ja.txt Q691 (SD05-004) |
| Humanity's Crime and Punishment | 「人類の罪と罰。」 | ESD03-008 has no `ja`; qa-ja.txt Q651 (SD03-008 ： 人類の罪と罰。). The name ends in 。, so the step quotes it in 「」 (rules 2.1.3) |
| traits 《Godzilla》《Mothra》《King Ghidorah》 | 《ゴジラ》《モスラ》《キングギドラ》 | card text `CARD_ESD02-007_DESC`, `CARD_EBP02-058_DESC` |

## Buttons the steps name

As the board's `ja` UI renders them, so the step names what the player sees.

| English button | Japanese | Key |
|---|---|---|
| Play Monster | 怪獣出現 | `STR_GB_PLAY_MONSTER` |
| Strategy | 戦略 | `STR_GB_PLAY_STRATEGY` |
| Gain Rage | 怒り獲得 | `STR_GB_GAIN_RAGE` |
| Invade | 進攻 | `STR_GB_INVADE` |
| End Main | メイン終了 | `STR_GB_END_MAIN` |
| Next / Back | 次へ / 戻る | `STR_LESSON_NEXT` / `STR_LESSON_BACK` |

## Needs maintainer review

- **等級アップ** (rank up, Lessons 07, 11, 15, 16; the Lesson 07 title). The
  rules have no noun for it: 5.15.1.2 only says the next-rank card becomes
  the new 進攻怪獣, and qa-ja.txt has no 等級アップ or ランクアップ. Kept the
  coined term, as the ticket says.
- **あなたの怪獣** for "your monster". The rules say 進攻怪獣, the cards
  あなたの怪獣カード; the steps introduce 進攻怪獣 in Lesson 01 and then use
  the shorter あなたの怪獣 / 相手の怪獣.
- **山札（デッキ）** in Lesson 01 step 9: the rules' 山札 with the board's
  label デッキ in brackets.
- **ボーナス** (Lesson 08's "bonuses" on Mechagodzilla's counter power):
  the rules have no word for a conditional +N; the card text just writes
  撃退力＋5000.
- **戻される / 後ろへは戻りません** for a countered monster pushed back:
  the rules (5.15.1.1) move it to the zone 後 (behind); 後退 (5.13.2) is a
  different act, used only where the English says "retreat" (Lesson 09).
- **眠っています / 覚醒します** (Lesson 11, "asleep" / "awakens"): wordplay
  on 覚醒 kept from the English; the rules say 無効 / 有効.
- **遅れている / 並びました** (Lesson 15, "behind" / "level"): plain words,
  no rules term.

## UI strings that disagree with the rules

Fixed in this change (tutorial callouts and one effect prompt):

| Key | Was | Now | Why |
|---|---|---|---|
| `STR_LESSON_CALLOUT_RANK` | ランク | 等級 | rules 2.3 |
| `STR_LESSON_CALLOUT_COUNTER_POWER` | カウンターパワー | 撃退力 | rules 2.7 |
| `STR_LESSON_CALLOUT_INVASION_ICON` | 侵攻アイコン | 進攻アイコン | rules 2.8 (the rules never write 侵攻) |
| `STR_EFF_EBP05_003_SELECT` | <侵攻2>を持つカード… | <足2>を持つカード… | the Japanese cards print the Step-2 icon as <足２> (e.g. `CARD_EBP01-015_DESC`); the other effect prompts already say <足2> |

Left alone (outside the tutorial; for a later UI pass):
`STR_ZOOM_MOD_SEC_RANK` ランク, `STR_ZOOM_MOD_SEC_THREAT` 脅威レベル,
`STR_ZOOM_MOD_SEC_POWER` カウンターパワー, `STR_DB_MAXCP_PARAM_RAGE` 激昂,
`STR_PAD_PLAY_CARD_RAGE` レイジに使う, `STR_DB_INVASION_STEP2` 進行：2.
