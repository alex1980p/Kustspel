# Djur som gör kusten levande -> models/props/animals.glb
#   Gull   – fiskmås (kropp + Gull_WingL/R med origo i axeln + Gull_Legs)
#   Swift  – tornseglare i flock (kropp + Swift_WingL/R)
#   Cat    – sittande katt (kropp + Cat_Head med origo i nacken + Cat_Tail med origo vid roten)
# Delarna animeras i Godot (scripts/wildlife.gd): vingslag, huvud som följer åkaren, svansvift.
#
# Kör i Blender (kustspel_modeller.blend öppen):
#   exec(open(".../env_details.py").read()); exec(open(".../animals.py").read()); build_animals()
# Koordinater: framåt = +Y, upp = +Z (glTF: Godot framåt = -Z).
import bpy, bmesh, math, os
from mathutils import Vector, Matrix

mat("GullWhite", (0.96, 0.96, 0.94))
mat("GullGrey", (0.66, 0.70, 0.75))
mat("GullTip", (0.12, 0.12, 0.14))
mat("Beak", (0.98, 0.78, 0.22))
mat("GullLeg", (0.93, 0.62, 0.38))
mat("AnimalEye", (0.06, 0.05, 0.05))
mat("SwiftBody", (0.20, 0.18, 0.19))
mat("SwiftWing", (0.14, 0.13, 0.15))
mat("SwiftThroat", (0.78, 0.74, 0.68))
mat("CatFur", (0.92, 0.58, 0.26))
mat("CatLight", (0.98, 0.92, 0.82))
mat("CatNose", (0.92, 0.55, 0.58))
mat("CatEye", (0.55, 0.72, 0.30))


def _wing(p, side, span, root_chord, tip_chord, thick, sweep, m, m_tip, tip_from=0.72,
          dihedral=0.12, n=7, scythe=0.0):
    """Avsmalnande, bakåtsvept vinge längs ±X från origo. side=+1 höger, -1 vänster."""
    bm = p.bm
    rings = []
    for i in range(n + 1):
        u = i / n
        x = side * span * u
        chord = root_chord + (tip_chord - root_chord) * u ** 0.8
        le = -sweep * u ** 1.6 - scythe * u ** 3          # framkantens läge (Y)
        z = dihedral * span * u ** 1.4 - 0.25 * dihedral * span * u ** 3
        t = thick * (1.0 - 0.75 * u)
        ring = [bm.verts.new((x, le, z + t * 0.3)), bm.verts.new((x, le - chord * 0.35, z + t)),
                bm.verts.new((x, le - chord, z)), bm.verts.new((x, le - chord * 0.4, z - t * 0.4))]
        rings.append(ring)
    faces = []
    for i in range(n):
        a, b = rings[i], rings[i + 1]
        for k in range(4):
            k2 = (k + 1) % 4
            vs = [a[k], a[k2], b[k2], b[k]] if side > 0 else [a[k], b[k], b[k2], a[k2]]
            f = bm.faces.new(vs)
            f.material_index = p._mat_index(m_tip if (i + 0.5) / n > tip_from else m)
            faces.append(f)
    for ring, rev in ((rings[0], side > 0), (rings[-1], side < 0)):
        f = bm.faces.new(list(reversed(ring)) if rev else ring)
        f.material_index = p._mat_index(m if ring is rings[0] else m_tip)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])


def _clear(col):
    for o in list(col.objects):
        me = o.data if o.type == "MESH" else None
        bpy.data.objects.remove(o, do_unlink=True)
        if me and me.users == 0:
            bpy.data.meshes.remove(me)


def _child(p, name, col, parent, loc):
    ob = p.build(name, col, parent)
    ob.location = loc
    return ob


def build_gull(col):
    p = Parts()
    p.blob((0, 0.0, 0), (0.075, 0.2, 0.07), "GullWhite", sub=3, lump=0.0)          # kropp
    p.blob((0, -0.02, 0.03), (0.07, 0.16, 0.045), "GullGrey", sub=2, lump=0.0)    # grå rygg
    p.blob((0, 0.19, 0.05), (0.055, 0.065, 0.055), "GullWhite", sub=3, lump=0.0)  # huvud
    p.cone((0, 0.265, 0.04), 0.014, 0.004, 0.07, "Beak", seg=8, rot=Matrix.Rotation(-math.pi / 2, 4, "X"))
    for sx in (-1, 1):
        p.blob((sx * 0.038, 0.215, 0.065), 0.009, "AnimalEye", sub=1, lump=0.0)
    p.obox((0, -0.22, 0.01), (0.08, 0.12, 0.018), "GullWhite", Matrix.Rotation(0.12, 4, "X"))   # stjärt
    p.obox((0, -0.27, 0.015), (0.075, 0.04, 0.012), "GullTip", Matrix.Rotation(0.12, 4, "X"))
    body = p.build("Gull", col)
    for side, nm in ((-1, "Gull_WingL"), (1, "Gull_WingR")):
        w = Parts()
        _wing(w, side, 0.56, 0.17, 0.05, 0.022, 0.12, "GullGrey", "GullTip", tip_from=0.7)
        _child(w, nm, col, body, (side * 0.05, 0.04, 0.03))
    legs = Parts()
    for sx in (-1, 1):
        legs.cone((sx * 0.03, 0.0, -0.1), 0.008, 0.008, 0.09, "GullLeg", seg=6)
        legs.obox((sx * 0.03, 0.025, -0.143), (0.035, 0.06, 0.008), "GullLeg", Matrix())
    _child(legs, "Gull_Legs", col, body, (0, 0, 0))
    return body


def build_swift(col):
    p = Parts()
    p.blob((0, 0.0, 0), (0.024, 0.075, 0.022), "SwiftBody", sub=2, lump=0.0)
    p.blob((0, 0.06, 0.004), (0.02, 0.024, 0.018), "SwiftBody", sub=2, lump=0.0)
    p.blob((0, 0.07, -0.008), (0.012, 0.012, 0.008), "SwiftThroat", sub=1, lump=0.0)
    for sx in (-1, 1):      # kluven stjärt
        p.obox((sx * 0.012, -0.095, 0.0), (0.01, 0.06, 0.004), "SwiftWing", Matrix.Rotation(-sx * 0.3, 4, "Z"))
    body = p.build("Swift", col)
    for side, nm in ((-1, "Swift_WingL"), (1, "Swift_WingR")):
        w = Parts()
        _wing(w, side, 0.19, 0.05, 0.012, 0.006, 0.02, "SwiftWing", "SwiftWing",
              dihedral=0.02, scythe=0.09)
        _child(w, nm, col, body, (side * 0.015, 0.02, 0.006))
    return body


def build_cat(col):
    p = Parts()
    p.blob((0, -0.04, 0.085), (0.1, 0.12, 0.09), "CatFur", sub=3, lump=0.03, seed=1.0)   # baken
    p.blob((0, 0.035, 0.16), (0.075, 0.07, 0.11), "CatFur", sub=3, lump=0.02, seed=2.0)  # bröst/rygg
    p.blob((0, 0.075, 0.15), (0.045, 0.035, 0.07), "CatLight", sub=2, lump=0.0)          # ljust bröst
    for sx in (-1, 1):
        p.cone((sx * 0.032, 0.075, 0.07), 0.02, 0.018, 0.14, "CatFur", seg=12)           # framben
        p.blob((sx * 0.032, 0.088, 0.012), (0.024, 0.032, 0.014), "CatLight", sub=2, lump=0.0)
        p.blob((sx * 0.075, -0.02, 0.03), (0.035, 0.06, 0.03), "CatFur", sub=2, lump=0.0)  # lår
        p.blob((sx * 0.07, 0.04, 0.012), (0.022, 0.04, 0.013), "CatFur", sub=2, lump=0.0)   # baktass
    body = p.build("Cat", col)
    h = Parts()     # huvud: origo i nacken
    h.blob((0, 0.025, 0.06), (0.07, 0.062, 0.058), "CatFur", sub=3, lump=0.0)
    h.blob((0, 0.075, 0.042), (0.036, 0.022, 0.024), "CatLight", sub=2, lump=0.0)
    h.blob((0, 0.094, 0.05), (0.009, 0.006, 0.006), "CatNose", sub=1, lump=0.0)
    for sx in (-1, 1):
        rot = Matrix.Rotation(sx * -0.35, 4, "Y") @ Matrix.Rotation(-0.15, 4, "X")
        h.cone((sx * 0.04, 0.02, 0.122), 0.026, 0.002, 0.05, "CatFur", seg=4, rot=rot)
        h.cone((sx * 0.039, 0.024, 0.118), 0.015, 0.001, 0.035, "CatNose", seg=4, rot=rot)
        h.blob((sx * 0.027, 0.074, 0.072), (0.013, 0.006, 0.011), "CatEye", sub=1, lump=0.0)
        h.blob((sx * 0.027, 0.0795, 0.072), (0.004, 0.003, 0.009), "AnimalEye", sub=1, lump=0.0)
    _child(h, "Cat_Head", col, body, (0, 0.05, 0.24))
    t = Parts()     # svans: från roten bakåt och i en båge runt sidan längs marken
    N = 30
    for i in range(N):
        u = i / (N - 1)
        a = u * 2.0
        q = Vector((0.11 * math.sin(a) * u ** 0.6, -0.02 - 0.12 * math.cos(a) * min(1, u * 3) - 0.02 * u,
                    0.03 * (1 - u) + 0.012))
        r = 0.021 - 0.009 * u
        t.blob(q, r, "CatFur" if u < 0.86 else "CatLight", sub=2, lump=0.0)
    _child(t, "Cat_Tail", col, body, (0, -0.15, 0.03))
    return body


def build_animals():
    col = bpy.data.collections.get("Env_Animals")
    if col is None:
        col = bpy.data.collections.new("Env_Animals")
        bpy.context.scene.collection.children.link(col)
    _clear(col)
    roots = [build_gull(col), build_swift(col), build_cat(col)]
    for o in col.objects:
        if o.type == "MESH":
            for poly in o.data.polygons:
                poly.use_smooth = True
    for i, r in enumerate(roots):
        r.location = (i * 1.5, -34, 0.5)
    # Export: varje djur på origo.
    saved = [r.location.copy() for r in roots]
    for r in roots:
        r.location = (0, 0, 0)
    bpy.ops.object.select_all(action="DESELECT")
    for o in col.objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = roots[0]
    path = os.path.join(PROPS, "animals.glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_apply=True, export_yup=True, export_animations=False)
    for r, l in zip(roots, saved):
        r.location = l
    return {"objects": [o.name for o in col.objects], "size": os.path.getsize(path)}
