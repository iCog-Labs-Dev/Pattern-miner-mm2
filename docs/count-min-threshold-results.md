# Threshold support mode in conjunction expansion: results

`(INPUT CONJUNCTION-SUPPORT threshold)` makes each support query stop at
`MIN-SUPPORT` using the MM2-Helper `count-min` sink.

## Setup

- Intel(R) Core(TM) i3-10110U CPU @ 2.10GHz, 4 threads, 7.6 GiB RAM, Linux
- MORK `5464713`, PathMap `233fbba`, with the MM2-Helper and mm2-stdlib wiring
- Larger data: copies of the test facts with renamed individuals (categories shared)
- Old and new runs alternated; times are medians of wall-clock time
- Compared with `main` at `153afda`; four seed patterns, `MAX-SIZE 3`, 3 runs each

## Conjunction expansion

| Data | Min support | Before | After | Frequent patterns |
|---|---|---|---|---|
| 1x (59 facts) | 2 | 0.18 s | 0.14 s | 9 |
| 5x | 2 | 3.87 s | 0.89 s | 9 |
| 5x | 50 | 3.85 s | 0.88 s | 8 |
| 5x | 100 | 3.85 s | 0.84 s | 7 |
| 5x | 200 | 4.70 s | 0.84 s | 5 |
| 10x | 2 | 27.52 s | 4.32 s | 9 |

Both versions found the same patterns in every case. Peak memory was 7 to 8 MB
for both.

## Limits

- The mode is opt-in. It publishes `(frequent-conjunct $size $pattern)` with no
  support value, so stages that need exact support cannot use it.
- Default mode is unchanged: same unification count and same output.
- Using `count-min` only below `MAX-SIZE`, keeping exact counts at the published
  size, saved about 1.5% of unifications and no measurable time.
- Only conjunction expansion was measured, not the whole frequent miner.
- Needs the `count-min` sink in MM2-Helper.
