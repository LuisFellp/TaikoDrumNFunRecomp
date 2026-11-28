"""Upscale the textures a run dumped (LARECOMP_TEX_DUMP=<folder>) with realesr-animevideov3 x3, on the GPU (ncnn Vulkan).

    python -I tools/upscale_textures.py <dump folder> <output folder> <model folder> [--tile 256] [--limit N]

The method follows Waddamburo's (https://github.com/LucaSilva-r/Waddamburo-public, MIT): the same model (Real-ESRGAN "animevideov3", BSD-3-Clause:
realesr-animevideov3-x3.param / .bin), x3, the alpha channel upscaled through the network as a grey image, cached under the content hash of the
original. No code of that project is used here. The textures are the player's own game art: the output stays on their machine and is never committed.

Input files:  <hash>_<w>x<h>.rgba   (raw RGBA8)
Output files: <hash>_<w>x<h>.up     (4 bytes width, 4 bytes height, little endian, then raw RGBA8)
Needs: pip install ncnn numpy
"""
import argparse
import glob
import os
import re
import struct
import sys
import time

import ncnn
import numpy as np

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


def upscale_plane(net, rgb, tile, pad=18):  # tiled, each tile with a margin as wide as the network is deep, so there are no seams
    h, w, _ = rgb.shape
    out = np.zeros((3, h * SCALE, w * SCALE), np.float32)
    for y in range(0, h, tile):
        for x in range(0, w, tile):
            y0, x0 = max(0, y - pad), max(0, x - pad)
            y1, x1 = min(h, y + tile + pad), min(w, x + tile + pad)
            big = run(net, rgb[y0:y1, x0:x1])
            ch, cw = min(tile, h - y), min(tile, w - x)
            oy, ox = (y - y0) * SCALE, (x - x0) * SCALE
            out[:, y * SCALE:(y + ch) * SCALE, x * SCALE:(x + cw) * SCALE] = big[:, oy:oy + ch * SCALE, ox:ox + cw * SCALE]
    return np.clip(out, 0.0, 1.0)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('dump')
    ap.add_argument('out')
    ap.add_argument('model')
    ap.add_argument('--tile', type=int, default=256)
    ap.add_argument('--limit', type=int, default=0)
    ap.add_argument('--cpu', action='store_true')
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    net = load(a.model, not a.cpu)
    files = sorted(glob.glob(os.path.join(a.dump, '*.rgba')))
    done = skipped = 0
    started = time.time()
    for path in files:
        m = re.match(r'^([0-9a-f]{16})_(\d+)x(\d+)\.rgba$', os.path.basename(path))
        if not m:
            continue
        w, h = int(m.group(2)), int(m.group(3))
        target = os.path.join(a.out, f'{m.group(1)}_{w}x{h}.up')
        if os.path.exists(target) or w * h * SCALE * SCALE > 4096 * 4096:  # (done, or too large to be worth it)
            skipped += 1
            continue
        px = np.fromfile(path, np.uint8)
        if px.size != w * h * 4:
            skipped += 1
            continue
        px = px.reshape(h, w, 4)
        big = upscale_plane(net, px[:, :, :3], a.tile)
        alpha = px[:, :, 3]
        if (alpha != 255).any():
            grey = np.repeat(alpha[:, :, None], 3, axis=2)
            big_alpha = upscale_plane(net, grey, a.tile)[0]
        else:
            big_alpha = np.ones((h * SCALE, w * SCALE), np.float32)
        out = np.dstack([big.transpose(1, 2, 0), big_alpha])
        with open(target + '.tmp', 'wb') as f:
            f.write(struct.pack('<II', w * SCALE, h * SCALE))
            f.write((out * 255.0 + 0.5).astype(np.uint8).tobytes())
        os.replace(target + '.tmp', target)
        done += 1
        if done % 25 == 0:
            print(f'{done} upscaled, {time.time() - started:.0f} s', file=sys.stderr)
        if a.limit and done >= a.limit:
            break
    print(f'{done} upscaled, {skipped} skipped, {len(files)} dumped, {time.time() - started:.1f} s')


if __name__ == '__main__':
    main()
