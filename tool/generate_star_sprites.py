"""Generate 6 physics-inspired optical star sprites (O/B, A, F, G, K, M) at
512x512 supersampled down to 128x128 transparent RGBA PNGs for astro_track.

Each sprite features:
- Authentic blackbody-tinted corona halo + multi-band Airy glow
- White-hot central optical core matching human scotopic/photopic response
- Delicate tapered 4-point primary + subtle 45° secondary diffraction spikes
- Smooth fade to alpha=0 well before frame edges (zero square clipping)
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

SPECTRAL_PALETTES = {
    "star_ob": (0.60, 0.78, 1.00),  # Hot blue-white (Rigel, Spica, Bellatrix)
    "star_a": (0.91, 0.95, 1.00),   # Ice-white (Sirius, Vega, Altair)
    "star_f": (1.00, 0.96, 0.88),   # Warm ivory-white (Procyon, Canopus)
    "star_g": (1.00, 0.88, 0.62),   # Solar golden (Capella, Alpha Cen A)
    "star_k": (1.00, 0.70, 0.39),   # Amber-orange (Arcturus, Aldebaran)
    "star_m": (1.00, 0.45, 0.28),   # Deep ruby-orange (Betelgeuse, Antares)
}


def render_star_sprite(color: tuple[float, float, float], size: int = 128) -> Image.Image:
    ss = 512
    y, x = np.mgrid[0:ss, 0:ss].astype(np.float32)
    c = (ss - 1) / 2.0
    dx = (x - c) / c
    dy = (y - c) / c
    r = np.sqrt(dx * dx + dy * dy)

    # Radial Airy core + dual exponential optical halo
    core = np.exp(-(r / 0.068) ** 2.15)
    inner_halo = 0.56 * np.exp(-(r / 0.145) ** 1.55)
    outer_halo = 0.22 * np.exp(-(r / 0.36) ** 1.25)

    # Crisp 4-point primary diffraction spikes (horizontal & vertical)
    ax = np.abs(dx)
    ay = np.abs(dy)
    spike_h = np.exp(-(ay / 0.014) ** 2.0) * np.exp(-(ax / 0.46) ** 1.65)
    spike_v = np.exp(-(ax / 0.014) ** 2.0) * np.exp(-(ay / 0.46) ** 1.65)
    primary_spikes = 0.62 * (spike_h + spike_v)

    # Very subtle 45° secondary spikes (gives authentic telescope optic feel)
    u = np.abs((dx + dy) * 0.70710678)
    v = np.abs((dx - dy) * 0.70710678)
    sec_u = np.exp(-(v / 0.011) ** 2.0) * np.exp(-(u / 0.25) ** 1.8)
    sec_v = np.exp(-(u / 0.011) ** 2.0) * np.exp(-(v / 0.25) ** 1.8)
    secondary_spikes = 0.18 * (sec_u + sec_v)

    # Smooth circular window reaching 0 cleanly at r=0.96
    window = np.clip((0.96 - r) / 0.18, 0.0, 1.0) ** 1.5

    tinted_energy = (inner_halo + outer_halo + primary_spikes + secondary_spikes) * window
    white_energy = (core * 1.15 + 0.35 * (primary_spikes * np.exp(-(r / 0.22) ** 2.0))) * window

    cr, cg, cb = color
    rgb = np.zeros((ss, ss, 3), dtype=np.float32)
    rgb[..., 0] = tinted_energy * cr + white_energy * (0.88 + 0.12 * cr)
    rgb[..., 1] = tinted_energy * cg + white_energy * (0.88 + 0.12 * cg)
    rgb[..., 2] = tinted_energy * cb + white_energy * (0.88 + 0.12 * cb)

    # Alpha derived from peak luminance (smooth optical fade)
    energy = np.clip(tinted_energy * 0.85 + white_energy, 0.0, 1.0)
    alpha = np.clip(energy ** 0.78, 0.0, 1.0)

    # Normalize RGB on semi-transparent halo so blending stays luminous
    safe_a = np.maximum(alpha, 1e-3)[..., None]
    norm_rgb = np.clip(rgb / safe_a, 0.0, 1.0) * 255.0

    rgba = np.dstack([norm_rgb, alpha * 255.0]).astype(np.uint8)
    return Image.fromarray(rgba, mode="RGBA").resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    out_dir = Path("assets/images/stars")
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, color in SPECTRAL_PALETTES.items():
        img = render_star_sprite(color, size=128)
        dst = out_dir / f"{name}.png"
        img.save(dst, format="PNG", optimize=True)
        print(f"Saved {dst} ({dst.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
