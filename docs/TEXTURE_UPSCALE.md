# Texture upscaling (Taiko)

How [Waddamburo](https://github.com/LucaSilva-r/Waddamburo-public) (MIT, C#) does it, read from its source, and what this port does with the same method. No code of that project is used.

## Waddamburo's method

- Model: Real-ESRGAN `realesr-animevideov3` x3 (BSD-3-Clause, ncnn `.param` / `.bin` files in their repository), run on the CPU by their own SRVGGNetCompact implementation (tiles of 256
  with a margin as deep as the network). The alpha channel goes through the network as a grey image.
- Cache: one memory-mapped tar of BC7 blocks, each entry named by SHA-256 of width, height and pixels; an index file avoids hashing again.
- When: textures are upscaled ahead by a batch run, or in the background on a low-priority thread that stops during gameplay; a finished one replaces the texture in place
  (their shaders use normalised UVs), at most about 16 MB a frame. Textures under 256 pixels are skipped. A smaller copy is kept when the display needs less than 3x.

## This port

- The game's art is BC7, in sprite atlases up to 8192 x 8192, filled by GPU copies from a buffer (`copy_buffer_to_texture`, `runtime/nvn/vulkan/exec.c`), mostly not by CPU uploads.
- `LARECOMP_TEX_DUMP=<folder>`: each whole level-0 BC7 texture the game fills is written as `<hash>_<w>x<h>.bc7`.
- `tools/upscale_textures.py <dump> <out> <model folder>`: the same model, on the GPU (ncnn Vulkan; Winograd gives NaN on an RX 9070 XT only when the input array dies early:
  `Mat.from_pixels` copies it). 3x up to 8192 a side, 2x up to 16384; BC7 out (`etcpak`). Needs `pip install ncnn numpy pillow texture2ddecoder etcpak`, in a venv of its own.
- `LARECOMP_TEX_UPSCALE=<out>`: the copy replaces the texture when the game fills it.
- The files are the player's own game art: never commit or share them.

## What the upscaler script does beyond the method (needed for this game)

- Gradient strips (a piece at most 8 px on one axis and 32 or more on the other) are copied exactly: Taiko stretches a 4 x 1080 black ramp over the menu to shade it;
  smoothing it put vertical bands over the background (found by bisecting the replaced textures).
- Where the original is fully transparent the result is too; the colour of each 8 x 8 cell is put back to the original's (the network shifts flat areas by 1-3 levels).

## Measured (RX 9070 XT, rendered at 3840 x 2160 with `LARECOMP_SCALE=2`)

- The whole Don Katsu Fight flow (menus, song select, match, results): 44 textures, 253 MB of BC7 dumped, about 7 minutes to upscale, 1.4 GB of output.
- Mode menu against the original: 0.12 % of 24 x 24 cells differ in flat colour by more than 4 levels (two original runs: 0.01 % of pixels differ).
- At 120 Hz: median 120.0 fps (p5 114.5; minimum 94.5 during a load, 107 without the upscale); no crash, no failed allocation; 40 textures replaced.
- Cost: VRAM 2.6 GB against 0.96 GB, about 5 s more loading up to the menu, a few more short stalls while loading (the files are read on the render thread).
- Text and outlines are visibly cleaner. At the game's own 1080p there is little to gain.

## Known limits

- A very faint line can show at the edge of some semi-transparent sprites (seen at 8x zoom of a 4K frame under "Select Mode"), only with the network.
- Only what a dump has seen is upscaled: other songs and the other modes need a dump of their own.
- No setting in a menu, no packaging for other players.
