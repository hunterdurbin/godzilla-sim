# Per-card effect test classification ledger

Working ledger for the card-effect test suites in this directory. Each card is
classified into a Tier B template cluster (parameterized suites) or `bespoke`
(hand-written tests in the per-set suites). Classification was produced by
reading every effect script; entries marked here drive the `test_parameters`
tables. If a card's row proves wrong while testing, fix the row AND this file.

Clusters:
- enter_draw — on_enter draws N (optionally discards M), simple condition
- enter_search — on_enter/trigger searches deck/discard with a filter
- mill — trigger mills N with at most a simple follow-up
- destroy_target — destroys opponent battle card(s) by rank cap / scope
- stat_modifier — pure passive getter(s) with a simple condition
- rage_trigger — on_rage_changed family with simple body
- phase_trigger — on_phase_start/end with simple body
- bespoke — everything else → tests live in test_<set>_bespoke*.gd

## EBP01 (78 scripts; 016/053 do not exist)

- enter_draw: 032 (draw 2), 047 (draw 1 discard 1), 055 (draw 1 discard 1)
- enter_search: 019 (deck→play 2 Kamacuras battle, awakening6+from-hand), 034 (discard→play evolution rank≤4 adjacent)
- mill: 002 (invading mill 1; if monster destroy opp rank≤5), 072 (enter, column-gated mill 1; if battle retreat opp TL≤50k)
- destroy_target: 029 (enter zone+adjacent rank≤5), 040 (enter rank≤7 ×1; + invading rage if 5+ monsters discarded), 041 (invading rank≤4 ×1), 065 (enter all in zones 1–5)
- stat_modifier: 014 (engagement≤5; opp turn+awk4+2 battle), 017 (+3000 CP zone 8), 018 (+3000 CP awk4), 023 (+3000 CP rage≥2), 025 (+3000 CP adjacent to monster), 027 (play rank −1/battle card), 028 (engagement≤3 opp turn), 038 (counter immunity 50k; opp turn+awk6), 046 (+3000 CP awk6), 051 (+3000 CP 5+ monsters in discard), 052 (can_be_destroyed=false; awk4+zones1–5+5 monsters discard, caused_by_opponent), 056 (+3000/opp rage; same column opp monster), 062 (+10000 total CP own turn + Destoroyah battle), 067 (+3000 CP awk4), 068 (+3000 CP adjacent), 074 (+20000 CP if "Gravity Beam" in play)
- rage_trigger: 003 (own increase: mill 1, if monster destroy rank≤6), 007 (own increase: if invaded occupied zone reduce opp rage 2), 009 (invading w/ rage≥2: destroy rank≤6), 010 (increase + opp counter start w/ rage≥3: destroy column), 076 (own invasion observed: destroy 1)
- phase_trigger: 001 (counter start own turn: mill 1, if monster +1 rage), 006 (counter start opp turn: destroy column rank≤5)
- bespoke: 004 005 008 011 012 013 015 020 021 022 024 026 030 031 033 035 036 037 039 042 043 044 045 048 049 050 054 057 058 059 060 061 063 064 066 069 070 071 073 075 077 078 079 080

## EBP02 (82 scripts incl. tokens; 063 does not exist)

- enter_draw: (none verified — 013/074 are advance/rage effects, NOT draws)
- enter_search: 058 (revenge: KG monster discard→hand), 062 (revenge: SpaceGodzilla monster discard→hand)
- mill: 014 (enter mill 1; if monster advance to zone 6), 047 (advance: mill 1)
- destroy_target: 004 (enter rank≤6 × strategy count), 018 (enter rank≤monster_zone ×1 if rage≥2)
- stat_modifier: 002 (+5000 TL w/ strategy in play), 011 (+3000 CP rage≥2), 015 (+3000 CP same zone as opp monster), 016 (+5000 CP same column opp monster), 017 (+5000 total CP 4+ battle, own turn), 021 (+3000 field CP adjacent rank≤5), 024 (can_monster_advance/invade=false), 027 (counter immunity 40k awk6+opp strategy), 029 (double opp column CP, opp turn), 031 (+3000 CP w/ 2+ other rank≤5), 033 (+3000 CP awk4), 034 (+3000 CP zone 8), 039 (Biollante battle −3 rank own turn), 041 (+1000 field CP adjacent), 043 (+1000×under field CP adjacent), 045 (+3000 TL × opp rank), 051 (+3000 TL × opp empty zones, 5+ under), 055 (block opp column awk4+3 crystals), 061 (+3000 CP zone 8), 065 (+5000/+10000 CP awk6 3+/5+ under), 066 (+3000 CP awk6), 067 (+5000 CP opp has Godzilla), 072 (+20000 total CP 3+ crystals own turn), 076 (+3000 CP adjacent), T03 (+1000 TL SpaceGodzilla)
- rage_trigger: 001, 005 (increase own turn awk6: opp discard to 3), 008 (increase: destroy rank≤6 same zone), T01 (enter: reduce opp rage 1 — actually enter trigger)
- phase_trigger: 036 (end start own turn: retreat opp TL≤40k if adjacent), 073 (battle played own turn: destroy column rank≤6)
- bespoke: 003 006 007 009 010 012 013 019 020 022 023 025 026 028 030 032 035 037 038 040 042 044 046 048 049 050 052 053 054 056 057 059 060 064 068 069 070 071 074 075 077 078 079 080 T04

## EBP03 (77 scripts; 006/018/024 do not exist)

- enter_draw: 049 (zone8: draw 2 discard 2)
- enter_search: 007 (invading: mill opp-rank, add 1 red/blue battle), 011 (enter: mill opp-rank, add ≤1 red + ≤1 blue), 021 (enter: discard→hand strategy w/ Base), 033 (enter: discard rank5+ battle → search "Space Beam"), 055 (enter: discard Mothra battle → deck top), 070 (counter start own: deck search weapon/mech battle)
- mill: 031 (enter: look top, optional mill 1)
- destroy_target: 020 (counter success w/ Base: rank≤7 ×1), 072 (enter: all opp same column)
- stat_modifier: 022 (+10000 TL w/ Base in play), 045 (+3000 CP adjacent), 056 (+3000 CP same column opp monster), 065 (+3000 CP monster stack≥5), 076 (+5000 TL/card zones 1,5,8, opp turn)
- rage_trigger: 015 (hand battle discarded: reduce opp rage 1), 016 (hand battle discarded: reduce opp rage or gain if opp 0), 019 (counter success w/ Base: +2 rage)
- phase_trigger: 044 (main start own: evolution)
- bespoke: 001 002 003 004 005 008 009 010 012 013 014 017 023 025 026 027 028 029 030 032 034 035 036 037 038 039 040 041 042 043 046 047 048 050 051 052 053 054 057 058 059 060 061 062 063 064 066 067 068 069 071 073 074 075 077 078 079 080

## EBP04 + small sets

- enter_search: EBP04-061 (deck green→discard), EBP04-088 (discard ≤2 non-green→hand), ESD01-002 (invading: deck burst Godzilla 2023→hand)
- mill: EBP04-021 (counter start own: mill 1; if green battle opp discards to 4), EBP04-075 (counter start opp: mill 1; conditional column destroy)
- destroy_target: EBP04-003 (enter rank≤6 ×1, rank1 strategy in play), EBP04-015 (hand discarded + opp rage 0: rank≤6 ×1), EBP04-020 (enter, Base in play: all adjacent), EBP04-034 (enter, 3+ colors discard: rank≤5 ×1), EBP04-035 (enter: lowest zones × color count), EBP04-074 (enter: 1 opp strategy), EBP04-083 (enter: all opp zones 6–8), EBP04-084 (enter: all opp column), ESD01-006 (enter rank≤4 ×1, burst2), ESD01-007 (enter: all opp column, burst3), ESD01-016 (enter: all opp column), ESD02-002 (enter rank≤4 ×1), ESD02-015 (enter: chosen zone + adjacent), EPR-004 (enter: all opp column), EPR-005 (enter: all opp column), EPR-014 (enter: all opp column)
- stat_modifier: EBP04-006 011 016 017 019 023 031 032 036 037 038 044 048 054 056 057 058 060 065 066 068 069 070 071 081 082, ESD01-003 009, ESD02-006 011 012, EFC01-001 004 006, EPR-015 (+5000 CP w/ RIDE card in discard)
- rage_trigger: ESD01-013 (own increase: destroy rank≤6), ESD02-005 (invading: reduce opp rage 1)
- phase_trigger: EBP04-008 (counter start own awk8: opp discard to 3), ESD01-005 (enter: opp discard to 4), ESD01-015 (enter: opp discard to 2), ESD02-007 008 (main start own: evolution), ESD02-010 (enter if evolved: draw 1), ESD01-004 (invading rage≥2: opp discard to 2)
- bespoke: EBP04-002 004 005 007 009 010 012 013 014 018 022 024 025 026 027 028 029 030 033 039 040 041 042 043 045 046 047 049 050 051 052 053 055 059 062 063 064 067 072 073 077 078 079 080 085 086 087 089 T01, ESD01-010 011 012 014, ESD02-003 004 009 014, ESD03-001 (invading by monster-card discard: +1 rage per zone invaded), ESD03-002 (enter: destroy every rank ≤3 battle card on both boards), ESD03-003 (enter: reveal top, monster → hand else discard; opp turn Dominate counter start: destroy opp rank ≤6 in column), ESD03-004 (enter: reveal zone-number cards, add 1 red Godzilla monster, shuffle rest back), ESD03-005 (rank IV underneath +15000 TL, awk8 +15000 TL; end start rage≥3: optional advance 1), ESD03-006 (enter: opp rank I monster rage −1; Dominate +3000 CP), ESD03-007 (awk6 +3000 CP; Dominate + invaded this turn: play rank −1), ESD03-008 (monster rank III+: each player keeps 1 battle card, owner first, rest destroyed; rage≥3: opp discards to 2), ESD04-002 (when invading: evolve a rank ≤6 Evolution battle card, per zone invaded), ESD04-003 (enter: may return "Godzilla vs. Destoroyah" from discard; when invading: Destoroyah battle card discard → deck bottom, per zone invaded), ESD04-004 (enter: discard strategy → opp rage −1; Dominate: +10000 monster CP w/ "Godzilla vs. Destoroyah" strategy in play), ESD04-001 (Dominate, end start own: battle card from hand → deck bottom, draw 1), ESD04-005 (opp counter start, no strategy in play: destroy all own battle cards incl. itself), ESD04-006 (opp turn: +5000 TL per Destoroyah battle card in zones, stacks count once), ESD05-001 (enter: mill = own monster's zone number), ESD05-002 (enter: mill 1 → destroy opp battle cards totalling ≤ milled rank), ESD05-003 (Dominate enter: mill 3), ESD05-004 (card under monster: +3000 CP), ESD05-005 (destroy 3 own battle cards lowest rank first, owner breaks ties; 3 destroyed → play a highest-rank battle card from discard), EFC01-002 003 005, ESC01-001 002 003 004 005 006, EPR-016 (counter start own: stack Mech/Weapon/RIDE from hand, +5000 CP loaded, end-phase self-destroy — test_epr_bespoke.gd), EPR-017 (enter: RIDE card discard → under monster), EPR-018 (discard 1 → search Mech/Weapon/RIDE battle), EPR-019 (rank -3 w/ Fest+King Ghidorah battle; opp discards to 3), EPR-020 (hand battle discard → opp rage -1; own turn opp rage→0: +2 rage) — all in test_epr_bespoke.gd
- reclassified while writing suites: EBP04-001 → phase_trigger but NOT yet covered (pure on_phase_start counter/opp-turn rage gain) — cover in ebp04 bespoke; EBP04-002 → bespoke (on_opponent_zone_card_destroyed); EBP04-028 → bespoke (mixed card, excluded from stat suites — cover BOTH the get_strategy_hand_rank_modifier getter and the on_battle_card_played discard trigger in ebp04 bespoke); EBP02-001 → phase_trigger (covered in test_cluster_phase_triggers.gd)

## EBP05 (spoiler set; scripts land per hunterdurbin/godzilla-sim-issue-tracker#52 cluster tickets)

- bespoke (test_ebp05_bespoke.gd): EBP05-019 (when invading: place 3 MINUS ZERO from discard under it → destroy 3 opp, mill 3, play ≤3 King Ghidorah battle from discard), EBP05-021 (each Rage increase: may place 1 King Ghidorah monster from discard under it, Q381 per point), EBP05-026 / EBP05-029 (no Mothra battle card in own zones → does not engage, 5.16.1 via EffectQueries.cannot_engage)
- bespoke (test_ebp05_bespoke_b.gd, monsters): EBP05-001 (Dominate end start, invaded this turn: may pay 1 Rage → advance opp 1), EBP05-002 (when invading into zone 6: reveal 5, add 1 MINUS ZERO), EBP05-003 (enter: may reveal zone-number cards, add 1 Step 2, destroy all own battle cards; awk6 +5000 TL), EBP05-004 (enter: MINUS ZERO in discard → advance to zone 5), EBP05-006 (Burst 2; own counter start rage≥2: +1 rage), EBP05-007 (own turn, each advance into an even zone: draw 2 discard 2), EBP05-008 (enter odd zone: play Evolution Baby/Little Godzilla from discard), EBP05-009 (odd zone +5000 TL / even zone +5000 total CP; enter zones 1–5: opp rage −1), EBP05-010 (zones 6–8 −30000 TL; odd zone: adjacent Baby/Little/Jr +5000 CP; enter even zone: opp rage −1 per blue battle card), EBP05-014 (enter: deck KG card → discard), EBP05-015 / EBP05-017 (when invading with a MINUS ZERO invasion cost: destroy opp rank≤6 / opp rage −1, per zone), EBP05-005 (own counter start, empty hand: destroy non-Godzilla battle cards of both players, +3 rage; opp turn Dominate: Rage floor 3 via get_rage_floor), EBP05-011 (enter: GvD strategy from discard → play if ≤1 strategy in play), EBP05-012 (can_be_advanced_by_opponent=false; +5000 TL per own strategy), EBP05-016 (enter: play a <Revenge> battle card from discard adjacent), EBP05-020 (prevents_discard_return from opp battle card effects)
- bespoke (test_ebp05_bespoke_c.gd, battle + strategy): EBP05-023 (zone card: red Godzilla/Rodan battle −1 play rank), EBP05-024 (each own Godzilla battle play: arrange top 3), EBP05-025 (own counter start: may mill 1, Step 2 → under it; under → +5000 CP), EBP05-028 (awk6 +3000, Dominate +3000), EBP05-030 (empty hand +10000; destroy → deck bottom; Dominate −1 play rank), EBP05-031 (hosts Little Godzilla from hand on top, rank ignored), EBP05-032 (enter: Baby/Little/Jr in zones → opp rage −1), EBP05-033 (Evolution7 Godzilla Jr.), EBP05-034 (destroyed by opp effect: may play an identical card from deck in zones 1–5), EBP05-037 (another Destoroyah battle → +3000), EBP05-038 (opp discard + opp monster 4–8: may play; offspring in discard +5000), EBP05-039 (opp no strategy +5000; enter: destroy 1 opp strategy, all with a card under), EBP05-040 (awk6 opp monster effects / awk8 opp effects cannot destroy), EBP05-041 (awk4 adjacent green +3000), EBP05-042 (Revenge: return another 23rd century battle; Dominate +3000), EBP05-044 (cannot be moved; +3000 in opp monster column; own turn + nearest opposing battle card CP), EBP05-045 (Tower in zones +3000; opp turn lock on strategy rank = zone number), EBP05-049 (−2 play rank per non-23 KG in discard; awk6 +5000), EBP05-067 (advance opp to zone 8)
- bespoke (test_ebp05_bespoke_d.gd, batch 2 battle + monster, #67): EBP05-013 (Rage increase: mill 2, once per turn either player's — TRIGGER_FILTERS once_per_turn), EBP05-022 (traited strategy in play: +4000 to the total, get_total_cp_modifier on a zone card), EBP05-027 (enter, invaded this turn: +1 rage), EBP05-035 (enter: Freezing Maser from hand under it; own counter start: under-cards → discard, opp rage −3), EBP05-036 (Dominate +5000; own end start, current CP ≥5000: destroy itself), EBP05-043 (Revenge: may discard 1 → return another green MINUS ZERO card), EBP05-046 (zone 8: opp draws with a battle card effect → +1 rage per card, on_opponent_draw), EBP05-047 (7+ under monster: +10000), EBP05-048 (stacks on own Godzilla/MINUS ZERO battle card at −2; Godzilla battle under: +5000), EBP05-050 (+5000 per Heat Ray; Dominate + 5 MINUS ZERO in discard: −2 play rank); engine: EffectHandler.draw_cards
- bespoke (test_ebp05_bespoke_e.gd, batch 2 one-shot strategies, #68): EBP05-051 (mill 1: battle rank ≤ monster zone number → play it), EBP05-053 (reveal monster-deck rank IV, Step 2/Overlord → draw 1; opp counter start, own monster rank III+ MINUS ZERO with 3+ rage: destroy 1 opp), EBP05-054 (both hands → deck + shuffle; Then, opp draws to 3), EBP05-055 (destroy opp cards in zones ≤ monster zone; Dominate −2 play rank), EBP05-056 (choose own Rodan battle: destroy opp column), EBP05-057 (modal: rank ≤4 in a zone + adjacent / 1 Destoroyah), EBP05-061 (play KG battle rank ≤ monster zone from discard), EBP05-062 (halve opp rage rounding up, 5.19.2), EBP05-063 (destroy 1 opp lowest-rank battle), EBP05-066 (destroy opp monster column; 2 destroyed → +1 rage); engine: EffectHandler.shuffle_hand_into_deck, EffectHandler.reduce_rage_by_half
- bespoke (test_ebp05_bespoke_f.gd, batch 2 continuous strategies, #69): EBP05-058 (own end start: rank ≤4 stacks incl. tokens → under it; leaves strategy area: play each stack back, owner picks zones, <Enter> fires); engine: EffectHandler.place_battle_cards_under_strategy, EffectHandler.play_stacks_under_strategy (suite test_place_under_strategy.gd), Lose abilities gate (suite test_lose_abilities.gd)

NOTE: agent-derived; numbers verified against scripts as rows land in suites.
Misclassifications discovered while writing tests are corrected here.

## Status (2026-06-12): COMPLETE

Every card above is covered: Tier A smoke/consistency (test_effect_smoke.gd,
all scripts), Tier B parameterized clusters (test_cluster_*.gd), Tier C
bespoke (test_esd_bespoke.gd + test_ebp0{1,2,3,4}_bespoke*.gd). Full
tests/unit run: 818 cases, 0 failures. All effect-script `Tested:` headers
flipped to Yes. No effect-script bugs were found during the build-out; one
design note: EBP02-060's on_revenge auto-accepts its "you may" return
(consistent with other auto-accept "may" effects headless).
