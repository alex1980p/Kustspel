#!/usr/bin/env python3
"""Frilägger de målade bakgrundsbilderna till horisonten (körs från projektroten):

    python3 tools/prepare_backdrop.py

- mountains_raw.jpg -> assets/environment/distant_mountains.png
- clouds_raw.jpg    -> assets/environment/cloud_1.png, cloud_2.png, cloud_3.png

Bara den sammanhängande vita bakgrunden som når bildens kanter tas bort (flood fill), så
vita husväggar inne i byn blir kvar. Kanten får mjuk alfa, och färgen i kantpixlarna
"avblandas" från vitt (I = a*C + (1-a)*vitt  =>  C = (I - (1-a)*vitt) / a), så att inga vita
glorior syns mot den blå himlen.
"""
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "environment"


def whiteness_distance(rgb: np.ndarray) -> np.ndarray:
    """Hur långt från rent vitt en pixel är (0 = vit, 255 = helt mättad/mörk)."""
    return 255.0 - rgb.min(axis=2)


def outer_background(dist: np.ndarray, seed_thresh: float) -> np.ndarray:
    """Den vita bakgrunden som hänger ihop med bildens kanter (inte vita fläckar inuti)."""
    near_white = dist < seed_thresh
    labels, _ = ndimage.label(near_white)
    edge = np.unique(np.concatenate([labels[0], labels[-1], labels[:, 0], labels[:, -1]]))
    edge = edge[edge != 0]
    return np.isin(labels, edge)


MTN_TRIM = 12   # px som klipps bort i bergbildens högra kant (HorizonBackdrop.tscn räknar med det)


def cut_out(rgb: np.ndarray, seed_thresh: float, soft_lo: float, soft_hi: float, band: int) -> np.ndarray:
    """RGBA med mjuk alfa längs kanten mot den yttre bakgrunden."""
    dist = whiteness_distance(rgb)
    bg = outer_background(dist, seed_thresh)
    # Kantbandet: pixlar nära bakgrunden får alfa efter hur vita de är; resten är helt täckande.
    near_bg = ndimage.binary_dilation(bg, iterations=band)
    t = np.clip((dist - soft_lo) / (soft_hi - soft_lo), 0.0, 1.0)
    soft = t * t * (3.0 - 2.0 * t)
    alpha = np.where(near_bg, soft, 1.0)
    alpha[bg & (dist < soft_lo)] = 0.0
    # Lätt utjämning av själva alfakanten (anti-aliasing) utan att sudda ut motivet.
    alpha = np.minimum(alpha, ndimage.gaussian_filter(alpha, 0.6) * 1.15)
    alpha = np.clip(alpha, 0.0, 1.0)
    # Avblanda vitt ur kantfärgen.
    a = alpha[..., None]
    safe = np.maximum(a, 1e-3)
    color = (rgb - (1.0 - a) * 255.0) / safe
    color = np.where(a > 0.02, np.clip(color, 0.0, 255.0), rgb)
    # Helt genomskinliga pixlar får grannarnas färg (ingen vit kant vid mipmaps/filtrering).
    solid = alpha > 0.5
    if solid.any():
        idx = ndimage.distance_transform_edt(~solid, return_distances=False, return_indices=True)
        fill = color[idx[0], idx[1]]
        color = np.where((alpha < 0.02)[..., None], fill, color)
    return np.dstack([color, alpha * 255.0]).round().astype(np.uint8)


def crop_to_alpha(rgba: np.ndarray, pad: int) -> np.ndarray:
    ys, xs = np.nonzero(rgba[..., 3] > 4)
    y0, y1 = max(ys.min() - pad, 0), min(ys.max() + pad + 1, rgba.shape[0])
    x0, x1 = max(xs.min() - pad, 0), min(xs.max() + pad + 1, rgba.shape[1])
    return rgba[y0:y1, x0:x1]


def slope_right(rgba: np.ndarray, frac: float, trim: int, seed: int = 3) -> np.ndarray:
    """Målningen är beskuren i höger kant (bakre åsen slutar i en lodrät vägg). Klipp bort
    den bleka penselkanten och låt den yttersta biten slutta ner mot havet längs en mjuk,
    lite ojämn bergskam: byn och berget står kvar i full färg, ingen toning."""
    rgba = rgba[:, : rgba.shape[1] - trim].astype(np.float64)
    h, w = rgba.shape[:2]
    n = int(w * frac)
    t = (np.arange(n) + 0.5) / n                       # 0 där kammen börjar, 1 längst ut
    rng = np.random.default_rng(seed)
    wob = np.convolve(rng.normal(0.0, 1.0, n + 30), np.ones(30) / 30.0, mode="same")[15:n + 15]
    above = (h - 1 - np.arange(h))[:, None].astype(np.float64)   # pixlar ovanför botten
    # Kammen börjar i åsens egen höjd där och rundar av ner mot havet (S-kurva).
    col = rgba[:, w - n, 3] > 128
    h0 = (above[col.nonzero()[0].min(), 0] + 1.0) / h if col.any() else 1.0
    ss = t * t * (3.0 - 2.0 * t)
    ridge = np.maximum(h0 * (1.0 - ss) + 0.02 + wob * 0.05 * t * (1.0 - t), 0.0)
    m = np.clip((ridge[None, :] * h - above) / 1.5 + 0.5, 0.0, 1.0)
    rgba[:, w - n:, 3] *= m
    return rgba.round().astype(np.uint8)


def mountains() -> None:
    rgb = np.asarray(Image.open(ROOT / "mountains_raw.jpg").convert("RGB"), dtype=np.float64)
    rgba = cut_out(rgb, seed_thresh=14.0, soft_lo=6.0, soft_hi=40.0, band=3)
    rgba = crop_to_alpha(rgba, pad=4)
    rgba = slope_right(rgba, frac=0.14, trim=MTN_TRIM)
    Image.fromarray(rgba).save(OUT / "distant_mountains.png", optimize=True)
    print("distant_mountains.png", rgba.shape[1], "x", rgba.shape[0])


def clouds() -> None:
    rgb = np.asarray(Image.open(ROOT / "clouds_raw.jpg").convert("RGB"), dtype=np.float64)
    # Molnens kanter är ljusa och mjuka: bredare kantband och lägre trösklar.
    rgba = cut_out(rgb, seed_thresh=8.0, soft_lo=4.0, soft_hi=46.0, band=14)
    alpha = rgba[..., 3]
    # De tre molnen = de tre största sammanhängande områdena; lösa tussar läggs till närmaste moln.
    blob = ndimage.binary_dilation(alpha > 10, iterations=6)
    labels, n = ndimage.label(blob)
    sizes = ndimage.sum(np.ones_like(labels), labels, index=range(1, n + 1))
    order = np.argsort(sizes)[::-1]
    main = [int(i) + 1 for i in order[:3]]
    centers = {m: np.array(ndimage.center_of_mass(labels == m)) for m in main}
    owner = np.zeros_like(labels)
    for lab in range(1, n + 1):
        if lab in main:
            owner[labels == lab] = lab
        else:
            c = np.array(ndimage.center_of_mass(labels == lab))
            owner[labels == lab] = min(main, key=lambda m: np.linalg.norm(centers[m] - c))
    # Numrera uppifrån-vänster: moln 1 = övre vänstra, 2 = högra, 3 = nedre.
    main.sort(key=lambda m: (centers[m][0] > rgb.shape[0] * 0.55, centers[m][1]))
    for k, m in enumerate(main, 1):
        part = rgba.copy()
        part[..., 3] = np.where(owner == m, part[..., 3], 0)
        part = crop_to_alpha(part, pad=6)
        Image.fromarray(part).save(OUT / f"cloud_{k}.png", optimize=True)
        print(f"cloud_{k}.png", part.shape[1], "x", part.shape[0])


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    mountains()
    clouds()
