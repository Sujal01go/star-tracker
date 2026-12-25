"""Build a compact offline star-hopping catalogue (mag <= 7.0).

Downloads the MIT-licensed d3-celestial stars.8.json (Hipparcos / XHIP
subset), filters down to magnitude 7.0 (~15,500 real stars), deduplicates
against assets/catalogues/stars.json by HIP identifier, and writes compact
positional arrays to assets/catalogues/star_hopping.json:

  [hipId, raDeg, decDeg, mag, bv]

These faint star-hopping reference stars stay hidden in normal wide-field
views and fade in progressively as you zoom in deep on the Sky Map.
"""

from __future__ import annotations

import json
from pathlib import Path
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[1]
CURATED_PATH = ROOT / "assets" / "catalogues" / "stars.json"
OUT_PATH = ROOT / "assets" / "catalogues" / "star_hopping.json"
MAX_MAGNITUDE = 7.0
SOURCES = [
    "https://cdn.jsdelivr.net/npm/d3-celestial@0.7.35/data/stars.8.json",
    "https://raw.githubusercontent.com/ofrohn/d3-celestial/master/data/stars.8.json",
    "https://cdn.jsdelivr.net/npm/d3-celestial@0.7.35/data/stars.6.json",
]


def _fetch_geojson() -> dict:
    last_err: Exception | None = None
    for url in SOURCES:
        try:
            print(f"Downloading {url}...")
            req = Request(url, headers={"User-Agent": "AstroTrack star-hopping builder/1.0"})
            with urlopen(req, timeout=30) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except Exception as err:
            last_err = err
            print(f"  failed: {err}")
    raise RuntimeError(f"Could not download star catalogue: {last_err}")


def main() -> None:
    curated = json.loads(CURATED_PATH.read_text(encoding="utf-8"))
    existing_ids = {str(s["id"]).strip() for s in curated}
    print(f"Existing curated stars: {len(existing_ids)}")

    geo = _fetch_geojson()
    features = geo.get("features") or []
    print(f"Received {len(features)} features from source catalogue.")

    compact: list[list[object]] = []
    seen = set(existing_ids)
    for feat in features:
        hip_raw = feat.get("id")
        if hip_raw is None:
            continue
        hip_int = int(hip_raw)
        hip_id = f"HIP {hip_int}"
        if hip_id in seen:
            continue

        coords = (feat.get("geometry") or {}).get("coordinates")
        props = feat.get("properties") or {}
        if not coords or len(coords) < 2:
            continue

        # GeoJSON stores longitude in [-180, 180] and latitude in [-90, 90].
        # Right ascension is longitude normalized to [0, 360).
        ra = float(coords[0])
        if ra < 0:
            ra += 360.0
        dec = float(coords[1])
        mag = props.get("mag")
        if mag is None:
            continue
        mag = float(mag)
        if mag > MAX_MAGNITUDE:
            continue

        bv_raw = props.get("bv")
        bv = None
        if bv_raw is not None and str(bv_raw).strip() != "":
            try:
                bv = round(float(bv_raw), 2)
            except ValueError:
                bv = None

        compact.append([
            hip_int,
            round(ra, 4),
            round(dec, 4),
            round(mag, 2),
            bv,
        ])
        seen.add(hip_id)

    compact.sort(key=lambda row: row[3])  # brightest first
    OUT_PATH.write_text(
        json.dumps(compact, separators=(",", ":")),
        encoding="utf-8",
    )
    size_kb = OUT_PATH.stat().st_size / 1024.0
    print(f"Wrote {len(compact)} star-hopping stars to {OUT_PATH.name} ({size_kb:.1f} KB)")


if __name__ == "__main__":
    main()
