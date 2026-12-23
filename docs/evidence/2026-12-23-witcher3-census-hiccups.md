# The Witcher 3's small hiccups: memory censuses in the release app (2026-12-23)

**Source.** A problem report from a phone play: iPhone19,4, 12 GB, test build 7 (0.5.15.1,
`5ac08f3`), DX11 on Vulkan, 720p, 30 fps limit. The player reported "a ton better but had some small
hiccups here and there". The log has no frame times. The fix below is madeira-unix 0303.
**No phone gate was run for it.**

## What the log shows (the third play, 305 s)

| Every 30 s | Where it runs | Time per run once loaded |
| --- | --- | --- |
| `[guest-census]` | in the guest thread that commits memory, holding `virtual_mutex` | 197–269 ms (8 runs) |
| `[phys-map]` | the pool warmer's thread; one kernel call for each of about 136,000 regions | 638–4,026 ms (8 runs) |

- At 30 fps, 250 ms is 7 to 8 frames. The committing thread stops for all of it, and so does any
  other thread that needs `virtual_mutex`.
- Both run on this period only while the host backs guest memory (0149). That was the dev donor
  pool; release builds have the pool too, and `MADEIRA_NO_DIAGNOSTICS` (0018) did not cover them.
- `malloc_zone_check(NULL)` also ran every 2 s (C10 in
  [the stack analysis](2026-10-31-stack-performance-analysis.md)). Its cost during play is not
  logged; the heap had about 270,000 blocks.

## What it does not explain

- Hiccups at other times. The log has bursts of newly translated x86 code (up to about 900 blocks in
  2 s), and once, near the end, iOS compressed about 900 MB of the app's memory in 4 s.
- Metal pipeline compiles, which the release log does not record.
- That a player feels each census: no hiccup was timed against the log.

## Check for the next play

`[guest-census]` lines are gone, and `[phys-map]` appears only at cycles 1 and 2.
