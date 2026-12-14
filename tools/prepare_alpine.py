#!/usr/bin/env python3
"""Förbereder de målade bilderna till alpbanan (körs från projektroten):

    python3 tools/prepare_alpine.py

Originalen ligger i assets/alpine/source/ (mappen har en .gdignore, så Godot importerar dem
inte och de följer inte med i spelet). Om de fortfarande ligger i projektroten flyttas de dit.

- alpine_mountain_raw.jpg -> assets/alpine/alpine_mountain.png
- side_slopes_raw.jpg     -> assets/alpine/cliff_side.png (övre halvan), hill_side.png (nedre)
- valley_floor.jpg        -> assets/alpine/valley_floor.jpg (kopia, ingen frilägning)
- Molnen (clouds_raw.jpg) finns redan som assets/environment/cloud_1..3.png
  (tools/prepare_backdrop.py) och återanvänds, så de dupliceras inte.

Bara den vita bakgrunden som hänger ihop med bildens kanter tas bort (flood fill), så den
vita snön på bergstoppen och de vita molnen inne i bilden blir kvar. Kanten får mjuk alfa
(samma metod som horisonten i kustbanan, se prepare_backdrop.py).
"""
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).resolve().parent))
from prepare_backdrop import cut_out, crop_to_alpha, whiteness_distance  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "alpine"
SRC = OUT / "source"
RAW = ["alpine_mountain_raw.jpg", "side_slopes_raw.jpg", "valley_floor.jpg", "alpine_ref.jpeg", "alpine_ref.jpg"]


def gather_sources() -> None:
    SRC.mkdir(parents=True, exist_ok=True)
    (SRC / ".gdignore").touch()
    for name in RAW:
        src = ROOT / name
        if src.exists():
            shutil.move(str(src), SRC / name)
            imp = ROOT / (name + ".import")
            if imp.exists():
                imp.unlink()
            print("flyttade", name, "-> assets/alpine/source/")


def load(name: str) -> np.ndarray:
    return np.asarray(Image.open(SRC / name).convert("RGB"), dtype=np.float64)


def mountain() -> None:
    rgb = load("alpine_mountain_raw.jpg")
    rgba = cut_out(rgb, seed_thresh=12.0, soft_lo=5.0, soft_hi=38.0, band=4)
    rgba = crop_to_alpha(rgba, pad=4)
    # Dalen i bildens nedre del går ända ut i kanterna: tona ut sidorna och botten, så att
    # bilden smälter in i diset och dalbotten i stället för att sluta i en rak kant.
    h, w = rgba.shape[:2]
    x = np.arange(w) / (w - 1)
    y = np.arange(h) / (h - 1)
    def ss(e0, e1, v):
        t = np.clip((v - e0) / (e1 - e0), 0.0, 1.0)
        return t * t * (3.0 - 2.0 * t)
    side = ss(0.0, 0.16, np.minimum(x, 1.0 - x))[None, :]
    bottom = (1.0 - ss(0.80, 1.0, y))[:, None]
    a = rgba[..., 3].astype(np.float64) * side * bottom
    rgba = np.dstack([rgba[..., :3], a.round().astype(np.uint8)])
    Image.fromarray(rgba).save(OUT / "alpine_mountain.png", optimize=True)
    print("alpine_mountain.png", rgba.shape[1], "x", rgba.shape[0])


def side_slopes() -> None:
    rgb = load("side_slopes_raw.jpg")
    # Delningen: den längsta helt vita raden-sträckan mellan de två målningarna (mitt i bilden).
    content = (whiteness_distance(rgb) > 18.0).sum(axis=1)
    h = rgb.shape[0]
    mid = np.arange(int(h * 0.3), int(h * 0.7))
    empty = mid[content[mid] < rgb.shape[1] * 0.04]
    if empty.size:
        # Största sammanhängande tomma bandet -> dela i dess mitt.
        runs = np.split(empty, np.where(np.diff(empty) != 1)[0] + 1)
        band = max(runs, key=len)
        split = int(band.mean())
    else:
        split = h // 2
    print("delar side_slopes_raw.jpg vid y =", split)
    for name, part in (("cliff_side.png", rgb[:split]), ("hill_side.png", rgb[split:])):
        rgba = cut_out(part, seed_thresh=12.0, soft_lo=5.0, soft_hi=38.0, band=4)
        rgba = crop_to_alpha(rgba, pad=4)
        Image.fromarray(rgba).save(OUT / name, optimize=True)
        print(name, rgba.shape[1], "x", rgba.shape[0])


def valley() -> None:
    shutil.copyfile(SRC / "valley_floor.jpg", OUT / "valley_floor.jpg")
    print("valley_floor.jpg kopierad")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    gather_sources()
    mountain()
    side_slopes()
    valley()
