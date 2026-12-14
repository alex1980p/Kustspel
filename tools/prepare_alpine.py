#!/usr/bin/env python3
"""Förbereder de målade bilderna till alpbanan (körs från projektroten):

    python3 tools/prepare_alpine.py

Originalen ligger i assets/alpine/source/ (mappen har en .gdignore, så Godot importerar dem
inte och de följer inte med i spelet).

- village_panorama_raw.jpg  -> assets/alpine/alpine_mountain.png    (berget med byn, mitt fram)
- mountain_panorama_raw.jpg -> assets/alpine/mountain_panorama.png  (bergsringen runt horisonten)
- cliff_strip_raw.jpg       -> assets/alpine/cliff_strip.png       (kulisser på bergsidan, höger)
- hill_strip_1/2_raw.jpg    -> assets/alpine/hill_strip_1/2.png    (kulisser på dalsidan, vänster)
- valley_map_raw.jpg        -> assets/alpine/valley_map.jpg        (dalbotten ovanifrån)
- Molnen finns redan som assets/environment/cloud_1..3.png (tools/prepare_backdrop.py).

Bara den vita bakgrunden som hänger ihop med bildens kanter tas bort (flood fill), så snön på
topparna blir kvar. Panoramat och remsorna får inga tonade sidor: de upprepas speglade i spelet
(varannan gång spegelvänd), så att kanterna alltid möts utan skarv.
"""
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from prepare_backdrop import cut_out, crop_to_alpha  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "alpine"
SRC = OUT / "source"


def ss(e0: float, e1: float, v: np.ndarray) -> np.ndarray:
    t = np.clip((v - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def prepare(raw: str, out: str, side_fade: float, bottom_fade: float, mist_from: float = 0.0) -> None:
    rgb = np.asarray(Image.open(SRC / raw).convert("RGB"), dtype=np.float64)
    rgba = cut_out(rgb, seed_thresh=12.0, soft_lo=5.0, soft_hi=38.0, band=4)
    if mist_from > 0.0:
        # Diset vid bergens fot: behåll den målade ljusa färgen i halvgenomskinliga pixlar.
        # "Avblandningen" från vitt (som tar bort vita glorior mot himlen) gör annars det
        # nästan vita diset mörkblått – det syntes som en mörk skugga framför bergen.
        rows = np.arange(rgb.shape[0])[:, None] >= int(rgb.shape[0] * mist_from)
        soft = (rgba[..., 3] < 250) & rows
        rgba[..., :3] = np.where(soft[..., None], rgb.round().astype(np.uint8), rgba[..., :3])
    rgba = crop_to_alpha(rgba, pad=4)
    h, w = rgba.shape[:2]
    x = np.arange(w) / (w - 1)
    y = np.arange(h) / (h - 1)
    side = ss(0.0, side_fade, np.minimum(x, 1.0 - x))[None, :] if side_fade > 0 else 1.0
    bottom = (1.0 - ss(1.0 - bottom_fade, 1.0, y))[:, None] if bottom_fade > 0 else 1.0
    a = rgba[..., 3].astype(np.float64) * side * bottom
    rgba = np.dstack([rgba[..., :3], a.round().astype(np.uint8)])
    Image.fromarray(rgba).save(OUT / out, optimize=True)
    print(out, w, "x", h)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    (SRC / ".gdignore").touch()
    # Byberget: bred målning som sluttar ner åt båda sidor; foten går över i dis och dalbotten.
    prepare("village_panorama_raw.jpg", "alpine_mountain.png", 0.04, 0.08, mist_from=0.55)
    prepare("mountain_panorama_raw.jpg", "mountain_panorama.png", 0.0, 0.35, mist_from=0.55)
    prepare("cliff_strip_raw.jpg", "cliff_strip.png", 0.0, 0.10)
    prepare("hill_strip_1_raw.jpg", "hill_strip_1.png", 0.0, 0.10)
    prepare("hill_strip_2_raw.jpg", "hill_strip_2.png", 0.0, 0.10)
    shutil.copyfile(SRC / "valley_map_raw.jpg", OUT / "valley_map.jpg")
    print("valley_map.jpg kopierad")
