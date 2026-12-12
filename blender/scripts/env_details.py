# Små detaljer som gör gatan levande:
#  * på husen: fönsterluckor där de saknas, randiga markiser över dörrar/bottenfönster,
#    blomlådor under övervåningens fönster. Läggs som ett eget barnobjekt "<Hus>_Details"
#    under varje hus (husmeshen lämnas orörd), så skriptet kan köras om.
#  * blomkrukor (PotA–PotE) som Godot ställer ut längs husväggarna -> models/props/flower_pots.glb
#
# Kör i Blender (kustspel_modeller.blend öppen):
#   exec(open("/Users/alexanderpinto/Desktop/Kustspel/blender/scripts/env_details.py").read())
#   add_house_details()   # luckor, markiser, blomlådor
#   build_pots()          # krukmodellerna + export
# Exportera sedan husen igen med tex_apply.py -> export_modules().
#
# Koordinater per hus (Blender): fasaden i x = 0 mot +X (vägen), bredden längs Y, mark på z = 0.
import bpy, bmesh, math, random, os
from mathutils import Vector, Matrix, noise

PROPS = "/Users/alexanderpinto/Desktop/Kustspel/models/props"


def s2l(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def mat(name, rgb):
    full = "Env_" + name
    m = bpy.data.materials.get(full)
    if m is None:
        m = bpy.data.materials.new(full)
        m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    lin = (s2l(rgb[0]), s2l(rgb[1]), s2l(rgb[2]), 1)
    b.inputs["Base Color"].default_value = lin
    b.inputs["Roughness"].default_value = 0.9
    b.inputs["Metallic"].default_value = 0.0
    m.diffuse_color = lin
    return m


AWNINGS = [("AwningRed", (0.80, 0.30, 0.24)), ("AwningTeal", (0.24, 0.55, 0.55)),
           ("AwningOchre", (0.90, 0.64, 0.26)), ("AwningBlue", (0.30, 0.45, 0.70))]
for n, c in AWNINGS:
    mat(n, c)
mat("AwningCream", (0.97, 0.93, 0.84))
mat("PotBlue", (0.32, 0.50, 0.72))
mat("PotWhite", (0.93, 0.92, 0.88))
mat("Geranium", (0.92, 0.26, 0.28))
SHUTTERS = ["ShutterTeal", "ShutterBlue", "ShutterSage", "ShutterBrown", "ShutterCream"]


class Parts:
    """Samlar lådor/klumpar med material och bygger en mesh."""
    def __init__(self):
        self.bm = bmesh.new()
        self.mats = []

    def _mat_index(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def _tag(self, verts, m, smooth=False):
        idx = self._mat_index(m)
        for f in {f for v in verts for f in v.link_faces}:
            f.material_index = idx
            f.smooth = smooth

    def box(self, a, b, m):
        a, b = Vector(a), Vector(b)
        c = (a + b) / 2
        s = b - a
        M = Matrix.Translation(c) @ Matrix.Diagonal((abs(s.x), abs(s.y), abs(s.z), 1))
        r = bmesh.ops.create_cube(self.bm, size=1.0, matrix=M)
        self._tag(r["verts"], m)

    def obox(self, c, size, m, rot):
        M = Matrix.Translation(Vector(c)) @ rot @ Matrix.Diagonal((size[0], size[1], size[2], 1))
        r = bmesh.ops.create_cube(self.bm, size=1.0, matrix=M)
        self._tag(r["verts"], m)

    def blob(self, c, r, m, sub=2, lump=0.2, seed=0.0, squash=1.0):
        rr = r if isinstance(r, (tuple, list)) else (r, r, r * squash)
        ret = bmesh.ops.create_icosphere(self.bm, subdivisions=sub, radius=1.0)
        for v in ret["verts"]:
            n = v.co.normalized()
            d = 1.0 + lump * noise.noise(n * 1.8 + Vector((seed, seed * 0.7, 0)))
            v.co = Vector(c) + Vector((n.x * rr[0], n.y * rr[1], n.z * rr[2])) * d
        self._tag(ret["verts"], m, smooth=m.startswith("Leaf"))

    def cone(self, c, r0, r1, h, m, seg=12, rot=Matrix()):
        M = Matrix.Translation(Vector(c)) @ rot
        r = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=seg, radius1=r0, radius2=r1, depth=h, matrix=M)
        self._tag(r["verts"], m)

    def build(self, name, collection, parent=None):
        old = bpy.data.objects.get(name)
        if old:
            me_old = old.data
            bpy.data.objects.remove(old, do_unlink=True)
            if me_old.users == 0:
                bpy.data.meshes.remove(me_old)
        me = bpy.data.meshes.new(name + "Mesh")
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(bpy.data.materials["Env_" + m])
        ob = bpy.data.objects.new(name, me)
        collection.objects.link(ob)
        if parent:
            ob.parent = parent
            ob.matrix_parent_inverse = Matrix()
        return ob


# ------------------------------------------------------------------ analys av husen

def islands(o, pred):
    """Sammanhängande ytgrupper som uppfyller pred -> lista av (min, max)-hörn."""
    me = o.data
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    sel = {f.index for f in bm.faces if pred(me.materials[f.material_index].name, f)}
    seen, out = set(), []
    for fi in sel:
        if fi in seen:
            continue
        stack, grp = [fi], []
        seen.add(fi)
        while stack:
            f = bm.faces[stack.pop()]
            grp.append(f)
            for e in f.edges:
                for g in e.link_faces:
                    if g.index in sel and g.index not in seen:
                        seen.add(g.index); stack.append(g.index)
        vs = [v.co for f in grp for v in f.verts]
        out.append((Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs))),
                    Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))))
    bm.free()
    return out


def front(m, f):
    return f.normal.x > 0.7


# ------------------------------------------------------------------ detaljer

def shutters(p, lo, hi, m, half_w, others):
    w = hi.y - lo.y
    h = hi.z - lo.z
    sw = min(0.6, w / 2 + 0.06)
    for sgn in (-1, 1):
        edge = (hi.y if sgn > 0 else lo.y) + sgn * 0.06
        y0, y1 = sorted((edge, edge + sgn * sw))
        if y0 < -half_w + 0.05 or y1 > half_w - 0.05:
            return False
        if any(o_lo.y < y1 and o_hi.y > y0 and o_lo.z < hi.z and o_hi.z > lo.z for o_lo, o_hi in others):
            return False
    for sgn in (-1, 1):
        edge = (hi.y if sgn > 0 else lo.y) + sgn * 0.06
        y0, y1 = sorted((edge, edge + sgn * sw))
        p.box((0.02, y0, lo.z - 0.05), (0.07, y1, hi.z + 0.05), m)
        n = max(4, int(h / 0.12))
        for k in range(1, n):            # spjäll
            zz = lo.z - 0.05 + (h + 0.1) * k / n
            p.box((0.07, y0 + 0.04, zz - 0.014), (0.085, y1 - 0.04, zz + 0.014), m)
    return True


def awning(p, lo, hi, m, half_w):
    w = min(hi.y - lo.y + 0.5, 2 * half_w - 0.2)
    yc = (lo.y + hi.y) / 2
    yc = max(-half_w + w / 2 + 0.1, min(half_w - w / 2 - 0.1, yc))
    z_top = hi.z + 0.38
    depth, slope = 0.95, math.radians(24)
    n = max(3, round(w / 0.24))
    sw = w / n
    rot = Matrix.Rotation(-slope, 4, "Y")
    cx = math.cos(slope) * depth / 2
    cz = z_top - math.sin(slope) * depth / 2
    for i in range(n):
        yy = yc - w / 2 + (i + 0.5) * sw
        stripe = m if i % 2 == 0 else "AwningCream"
        p.obox((cx, yy, cz), (depth, sw + 0.002, 0.035), stripe, rot)
        # Kappan längst fram med vågig underkant.
        fx = math.cos(slope) * depth
        fz = z_top - math.sin(slope) * depth
        p.box((fx - 0.02, yy - sw / 2, fz - 0.2), (fx + 0.015, yy + sw / 2, fz + 0.01), stripe)
        p.blob((fx, yy, fz - 0.2), (0.018, sw / 2, 0.05), stripe, sub=1, lump=0.0)
    for sgn in (-1, 1):   # järnarmar
        yy = yc + sgn * (w / 2 - 0.05)
        p.obox((0.38, yy, z_top - 0.42), (0.025, 0.025, 0.8), "Iron", Matrix.Rotation(math.radians(-55), 4, "Y"))
    p.box((-0.01, yc - w / 2, z_top - 0.03), (0.05, yc + w / 2, z_top + 0.05), "Iron")


def window_box(p, lo, hi, rnd):
    w = hi.y - lo.y + 0.1
    yc = (lo.y + hi.y) / 2
    z = lo.z - 0.12
    p.box((0.06, yc - w / 2, z - 0.2), (0.3, yc + w / 2, z), "Pot")
    n = max(2, int(w / 0.28))
    for i in range(n):
        yy = yc - w / 2 + (i + 0.5) * w / n
        p.blob((0.19, yy, z + 0.06), (0.15, 0.17, 0.13), "Leaf", lump=0.25, seed=rnd.uniform(0, 40))
        fl = rnd.choice(["Geranium", "FlowerPink", "FlowerOrange"])
        for j in range(4):
            a = rnd.uniform(0, math.tau)
            p.blob((0.19 + 0.12 * math.cos(a), yy + 0.13 * math.sin(a), z + 0.13 + rnd.uniform(0, 0.06)),
                   0.045, fl, sub=1, lump=0.0)
    # trailande gröna rankor över kanten
    for i in range(n):
        yy = yc - w / 2 + (i + 0.5) * w / n + rnd.uniform(-0.05, 0.05)
        p.blob((0.31, yy, z - 0.18), (0.05, 0.07, 0.16), "LeafDark", sub=1, lump=0.2, seed=rnd.uniform(0, 40))


def add_house_details():
    report = {}
    for cname in ("Env_Houses", "Env_HousesVar"):
        col = bpy.data.collections[cname]
        names = sorted(o.name for o in col.all_objects
                       if o.type == "MESH" and o.name.startswith("House") and not o.name.endswith("_Details"))
        for name in names:
            o = bpy.data.objects[name]
            rnd = random.Random(o.name)
            kind = "wood" if o.name.startswith("HouseD") else ("shack" if o.name.startswith("HouseE") else "town")
            ys = [v.co.y for v in o.data.vertices]
            half_w = (max(ys) - min(ys)) / 2 - 0.15
            glass = islands(o, lambda m, f: m == "Env_Glass" and front(m, f))
            doors = islands(o, lambda m, f: m == "Env_Door" and front(m, f))
            existing = islands(o, lambda m, f: (m.startswith("Env_Shutter") or m.startswith("Env_Metal")
                                                or m == "Env_Iron") and front(m, f) and f.calc_center_median().x > 0.1)
            p = Parts()
            info = {"shutters": 0, "awning": 0, "boxes": 0}
            sh_mat = rnd.choice(SHUTTERS)
            # Fönster som redan har luckor bredvid sig hoppas över.
            shutter_src = islands(o, lambda m, f: m.startswith("Env_Shutter") and front(m, f))
            for lo, hi in sorted(glass, key=lambda b: b[0].z):
                near = any(abs((s_lo.y + s_hi.y) / 2 - (lo.y + hi.y) / 2) < (hi.y - lo.y) / 2 + 0.8
                           and s_lo.z < hi.z and s_hi.z > lo.z for s_lo, s_hi in shutter_src)
                p_sh = {"town": 0.9, "wood": 0.75, "shack": 0.45}[kind]
                if not near and (hi.z - lo.z) > 0.5 and rnd.random() < p_sh:
                    if shutters(p, lo, hi, sh_mat, half_w, glass + doors):
                        info["shutters"] += 1
                if lo.z > 2.4 and rnd.random() < 0.45:
                    window_box(p, lo, hi, rnd)
                    info["boxes"] += 1
            # Markis över dörren, annars över ett bottenfönster.
            p_aw = {"town": 0.8, "wood": 0.3, "shack": 0.55}[kind]
            targets = doors or [b for b in glass if b[0].z < 2.0]
            if targets and rnd.random() < p_aw:
                lo, hi = rnd.choice(targets)
                awning(p, lo, hi, rnd.choice(AWNINGS)[0], half_w)
                info["awning"] = 1
            if p.bm.verts:
                p.build(o.name + "_Details", col, parent=o)
            else:
                p.bm.free()
                old = bpy.data.objects.get(o.name + "_Details")
                if old:
                    bpy.data.objects.remove(old, do_unlink=True)
            report[o.name] = info
    return report


# ------------------------------------------------------------------ blomkrukor

def _pot(p, c, r, h, m, rim=True):
    x, y, z = c
    p.cone((x, y, z + h / 2), r * 0.78, r, h, m, seg=14)
    if rim:
        p.cone((x, y, z + h - 0.025), r * 1.08, r * 1.08, 0.06, m, seg=14)
    p.cone((x, y, z + h - 0.03), r * 0.95, r * 0.95, 0.02, "WoodDark", seg=14)   # jord


def _geranium(p, c, r, rnd):
    x, y, z = c
    p.blob((x, y, z + r * 0.7), (r, r, r * 0.8), "Leaf", lump=0.25, seed=rnd.uniform(0, 30))
    for j in range(9):
        a = rnd.uniform(0, math.tau)
        el = rnd.uniform(0.3, 1.2)
        d = Vector((math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el)))
        p.blob(Vector((x, y, z + r * 0.7)) + Vector((d.x * r, d.y * r, d.z * r * 0.8)) * 1.02,
               0.05, rnd.choice(["Geranium", "Geranium", "FlowerPink"]), sub=1, lump=0.0)


def _spiky(p, c, h, rnd, m="LeafMid"):
    x, y, z = c
    for k in range(9):
        a = k / 9 * math.tau + rnd.uniform(-0.2, 0.2)
        tilt = rnd.uniform(0.25, 0.6)
        rot = Matrix.Rotation(a, 4, "Z") @ Matrix.Rotation(tilt, 4, "Y")
        top = Vector((0, 0, h)) @ rot.to_3x3().transposed()
        p.cone(Vector((x, y, z)) + top / 2, 0.035, 0.004, h, m, seg=4, rot=rot)


def build_pots():
    col = bpy.data.collections.get("Env_Pots")
    if col is None:
        col = bpy.data.collections.new("Env_Pots")
        bpy.context.scene.collection.children.link(col)
    for o in list(col.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    rnd = random.Random(5)
    objs = []
    # A: terrakottakruka med pelargon
    p = Parts(); _pot(p, (0, 0, 0), 0.17, 0.3, "Pot"); _geranium(p, (0, 0, 0.3), 0.2, rnd)
    objs.append(p.build("PotA", col))
    # B: hög kruka med spretig växt
    p = Parts(); _pot(p, (0, 0, 0), 0.16, 0.5, "Pot"); _spiky(p, (0, 0, 0.48), 0.7, rnd, "LeafDark")
    objs.append(p.build("PotB", col))
    # C: blå glaserad kruka med rund buske och gula blommor
    p = Parts(); _pot(p, (0, 0, 0), 0.2, 0.32, "PotBlue")
    p.blob((0, 0, 0.55), (0.26, 0.26, 0.24), "LeafMid", lump=0.25, seed=3.0)
    for j in range(14):
        a = rnd.uniform(0, math.tau); el = rnd.uniform(0.2, 1.3)
        d = Vector((math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el)))
        p.blob(Vector((0, 0, 0.55)) + Vector((d.x * 0.26, d.y * 0.26, d.z * 0.24)), 0.04, "FlowerYellow", sub=1, lump=0.0)
    objs.append(p.build("PotC", col))
    # D: grupp med tre krukor i olika storlek
    p = Parts()
    _pot(p, (0, -0.25, 0), 0.15, 0.26, "Pot"); _geranium(p, (0, -0.25, 0.26), 0.17, rnd)
    _pot(p, (0.05, 0.12, 0), 0.12, 0.42, "PotWhite"); _spiky(p, (0.05, 0.12, 0.4), 0.45, rnd)
    _pot(p, (-0.1, 0.4, 0), 0.1, 0.18, "Pot")
    p.blob((-0.1, 0.4, 0.28), (0.13, 0.13, 0.1), "LeafLight", lump=0.25, seed=9.0)
    objs.append(p.build("PotD", col))
    # E: gammal emaljhink med örter
    p = Parts()
    p.cone((0, 0, 0.14), 0.13, 0.16, 0.28, "PotWhite", seg=14)
    p.cone((0, 0, 0.27), 0.165, 0.165, 0.025, "Iron", seg=14)
    p.cone((0, 0, 0.27), 0.15, 0.15, 0.02, "WoodDark", seg=14)
    for k in range(5):
        a = k * 1.25
        p.blob((0.07 * math.cos(a), 0.07 * math.sin(a), 0.36), (0.09, 0.09, 0.12), "LeafLight", lump=0.3, seed=k * 3.0)
    objs.append(p.build("PotE", col))
    for i, o in enumerate(objs):
        o.location = (i * 1.2, -30, 0)

    # Export: varje kruka exporteras på origo.
    saved = [o.location.copy() for o in objs]
    for o in objs:
        o.location = (0, 0, 0)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    path = os.path.join(PROPS, "flower_pots.glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_apply=True, export_yup=True, export_animations=False)
    for o, l in zip(objs, saved):
        o.location = l
    return {"pots": [o.name for o in objs], "size": os.path.getsize(path)}
