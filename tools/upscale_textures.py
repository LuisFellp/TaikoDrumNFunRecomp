"""Upscale the textures a run dumped (LARECOMP_TEX_DUMP=<folder>) with realesr-animevideov3 x3, on the GPU (ncnn Vulkan).

    python -I tools/upscale_textures.py <dump folder> <output folder> <model folder> [--tile 256] [--limit N] [--max3 8192]

The method follows Waddamburo's (https://github.com/LucaSilva-r/Waddamburo-public, MIT): the same model (Real-ESRGAN "animevideov3", BSD-3-Clause:
realesr-animevideov3-x3.param / .bin), x3, the alpha channel upscaled through the network as a grey image, cached under the content hash of the
original. No code of that project is used here. The textures are the player's own game art: the output stays on their machine and is never committed.

Input files:  <hash>_<w>x<h>.bc7   (level 0's BC7 blocks, as the game uploads them)
Output files: <hash>_<w>x<h>.up    (width, height as uint32 little endian, then the upscaled image's BC7 blocks)
The output is 3x where the result stays within --max3 pixels a side (8192), else 2x within 16384 (the GPU's limit); larger ones are skipped.
Needs: pip install ncnn numpy pillow scipy texture2ddecoder etcpak
"""
import argparse
import glob
import os
import re
import struct
import sys
import time

import etcpak
import ncnn
import numpy as np
import texture2ddecoder
from PIL import Image
from scipy import ndimage

SCALE = 3


def load(model_dir, gpu):
    net = ncnn.Net()
    net.opt.use_vulkan_compute = gpu
    base = os.path.join(model_dir, 'realesr-animevideov3-x3')
    if net.load_param(base + '.param') or net.load_model(base + '.bin'):
        raise SystemExit(f'cannot load the model at {base}.param / .bin')
    return net


def run(net, rgb):  # (h, w, 3) uint8 -> (3, 3h, 3w) float32 0..1
    # Mat.from_pixels copies; ncnn.Mat(numpy_array) only points at the array's memory, which was gone before the network ran (NaN / garbage out).
    img = np.ascontiguousarray(rgb)
    mat = ncnn.Mat.from_pixels(img, ncnn.Mat.PixelType.PIXEL_RGB, img.shape[1], img.shape[0])
    mat.substract_mean_normalize([], [1 / 255.0] * 3)
    ex = net.create_extractor()
    ex.input('data', mat)
    ret, out = ex.extract('output')
    if ret:
        raise RuntimeError(f'ncnn extract failed ({ret})')
    out = np.array(out)
    if not np.isfinite(out).all():
        raise RuntimeError('the network returned NaN / infinity (try --cpu)')
    return out


def flat_colour(net, colour, cache):  # what the network makes of a flat area of that colour (it shifts colours a little: copying the input left seams)
    key = tuple(int(v) for v in colour)
    if key not in cache:
        patch = np.empty((40, 40, 3), np.uint8)
        patch[:] = colour
        out = np.clip(run(net, patch).transpose(1, 2, 0) * 255.0 + 0.5, 0, 255).astype(np.uint8)
        cache[key] = out[60, 60].copy()
    return cache[key]


def upscale_plane(net, rgb, scale, tile, cache, pad=18):  # (h, w, 3) uint8 -> (h*scale, w*scale, 3) uint8; tiles carry a margin as wide as the network is deep
    h, w, _ = rgb.shape
    out = np.zeros((h * scale, w * scale, 3), np.uint8)
    for y in range(0, h, tile):
        for x in range(0, w, tile):
            y0, x0 = max(0, y - pad), max(0, x - pad)
            y1, x1 = min(h, y + tile + pad), min(w, x + tile + pad)
            ch, cw = min(tile, h - y), min(tile, w - x)
            block = rgb[y0:y1, x0:x1]
            if (block == block[0, 0]).all():  # (flat, an atlas's empty space: one run per colour)
                out[y * scale:(y + ch) * scale, x * scale:(x + cw) * scale] = flat_colour(net, block[0, 0], cache)
                continue
            big = np.clip(run(net, block).transpose(1, 2, 0) * 255.0 + 0.5, 0, 255).astype(np.uint8)
            if scale != SCALE:  # (3x to 2x with the margin still on: resizing each tile without it rang at the tile's border)
                big = np.asarray(Image.fromarray(big).resize(((x1 - x0) * scale, (y1 - y0) * scale), Image.LANCZOS))
            oy, ox = (y - y0) * scale, (x - x0) * scale
            out[y * scale:(y + ch) * scale, x * scale:(x + cw) * scale] = big[oy:oy + ch * scale, ox:ox + cw * scale]
    return out


def keep_colours(out, src, scale, cell=8, strip=512):
    """Puts the original's low-frequency colour back (the network shifts flat areas by 1-3 levels, visible as steps between tiles): per cell of
    `cell` source pixels, the alpha-weighted mean of the original minus that of the result, added smoothly. Detail finer than a cell stays."""
    h, w, _ = src.shape
    gh, gw = -(-h // cell), -(-w // cell)
    corr = np.zeros((gh, gw, 3), np.float32)
    for gy in range(0, gh, 64):
        y0, y1 = gy * cell, min(h, (gy + 64) * cell)
        so = src[y0:y1].astype(np.float32)
        ro = out[y0 * scale:y1 * scale, :w * scale].astype(np.float32)
        pad_h, pad_w = (-(-(y1 - y0) // cell)) * cell - (y1 - y0), gw * cell - w
        so = np.pad(so, ((0, pad_h), (0, pad_w), (0, 0)))
        ro = np.pad(ro, ((0, pad_h * scale), (0, pad_w * scale), (0, 0)))
        rows = so.shape[0] // cell
        def means(a, c):
            weight = a[:, :, 3:4] / 255.0
            num = (a[:, :, :3] * weight).reshape(rows, c, gw, c, 3).sum(axis=(1, 3))
            den = weight.reshape(rows, c, gw, c, 1).sum(axis=(1, 3))
            return num / np.maximum(den, 1e-3), den
        ms, ds = means(so, cell)
        mr, dr = means(ro, cell * scale)
        corr[gy:gy + rows] = np.where((ds > 0.5) & (dr > 0.5), np.clip(ms - mr, -12, 12), 0)
    for c in range(3):
        plane = Image.fromarray(corr[:, :, c], mode='F')
        full = plane.resize((gw * cell * scale, gh * cell * scale), Image.BILINEAR)
        for y in range(0, h * scale, strip):
            y1 = min(h * scale, y + strip)
            add = np.asarray(full.crop((0, y, w * scale, y1)), np.float32)
            out[y:y1, :w * scale, c] = np.clip(out[y:y1, :w * scale, c] + add + 0.5, 0, 255).astype(np.uint8)
        del full


def keep_faint(out, src, scale, limit=64, strip=1024):
    """Where the original is only faintly there (alpha under `limit`: soft shadows under glyphs, glows) the result is a plain bicubic resize: the
    network draws structure into them, seen as thin lines at the edges of sprites. Solid art and its outlines stay the network's."""
    h, w = src.shape[:2]
    for y in range(0, h, strip):
        y0, y1 = max(0, y - 4), min(h, y + strip + 4)
        part = src[y0:y1]
        faint = part[:, :, 3] < limit
        if not (faint & (part[:, :, 3] > 0)).any():
            continue
        cubic = np.asarray(Image.fromarray(np.ascontiguousarray(part), 'RGBA').resize((w * scale, (y1 - y0) * scale), Image.BICUBIC))
        keep = np.repeat(np.repeat(faint, scale, axis=0), scale, axis=1)
        top, rows = (y - y0) * scale, min(strip, h - y) * scale
        view = out[y * scale:y * scale + rows, :w * scale]
        mask = keep[top:top + rows]
        view[mask] = cubic[top:top + rows][mask]


def keep_empty(out, src, scale, strip=1024):
    """Where the original is fully transparent the result is too: the network draws faint halos there, seen as lines at the edges of sprites."""
    near = src[:, :, 3] > 0
    h, w = near.shape
    for y in range(0, h, strip):
        big = np.repeat(np.repeat(near[y:y + strip], scale, axis=0), scale, axis=1)
        alpha = out[y * scale:y * scale + big.shape[0], :w * scale, 3]
        alpha[~big] = 0


def keep_strips(out, src, scale):
    """Stretched gradient strips are copied exactly (nearest neighbour). The game keeps 1D ramps as pieces a few pixels wide (Taiko's menu shading
    is 4 x 1080 in an atlas) and stretches them over the screen; smoothing one moved the shading (vertical bands over the background). A piece:
    a connected area of non-zero alpha at most 8 pixels on one axis and at least 32 on the other."""
    there = src[:, :, 3] > 0
    labels, n = ndimage.label(there, structure=np.ones((3, 3), bool))
    if not n:
        return 0
    h, w = there.shape
    kept = 0
    for box in ndimage.find_objects(labels):
        ys, xs = box
        bh, bw = ys.stop - ys.start, xs.stop - xs.start
        if min(bh, bw) > 8 or max(bh, bw) < 32:
            continue
        y0, y1 = max(0, ys.start - 4), min(h, ys.stop + 4)
        x0, x1 = max(0, xs.start - 4), min(w, xs.stop + 4)
        out[y0 * scale:y1 * scale, x0 * scale:x1 * scale] = np.repeat(np.repeat(src[y0:y1, x0:x1], scale, axis=0), scale, axis=1)
        kept += 1
    return kept


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('dump')
    ap.add_argument('out')
    ap.add_argument('model')
    ap.add_argument('--tile', type=int, default=256)
    ap.add_argument('--limit', type=int, default=0)
    ap.add_argument('--max3', type=int, default=8192)
    ap.add_argument('--cpu', action='store_true')
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    net = load(a.model, not a.cpu)
    files = sorted(glob.glob(os.path.join(a.dump, '*.bc7')), key=os.path.getsize)  # (small ones first)
    done = skipped = 0
    cache = {}
    started = time.time()
    for path in files:
        m = re.match(r'^([0-9a-f]{16})_(\d+)x(\d+)\.bc7$', os.path.basename(path))
        if not m:
            continue
        w, h = int(m.group(2)), int(m.group(3))
        target = os.path.join(a.out, f'{m.group(1)}_{w}x{h}.up')
        scale = 3 if max(w, h) * 3 <= a.max3 else 2 if max(w, h) * 2 <= 16384 else 0
        bw, bh = (w + 3) // 4 * 4, (h + 3) // 4 * 4
        if os.path.exists(target) or not scale or os.path.getsize(path) != bw * bh:
            skipped += 1
            continue
        with open(path, 'rb') as f:
            raw = f.read()
        px = np.frombuffer(texture2ddecoder.decode_bc7(raw, bw, bh), np.uint8).reshape(bh, bw, 4)[:h, :w][:, :, [2, 1, 0, 3]]  # (it returns BGRA)
        big = upscale_plane(net, np.ascontiguousarray(px[:, :, :3]), scale, a.tile, cache)
        alpha = px[:, :, 3]
        ow, oh = (w * scale + 3) // 4 * 4, (h * scale + 3) // 4 * 4
        out = np.zeros((oh, ow, 4), np.uint8)
        out[:h * scale, :w * scale, :3] = big
        del big
        if (alpha != 255).any():  # (alpha through the network too, as a grey image: crisper edges than resizing it)
            out[:h * scale, :w * scale, 3] = upscale_plane(net, np.repeat(alpha[:, :, None], 3, axis=2), scale, a.tile, cache)[:, :, 0]
        else:
            out[:h * scale, :w * scale, 3] = 255
        for y in range(0, oh, 1024):  # (the network leaves a faint alpha where there was none: ghost lines under glyphs)
            al = out[y:y + 1024, :, 3]
            al[al < 6] = 0
            al[al > 250] = 255
        keep_colours(out, np.ascontiguousarray(px), scale)
        keep_faint(out, np.ascontiguousarray(px), scale)
        keep_empty(out, np.ascontiguousarray(px), scale)
        keep_strips(out, np.ascontiguousarray(px), scale)
        with open(target + '.tmp', 'wb') as f:
            f.write(struct.pack('<II', ow, oh))
            f.write(etcpak.compress_bc7(out.tobytes(), ow, oh))
        os.replace(target + '.tmp', target)
        del out
        done += 1
        print(f'{done}: {w}x{h} x{scale}, {time.time() - started:.0f} s', file=sys.stderr, flush=True)
        if a.limit and done >= a.limit:
            break
    print(f'{done} upscaled, {skipped} skipped, {len(files)} dumped, {time.time() - started:.1f} s')


if __name__ == '__main__':
    main()
