# DXVK skips draws whose pipeline is still compiling: host test (2026-12-22)

Decision [0186](../decisions/0186-dxvk-skips-a-draw-whose-pipeline-is-still-compiling.md), dxvk
patch 0010. **No phone gate was run for this record, and no IPA was built.** The Metal compiler's
real times are in [cold shader compiles](2026-11-13-cold-shader-compiles.md).

**Setup.** DXVK at its pin with patches 0001–0010, built native for Linux x86-64, on Mesa's
lavapipe (CPU) with pipeline libraries off. A Direct3D 9 program draws into the back buffer every
frame and then asks for 20 new pipelines in one frame. A test-only sleep of 300 ms per pipeline
stood in for a slow compile; the patch does not contain it.

| | Skipping on | `dxvk.skipCompilingDraws = False` |
| --- | --- | --- |
| Worst frame | 49 ms | 2,510 ms |
| Draws missing | gone by frame 43 | none |

- After the last pipeline was built every draw was present in the read-back pixels.
- A target drawn once was complete at once, as was a draw inside an occlusion query (16 of 16 runs).
- Closing the device with 1.5 s compiles in flight took 82 ms.
- 72 runs with sleeps of 0, 3 and 31 ms had no crash, hang or lost draw. Eight read an occlusion
  count of 0; that also happens with skipping off (3 of 14 runs, against 2 of 14 with it on).

**Not shown here:** anything about KosmicKrisp, Metal, memory in `MTLCompilerService`, a game, or
frame rate once its pipelines are built, which this patch does not change.
