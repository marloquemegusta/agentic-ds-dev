# bench/timing: DS timing bench

Small mini ROM that times 24 loops with known memory traffic using a cascaded hardware
timer at the 33.514 MHz bus clock (the same clock as `cpuGetTiming()`). Each test runs 3
times with interrupts off and keeps the minimum. It exists to calibrate the DeSmuME timing
model (`runtime/patches/desmume-timing-ds.patch`) against a real Nintendo DS and to check
that nothing drifts after rebuilding the runtime.

Source: `source/main.c` (one loop per test, names in `k_names`). Results: `g_bench`
(read by `scenarios/bench.json`), the lower screen, and `dungeonds_timing.log` on the SD
card when there is one.

## Run in the emulator

```powershell
scripts\build-project.ps1 -ProjectPath bench\timing        # only if main.c changed
scripts\run-scenario.ps1 -ProjectPath bench\timing -ScenarioPath bench\timing\scenarios\bench.json -OutputPath <dir>
```

The `end` state capture in `<dir>\events.jsonl` has `t0`..`t23` (ticks, same order as the
table below). Run this after every `build-runtime.ps1`; all rows must stay within +-15 % of
the DS column (+-10 % for `blit16_*`). The same capture has `casc_ok` (1 = cascaded timers
credited every overflow of a long BIOS call; the correct value is deduced, not measured on the DS).

Scope of the calibration: +-15 % across these 24 ARM9 microbenchmarks against a DS in DS mode;
not validated on whole scenes, instruction cache, 3D/GX or the ARM7. The final judgement is the
console in DS mode.

## Run on the console

Copy `timing-bench.nds` to the flashcard/SD (or upload it as usual) and run it. In TWiLight
Menu++ with the game in DS mode the SD card is not accessible from the ROM, so the log file
is not written: read the numbers from the lower screen. The first line prints `dsi=` and
`scfg_clk=`; the reference values below were taken with TWiLight in DS mode (67 MHz, DS VRAM).
A DSi in DSi mode (`scfg_clk=0x85`, ARM9 at 133 MHz) gives
very different numbers and is NOT the reference.

## Reference: original DS at 67 MHz (ticks at 33.514 MHz, minimum of 3)

Measured on a DSi running TWiLight in DS mode. Tests 0 and 1 were not visible on the console
(the ALU is already exact in the emulator); their target is the old DeSmuME value.

| # | Test | DS (ticks) |
| -: | :--- | -: |
| 0 | alu_itcm_arm | 262176 (emulator value) |
| 1 | alu_ram_thumb | 327711 (emulator value) |
| 2 | rd32_seq_64k | 112698 |
| 3 | rd32_hot_2k | 75098 |
| 4 | rd32_stride | 94287 |
| 5 | wr32_seq_64k | 147439 |
| 6 | wr16_seq_64k | 262113 |
| 7 | vwr16_seq_64k | 196658 |
| 8 | vwr32_seq_64k | 114718 |
| 9 | vstm_64k | 43047 |
| 10 | vrd16_seq_64k | 229404 |
| 11 | blit16_cold | 305428 |
| 12 | blit16_hot | 262542 |
| 13 | blit16_skip | 286554 |
| 14 | dtcm_rw | 73826 |
| 15 | dma_ram2vram | 63211 |
| 16 | memcpy_64k | 96484 |
| 17 | div32_4k | 167991 |
| 18 | fill_vram_96k (swiFastCopy) | 145296 |
| 19 | struct_rmw | 185758 |
| 20 | rd16_seq_64k | 155714 |
| 21 | vwr16_rmw | 393267 |
| 22 | alu_ram_arm | 262170 |
| 23 | mul_itcm | 294959 |

For comparison, the same bench on the DSi in DSi mode (133 MHz) is 1.5-2x faster in
everything except main RAM writes; the emulator is not calibrated to that.
