# Cheaper MSL from KosmicKrisp: host test (2026-12-23)

Decision [0185](../decisions/0185-kosmickrisp-builds-cheaper-msl-under-one-compile-budget.md), mesa
patches 0160 and 0161. **No phone run, no IPA, and Apple's Metal compiler was not run on the new
MSL.** This shows what the MSL is, not how fast it builds.

**Setup.** `build/mesa-host-test/run.sh` on the pinned Mesa with patches to 0159 and to 0161, both on
the mock Metal bridge (Linux x86-64, a mock A19 Pro). The same 193 MSL libraries came out of each.

| In 193 libraries | To 0159 | To 0161 |
| --- | --- | --- |
| Temporaries declared with a zero | 14,793 | 0 |
| `math_mode(safe)` blocks | 1,728 | 116 |
| Workaround 10 prefixes | 2,120 | 1,845 |

- With those three things taken out of both sides, every library's text is the same.
- The blocks that went were integer comparisons.
- In each new library every temporary is assigned, in text order, before it is read.
- The workaround 10 prefixes left are in 30 built-in compute shaders that `kk_clc` translates at
  build time with every workaround on; a game's own compute shaders have none.
- The host tests pass on the new tree, Zink's too, but for one: `kk-descriptor-emission-test
  format-error` aborts in this container, and does the same on the tree without these patches.

**What to expect.** From other machines, not from this change on a phone:
- [Cold shader compiles](2026-11-13-cold-shader-compiles.md): no initialisers took 26-43 % off two
  RDR2 kernels of 0.5-0.8 MB on the host, and nothing measurable under about 100 KB. Libraries over
  200 KB are about 30 % of The Witcher 3's render compile time.
- [Protium's pull request 18](https://github.com/0xLeathery/protium/pull/18) took one 97,757-line
  compute shader from 8.3 to 2.1 s on an M4 Mac. It also moves every declaration into its narrowest
  scope, which 0161 does not, and does not say how much each part gave.

**Cost.** Every game's Vulkan shader cache is cold once after the update.

**Phone check.** The report's `[kk-compile] totals` and `title: frames:` lines, a first visit to the
same place before and after; and no new wrong pictures.
