# agentic-ds-dev

A skill for AI coding agents (and developers) that build Nintendo DS homebrew in
C with libnds and BlocksDS on Windows. It bundles:

- a Dockerized BlocksDS toolchain (incremental builds, build variants);
- a headless DeSmuME runtime with scripted input, memory-state assertions,
  captures, debug-log capture, savestates and an ARM9 GDB stub;
- host-test support (C tests with sanitizers), a ROM-side kit for on-device
  profiling, replay and crash logs, and FTP upload to a DS;
- the way of working: shared rules, document templates, helper agents and an inbox
  board per game, so a new game starts from one message.

The agent entry point is `SKILL.md`; detailed material is in `references/`.

## Install on a new PC

Windows 10/11. In PowerShell:

1. As administrator, then **restart**:
   ```powershell
   wsl --install
   winget install Git.Git GitHub.GitLFS Python.Python.3.13 Docker.DockerDesktop Anthropic.Claude
   ```
2. After restarting: finish creating the Ubuntu user, open Docker Desktop once, and in a **new** console:
   ```powershell
   git lfs install
   pip install pillow numpy
   wsl -u root -- sh -c "apt-get update && apt-get install -y python3 gcc gdb-multiarch"
   ```
3. Tell Git who you are, if it does not know yet: `git config --global user.name "..."` and `git config --global user.email "..."`.
4. Clone the skill wherever you like and link it for Claude Code (junctions, no admin rights):
   ```powershell
   $skill = "$HOME\skills\agentic-ds-dev"
   git clone https://github.com/marloquemegusta/agentic-ds-dev.git $skill
   New-Item -ItemType Directory -Force "$HOME\.claude\skills" | Out-Null
   New-Item -ItemType Junction -Path "$HOME\.claude\skills\ds-game-dev" -Target $skill
   New-Item -ItemType Junction -Path "$HOME\.claude\skills\buzon" -Target "$skill\buzon"
   ```
   Keep those two names: the projects refer to them.
5. Install and check the toolchain:
   ```powershell
   powershell -ExecutionPolicy Bypass -File "$HOME\.claude\skills\ds-game-dev\scripts\setup.ps1"
   powershell -ExecutionPolicy Bypass -File "$HOME\.claude\skills\ds-game-dev\scripts\check-toolchain.ps1"
   ```
   The last line must say `DS_TOOLCHAIN=PASS`.
6. Open Claude Code (desktop app, signed in) in an empty folder and ask: «hazme un juego de DS de …».

To update: `git -C "$HOME\.claude\skills\ds-game-dev" pull`. Every game gets the improvement, because games link to the skill instead of copying it.

The inbox board is a private claude.ai artifact and its sessions need the desktop app. Without them a game is still created; only the board is missing.

## Runtime

`setup.ps1` downloads the runtime from the GitHub release (`-ReleaseTag`) and
verifies it against `runtime/SHA256SUMS`; it fails on a mismatch unless
`-AllowUnverified` is given. The release can lag the local `agent-2` build: after
patch changes, or if `check-toolchain.ps1` reports an older `agent_version`, run
`.\scripts\build-runtime.ps1` (WSL; applies `runtime/patches/` to the pinned
DeSmuME commit and updates `SHA256SUMS`). See `references/desmume-agent.md`.

## Scripts

| Script | Purpose |
| :--- | :--- |
| `setup.ps1` | Install the runtime and the BlocksDS image |
| `check-toolchain.ps1 [-ProjectPath]` | Verify Docker, image, WSL, runtime, gcc |
| `new-game.ps1 -ProjectPath -Title [-Story]` / `-Adopt` / `-Commit` | Start a game or adopt an existing project: repository, documents, helpers, first commit |
| `boot-receipt.ps1 -ProjectPath -RomPath` | Prove that a ROM boots and leave the receipt that the upload demands |
| `check-docs.ps1 -ProjectPath` | Check the project documents: present, within their caps, no unfilled marks |
| `scaffold-project.ps1 -ProjectPath [-Title]` | Create the layout, `project.json` and starter files |
| `build-project.ps1 -ProjectPath [-Variant] [-Define] [-Clean]` | Build the ROM |
| `run-host-tests.ps1 -ProjectPath [-Filter]` | Run `hostTests` commands and `tests/c/test_*.c` |
| `run-scenario.ps1 -ScenarioPath [-ProjectPath] [-RomPath] [-OutputPath]` | Run one scenario |
| `run-scenarios.ps1 -ProjectPath [-Filter] [-Tag]` | Run many scenarios in one process |
| `validate-gdb.ps1 -RomPath` | ARM9 GDB breakpoint and register check |
| `upload-rom.ps1 -ProjectPath -RomPath (-DryRun \| -ConfirmUpload)` | FTP upload (needs user confirmation) |
| `build-partial-rom.ps1` | Small ROM with only the files a test needs |
| `look.py <out_dir>` | Captures as crops, contact sheets or GIF |
| `wait-for.ps1`, `clean-build-cache.ps1` | Wait on a condition; remove a project's build containers |
| `fetch-device-log.ps1 -ProjectPath -RemoteFile` | Download a log written to the SD card |
| `build-runtime.ps1` | Rebuild `libdesmume.so` from the pinned upstream plus patches |

## Layout

| Path | Content |
| :--- | :--- |
| `SKILL.md` | Agent instructions |
| `buzon/` | The inbox: requests, sessions, board and disk (its own skill) |
| `ayudantes/`, `hooks/` | Instructions of the helper agents and their hook, shared by every game |
| `references/` | `arranque` (new game), `forma-de-trabajo` (shared rules), `documentos`, `memoria-y-carga`, `scenario-format`, `verification-levels`, `host-tests`, `hardware-workflow`, `performance-architecture`, `nitrofs-audio`, `partial-rom`, `sandbox-pattern`, `desmume-agent` |
| `templates/docs/`, `templates/claude/` | Project documents and Claude Code files |
| `templates/project/` | Starter game, smoke scenario, example C test |
| `templates/dsagent/` | ROM-side kit: `ds_log`, `ds_perf`, `ds_replay`, `ds_crash` |
| `templates/host-test/ds_test.h` | Single-header C test harness |
| `templates/blocksds-test/` | Default BlocksDS build template |
| `tools/scenario_to_replay.py` | Scenario or input trace to on-device replay |
| `runtime/` | Runner, patches, prebuilt binaries (`bin/` is fetched by `setup.ps1`) |

## Tests

`python -m unittest discover tests` (runner and replay converter).
