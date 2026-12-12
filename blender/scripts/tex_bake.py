# Kör i Blender (Scripting-fliken, med kustspel_modeller.blend öppen):
#   exec(open("/Users/alexanderpinto/Desktop/Kustspel/blender/scripts/tex_bake.py").read())
#   bake_all()                 # alla fyra texturerna
#   bake_all(["road"])         # eller bara vissa: plaster, roof_tiles, roof_metal, road, stone_wall, grass_ground
# Resultatet hamnar i Kustspel/textures/ (<namn>_albedo.png, _normal.png och _roughness.png).
# Procedurgenererade, handmålade material för Kustspel -> bakade sömlösa texturer.
# Varje material ger två utgångar: färg (linjär, nära vit "detaljkarta" som multipliceras
# med husets grundfärg) och höjd (0..1). Höjden görs om till normalkarta med numpy.
# Sömlöshet: brus/voronoi samplas på en 4D-torus (cos/sin av UV), så kanterna möts.
import bpy, math, os
import numpy as np

OUT = "/Users/alexanderpinto/Desktop/Kustspel/textures"
os.makedirs(OUT, exist_ok=True)
TAU = math.tau


class G:
    """Liten hjälpare för att bygga nodträd."""
    def __init__(self, mat):
        self.nt = mat.node_tree
        self.nt.nodes.clear()
        self.n = self.nt.nodes
        self.l = self.nt.links
        uv = self.n.new("ShaderNodeTexCoord")
        sep = self.n.new("ShaderNodeSeparateXYZ")
        self.l.new(uv.outputs["UV"], sep.inputs[0])
        self.u = sep.outputs[0]
        self.v = sep.outputs[1]

    def math(self, op, a, b=None, c=None, clamp=False):
        m = self.n.new("ShaderNodeMath")
        m.operation = op
        m.use_clamp = clamp
        for i, x in enumerate((a, b, c)):
            if x is None:
                continue
            if isinstance(x, (int, float)):
                m.inputs[i].default_value = x
            else:
                self.l.new(x, m.inputs[i])
        return m.outputs[0]

    def torus(self, su, sv):
        """4D-koordinater där en hel varv motsvarar su resp. sv meter -> brusets
        'scale' blir ungefär detaljer per meter, och bilden blir sömlös."""
        au = self.math("MULTIPLY", self.u, TAU)
        av = self.math("MULTIPLY", self.v, TAU)
        ru, rv = su / TAU, sv / TAU
        x = self.math("MULTIPLY", self.math("COSINE", au), ru)
        y = self.math("MULTIPLY", self.math("SINE", au), ru)
        z = self.math("MULTIPLY", self.math("COSINE", av), rv)
        w = self.math("MULTIPLY", self.math("SINE", av), rv)
        comb = self.n.new("ShaderNodeCombineXYZ")
        self.l.new(x, comb.inputs[0]); self.l.new(y, comb.inputs[1]); self.l.new(z, comb.inputs[2])
        return comb.outputs[0], w

    def noise(self, t, scale, detail=3.0, rough=0.5, distort=0.0):
        nz = self.n.new("ShaderNodeTexNoise")
        nz.noise_dimensions = "4D"
        nz.inputs["Scale"].default_value = scale
        nz.inputs["Detail"].default_value = detail
        nz.inputs["Roughness"].default_value = rough
        nz.inputs["Distortion"].default_value = distort
        self.l.new(t[0], nz.inputs["Vector"]); self.l.new(t[1], nz.inputs["W"])
        return nz.outputs["Fac"]

    def voronoi(self, t, scale, feature="F1", out="Distance", rand=1.0):
        vo = self.n.new("ShaderNodeTexVoronoi")
        vo.voronoi_dimensions = "4D"
        vo.feature = feature
        vo.inputs["Scale"].default_value = scale
        vo.inputs["Randomness"].default_value = rand
        self.l.new(t[0], vo.inputs["Vector"]); self.l.new(t[1], vo.inputs["W"])
        return vo.outputs[out]

    def crack(self, t, scale, width, detail=2.5, distort=0.0):
        """Slingrande spricklinjer där bruset passerar 0,5 (som en isolinje)."""
        nz = self.noise(t, scale, detail, 0.5, distort)
        d = self.math("ABSOLUTE", self.math("SUBTRACT", nz, 0.5))
        return self.ramp(d, 1.0, 0.0, 0.0, width)

    def ramp(self, fac, a, b, lo=0.0, hi=1.0):
        """smoothstep(lo, hi, fac) som skalär."""
        m = self.n.new("ShaderNodeMapRange")
        m.interpolation_type = "SMOOTHSTEP"
        m.inputs[1].default_value = lo; m.inputs[2].default_value = hi
        m.inputs[3].default_value = a; m.inputs[4].default_value = b
        self.l.new(fac, m.inputs[0])
        return m.outputs[0]

    def rgb(self, c):
        n = self.n.new("ShaderNodeRGB")
        n.outputs[0].default_value = (*c, 1.0)
        return n.outputs[0]

    def mix(self, fac, a, b, blend="MIX"):
        m = self.n.new("ShaderNodeMix")
        m.data_type = "RGBA"
        m.blend_type = blend
        m.clamp_result = True
        for sock, x in ((m.inputs[0], fac), (m.inputs[6], a), (m.inputs[7], b)):
            if isinstance(x, (int, float)):
                sock.default_value = x
            elif isinstance(x, tuple):
                sock.default_value = (*x, 1.0)
            else:
                self.l.new(x, sock)
        return m.outputs[2]

    def scale_col(self, col, fac):
        """col * fac (skalär)."""
        return self.mix(1.0, col, self.gray(fac), "MULTIPLY")

    def gray(self, fac):
        c = self.n.new("ShaderNodeCombineColor")
        for i in range(3):
            if isinstance(fac, (int, float)):
                c.inputs[i].default_value = fac
            else:
                self.l.new(fac, c.inputs[i])
        return c.outputs[0]

    def finish(self, color, height, rough):
        emit = self.n.new("ShaderNodeEmission")
        out = self.n.new("ShaderNodeOutputMaterial")
        self.l.new(emit.outputs[0], out.inputs["Surface"])
        self.color, self.height, self.rough, self.emit = color, height, rough, emit


def s2l(c):
    return tuple(((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in c)


# ------------------------------------------------------------------ puts (2 x 2 m)
def build_plaster(g):
    S = 2.0
    t1 = g.torus(S, S)
    t_str = g.torus(S * 1.6, S * 0.35)      # avlånga, lodräta penseldrag
    blotch = g.noise(t1, 0.9, 4.0, 0.55)
    blotch2 = g.noise(t1, 2.6, 3.0, 0.6)
    strokes = g.noise(t_str, 1.8, 2.0, 0.4)
    grain = g.noise(t1, 55.0, 2.0, 0.6)
    # Sprickor: voronoi-kanter, bara där en mask tillåter, med lite förvrängning.
    crack_line = g.crack(g.torus(S, S), 1.1, 0.012, 4.0, 0.3)
    crack_mask = g.ramp(g.noise(t1, 1.3, 2.0, 0.5), 0.0, 1.0, 0.5, 0.6)
    crack = g.math("MULTIPLY", crack_line, crack_mask)
    hair = g.math("MULTIPLY", g.crack(g.torus(S, S), 3.0, 0.008, 3.0, 0.2),
                  g.ramp(g.noise(t1, 2.2, 2.0, 0.5), 0.0, 0.7, 0.6, 0.7))
    crack = g.math("MAXIMUM", crack, hair)

    sun = s2l((1.0, 0.985, 0.95))
    warm = s2l((0.90, 0.84, 0.75))
    cool = s2l((0.95, 0.93, 0.92))
    col = g.mix(g.ramp(blotch, 0, 1, 0.35, 0.68), sun, warm)
    col = g.mix(g.ramp(blotch2, 0, 0.45, 0.55, 0.75), col, cool)
    col = g.scale_col(col, g.ramp(strokes, 0.91, 1.05))
    # Små ställen där putsen flagnat och det mörkare underlaget syns.
    chip = g.ramp(g.noise(g.torus(S, S), 3.0, 4.0, 0.7), 0.0, 1.0, 0.70, 0.73)
    col = g.mix(g.math("MULTIPLY", chip, 0.7), col, s2l((0.80, 0.72, 0.64)))
    col = g.scale_col(col, g.ramp(grain, 0.96, 1.03))
    col = g.mix(g.math("MULTIPLY", crack, 0.75), col, s2l((0.55, 0.50, 0.46)))
    h = g.math("ADD", g.math("MULTIPLY", grain, 0.25), g.math("MULTIPLY", strokes, 0.35))
    h = g.math("ADD", h, g.math("MULTIPLY", blotch, 0.3))
    h = g.math("SUBTRACT", h, g.math("MULTIPLY", crack, 0.6))
    h = g.math("SUBTRACT", h, g.math("MULTIPLY", chip, 0.35))
    rough = g.math("ADD", 0.78, g.math("MULTIPLY", grain, 0.14))
    rough = g.math("ADD", rough, g.math("MULTIPLY", g.math("MAXIMUM", crack, chip), 0.2), clamp=True)
    g.finish(col, h, rough)


# ------------------------------------------------------------------ tegelpannor (2 x 2 m)
def build_tiles(g):
    S = 2.0
    COLS, ROWS = 8, 6
    t1 = g.torus(S, S)
    cu = g.math("MULTIPLY", g.u, COLS)
    cv = g.math("MULTIPLY", g.v, ROWS)
    fu = g.math("FRACT", cu)
    fv = g.math("FRACT", cv)
    # Rundad kupa tvärs över varje panna.
    bulge = g.math("POWER", g.math("SINE", g.math("MULTIPLY", fu, math.pi)), 0.6)
    # Varje rad ligger omlott över raden nedanför: tjockast vid underkanten (fv = 0).
    lap = g.math("SUBTRACT", 1.0, g.math("MULTIPLY", fv, 0.55))
    # Mörk skugglinje strax under varje panna (vid fv ~ 1 ligger nästa rads kant).
    under = g.ramp(fv, 0.0, 1.0, 0.86, 1.0)
    gap = g.ramp(g.math("ABSOLUTE", g.math("SUBTRACT", fu, 0.5)), 0.0, 1.0, 0.44, 0.5)
    # Slumpad nyans per panna (vitt brus på cellindex).
    cell = g.n.new("ShaderNodeCombineXYZ")
    g.l.new(g.math("FLOOR", cu), cell.inputs[0]); g.l.new(g.math("FLOOR", cv), cell.inputs[1])
    wn = g.n.new("ShaderNodeTexWhiteNoise"); wn.noise_dimensions = "3D"
    g.l.new(cell.outputs[0], wn.inputs["Vector"])
    rnd = wn.outputs["Value"]
    rnd_col = wn.outputs["Color"]
    weather = g.noise(t1, 1.2, 4.0, 0.6)
    lichen = g.ramp(g.noise(t1, 3.5, 3.0, 0.6), 0.0, 1.0, 0.62, 0.75)
    grain = g.noise(t1, 40.0, 2.0, 0.6)

    base = s2l((1.0, 0.97, 0.93))
    burnt = s2l((0.74, 0.58, 0.48))
    pale = s2l((1.0, 0.99, 0.94))
    col = g.mix(g.ramp(rnd, 0.0, 1.0, 0.3, 1.0), base, burnt)
    col = g.mix(g.ramp(rnd, 0.0, 0.8, 0.0, 0.25), col, pale)
    col = g.mix(g.ramp(weather, 0.0, 0.55, 0.45, 0.8), col, s2l((0.96, 0.95, 0.86)))   # solblekt
    col = g.mix(g.math("MULTIPLY", lichen, 0.5), col, s2l((0.90, 0.92, 0.72)))          # lav
    # Skuggning: kupans sidor, omlottkanten och fogarna.
    # Solen från ena sidan: kupans ljusa och mörka sida, mörk skugga under omlottet.
    side = g.math("SINE", g.math("MULTIPLY", g.math("SUBTRACT", fu, 0.15), math.pi))
    bulge2 = g.math("POWER", g.math("SINE", g.math("MULTIPLY", fu, math.pi)), 1.6)
    shade = g.math("MULTIPLY", g.ramp(bulge2, 0.5, 1.0), g.ramp(side, 0.62, 1.1, -1.0, 1.0))
    shade = g.math("MULTIPLY", shade, g.ramp(under, 1.0, 0.45))
    shade = g.math("MULTIPLY", shade, g.ramp(gap, 1.0, 0.55))
    # Ljus kant där pannan böjer sig över raden nedanför.
    lip = g.ramp(fv, 1.0, 0.0, 0.0, 0.12)
    shade = g.math("ADD", shade, g.math("MULTIPLY", g.math("MULTIPLY", lip, bulge), 0.1))
    col = g.scale_col(col, shade)
    col = g.scale_col(col, g.ramp(grain, 0.95, 1.04))
    h = g.math("MULTIPLY", g.math("MULTIPLY", bulge, lap), g.math("SUBTRACT", 1.0, g.math("MULTIPLY", under, 0.8)))
    h = g.math("ADD", h, g.math("MULTIPLY", grain, 0.08))
    # Pannornas krön är lite blankslitna, fogar och lav matta.
    rough = g.math("ADD", 0.42, g.math("MULTIPLY", g.math("SUBTRACT", 1.0, bulge2), 0.4))
    rough = g.math("ADD", rough, g.math("MULTIPLY", lichen, 0.3))
    rough = g.math("ADD", rough, g.math("MULTIPLY", under, 0.3), clamp=True)
    g.finish(col, h, rough)


# ------------------------------------------------------------------ plåttak (2 x 2 m)
def build_metal(g):
    S = 2.0
    RIBS = 22
    t1 = g.torus(S, S)
    t_streak = g.torus(S * 2.5, S * 0.25)   # rostränder som runnit nedför
    rib = g.math("ADD", 0.5, g.math("MULTIPLY", g.math("COSINE", g.math("MULTIPLY", g.u, TAU * RIBS)), 0.5))
    # Skarvar mellan plåtarna var halva meter nedför.
    seam = g.ramp(g.math("FRACT", g.math("MULTIPLY", g.v, 2.0)), 1.0, 0.0, 0.0, 0.03)
    streak = g.ramp(g.noise(t_streak, 2.5, 3.0, 0.55), 0.0, 1.0, 0.55, 0.75)
    rust = g.ramp(g.noise(t1, 2.0, 4.0, 0.6, 0.3), 0.0, 1.0, 0.6, 0.72)
    bleach = g.ramp(g.noise(t1, 0.8, 3.0, 0.5), 0.0, 1.0, 0.45, 0.7)
    grain = g.noise(t1, 60.0, 2.0, 0.6)

    col = g.mix(bleach, s2l((0.97, 0.96, 0.95)), s2l((1.0, 1.0, 1.0)))
    col = g.mix(g.math("MULTIPLY", streak, 0.6), col, s2l((0.82, 0.62, 0.48)))
    col = g.mix(g.math("MULTIPLY", rust, 0.9), col, s2l((0.70, 0.42, 0.28)))
    # Rost samlas längs skarvarna och rinner nedför.
    seam_rust = g.math("MULTIPLY", g.ramp(g.math("FRACT", g.math("MULTIPLY", g.v, 2.0)), 0.0, 1.0, 0.82, 1.0),
                       g.ramp(g.noise(t_streak, 4.0, 2.0), 0.0, 1.0, 0.45, 0.6))
    col = g.mix(g.math("MULTIPLY", seam_rust, 0.7), col, s2l((0.74, 0.50, 0.36)))
    col = g.scale_col(col, g.ramp(rib, 0.9, 1.04))
    col = g.scale_col(col, g.math("SUBTRACT", 1.0, g.math("MULTIPLY", seam, 0.25)))
    col = g.scale_col(col, g.ramp(grain, 0.96, 1.03))
    h = g.math("ADD", g.math("MULTIPLY", rib, 0.6), g.math("MULTIPLY", seam, 0.25))
    h = g.math("SUBTRACT", h, g.math("MULTIPLY", rust, 0.08))
    h = g.math("ADD", h, g.math("MULTIPLY", grain, 0.05))
    # Ren plåt är ganska blank, rost och rostränder matta.
    rough = g.math("ADD", 0.32, g.math("MULTIPLY", rust, 0.6))
    rough = g.math("ADD", rough, g.math("MULTIPLY", streak, 0.25))
    rough = g.math("ADD", rough, g.math("MULTIPLY", seam_rust, 0.3), clamp=True)
    g.finish(col, h, rough)


# ------------------------------------------------------------------ väg (5 m bred x 10 m lång)
def build_road(g):
    W, L = 5.0, 10.0
    t1 = g.torus(W, L)
    # Avstånd från vägens mitt i meter (u = 0..1 tvärs över vägen).
    lat = g.math("MULTIPLY", g.math("SUBTRACT", g.u, 0.5), W)
    alat = g.math("ABSOLUTE", lat)
    wobble = g.math("MULTIPLY", g.math("SUBTRACT", g.noise(g.torus(W, L), 0.4, 2.0), 0.5), 0.5)
    # Ljusa slitspår: ett brett i mitten och två hjulspår.
    track_c = g.ramp(g.math("ADD", alat, wobble), 1.0, 0.0, 0.25, 1.05)
    trk = g.math("ABSOLUTE", g.math("SUBTRACT", g.math("ADD", alat, wobble), 0.85))
    track_w = g.ramp(trk, 1.0, 0.0, 0.08, 0.38)
    wear = g.math("MAXIMUM", g.math("MULTIPLY", track_c, 0.8), g.math("MULTIPLY", track_w, 0.65))
    edge_dirt = g.ramp(alat, 0.0, 1.0, 1.7, 2.5)

    blotch = g.noise(t1, 0.6, 4.0, 0.55)
    patch = g.ramp(g.noise(t1, 0.35, 2.0, 0.5), 0.0, 1.0, 0.62, 0.66)     # lagade fläckar
    # Gruskorn: små voronoi-celler med slumpad ljushet.
    vo = g.n.new("ShaderNodeTexVoronoi"); vo.voronoi_dimensions = "4D"; vo.feature = "F1"
    vo.inputs["Scale"].default_value = 15.0
    g.l.new(t1[0], vo.inputs["Vector"]); g.l.new(t1[1], vo.inputs["W"])
    pebble_d = vo.outputs["Distance"]
    sc =g.n.new("ShaderNodeSeparateColor")
    g.l.new(vo.outputs["Color"], sc.inputs[0])
    prand = sc.outputs[0]
    pebble = g.ramp(pebble_d, 1.0, 0.0, 0.18, 0.42)
    pebble = g.math("MULTIPLY", pebble, g.ramp(prand, 0.0, 1.0, 0.35, 0.5))
    pebble = g.math("MULTIPLY", pebble, g.math("SUBTRACT", 1.0, g.math("MULTIPLY", wear, 0.7)))
    fine = g.noise(t1, 70.0, 2.0, 0.7)
    # Sprickor: grova voronoi-kanter med förvrängning, plus tunnare förgreningar.
    tc = g.torus(W, L)
    crack1 = g.crack(tc, 0.45, 0.007)
    crack1 = g.math("MULTIPLY", crack1, g.ramp(g.noise(t1, 0.5, 2.0), 0.0, 1.0, 0.42, 0.55))
    crack2 = g.crack(g.torus(W, L), 1.3, 0.005)
    crack2 = g.math("MULTIPLY", crack2, g.ramp(g.noise(t1, 1.2, 2.0), 0.0, 0.8, 0.58, 0.66))
    crack = g.math("MAXIMUM", crack1, crack2)
    crack = g.math("MULTIPLY", crack, g.math("SUBTRACT", 1.0, g.math("MULTIPLY", track_w, 0.4)))

    col = g.mix(g.ramp(blotch, 0, 1, 0.38, 0.7), s2l((0.97, 0.95, 0.91)), s2l((0.86, 0.83, 0.78)))
    col = g.mix(g.math("MULTIPLY", patch, 0.6), col, s2l((0.74, 0.72, 0.70)))
    col = g.mix(wear, col, s2l((1.04, 1.02, 0.98)))
    col = g.mix(g.math("MULTIPLY", edge_dirt, 0.5), col, s2l((0.78, 0.74, 0.66)))
    col = g.mix(g.math("MULTIPLY", pebble, 0.75), col, g.mix(g.ramp(prand, 0, 1, 0.5, 1.0), s2l((0.62, 0.60, 0.58)), s2l((1.0, 0.98, 0.94))))
    col = g.scale_col(col, g.ramp(fine, 0.95, 1.04))
    col = g.mix(g.math("MULTIPLY", crack, 0.8), col, s2l((0.42, 0.40, 0.40)))
    h = g.math("ADD", g.math("MULTIPLY", pebble, 0.5), g.math("MULTIPLY", fine, 0.15))
    h = g.math("ADD", h, g.math("MULTIPLY", blotch, 0.2))
    h = g.math("SUBTRACT", h, g.math("MULTIPLY", crack, 0.7))
    h = g.math("SUBTRACT", h, g.math("MULTIPLY", wear, 0.12))
    # Slitspåren är blanknötta, sprickor och kanter matta.
    rough = g.math("SUBTRACT", 0.9, g.math("MULTIPLY", wear, 0.4))
    rough = g.math("ADD", rough, g.math("MULTIPLY", crack, 0.2))
    rough = g.math("ADD", rough, g.math("MULTIPLY", edge_dirt, 0.1), clamp=True)
    g.finish(col, h, rough)


# ------------------------------------------------------------------ stenmur (2 x 2 m)
def build_stone(g):
    S = 2.0
    t1 = g.torus(S, S)
    # Avlånga, oregelbundna stenar i ungefärliga skift: ~6 stenar per 2 m och ~10 skift.
    ts = g.torus(1.2, 2.0)
    vo = g.n.new("ShaderNodeTexVoronoi"); vo.voronoi_dimensions = "4D"; vo.feature = "DISTANCE_TO_EDGE"
    vo.inputs["Scale"].default_value = 5.0
    vo.inputs["Randomness"].default_value = 0.85
    g.l.new(ts[0], vo.inputs["Vector"]); g.l.new(ts[1], vo.inputs["W"])
    vc = g.n.new("ShaderNodeTexVoronoi"); vc.voronoi_dimensions = "4D"; vc.feature = "F1"
    vc.inputs["Scale"].default_value = 5.0
    vc.inputs["Randomness"].default_value = 0.85
    g.l.new(ts[0], vc.inputs["Vector"]); g.l.new(ts[1], vc.inputs["W"])
    sc = g.n.new("ShaderNodeSeparateColor"); g.l.new(vc.outputs["Color"], sc.inputs[0])
    rnd, rnd2 = sc.outputs[0], sc.outputs[1]
    edge = vo.outputs["Distance"]
    stone = g.ramp(edge, 0.0, 1.0, 0.025, 0.09)          # 0 i fogen, 1 mitt på stenen
    pillow = g.ramp(edge, 0.0, 1.0, 0.025, 0.25)         # rundade stenkanter
    surf = g.noise(t1, 9.0, 4.0, 0.6)
    pits = g.ramp(g.noise(t1, 30.0, 2.0, 0.6), 1.0, 0.0, 0.25, 0.35)
    moss = g.ramp(g.noise(t1, 2.0, 3.0, 0.6), 0.0, 1.0, 0.62, 0.72)

    cream = s2l((0.92, 0.87, 0.77))
    grey = s2l((0.76, 0.74, 0.70))
    ochre = s2l((0.86, 0.72, 0.55))
    col = g.mix(g.ramp(rnd, 0, 1, 0.3, 0.75), cream, grey)
    col = g.mix(g.ramp(rnd2, 0, 1, 0.65, 0.9), col, ochre)
    col = g.scale_col(col, g.ramp(surf, 0.88, 1.06))
    col = g.scale_col(col, g.ramp(pillow, 0.78, 1.0))
    col = g.mix(g.math("MULTIPLY", moss, 0.45), col, s2l((0.66, 0.72, 0.48)))
    col = g.mix(g.math("MULTIPLY", pits, 0.4), col, s2l((0.55, 0.52, 0.48)))
    col = g.mix(g.math("SUBTRACT", 1.0, stone), col, s2l((0.62, 0.58, 0.52)))   # fog
    h = g.math("ADD", g.math("MULTIPLY", pillow, 0.8), g.math("MULTIPLY", surf, 0.25))
    h = g.math("SUBTRACT", h, g.math("MULTIPLY", pits, 0.1))
    rough = g.math("ADD", 0.62, g.math("MULTIPLY", surf, 0.2))
    rough = g.math("ADD", rough, g.math("MULTIPLY", g.math("SUBTRACT", 1.0, stone), 0.3))
    rough = g.math("ADD", rough, g.math("MULTIPLY", moss, 0.15), clamp=True)
    g.finish(col, h, rough)


# ------------------------------------------------------------------ gräsmark (3 x 3 m)
def build_grass(g):
    S = 3.0
    t1 = g.torus(S, S)
    # Penseldabbar: avlånga voronoiceller (som korta penseldrag) i tre lager med
    # slumpad ljushet och ton, ovanpå mjuka ljusa/mörka fläckar.
    def dabs(scale, su, sv, seed):
        ts = g.torus(su, sv)
        vo = g.n.new("ShaderNodeTexVoronoi"); vo.voronoi_dimensions = "4D"; vo.feature = "F1"
        vo.inputs["Scale"].default_value = scale
        vo.inputs["Randomness"].default_value = 1.0
        w = g.math("ADD", ts[1], seed)
        g.l.new(ts[0], vo.inputs["Vector"]); g.l.new(w, vo.inputs["W"])
        sc = g.n.new("ShaderNodeSeparateColor"); g.l.new(vo.outputs["Color"], sc.inputs[0])
        return sc.outputs[0], sc.outputs[1], vo.outputs["Distance"]
    r1, q1, d1 = dabs(16.0, S * 0.45, S * 1.4, 0.0)    # större drag
    r2, q2, d2 = dabs(30.0, S * 1.4, S * 0.45, 7.0)    # korsande, mindre drag
    r3, q3, d3 = dabs(55.0, S * 0.5, S * 1.2, 13.0)    # fina strån
    big = g.noise(t1, 0.7, 3.0, 0.55)
    mid = g.noise(t1, 2.2, 3.0, 0.55)
    clover = g.ramp(g.noise(t1, 6.0, 2.0, 0.6), 0.0, 1.0, 0.66, 0.7)

    dark = s2l((0.70, 0.76, 0.62))
    base = s2l((0.86, 0.92, 0.78))
    light = s2l((1.0, 1.0, 0.86))
    warm = s2l((1.0, 0.94, 0.72))
    col = g.mix(g.ramp(big, 0, 1, 0.35, 0.7), base, dark)
    col = g.mix(g.ramp(mid, 0, 0.5, 0.55, 0.75), col, warm)
    col = g.mix(g.ramp(r1, 0, 0.55, 0.55, 0.9), col, light)
    col = g.mix(g.ramp(q1, 0, 0.35, 0.7, 0.95), col, dark)
    col = g.mix(g.ramp(r2, 0, 0.5, 0.6, 0.92), col, light)
    col = g.mix(g.ramp(q2, 0, 0.3, 0.75, 1.0), col, dark)
    col = g.mix(g.ramp(r3, 0, 0.45, 0.62, 0.95), col, light)
    col = g.mix(g.math("MULTIPLY", clover, 0.5), col, s2l((0.62, 0.72, 0.52)))
    # Små vita/gula prickar (klöver- och smörblommor).
    specks = g.ramp(g.noise(t1, 40.0, 1.0, 0.5), 0.0, 1.0, 0.78, 0.8)
    specks = g.math("MULTIPLY", specks, g.ramp(g.noise(t1, 1.5, 2.0), 0.0, 1.0, 0.55, 0.62))
    col = g.mix(specks, col, g.mix(g.ramp(q3, 0, 1, 0.4, 0.6), s2l((1.0, 1.0, 0.95)), s2l((1.0, 0.92, 0.5))))
    # Höjd: varje drag är en liten tuva (mitten högst) -> normalkartan ger strålik relief.
    h = g.math("ADD", g.math("MULTIPLY", g.ramp(d1, 1.0, 0.0, 0.0, 0.5), 0.45),
               g.math("MULTIPLY", g.ramp(d2, 1.0, 0.0, 0.0, 0.5), 0.3))
    h = g.math("ADD", h, g.math("MULTIPLY", g.ramp(d3, 1.0, 0.0, 0.0, 0.5), 0.2))
    h = g.math("ADD", h, g.math("MULTIPLY", big, 0.3))
    rough = g.math("ADD", 0.8, g.math("MULTIPLY", mid, 0.15), clamp=True)
    g.finish(col, h, rough)


SPECS = [
    # namn, byggare, bredd px, höjd px, meter per bild (u, v), normalstyrka
    ("plaster", build_plaster, 1024, 1024, (2.0, 2.0), 2.5),
    ("roof_tiles", build_tiles, 1024, 1024, (2.0, 2.0), 3.0),
    ("roof_metal", build_metal, 1024, 1024, (2.0, 2.0), 1.6),
    ("road", build_road, 1024, 2048, (5.0, 10.0), 2.2),
    ("stone_wall", build_stone, 1024, 1024, (2.0, 2.0), 3.0),
    ("grass_ground", build_grass, 1024, 1024, (3.0, 3.0), 2.0),
]


def linear_to_srgb(a):
    a = np.clip(a, 0.0, 1.0)
    return np.where(a <= 0.0031308, a * 12.92, 1.055 * np.power(a, 1 / 2.4) - 0.055)


def save_png(name, arr, w, h, colorspace):
    img = bpy.data.images.get(name)
    if img:
        bpy.data.images.remove(img)
    img = bpy.data.images.new(name, w, h, alpha=False)
    img.colorspace_settings.name = colorspace
    img.pixels.foreach_set(arr.astype(np.float32).ravel())
    img.filepath_raw = os.path.join(OUT, name + ".png")
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def bake_all(only=None):
    scene = bpy.context.scene
    prev = (scene.render.engine, scene.cycles.samples, scene.camera)
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 4
    scene.cycles.device = "GPU"
    bpy.ops.object.select_all(action="DESELECT")
    me = bpy.data.meshes.new("_BakePlane")
    me.from_pydata([(-1, -1, 0), (1, -1, 0), (1, 1, 0), (-1, 1, 0)], [], [(0, 1, 2, 3)])
    uvl = me.uv_layers.new(name="UVMap")
    for i, c in enumerate([(0, 0), (1, 0), (1, 1), (0, 1)]):
        uvl.data[i].uv = c
    plane = bpy.data.objects.new("_BakePlane", me)
    plane.location = (0, 0, -50)
    scene.collection.objects.link(plane)
    plane.hide_render = False
    report = {}
    try:
        for name, builder, w, h, meters, nstrength in SPECS:
            if only and name not in only:
                continue
            mat = bpy.data.materials.new("_Bake_" + name)
            mat.use_nodes = True
            plane.data.materials.clear()
            plane.data.materials.append(mat)
            g = G(mat)
            builder(g)
            target = bpy.data.images.new("_bake_tmp", w, h, alpha=False, float_buffer=True)
            target.colorspace_settings.name = "Non-Color"
            tn = g.n.new("ShaderNodeTexImage")
            tn.image = target
            g.n.active = tn
            tn.select = True
            res = {}
            for pas, sock in (("color", g.color), ("height", g.height), ("rough", g.rough)):
                for lk in list(g.emit.inputs["Color"].links):
                    g.l.remove(lk)
                g.l.new(sock, g.emit.inputs["Color"])
                bpy.context.view_layer.objects.active = plane
                plane.select_set(True)
                bpy.ops.object.bake(type="EMIT", margin=0, use_clear=True)
                px = np.empty(w * h * 4, dtype=np.float32)
                target.pixels.foreach_get(px)
                res[pas] = px.reshape(h, w, 4)
            col = res["color"].copy()
            col[..., :3] = linear_to_srgb(col[..., :3])
            col[..., 3] = 1.0
            save_png(name + "_albedo", col, w, h, "sRGB")
            # Höjd -> tangent-space normalkarta (OpenGL, +Y upp), sömlös med np.roll.
            hgt = res["height"][..., 0].astype(np.float64)
            px_m_u = meters[0] / w
            px_m_v = meters[1] / h
            dx = (np.roll(hgt, -1, axis=1) - np.roll(hgt, 1, axis=1)) / (2 * px_m_u)
            dy = (np.roll(hgt, -1, axis=0) - np.roll(hgt, 1, axis=0)) / (2 * px_m_v)
            k = nstrength * 0.01   # höjdenheten ~1 cm
            nx, ny, nz = -dx * k, -dy * k, np.ones_like(hgt)
            ln = np.sqrt(nx * nx + ny * ny + nz * nz)
            nrm = np.stack([nx / ln * 0.5 + 0.5, ny / ln * 0.5 + 0.5, nz / ln * 0.5 + 0.5, np.ones_like(hgt)], axis=-1)
            save_png(name + "_normal", nrm, w, h, "Non-Color")
            rgh = res["rough"].copy()
            rgh[..., 1] = rgh[..., 0]; rgh[..., 2] = rgh[..., 0]; rgh[..., 3] = 1.0
            save_png(name + "_roughness", np.clip(rgh, 0.0, 1.0), w, h, "Non-Color")
            report[name] = {
                "albedo_mean": [round(float(x), 3) for x in col[..., :3].reshape(-1, 3).mean(0)],
                "albedo_min": round(float(col[..., :3].min()), 3),
                "height_range": [round(float(hgt.min()), 3), round(float(hgt.max()), 3)],
                "normal_z_min": round(float(nrm[..., 2].min()), 3),
                "rough_range": [round(float(rgh[..., 0].min()), 2), round(float(rgh[..., 0].max()), 2)],
            }
            bpy.data.images.remove(target)
            bpy.data.materials.remove(mat)
    finally:
        bpy.data.objects.remove(plane, do_unlink=True)
        bpy.data.meshes.remove(me)
        scene.render.engine, scene.cycles.samples, scene.camera = prev
    return report
