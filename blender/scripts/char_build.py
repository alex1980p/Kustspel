"""Bygger om skateåkaren från grunden runt den befintliga riggen (CharacterRig).

Riggens ben och vilopose (avslappnad åkpose med böjda knän, framåt = +Y, upp = +Z) behålls,
så att alla animationer i char_tricks.py fortsätter fungera. Allt byggs i riggens koordinater
och läggs som barn till riggen. Kör build_character() och sedan char_tricks.export_character().

Delar (egna objekt, alla med Subdivision Surface för mjuka former):
  CharBody      ben, bäcken, hals, händer
  CharHead      huvud, öron, ansikte (ögon, bryn, mun, rodnad)
  CharJacket    vindjacka med uppvikt krage, sömmar, dragkedja, fickor, muddar
  CharSkirt     veckad kjol
  CharSocks     vita strumpor med resår
  CharShoes     retrosneakers med sulor, tåhätta, snören och hälflik
  CharPack      vandringsryggsäck: topplock, sidofickor, spännen, axelremmar, sovsäck
  CharHair      hår i lager + lugg; bakre slingor har egna ben (hair.*) för vinden
"""
import bpy, bmesh, math
from mathutils import Vector, Matrix

RIG = "CharacterRig"
COLL = "Character"
PARTS = ["CharBody", "CharHead", "CharFace", "CharTee", "CharShirt", "CharShirtDetail", "CharShorts", "CharSocks",
         "CharShoes", "CharCap", "CharHair", "CharPack"]

# Ghibli-palett: mjuka, lite dämpade färger.
COLORS = {
    "Skin": (0.93, 0.73, 0.58),
    "Blush": (0.93, 0.55, 0.50),
    "EyeWhite": (0.97, 0.96, 0.93),
    "Eye": (0.16, 0.10, 0.08),
    "EyeHi": (1.0, 1.0, 1.0),
    "Lash": (0.12, 0.07, 0.06),
    "Mouth": (0.55, 0.25, 0.22),
    "Hair": (0.26, 0.15, 0.085),       # mörkbrunt
    "HairDark": (0.16, 0.09, 0.05),
    "Cap": (0.90, 0.36, 0.15),
    "CapDark": (0.70, 0.25, 0.10),
    "Tee": (0.10, 0.12, 0.22),
    "Denim": (0.13, 0.26, 0.56),       # mörk indigo – syns mot den ljusa vägen
    "DenimDark": (0.09, 0.18, 0.42),
    "Button": (0.86, 0.82, 0.72),
    "Shorts": (0.19, 0.28, 0.47),
    "ShortsLight": (0.44, 0.57, 0.74),
    "Thread": (0.85, 0.62, 0.30),
    "Sock": (0.96, 0.95, 0.91),
    "Shoe": (0.82, 0.19, 0.15),
    "ShoeLight": (0.96, 0.94, 0.88),
    "Sole": (0.94, 0.91, 0.82),
    "SoleDark": (0.30, 0.24, 0.22),
    "Lace": (0.98, 0.97, 0.93),
    "Pack": (0.84, 0.47, 0.20),
    "PackDark": (0.66, 0.34, 0.13),
    "Strap": (0.55, 0.30, 0.13),
    "Buckle": (0.83, 0.78, 0.66),
}


# ------------------------------------------------------------------ grunder

def rig():
    return bpy.data.objects[RIG]


def bone(name):
    b = rig().data.bones[name]
    return Vector(b.head_local), Vector(b.tail_local)


def mat(name):
    full = "Char_" + name
    m = bpy.data.materials.get(full)
    if m is None:
        m = bpy.data.materials.new(full)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    c = COLORS[name]
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (*c, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.85
    m.diffuse_color = (*c, 1.0)
    return m


class Builder:
    """Samlar geometri (bmesh) med material per yta till ett objekt."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []
        self.groups = []
        self.deform = self.bm.verts.layers.deform.verify()

    def weight(self, verts, group, w):
        if group not in self.groups:
            self.groups.append(group)
        gi = self.groups.index(group)
        for v in verts:
            v[self.deform][gi] = w

    def mi(self, mname):
        if mname not in self.mats:
            self.mats.append(mname)
        return self.mats.index(mname)

    def finish(self, subsurf=2, smooth=True, parent=True, solidify=0.0):
        old = bpy.data.objects.get(self.name)
        if old:
            me_old = old.data
            bpy.data.objects.remove(old)
            if me_old and me_old.users == 0:
                bpy.data.meshes.remove(me_old)
        me = bpy.data.meshes.new(self.name)
        self.bm.normal_update()
        self.bm.to_mesh(me)
        self.bm.free()
        for f in me.polygons:
            f.use_smooth = smooth
        for mname in self.mats:
            me.materials.append(mat(mname))
        ob = bpy.data.objects.new(self.name, me)
        bpy.data.collections[COLL].objects.link(ob)
        for g in self.groups:
            ob.vertex_groups.new(name=g)
        if parent:
            ob.parent = rig()
            ob.matrix_parent_inverse = Matrix.Identity(4)
        if solidify:
            sm = ob.modifiers.new("Solidify", "SOLIDIFY")
            sm.thickness = solidify
            sm.offset = 1.0
            sm.use_even_offset = True
        if subsurf:
            m = ob.modifiers.new("Subsurf", "SUBSURF")
            m.levels = 1
            m.render_levels = subsurf
            m.quality = 2
        return ob


def frames(pts, up=Vector((0, 0, 1))):
    """Tangent + parallellförflyttade ramar längs en bana: lista av (t, x, y)."""
    n = len(pts)
    out = []
    ref = None
    for i in range(n):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, n - 1)]
        t = (b - a).normalized()
        if ref is None:
            ref = up - t * up.dot(t)
            if ref.length < 1e-4:
                ref = Vector((0, 1, 0)) - t * t.y
            ref.normalize()
        else:
            ref = (ref - t * ref.dot(t)).normalized()
        x = ref.cross(t).normalized()   # "höger" om ref = framsida
        out.append((t, x, ref))
    return out


def loft(B, pts, radius, mname, n=16, cap0=True, cap1=True, up=Vector((0, 0, 1)), shape=None, twist=0.0, arc=None):
    """Rör längs `pts`. radius(i, u) -> (rx, ry) där rx går längs x (sidled), ry längs ref (`up`-sidan).
    shape(theta, u) -> faktor på radien (för veck, vadmuskel osv)."""
    bm = B.bm
    m = B.mi(mname)
    fr = frames(pts, up)
    rings = []
    N = len(pts)
    for i, p in enumerate(pts):
        u = i / max(N - 1, 1)
        t, x, y = fr[i]
        rx, ry = radius(i, u)
        ring = []
        for k in range(n):
            if arc:
                a0, a1 = arc(u)
                th = a0 + (a1 - a0) * k / (n - 1)
            else:
                th = 2 * math.pi * k / n + twist
            f = shape(th, u) if shape else 1.0
            ring.append(bm.verts.new(p + (x * math.cos(th) * rx + y * math.sin(th) * ry) * f))
        rings.append(ring)
    if arc:
        cap0 = cap1 = False
    for i in range(N - 1):
        for k in range(n - 1 if arc else n):
            a, b = rings[i][k], rings[i][(k + 1) % n]
            c, d = rings[i + 1][(k + 1) % n], rings[i + 1][k]
            f = bm.faces.new((a, b, c, d))
            f.material_index = m
    for cap, ring in ((cap0, rings[0]), (cap1, rings[-1])):
        if cap:
            # Kupad ände: en mittpunkt lite utanför, solfjäder av trianglar (mjukt efter subsurf).
            ctr = sum((v.co for v in ring), Vector()) / n
            i0 = 0 if ring is rings[0] else N - 1
            t = fr[i0][0] * (-1 if ring is rings[0] else 1)
            rx, ry = radius(i0, i0 / max(N - 1, 1))
            cv = bm.verts.new(ctr + t * min(rx, ry) * 0.45)
            for k in range(n):
                a, b = ring[k], ring[(k + 1) % n]
                f = bm.faces.new((a, b, cv) if ring is rings[-1] else (b, a, cv))
                f.material_index = m
    return rings


def ellipsoid(B, center, axes, radii, mname, seg=16, rings=10, deform=None):
    """Ellipsoid med egna axlar (x, y, z som Vector) och radier."""
    bm = B.bm
    m = B.mi(mname)
    ax, ay, az = axes
    rx, ry, rz = radii
    verts = []
    top = None
    for j in range(1, rings):
        phi = math.pi * j / rings
        row = []
        for k in range(seg):
            th = 2 * math.pi * k / seg
            p = Vector((math.sin(phi) * math.cos(th), math.sin(phi) * math.sin(th), math.cos(phi)))
            if deform:
                p = deform(p)
            row.append(bm.verts.new(center + ax * p.x * rx + ay * p.y * ry + az * p.z * rz))
        verts.append(row)
    pt = Vector((0, 0, 1)); pb = Vector((0, 0, -1))
    if deform:
        pt, pb = deform(pt), deform(pb)
    vt = bm.verts.new(center + ax * pt.x * rx + ay * pt.y * ry + az * pt.z * rz)
    vb = bm.verts.new(center + ax * pb.x * rx + ay * pb.y * ry + az * pb.z * rz)
    for k in range(seg):
        k2 = (k + 1) % seg
        bm.faces.new((vt, verts[0][k], verts[0][k2])).material_index = m
        bm.faces.new((vb, verts[-1][k2], verts[-1][k])).material_index = m
        for j in range(len(verts) - 1):
            bm.faces.new((verts[j][k], verts[j + 1][k], verts[j + 1][k2], verts[j][k2])).material_index = m
    return verts


def polyline(a, b, n):
    return [a.lerp(b, i / (n - 1)) for i in range(n)]


def bezier(p0, p1, p2, p3, n):
    out = []
    for i in range(n):
        t = i / (n - 1)
        s = 1 - t
        out.append(p0 * s ** 3 + p1 * 3 * s * s * t + p2 * 3 * s * t * t + p3 * t ** 3)
    return out


def smooth_path(pts, n):
    """Catmull-Rom genom punkterna, n punkter totalt."""
    P = [pts[0] * 2 - pts[1]] + list(pts) + [pts[-1] * 2 - pts[-2]]
    out = []
    segs = len(pts) - 1
    for i in range(n):
        g = i / (n - 1) * segs
        s = min(int(g), segs - 1)
        t = g - s
        p0, p1, p2, p3 = P[s], P[s + 1], P[s + 2], P[s + 3]
        out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                          + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    return out


def head_frame():
    h, t = bone("head")
    up = (t - h).normalized()
    fwd = Vector((0, 1, 0))
    fwd = (fwd - up * fwd.dot(up)).normalized()
    right = fwd.cross(up).normalized()
    return h, right, fwd, up


# ------------------------------------------------------------------ kropp

def leg_path(side):
    hip, knee = bone("thigh." + side)
    _, ankle = bone("shin." + side)
    top = hip + Vector((0, 0, 0.04))
    return [top, hip] + polyline(hip, knee, 6)[1:] + polyline(knee, ankle, 7)[1:]


def leg_radius(i, u):
    # Lår -> knä -> vad -> ankel (index i längs leg_path: 0..13, knä = 6)
    R = [0.084, 0.082, 0.078, 0.072, 0.065, 0.058, 0.049, 0.050, 0.054, 0.052, 0.046, 0.039, 0.033, 0.030]
    r = R[min(i, len(R) - 1)]
    return r, r * 0.95


def build_body():
    B = Builder("CharBody")
    for side in "LR":
        pts = leg_path(side)

        def calf(th, u, side=side):
            # Vaden buktar bakåt, knäskålen lite framåt.
            back = -math.sin(th)              # ref = "upp"-sidan, ungefär framåt på benet
            f = 1.0
            if 0.5 < u < 0.85:
                f += 0.10 * max(back, 0) * math.sin((u - 0.5) / 0.35 * math.pi)
            if 0.38 < u < 0.52:
                f += 0.06 * max(-back, 0)
            return f
        loft(B, pts, leg_radius, "Skin", n=16, cap0=True, cap1=True, up=Vector((0, 1, 0)), shape=calf)
    # Bäcken (döljs av kjolen) som binder ihop benen.
    hips, _ = bone("hips")
    ellipsoid(B, hips + Vector((0, 0.0, 0.03)), (Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))),
              (0.15, 0.105, 0.11), "Skin")
    # Hals.
    n0, n1 = bone("neck")
    hh, right, fwd, up = head_frame()
    neck = polyline(n0 - (n1 - n0) * 0.6, hh + up * 0.05, 5)
    loft(B, neck, lambda i, u: (0.051 - 0.005 * u, 0.047 - 0.004 * u), "Skin", n=14, up=Vector((0, 1, 0)))
    # Armar (överarmen döljs av skjortan, underarmarna är bara).
    for side in "LR":
        sh, el = bone("upper_arm." + side)
        _, wr = bone("forearm." + side)
        apts = smooth_path([sh + Vector((-sh.x, 0, 0)).normalized() * 0.04, sh, sh.lerp(el, 0.5), el, el.lerp(wr, 0.35), el.lerp(wr, 0.7), wr], 14)
        R = [0.050, 0.049, 0.047, 0.045, 0.043, 0.041, 0.039, 0.038, 0.039, 0.037, 0.034, 0.031, 0.028, 0.026]
        loft(B, apts, lambda i, u, R=R: (R[i], R[i] * 0.88), "Skin", n=14, up=Vector((0, 0, 1)))
        build_hand(B, side)
    return B.finish()


def build_hand(B, side):
    w, k = bone("hand." + side)
    d = (k - w).normalized()
    # Handflatan nedåt/bakåt, tummen framåt (+Y).
    palm_n = Vector((0, -0.25, -1.0))
    palm_n = (palm_n - d * palm_n.dot(d)).normalized()     # handflatans normal (ut ur handflatan)
    side_v = d.cross(palm_n).normalized()
    if side_v.y < 0:
        side_v = -side_v                                    # pekar mot tummen (+Y)
    L = 0.085
    # Handflata
    palm = [w - d * 0.01 + d * (L * i / 5) for i in range(6)]

    def pr(i, u):
        return 0.036 + 0.004 * math.sin(u * math.pi), 0.015 + 0.003 * math.sin(u * math.pi)
    # ref = palm_n-sidan -> ry tjocklek, rx bredd
    loft(B, palm, pr, "Skin", n=12, up=palm_n)
    # Fingrar: lätt böjda inåt mot handflatan, olika längd.
    lens = [0.062, 0.070, 0.066, 0.052]
    for j in range(4):
        off = (j - 1.5) / 1.5 * 0.026
        base = w + d * (L - 0.004) + side_v * off
        ln = lens[j]
        pts = []
        for i in range(6):
            u = i / 5
            ang = u * 0.9                                  # krökning
            pts.append(base + d * (ln * math.sin(ang + 0.001) / (ang + 0.001) * u)
                       + palm_n * (ln * u * u * 0.45))
        loft(B, pts, lambda i, u: (0.0085 - 0.0015 * u, 0.0078 - 0.0015 * u), "Skin", n=8, up=palm_n)
    # Tumme: från handleden snett framåt-ut och in mot handflatan.
    tb = w + d * 0.018 + side_v * 0.03 + palm_n * 0.008
    tpts = smooth_path([tb, tb + d * 0.03 + side_v * 0.022 + palm_n * 0.01,
                        tb + d * 0.058 + side_v * 0.028 + palm_n * 0.024], 6)
    loft(B, tpts, lambda i, u: (0.0105 - 0.002 * u, 0.0095 - 0.002 * u), "Skin", n=8, up=palm_n)


# ------------------------------------------------------------------ huvud

def head_point(p):
    """Enhetssfär -> huvudform (lokala koord.: x höger, y fram, z upp)."""
    x, y, z = p
    if z < 0:
        k = -z
        x *= 1.0 - 0.40 * k ** 1.6                 # käken smalnar mot hakan
        if y < 0:
            y *= 1.0 - 0.55 * k                     # nacken under bakhuvudet
        else:
            y *= 1.0 - 0.12 * k
        if 0.15 < k < 0.7 and y > 0:
            x *= 1.0 + 0.05 * math.sin((k - 0.15) / 0.55 * math.pi)   # kinder
    if y > 0.55:
        y = 0.55 + (y - 0.55) * 0.65               # plattare ansikte
    return Vector((x * 0.082, y * 0.092 + 0.008, z * (0.091 if z > 0 else 0.102)))


HEAD_C = 0.094   # huvudets mitt längs huvudbenet från halsen


def head_to_rig(local):
    h, r, f, u = head_frame()
    return h + r * local.x + f * local.y + u * (local.z + HEAD_C)


def build_head():
    B = Builder("CharHead")
    bm = B.bm
    m = B.mi("Skin")
    seg, rings = 32, 22
    rows = []
    for j in range(1, rings):
        phi = math.pi * j / rings
        row = []
        for k in range(seg):
            th = 2 * math.pi * k / seg
            p = Vector((math.sin(phi) * math.cos(th), math.sin(phi) * math.sin(th), math.cos(phi)))
            row.append(bm.verts.new(head_to_rig(head_point(p))))
        rows.append(row)
    vt = bm.verts.new(head_to_rig(head_point(Vector((0, 0, 1)))))
    vb = bm.verts.new(head_to_rig(head_point(Vector((0, 0, -1)))))
    for k in range(seg):
        k2 = (k + 1) % seg
        bm.faces.new((vt, rows[0][k], rows[0][k2])).material_index = m
        bm.faces.new((vb, rows[-1][k2], rows[-1][k])).material_index = m
        for j in range(len(rows) - 1):
            bm.faces.new((rows[j][k], rows[j + 1][k], rows[j + 1][k2], rows[j][k2])).material_index = m
    # Öron.
    h, r, f, u = head_frame()
    for s in (-1, 1):
        c = head_to_rig(Vector((0.077 * s, -0.004, -0.012)))
        ellipsoid(B, c, (r, f, u), (0.012, 0.016, 0.026), "Skin", seg=10, rings=6)
    ob = B.finish()
    _BVH.clear()
    return ob


_BVH = {}


def surface(p, direction):
    """Punkten flyttad längs `direction` till huvudets (subdividerade) yta."""
    from mathutils.bvhtree import BVHTree
    if "head" not in _BVH:
        ob = bpy.data.objects["CharHead"]
        dg = bpy.context.evaluated_depsgraph_get()
        _BVH["head"] = BVHTree.FromObject(ob, dg)
    d = direction.normalized()
    hit = _BVH["head"].ray_cast(p + d * 0.2, -d)
    return hit[0] if hit[0] is not None else p


def build_face():
    """Ögon, ögonfransar, bryn, mun och rodnad som egna små delar ovanpå huvudet."""
    B = Builder("CharFace")
    h, r, f, u = head_frame()
    for s in (-1, 1):
        # Ögon: stora mörka, lodrätt ovala med glans; lite inåtvinklade mot ansiktets rundning.
        c = surface(head_to_rig(Vector((0.031 * s, 0.0, -0.012))), f)
        nrm = (f * 0.92 + r * 0.38 * s).normalized()
        ax = nrm.cross(u).normalized() * -s
        ax = (r * s - nrm * (r * s).dot(nrm)).normalized()
        ay = nrm.cross(ax).normalized() if s > 0 else ax.cross(nrm).normalized()
        if ay.dot(u) < 0:
            ay = -ay
        ellipsoid(B, c - nrm * 0.002, (ax, nrm, ay), (0.0135, 0.004, 0.0185), "EyeWhite", seg=14, rings=8)
        ellipsoid(B, c + nrm * 0.0012 + ay * -0.001, (ax, nrm, ay), (0.0105, 0.0038, 0.0158), "Eye", seg=14, rings=8)
        ellipsoid(B, c + nrm * 0.0032 + ax * -0.0035 * s + ay * 0.0065, (ax, nrm, ay), (0.0035, 0.0012, 0.0042), "EyeHi", seg=8, rings=5)
        ellipsoid(B, c + nrm * 0.0030 + ax * 0.004 * s + ay * -0.006, (ax, nrm, ay), (0.0016, 0.001, 0.0016), "EyeHi", seg=6, rings=4)
        # Övre ögonfranslinje: en båge över ögat, lite tjockare mot ytterkanten.
        lash = []
        for i in range(9):
            t = i / 8
            a = math.pi * (0.95 - 0.9 * t)
            q = c + ax * math.cos(a) * 0.0155 + ay * (math.sin(a) * 0.0195 + 0.0005) + nrm * 0.0035
            lash.append(q)
        loft(B, lash, lambda i, uu: (0.0016 + 0.0016 * (uu if s > 0 else 1 - uu), 0.0012), "Lash", n=6, up=nrm)
        # Bryn: tunna, lugna bågar högre upp.
        b0 = surface(head_to_rig(Vector((0.031 * s, 0.0, 0.022))), f)
        brow = [surface(b0 + ax * (x - 0.5) * 0.03 + ay * (0.004 * math.sin(x * math.pi)), nrm) + nrm * 0.0015
                for x in [i / 6 for i in range(7)]]
        loft(B, brow, lambda i, uu: (0.0018 * math.sin(0.15 + uu * 2.8), 0.0008), "HairDark", n=6, up=nrm)
        # Rodnad på kinderna.
        bc = surface(head_to_rig(Vector((0.040 * s, 0.0, -0.040))), (f * 0.9 + r * 0.42 * s).normalized())
        bn = (f * 0.88 + r * 0.47 * s).normalized()
        bx = (u.cross(bn)).normalized()
        ellipsoid(B, bc - bn * 0.0015, (bx, bn, u), (0.014, 0.0025, 0.007), "Blush", seg=12, rings=6)
    # Liten näsa.
    nose = surface(head_to_rig(Vector((0, 0.0, -0.038))), f)
    ellipsoid(B, nose - f * 0.003, (r, f, u), (0.0075, 0.0085, 0.011), "Skin", seg=10, rings=6)
    # Mun: liten mjuk båge.
    mc = surface(head_to_rig(Vector((0.0, 0.0, -0.068))), f)
    mouth = [surface(mc + r * (x - 0.5) * 0.022 + u * (-0.0025 * math.sin(x * math.pi)), f) + f * 0.0012
             for x in [i / 6 for i in range(7)]]
    loft(B, mouth, lambda i, uu: (0.0013 * math.sin(0.2 + uu * 2.7), 0.0008), "Mouth", n=6, up=f)
    return B.finish(subsurf=1)


# ------------------------------------------------------------------ hjälp: följa en yta

def bvh_of(name):
    from mathutils.bvhtree import BVHTree
    dg = bpy.context.evaluated_depsgraph_get()
    return BVHTree.FromObject(bpy.data.objects[name], dg)


def onto(bvh, p, n, push=0.0, reach=0.25):
    """Projicera p längs -n ner på ytan; returnera (punkt + ytnormal*push, ytnormal)."""
    hit, nrm, _, _ = bvh.ray_cast(p + n * reach, -n)
    if hit is None:
        hit, nrm, _, _ = bvh.find_nearest(p)
    if nrm.dot(n) < 0:
        nrm = -nrm
    return hit + nrm * push, nrm


def patch(B, bvh, center, n, ax, ay, w, h, thick, mname, nx=7, ny=7, gap=0.0008, bulge=0.0):
    """Tunn, mjukt rundad lapp som följer ytan (fickor, lock, remmar)."""
    bm = B.bm
    m = B.mi(mname)
    top, bot = [], []
    for j in range(ny):
        rt, rb = [], []
        for i in range(nx):
            x = (i / (nx - 1) - 0.5) * w
            y = (j / (ny - 1) - 0.5) * h
            q, qn = onto(bvh, center + ax * x + ay * y, n)
            b = 4 * (i / (nx - 1)) * (1 - i / (nx - 1)) * 4 * (j / (ny - 1)) * (1 - j / (ny - 1))
            rt.append(bm.verts.new(q + qn * (gap + thick + bulge * b)))
            rb.append(bm.verts.new(q + qn * gap))
        top.append(rt)
        bot.append(rb)
    for j in range(ny - 1):
        for i in range(nx - 1):
            bm.faces.new((top[j][i], top[j][i + 1], top[j + 1][i + 1], top[j + 1][i])).material_index = m
            bm.faces.new((bot[j][i], bot[j + 1][i], bot[j + 1][i + 1], bot[j][i + 1])).material_index = m
    ring = [(0, i) for i in range(nx)] + [(j, nx - 1) for j in range(1, ny)] + \
           [(ny - 1, i) for i in range(nx - 2, -1, -1)] + [(j, 0) for j in range(ny - 2, 0, -1)]
    for k in range(len(ring)):
        a, b = ring[k], ring[(k + 1) % len(ring)]
        bm.faces.new((bot[a[0]][a[1]], top[a[0]][a[1]], top[b[0]][b[1]], bot[b[0]][b[1]])).material_index = m
    return top


def seam(B, bvh, pts, n, mname, r=0.0018, push=0.0012):
    """En söm/kant: tunn tråd som följer ytan genom punkterna."""
    q = []
    for p in pts:
        hit, hn = onto(bvh, p, n)
        q.append(hit + hn * push)
    loft(B, q, lambda i, u: (r, r * 0.7), mname, n=6, up=n)


# ------------------------------------------------------------------ vindjacka

def spine_point(z):
    """Punkt på ryggraden (hips -> spine -> chest -> neck) på höjden z."""
    chain = [bone("hips")[0], bone("spine")[0], bone("chest")[0], bone("neck")[0], bone("neck")[1]]
    if z <= chain[0].z:
        return chain[0] + Vector((0, 0, z - chain[0].z))
    for a, b in zip(chain, chain[1:]):
        if a.z <= z <= b.z:
            return a.lerp(b, (z - a.z) / (b.z - a.z))
    return chain[-1] + Vector((0, 0, z - chain[-1].z))


TEE = [  # höjd, halvbredd, halvdjup
    (0.715, 0.160, 0.116), (0.75, 0.154, 0.110), (0.80, 0.144, 0.102), (0.86, 0.140, 0.098),
    (0.92, 0.148, 0.102), (0.98, 0.158, 0.106), (1.03, 0.164, 0.102), (1.075, 0.158, 0.092),
    (1.11, 0.120, 0.078), (1.14, 0.072, 0.060), (1.16, 0.058, 0.054)]

SHIRT = [  # öppen, lite för stor jeansskjorta som fladdrar
    (0.635, 0.205, 0.168), (0.68, 0.198, 0.158), (0.74, 0.188, 0.146), (0.80, 0.176, 0.133),
    (0.86, 0.170, 0.124), (0.92, 0.176, 0.128), (0.98, 0.184, 0.131), (1.03, 0.190, 0.127),
    (1.075, 0.182, 0.115), (1.11, 0.142, 0.096), (1.14, 0.090, 0.077)]


def _torso_pts(table, dy=0.008):
    return [spine_point(z) + Vector((0, dy, 0)) for z, _, _ in table]


def _chest(th, u):
    front = math.sin(th)
    f = 1.0
    if 0.35 < u < 0.75:
        f += 0.05 * max(front, 0) ** 2 * math.sin((u - 0.35) / 0.4 * math.pi)
    return f


def build_tee():
    """Mörkblå tröja under skjortan (syns i öppningen)."""
    B = Builder("CharTee")
    loft(B, _torso_pts(TEE), lambda i, u: (TEE[i][1], TEE[i][2]), "Tee", n=24, cap0=True, cap1=False,
         up=Vector((0, 1, 0)), shape=_chest)
    # Rund halsringning.
    base = spine_point(1.135) + Vector((0, 0.01, 0))
    ring = [base + Vector((0, 0, dz)) for dz in (-0.006, 0.0, 0.008)]
    loft(B, ring, lambda i, u: (0.07, 0.064), "Tee", n=20, cap0=False, cap1=False, up=Vector((0, 1, 0)))
    return B.finish()


def shirt_gap(u):
    """Skjortans öppning fram: bred nertill, smal vid kragen (halva vinkeln)."""
    g = 0.46 - 0.34 * u
    return (math.pi * 0.5 + g, math.pi * 2.5 - g)


def build_shirt():
    B = Builder("CharShirt")

    def wrinkle(th, u):
        f = _chest(th, u) + 0.018 * math.sin(th * 6 + u * 11) * (1 - u)
        # Fladdrar bakåt-ut nertill (vinden).
        f += 0.06 * (1 - u) ** 2 * max(0.0, -math.sin(th)) + 0.03 * (1 - u) ** 2
        return f
    loft(B, _torso_pts(SHIRT), lambda i, u: (SHIRT[i][1], SHIRT[i][2]), "Denim", n=30,
         up=Vector((0, 1, 0)), shape=wrinkle, arc=shirt_gap)
    # Ärmar: pösiga, uppkavlade till strax nedanför armbågen.
    for side in "LR":
        sh, el = bone("upper_arm." + side)
        _, wr = bone("forearm." + side)
        inward = Vector((-sh.x, 0, 0)).normalized() * 0.06
        end = el + (wr - el) * 0.22
        apts = smooth_path([sh + inward + Vector((0, 0, -0.005)), sh, sh.lerp(el, 0.5), el, end], 10)
        R = [0.072, 0.069, 0.066, 0.063, 0.061, 0.060, 0.060, 0.061, 0.062, 0.063]

        def wr_(th, u):
            return 1.0 + 0.05 * math.sin(th * 3 + u * 22) * math.sin(u * math.pi) + 0.025 * math.sin(u * 37)
        loft(B, apts, lambda i, u, R=R: (R[i], R[i]), "Denim", n=16, cap0=True, cap1=False, up=Vector((0, 0, 1)), shape=wr_)
        # Uppkavlad mudd: tjock rulle med lite ojämn kant.
        d = (wr - el).normalized()
        roll = [end - d * 0.045, end - d * 0.02, end + d * 0.004]
        loft(B, roll, lambda i, u: ((0.070, 0.074, 0.068)[i], (0.070, 0.074, 0.068)[i]), "Denim", n=16,
             cap0=False, cap1=False, up=Vector((0, 0, 1)), shape=lambda th, u: 1.0 + 0.03 * math.sin(th * 4 + 1.3))
    ob = B.finish(solidify=0.005)

    bvh = bvh_of("CharShirt")
    D = Builder("CharShirtDetail")
    # Skjortkrage: ligger nedvikt runt halsen, spetsar ner mot bröstet.
    base = spine_point(1.125) + Vector((0, 0.006, 0))
    rows = []
    for (rad, dz, out) in ((0.074, 0.0, 0.0), (0.078, 0.028, 0.004), (0.092, 0.012, 0.026), (0.104, -0.014, 0.04)):
        row = []
        n = 22
        for k in range(n):
            a0, a1 = math.pi * 0.5 + 0.2, math.pi * 2.5 - 0.2
            th = a0 + (a1 - a0) * k / (n - 1)
            front = max(math.sin(th), 0.0)
            # Kragspetsarna pekar ner fram.
            z = dz - 0.05 * front ** 3 * (1 if out > 0 else 0.3)
            row.append(base + Vector((math.cos(th) * (rad + out * 0.3), math.sin(th) * (rad * 0.9 + out * 0.3), z)))
        rows.append(row)
    bm = D.bm
    mi = D.mi("Denim")
    vs = [[bm.verts.new(p) for p in row] for row in rows]
    for j in range(len(rows) - 1):
        for k in range(len(rows[0]) - 1):
            bm.faces.new((vs[j][k], vs[j][k + 1], vs[j + 1][k + 1], vs[j + 1][k])).material_index = mi
    # Knappslå längs öppningen + knappar på ena sidan, stickningar.
    for sgn in (-1, 1):
        edge, dirs = [], []
        for z in [0.65 + i * 0.035 for i in range(14)]:
            u = (z - 0.635) / (1.14 - 0.635)
            a = math.pi * 0.5 - sgn * (0.46 - 0.34 * u) - sgn * 0.17
            c = spine_point(z) + Vector((0, 0.008, 0))
            dv = Vector((math.cos(a), math.sin(a), 0))
            hit, hn = onto(bvh, c, dv, reach=0.4)
            edge.append(hit + hn * 0.0055)
            dirs.append(dv)
        loft(D, edge, lambda i, u: (0.0011, 0.0008), "Thread", n=6, up=Vector((0, 1, 0)))
        if sgn < 0:
            for i in range(1, 13, 2):
                hit, hn = edge[i], dirs[i]
                ax = Vector((1, 0, 0))
                ellipsoid(D, hit + hn * 0.006, (ax, hn, hn.cross(ax).normalized()), (0.0055, 0.0022, 0.0055), "Button", seg=10, rings=5)
        # Bröstfickor med lock och knapp.
        # Mitt på framstycket (utanför den öppna glipan), projicerat radiellt.
        pa = math.pi * 0.5 - sgn * 0.62
        pc, nrm = onto(bvh, spine_point(0.99), Vector((math.cos(pa), math.sin(pa), 0.0)), reach=0.4)
        pc = pc + nrm * 0.2
        ax = (Vector((1, 0, 0)) - nrm * nrm.x).normalized()
        ay = nrm.cross(ax).normalized()
        if ay.z < 0:
            ay = -ay
        patch(D, bvh, pc - nrm * 0.2, nrm, ax, ay, 0.068, 0.072, 0.003, "Denim", bulge=0.004)
        flap = patch(D, bvh, pc - nrm * 0.2 + ay * 0.03, nrm, ax, ay, 0.074, 0.03, 0.004, "DenimDark")
        hit, hn = onto(bvh, pc - nrm * 0.2 + ay * 0.02, nrm)
        ellipsoid(D, hit + hn * 0.011, (ax, hn, ay), (0.005, 0.002, 0.005), "Button", seg=10, rings=5)
        # Ok över axlarna och sidsömmar.
        side = []
        for z in [0.66 + i * 0.035 for i in range(9)]:
            hit, hn = onto(bvh, spine_point(z), Vector((sgn, -0.15, 0)).normalized(), reach=0.4)
            side.append(hit + hn * 0.0012)
        loft(D, side, lambda i, u: (0.0012, 0.0009), "Thread", n=6, up=Vector((sgn, 0, 0)))
        # Flik med knapp som håller den uppkavlade ärmen.
        sh, el = bone("upper_arm." + ("L" if sgn < 0 else "R"))
        _, wr = bone("forearm." + ("L" if sgn < 0 else "R"))
        d = (el - sh).normalized()
        outv = Vector((0, -0.3, 1.0))
        outv = (outv - d * outv.dot(d)).normalized()
        tc = el - d * 0.03
        tax = d
        tay = outv.cross(d).normalized()
        patch(D, bvh, tc, outv, tax, tay, 0.07, 0.022, 0.003, "DenimDark")
        hit, hn = onto(bvh, tc + tax * 0.025, outv)
        ellipsoid(D, hit + hn * 0.007, (tax, hn, tay), (0.0045, 0.002, 0.0045), "Button", seg=8, rings=4)
    # Ok-söm bak tvärs över ryggen.
    back = [Vector((x, -0.3, 1.04)) for x in [(-0.16 + 0.04 * i) for i in range(9)]]
    seam(D, bvh, back, Vector((0, -1, 0)), "Thread", r=0.0012)
    D.finish()
    return ob


SHORTS = [  # höjd, halvbredd, halvdjup
    (0.81, 0.140, 0.100), (0.78, 0.151, 0.108), (0.74, 0.164, 0.118), (0.70, 0.167, 0.122), (0.665, 0.150, 0.112)]


def build_shorts():
    B = Builder("CharShorts")
    loft(B, [spine_point(z) for z, _, _ in SHORTS], lambda i, u: (SHORTS[i][1], SHORTS[i][2]), "Shorts", n=24,
         cap0=False, cap1=True, up=Vector((0, 1, 0)))
    hems = {}
    for side in "LR":
        lp = leg_path(side)
        pts = lp[0:5]

        def r(i, u):
            base = leg_radius(i, 0)[0]
            return base + 0.02 + 0.014 * u, base * 0.95 + 0.02 + 0.014 * u

        def creases(th, u):
            return 1.0 + 0.03 * math.sin(th * 5 + u * 7) * u
        loft(B, pts, r, "Shorts", n=18, cap0=False, cap1=False, up=Vector((0, 1, 0)), shape=creases)
        hems[side] = (pts, r)
        # Uppvikt, ljusare kant.
        d = (pts[-1] - pts[-2]).normalized()
        cuff = [pts[-1] - d * 0.03, pts[-1] - d * 0.012, pts[-1] + d * 0.006]
        rr = r(4, 1.0)[0]
        loft(B, cuff, lambda i, u, rr=rr: ((rr + 0.008, rr + 0.012, rr + 0.006)[i],) * 2, "ShortsLight", n=18,
             cap0=False, cap1=False, up=Vector((0, 1, 0)))
    ob = B.finish(solidify=0.004)

    bvh = bvh_of("CharShorts")
    D = Builder("CharShortsDetail")
    # Fransar under de uppvikta kanterna.
    for side in "LR":
        pts, r = hems[side]
        d = (pts[-1] - pts[-2]).normalized()
        fr = frames(pts, Vector((0, 1, 0)))[-1]
        _, x, y = fr
        rr = r(4, 1.0)[0] + 0.008
        for k in range(26):
            th = 2 * math.pi * k / 26 + 0.1 * math.sin(k * 3.1)
            base = pts[-1] + d * 0.005 + (x * math.cos(th) + y * math.sin(th)) * rr
            ln = 0.010 + 0.008 * abs(math.sin(k * 2.7))
            loft(D, [base, base + d * ln * 0.5, base + d * ln], lambda i, u: (0.0028 * (1 - u) + 0.0004, 0.0012),
                 "ShortsLight", n=4, cap0=False, up=x * math.cos(th) + y * math.sin(th))
    # Bakfickor med orange stickning, sidsömmar och mittsöm.
    for sgn in (-1, 1):
        c = spine_point(0.74) + Vector((0.075 * sgn, -0.3, 0.0))
        nrm = Vector((0.3 * sgn, -1.0, -0.15)).normalized()
        ax = (Vector((1, 0, 0)) - nrm * nrm.x).normalized()
        ay = nrm.cross(ax).normalized()
        if ay.z < 0:
            ay = -ay
        patch(D, bvh, c, nrm, ax, ay, 0.085, 0.09, 0.0025, "Shorts", bulge=0.003)
        outline = []
        for t in [i / 20 for i in range(21)]:
            a = t * 2 * math.pi
            outline.append(c + ax * 0.045 * max(-1, min(1, 1.3 * math.cos(a))) + ay * 0.047 * max(-1, min(1, 1.3 * math.sin(a))) * (1 if math.sin(a) > 0 else 0.85))
        seam(D, bvh, outline, nrm, "Thread", r=0.001, push=0.0045)
        side_line = []
        for z in [0.67 + i * 0.02 for i in range(7)]:
            hit, hn = onto(bvh, spine_point(z), Vector((sgn, 0, 0)), reach=0.4)
            side_line.append(hit + hn * 0.0012)
        loft(D, side_line, lambda i, u: (0.001, 0.0008), "Thread", n=6, up=Vector((sgn, 0, 0)))
    for n in (Vector((0, 1, 0)), Vector((0, -1, 0))):
        mid = []
        for z in [0.67 + i * 0.02 for i in range(7)]:
            hit, hn = onto(bvh, spine_point(z), n, reach=0.4)
            mid.append(hit + hn * 0.0012)
        loft(D, mid, lambda i, u: (0.001, 0.0008), "Thread", n=6, up=n)
    D.finish()
    return ob


def build_socks():
    B = Builder("CharSocks")
    for side in "LR":
        pts = leg_path(side)
        _, ankle = bone("shin." + side)
        fh, ft = bone("foot." + side)
        sp = pts[9:14] + [ankle + (ankle - pts[12]).normalized() * 0.03]

        def r(i, u, sp=sp):
            idx = 9 + i
            base = leg_radius(min(idx, 13), 0)[0]
            return base + 0.0045, base * 0.95 + 0.0045

        def rib(th, u):
            # Hasande, hopskrynklade strumpor: veck runt om och lite ojämnt.
            scrunch = 0.07 * max(0.0, math.sin(u * 30 + th * 0.8)) ** 2 * (0.4 + u)
            return 1.0 + 0.03 + scrunch + (0.03 * math.cos(th * 18) if u < 0.15 else 0.0)
        loft(B, sp, r, "Sock", n=24, cap0=False, cap1=True, up=Vector((0, 1, 0)), shape=rib)
    return B.finish()


def shoe_frame(side):
    a, t = bone("foot." + side)
    f = Vector((t.x - a.x, t.y - a.y, 0)).normalized()
    up = Vector((0, 0, 1))
    r = f.cross(up).normalized()
    heel = Vector((a.x, a.y, 0.0)) - f * 0.065
    return heel, r, f, up


SHOE_L = 0.245


def foot_width(x):
    """Halvbredd längs skon (x 0 = häl, 1 = tå)."""
    return 0.034 + 0.014 * math.sin(min(x / 0.68, 1.0) * math.pi * 0.5) - 0.032 * max(0.0, (x - 0.8) / 0.2) ** 2.2


def build_shoes():
    B = Builder("CharShoes")
    for side in "LR":
        heel, r, f, up = shoe_frame(side)
        P = lambda x, y, z: heel + f * (x * SHOE_L) + r * y + up * z
        # Sula: extruderad fotsula med tåspring (tån lyfter lite) och mörk rand.
        n = 28
        outline = []
        for k in range(n):
            a = 2 * math.pi * k / n
            x = 0.5 - 0.5 * math.cos(a)
            y = foot_width(x) * math.sin(a) * 1.04 + 0.0001
            outline.append((x, y))
        bm = B.bm
        layers = []
        for z, mname in ((0.0, "SoleDark"), (0.005, "Sole"), (0.020, "Shoe"), (0.024, "Sole"), (0.034, "Sole")):
            row = []
            for x, y in outline:
                spring = 0.016 * max(0.0, (x - 0.78) / 0.22) ** 2
                row.append(bm.verts.new(P(x, y, z + spring)))
            layers.append((row, mname))
        for (r0, m0), (r1, _) in zip(layers, layers[1:]):
            mi = B.mi(m0)
            for k in range(n):
                k2 = (k + 1) % n
                bm.faces.new((r0[k], r0[k2], r1[k2], r1[k])).material_index = mi
        mi = B.mi("Sole")
        bot = layers[0][0]
        topr = layers[-1][0]
        bm.faces.new(list(reversed(bot))).material_index = mi
        bm.faces.new(topr).material_index = mi
        # Ovandel: valv från häl till tå, sitter på sulan.
        xs = [0.0, 0.03, 0.1, 0.2, 0.32, 0.45, 0.58, 0.7, 0.8, 0.88, 0.94, 0.985]
        H = [0.075, 0.088, 0.094, 0.095, 0.090, 0.080, 0.066, 0.052, 0.042, 0.035, 0.026, 0.012]
        pts = [P(x, 0, 0.032 + 0.016 * max(0.0, (x - 0.78) / 0.22) ** 2) for x in xs]

        def ur(i, u):
            return foot_width(xs[i]) * 1.0 + 0.001, H[i]

        def half(th, u):
            # Platt undersida (sitter på sulan), rund ovansida.
            return 1.0 - 0.78 * max(0.0, -math.sin(th)) ** 1.3
        loft(B, pts, ur, "Shoe", n=20, cap0=True, cap1=True, up=up, shape=half)
        ob_pts = pts
        # Krage runt ankeln (vadderad), ljus.
        cpts = [P(0.06 + 0.03 * math.cos(a), 0.0 + 0.0 * a, 0.0) for a in (0,)]

        # Tunga.
        tongue = smooth_path([P(0.40, 0, 0.098), P(0.36, 0, 0.14), P(0.33, 0, 0.175)], 5)
        loft(B, tongue, lambda i, u: (0.022, 0.006), "ShoeLight", n=8, up=-f)
        # Tåhätta och hälförstärkning (ljusa), retroränder på sidan.
        ellipsoid(B, P(0.9, 0, 0.03), (r, f, up), (0.040, 0.034, 0.022), "ShoeLight", seg=14, rings=7)
        ellipsoid(B, P(0.035, 0, 0.055), (r, f, up), (0.036, 0.03, 0.036), "ShoeLight", seg=14, rings=7)
        # Högt skaft runt ankeln (canvas) med vadderad ljus kant upptill.
        ac = P(0.2, 0, 0.0)
        shaft = [ac + up * z for z in (0.03, 0.07, 0.11, 0.145, 0.158)]
        loft(B, shaft, lambda i, u: ((0.046, 0.045, 0.043, 0.042, 0.043)[i], (0.052, 0.050, 0.047, 0.045, 0.046)[i]),
             "Shoe", n=18, cap0=False, cap1=False, up=f, shape=lambda th, u: 1.0 + 0.02 * math.sin(th * 3 + u * 9))
        rim = [ac + up * 0.152, ac + up * 0.16, ac + up * 0.166]
        loft(B, rim, lambda i, u: (0.046, 0.049), "ShoeLight", n=18, cap0=False, cap1=False, up=f)
        # Gummirand runt hela sulan (ljus) – klassisk canvassko.
        # Snörning uppför skaftet.
        for i in range(4):
            z0 = 0.07 + i * 0.024
            w = 0.022
            fc = ac + f * 0.05 + up * z0
            for sgn in (-1, 1):
                ellipsoid(B, fc + r * sgn * w, (r, f, up), (0.004, 0.0025, 0.004), "SoleDark", seg=8, rings=4)
            a = fc - r * w + f * 0.004
            b = fc + r * w + up * 0.024 + f * 0.004
            c = fc + r * w + f * 0.004
            d = fc - r * w + up * 0.024 + f * 0.004
            for pp, qq in ((a, b), (c, d)):
                loft(B, [pp, (pp + qq) * 0.5 + f * 0.004, qq], lambda i, u: (0.002, 0.002), "Lace", n=6, up=f)
        # Snören: korsade över vristen + öljetter.
        for i in range(3):
            x0 = 0.40 + i * 0.065
            z0 = 0.022 + 0.082 - 0.035 * max(0.0, (x0 - 0.45)) / 0.3
            w = foot_width(x0) * 0.55
            for sgn in (-1, 1):
                ellipsoid(B, P(x0, sgn * w, z0 - 0.004), (r, f, up), (0.0045, 0.0045, 0.002), "SoleDark", seg=8, rings=4)
            a = P(x0, -w, z0 + 0.002)
            b = P(x0 + 0.032, w, z0 + 0.004 - 0.017 * 0.032 / 0.3 * 10)
            c = P(x0, w, z0 + 0.002)
            d = P(x0 + 0.032, -w, z0 + 0.004 - 0.017 * 0.032 / 0.3 * 10)
            for p, q in ((a, b), (c, d)):
                mid = (p + q) * 0.5 + up * 0.004
                loft(B, smooth_path([p, mid, q], 5), lambda i, u: (0.0022, 0.0022), "Lace", n=6, up=up)
        # Rosett.
        bx = ac + f * 0.058 + up * 0.165
        for sgn in (-1, 1):
            loop = smooth_path([bx, bx + r * sgn * 0.02 + up * 0.006 + f * 0.006, bx + r * sgn * 0.024 - f * 0.01, bx], 8)
            loft(B, loop, lambda i, u: (0.0022, 0.0022), "Lace", n=6, up=up)
            loft(B, [bx, bx + r * sgn * 0.01 - f * 0.012 - up * 0.02, bx + r * sgn * 0.016 - f * 0.01 - up * 0.04], lambda i, u: (0.002, 0.002), "Lace", n=6, up=f)
        # Hälflik.
        tab = [P(0.03, 0, 0.12), P(0.022, 0, 0.15), P(0.028, 0, 0.175)]
        loft(B, tab, lambda i, u: (0.012, 0.0035), "Shoe", n=8, up=-f)
    return B.finish()


# ------------------------------------------------------------------ keps och hår

def _unit(th, z):
    r = math.sqrt(max(0.0, 1 - z * z))
    return Vector((r * math.cos(th), r * math.sin(th), z))


def rim_z(y):
    """Kepsens nederkant (lokal enhetssfär): högre i pannan, lägre i nacken."""
    return 0.12 + 0.2 * y


def rim_dir(th):
    z = 0.1
    for _ in range(8):
        y = math.sqrt(max(0.0, 1 - z * z)) * math.sin(th)
        z = rim_z(y)
    return _unit(th, z)


CAP_SCALE = 1.1


def cap_point(d, scale=CAP_SCALE):
    return head_to_rig(head_point(d.normalized()) * scale)


def build_cap():
    B = Builder("CharCap")
    bm = B.bm
    mi = B.mi("Cap")
    seg, rows = 36, 9
    top = Vector((0, -0.08, 1)).normalized()
    grid = []
    for j in range(rows + 1):
        v = j / rows
        row = []
        for k in range(seg):
            th = 2 * math.pi * k / seg
            d = top.slerp(rim_dir(th), v) if v > 0 else top
            # Kepsen pöser lite över bakhuvudet.
            row.append(cap_point(d, CAP_SCALE + 0.02 * math.sin(v * math.pi)))
        grid.append(row)
    verts = [[bm.verts.new(p) for p in row] for row in grid]
    for j in range(rows):
        for k in range(seg):
            th = 2 * math.pi * (k + 0.5) / seg
            # Öppning bak (justeringsremmen) där hästsvansen sticker ut.
            back = abs(th - math.pi * 1.5) < 0.42 and j >= rows - 4
            if back:
                continue
            k2 = (k + 1) % seg
            bm.faces.new((verts[j][k], verts[j][k2], verts[j + 1][k2], verts[j + 1][k])).material_index = mi
    B.weight([v for row in verts for v in row], "head", 1.0)
    # Rem tvärs under öppningen.
    a = cap_point(rim_dir(math.pi * 1.5 - 0.45))
    b = cap_point(rim_dir(math.pi * 1.5 + 0.45))
    mid = cap_point(rim_dir(math.pi * 1.5), CAP_SCALE + 0.015)
    strap = smooth_path([a, mid, b], 9)
    n0 = len(bm.verts)
    loft(B, strap, lambda i, u: (0.009, 0.0025), "CapDark", n=8, up=Vector((0, -1, 0)))
    # Knapp på toppen och sömmar mellan panelerna.
    ellipsoid(B, cap_point(top, CAP_SCALE + 0.03), (Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))), (0.011, 0.011, 0.006), "Cap", seg=10, rings=5)
    for p in range(6):
        th = 2 * math.pi * p / 6 + math.pi / 6
        line = [cap_point(top.slerp(rim_dir(th), v), CAP_SCALE + 0.02 * math.sin(v * math.pi) + 0.055) for v in [i / 8 for i in range(9)]]
        if abs(th - math.pi * 1.5) < 0.5:
            line = line[:5]
        pass   # panelsömmarna målas i texturen
    # Skärm fram: böjd nedåt på sidorna.
    h, r, f, u = head_frame()
    brim = []
    ths = [math.pi * 0.5 + (i / 10 - 0.5) * 1.9 for i in range(11)]
    for j, out in enumerate((0.0, 0.025, 0.045, 0.062)):
        row = []
        for th in ths:
            p = cap_point(rim_dir(th), CAP_SCALE + 0.005)
            side = (th - math.pi * 0.5) / 0.95
            radial = Vector((math.cos(th), math.sin(th), 0))
            dirv = (r * radial.x + f * radial.y).normalized()
            row.append(p + dirv * out + f * out * 0.35 - u * (out * 0.3 + 0.03 * side * side * out / 0.062))
        brim.append(row)
    bv = [[bm.verts.new(p) for p in row] for row in brim]
    mb = B.mi("Cap")
    for j in range(len(brim) - 1):
        for k in range(len(ths) - 1):
            bm.faces.new((bv[j][k], bv[j + 1][k], bv[j + 1][k + 1], bv[j][k + 1])).material_index = mb
    for v in bm.verts:
        v[B.deform][B.groups.index("head")] = 1.0
    return B.finish(solidify=0.005)


# Hårets slingor som rör sig i vinden: kedjor med två ben vardera (skapas i add_hair_bones).
HAIR_CHAINS = {"hair.L": math.pi * 1.05, "hair.BL": math.pi * 1.32, "hair.BR": math.pi * 1.68,
               "hair.R": math.pi * 1.95, "hair.tail": None}


def _chain_for(th):
    best, bd = None, 9.0
    for name, a in HAIR_CHAINS.items():
        if a is None:
            continue
        d = abs(math.atan2(math.sin(th - a), math.cos(th - a)))
        if d < bd:
            best, bd = name, d
    return best


def tuft(B, pts, width, thick, chain, mname="Hair", twist_up=None):
    """En hårslinga: platt, avsmalnande loft. Vikter: huvud vid roten, kedjans ben längre ut."""
    n0 = len(B.bm.verts)
    up = twist_up or Vector((0, 0, 1))
    loft(B, pts, lambda i, u: (width * (1 - u) ** 0.55 + 0.003, thick * (1 - u * 0.6) + 0.0015), mname, n=8,
         cap0=True, cap1=True, up=up)
    B.bm.verts.ensure_lookup_table()
    new = [B.bm.verts[i] for i in range(n0, len(B.bm.verts))]
    root = pts[0]
    L = sum(((a - b).length for a, b in zip(pts, pts[1:])), 0.0)
    for v in new:
        t = min(1.0, (v.co - root).length / max(L, 1e-4))
        if chain:
            # Mjuka övergångar längs slingan: huvud → led 1 → led 2 → led 3 (topparna).
            ws = [max(0.0, 1 - t / 0.3)]
            for k, c in enumerate((0.3, 0.6, 0.9)):
                w = max(0.0, 1 - abs(t - c) / 0.3)
                if k == 2 and t > c:
                    w = 1.0
                ws.append(w)
            tot = sum(ws) + 1e-6
            B.weight([v], "head", ws[0] / tot)
            for k in range(3):
                B.weight([v], "%s.%d" % (chain, k + 1), ws[k + 1] / tot)
        else:
            B.weight([v], "head", 1.0)


def build_hair():
    B = Builder("CharHair")
    h, r, f, u = head_frame()
    import random
    rnd = random.Random(7)
    # Hårbotten under kepsen (syns i öppningen bak och under kanten).
    n0 = len(B.bm.verts)
    ellipsoid(B, head_to_rig(Vector((0, -0.006, -0.004))), (r, f, u), (0.086, 0.094, 0.092), "Hair", seg=24, rings=12)
    B.bm.verts.ensure_lookup_table()
    B.weight([B.bm.verts[i] for i in range(n0, len(B.bm.verts))], "head", 1.0)
    # Fluffiga slingor under kepskanten, runt sidorna och bak, ut mot axlarna.
    for layer, (count, length, flare, thick) in enumerate(((20, 0.125, 0.07, 0.016), (16, 0.10, 0.05, 0.018), (12, 0.075, 0.04, 0.02))):
        for i in range(count):
            th = math.pi * (0.78 + 1.44 * (i + rnd.uniform(-0.3, 0.3)) / (count - 1))
            d = rim_dir(th)
            root = cap_point(d, 1.04 - layer * 0.025) - u * (0.006 + layer * 0.004)
            radial = (r * math.cos(th) + f * math.sin(th)).normalized()
            L = length * rnd.uniform(0.85, 1.15) * (0.75 if math.sin(th) > -0.2 else 1.0)
            fl = flare * rnd.uniform(0.7, 1.3)
            side = (r * -math.sin(th) + f * math.cos(th)).normalized()
            curl = rnd.uniform(-0.02, 0.02)
            pts = []
            for k in range(7):
                t = k / 6
                # Fluffigt: puffar ut, spetsen viker utåt.
                pts.append(root + radial * (0.01 + fl * math.sin(t * math.pi * 0.6) + 0.025 * t ** 3) - u * (L * t ** 1.1) + side * curl * t * t)
            chain = _chain_for(th) if layer == 0 else (_chain_for(th) if rnd.random() < 0.5 else None)
            tuft(B, pts, rnd.uniform(0.03, 0.04), thick, chain, "Hair" if rnd.random() > 0.15 else "HairDark", twist_up=radial)
    # Lugg under skärmen och slingor framför öronen.
    for i in range(7):
        x = (i / 6 - 0.5) * 0.11
        root = head_to_rig(Vector((x, 0.07, 0.03)))
        tip = root - u * 0.045 + f * 0.012 + r * x * 0.25
        pts = smooth_path([root, root * 0.5 + tip * 0.5 + f * 0.012, tip], 5)
        tuft(B, pts, 0.016, 0.006, None, twist_up=f)
    for sgn in (-1, 1):
        root = head_to_rig(Vector((0.07 * sgn, 0.035, 0.0)))
        pts = smooth_path([root, root - u * 0.05 + r * sgn * 0.012, root - u * 0.1 + r * sgn * 0.02 + f * 0.01], 6)
        tuft(B, pts, 0.016, 0.007, None, twist_up=r * sgn)
    # Hästsvans genom kepsens öppning: en kort, spretig tofs.
    pr = cap_point(rim_dir(math.pi * 1.5), CAP_SCALE * 0.98) + u * 0.035
    back = -f
    for i in range(9):
        a = (i / 8 - 0.5) * 1.6
        dirv = (back * 1.0 + u * (-0.6 + 0.35 * math.cos(a * 2)) + r * math.sin(a) * 0.7).normalized()
        pts = [pr + back * 0.005, pr + dirv * 0.04, pr + dirv * 0.075 - u * 0.015, pr + dirv * 0.1 - u * 0.04]
        tuft(B, smooth_path(pts, 6), 0.02, 0.01, "hair.tail", twist_up=u)
    # Hårsnodd.
    n0 = len(B.bm.verts)
    ring = [pr + back * 0.012 + (r * math.cos(a) + u * math.sin(a)) * 0.016 for a in [i / 10 * 2 * math.pi for i in range(11)]]
    loft(B, ring, lambda i, uu: (0.004, 0.004), "CapDark", n=6, up=back)
    B.bm.verts.ensure_lookup_table()
    B.weight([B.bm.verts[i] for i in range(n0, len(B.bm.verts))], "head", 1.0)
    return B.finish(subsurf=1)


# ------------------------------------------------------------------ ryggsäck

def _boxy(p):
    return Vector([math.copysign(abs(c) ** 0.42, c) for c in p])


def rbox(B, center, axes, half, mname, seg=16, rings=10):
    return ellipsoid(B, center, axes, half, mname, seg=seg, rings=rings, deform=_boxy)


def ribbon(B, pts, nrms, w, thk, mname):
    """Platt band (rem) som följer en yta: tvärsnitt w x thk, orienterat efter ytnormalerna."""
    bm = B.bm
    mi = B.mi(mname)
    rings = []
    for i, (p, n) in enumerate(zip(pts, nrms)):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        sd = t.cross(n).normalized()
        nn = sd.cross(t).normalized()
        if nn.dot(n) < 0:
            nn = -nn
        rings.append([bm.verts.new(p + sd * a * w * 0.5 + nn * b * thk * 0.5)
                      for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    for i in range(len(rings) - 1):
        for k in range(4):
            a, b = rings[i][k], rings[i][(k + 1) % 4]
            c, d = rings[i + 1][(k + 1) % 4], rings[i + 1][k]
            bm.faces.new((a, b, c, d)).material_index = mi
    bm.faces.new(list(reversed(rings[0]))).material_index = mi
    bm.faces.new(rings[-1]).material_index = mi
    return rings


def build_pack():
    B = Builder("CharPack")
    bvh = bvh_of("CharShirt")
    X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
    # Lutar med ryggen (följer överkroppens lutning framåt).
    c0, c1 = spine_point(0.80), spine_point(1.10)
    up = (c1 - c0).normalized()
    fwd = (Y - up * Y.dot(up)).normalized()
    ax = (X, fwd, up)
    zc = 0.95
    back_hit, _ = onto(bvh, spine_point(zc), -fwd, reach=0.5)
    W, D, H = 0.155, 0.074, 0.165
    c = back_hit - fwd * (D + 0.004) + up * 0.0
    P = lambda x, y, z: c + X * x + fwd * y + up * z

    def mark(n0, group):
        B.bm.verts.ensure_lookup_table()
        B.weight([B.bm.verts[i] for i in range(n0, len(B.bm.verts))], group, 1.0)

    n0 = len(B.bm.verts)
    # Huvudfack: rundad canvaslåda, lite påsig nertill.
    ellipsoid(B, P(0, 0, 0), ax, (W, D, H), "Pack", seg=20, rings=12,
              deform=lambda p: _boxy(p) * (1.0 + 0.06 * max(0.0, -p.z) * (1 if abs(p.y) < 0.9 else 0)))
    # Lock: kudde upptill som viker ner över framsidan (bort från ryggen = -fwd).
    rbox(B, P(0, -0.004, H - 0.01), ax, (W + 0.008, D + 0.01, 0.045), "Pack")
    lid = [P(x, -D - 0.012, H - 0.02) for x in (0,)]
    rbox(B, P(0, -D - 0.006, H - 0.07), ax, (W - 0.01, 0.014, 0.07), "PackDark")
    # Två remmar med spännen över locket.
    for sx in (-0.075, 0.075):
        strap = [P(sx, -D - 0.022 + 0.01 * math.sin(t * math.pi) * 0, H + 0.03 - t * 0.2) for t in [i / 8 for i in range(9)]]
        strap = [p - fwd * 0.004 * math.sin(i / 8 * math.pi) for i, p in enumerate(strap)]
        ribbon(B, strap, [-fwd] * len(strap), 0.024, 0.006, "Strap")
        rbox(B, P(sx, -D - 0.03, H - 0.135), ax, (0.017, 0.006, 0.012), "Buckle", seg=10, rings=6)
        rbox(B, P(sx, -D - 0.034, H - 0.135), ax, (0.009, 0.003, 0.006), "Strap", seg=8, rings=5)
    # Framficka med lock, rem och spänne.
    rbox(B, P(0, -D - 0.022, -0.075), ax, (0.105, 0.03, 0.075), "Pack")
    rbox(B, P(0, -D - 0.045, -0.025), ax, (0.108, 0.012, 0.035), "PackDark")
    ribbon(B, [P(0, -D - 0.055, -0.02 - 0.012 * t) for t in range(6)], [-fwd] * 6, 0.02, 0.005, "Strap")
    rbox(B, P(0, -D - 0.06, -0.08), ax, (0.014, 0.005, 0.011), "Buckle", seg=10, rings=6)
    # Sidfickor.
    for sgn in (-1, 1):
        rbox(B, P(sgn * (W + 0.012), -0.005, -0.08), ax, (0.022, 0.052, 0.075), "PackDark")
        ribbon(B, [P(sgn * (W + 0.036), -0.055 + 0.11 * t / 5, -0.03) for t in range(6)], [X * sgn] * 6, 0.014, 0.004, "Strap")
    # Bärhandtag upptill.
    handle = smooth_path([P(-0.035, 0.02, H + 0.03), P(0, 0.03, H + 0.065), P(0.035, 0.02, H + 0.03)], 8)
    ribbon(B, handle, [fwd] * len(handle), 0.018, 0.006, "Strap")
    mark(n0, "chest")

    # Axelremmar: från säckens överkant, över axlarna, ner över bröstet, under armen och
    # tillbaka till säckens nederkant. Följer skjortans yta.
    n1 = len(B.bm.verts)
    for sgn in (-1, 1):
        ctrl = [P(sgn * 0.075, D * 0.4, H - 0.02)]
        pts, nrms = [], []
        z_sh = 1.12
        for t in [i / 30 for i in range(31)]:
            # 0..0.35 över axeln (bakifrån framåt), 0.35..0.7 ner över bröstet, 0.7..1 under armen bak.
            if t < 0.35:
                k = t / 0.35
                ang = -math.pi * 0.5 + k * math.pi      # bak -> upp -> fram
                q = Vector((sgn * 0.095, spine_point(z_sh).y + math.sin(ang) * 0.12, z_sh - 0.05 + math.cos(ang) * 0.08))
                origin = Vector((q.x, spine_point(z_sh).y, z_sh - 0.04))
                dirv = (q - origin).normalized()
            elif t < 0.7:
                k = (t - 0.35) / 0.35
                z = 1.05 - 0.17 * k
                a = math.pi * 0.5 - sgn * (0.62 + 0.55 * k)
                dirv = Vector((math.cos(a), math.sin(a), 0))
                origin = spine_point(z)
            else:
                k = (t - 0.7) / 0.3
                z = 0.88 - 0.06 * k
                a = math.pi * 0.5 - sgn * (1.17 + 1.2 * k)
                dirv = Vector((math.cos(a), math.sin(a), 0))
                origin = spine_point(z)
            hit, hn = onto(bvh, origin, dirv, reach=0.45)
            pts.append(hit + hn * 0.008)
            nrms.append(hn)
        # Anslut till säcken i båda ändar.
        pts = [P(sgn * 0.09, D * 0.6, H - 0.03)] + pts + [P(sgn * (W - 0.02), D * 0.5, -H + 0.03)]
        nrms = [fwd] + nrms + [fwd]
        pts = smooth_path(pts, 40)
        nr = [nrms[min(int(i / 39 * (len(nrms) - 1) + 0.5), len(nrms) - 1)] for i in range(40)]
        ribbon(B, pts, nr, 0.042, 0.009, "Strap")
        # Justeringsspänne på bröstet.
        bi = 22
        ribbon(B, pts[bi:bi + 3], nr[bi:bi + 3], 0.05, 0.016, "Buckle")
    mark(n1, "chest")

    # Hängande remändar under axelremmarnas spännen nertill – egna ben (strap.L / strap.R).
    global PACK_STRAP_ROOTS
    PACK_STRAP_ROOTS = {}
    for sgn, side in ((-1, "L"), (1, "R")):
        root = P(sgn * (W - 0.005), D * 0.35, -H + 0.035)
        pts = [root + X * sgn * 0.012 * t * t - up * 0.13 * t - fwd * 0.012 * t for t in [i / 8 for i in range(9)]]
        PACK_STRAP_ROOTS[side] = (root, pts[-1])
        n2 = len(B.bm.verts)
        ribbon(B, pts, [X * sgn] * len(pts), 0.022, 0.004, "Strap")
        rbox(B, pts[-1] - up * 0.006, (X, fwd, up), (0.004, 0.012, 0.008), "Buckle", seg=8, rings=5)
        B.bm.verts.ensure_lookup_table()
        L = (pts[-1] - root).length
        for v in B.bm.verts[n2:]:
            t = min(1.0, max(0.0, (root - v.co).dot(up) / L))
            wc = max(0.0, 1 - t / 0.25)
            B.weight([v], "chest", wc)
            B.weight([v], "strap." + side, 1 - wc)
    return B.finish(subsurf=1)


def build_character():
    arm = rig()
    arm.data.pose_position = "REST"
    out = {}
    out["body"] = build_body().name
    out["head"] = build_head().name
    out["face"] = build_face().name
    for old in ("CharJacket", "CharJacketDetail", "CharSkirt"):
        o = bpy.data.objects.get(old)
        if o:
            bpy.data.objects.remove(o)
    out["tee"] = build_tee().name
    out["shirt"] = build_shirt().name
    out["shorts"] = build_shorts().name
    out["socks"] = build_socks().name
    out["shoes"] = build_shoes().name
    out["cap"] = build_cap().name
    out["hair"] = build_hair().name
    out["pack"] = build_pack().name
    arm.data.pose_position = "POSE"
    return out


# ------------------------------------------------------------------ rigg: skelett och vikter
#
# Skelettet (CharacterRig):
#   root → hips → spine (nedre rygg) → chest (bröstkorg) → neck → head
#   chest → shoulder.L/R (nyckelben) → upper_arm (axel) → forearm (armbåge) → hand
#   hips → thigh (lår) → shin (knä) → foot (fotled) → toe (fot/tår)
#   head → hair.L / hair.BL / hair.BR / hair.R / hair.tail – tre leder var (.1 .2 .3)
#   chest → strap.L / strap.R – ryggsäckens hängande remändar
#   IK: foot_ik.L/R + knee_pole.L/R (styr benen, deformerar inte)

HAIR_LINKS = 3


def _hair_bone_specs():
    """(namn, rot, riktning, [längder]) för varje hårkedja i viloläge (rigg-rum)."""
    h, r, f, u = head_frame()
    specs = []
    for name, th in HAIR_CHAINS.items():
        if th is None:
            continue
        root = cap_point(rim_dir(th), 1.04) - u * 0.01
        radial = (r * math.cos(th) + f * math.sin(th)).normalized()
        specs.append((name, root, (radial * 0.45 - u).normalized(), (0.042, 0.042, 0.048)))
    pr = cap_point(rim_dir(math.pi * 1.5), CAP_SCALE * 0.98) + u * 0.035
    specs.append(("hair.tail", pr, (-f - u * 0.45).normalized(), (0.03, 0.032, 0.036)))
    return specs


def build_rig_extras():
    """Kompletterar skelettet: nyckelben, tår, hårkedjor i tre leder och remben.
    Tar bort gamla ben som inte längre används (hair_back, pack, strap_tail.*)."""
    arm = bpy.data.objects[RIG]
    vl = bpy.context.view_layer
    for o in vl.objects:
        o.select_set(False)
    arm.select_set(True)
    vl.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.data.edit_bones
    for b in list(eb):
        if b.name.startswith("hair") or b.name.startswith("strap") or b.name == "pack":
            eb.remove(b)
    chest, head = eb["chest"], eb["head"]
    # Nyckelben: från bröstkorgens mitt ut till axelleden.
    for side, sgn in (("L", -1), ("R", 1)):
        ua = eb["upper_arm." + side]
        nm = "shoulder." + side
        sh = eb.get(nm) or eb.new(nm)
        sh.head = Vector((0.03 * sgn, ua.head.y - 0.004, ua.head.z + 0.03))
        sh.tail = ua.head.copy()
        sh.roll = 0.0
        sh.parent = chest
        sh.use_deform = True
        ua.use_connect = False
        ua.parent = sh
        # Tår: fortsätter foten framåt, längs marken.
        ft = eb["foot." + side]
        d = Vector((ft.tail.x - ft.head.x, ft.tail.y - ft.head.y, 0.0)).normalized()
        nm = "toe." + side
        toe = eb.get(nm) or eb.new(nm)
        toe.head = ft.tail.copy()
        toe.tail = ft.tail + d * 0.055
        toe.tail.z = toe.head.z
        toe.roll = 0.0
        toe.parent = ft
        toe.use_connect = True
        toe.use_deform = True
    # Hårkedjor: tre leder per slinga.
    for name, root, d, lens in _hair_bone_specs():
        parent, p0 = head, root
        for k, L in enumerate(lens):
            b = eb.new("%s.%d" % (name, k + 1))
            b.head, b.tail = p0, p0 + d * L
            b.parent = parent
            b.use_connect = k > 0
            b.use_deform = True
            b.roll = 0.0
            # Lite mer nedåt för varje led (hänger tyngre mot topparna).
            d = (d - Vector((0, 0, 0.25))).normalized()
            parent, p0 = b, b.tail
    # Remändar under ryggsäcken.
    for side in ("L", "R"):
        a, b2 = PACK_STRAP_ROOTS[side]
        b = eb.new("strap." + side)
        b.head, b.tail = a, b2
        b.parent = chest
        b.use_deform = True
        b.roll = 0.0
    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    return sorted(b.name for b in arm.data.bones)


# Delar med egna, byggda vikter (hår/keps/säck) och delar som sitter stelt på huvudet.
OWN_WEIGHTS = ("CharCap", "CharHair", "CharPack")
HEAD_ONLY = ("CharHead", "CharFace")
# Överdelens plagg ska inte följa låren (skjortans fåll ligger nära låren).
NO_LEGS = ("CharShirt", "CharShirtDetail", "CharTee")
BODY_ONLY_BONES = ("hips", "spine", "chest", "neck", "head", "shoulder.L", "shoulder.R",
                   "upper_arm.L", "forearm.L", "hand.L", "upper_arm.R", "forearm.R", "hand.R",
                   "thigh.L", "shin.L", "foot.L", "toe.L", "thigh.R", "shin.R", "foot.R", "toe.R")


def _ensure_armature_mod(ob, arm):
    mods = [m for m in ob.modifiers if m.type == "ARMATURE"]
    for m in mods[1:]:
        ob.modifiers.remove(m)
    am = mods[0] if mods else ob.modifiers.new("Armature", "ARMATURE")
    am.object = arm
    am.use_deform_preserve_volume = True
    with bpy.context.temp_override(object=ob, active_object=ob):
        bpy.ops.object.modifier_move_to_index(modifier=am.name, index=0)


def _smooth_weights(ob, factor=0.5, repeat=4, limit=4):
    """Utjämnar vikterna längs meshens kanter (Laplace), max `limit` ben per hörn, normaliserat."""
    me = ob.data
    n = len(me.vertices)
    if not ob.vertex_groups or n == 0:
        return
    W = [{ge.group: ge.weight for ge in v.groups if ge.weight > 0.0} for v in me.vertices]
    nb = [[] for _ in range(n)]
    for e in me.edges:
        a, b = e.vertices
        nb[a].append(b)
        nb[b].append(a)
    for _ in range(repeat):
        new = []
        for i in range(n):
            if not nb[i]:
                new.append(W[i])
                continue
            acc = {}
            for j in nb[i]:
                for g, w in W[j].items():
                    acc[g] = acc.get(g, 0.0) + w
            k = len(nb[i])
            d = {}
            for g in set(acc) | set(W[i]):
                d[g] = W[i].get(g, 0.0) * (1 - factor) + acc.get(g, 0.0) / k * factor
            new.append(d)
        W = new
    for i, d in enumerate(W):
        top = sorted(((w, g) for g, w in d.items() if w > 1e-4), reverse=True)[:limit]
        tot = sum(w for w, _ in top)
        for ge in list(me.vertices[i].groups):
            ob.vertex_groups[ge.group].remove([i])
        for w, g in top:
            ob.vertex_groups[g].add([i], w / tot, "REPLACE")


def skin_character():
    """Automatic Weights (värmediffusion) på kroppen, utjämnade; kläderna ärver vikterna från
    huden (närmaste yta) och jämnas ut igen. Huvud/ansikte stelt på head, hår/keps/säck har
    byggda vikter."""
    arm = bpy.data.objects[RIG]
    vl = bpy.context.view_layer
    body = bpy.data.objects["CharBody"]
    # 1) Automatic Weights – bara kroppens ben får deformera huden.
    saved = {b.name: b.use_deform for b in arm.data.bones}
    for b in arm.data.bones:
        b.use_deform = b.name in BODY_ONLY_BONES
    body.vertex_groups.clear()
    for m in [m for m in body.modifiers if m.type == "ARMATURE"]:
        body.modifiers.remove(m)
    for o in vl.objects:
        o.select_set(False)
    body.select_set(True)
    arm.select_set(True)
    vl.objects.active = arm
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    body.matrix_parent_inverse = Matrix.Identity(4)
    for b in arm.data.bones:
        b.use_deform = saved[b.name]
    # Små lösa delar (fingertoppar) som värmediffusionen missar: närmaste ben.
    segs = [(bn, arm.data.bones[bn].head_local, arm.data.bones[bn].tail_local) for bn in BODY_ONLY_BONES]
    for v in body.data.vertices:
        if any(g.weight > 0.01 for g in v.groups):
            continue
        best, bd = None, 9.0
        for bn, h0, t0 in segs:
            ab = t0 - h0
            u = max(0.0, min(1.0, (v.co - h0).dot(ab) / max(ab.length_squared, 1e-9)))
            d = (h0 + ab * u - v.co).length
            if d < bd:
                best, bd = bn, d
        if best not in body.vertex_groups:
            body.vertex_groups.new(name=best)
        body.vertex_groups[best].add([v.index], 1.0, "REPLACE")
    _ensure_armature_mod(body, arm)
    _smooth_weights(body, factor=0.5, repeat=6)
    unweighted = sum(1 for v in body.data.vertices if not any(g.weight > 0.01 for g in v.groups))

    names = [o.name for o in arm.children if o.type == "MESH" and o.name.startswith("Char")
             and o.name != "CharacterBody"]
    for nm in names:
        ob = bpy.data.objects[nm]
        if nm == "CharBody":
            continue
        if nm in HEAD_ONLY:
            ob.vertex_groups.clear()
            g = ob.vertex_groups.new(name="head")
            g.add(list(range(len(ob.data.vertices))), 1.0, "REPLACE")
        elif nm not in OWN_WEIGHTS:
            # 2) Kläderna: vikter från närmaste hudyta, sedan utjämning.
            ob.vertex_groups.clear()
            for g in body.vertex_groups:
                ob.vertex_groups.new(name=g.name)
            dt = ob.modifiers.new("wt", "DATA_TRANSFER")
            dt.object = body
            dt.use_vert_data = True
            dt.data_types_verts = {"VGROUP_WEIGHTS"}
            dt.vert_mapping = "POLYINTERP_NEAREST"
            dt.layers_vgroup_select_src = "ALL"
            dt.layers_vgroup_select_dst = "NAME"
            with bpy.context.temp_override(object=ob, active_object=ob):
                bpy.ops.object.modifier_move_to_index(modifier="wt", index=0)
                bpy.ops.object.modifier_apply(modifier="wt")
            if nm in NO_LEGS:
                hips = ob.vertex_groups["hips"]
                for v in ob.data.vertices:
                    move = 0.0
                    for ge in list(v.groups):
                        gn = ob.vertex_groups[ge.group].name
                        if gn.startswith(("thigh", "shin", "foot", "toe")):
                            move += ge.weight
                            ob.vertex_groups[ge.group].remove([v.index])
                    if move > 0:
                        hips.add([v.index], move, "ADD")
            _smooth_weights(ob, factor=0.5, repeat=3)
        else:
            _smooth_weights(ob, factor=0.3, repeat=1)
        _ensure_armature_mod(ob, arm)
    # Gamla kroppen ska inte med i exporten.
    old = bpy.data.objects.get("CharacterBody")
    if old:
        old.parent = None
        old.hide_render = True
        old.hide_viewport = True
    return {"parts": names, "body_unweighted": unweighted}
