# Byns rekvisita -> models/props/village.glb
#   Peep       – åskådare (kropp+ben) med Peep_Head (origo i nacken) och Peep_ArmL/R (origo i
#                axlarna), så att Godot kan animera hejarop med AnimationPlayer (crowd_group.gd).
#   BoatFish   – liten fiskebåt med styrhytt
#   BoatSail   – segelbåt med beslaget segel
#   BoatRow    – roddbåt av trä
#   Car        – liten rundad småbil (lacken färgas om i Godot)
# Kör i Blender (kustspel_modeller.blend):
#   exec(open(".../env_details.py").read()); exec(open(".../village_props.py").read()); build_village()
# Framåt = +Y, upp = +Z. Båtarnas vattenlinje på z = 0.
import bpy, bmesh, math, os
from mathutils import Vector, Matrix

mat("PeepShirt", (0.90, 0.36, 0.30))
mat("PeepPants", (0.25, 0.32, 0.48))
mat("PeepSkin", (0.93, 0.74, 0.60))
mat("PeepHair", (0.30, 0.19, 0.11))
mat("PeepShoe", (0.18, 0.16, 0.16))
mat("PeepEye", (0.08, 0.07, 0.07))
mat("HullWhite", (0.95, 0.94, 0.90))
mat("HullBlue", (0.20, 0.42, 0.66))
mat("HullRed", (0.78, 0.25, 0.20))
mat("Deck", (0.72, 0.55, 0.36))
mat("BoatWood", (0.62, 0.42, 0.24))
mat("Mast", (0.85, 0.82, 0.76))
mat("SailBlue", (0.22, 0.38, 0.62))
mat("Glass", (0.30, 0.45, 0.58))
mat("CarPaint", (0.55, 0.80, 0.78))
mat("Tyre", (0.10, 0.10, 0.11))
mat("Chrome", (0.80, 0.82, 0.84))
mat("Lamp", (1.0, 0.95, 0.78))


def loft(p, sections, m, cap0=True, cap1=True):
    """sections: [(y, [(x, z), ...])] – slutna tvärsnitt med samma antal punkter, längs +Y."""
    bm = p.bm
    rings = [[bm.verts.new((x, y, z)) for x, z in pts] for y, pts in sections]
    idx = p._mat_index(m)
    n = len(rings[0])
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            f = bm.faces.new([a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]])
            f.material_index = idx
            f.smooth = True
    if cap0:
        bm.faces.new(list(reversed(rings[0]))).material_index = idx
    if cap1:
        bm.faces.new(rings[-1]).material_index = idx
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])


def ellipse(rx, rz, cz=0.0, n=12, cx=0.0):
    return [(cx + rx * math.cos(t), cz + rz * math.sin(t)) for t in [i / n * math.tau for i in range(n)]]


def hull_section(w, depth, sheer, n=9, open_top=None):
    """Skrovtvärsnitt (bredd w, djup depth, relingshöjd sheer). open_top = höjd på botten inuti
    (öppen båt med tjock reling) – annars sluts tvärsnittet med ett plant däck i relingshöjd."""
    pts = []
    for i in range(n):
        a = math.pi * i / (n - 1)
        pts.append((-math.cos(a) * w / 2, -math.sin(a) ** 0.7 * depth))
    pts = [(-w / 2 * 0.98, sheer)] + pts + [(w / 2 * 0.98, sheer)]
    if open_top is not None:
        t = 0.06
        pts += [(w / 2 * 0.98 - t, sheer), (w / 2 * 0.8, open_top), (-w / 2 * 0.8, open_top), (-w / 2 * 0.98 + t, sheer)]
    return pts[::-1]


def boat(p, L, width_fn, depth_fn, sheer_fn, hull_m, deck_m=None, deck_z=None, open_top=None, n=11):
    """Skrov längs Y (akter -> för) + ett däck som följer skrovets bredd."""
    secs, deck = [], []
    for i in range(n):
        t = i / (n - 1)
        y = -L / 2 + t * L
        w, d, sh = width_fn(t), depth_fn(t), sheer_fn(t)
        secs.append((y, hull_section(w, d, sh, open_top=open_top)))
        if deck_m:
            dw = max(w * 0.92 - 0.04, 0.02)
            deck.append((y, [(-dw / 2, deck_z - 0.04), (dw / 2, deck_z - 0.04), (dw / 2, deck_z), (-dw / 2, deck_z)]))
    loft(p, secs, hull_m)
    if deck_m:
        loft(p, deck, deck_m)


def _clear(col):
    for o in list(col.objects):
        me = o.data if o.type == "MESH" else None
        bpy.data.objects.remove(o, do_unlink=True)
        if me and me.users == 0:
            bpy.data.meshes.remove(me)


def build_peep(col):
    p = Parts()
    for sx in (-1, 1):
        p.cone((sx * 0.085, 0, 0.42), 0.07, 0.058, 0.8, "PeepPants", seg=10)              # ben
        p.blob((sx * 0.085, 0.04, 0.035), (0.065, 0.12, 0.045), "PeepShoe", sub=2, lump=0.0)
    p.blob((0, 0, 0.86), (0.17, 0.12, 0.09), "PeepPants", sub=2, lump=0.0)               # höfter
    p.blob((0, 0, 1.12), (0.19, 0.125, 0.25), "PeepShirt", sub=3, lump=0.0)             # bål
    p.cone((0, 0, 1.4), 0.05, 0.045, 0.1, "PeepSkin", seg=8)                             # hals
    body = p.build("Peep", col)
    h = Parts()   # huvud, origo i nacken
    h.blob((0, 0.0, 0.13), (0.105, 0.11, 0.125), "PeepSkin", sub=3, lump=0.0)
    h.blob((0, -0.02, 0.19), (0.112, 0.115, 0.09), "PeepHair", sub=3, lump=0.0)
    h.blob((0, 0.105, 0.12), (0.02, 0.02, 0.025), "PeepSkin", sub=1, lump=0.0)
    for sx in (-1, 1):
        h.blob((sx * 0.04, 0.095, 0.15), (0.012, 0.008, 0.016), "PeepEye", sub=1, lump=0.0)
    hd = h.build("Peep_Head", col, body)
    hd.location = (0, 0, 1.43)
    for side, nm in ((-1, "Peep_ArmL"), (1, "Peep_ArmR")):
        a = Parts()   # arm, origo i axeln, hänger rakt ner
        a.blob((side * 0.02, 0, -0.02), (0.06, 0.06, 0.06), "PeepShirt", sub=2, lump=0.0)
        a.cone((side * 0.03, 0, -0.17), 0.05, 0.045, 0.3, "PeepShirt", seg=8)
        a.cone((side * 0.035, 0, -0.43), 0.04, 0.034, 0.26, "PeepSkin", seg=8)
        a.blob((side * 0.035, 0.0, -0.6), (0.042, 0.03, 0.05), "PeepSkin", sub=2, lump=0.0)
        ob = a.build(nm, col, body)
        ob.location = (side * 0.2, 0, 1.33)
    return body


def build_fishing_boat(col):
    p = Parts()
    w = lambda t: 1.9 * (1 - (max(0, t - 0.55) / 0.45) ** 1.8) * (1 - 0.15 * (1 - t) ** 6) + 0.06
    d = lambda t: 0.55 * (1 - 0.35 * max(0, t - 0.6) / 0.4)
    boat(p, 5.6, w, d, lambda t: 0.55 + 0.3 * t ** 3, "HullWhite", "Deck", 0.5)
    # Blå botten (en aning större skrov upp till vattenlinjen) syns som en rand runt båten.
    boat(p, 5.5, lambda t: w(t) * 1.012, lambda t: d(t) * 1.02, lambda t: 0.1, "HullBlue")
    p.box((-0.55, -1.0, 0.5), (0.55, 0.4, 1.55), "HullWhite")            # styrhytt
    p.box((-0.6, -1.08, 1.55), (0.6, 0.48, 1.65), "HullRed")             # tak
    p.box((-0.56, 0.38, 0.95), (0.56, 0.41, 1.4), "Glass")               # vindruta
    for sx in (-1, 1):
        p.box((sx * 0.553, -0.8, 0.95), (sx * 0.556, 0.2, 1.35), "Glass")
    p.cone((0, 0.9, 1.4), 0.04, 0.03, 2.0, "Mast", seg=8)
    p.box((-0.6, -2.3, 0.5), (0.6, -1.6, 0.75), "BoatWood")              # fisklådor
    return p.build("BoatFish", col)


def build_sail_boat(col):
    p = Parts()
    w = lambda t: 1.7 * (1 - (max(0, t - 0.5) / 0.5) ** 1.6) * (1 - 0.25 * (1 - t) ** 4) + 0.05
    boat(p, 6.2, w, lambda t: 0.45, lambda t: 0.42 + 0.15 * t ** 2, "HullBlue", "Deck", 0.4)
    p.box((-0.45, -1.2, 0.4), (0.45, 0.4, 0.75), "HullWhite")            # ruff
    p.cone((0, 0.6, 4.4), 0.05, 0.035, 8.0, "Mast", seg=8)               # mast
    p.cone((0, -0.9, 1.15), 0.035, 0.035, 3.0, "Mast", seg=8, rot=Matrix.Rotation(math.pi / 2, 4, "X"))  # bom
    p.cone((0, -0.9, 1.28), 0.13, 0.09, 2.9, "SailBlue", seg=10, rot=Matrix.Rotation(math.pi / 2, 4, "X"))  # beslaget segel
    return p.build("BoatSail", col)


def build_row_boat(col):
    p = Parts()
    boat(p, 3.2, lambda t: 1.2 * math.sin(math.pi * (0.12 + 0.76 * t)) ** 0.8 + 0.04, lambda t: 0.32,
         lambda t: 0.3 + 0.12 * abs(t - 0.5) * 2, "BoatWood", open_top=0.02, n=9)
    for y in (-0.7, 0.1, 0.8):
        p.box((-0.48, y - 0.1, 0.18), (0.48, y + 0.1, 0.22), "Deck")        # toftar
    return p.build("BoatRow", col)


def build_car(col):
    p = Parts()
    # Kaross: rundad låda med mjuka kanter, kort huv fram.
    secs = []
    for i, (y, w, top, bot) in enumerate([(-1.6, 1.3, 0.7, 0.28), (-1.5, 1.48, 0.8, 0.22), (-0.6, 1.52, 0.86, 0.2),
                                          (0.7, 1.52, 0.84, 0.2), (1.4, 1.46, 0.74, 0.22), (1.6, 1.3, 0.6, 0.3)]):
        pts = []
        for k in range(12):
            a = k / 12 * math.tau
            x = math.cos(a) * w / 2
            zc = (top + bot) / 2
            z = zc + math.sin(a) * (top - bot) / 2
            pts.append((x * (1 - 0.15 * max(0, math.sin(a)) ** 4), z))
        secs.append((y, pts))
    loft(p, secs, "CarPaint")
    # Hytt med rutor.
    cab = []
    for y, w, h in [(-1.05, 1.2, 0.82), (-0.85, 1.28, 1.32), (0.35, 1.28, 1.36), (0.7, 1.2, 0.86)]:
        cab.append((y, [(-w / 2, 0.8), (w / 2, 0.8), (w / 2 * 0.92, h), (-w / 2 * 0.92, h)]))
    loft(p, cab, "Glass")
    p.box((-0.6, -0.8, 1.34), (0.6, 0.32, 1.42), "CarPaint")              # tak
    for sx in (-1, 1):
        for y in (-1.0, 1.0):
            p.cone((sx * 0.66, y, 0.27), 0.27, 0.27, 0.2, "Tyre", seg=14, rot=Matrix.Rotation(math.pi / 2, 4, "Y"))
            p.cone((sx * 0.77, y, 0.27), 0.13, 0.13, 0.02, "Chrome", seg=10, rot=Matrix.Rotation(math.pi / 2, 4, "Y"))
        p.blob((sx * 0.48, 1.58, 0.6), (0.1, 0.04, 0.1), "Lamp", sub=1, lump=0.0)
    p.box((-0.7, 1.6, 0.3), (0.7, 1.68, 0.38), "Chrome")                  # stötfångare
    p.box((-0.7, -1.68, 0.3), (0.7, -1.6, 0.38), "Chrome")
    return p.build("Car", col)


def build_village():
    col = bpy.data.collections.get("Env_Village")
    if col is None:
        col = bpy.data.collections.new("Env_Village")
        bpy.context.scene.collection.children.link(col)
    _clear(col)
    roots = [build_peep(col), build_fishing_boat(col), build_sail_boat(col), build_row_boat(col), build_car(col)]
    for o in col.objects:
        if o.type == "MESH" and not o.name.startswith(("Boat", "Car")):
            for poly in o.data.polygons:
                poly.use_smooth = True
    for i, r in enumerate(roots):
        r.location = (i * 8.0, -44, 0)
    saved = [r.location.copy() for r in roots]
    for r in roots:
        r.location = (0, 0, 0)
    bpy.ops.object.select_all(action="DESELECT")
    for o in col.objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = roots[0]
    path = os.path.join(PROPS, "village.glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_apply=True, export_yup=True, export_animations=False)
    for r, l in zip(roots, saved):
        r.location = l
    return {"objects": [o.name for o in col.objects], "size": os.path.getsize(path)}
