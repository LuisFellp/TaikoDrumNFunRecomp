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

## Measured (title to mode menu, RX 9070 XT, rendered at 3840 x 2160 with `LARECOMP_SCALE=2`)

- 39 textures, 239 MB of BC7 dumped; upscaled in about 6 minutes; 1.2 GB of output.
- Text and outlines are visibly cleaner. At the game's own 1080p there is little to gain.
- Cost: about +1.7 GB of VRAM, about 5 s more loading up to the menu, more short stalls while loading (the files are read on the render thread). 60 fps once loaded.

## Known problems (not solved)

- A faint vertical step in some flat backgrounds and a slightly lighter red on one fan. Both also happen with a plain bicubic copy, so they come from replacing the atlas (how the
  game samples it), not from the network.
- Faint lines under some glyphs, only with the network.
- Only the textures seen on the way to the mode menu were dumped. Songs, results and the other modes need a dump of their own. Not tried at 120 Hz.
- No setting in a menu, no packaging for other players.
