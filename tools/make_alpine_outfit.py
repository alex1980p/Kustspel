#!/usr/bin/env python3
"""Färgar om karaktärens målade klädtexturer till alpbanans outfit (körs från projektroten):

    python3 tools/make_alpine_outfit.py

Skriver models/outfit_alpine/character_Tex_*.png. Skuggningen i originalet behålls: varje
pixel får målfärgen gånger sin ljushet i förhållande till plaggets medelljushet.

- Shirt / ShirtDetail / Tee -> pösig grön vindjacka (som i referensbilden)
- Shorts / ShortsDetail     -> ljusa, nästan vita shorts
- Hair                      -> mörkblått hår, Cap -> mörkblå luva
- Shoes                     -> bruna läderkängor (rullskridskornas skor)
Sömmar och detaljer som inte har plaggets grundfärg (beige sömmar, vita snören) lämnas kvar.
"""
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "models"
OUT = ROOT / "models" / "outfit_alpine"

# namn -> (målfärg RGB 0-1, vilka pixlar: "all" | "blue" | "warm", ljushetens styrka)
PLAN = {
    "Shirt": ((0.24, 0.62, 0.47), "all", 0.85),
    "ShirtDetail": ((0.18, 0.50, 0.38), "blue", 0.8),
    "Tee": ((0.16, 0.42, 0.33), "all", 0.8),
    "Shorts": ((0.90, 0.90, 0.87), "all", 0.6),
    "ShortsDetail": ((0.80, 0.80, 0.78), "blue", 0.6),
    "Hair": ((0.10, 0.13, 0.26), "all", 0.9),
    "Cap": ((0.14, 0.26, 0.48), "all", 0.85),
    "Shoes": ((0.47, 0.27, 0.15), "all", 0.8),
}


def luma(a: np.ndarray) -> np.ndarray:
    return a[..., 0] * 0.299 + a[..., 1] * 0.587 + a[..., 2] * 0.114


def recolor(name: str, target, which: str, strength: float) -> None:
    im = Image.open(SRC / f"character_Tex_{name}.png").convert("RGBA")
    a = np.asarray(im, dtype=np.float64) / 255.0
    rgb, alpha = a[..., :3], a[..., 3:]
    lum = luma(rgb)
    if which == "blue":
        mask = (rgb[..., 2] > rgb[..., 0] + 0.08) & (lum > 0.05)
    else:
        mask = lum > 0.02
    ref = np.median(lum[mask]) if mask.any() else 0.5
    shade = 1.0 + (lum / max(ref, 1e-3) - 1.0) * strength
    new = np.clip(np.array(target)[None, None, :] * shade[..., None], 0.0, 1.0)
    out = np.where(mask[..., None], new, rgb)
    Image.fromarray((np.dstack([out, alpha]) * 255.0).round().astype(np.uint8)).save(
        OUT / f"character_Tex_{name}.png", optimize=True)
    print(name, "klar")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for n, (col, which, k) in PLAN.items():
        recolor(n, col, which, k)
