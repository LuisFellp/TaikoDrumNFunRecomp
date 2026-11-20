# References for the Taiko port

Projects and sources used while working on this port. **Read** = studied for ideas, nothing copied. **Used** = code or data used, under its license.
A license marked "not checked" means nobody has read it yet: treat the project as read-only until it is.

Rule (AGENTS.md): code copied from other projects must be MIT or CC0, and credited. GPL or unlicensed code can be read for ideas but not copied.
Write what you learn from a GPL project in your own words and your own structure, from its description of the behaviour, not from its lines.

| Project | License | Relation | Status |
|---|---|---|---|
| LASRecomp (peiikai) | MIT | The base of this repository (static recompiler, Horizon / NVN host) | Used (fork) |
| EoWRecomp (Nycolazs) | MIT | LASRecomp derivative; extractor and inventory tools the `recomp` skill fetches | Not used here |
| Triforce (git.triforceproject.com/triforce/source) | GPL-3.0-or-later | Switch 2 recompilation (OoT, MK World, TOTK): Horizon layer, NVN2 replay, frame rate options | Read only (see below) |
| Hookshot, a64-kit (NotRexed) | GPL (per Triforce's credits) | The recompiler and Horizon layer Triforce started from | Not read |
| vivaria/tja2fumen | MIT | Fumen format: 520-byte header, 36 x (GOOD, OK, BAD) float32 timing windows | Read (data layout) |
| TaikoArcadeLoader | not checked | Nijiiro arcade: forces the present sync interval to 0, software limiter `fpslimit = 120` | Read |
| illusionyy/PS-Game-Patch, cainan-c's fork | not checked | PS4 patch collections: no Taiko / Drum file in either (354 paths each) | Read (nothing found) |
| JConfig "144 FPS patch" (Nijiiro) | not found | Its content was not found anywhere | - |
| ponytail (DietrichGebert/ponytail) | MIT | A 3.5 KB agent prompt ("smallest complete change") plus a Claude Code plugin with hooks; claims are the author's own benchmark | Read, not installed |
| PresentMon (GameTechDev) 2.6.0 | MIT (not re-checked) | Display-side measurement | Used as a tool (not shipped) |

## What Triforce taught us (read, 2026-11-20)
- **Per-core exclusivity.** Its `host/hos_thread.c` says the Switch game keeps per-core data without locks, relying on two threads of the same core never
  running at the same time, and offers an experiment that runs each guest thread on the host CPU of its guest core. Our own version of the experiment:
  `LARECOMP_PIN_BY_CORE=1` (runtime/kernel.c, written from the game's own thread core requests, not from that file).
- **A frame rate above 60 is a list of integer counters.** Its OoT patches replace the step by the frame's time and then fix, one by one as they showed
  in game, counters that add the step and cut to whole frames (a pick-up indicator, water ripples, the time of day) and a movie frame count. For us: look
  for update-counted durations (waits, minimum screen times) that run twice as fast at 120 Hz.
- **Frame generation is how its "360 fps" is reached** (2x to 8x, DLSS / FSR 4) and its own test notes list frame generation at 120 Hz or above as not
  tested. It does not apply here: frame generation is excluded by this project's fixed rule.

## To classify (references the user has collected; add link, license, relation, status)
