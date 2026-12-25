"""Post-process AI-generated celestial .jpg renders on pure #000000 black into
clean, anti-aliased transparent PNG sprites for astro_track.

Modes:
  sphere  - Circular anti-aliased disc mask (preserves shadowed night limbs on
            Moon, Mercury, Venus, Earth, Mars, Jupiter, Neptune, Pluto, moons).
  ringed  - Corner flood-fill + exterior luminance feather (preserves internal
            shadows/details on Saturn, Uranus, Haumea, and irregular asteroids).
  glow    - Luminance-to-alpha un-premultiplied keying (preserves airy glowing
            coronas, comet tails, diffraction star spikes, and constellation art).
"""

from __future__ import annotations

import argparse
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage


def load_rgb(path: Path) -> np.ndarray:
    img = Image.open(path).convert("RGB")
    return np.asarray(img, dtype=np.float32)


def _fit_circle_robust(
    rgb: np.ndarray, threshold: float = 24.0
) -> tuple[float, float, float]:
    """Fit (cx, cy, r) to the bright outer limb using a robust Kåsa circle fit
    so shadowed terminators never pull the circle off-center."""
    h, w, _ = rgb.shape
    lum = rgb.max(axis=2)
    mask = lum > threshold
    mask = ndimage.binary_opening(mask, iterations=2)
    mask = ndimage.binary_fill_holes(mask)

    # Extract outer boundary pixels
    eroded = ndimage.binary_erosion(mask, iterations=1)
    edge = mask & ~eroded
    ys, xs = np.nonzero(edge)
    if len(xs) < 60:
        return w / 2.0, h / 2.0, min(w, h) * 0.36

    # Keep only genuinely lit outer-limb pixels (ignore dim shadowed crescent edge)
    edge_lum = lum[ys, xs]
    lit_thresh = max(threshold * 1.4, float(np.percentile(edge_lum, 30)))
    lit = edge_lum >= lit_thresh
    if lit.sum() >= 60:
        xs = xs[lit].astype(np.float64)
        ys = ys[lit].astype(np.float64)
    else:
        xs = xs.astype(np.float64)
        ys = ys.astype(np.float64)

    def kasa(px: np.ndarray, py: np.ndarray) -> tuple[float, float, float]:
        a = np.column_stack([2.0 * px, 2.0 * py, np.ones_like(px)])
        b = px * px + py * py
        sol, *_ = np.linalg.lstsq(a, b, rcond=None)
        cx, cy, c = sol
        r = float(np.sqrt(max(c + cx * cx + cy * cy, 1.0)))
        return float(cx), float(cy), r

    cx, cy, r = kasa(xs, ys)
    # 2 passes of outlier rejection (handles tiny rim glow specks)
    for _ in range(2):
        d = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2)
        err = np.abs(d - r)
        keep = err <= max(float(np.median(err)) * 2.5, 3.0)
        if keep.sum() >= 60:
            xs, ys = xs[keep], ys[keep]
            cx, cy, r = kasa(xs, ys)

    return cx, cy, r


def process_sphere(
    rgb: np.ndarray,
    size: int,
    *,
    pad_fraction: float = 0.06,
    threshold: float = 20.0,
    keep_rim_glow: bool = False,
    oblateness: float = 1.0,
    radius_scale: float = 0.992,
) -> Image.Image:
    """Extract a planetary sphere with crisp anti-aliased circular alpha."""
    h, w, _ = rgb.shape
    cx, cy, r = _fit_circle_robust(rgb, threshold=threshold)
    if oblateness != 1.0:
        # Use bounding span on the lit vertical/horizontal axes for oblate worlds
        lum = rgb.max(axis=2)
        mask = ndimage.binary_fill_holes(ndimage.binary_opening(lum > threshold, iterations=2))
        ys, xs = np.nonzero(mask)
        if len(xs) > 100:
            cx = (float(xs.min()) + float(xs.max())) / 2.0
            cy = (float(ys.min()) + float(ys.max())) / 2.0
            rx = ((float(xs.max()) - float(xs.min())) / 2.0) * radius_scale
            ry = ((float(ys.max()) - float(ys.min())) / 2.0) * radius_scale
        else:
            rx = r * radius_scale
            ry = r * oblateness * radius_scale
    else:
        rx = r * radius_scale
        ry = r * radius_scale

    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dist = np.sqrt(((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2)

    # Smooth 2px anti-aliased circular limb mask
    feather = max(2.2 / max(rx, ry), 0.004)
    sphere_alpha = np.clip((1.0 - dist) / feather + 0.5, 0.0, 1.0)

    if keep_rim_glow:
        lum = rgb.max(axis=2) / 255.0
        glow = np.clip((lum - 0.03) / 0.25, 0.0, 1.0) * np.clip(
            (1.12 - dist) / 0.14, 0.0, 1.0
        )
        alpha = np.maximum(sphere_alpha, glow * 0.85)
    else:
        alpha = sphere_alpha

    # Crop tightly around sphere with uniform padding
    half = int(round(max(rx, ry) * (1.0 + pad_fraction)))
    x0 = max(0, int(round(cx)) - half)
    y0 = max(0, int(round(cy)) - half)
    x1 = min(w, int(round(cx)) + half)
    y1 = min(h, int(round(cy)) + half)

    crop_rgb = rgb[y0:y1, x0:x1]
    crop_a = alpha[y0:y1, x0:x1]

    # Pad to exact square if crop hit an image edge
    ch, cw = crop_a.shape
    side = max(ch, cw)
    sq_rgb = np.zeros((side, side, 3), dtype=np.float32)
    sq_a = np.zeros((side, side), dtype=np.float32)
    oy = (side - ch) // 2
    ox = (side - cw) // 2
    sq_rgb[oy : oy + ch, ox : ox + cw] = crop_rgb
    sq_a[oy : oy + ch, ox : ox + cw] = crop_a

    rgba = np.dstack([np.clip(sq_rgb, 0, 255), np.clip(sq_a * 255.0, 0, 255)]).astype(
        np.uint8
    )
    out = Image.fromarray(rgba, mode="RGBA")
    return out.resize((size, size), resample=Image.Resampling.LANCZOS)


def process_ringed(
    rgb: np.ndarray,
    size: int,
    *,
    bg_threshold: float = 11.0,
    pad_fraction: float = 0.05,
    make_dark_gaps_transparent: bool = False,
) -> Image.Image:
    """Remove exterior pure-black background using flood-fill so internal shadows
    (like Saturn's shadow across its rear rings) stay intact."""
    h, w, _ = rgb.shape
    lum = rgb.max(axis=2)

    is_dark = lum <= bg_threshold
    visited = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if is_dark[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if is_dark[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and is_dark[ny, nx]:
                visited[ny, nx] = True
                q.append((ny, nx))

    fg = ~visited
    # Compute smooth anti-aliased alpha along foreground boundary
    alpha = fg.astype(np.float32)
    boundary = ndimage.binary_dilation(visited, iterations=2) & fg
    # For boundary pixels, scale softly by luminance
    edge_alpha = np.clip((lum - 3.0) / 36.0, 0.0, 1.0)
    alpha[boundary] = np.minimum(alpha[boundary], edge_alpha[boundary])

    if make_dark_gaps_transparent:
        # Gently feather ultra-dark pixels inside translucent rings (Cassini gap)
        # only where surrounded by narrow bright structure.
        gap_mask = (lum <= 6.0) & fg
        # Keep broad dark planet shadow solid by eroding gap mask heavily? No, keep shadow.
        alpha[gap_mask] = np.minimum(alpha[gap_mask], 0.96)

    # Smooth tiny 0.7px edge
    alpha = ndimage.gaussian_filter(alpha, sigma=0.55)
    alpha[visited] = 0.0

    # Trim to foreground bounding box with uniform square padding
    ys, xs = np.nonzero(alpha > 0.05)
    if len(xs) < 10:
        return Image.fromarray(np.zeros((size, size, 4), dtype=np.uint8), mode="RGBA")
    y0, y1 = int(ys.min()), int(ys.max())
    x0, x1 = int(xs.min()), int(xs.max())
    cx = (x0 + x1) // 2
    cy = (y0 + y1) // 2
    half = int(round(max(x1 - x0, y1 - y0) * 0.5 * (1.0 + pad_fraction)))
    sx0, sx1 = max(0, cx - half), min(w, cx + half)
    sy0, sy1 = max(0, cy - half), min(h, cy + half)

    crop_rgb = rgb[sy0:sy1, sx0:sx1]
    crop_a = alpha[sy0:sy1, sx0:sx1]
    ch, cw = crop_a.shape
    side = max(ch, cw)
    sq_rgb = np.zeros((side, side, 3), dtype=np.float32)
    sq_a = np.zeros((side, side), dtype=np.float32)
    oy = (side - ch) // 2
    ox = (side - cw) // 2
    sq_rgb[oy : oy + ch, ox : ox + cw] = crop_rgb
    sq_a[oy : oy + ch, ox : ox + cw] = crop_a

    # Mild un-premultiply on soft border pixels so halos stay pure color
    rgba = np.dstack([np.clip(sq_rgb, 0, 255), np.clip(sq_a * 255.0, 0, 255)]).astype(
        np.uint8
    )
    out = Image.fromarray(rgba, mode="RGBA")
    return out.resize((size, size), resample=Image.Resampling.LANCZOS)


def process_glow(
    rgb: np.ndarray,
    size: int,
    *,
    black_floor: float = 5.0,
    gamma: float = 0.88,
    radial_fade: bool = True,
    pad_fraction: float = 0.02,
    auto_crop: bool = False,
    solid_core_ratio: float = 0.0,
) -> Image.Image:
    """Convert glowing artwork on pure #000000 black to clean un-premultiplied
    RGBA using luminance-to-alpha keying."""
    h, w, _ = rgb.shape
    cleaned = np.maximum(rgb - black_floor, 0.0) / (255.0 - black_floor)
    lum = cleaned.max(axis=2)

    alpha = np.clip(lum, 0.0, 1.0) ** gamma

    # Keep central disc (e.g. Sun photosphere & sunspots) 100% opaque
    if solid_core_ratio > 0.0:
        cx, cy, r = _fit_circle_robust(rgb, threshold=90.0)
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
        dist = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
        core_r = r * solid_core_ratio
        core_alpha = np.clip((core_r - dist) / max(r * 0.03, 3.0) + 0.5, 0.0, 1.0)
        alpha = np.maximum(alpha, core_alpha)

    if radial_fade:
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
        dist = np.sqrt(((xx - w / 2.0) / (w * 0.49)) ** 2 + ((yy - h / 2.0) / (h * 0.49)) ** 2)
        vignette = np.clip((1.0 - dist) / 0.14, 0.0, 1.0)
        alpha = alpha * vignette

    # Un-premultiply RGB so edges stay crisp and luminous on dark sky maps
    safe_a = np.maximum(alpha, 1e-3)[..., None]
    unpremul = np.where(alpha[..., None] > 0.015, cleaned / safe_a, 0.0)
    unpremul = np.clip(unpremul, 0.0, 1.0) * 255.0

    # Keep original rich dark colors (sunspots, deep reds) where solid
    solid = np.clip((alpha - 0.15) / 0.45, 0.0, 1.0)[..., None]
    orig_rgb = np.clip(rgb, 0.0, 255.0)
    final_rgb = unpremul * (1.0 - solid) + orig_rgb * solid

    if auto_crop:
        ys, xs = np.nonzero(alpha > 0.04)
        if len(xs) > 10:
            x0, x1 = int(xs.min()), int(xs.max())
            y0, y1 = int(ys.min()), int(ys.max())
            cx = (x0 + x1) // 2
            cy = (y0 + y1) // 2
            half = int(round(max(x1 - x0, y1 - y0) * 0.5 * (1.0 + pad_fraction)))
            sx0, sx1 = max(0, cx - half), min(w, cx + half)
            sy0, sy1 = max(0, cy - half), min(h, cy + half)
            final_rgb = final_rgb[sy0:sy1, sx0:sx1]
            alpha = alpha[sy0:sy1, sx0:sx1]
            ch, cw = alpha.shape
            side = max(ch, cw)
            sq_rgb = np.zeros((side, side, 3), dtype=np.float32)
            sq_a = np.zeros((side, side), dtype=np.float32)
            oy = (side - ch) // 2
            ox = (side - cw) // 2
            sq_rgb[oy : oy + ch, ox : ox + cw] = final_rgb
            sq_a[oy : oy + ch, ox : ox + cw] = alpha
            final_rgb, alpha = sq_rgb, sq_a

    rgba = np.dstack([np.clip(final_rgb, 0, 255), np.clip(alpha * 255.0, 0, 255)]).astype(
        np.uint8
    )
    out = Image.fromarray(rgba, mode="RGBA")
    return out.resize((size, size), resample=Image.Resampling.LANCZOS)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--src", required=True, type=Path)
    parser.add_argument("--dst", required=True, type=Path)
    parser.add_argument("--mode", required=True, choices=["sphere", "ringed", "glow"])
    parser.add_argument("--size", default=512, type=int)
    parser.add_argument("--keep-rim-glow", action="store_true")
    parser.add_argument("--auto-crop", action="store_true")
    parser.add_argument("--black-floor", default=5.0, type=float)
    parser.add_argument("--gamma", default=0.88, type=float)
    parser.add_argument("--oblateness", default=1.0, type=float)
    parser.add_argument("--radius-scale", default=0.992, type=float)
    parser.add_argument("--solid-core-ratio", default=0.0, type=float)
    parser.add_argument("--pad", default=0.06, type=float)
    parser.add_argument("--threshold", default=20.0, type=float)
    args = parser.parse_args()

    rgb = load_rgb(args.src)
    if args.mode == "sphere":
        out = process_sphere(
            rgb,
            args.size,
            pad_fraction=args.pad,
            threshold=args.threshold,
            keep_rim_glow=args.keep_rim_glow,
            oblateness=args.oblateness,
            radius_scale=args.radius_scale,
        )
    elif args.mode == "ringed":
        out = process_ringed(
            rgb,
            args.size,
            bg_threshold=args.threshold,
            pad_fraction=args.pad,
            make_dark_gaps_transparent=True,
        )
    else:
        out = process_glow(
            rgb,
            args.size,
            black_floor=args.black_floor,
            gamma=args.gamma,
            auto_crop=args.auto_crop,
            pad_fraction=args.pad,
            solid_core_ratio=args.solid_core_ratio,
        )

    args.dst.parent.mkdir(parents=True, exist_ok=True)
    out.save(args.dst, format="PNG", optimize=True)
    print(f"Saved {args.dst} ({args.size}x{args.size}, {args.dst.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
