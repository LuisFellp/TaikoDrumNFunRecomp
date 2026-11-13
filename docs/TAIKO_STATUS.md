# Taiko no Tatsujin: Drum 'n' Fun! recomp: status

Fork of LAS Recomp (MIT), branch `taiko`, based on `beta_6`. Target: Taiko no Tatsujin: Drum 'n' Fun! (Switch), the
player's own dump. No game files, generated code or keys are in this repository.

## The game

- AArch64 (`main.npdm` flags 0x17), SDK modules `main` (image 0x4464000, bss 55 MB), `sdk` (fully symbolized, 25 400
  exports), `rtld`. Main build ID `138A063437CB14ABF8BC5A5470565BFA830D002C`.
- `main.npdm` declares SystemResourceSize 0x1000000: nn::os enables its virtual-address memory manager.
- Bandai Namco's own engine (`nu` / Lumen: `romfs/Data/NX/{lumen,fumen,renderpipeline,shader,sound,...}`), NVN with
  **separable programs** (one program per stage, bound with the stage mask).

## Build (Windows, MSYS2 UCRT64)

    tools\venv\Scripts\python.exe tools\gen.py sdk <exefs>\sdk 0x7008000000 generated\sdk --hle runtime\hle\hle_symbols.txt --simd c --game taiko
    tools\venv\Scripts\python.exe tools\gen.py main <exefs>\main 0x7000000000 generated\main --simd c --game taiko
    make GAME=taiko -j build/lasrecomp.exe build/lasgame.dll
    .\play_taiko.ps1 [folder with exefs and romfs]     # log: taiko.log

`GAME=taiko` (mk/taiko.mk) drops the Link's Awakening parts (randomizer, HLE features, weather, recolour, texture
patches, overlay menu, launcher); `runtime/taiko/stubs.c` answers "feature off" for what the generic host still calls.

## Done (measured)

| Step | Evidence |
|---|---|
| Lift `main` + `sdk` | 21 933 + 34 982 functions, zero unsupported encodings, all 662 C files compile (clang 23, x86-64-v3) |
| Link host + game library | `build/lasrecomp.exe`, `build/lasgame.dll`, 0 undefined symbols |
| Boot | SDK init, services (sm, am, fs, aoc, pctl, time, hid, audren, audout), 301 `main` constructors |
| Vulkan | RX 9070 XT, swapchain, NVN device, render thread |
| Data | RomFS served as a raw image from the folder: 17 590 files, the game reads 128 MB and loads the logo scene |
| Audio device | `audout` opens (48 kHz stereo); `audren` is queried |
| Stability | 60 s runs, no crash; game loop at 60 Hz (vsync thread), host presents at the monitor rate |

## Fixes the port needed (all in the generic host)

1. `main` overlapped the `sdk` (LAS leaves 0x4000000): SDK_BASE moved to +0x8000000 under `GAME_TAIKO` (`rt.h`).
2. `svcGetInfo` 16 / 18 now report the NPDM's SystemResourceSize and program id (`kernel.c`, `main.c`).
3. RomFS folder detection no longer needs LAS's `region_common` marker (`services/fs.c`).
4. `BindProgram(NULL)` is a valid unbind (`cmdbuf.c`).
5. Command memory: the game gives 7 KB chunks and a no-op callback; the host grows lists with its own chunks (freed
   32 frames after retirement) (`cmdbuf.c`).
6. Separable programs: per-stage `BindProgram`, merged and cached per combination; compute has its own slot (`exec.c`).
7. Generator: LAS randomizer patch sites are not applied to other games (`gen.py --game taiko`).

## Fixes 2 (found by running it)

8. `nvnQueueFinish` / `SyncWait(all)` waited for the render queue to be empty, which never happens (the window loop
   queues a repeat present every refresh): the game's loader thread blocked and the game never got past its logo. It
   now waits for what was queued up to the call (`nvn/rqueue.c rq_drain`). No reference project has this queue.
9. `WaitProcessWideKey` marks the key before it lets go of the mutex (lost wakeups; same fix as Savage Wind Recomp).
10. `runtime/taiko/stubs.c`: `widescreen_present_crop` must write the crop (uv 0,0,1,1): left unset, the window showed
    one texel of the game image (flat colour).
11. `gen.py --game taiko` also clears the LAS randomizer's patch sites; `pace.c` hold_30 is off.

12. Array textures: the layer a copy writes to comes from the texture view (`SetLayers`), the region's z is 0. The host
    ignored it, so every copy hit layer 0 of the game's 2D array textures (BC7, 2048x2048, 2-10 layers) and the other
    layers - backgrounds, panels, illustrations - stayed empty: tip screens showed only text. `copy_region_dims` now adds
    the view's `min_layer`. Neither Savage Wind nor EoW needed it. Verified against a reference video of the game.

13. Swap interval: Taiko never waits for the vsync event, it relies on the present blocking until the Nth vsync of the
    60 Hz display. The host presented at the monitor's rate (165 Hz here): the game ran 2.75x too fast. `QueuePresentTexture`
    now queues the frame and then waits for `interval` virtual vsyncs since the previous present
    (`nvn/objects.c wait_swap_interval`; `vi_start_vsync_clock` starts the virtual display when the game never asks for
    its event). A game that waits for the vsync event itself (LAS) finds it already passed: no change there. Measured:
    frame period 16.7 ms. Boot hangs went from ~1 in 12 to 0 in 10 runs.
14. `hwopus` (runtime/taiko/hwopus.c, libopus): the Opus decoder the game streams songs and voices through; with the logging
    stub a song's loading screen never ended and there was no sound. Commands 0-9 of the decoder, 0-3 of the manager.

## Walk-through (scripted, hidden window, muted)

`LARECOMP_INPUT` injects buttons inside the process (no OS-level keys): title -> `L+R` -> Select Mode -> `A` (Taiko Mode)
-> controller choice -> `A` -> character -> `A` -> song select -> `A` ... -> a song. The frame numbers below are present
counts at 60 per second (the swap-interval wait made the counter 60/s):

    LARECOMP_INPUT="2400:L:10,2400:R:10,3000:L:10,3000:R:10,3600:L:10,3600:R:10,5200:A:8,6200:A:8,7200:A:8,8100:A:8,9000:A:8,9900:A:8,10800:A:8"
    LARECOMP_WINDOW_SHOT=15500 LARECOMP_EXIT_AFTER_SHOT=1 LARECOMP_NO_AUDIO=1

Verified against the Eden recording: Select Mode, the drum-controller dialog, character select, the song's play field.
Song "Takaneno Hanakosan" plays: 12 000+ Opus packets decoded (960 samples each), no failures, 60 fps, no hangs.
Stubs still hit on this path: only no-op `am` commands (ISelfController 11 / 13 / 14 / 16 / 91, IWindowController 10,
IApplicationFunctions 67 = SetGamePlayRecordingState); all correct as no-ops. Not exercised: Online Battle, Records, Game
Settings, eShop, local wireless (nifm, bsd, ssl, friend, ldn would be needed).

## Fixed: results-screen crash ("too many regions")

The kernel's region table (what QueryMemory reports) had 1024 entries. Taiko maps physical memory in 64 KB blocks
(MapPhysicalMemory: ~820 calls, ~270 unmaps in a song) and keeps ~700 fragmented regions from the first song on, growing
during play, so the table filled on the results screen. Fixes (kernel.c): the table holds 16384 entries; contiguous
physical blocks are kept as one region; UnmapPhysicalMemory(addr, size) removes / splits every region in its range.
`kernel_log_regions()` prints the table by type (called from hwopus every 30 decoders). Verified: a scripted run with
note hits through the whole song to the Results screen, no FATAL. The boot hang (~1 in 10) is still there.
User feedback: 60 fps feels bad ("incomodou bastante"): the game's logic is a fixed 60 Hz step, so smoothness needs frame
interpolation (LAS has `interp.c` / `frame_interp`), at a cost of latency: not looked at yet.

## Measured now

- The game boots to the loading screens and the title in about 40 s; the loading screen with the Don-chan scene
  renders correctly (all sprites, text, colours); ~180 draws a frame, 0 skipped, Vulkan validation layer: no errors.
- Frame / window shots: `LARECOMP_WINDOW_SHOT=<present frame> LARECOMP_EXIT_AFTER_SHOT=1` writes `build/build/window.png`
  (the present counter runs at the monitor rate: 165 per second here, the game at 60).
- Stability (before fix 13): about 1 boot in 12 stops presenting (the main thread sits in nn::hid six-axis reads, workers parked on
  condvars). Not understood yet; relaunching works. Pinning to 2 CPUs did not remove it (1 of 24).

## Open

- Reference: the user's Eden recording (2026-11-09) of the same flow: Bandai Namco logo (white), autosave notice, tip
  screens, TV screen, orange intro, title, hints, Select Mode menu. Intro, tips and title now match it frame for frame.
- No six-axis sensor emulation (the Joy-Con swing mode); buttons only. Keyboard defaults: A=K, B=J, X=L, Y=I, L=Q,
  R=E, ZL=1, ZR=3, +=Enter, -=Backspace, d-pad=arrows, left stick=WASD; pads through SDL.
- `audren`: the game queries it; sound plays (audout), nothing measured about its latency yet.
- Latency work has not started (see below).

## Debug switches added

`LARECOMP_TRACE_NVN=<n|-1>` (NVN calls with the first six arguments), `LARECOMP_VK_DUMP_GLSL=<folder>` (+ `LARECOMP_VK_NO_SPIRV_CACHE=1`: translated shaders), `LARECOMP_TRACE_LISTS_SKIP=<n>`, `LARECOMP_TRACE_LISTS=<n>` (opcodes of the first n
submitted lists), `tools/symcrash.py run1.err` (symbolizes host frames of a crash log). Existing: `LARECOMP_LOG_SKIPS`,
`LARECOMP_LOG_FILES`, `LARECOMP_HANG_DUMP`, `LARECOMP_FNPROF` (+ `LARECOMP_FNPROF_OUT=<absolute path>`),
`LARECOMP_DEBUG_FRAME`.

## Latency plan (not started)

Goal: the lowest input-to-sound and input-to-screen delay the game allows. Measure first (button -> `GetNpadState` ->
hit sound in `audren` -> frame on screen), then: input polled as late as possible in the frame, render queue depth 1,
low-wait present mode, small WASAPI buffer for the `audren` mix. References: OpenTaiko and Waddamburo (MIT) for
judgement windows and offset handling.

## High refresh rate: extrapolating frame generation (`play_taiko.ps1 -Smooth`)

The game steps at a fixed 60 Hz and polls the pad 3 times per frame, in a burst (`LARECOMP_LOG_POLL=1`), so the input
floor is one 60 Hz frame. On a 165 Hz display 60 fps shows 3-3-2 refreshes per frame (judder). `-Smooth` sets
`LARECOMP_INTERP=on LARECOMP_INTERP_MODE=extrapolate`:
- `ip_extrap` (vulkan/device.c): the game's own image is presented first, nothing held back; refreshes until the next
  frame's work reaches the render thread (`rq_newer_item`) show the frame replayed with its uniforms carried on
  (t = 1 + k/ratio, at most 2).
- `interp_prepare` (interp.c): an element is carried on only if its last two steps were equal (10%); otherwise it shows the
  game's value (a draw paired with the wrong note, easing, a hit's pop). First version flickered because the Vulkan path
  had no extrapolation at all (it interpolated, `mids = round(hz/60) - 1`, which held the game at 55 fps on 165 Hz).
- Measured hidden (165 Hz, RX 9070 XT, muted): 60.0 game fps, 165.0 presents/s, no gap over 1.5 refreshes. Extra latency:
  the next game image waits at most one refresh (4 ms at 240 Hz) behind an in-between already being presented.
- `LARECOMP_EXTRAP_SHOT=<frame>` writes build/build/mid.png, the first in-between at or after that frame.
Not verified by eye on a live window: ask the player.

### Judder measurement and the refresh-grid carry-on (2026-11-09, late)

- `LARECOMP_JUDDER_LOG=<file>` writes "time_ns frame position" per image shown (extrapolate mode); `tools/judder.py <file>` gives the
  error of the motion against a steady pace, per 2 s window of steady 60 fps. 165 Hz, hidden run: images held (no frame generation)
  4.85 ms RMS, extrapolating 1.9 ms RMS. The times are those of presents the software paces itself (ip_space), so the lateness of
  an image against the display's own vblank is NOT measured: this log cannot see a display-side judder.
- `LARECOMP_EXTRAP_GRID=1` (`play_taiko.ps1 -Smooth -Grid`): each image, the game's own too, is carried on to its place on the refresh
  grid (`ip_extrap_begin`: phase = earliest arrival over 120 frames). Judder log: 1.91 ms with it, 1.89 ms without - no
  measurable difference, so it is off by default and left for a comparison by feel.
- `LARECOMP_EXTRAP_SHOT_EVERY=<n>,<from>,<to>`: one in-between image every n frames to `build/build/mid_<frame>.png`.
- Not reproduced: the black card / overlapping titles on the song-select screen seen in a recording of -Smooth (60 generated frames
  of a scrolling list looked sane). Boot hang seen twice in ~8 hidden runs.
