@AGENTS.md

# Taiko Drum 'n' Fun recomp: project rules (set by the user, 2026-11-13)

## Goal
Native 120 Hz: the logic, the note judgment, the note scroll and the animations update 120 times a second for real.
Not 60 Hz with extra frames on top.

## Fixed rule (not negotiable)
No technique that generates, interpolates, extrapolates or duplicates frames: frame generation, interpolation between
states, reprojection, frame doubling, motion smoothing, or rendering at 120 over a 60 Hz simulation with a blend.
Do not propose any of them either, as an "intermediate step", a "fallback" or "for now".

Clarification (user, 2026-11-13):
- FORBIDDEN: anything that WAITS for a future frame or state (frame generation, interpolation between simulated
  states, reprojection).
- ALLOWED: evaluating animation authored by the artists at a fractional time (the tween between keyframes that are
  already in the data). That adds no latency.

Why: it is a rhythm game. Interpolation needs the next frame, so it delays the image by at least one simulation frame
(~16.7 ms at 60 Hz), against the audio and the input; the "Good" window is a few tens of ms. The artifacts seen came
from that. 120 Hz is wanted to lower latency.

If native 120 Hz turns out not to be feasible: STOP, give the concrete evidence (address, code, what blocks) and wait
for the user's decision. Do not implement an alternative on your own.

The existing `-Smooth` / `-Grid` switches of `play_taiko.ps1` (LAS Frame Generation, extrapolate mode) fall under this
rule: off by default, not to be used, extended or recommended.

## Phases (each ends with a stop and the user's OK)
1. Research of existing tools and work (web, GitHub), without touching the binary. Short report: link, what it is,
   relation to frame rate / timing, what can be reused, and what was NOT found. No invented project names.
2. Read-only analysis (REA): main loop and how it measures time; time constants (60.0f, 1/60, 16666 us, 0x3C, swap
   interval, IsFixedFramerate) with addresses; where the judgment reads time (audio position, real clock or frame
   count); every per-frame system classified (logic/judgment, note scroll, Lumen timelines, .nusktb character
   animation, effects, input) and whether its rate can be doubled cleanly. Table + conclusion. No patch.
3. Patch, only after approval: minimal, documented, one at a time, each reversible. The judgment keeps the same
   windows IN MILLISECONDS as at 60 Hz (values shown before and after). Validation: a whole song in sync with the
   audio; characters and effects at normal speed (the "super fast characters" bug); input-to-image latency at 60 Hz
   against 120 Hz.

## General
- Never write to the original dump; work on a copy.
- Always separate what is PROVEN (address, code read) from what is a HYPOTHESIS.
- Engine facts and leads: docs/TAIKO_STATUS.md and the notes below.

## Confirmed facts (from the user, 2026-11-13)
- "NS1" is this game: Taiko no Tatsujin: Nintendo Switch Version / Drum 'n' Fun. NS2 = Rhythm Festival, which is Unity.
  Confirmed by a community mod developer (cainan-c, author of "Taiko no Tatsujin - Song Conversion Tool", which supports
  NS1 and PS4) and by the Japanese fumen wiki.
- NS1's engine: Bandai Namco's NU library, the same as Drum Session (PS4) and Nijiiro. Main evidence: the `nu::` / `nufw`
  classes found in the binary.
- The English Wikipedia says "Unity" for Drum 'n' Fun. That is WRONG (a mix-up with Rhythm Festival): ignore it.
- The Nijiiro arcade runs at 120 fps natively since March 2020 (Famitsu, 4Gamer, GAME Watch). Whether NS1's 2018 code
  has that path is what phase 2 has to show.

## Phase 2 findings (2026-11-13; read-only, on a scratchpad copy of `main`; guest addresses, main at 0x7000000000)
Tools: capstone scripts + Ghidra 12 headless with JDK 21 (REA cannot decompile this target on Windows: its Ghidra
provider takes PE only). RTTI class names are present (`App::...`, `TaikoCore::...`) although symbols are stripped.

PROVEN (code read):
- Play clock, `App::EnsoGameManager` update `FUN_70001d9870` (also `FUN_70001db1f0`): `frames(+0x5a0) += 1;
  frameTime(+0x598) = frames * 16.666754645` (double at 0x70007991b0, used only at 70001da624 / 70001da64c / 70001db2e8 /
  70001db4cc); `soundTime = base(+0x590) + sound->vtbl[0x80]() * 1.00000641701` (0x70007992d8);
  `acc += soundTime - frameTime`; every 10 updates, or when soundTime jumps over 22.1 (0x7000799248), `offset(+0x5a8) =
  acc / n`; `playTime(float) = frameTime + offset`. So: a fixed step per update (ms), pulled to the audio position.
- That playTime goes to `App::TaikoCorePlayer` update `FUN_7000252270` and then `TaikoCore` update `FUN_70006b1e70(float
  time, core)` (time -= note adjust at core+0x64968). The judgment (`FUN_70006b7f50`) compares float times:
  `time <= noteTime + window`.
- Timing windows: the fumen loader `FUN_70006b3390` copies the header's GOOD / OK / BAD floats raw (first non-zero of the 36
  triples) into the player block (+0x28 / +0x2c / +0x30, again at +0x34..+0x3c). No conversion to frames.
- Lumen timelines, movie update `FUN_7000645ac8`: `acc(+0x9c) += fileRate; while (acc >= rate(+0x98)) { acc -= rate;
  advance one frame; time_ms(+0xa0) += 1000 / fileRate }`. `rate` is set by `FUN_7000645a7c` (wrapper `FUN_70001f3da0`);
  at creation it is copied from the file. Frames per update = fileRate / rate. Callers set 60.0 when the movie's script
  method `IsFixedFramerate` is true, else 5400 / x (a tempo sync).
- Input is read inside the update (`FUN_70000bf270`, `nn::hid::GetNpadState`), not on a timer. The only periodic timer
  thread is the controller vibration (`nn::hid::VibrationNode::Update`).
- Audio is mixed on its own thread (`FUN_70002ec280`, `GetReleasedAudioOutBuffer`), independent of the frame rate.
- No 1/60, 16.6667 or 16666 constants anywhere else; 60.0f only in the Lumen wrapper (0x7000041b98, 0x7000041c3c,
  0x70000420b4, 0x70000cd230); the 120.0f sites are a default tempo in TaikoCore's play state, not a frame rate.
- The game has no frame limiter of its own: its pace is the present (it ran 2.75x too fast unpaced at 165 Hz).

NOT analysed yet (unknown, not assumed): how the note scroll reads the time for drawing; the skeleton animation
(`.nusktb`) and effect / particle step; the mini-game's clock (`FUN_70000dc690`); the menus' logic.
Web: the content of JConfig's "144 FPS patch" for Nijiiro was not found anywhere. TaikoArcadeLoader only forces the
Present sync interval to 0 (JPN39: 0x14064C7E9, JPN08: 0x140517339) and adds a software limiter (`fpslimit = 120`).
Fumen (vivaria/tja2fumen, MIT): 520-byte header, bytes 0-431 = 36 x (GOOD, OK, BAD) float32; Hard/Oni 25.025 / 75.075 /
108.442, Easy/Normal 41.708 / 108.442 / 125.125; measure offsets in ms.

## Pre-phase-3 checklist (user, 2026-11-13) - state when the session's usage limit was reached
Done:
- Step constant 0x70007991b0 is a DOUBLE, bits 0x4030aab06eb2bb29 = 16.666754645 ms. Exact half = exponent - 1 =
  0x4020aab06eb2bb29 = 8.3333773225 ms. Its 4 uses are all time: 70001da624 and 70001da64c multiply the frame count by
  it; 70001db2e8 and 70001db4cc divide a time by it to get the frame count back (resync). The audio correction's
  period is counted in updates (`n % 10`): at 120 Hz it would average over 83 ms instead of 167 ms; its jump limit is
  22.1 in ms.
- PS4 reference patch: not public. Full trees (354 paths each) of illusionyy/PS-Game-Patch (the former
  illusion0001/GoldHEN repository) and of cainan-c's fork (main) hold no Taiko / Drum file; nothing in cainan-c's other
  repositories mentions it.
- The play-screen classes are known by RTTI: App::EnsoGraphicNote (vtable 0x7000d0c558, functions 0x7000229e40..,
  big ones 0x700022a370 and 0x700022b8a0), EnsoGraphicLane (0x7000222d00..), EnsoGraphicLaneHit (0x7000224a20..),
  EnsoGraphicRenda, EnsoDonAnimation, EnsoGraphicDancer. Decompiled to scratchpad decomp/gnote.c but NOT read yet.
Left: (1) how notes, lane and hit effects are drawn (read gnote.c); (4) whether Lumen data holds tweens or baked
frames, and whether one rate value can be set to 120; (5) the pacing plan; (6) .nusktb / effects, mini-game clock
(FUN_70000dc690), then the empirical 120 Hz test on a copy. No patch applied.

## Known so far (proven by reading the dump's `main`, read-only)
- Engine: Bandai Namco's "NU" framework (`nufw`, `nu::` classes, boost 1.59), UI "Lumen" (`.nulstb`), skeletons
  `.nusktb`, audio `nus3`. Same family as Taiko Drum Session (PS4), NS1 and the Nijiiro arcade. Not Unity.
- `main` is stripped (19 symbols): names come from strings only.
- Code that references strings (guest addresses, main at 0x7000000000): `IsFixedFramerate` 0x7000042084,
  `SetNoteAdjust` 0x7000116a38 / 0x7000116b0c, `UpdateNoteAdjust` 0x7000117ecc, `getTime` 0x700065b480.
- The logic advances one fixed step per presented frame: unpaced it ran 2.75x too fast on a 165 Hz display.
- Hypothesis: `IsFixedFramerate` / `getTime` may belong to Lumen's script layer, not to the engine loop.

## Pre-phase-3 update (2026-11-13, later)
PROVEN: mini-game clock `FUN_70000d2540` is the same model as the main one: `t(+0x94) += float 16.6667` (0x7000797b34, a
separate FLOAT constant, NOT the double at 0x70007991b0) per update, audio correction every 10 updates (`n%10`) or jump >23.0;
the result goes to `*(state+0x19c)` read by `FUN_70000d1fd0`. So a 120 Hz patch needs this second constant too.
PROVEN (empirical, in-memory research switches in runtime/taiko/ratetest.c, hidden+muted): with LARECOMP_TAIKO_HZ=120 +
LARECOMP_TAIKO_STEP=half the game boots and presents ~117 fps (60 Hz baseline: 60.0 fps). NOT characterized: at the same wall
time (25 s) the scenes differ (60 Hz: tutorial screen; 120 Hz: intro/title art), runs are not deterministic, so "what runs 2x
fast" is still open and needs a controlled test (same input script, same scene).

## Pre-phase-3 results (2026-11-13, evening) - research on the in-memory copy, nothing permanent
Research tooling (all off by default; `runtime/taiko/ratetest.c`, `#ifdef GAME_TAIKO` hooks in input.c, device.c, record.c,
vi.c, objects.c; plus UNCOMMITTED hand injections in the git-ignored generated/main/main_{150,261,344,382,466,477}.c made by
scratchpad/inject_trace.py, originals in scratchpad/orig_gen: regenerate to drop them). Env switches: LARECOMP_TAIKO_HZ,
_STEP=half, _MINI=half, _LUMEN=half, _TRACE=<prefix>, _LAT=1, _CALIB=<n>. Scripts: scratchpad trace_test.ps1, boot_test.ps1,
pm_run.ps1, analyze.py.
PROVEN (numbers):
- 60 Hz: 60.00 updates/s, play clock / wall = 1.0000. 120 Hz + STEP=half + LUMEN=half (with muted audio): 120.00 updates/s,
  1.0000, step 8.3334 ms, 53 Lumen movies with the SAME speed histogram as 60 Hz (44 at 1.0x, 8 at 1.85x = BPM-synced,
  1 at 0.35x): nothing at 2x. Without the halving the same run gave 1.9973x. Audio pull (offset): 60 Hz -6.3..+12.4 ms,
  120 Hz -1.5..+3.5 ms.
- The 117 fps seen before was my own screenshot hook (a ~60 ms stall every 250 frames), not the pacing.
- Constants (rule: halve only advance per update; durations/tolerances/windows in ms stay):
  0x70007991b0 double: DIVIDE (frames x step). 0x7000797b34 at 0x70000d25b4/d25d0 (mini-game clock): DIVIDE (code).
  0x7000797b34 at 0x70000a9940/0x700024dec0: KEEP (1-frame tolerance in ms). 0x7000797b10/c80 (+-8.34 beat window): KEEP.
  0x7000797c4c 33.3 (FUN_70006b8700): KEEP (upper tolerance in ms of a note-selection window). 0x7000797ca4 (16.68, mini-game
  start): DIVIDE (hypothesis: one step of lead). 0x7000797b34 at 0x7000107d44 (calibration measurement, counts updates):
  DIVIDE (hypothesis), 0x7000797c00: undecided. 0x7000797c84 / bec (+-4.16668 ms): KEEP, PROVEN: forcing the saved adjust
  to -8 gives +33.3334 ms at both 60 and 120 Hz; +8 gives -33.3334 ms at 120 Hz (60 Hz run hung at boot, to repeat).
  The conversion f_70001d9610 (saved int x 4.16668 ms -> ms, handed to f_70002525c0) is rate independent.
  0x7000797ca8 (-1/60 s, FUN_70002ddc00): animation evaluated at an absolute time, undecided/likely keep.
- Lumen: 60.0 (IsFixedFramerate) and 5400/bpm both mean "frames per update = fileRate / value": one patch at the accumulator
  0x7000645c8c (add fileRate/2) covers every movie. Format: LMB frame/placeObject records per frame; no tween/ease tag found:
  hit effects / lane_hit look frame-stepped (not proven). Optional Phase 3 item (user): interpolate transforms between two
  consecutive authored frames (the next frame is in the file) where there is no discontinuity; not implemented.
- Latency input -> vkQueuePresentKHR (menu, scripted random-time presses, n~130): 60 Hz mean 14.37 ms (p95 25.2), 120 Hz mean
  9.34 ms (p95 17.1). Display scan-out not measured: PresentMon 2.6.0 (GameTechDev, unelevated) lost the target in 3 of 4
  captures; the one capture showed "Composed: Flip" (DWM composition, windowed) with display metrics NA. Needs an elevated run.
- 39 ms peak: scene transition with 83 MB of texture uploads (menu); none in 112 s of music at 120 Hz (max interval 16.7 ms).
- Boot hang: 60 Hz 0/10 (+1 earlier), 120 Hz 1/10 (+2 earlier). All hang reports have the same shape (cp60 at 60 Hz too): 10
  worker threads idle on condvars for 30 s, main thread (80) busy in an sdk mutex path on mutex 7151007118 while thread 86
  waits on its condvar 7151007124; thread 88 is a 16 ms polling loop (f_70002998d0: SleepThread 16 then checks a flag). So
  it is NOT a frame- or vblank-counted timeout; looks like a lost wakeup / mutex-condvar race in the runtime (unfixed).
Still open: mini-game start-to-first-beat comparison (needs the mini-game scene: the user plays it once per rate with
LARECOMP_TAIKO_TRACE, or gives the menu sequence), the calibration measurement screen, PresentMon elevated, .nusktb timing.

## Phase 3 (partly approved 2026-11-13) - state
Approved and DONE (git, branch `taiko`, one commit per change): play-clock constant (0x70007991b0, exponent - 1), Lumen accumulator
(0x7000645c8c, generator patch tools/patches_taiko.py), pace.c's period from the configured rate. Setting: `taiko_hz = 60|120` in
larecomp.ini, or LARECOMP_TAIKO_HZ. Regenerate with `cd tools && ../tools/venv/Scripts/python.exe gen.py main <dump>/exefs/main
0x7000000000 ../generated/main --simd c --game taiko` (not with -I: it drops the script's directory from sys.path).
NOT approved until tested: mini-game clock (0x7000797b34 at 0x70000d25b4 / d25d0, 0x7000797ca4) and the calibration measurement
(0x7000107d44, 0x7000797c00). At 120 Hz the mini-game therefore still steps 16.67 ms per update (expected to run 2x fast).
Verified with the PERMANENT mechanism (hidden, muted, audio on at gain 0), a whole 112 s song:
  60 Hz : 60.00 updates/s, play clock / wall 1.0000, audio offset -5.8..+13.4 ms
  120 Hz: 120.00 updates/s, play clock / wall 1.0000, audio offset -2.5..+3.4 ms (interval median 8.43, p99 8.68, max 16.9 ms)
  Lumen movies (53): identical speed histogram at both rates (44 at 1.0x, 8 at 1.85x = BPM-synced, 1 slow).
Measurement tooling (all inert unless asked): LARECOMP_TAIKO_LUMEN_LOG=<file>, LARECOMP_TAIKO_CLOCK_LOG=<prefix> (probes: gen.py PROBES,
tools/patches_taiko.py), scripts/taiko_clock_log.ps1 (the user plays, prints clock / wall per clock), scripts/presentmon_capture.ps1.

## Presentation
- Borderless full screen (`fullscreen = 1`): MAILBOX present mode, the compositor may still be in the path (PresentMon showed
  "Composed: Flip" in a window; not yet measured in full screen).
- Exclusive full screen (`fullscreen = 1` + `fullscreen_exclusive = 1`, Windows, VK_EXT_full_screen_exclusive, runtime/nvn/vulkan/
  fse_win32.c): there is no mailbox in exclusive mode, so the present mode is IMMEDIATE (FIFO queued frames and fell to 78 fps in a
  scene). Immediate means the image goes to the display as soon as it is presented: THE DISPLAY MUST BE ON VRR (FreeSync) or
  frames tear. At 120 Hz on the 165 Hz VLK2700 with FreeSync nothing tears below the panel's maximum; without VRR it would tear.
  Acquired on the RX 9070 XT, 120.0 fps steady for 40 s. The user checks FreeSync in Adrenalin and on the monitor and runs
  scripts/presentmon_capture.ps1 elevated to see "Hardware: Independent Flip" / "Legacy Flip" and the display intervals.

## Boot hang (open, a runtime bug, not rate related)
Baseline: 60 Hz 2/30 hangs, 120 Hz 2/30 (plus 1 and 2 earlier). Review of runtime/kernel.c (arbitrate lock / unlock, wait / signal
process-wide key): ordering matches Horizon; no defect found. The exclusive monitor (runtime/cpu.h EXCL, tools/lifter.py ldst_excl) is a
CAS: ldxr remembers address and value, stxr is a compare-exchange of that value, clrex clears the address; so it has ABA (a stxr
succeeds if another thread wrote and restored the same value) and succeeds after another thread wrote the same value. Whether that
matters here is not shown. The hang dump now samples each running thread's pc / lr for 3 s (kernel.c hang_sample_threads).
Hang shape: main thread 80 not in the kernel, inside the Lumen script code ("speedx2" strings); worker 86 idle on a condvar.

## Package for other people (scripts/make_taiko_dist.ps1 -> build/dist/TaikoRecomp-<date>.zip)
No game code in it (no lasgame.dll, no generated/, no game files): the exe + its DLLs (MSYS2's, FFmpeg is a GPLv3 build there; `make
deps-windows` gives the LGPL one) + the generator (tools/) + headers. Jogar-60Hz.exe / Jogar-120Hz.exe (scripts/dist/launcher.c) ask for
the game folder once (jogo.txt), run scripts/dist/setup.ps1 the first time (Python venv, pinned zig 0.17.0, gen.py main + sdk, zig cc of
the 663 files, link -> lasgame.dll + .id next to the exe), then start the game and write verbose logs to logs\ (clock csvs, Lumen speeds,
LARECOMP_LOG_HITCH_MS = 1.4 periods, LARECOMP_LOG_PACE, the game's output). Verified from a clean extract (a folder with a space in its
name too): setup -> lasgame.dll -> game at 120.0 fps. Windows PowerShell 5.1 gotchas fixed on the way: "$name:" in a string, native stderr
fatal under 'Stop', Expand-Archive into an existing folder, ExitCode empty without .Handle, Start-Process does not quote arguments.
Only the build ID 138A063437CB14AB is accepted (setup stops otherwise).

## Mini-game clock (user approved 2026-11-13)
Patched at the two USE sites 0x70000d25b4 / 0x70000d25d0 (tools/patches_taiko.py, taiko_mini_scale 0.5 at 120 Hz), not the constant:
0x7000797b34 is also the 1-frame tolerance in ms at 0x70000a9940 (main_132) and 0x700024dec0 (main_342) and the calibration count
at 0x7000107d44 (main_185); those three still read 16.6667 (checked in the generated code: only main_150 carries taiko_mini_scale).
Before: at 120 Hz the mini-game clock ran 1.9999x real time (two logs: 94.5 s and 41.2 s) = intro, countdown and the game 2x fast.
The 60 Hz mini segments at 0.97 / 0.98 are pauses: each holds one 300 ms gap with no clock update; over the other intervals 1.0001 / 1.0000.
0x7000797ca4 (16.68, start of the mini-game: clock = start + 16.68, audio started there, FUN_70000d2150) is NOT changed: the game pulls
the clock to the audio every 10 updates (offset +0x98), so it only matters in the first updates; decide from the audio-to-clock offset
(mini.csv offset_ms) of the SAME mini-game at 60 and at 120 Hz (60 Hz alone varies by mini-game: -2.5 / -44 / -36 / -31 ms).

## Crash at the end of a mini-game's results screen (open; found 2026-11-14)
Reproduced at 60 Hz (so not the rate, not the mini-game clock patch: its scale is 1.0 at 60) and at 120 Hz, always the same: c0000005
accessing 0x28 in guest f_70005f54f0 (x20 = 0: the object returned by f_70005f8b60(1, id), a lookup that returns null when the entry
is gone, is used without a check; x19 = this is valid), right after the save mount / a hwopus decoder open, leaving the results screen.
Same pc, lr and registers each time. First read as deterministic; THE SINGLE-CORE RUN CONTRADICTS THAT: 120 Hz with every thread on one CPU
(scripts/taiko_crash_ab.ps1 -Case 3) played 10 mini-games to the end of the results screen in a 16 min session with NO crash (normal runs: 3 crashes
in 4 sessions with a mini-game; the 4th had one exit and none; about 55 % per exit, so P(0 of 10) is about 1e-4, not 1e-7 as first written), 120 fps
median, mini-game clock 0.9999 over 767 s. So the crash needs threads running
in parallel: a race (an object destroyed or not yet published while another thread looks it up). Same direction as the boot hang (0/30 pinned vs 2/30).
Pinning also changes all timing, so this is strong evidence, not proof of the mechanism. The crash report now prints the guest call chain
("guest frames:", runtime/dispatch.c). Callers of f_70005f54f0: 70005f53c4, 70005f53dc, 70005f59c4, 70005f5b14. Runtime vs Horizon: guest threads are
host threads running in parallel on all cores; the guest core is only stored; plat_thread_guest(prio) is empty on Windows; priority only picks who a
signal wakes. Horizon: 3 app cores, a thread stays on its core, strict priority preemption per core. Not fixed.
Sound: LARECOMP_AUDIO_GAIN empty (PowerShell 7 SetEnvironmentVariable(name, $null) leaves an EMPTY variable for a child) was read as gain 0;
the game now treats an empty value as unset and the scripts use Remove-Item Env:.

## Thread cores (2026-11-20)
The game asks for real cores (logged by kernel.c): of the first 11 threads 10 use CreateThread core -2 (the process default: main.npdm says default
core 0, main thread priority 44) and one core 3; then SetThreadCoreMask: one thread ideal 1 (mask 2), one ideal 3 (mask 8), three floating
(ideal -1, mask 7). Until now the runtime stored every thread as core 0 and ignored SetThreadCoreMask. Experiment LARECOMP_PIN_BY_CORE=1
(Windows, off by default, commit 0dc3558): each guest thread runs on the host CPUs of its guest core(s) (cores 0..3 -> logical CPUs 2, 4, 6, 8), so
threads the game keeps on one core never run at once (Horizon: one thread per core; this still time-slices, no strict priority). 120 fps held in a
25 s boot. Tests: scripts/taiko_boot_stat.ps1 (boot statistics: -PinByCore, -Cpu n) and scripts/taiko_crash_ab.ps1 (needs a player; add a case for it).
Reference read: docs/REFERENCES.md (Triforce, GPL: ideas only).

## Boot hang: the memory map (2026-11-20) - strong evidence, fix not yet validated
Hang report (host rip sampler): thread 80 spins INSIDE the game function f_700823c3f0 (sdk module): a lock-free read of a 17-entry ring of 0x68-byte
states from the HID shared memory (ring at x8 + 0x2588, count at +0x2580; it retries until the sampling numbers are consecutive). In the hung boots the
memory it reads is not HID data (patterns like aaaaaaac00000000, 4924924924...), the pointer is always shmem base + 0xda00.
Cause found in kernel.c: MapPhysicalMemory (svc 0x2C) memset()s the range and adds it to the region table WITHOUT checking that the range is free (Horizon
refuses with InvalidCurrentMemory and the game's allocator tries another address); MapSharedMemory (0x13) and MapMemory (0x04) do the same; and the
table (regions[]) was touched by these svcs on several threads with no lock. LARECOMP_REGION_CHECK=1 (region_add logs a region added over another):
  no lock, 60 boots at 60 Hz: 54 booted, 6 hung; 19 boots had an overlap; ALL 6 hung boots had a MapPhysicalMemory range over a 0x40000 shared memory
  (= the HID one); the 12 surviving boots with an overlap were 8 over a 0x1000 shared memory and 4 over a 0x40000 one.
  P(all 6 hangs among the 10 boots with a 0x40000 overlap) = C(10,6)/C(60,6) = 4e-6.
Changes in the tree (not built / committed until the A/B run ends): mem_lock around the memory svcs (default on, LARECOMP_MEM_LOCK=0 off), region overlap
detector (LARECOMP_REGION_CHECK=1), and LARECOMP_MEM_STRICT=1 (a map over a used range fails with 0xD401, as on Horizon). To test: B = lock on, 100 boots
(running); C = strict, 100 boots. The pinned-by-core experiment did not change the hang rate (53/60 vs 55/60), so it is not the mechanism.
The crash at the end of the results screen (object lookup returns null) may be the same family (a memset of a live range): NOT tested.

## Breadcrumbs (written 2026-11-20, to build and test)
runtime/breadcrumb.c: a ring of the last 512 events (romfs files opened, button changes, save mounts, sound decoders opened), printed as "[crumbs]" in the
crash report and "[hang]" report; LARECOMP_CRUMBS=<file> writes every event of the session with its time (the scripts and the package launcher set it).
Use: how long a load or screen took (the user's "loadings are too fast at 120 Hz, the voice 'don katsu fight' is cut"), and where an intermittent crash was.
Boot timeline at 60 vs 120 Hz is IDENTICAL (sound segments at the same seconds and lengths, decoders opened at the same seconds): the acceleration is in
specific scenes, not the boot. User also saw once a static vertical cut at the exact middle of the loading-tip screen at 120 Hz (cause unknown).

## Boot hang: what was tried and what fixed it (2026-11-21)
Names (sdk symbols): f_700823c3f0 / f_700823c220 = nn::hid::detail::GetSixAxisSensorLeftStates / RightStates; f_7008246960 = RingLifo<TouchScreenState<16>>::Read
(from GetTouchScreenStates<16>); f_7008239010 = nn::hid::detail::InitializeNpad()+0x60; the mapper = nn::os::detail::VammManager::AllocateMemoryPages(addr, size)
(the caller passes the address; the SDK keeps its reserved regions in its own tree, under its own mutex).
Tried, no effect on the hang: pin each thread to the CPU of its guest core (53/60 vs 55/60); mem_lock around the memory svcs (92/100); stable RandomEntropy (the game
reads id1=2 and 3 once each, so it was never the cause); refusing an overlapping map (MEM_STRICT: the SDK then calls svcBreak, so the SDK never expects a refusal).
The overlaps are not simultaneous calls: the HID (or a 0x1000) shared memory is mapped by thread 80, and a VammManager map by thread 83 (or 80) lands on it 78 ms to
6 s later; QueryMemory had answered "free" for the shared memory's range when it was mapped. About 1 boot in 3 has one (15 overlaps in 40 boots), 8 % hang.
Fixed (the symptom): runtime/taiko/hid_motion.c, generated by tools/gen_hid_readers.py (gen.py --hle, runtime/hle/hle_symbols.txt): the 50 nn::hid::detail::Get*States and the
13 RingLifo readers answer "no states" without reading the shared memory (the runtime never wrote input there: they answered that already). 40 of 40 boots, 14 of
them with an overlap (before: 8 of 29 boots with an overlap hung). Replacing only the six-axis readers moved the hang to the touch reader.
NOT fixed: the overlap itself. Other shared memories (the 0x1000 ones: unknown owners) may be overwritten too. Candidates for the cause: an inconsistency in the SDK's
tree (a guest mutex that does not exclude, the ABA of the CAS monitor), or something in how QueryMemory / GetInfo describe the alias region. Not tested.
The crash at the end of the results screen: f_70005f8b60 (find-or-create an object by id) creates through VammManager::AllocateMemoryPages, the same path as every overlap,
and the crash needs parallel threads: still the working hypothesis that it is the same family (a victim of an overlap). Not tested: needs a crash with the new reports.

## Why the memory overlaps (hypothesis with a prediction, 2026-11-21) and the plan for it
Read from the SDK: VammManagerImplByHorizon::GetReservedRegionImpl calls svcGetInfo(2) and svcGetInfo(3) = THE ALIAS REGION; VammManager::InitializeIfEnabled runs
when svcGetInfo(16) (SystemResourceSizeTotal, main.npdm) is not 0. So the manager (an AddressSpaceAllocator with a tree of nodes) owns the whole alias region, and on
Horizon a shared memory can only be mapped inside the alias region too. Two allocators over the same region cannot collide when it is huge (random addresses in tens
of GB); ours is 4 GB (ALIAS_SIZE 0x100000000 in runtime/rt.h; the whole guest window is 12.8 GB because guest addresses must fit in 39 bits).
Numbers that fit: the overlapping shared memories are all at 0x71..., inside the alias region; the manager maps a 36 or 72 MB window (1.7 % of 4 GB) and the game maps
a few tens of shared memories: about 25 % of boots have an overlap (14 of 40; 29 of 100), which is what was measured.
PREDICTION: the overlap rate falls in proportion to the size of the alias region. NOT tested (needs a display and a layout change: the window can grow to 64 GB at most;
anything that touches or wipes the whole window must be checked first, e.g. the in-place reboot).
Also to measure (the trail now logs svcGetInfo, MapSharedMemory and physical maps >= 1 MB; scripts/analyze_vamm_order.py): whether the HID shared memory is mapped
BEFORE the first svcGetInfo(2/3) (then the manager did not exist yet and does not know about it).
Overnight: scripts/taiko_when_display.ps1 waits for a display (a locked / off screen makes the GPU fail at start: not a result), then runs 12 boots with the trail.
Morning order: (1) read scripts/out/when_display.txt and run analyze_vamm_order.py on scripts/out/bootstat_60hz_base_vamm_*.crumbs; (2) test the alias-size
prediction (an env knob first); (3) a crash at the end of a results screen with the new reports (the user plays: taiko_crash_ab.ps1 -Case 4).

## Alias region test (2026-11-21, morning)
Event trail of 12 boots at 60 Hz (2 overlaps): in both, a small shared memory (HID, 0x1000 / 0x40000) is mapped by thread 80 at a random-looking address inside the alias
region (0x71...), and 0.3 to 0.7 s later thread 83 (VammManager::AllocateMemoryPages, 22 to 72 MB) maps over it: not a timing race between the two calls, but two
independent address choices in a small region. Consistent with the hypothesis, not proof.
Research knob LARECOMP_ALIAS_MB=<n> (kernel.c, GetInfo(3) only, can only shrink): at 1024 MB 30 of 30 boots crash at once, c0000005 accessing 0x28 in
f_70005f7850+239 (same 0x70005f.. object-manager family as the results-screen crash, called from 70005f7794 <- 70005f1c04). The game maps far beyond 1 GB, so its allocator
fails and an object comes back null that is then used. NEW LEAD: the results-screen crash may be the same null, from an allocation that fails when the 4 GB region is
fragmented or full (do our UnmapPhysicalMemory / region table really free the range?). Next: log the alias-region usage over time and at the crash; test 2 GB for the overlap rate.

## Alias region size: the prediction held (2026-11-21, 60 Hz, 30 boots each, same session, LARECOMP_REGION_CHECK=1)
Default 4 GB alias region: 15 of 30 boots had a region overlap (18 overlaps). LARECOMP_ALIAS_GB=32 (region behind the window, rt_alias_*() in kernel.c): 2 of 30 (2 overlaps).
8x the region, about 7x fewer boots with an overlap, which is what the hypothesis predicts. Both runs: 30 of 30 booted (the HID readers replacement hides the hang either way).
The 2 that remain have the same shape (a 0x1000 shared memory at ...4000, a 22 to 36 MB VammManager map over it later): chance collisions that a larger region makes rarer, not zero.
NOT decided: making 32 GB the default for Taiko (a layout change: the window grows from 12.5 to 44.5 GB of reserved address space; nothing is committed). Needs the user's OK.
Still open: whether the results-screen crash needs the overlap (it needs a player to catch one with the new reports; test with LARECOMP_ALIAS_GB=32 for fewer crashes).

## 32 GB alias region is now the default for Taiko (user's OK 2026-11-21)
kernel.c rt_alias_*() / rt.h: the alias region is 32 GB behind the window (window 12.5 -> 44.5 GB of reserved address space, nothing committed); LARECOMP_ALIAS_GB=0 restores the
old 4 GB inside the window, =n sets n GB (max 48). Validation with no research variables: 60 Hz 20 of 20 booted (3 with an overlap), 120 Hz 10 of 10 (0). With the A/B: 5 of 60 boots
with an overlap at 32 GB against 15 of 30 at 4 GB.
Side effect seen: the larger window meets memory Windows already reserved a bit more often ("started again (try 1): the guest address range was in use", main.c REEXEC: the game
restarts itself, which works). That child is NOT under the process the test script started: taskkill /T on the parent left 3 hidden games running for up to an hour; found by
their open log files (a log's creation time = the process's start time). scripts/taiko_boot_stat.ps1 now kills every lasrecomp.exe that appeared since it started (never one that was already running).

## Overnight / away work: what is allowed and what needed the user (2026-11-21)
- scripts/taiko_input_probe.ps1: ONE hidden, muted boot with scripted input INSIDE the game (LARECOMP_INPUT) and one picture of the game's own frame (LARECOMP_WINDOW_SHOT +
  LARECOMP_EXIT_AFTER_SHOT, Vulkan backend: one picture per run, then the game exits). The user allowed it ("pode fazer tudo"), but the auto-mode classifier blocked the first run
  and blocked writing .claude/settings.local.json (agents may not edit their own permissions): the user adds the allow rule, or approves the run when asked.
  No recorded button sequence of the user exists on disk: the path title -> Don Katsu Fight has to be found step by step. Input frames count presented frames (x2 at 120 Hz).
- Pending, not done on purpose: tools/patches_taiko.py in GAMELIB_SRCS (Makefile): it changes GAMELIB_ID, so the built lasgame.dll counts as old and needs a full rebuild first.
- Package rebuilt 2026-11-21 16:42 (build/dist/TaikoRecomp-20261121.zip, 63 MB; generator, patches_taiko.py, hle_symbols.txt identical to the repository; no game code). Needs PATH with
  C:\msys64\ucrt64\bin for make_taiko_dist.ps1 (the launchers are compiled with clang).

## SOLVED: the results-screen crash is running out of alias-region address space (2026-11-28)
PROVEN (code): the game's block allocator FUN_70005f87c0 calls nn::os::AllocateAddressRegion and nn::os::AllocateMemoryPages and ignores both Results; on failure the page is
null and FUN_70005f54f0 (a slab pool growing) or FUN_70005f7850 uses it. SDK: VammManager::AllocateAddressRegion fails (0x1803) when no gap in the alias region fits.
PROVEN (runs): at 32 GB the same Don Katsu Fight flow reaches offset 4193 MB, more than the old 4096; at 4 GB it reaches 4089 of 4096. With the region shrunk to 3800 MB
(LARECOMP_ALIAS_GB=0 LARECOMP_ALIAS_MB=3800) AllocateAddressRegion fails (size 0x2c00000, 0x1803) and the game dies with c0000005 accessing 0x28 in f_70005f54f0, called from
70005f53c8: the signature of the user's crash. Random because the order in which parallel threads allocate decides the fragmentation (hence 0 crashes with every thread on one CPU).
FIXED by the 32 GB default (af20450). Nothing else to change. A failure is now reported as "[alloc] ... FAILED" (runtime/taiko/rate.c taiko_probe_alloc).
Soaks of 4 to 7 results screens on the old layout did not crash (it only just fitted), which is why the shrunk region was needed to reproduce it.

## Update-counted waits at 120 Hz (found and fixed 2026-11-28)
Method: the same scripted run at 60 and 120 Hz (buttons at the same wall-clock moments: 120 Hz frame numbers x2), event trails compared (scripts/compare_timeline.py), then
the scene state machine (FUN_70002b63a0: state at +0x24) instrumented (LARECOMP_GATE_LOG=1). The mode scene waits [+0xe0] = 180 / 120 UPDATES after playing the mode's voice
(FUN_70002a2200), so at 120 Hz the voice was cut and the menu moved on after half the time (measured 2.60 s vs 4.12 s). A scan of main for counters stepped by one per update
against a constant found the others: a mini-game's 90-update wait (70000d26f0) and 61 / 181 / 301-update ones (700014xxxx, 700016xxxx).
FIXED (tools/patches_taiko.py MODE_WAIT_STORES, UPDATE_LIMITS; taiko_rate_mul): all multiplied by 2 at 120 Hz; 60 Hz unchanged. LARECOMP_TAIKO_WAITS=0 turns it off.
Measured after: 60 vs 120 Hz equal within 0.05 s (4.12 / 4.11, 4.93 / 4.90, 5.51 / 5.47 s). The match countdown already dropped 1 per second at both rates.
NOT covered: waits compared before the increment, float timers, or counters in other shapes; found ones only come from the two scans described.
Later the same night: the song's end waited 240 updates (cmp w8,#0xef at 7000075b8c / 7000097a08: TIME UP -> results 4.01 s at 60, 2.66 s at 120): now 4.01 s at both.
Also patched: the 90-update end counter [+0x5c4] with its presets, the 600-update limit and its preset, and the other counters of the three shapes found (count up compared
at once, compared later, or compared before the increment): 53 patches in all. Left out: +0x4c (70001df2bc / 70001df32c): it may count button presses.
Final check (full Don Katsu Fight flow, 60 vs 120 Hz, buttons at the same moments): the 25 pictures taken at the same wall-clock times show the same screens (countdown, results,
unlock popup, song select); 120 Hz median 120.0 fps (p5 117.5), 60 Hz 60.0 (59.5). Left: the title intro is a little ahead at 120 Hz; other modes (Taiko Mode, Party Game) not compared.

## Texture upscale (2026-11-28): docs/TEXTURE_UPSCALE.md
Works up to the mode menu (LARECOMP_TEX_DUMP, tools/upscale_textures.py, LARECOMP_TEX_UPSCALE); off unless those are set. Known artefacts listed in the doc. venv for it:
C:\Users\luis1\taikorecomp\venv-upscale; model: C:\Users\luis1\taikorecomp\upscale-model; this PC's dump and output: C:\Users\luis1\taikorecomp\texdump, texup (never commit).

## Taiko Mode, Party Game and the title intro compared 60 vs 120 Hz (2026-11-28): no speed-up found
Taiko Mode (a whole song and its results): same note lane at the same wall times; results sounds without input 2.08/2.07, 2.98/2.97, 4.60/4.59 s.
Party Game (Coro's Griddle, whole game, results, replay): same stages at the same times; the game's own sound events -0.03 s apart through the whole game (no growth).
Title intro: a constant +0.1 to +0.2 s lead (not growing): not a speed-up.
Differences seen elsewhere came from the test's inputs, which are counted in presented frames and drift by up to +0.55 s over 300 s (loads cost the 120 Hz run frames).
No crash and no failed allocation in any of these runs. Other Party Games, online modes and the calibration screen were not run.

## Later on 2026-11-28
Party Games Honeybee and Shrine Battle compared at 60 / 120 Hz too: same phases at the same times (shrine collisions 158.5 / 158.5, 166.5 / 166.0 s), no crash, no failed allocation.
Texture upscale checked in game at 120 Hz on Don Katsu Fight, Taiko Mode and Shrine Battle; one command: scripts/play_taiko_hd.ps1 (cache fills as you play). Table: docs/TEXTURE_UPSCALE.md.

## FIXED: + or - on the mode select froze the game (2026-11-28)
The "title hang" seen once was this: L+R enters the menu, then + / - is the shortcut "Go to Nintendo eShop" (also the last menu entry). The game calls nn::ec::ShowShopAddOnContentList
(from 0x70002a2d18), which opens a system applet the runtime does not have, and waited for ever: 5 of 5 tries. runtime/taiko/applets.c returns at once for it and for the three
nn::err::ShowError overloads. After: 3 of 3 with no hang, the menu goes on.

## Calibration screen at 120 Hz (2026-11-28): patch written, OFF by default, needs the user's OK
Read from the code: its beat phase [0x7001358458] is (phase + 1) % 30 per UPDATE (0x7000107e48..e78), so at 120 Hz the metronome beats 4 times a second instead of 2, and the saved
value is measured in updates times 16.67 ms (0x7000107d44): doubled. LARECOMP_TAIKO_CALIB=1 doubles the period and windows and halves the ms (tools/patches_taiko.py _calib).
Later: the same family also froze "Start RumCal" (calibration, L on Manual Calibration): nn::hid::ShowControllerSupport. runtime/taiko/applets.c now also answers it and
nn::account::ShowUserSelector (swkbd was already handled). RumCal itself needs two Joy-Cons with HD rumble, which the runtime does not emulate: the screen whose beat counter the
opt-in calibration patch changes cannot be reached here, so that patch is UNTESTED (off, it computes exactly what the original instructions did). Manual calibration sliders work.

## Package rebuilt and tested (2026-11-28): build/dist/TaikoRecomp-20261128.zip
GAMELIB_SRCS now includes tools/patches_taiko.py (a changed patch gives a new library id, so setup rebuilds instead of keeping an older lasgame.dll). Tested: clean extract (path
with spaces), setup under Windows PowerShell 5.1 exit 0, the package's exe booted at 120 Hz, the + shortcut closed at once, 120.0 fps, no exception. No game files in the zip.
Voice check from the game's own audio (AUDOUT_WAV, aligned on the button clicks): 120 Hz matches 60 Hz (correlation 0.991 / 0.983 / 0.987, shifts <= 0.10 s); with
LARECOMP_TAIKO_WAITS=0 the voice is cut and what follows comes 1.54 s early. Video: scripts/out/taiko_120_voz.mp4.

## FIXED: Online Battle and Local Wireless Session crashed (2026-11-28): runtime/taiko/network.c
Online Battle: c0000005 under nn::nifm::SetLocalNetworkMode. Answered "no network": the game stays on / returns from the menu. Local Wireless Session: c0000005 in
nn::ldn::Initialize. A failing Initialize left a black screen for ever, so it is answered as a console with nobody around: making a room shows the game's own "Unknown error",
finding one "Could not find a room", and leaving goes back to the title. That needs a real state-change event (AttachStateChangeEvent creates it with the SDK's functions;
without it the game aborted in nn::os::WaitSystemEvent on leaving). No online or local play: there is no server and no radio. Records was tested too: fine.

## Three more Party Games compared 60 vs 120 Hz (2026-11-28): no speed-up
Daruma Knockdown, Mochi Pounding, Cake Tower (whole game, CPU players, scripted A presses): same phases at the same wall times, no crash, no hang, no failed allocation.
Mochi and Cake: no event differs by more than 0.5 s. Daruma: the game's sound events stay within 0.55 s and the lag moves by 0.2 s over 40 s (the other way from a
speed-up at the start; not attributed: CPU play is random and scripted input is counted in frames). Pictures: scripts/out/pair_{daruma,mochi,cake}.png.
Locked or not run: the "????????" games and the lower entries of the list (Nagisa Beach Ball and after).
