# Erratic Deck RNG vectors (T05)

[`erratic.csv`](erratic.csv) records **community reference output, not in-game observations**. The source is [SpectralPack/Immolate at `26f41ef`](https://github.com/SpectralPack/Immolate/tree/26f41efcc313f045bc8bdbf49e5851c56ac40b31/lib), with `lib/immolate.cl`'s default version switches (1.0.1f). These traces have not been verified against the [target game build](../../docs/compatibility.md) (iOS `1.0.1o-Full`, paid App Store edition). No finder code or journal claims supplied expected values.

Each seed starts a fresh instance. `A` exercises a short input, `FIRPCJF6` eight characters including a digit, and `SNZYYE` six letters. Each has 52 consecutive rows in **generation order**, before sorting or shuffling. `A` draw 30 hits index 1 and `FIRPCJF6` draw 27 hits index 52.

## Reading a row

1. **Initialization** (`lib/instance.cl`, `lib/cache.cl`, `lib/util.cl`): `seed_hash` is `pseudohash(seed)`. On `draw` 1, `stream_before` is `pseudohash("erratic" + seed)` with no separator or padding. Both hashes start at 1 and process ASCII bytes from last to first, retaining the original one-based positions.
2. **Stream update** (`get_node_child`): take the fractional part of `stream_before * 1.72431234 + 2.134453429141`. `stream_after` is that value rounded with `round(x * 1e13) / 1e13`. It becomes the next row's `stream_before`. Only one named stream is used. `random_seed` is `(stream_after + seed_hash) / 2`, not the stored stream state.
3. **Draw** (`lib/util.cl`): `randomseed` initializes four 64-bit words and discards ten steps **for each card**. `unit` is the first `l_random` result in `[0,1)` after that warm-up. `l_randint` returns `card_index = 1 + floor(unit * 52)`.
4. **Card choice** (`lib/functions.cl`, `lib/items.cl`): `init_erratic_deck` samples `CARDS` with replacement. Indices 1–52 use suit blocks `C D H S`, each ordered `2 3 4 5 6 7 8 9 A J K Q T`. `CARDS[0]` is the count. The subsequent sort is outside these vectors.

**Precision:** IEEE 754 binary64, no fused multiply-add, decimal `%.17g` for round-tripping to `f64`. Compare parsed values, not formatted strings. Preserve the operation order in `lib/util.cl:pseudohash`, including its split fractional terms. In this OpenCL C build the 32-bit `1 << k` with `k = 32` uses a masked shift count and yields **1**, not 2³². Compiling that expression as ordinary C is not equivalent.

## Reproduce without the finder

Captured on arm64 macOS with Homebrew Clang 21.1.8 (OpenCL C 1.2 compiled for the host CPU) and Zig 0.16.0 as the host compiler/linker. [`capture.cl`](immolate/capture.cl) calls the unmodified upstream routines and checks every index against a second instance using `randchoice_simple`. [`host.cpp`](immolate/host.cpp) provides the math built-ins and entry point. No GPU, game files or network access are needed for normal finder tests.

From the repository root, with Homebrew LLVM 21's `clang` on `PATH`:

```sh
set -eu
ref=$(mktemp -d)
rev=26f41efcc313f045bc8bdbf49e5851c56ac40b31
curl -fsSL "https://codeload.github.com/SpectralPack/Immolate/tar.gz/$rev" -o "$ref/src.tar.gz"
tar -xzf "$ref/src.tar.gz" -C "$ref" --strip-components=1
clang -I"$ref" -cl-std=CL1.2 -Xclang -cl-ext=+cl_khr_fp64 -ffp-contract=off -O2 \
  -c tests/fixtures/immolate/capture.cl -o "$ref/capture.o"
zig cc tests/fixtures/immolate/host.cpp "$ref/capture.o" -o "$ref/capture"
"$ref/capture" > "$ref/trace.csv"
cmp tests/fixtures/erratic.csv "$ref/trace.csv"
```
