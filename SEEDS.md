# Seed journal

**13 finds** · [Face cards](#face-cards) · [Identical cards](#identical-cards) · [Early combos](#early-combos) · [Joker collections](#joker-collections) · [Add a find](#add-a-find)

All entries were **reported** in the two shared chats without game versions. The starting-card claims for `FIRPCJF6`, `SNZYYE` and `7LB2WVPK` were [**reproduced locally**](docs/compatibility.md#starting-deck-checks), not confirmed in-game. Routes remain reported only, assume White Stake and may depend on unlocks.

## Pick a run

| I want to… | Seed | Deck | Why play it? |
|---|---|---|---|
| Start with the most faces in this journal | `SNZYYE` | Erratic | 33 Jacks, Queens and Kings combined |
| Build around Queens | `ALIPQAR4` | Erratic | 13 Queens and no other face ranks |
| Double Triboulet | [`FIRPCJF6`](#firpcjf6) | Erratic | 20 Kings, then Ankh in Ante 2 |
| Play Flush Five immediately | `7LB2WVPK` | Erratic | 52 copies of 10♠ |
| Collect all five Legendaries | [`ALEEB`](#aleeb) | Yellow | Five Arcana Packs by the start of Ante 3 |
| Fill the screen with Jokers | [`A2693589`](#a2693589) | Anaglyph | Negative Tags starting in Ante 4 |

## Face cards

**Erratic Deck** · Actual starting ranks, sorted by total faces. A zero means none, not an unknown count.

| Seed | Kings | Queens | Jacks | Faces / 52 | Distinction | Source |
|---|---:|---:|---:|---:|---|---|
| `SNZYYE` | 14 | 10 | 9 | **33** | Most faces in this journal | [B][b] |
| `ALILSEN2` | 9 | 11 | 11 | **31** | At least 9 of each face rank | [A][a] |
| `FIRPCJF6` | 20 | 2 | 2 | **24** | Most Kings here · [Triboulet route](#firpcjf6) | [A][a] |
| `ALI61CS5` | 15 | 0 | 0 | **15** | Kings are the only face rank | [A][a] |
| `ALIPQAR4` | 0 | 13 | 0 | **13** | Queens are the only face rank | [A][a] |
| `ALIXR8F7` | 0 | 0 | 13 | **13** | Jacks are the only face rank | [A][a] |

### J2LNH

**Erratic · Face-card effects · [B][b]**

Pareidolia makes every card **count as** a face card. It doesn't change the ranks, so this seed doesn't qualify as 52 natural faces.

1. Skip the first Small Blind for the Charm Tag.
2. Use Judgement in the Mega Arcana Pack for Pareidolia.
3. Beat the Big Blind. Look for Scary Face in the shop and Sock and Buskin in the Buffoon Pack.

## Identical cards

### 7LB2WVPK

**Erratic · 52 × 10♠ · [B][b]**

Reported to allow Flush Five from the first hand. When verifying, check that **all 52 cards are both tens and spades**. A deck of 52 tens in mixed suits would be a different finding.

## Early combos

### FIRPCJF6

**Erratic · 20 Kings · Double Triboulet · [A][a]**

Play every blind. Keep the default two shop slots and only reroll as listed.

| Ante | Shop after | Action |
|---:|---|---|
| 1 | Small Blind | Open the Arcana Pack and use The Soul for Triboulet. |
| 2 | Small Blind | Open the Jumbo Spectral Pack. Make Triboulet your only Joker before using Ankh. |
| 3 | Big Blind | Reroll once for Sock and Buskin on the right, then twice more for Smiley Face on the left. |
| 4 | Big Blind | Reroll once for Hanging Chad on the right. |
| 5 | Big Blind | Reroll twice for Blueprint on the right. |

### 11Y68BMP

**Ghost · Polychrome Brainstorms · Perkeo · [B][b]**

1. First shop: take Brainstorm from the Buffoon Pack and use the starting Hex on it.
2. Open the Spectral Pack and use Ankh to copy it.
3. Second shop: open the Arcana Pack and use The Soul for Perkeo.

### 8PAAQZDW

**Anaglyph · Three Negative Blueprints and three Negative Brainstorms · [B][b]**

- **Antes 1–4:** Play every blind. In the second shop of Ante 4, buy and sell Diet Cola.
- **Ante 5:** Buy Showman in the opening shop, then skip both blinds.
- **Ante 6:** Take Negative Brainstorm in the opening shop. Reroll once for two Negative Blueprints. Skip the Small Blind for the Rare Tag. In the next shop, take Negative Blueprint and Brainstorm, then reroll for the last Brainstorm.

## Joker collections

### ALEEB

**Yellow · All five Legendaries · [B][b]**

Play every blind. Open the Arcana Pack and take The Soul in each listed shop.

| Shop after | Expected Joker |
|---|---|
| Ante 1 Small Blind | Canio |
| Ante 1 Big Blind | Triboulet |
| Ante 1 Boss | Perkeo |
| Ante 2 Small Blind | Chicot |
| Ante 2 Boss | Yorick |

### A2693589

**Anaglyph · Early Negative Tags · [B][b]**

Target: **20–22 Jokers by Ante 9**. This is an estimate, not an observed final count. Play all blinds except the skips below.

| Ante | Small Blind | Big Blind |
|---:|---|---|
| 2 | Skip for Double | Play |
| 3 | Play | Skip for Double |
| 4 | Skip for Negative | Skip for Negative |
| 5 | Play | Skip for Double |
| 6 | Skip for Negative | Play |
| 7 | Skip for Negative | Play |
| 8 | Play | Skip for Negative |

For another Double Tag, buy and sell Diet Cola after one reroll in the shop after the Ante 3 Small Blind.

### MXYUVVLP

**Anaglyph · Long-run Negative Tags · [B][b]**

A longer alternative to `A2693589`. Play all other blinds.

| Tag | Skip these blinds |
|---|---|
| Double | Ante 3 Big, 6 Small, 8 Big, 14 Big, 15 Big |
| Negative | Ante 10 Small, 13 Small, 17 Small and 17 Big |

## Add a find

Put each find in its main category and cross-link it from others where useful. Keep the exact seed text, including leading zeros. Use **Reported**, **Reproduced locally**, or **Confirmed in-game** for each claim. If results disagree, keep both observations with their versions.

```markdown
### SEED

**Deck · Short description · Source**

- Why play it:
- Starting cards: counts or exact cards — status
- Route: stake, unlocks, skips, packs and rerolls — status
- Evidence: game version, platform, finder version or screenshot
- Search: condition and range checked, if known
```

## Sources

- **A** — [Balatro Seed Search][a]
- **B** — [Balatro Joker Seed][b]

[a]: https://chatgpt.com/share/6b2b542c-2eb8-83ed-bdbe-13da1af64e34
[b]: https://chatgpt.com/share/6b2b5427-5980-83eb-8ae2-1caaf84e070a
