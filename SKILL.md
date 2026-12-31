---
name: ds-game-dev
description: Use when working on a Nintendo DS / NDS homebrew game (C, libnds, BlocksDS): starting a new game from a single message («hazme un juego de DS de…»), adopting an existing project that lacks repository, rules or documents, building ROMs, testing in headless DeSmuME, writing scenarios, profiling, debugging with GDB, or uploading to a DS over FTP.
metadata:
  short-description: Offline Nintendo DS build, test, profile and upload workflow
---

# Nintendo DS game development

Run the bundled scripts yourself; do not ask the user for toolchain commands.
Host: Windows 10/11, PowerShell, Docker (BlocksDS container) and WSL2 (headless
DeSmuME, GDB, gcc for host tests). Run `scripts/check-toolchain.ps1` first; if
Docker or WSL2 is missing, report it and stop before changing the system. If the
image is not loaded use `scripts/load-blocksds-image.ps1` (never pull during an
offline run). Setup details: `README.md`.

## Where to start

| Situation | Read |
| :--- | :--- |
| The user asks for a new DS game, from any folder | `references/arranque.md` and do it: one message is enough |
| A DS project without Git, `AGENTS.md` or documents | `references/arranque.md`, «Proyecto que ya existe» |
| Any work inside a project | `references/forma-de-trabajo.md` (rules shared by every game, with an index of the rest), then the project's `AGENTS.md` |

General rules live in this skill once; projects link to them and only keep what is their own.

## Work intake: the inbox (mandatory)

Every request enters through the project's inbox: skill `buzon` (folder `buzon/` of this skill). If `inbox.board` is missing or empty in `project.json`, creating the board comes first (`buzon/SKILL.md`, «Crear el tablero»). If the `buzon` skill is not listed, link the folder with a junction, `cmd /c mklink /J "%USERPROFILE%\.claude\skills\buzon" "<skill>\buzon"`, and meanwhile read and follow `buzon/SKILL.md`. Exceptions: creating or adopting a project is done directly, in the session where it is asked; a session that got its task from an inbox works on it directly and never asks the user for anything: wherever this skill says to ask or tell the user, it goes back to the inbox (`buzon/SKILL.md`, brief template); questions and short lookups are just answered; if the environment has no tools to open sessions or publish boards, say so in one line and work in your own branch and worktree.

## What the emulator can and cannot prove

- Proves: deterministic input handling, game state (memory read by symbol),
  logic, rendering output at capture time, crashes in the interpreter.
- Does not prove: hardware performance (bus, DMA and VRAM costs differ), audio,
  SD/FAT behaviour, DSi or real timing, "feel". Never report 60 FPS from
  emulator numbers. The ROM's own perf counters are comparable A/B only.
- Timing precision: with the `desmume-timing-ds` patch the emulator's `cpuGetTiming()`
  ticks approximate an original Nintendo DS at 67 MHz (+-15 % across the 24 ARM9 microbenchmarks of `bench/timing` against a DS in DS mode; not validated on whole scenes, instruction cache, 3D/GX or the ARM7). They do not represent a DSi running in DSi mode
  (133 MHz ARM9, much faster). The final verdict stays on the console in DS mode.
- `PASS` proves only what the scenario asserted. A changed screen, pixel diff or
  hash is not a correctness claim.

## Commands (run from the skill dir; `-ProjectPath` is the project or worktree)

| Script | Key parameters / output |
| :--- | :--- |
| `check-toolchain.ps1` | `[-ProjectPath]`; `DS_CHECK` lines, `DS_TOOLCHAIN=PASS\|INCOMPLETE` |
| `new-game.ps1` | `-ProjectPath -Title [-Branch] [-Story]` new game; `-Adopt` existing project; `-Commit` first save. Repository, documents and helpers, never overwriting; `DS_NEW_GAME=READY\|COMMITTED\|NOTHING\|FAIL` |
| `boot-receipt.ps1` | `-ProjectPath -RomPath`; runs the ROM's declared boot scenario and, only on PASS, writes `<rom>.encendido.json`, which `upload-rom.ps1` demands (`bootReceipt`); `DS_BOOT_RECEIPT=PASS\|FAIL` |
| `check-docs.ps1` | `-ProjectPath`; missing documents, word caps, unfilled marks, broken links; `DS_DOCS=PASS\|FAIL pendientes=N` |
| `scaffold-project.ps1` | `-ProjectPath [-Title]`; layout, `project.json`, starter ROM source, smoke scenario, C test |
| `build-project.ps1` | `-ProjectPath [-Variant a[,b,c]] [-Define NAME=VAL] [-OutputRom] [-Clean] [-Contract] [-NitroTrace] [-BootScenario]`; `DS_BUILD=PASS ... warnings= new_warnings= seconds=` (varias variantes: `DS_BUILD_ALL=`) |
| `run-host-tests.ps1` | `-ProjectPath [-Filter] [-TailLines]`; `DS_HOST_TESTS=PASS\|FAIL` |
| `run-scenario.ps1` | `-ScenarioPath [-ProjectPath] [-RomPath] [-OutputPath] [-MapPath] [-StatesDir] [-Jit] [-NoSkipRender]`; `DSM_SCENARIO_RESULT=` |
| `run-scenarios.ps1` | `-ProjectPath [-Filter 'wild*'] [-Tag] [-RomPath] [-OutputPath] [-StatesDir] ...`; one process, `DSM_SUITE_RESULT=`, `DS_SUITE_NONPASS=` |
| `look.py` | `python look.py <out_dir> [--screen top\|bottom\|both] [--crop x,y,w,h] [--scale N] [--sheet] [--match GLOB] [--gif] [--fps 15] [--out DIR]`; PNG/crop x scale (NEAREST)/contact sheet/GIF + PASS/FAIL summary; `-Look` on `run-scenario(s).ps1` runs it with `--sheet` |
| `validate-gdb.ps1` | `-RomPath [-ProjectPath] [-ElfPath] [-Breakpoint main] [-Port] [-Frames] [-TimeoutSeconds]` |
| `upload-rom.ps1` | `-ProjectPath [-RomPath] (-ConfirmUpload \| -DryRun) [-BootScenario] [-SkipBootCheck] [-SkipPreUploadCheck] [-MaxTimeSeconds 1200] [-RemoteName] [-FullRom]`; `FTP_UPLOAD_RESULT=` |
| `wait-for.ps1` | `-TimeoutSeconds N` (obligatorio) con `-ProcessId` / `-Path` (existe) / `-LogPath -Pattern`; mira cada 2 s, exit 0 si se cumple, 1 si vence. Úsalo en vez de `sleep` en bucle |
| `clean-build-cache.ps1` | `-ProjectPath <worktree>` borra su contenedor `dsb-*` y volumen `dsbuild-*`; `-Orphans` borra los de worktrees que ya no existen (etiqueta `dsbuild.path`; sin etiqueta, parados >7 días); `-DryRun` solo lista |
| `fetch-device-log.ps1` | `-ProjectPath -RemoteFile /x.log [-OutDir] [-Delete]`; `DEVICE_LOG_RESULT=` |
| `setup.ps1`, `build-runtime.ps1` | Install / rebuild the DeSmuME runtime (`README.md`, `references/desmume-agent.md`) |

`build-partial-rom.ps1` builds a ROM with only the `nitrofiles` a scenario opens, to upload fast (`references/partial-rom.md`). Mini ROM (record the files a scenario opens into a contract, verify with `-Define`): `references/partial-rom.md`, section "Mini ROM".

`run-scenario(s)` and `upload-rom.ps1` default the ROM to `project.json` `rom`. Always invoke PowerShell scripts with `powershell -NonInteractive -ExecutionPolicy Bypass -File ...` so a missing parameter fails fast instead of hanging on stdin. Exit codes: 0 pass, 1 fail or no assertions, 2 error. Scenario format: `references/scenario-format.md`.
The first WSL call can cost ~30 s (cold start); the scripts keep WSL warm after that.

## Project contract: `.ds-game-dev/project.json`

| Key | Meaning |
| :--- | :--- |
| `title`, `rom`, `outputRom` | Game title; ROM path in the project; ROM name the build produces |
| `buildTemplate` | `skill-default` or a project path to a BlocksDS Makefile tree |
| `blocksdsImage` | Docker image (default `skylyrac/blocksds:slim-latest`) |
| `inbox` | `{board, url, mainBranch, blocked}`: the project's inbox board (`buzon/`). Empty `board` = not created yet; `blocked` = project scripts (names without extension) the inbox session may not run either |
| `copy` | `[{source, destination}]` project dirs/files copied into the build tree |
| `defines` | Project-wide compile defines (`NAME=VAL` or `-DNAME`) |
| `variants` | `{name: {defines: [...]}}`; `-Variant name` builds `<rom stem>-<name>.nds` in its own tree |
| `hostTests` | Extra commands run by `run-host-tests.ps1` (cmd.exe, project root); `tests/c/test_*.c` are found automatically |
| `scenarioDirectory` | Where `run-scenarios.ps1` looks (default `scenarios`) |
| `bootCheck` | `{scenario}`: smoke scenario (path relative to project) that `upload-rom.ps1` runs on the exact ROM before any FTP; fail = `BOOT_CHECK_FAILED`, no upload. No field = `NO_BOOT_CHECK` warning |
| `preUploadCheck` | `{command:[...], when:"fullRom"\|"always"}`: lo ejecuta `upload-rom.ps1` (cwd = proyecto, también en `-DryRun`) antes de transferir, tras sha/stale y con `--rom <ruta absoluta de la ROM>` añadido al final del comando; salida ≠ 0 = `PRE_UPLOAD_CHECK_FAILED`. Si recompila la ROM, se relee tamaño y buildinfo y se vuelve a comprobar el sha. `-SkipPreUploadCheck` solo si el usuario lo pide |
| `bootReceipt` | `{command, scenarios:{variante: escenario}}`: `upload-rom.ps1` exige el recibo `<rom>.encendido.json` (`resultado` PASS, `romSha256` de esa ROM y `escenario`/`escenarioSha256` vigentes si está declarado) con `-FullRom` o si la variante (o el `contract` de `<rom>.partial.json`) está en `scenarios`; se obtiene con `<command> "<rom>"` en la carpeta del proyecto (`boot-receipt.ps1`, que `new-game.ps1` deja declarado, o una herramienta propia). Ningún parámetro lo salta |
| `uploadInstructions` | Texto que `upload-rom.ps1` imprime tal cual tras una subida correcta bajo `CÓMO PROBARLA:`; cópialo, no lo redactes |
| `romUploadName` | Remote file name on the SD card; do not override it unless asked |
| `icon` | Optional banner icon |

Build products: the ROM plus `.ds-game-dev/build/out/<rom stem>.{elf,map,buildinfo.json}`
(sha256, variant, defines, warning totals). Scenarios and GDB resolve symbols from
them and refuse a mismatching ROM. The build is incremental and compiles in a Docker volume per variant (`dsbuild-<hash>-<variant>`, container `dsb-<hash>-<variant>`), not on the Windows tree: ~2-3 s unchanged, ~4-5 s touching one file, ~11 s clean. Several variants at once: `-Variant default,perf,sandbox` (in parallel). If Docker resets or `.ds-game-dev/build` is deleted, the next build rebuilds the volume by itself. Cleanup: `clean-build-cache.ps1`. The ROM is not byte-identical to those of the old script (link order changed) but is stable between new builds. `DS_BUILD_TRACE=1` shows per-phase times. The warning ledger reports the total even on incremental builds. The emulator is a release build (~120 fps); `run-scenarios.ps1 -Parallel N` splits the suite (default automatic, 1 = serial). 

## Verification levels (detail: `references/verification-levels.md`)

| Level | What | Proves |
| :--- | :--- | :--- |
| L0 | `build-project.ps1`, 0 new warnings | It compiles and links |
| L1 | `run-host-tests.ps1` | Pure logic. Prefer C tests (gcc + ASan/UBSan, `references/host-tests.md`) over Python mirrors, which do not test the C. Never tests that open the source and search for text |
| L2 | Targeted scenario(s): state assertions + `debug.log` | The changed behaviour through real input in the ROM |
| L3 | `run-scenarios.ps1`, full suite | No regressions; run once before merge |
| L4 | Hardware (`references/hardware-workflow.md`) | Performance, audio, SD, feel |

| Type of change | Minimum level |
| :--- | :--- |
| Docs, comments | none; L0 if a code file was touched |
| Scenario-only edit | Run the edited scenario |
| Pure logic, math, data tables | L0 + L1 |
| Gameplay, input, state machine, UI | L0 + L1 (if logic is extractable) + L2 |
| Rendering, assets, palette, layout | L0 + L2 with captures reviewed |
| Shared code, refactor, before merge | L0 + L1 + L3 |
| Per-frame loops, render, DMA, memory, audio | the above + L4 |

Spend the least that proves the hypothesis: iterate with one scenario or one
`-Filter`, run the suite once before merge, do not rebuild or re-run what did not
change. Skip a level only if its prerequisite does not exist, and say so.

## Evidence rules

- Read `result.json` first (status, failed checks with expected/actual,
  warnings), then `debug.log` (ROM `DS_LOG` output), then captures, only when an
  assertion cannot express the check. Do not read full manifests by default.
- To look at captures use `scripts/look.py` (or `-Look` on the run scripts), not ad-hoc
  PIL scripts: one call gives the crop (DS pixels, 256x192 per screen), NEAREST scaling,
  a labelled contact sheet or a GIF (>=15 fps) plus the PASS/FAIL summary. Then `Read` the images.
- `NO_ASSERTIONS` is a failure unless the scenario sets `evidence_only`, and an
  evidence-only run proves nothing.
- Assert state, not pixels: expose a `g_probe`-style struct (template
  `source/main.c`) and read its fields via `state`. Make sure the actor
  coordinates really cross the wall, trigger or hitbox the scenario claims to
  test, and name captures after what they show.
- No synthetic mockups presented as game evidence. Contact sheets, crops or GIFs
  assembled from real captures are fine if labelled as derived.
- To stage a scene for captures (many fields at once), use a sandbox-variant
  mailbox written by `poke` lists: `references/sandbox-pattern.md`.
- Report facts, inferences and unverified (hardware) items separately.
- UI changes: capture the initial state, perform the real gesture, capture the
  result, review layout, clipping and hitboxes against the project's `DESIGN.md`,
  fix and repeat. Use a close-up for small details.

### Input preflight (once per project and runtime version, not per scenario)

The emulator accepting a keypad bitmask does not prove the ROM reads it. Run a
scenario against the project's ROM where a button press and a touch each change
a probe field (the template's `g_probe.presses_a`, `last_keys`, `touch_x/y`),
asserted with `state_changes`. If it fails, every button/touch result is invalid:
fix the runtime/input boundary before changing game controls. Re-run it after
updating the runtime or the input code. `scenarios/*.template.json` are
illustrative, not proof.

Touch: x 0..255, y 0..191 (lower screen). Captures are 256x384 with the lower
screen at y >= 192, so subtract 192 from a capture y. `tap` holds until
`release`; release between independent taps.

## Performance rules (detail: `references/performance-architecture.md`)

- Budget: one frame at 59.826 Hz = **560,190 `cpuGetTiming()` bus ticks**
  (33.514 MHz); 33,514 ticks = 1 ms, not a frame. Always name the counter.
- No `float`/`double` in game code; use fixed point (8.8 / 12.12). Use the
  hardware divider and root (`div32`, `mod32`, `sqrt32`); avoid C `/` and `%` in hot loops.
- Read `references/performance-architecture.md` §3-5 before writing render, VRAM or
  DMA code: alignment, 8-bit writes, cache flushes and framebuffer modes behave
  differently on hardware than in the emulator.
- OAM, per 2D engine: 128 sprites, 32 affine matrices, per-scanline sprite limits.
- Measure on the DS. A feature that looks fine but drops below 60 FPS on the
  console is not done.
- **Memory and cartridge reads:** `references/memoria-y-carga.md`, before adding any content. Setup of NitroFS and audio: `references/nitrofs-audio.md`.

## Hardware loop (detail: `references/hardware-workflow.md`)

Build a `perf` variant (`DS_PERF`, `DS_REPLAY`, `DS_CRASHLOG` from
`templates/dsagent/`) with a replay generated from a scenario's `input_trace.json`.
After the user confirms the upload, they only open the ROM and wait for
`REPLAY_DONE`; then run `fetch-device-log.ps1` and read average, max, `over` and
`slow`. Compare A/B on the same replay. Rebuild the default variant before delivering.

## GDB

`validate-gdb.ps1` exposes ARM9 GDB for a concrete hypothesis (crash location,
breakpoint, registers). It needs the ELF sidecar for symbols and proves nothing
about audio, timing or hardware. Hardware-only crashes: the `ds_crash` log on the SD.

## DS upload

- Only after explicit user confirmation, valid for that one upload. Run
  `upload-rom.ps1 ... -DryRun` first (checks sha, staleness, variant), then
  `-ConfirmUpload` (with `powershell -NonInteractive -ExecutionPolicy Bypass -File scripts/upload-rom.ps1 -ProjectPath <worktree> -ConfirmUpload`). Upload the ROM built from the worktree you worked in.
- Before the boot check (also in `-DryRun`) it opens a TCP connection to the FTP host (10 s, no retry): if the DS does not answer it exits 1 with "La DS no responde por FTP" (`FTP_UNREACHABLE`). A ROM over 10 MB is refused as the full game unless `-FullRom` is passed, except a partial ROM (`build-partial-rom.ps1` leaves `<rom>.partial.json` with its sha). Without `-HostName`, if the DS does not answer it scans port 5000 on the /24 of every local IPv4 (≤10 s); a single hit that greets with an FTP `220` banner is saved in the gitignored `config/ftp.local.json` (machine-wide, all projects) and the upload goes on (`La DS está ahora en <ip> (guardado)`).
- It refuses `ROM_UNKNOWN` (sha differs from the last build) and `ROM_STALE`.
  `FTP_UNREACHABLE` means the DS is not running its FTP server: ask the user to
  open it; do not retry blindly. Settings come from `config/ftp.json`, the
  learned `config/ftp.local.json`, the project's `romUploadName`, an optional gitignored `.ds-game-dev/ftp.local.json`,
  then parameters.
- Boot check: with `bootCheck` declared, upload (also `-DryRun`) runs that scenario on the ROM first; `-SkipBootCheck` only if the user asks. Default upload cap is 1200 s (`-MaxTimeSeconds`).
- Boot receipt (`bootReceipt`): full game (`-FullRom`) and listed variants need a valid `<rom>.encendido.json`, checked also in `-DryRun`; `BOOT_RECEIPT_MISSING|MISMATCH|OUTDATED|INVALID` print the command that produces it. Run it; never write the file by hand. Order for the console: commit, build, receipt, upload; a ROM built before the commit carries a tag that does not identify it.
- Mini/partial ROMs: `build-partial-rom.ps1` (and `build-project.ps1 -BootScenario`) store `bootScenarios` in that ROM's buildinfo; the boot check runs those instead of `bootCheck`. `upload-rom.ps1 -BootScenario <path>` overrides both. A non-default ROM with none of them is `BOOT_CHECK_FAILED` (mini ROM sin escenario de arranque).
- `build-project.ps1` writes `include/build_tag.h` (`#define BUILD_TAG "branch@commit7"`, `*` = uncommitted source/include) and `gitBranch/gitCommit/buildTag` in buildinfo; the game can show it on screen. Report `buildTag` to the user.
- Report remote file, size, branch, commit and variant from `FTP_UPLOAD_RESULT`,
  and what the user should look for on the console. Flag a non-default variant
  (perf, debug) to the user as such.

## Boundaries

- Which document holds what: `references/documentos.md`. Do not invent product behaviour.
- Changes to this skill go on a branch/worktree of the skill repo
  (`.worktrees/<name>`), never on its `main` checkout.
- No Android/ADB, melonDS or NO$GBA unless the project authorizes it.
- The runtime's `--jit` is experimental (it froze a real ROM); never use it for evidence.
