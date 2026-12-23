# Balatro compatibility — Erratic Deck

**Target:** Balatro `1.0.1o-Full` on iOS, paid App Store edition (user-reported). Apple Silicon macOS is the finder's build host. The [seed journal](../SEEDS.md) records no game versions.

**Validation status:** The target is known, but seed entry and deck generation have not been verified on this iOS build. Use the rules below for parser tests and the Immolate traces for RNG tests. Neither establishes in-game compatibility.

## Seed text

These are the [Balatro Wiki's reported rules](https://balatrowiki.org/w/Seed?oldid=30970#Format), not yet verified on the target build. Its generation notes cite `random_string` in `functions/misc_functions.lua` from desktop **1.0.1o**. That citation does not establish the input rules for every platform.

| Origin | Length | Alphabet and normalization |
| --- | --- | --- |
| Manual (Seeded Run) | 0–8 characters, including an empty field according to the wiki | Uppercase `A–Z` and `1–9`. Entering digit `0` reportedly yields letter `O`, including at the start (`0A` → `OA`). |
| Automatically generated | Exactly 8 characters | `A–N`, `P–Z`, `1–9`. Neither letter `O` nor digit `0` occurs. |

Keep seeds as text. Use the manual rules to replay a seed, even if it has eight characters. For example, `O1234567` is valid manual text but cannot be automatically generated under these rules. Preserve original observations separately from any normalized form.

**Provisional finder behavior:** [`Seed.parse`](../src/Seed.zig) follows the table above. For manual input it also uppercases ASCII lowercase letters as a convenience. It rejects invalid bytes and excess length rather than trimming or truncating. Display uses normalized text. Accepting empty text does not establish that a blank run is reproducible. Generated input is validated as-is.

### Pending in-game checks

On the target build, clear the Seeded Run field before each trial. Record `field display → seed shown in run` or describe what prevented starting. Mark paste as unavailable if the platform doesn't support it. Leave untested cells blank.

| Input | Type | Paste | What it checks |
| --- | --- | --- | --- |
| `OA` | | | Uppercase control (letter O) |
| `0A` | | | Leading digit zero |
| `oa` | | | Lowercase alone |
| `0a` | | | Both conversions together |
| `A B` | | | Interior space |
| `A-B` | | | Punctuation |
| `ABCDEFGH` | | | Eight-character control |
| `ABCDEFGHI` | | | Ninth character |
| Empty field, twice | | N/A | Can a run start, and do the two runs show the same seed? |

For an **automatically generated** example, start a run with Seeded Run off and record the displayed seed separately. A single example cannot establish the full generator alphabet.

## Starting-deck checks

`balatro inspect SEED` reproduced these [journal](../SEEDS.md) claims locally. The first two decks also match all 52 draws in their Immolate traces. There is no trace for `7LB2WVPK`. None of the three has an independent iOS capture.

| Seed | Journal claim reproduced locally | Clubs | Diamonds | Hearts | Spades |
| --- | --- | ---: | ---: | ---: | ---: |
| `FIRPCJF6` | 20 Kings, 2 Queens, 2 Jacks = 24 natural faces | 15 | 14 | 9 | 14 |
| `SNZYYE` | 14 Kings, 10 Queens, 9 Jacks = 33 natural faces | 12 | 11 | 17 | 12 |
| `7LB2WVPK` | 52 copies of 10♠, counting the exact rank/suit pair | 0 | 0 | 0 | 52 |

The journal doesn't specify suits for the first two seeds. Their suit totals are local observations, not additional journal claims. These checks don't test hands, shops or routes.

**Capture needed:** The user reports that seeds replay across iOS, PC and PS5. A capture from any of these platforms can check the generator; label the evidence with the actual platform and version. A PC or PS5 capture does not directly test the iOS input field. Start a seeded Erratic Deck run for one of the seeds above. Before playing or modifying the deck, record the displayed seed and provide screenshots or a transcription showing all 52 rank/suit pairs, including duplicates. Record the platform and version with the capture.

Compare the captured deck with `Deck.erratic(seed)` as a multiset: check that the capture contains 52 cards, then compare `counts().by_card` for every suit and rank, including zero counts. Ignore display order. Equal rank and suit totals alone can hide swapped suits. Keep `inspect` labeled **unverified** pending this check.

## RNG references

[T05 RNG vectors and capture instructions](../tests/fixtures/README.md) document the Erratic Deck steps for pinned Immolate with its default `1.0.1f` switches, not an iOS `1.0.1o-Full` capture. Compare against an independently observed iOS starting deck before claiming a match.

- **Primary:** On the selected game build, check `pseudohash`, `pseudoseed`, `pseudorandom` and `pseudorandom_element` in `functions/misc_functions.lua` and the Erratic Deck setup in `game.lua`, where available. `random_string` chooses a new seed; it is not the algorithm for replaying a known seed.
- **Runtime:** LuaJIT's [math library](https://github.com/LuaJIT/LuaJIT/blob/b82d612fe6d4d9901e63cb9fb9d7ddd201b03180/src/lib_math.c#L104-L191) documents `math.randomseed` and bounded `math.random` draws. Confirm the target runtime and revision before relying on this implementation.
- **Community cross-check:** Immolate's [seed alphabet](https://github.com/SpectralPack/Immolate/blob/26f41efcc313f045bc8bdbf49e5851c56ac40b31/lib/seed.cl#L1-L3), [hash and RNG](https://github.com/SpectralPack/Immolate/blob/26f41efcc313f045bc8bdbf49e5851c56ac40b31/lib/util.cl), [stream state](https://github.com/SpectralPack/Immolate/blob/26f41efcc313f045bc8bdbf49e5851c56ac40b31/lib/instance.cl) and [Erratic setup](https://github.com/SpectralPack/Immolate/blob/26f41efcc313f045bc8bdbf49e5851c56ac40b31/lib/functions.cl#L605-L609) provide a separate implementation. Its 35-character alphabet matches the reported manual alphabet, not the automatic generator's. It does not verify the target game's UI or deck output.
