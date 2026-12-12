"""Bakar målade texturer för karaktären: mjuka anime-skuggor (AO-ramp med kall skuggton),
tygstruktur (twill på jeans, canvasväv, hårstrån) och lite penseldrag i färgen.
Varje del får en egen UV (smart project) och ett eget material med den bakade bilden.

Kör efter char_build.build_character() + skin_character():
    exec(open(".../char_bake.py").read()); bake_character()
"""
import os
import bpy

TEX_DIR = "/Users/alexanderpinto/Desktop/Kustspel/blender/textures"
RIG = "CharacterRig"
SKIP = ("CharFace",)          # ögon/mun behåller rena platta färger
BIG = ("CharBody", "CharShirt", "CharPack", "CharHair", "CharShorts")

TWILL = ("Denim", "DenimDark", "Shorts", "ShortsLight")
CANVAS = ("Tee", "Sock", "Shoe", "ShoeLight", "Pack", "PackDark", "Cap", "CapDark", "Strap")
HAIR = ("Hair", "HairDark")
SHADOW = (0.70, 0.72, 0.88)   # kall, lila-blå skuggton (Ghibli)


def _base_color(m):
    if m.use_nodes:
        for n in m.node_tree.nodes:
            if n.type == "BSDF_PRINCIPLED":
                return tuple(n.inputs["Base Color"].default_value)
    return tuple(m.diffuse_color)


def _kind(name):
    key = name.replace("Char_", "")
    if key in TWILL:
        return "twill"
    if key in CANVAS:
        return "canvas"
    if key in HAIR:
        return "hair"
    if key == "Skin":
        return "skin"
    return "plain"


def _bake_material(src, img):
    """Kopia av src som strålar ut färg × skuggramp × struktur, med bildnoden aktiv."""
    m = bpy.data.materials.new("Bake_" + src.name)
    m.use_nodes = True
    nt = m.node_tree
    N, L = nt.nodes, nt.links
    N.clear()
    out = N.new("ShaderNodeOutputMaterial")
    em = N.new("ShaderNodeEmission")
    L.new(em.outputs[0], out.inputs["Surface"])
    tc = N.new("ShaderNodeTexCoord")
    kind = _kind(src.name)

    col = N.new("ShaderNodeRGB")
    col.outputs[0].default_value = _base_color(src)

    # Mjuk anime-skugga: AO genom en ramp med två mjuka steg.
    ao = N.new("ShaderNodeAmbientOcclusion")
    ao.samples = 12
    ao.inputs["Distance"].default_value = 0.10 if kind != "skin" else 0.06
    ramp = N.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "EASE"
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = 0.25, (*SHADOW, 1)
    e[1].position, e[1].color = 0.80, (1, 1, 1, 1)
    L.new(ao.outputs["AO"], ramp.inputs[0])

    shaded = N.new("ShaderNodeMix")
    shaded.data_type = "RGBA"
    shaded.blend_type = "MULTIPLY"
    shaded.inputs["Factor"].default_value = 1.0
    L.new(col.outputs[0], shaded.inputs[6])
    L.new(ramp.outputs[0], shaded.inputs[7])

    # Struktur → ett ljushetsvärde runt 1.
    def wave(scale, direction, profile="SIN"):
        w = N.new("ShaderNodeTexWave")
        w.wave_type = "BANDS"
        w.bands_direction = direction
        w.wave_profile = profile
        w.inputs["Scale"].default_value = scale
        w.inputs["Distortion"].default_value = 1.5
        w.inputs["Detail"].default_value = 1.0
        L.new(tc.outputs["Object"], w.inputs["Vector"])
        return w.outputs["Fac"]

    def noise(scale, detail=2.0, stretch=None):
        nz = N.new("ShaderNodeTexNoise")
        nz.inputs["Scale"].default_value = scale
        nz.inputs["Detail"].default_value = detail
        if stretch:
            mp = N.new("ShaderNodeMapping")
            mp.inputs["Scale"].default_value = stretch
            L.new(tc.outputs["Object"], mp.inputs["Vector"])
            L.new(mp.outputs[0], nz.inputs["Vector"])
        else:
            L.new(tc.outputs["Object"], nz.inputs["Vector"])
        return nz.outputs["Fac"]

    def mul_add(sock, amount):
        """1 + (sock - 0.5) * amount"""
        a = N.new("ShaderNodeMath")
        a.operation = "MULTIPLY_ADD"
        a.inputs[1].default_value = amount
        a.inputs[2].default_value = 1.0 - 0.5 * amount
        L.new(sock, a.inputs[0])
        return a.outputs[0]

    def mul(x, y):
        a = N.new("ShaderNodeMath")
        a.operation = "MULTIPLY"
        L.new(x, a.inputs[0])
        L.new(y, a.inputs[1])
        return a.outputs[0]

    tex = mul_add(noise(9.0, 3.0), 0.10)                          # penseldrag, låg frekvens
    if kind == "twill":
        tex = mul(tex, mul_add(wave(260.0, "DIAGONAL"), 0.10))
        tex = mul(tex, mul_add(noise(60.0, 4.0, (1, 1, 6)), 0.12))  # slitna, ljusare stråk
    elif kind == "canvas":
        tex = mul(tex, mul_add(wave(320.0, "X"), 0.06))
        tex = mul(tex, mul_add(wave(320.0, "Z"), 0.06))
        tex = mul(tex, mul_add(noise(40.0, 3.0), 0.08))
    elif kind == "hair":
        tex = mul(tex, mul_add(noise(30.0, 6.0, (8, 8, 0.6)), 0.30))  # strån längs slingorna
    elif kind == "skin":
        tex = mul(tex, mul_add(noise(25.0, 2.0), 0.04))

    final = N.new("ShaderNodeMix")
    final.data_type = "RGBA"
    final.blend_type = "MULTIPLY"
    final.inputs["Factor"].default_value = 1.0
    L.new(shaded.outputs[2], final.inputs[6])
    comb = N.new("ShaderNodeCombineColor")
    for k in range(3):
        L.new(tex, comb.inputs[k])
    L.new(comb.outputs[0], final.inputs[7])
    L.new(final.outputs[2], em.inputs["Color"])

    it = N.new("ShaderNodeTexImage")
    it.image = img
    N.active = it
    for n in N:
        n.select = False
    it.select = True
    return m


def _unwrap(ob):
    vl = bpy.context.view_layer
    for o in vl.objects:
        o.select_set(False)
    ob.select_set(True)
    vl.objects.active = ob
    while ob.data.uv_layers:
        ob.data.uv_layers.remove(ob.data.uv_layers[0])
    ob.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.01, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake_object(ob, res):
    _unwrap(ob)
    name = "Tex_" + ob.name.replace("Char", "")
    img = bpy.data.images.get(name)
    if img:
        bpy.data.images.remove(img)
    img = bpy.data.images.new(name, res, res, alpha=False)
    srcs = [s.material for s in ob.material_slots]
    bakes = [_bake_material(m, img) for m in srcs]
    for s, b in zip(ob.material_slots, bakes):
        s.material = b
    bpy.ops.object.bake(type="EMIT", margin=6, use_clear=True)
    os.makedirs(TEX_DIR, exist_ok=True)
    img.filepath_raw = os.path.join(TEX_DIR, name + ".png")
    img.file_format = "PNG"
    img.save()
    # Ett enda material med den bakade bilden.
    tm = bpy.data.materials.get("CharTex_" + ob.name) or bpy.data.materials.new("CharTex_" + ob.name)
    tm.use_nodes = True
    nt = tm.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 1.0
    it = nt.nodes.new("ShaderNodeTexImage")
    it.image = img
    nt.links.new(it.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(bsdf.outputs[0], out.inputs["Surface"])
    ob.data.materials.clear()
    ob.data.materials.append(tm)
    for p in ob.data.polygons:
        p.material_index = 0
    for b in bakes:
        bpy.data.materials.remove(b)
    return img.filepath_raw


class isolated:
    """Bara karaktären (och brädan) syns för rendern medan vi bakar: mindre BVH, ingen miljö-AO."""

    def __enter__(self):
        keep = set(bpy.data.collections["Character"].all_objects) | set(bpy.data.collections["Skateboard"].all_objects)
        self.saved = [(o, o.hide_render) for o in bpy.context.scene.objects if o not in keep]
        for o, _ in self.saved:
            o.hide_render = True
        sc = bpy.context.scene
        self.engine = sc.render.engine
        sc.render.engine = "CYCLES"
        sc.cycles.samples = 8
        sc.cycles.device = "GPU"
        sc.render.bake.target = "IMAGE_TEXTURES"
        self.arm = bpy.data.objects[RIG]
        self.arm.data.pose_position = "REST"
        self.coll = bpy.data.collections["Character"]
        self.was_hidden = self.coll.hide_render
        self.coll.hide_render = False
        return self

    def __exit__(self, *a):
        for o, h in self.saved:
            o.hide_render = h
        bpy.context.scene.render.engine = self.engine
        self.arm.data.pose_position = "POSE"
        self.coll.hide_render = self.was_hidden


def bake_list():
    arm = bpy.data.objects[RIG]
    return [ob.name for ob in arm.children
            if ob.type == "MESH" and ob.name.startswith("Char") and ob.name not in SKIP]


def bake_character(names=None):
    done = {}
    with isolated():
        for nm in names or bake_list():
            ob = bpy.data.objects[nm]
            done[nm] = bake_object(ob, 1024 if nm in BIG else 512)
    return done


def _old_bake_character():
    sc = bpy.context.scene
    prev_engine = sc.render.engine
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 16
    sc.cycles.device = "GPU" if bpy.context.preferences.addons.get("cycles") else "CPU"
    sc.render.bake.target = "IMAGE_TEXTURES"
    arm = bpy.data.objects[RIG]
    arm.data.pose_position = "REST"
    coll = bpy.data.collections["Character"]
    was_hidden = coll.hide_render
    coll.hide_render = False
    done = {}
    try:
        for ob in list(arm.children):
            if ob.type != "MESH" or ob.name in SKIP or not ob.name.startswith("Char"):
                continue
            done[ob.name] = bake_object(ob, 1024 if ob.name in BIG else 512)
    finally:
        arm.data.pose_position = "POSE"
        coll.hide_render = was_hidden
        sc.render.engine = prev_engine
    return done
