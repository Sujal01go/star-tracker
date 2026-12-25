"""Generate museum-grade Alpine Slate engraved constellation star plates
(512x512 RGBA transparent PNGs) directly from real J2000 star positions,
B-V spectral colors, and constellation line geometry.

Replaces legacy white-background cyan stick figures while keeping exact
filename parity with ConstellationAssetService.
"""

from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

ART_TARGETS = {
    "ORI": "orion.png",
    "UMA": "ursa_major.png",
    "UMI": "ursa_minor.png",
    "CAS": "cassiopeia.png",
    "CYG": "cygnus.png",
    "CMA": "canis_major.png",
    "TAU": "taurus.png",
    "SCO": "scorpius.png",
    "LEO": "leo.png",
    "GEM": "gemini.png",
    "PEG": "pegasus.png",
    "AND": "andromeda.png",
    "SGR": "sagittarius.png",
    "CRU": "crux.png",
    "AQL": "aquila.png",
    "LYR": "lyra.png",
    "BOO": "bootes.png",
}


def bv_to_rgb(bv: float | None) -> tuple[float, float, float]:
    if bv is None:
        return (0.90, 0.94, 1.00)
    if bv < -0.1:
        return (0.62, 0.78, 1.00)
    if bv < 0.25:
        return (0.90, 0.94, 1.00)
    if bv < 0.55:
        return (1.00, 0.96, 0.86)
    if bv < 0.85:
        return (1.00, 0.88, 0.62)
    if bv < 1.38:
        return (1.00, 0.70, 0.40)
    return (1.00, 0.47, 0.30)


def load_stars() -> dict[str, dict]:
    stars: dict[str, dict] = {}
    with open("assets/catalogues/stars.json", "r", encoding="utf-8") as f:
        for row in json.load(f):
            stars[row["id"]] = row
    hop_path = Path("assets/catalogues/star_hopping.json")
    if hop_path.exists():
        with open(hop_path, "r", encoding="utf-8") as f:
            payload = json.load(f)
        rows = payload if isinstance(payload, list) else payload.get("stars", [])
        for row in rows:
            if isinstance(row, list) and len(row) >= 5:
                sid = f"HIP {row[0]}"
                if sid not in stars:
                    stars[sid] = {
                        "id": sid,
                        "ra": float(row[1]),
                        "dec": float(row[2]),
                        "mag": float(row[3]),
                        "bv": float(row[4]) if row[4] is not None else None,
                    }
    return stars


def add_airy_star(
    canvas: np.ndarray,
    cx: float,
    cy: float,
    mag: float,
    color: tuple[float, float, float],
    scale: float = 1.0,
) -> None:
    h, w, _ = canvas.shape
    brightness = float(np.clip((4.8 - mag) / 5.4, 0.35, 1.25)) * scale
    radius = int(round(max(22, 58 * brightness)))
    x0, x1 = max(0, int(cx) - radius), min(w, int(cx) + radius + 1)
    y0, y1 = max(0, int(cy) - radius), min(h, int(cy) + radius + 1)
    if x1 <= x0 or y1 <= y0:
        return

    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    dx = (xx - cx) / radius
    dy = (yy - cy) / radius
    r = np.sqrt(dx * dx + dy * dy)

    core = np.exp(-(r / 0.11) ** 2.1) * brightness
    halo = np.exp(-(r / 0.36) ** 1.35) * 0.42 * brightness
    spike_h = np.exp(-(np.abs(dy) / 0.024) ** 2.0) * np.exp(-(np.abs(dx) / 0.85) ** 1.7)
    spike_v = np.exp(-(np.abs(dx) / 0.024) ** 2.0) * np.exp(-(np.abs(dy) / 0.85) ** 1.7)
    spikes = (spike_h + spike_v) * (0.45 * brightness if mag <= 2.2 else 0.14 * brightness)

    window = np.clip((0.98 - r) / 0.18, 0.0, 1.0)
    cr, cg, cb = color
    energy = (halo + spikes) * window
    white = core * window

    canvas[y0:y1, x0:x1, 0] += energy * cr + white * (0.85 + 0.15 * cr)
    canvas[y0:y1, x0:x1, 1] += energy * cg + white * (0.85 + 0.15 * cg)
    canvas[y0:y1, x0:x1, 2] += energy * cb + white * (0.85 + 0.15 * cb)


def render_plate(con: dict | None, stars: dict[str, dict], size: int = 512) -> Image.Image:
    ss = 1024
    # Accumulate linear additive light on float RGB buffer -> clean RGBA
    acc = np.zeros((ss, ss, 3), dtype=np.float32)

    # Subtle engraved observatory astrolabe reticle rings
    ring_img = Image.new("L", (ss, ss), 0)
    rdraw = ImageDraw.Draw(ring_img)
    c = ss / 2.0
    rdraw.ellipse((c - 420, c - 420, c + 420, c + 420), outline=34, width=2)
    rdraw.ellipse((c - 300, c - 300, c + 300, c + 300), outline=22, width=1)
    # 12 delicate degree tick marks around outer astrolabe circle
    for deg in range(0, 360, 15):
        rad = math.radians(deg)
        inner = 408 if deg % 45 == 0 else 414
        rdraw.line(
            (
                c + math.cos(rad) * inner,
                c + math.sin(rad) * inner,
                c + math.cos(rad) * 424,
                c + math.sin(rad) * 424,
            ),
            fill=48 if deg % 45 == 0 else 28,
            width=2 if deg % 90 == 0 else 1,
        )
    ring_arr = np.asarray(ring_img, dtype=np.float32) / 255.0
    acc[..., 0] += ring_arr * 0.56
    acc[..., 1] += ring_arr * 0.72
    acc[..., 2] += ring_arr * 0.86

    # Build true projected star coordinates
    segments: list[tuple[tuple[float, float], tuple[float, float]]] = []
    vertices: dict[str, tuple[float, float, dict]] = {}

    if con is not None:
        center_ra = float(con.get("centerRa", 0.0))
        center_dec = float(con.get("centerDec", 0.0))
        cos_dec = max(abs(math.cos(math.radians(center_dec))), 0.18)

        def proj(star: dict) -> tuple[float, float]:
            d_ra = float(star["ra"]) - center_ra
            if d_ra > 180.0:
                d_ra -= 360.0
            if d_ra < -180.0:
                d_ra += 360.0
            return (-d_ra * cos_dec, -float(star["dec"]))

        for a_id, b_id in con.get("lines", []):
            sa = stars.get(a_id)
            sb = stars.get(b_id)
            if not sa or not sb:
                continue
            pa = proj(sa)
            pb = proj(sb)
            vertices[a_id] = (pa[0], pa[1], sa)
            vertices[b_id] = (pb[0], pb[1], sb)
            segments.append((pa, pb))

    if vertices:
        xs = [v[0] for v in vertices.values()]
        ys = [v[1] for v in vertices.values()]
        min_x, max_x = min(xs), max(xs)
        min_y, max_y = min(ys), max(ys)
        span_x = max(max_x - min_x, 1e-3)
        span_y = max(max_y - min_y, 1e-3)
        fit = 620.0 / max(span_x, span_y)
        mid_x = (min_x + max_x) / 2.0
        mid_y = (min_y + max_y) / 2.0

        def map_pt(p: tuple[float, float]) -> tuple[float, float]:
            return (c + (p[0] - mid_x) * fit, c + (p[1] - mid_y) * fit)

        # Soft glacier-ice nebula dust wash following constellation spine
        dust_img = Image.new("L", (ss, ss), 0)
        ddraw = ImageDraw.Draw(dust_img)
        line_img = Image.new("L", (ss, ss), 0)
        ldraw = ImageDraw.Draw(line_img)
        for a, b in segments:
            ma, mb = map_pt(a), map_pt(b)
            ddraw.line((ma, mb), fill=150, width=90)
            ldraw.line((ma, mb), fill=190, width=3)

        dust_arr = ndimage.gaussian_filter(np.asarray(dust_img, dtype=np.float32) / 255.0, sigma=68.0)
        acc[..., 0] += dust_arr * 0.14
        acc[..., 1] += dust_arr * 0.28
        acc[..., 2] += dust_arr * 0.42

        # Soft line glow + crisp hairline thread
        line_raw = np.asarray(line_img, dtype=np.float32) / 255.0
        line_glow = ndimage.gaussian_filter(line_raw, sigma=7.5)
        acc[..., 0] += line_glow * 0.28 + line_raw * 0.54
        acc[..., 1] += line_glow * 0.50 + line_raw * 0.78
        acc[..., 2] += line_glow * 0.68 + line_raw * 0.90

        # True-color optical Airy stars
        for x, y, sdata in vertices.values():
            mx, my = map_pt((x, y))
            add_airy_star(
                acc,
                mx,
                my,
                float(sdata.get("mag", 3.0)),
                bv_to_rgb(sdata.get("bv")),
                scale=1.12,
            )
    else:
        # Elegant compass-star default plate
        add_airy_star(acc, c, c, -0.4, (0.76, 0.90, 1.00), scale=1.55)
        for deg in (0, 90, 180, 270):
            rad = math.radians(deg)
            add_airy_star(
                acc,
                c + math.cos(rad) * 195,
                c + math.sin(rad) * 195,
                2.1,
                (0.90, 0.95, 1.00),
                scale=0.85,
            )

    # Radial smooth fade so outer aura never touches frame border
    yy, xx = np.mgrid[0:ss, 0:ss].astype(np.float32)
    dist = np.sqrt(((xx - c) / (c * 0.96)) ** 2 + ((yy - c) / (c * 0.96)) ** 2)
    window = np.clip((1.0 - dist) / 0.16, 0.0, 1.0)
    acc = np.clip(acc * window[..., None], 0.0, 1.0)

    alpha = np.clip(acc.max(axis=2) ** 0.86, 0.0, 1.0)
    safe_a = np.maximum(alpha, 1e-3)[..., None]
    norm_rgb = np.clip(acc / safe_a, 0.0, 1.0) * 255.0

    rgba = np.dstack([norm_rgb, alpha * 255.0]).astype(np.uint8)
    return Image.fromarray(rgba, mode="RGBA").resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    stars = load_stars()
    with open("assets/constellations/constellations.json", "r", encoding="utf-8") as f:
        cons_by_id = {c["id"].upper(): c for c in json.load(f)}

    out_dir = Path("assets/images/constellations")
    out_dir.mkdir(parents=True, exist_ok=True)
    for con_id, filename in ART_TARGETS.items():
        con = cons_by_id.get(con_id)
        if con is None:
            print(f"WARN: missing constellation {con_id}")
            continue
        img = render_plate(con, stars, size=512)
        dst = out_dir / filename
        img.save(dst, format="PNG", optimize=True)
        print(f"Saved {dst} ({dst.stat().st_size} bytes)")

    default_img = render_plate(None, stars, size=512)
    default_dst = out_dir / "default_constellation.png"
    default_img.save(default_dst, format="PNG", optimize=True)
    print(f"Saved {default_dst} ({default_dst.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
