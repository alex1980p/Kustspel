# Kör i Blender efter tex_bake.py (med kustspel_modeller.blend öppen):
#   exec(open("/Users/alexanderpinto/Desktop/Kustspel/blender/scripts/tex_apply.py").read())
#   apply_all()        # UV-mappar husen och kopplar in texturerna på materialen
#   export_modules()   # exporterar om models/houses/house_module_a..e.glb
# Säker att köra flera gånger: tidigare inkoppling ersätts och grundfärgen behålls.
# UV-mappar husen (världsskala, plan projektion per yta) och kopplar in de bakade
# texturerna på puts-, tegel- och plåtmaterialen, så att de följer med i .glb-exporten.
import bpy, bmesh, os
from mathutils import Vector

TEX = "/Users/alexanderpinto/Desktop/Kustspel/textures"
MODELS = "/Users/alexanderpinto/Desktop/Kustspel/models/houses"
METERS_PER_TILE = 2.0

GROUPS = {   # materialprefix -> texturnamn
    "Env_Wall": "plaster",
    "Env_Tile": "roof_tiles",
    "Env_Metal": "roof_metal",
}


def tex_for(mat_name):
    for pre, tex in GROUPS.items():
        if mat_name.startswith(pre):
            return tex
    return None


def unwrap(obj):
    me = obj.data
    bm = bmesh.new()
    bm.from_mesh(me)
    uv = bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")
    up = Vector((0, 0, 1))
    for f in bm.faces:
        n = f.normal
        if abs(n.z) > 0.95:
            ua, va = Vector((1, 0, 0)), Vector((0, 1, 0))
        else:
            ua = up.cross(n).normalized()
            va = n.cross(ua).normalized()   # pekar alltid uppåt längs ytan (uppför taket)
        for lp in f.loops:
            p = lp.vert.co
            lp[uv].uv = (p.dot(ua) / METERS_PER_TILE, p.dot(va) / METERS_PER_TILE)
    bm.to_mesh(me)
    bm.free()
    me.uv_layers.active = me.uv_layers["UVMap"]


def load_img(name, non_color):
    path = os.path.join(TEX, name + ".png")
    img = bpy.data.images.get(name + ".png")
    if img is None:
        img = bpy.data.images.load(path)
    else:
        img.reload()
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    return img


def hook_material(mat, tex):
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    # Ta bort tidigare inkoppling (om skriptet körs igen), behåll grundfärgen.
    for n in list(nt.nodes):
        if n.get("kust_tex"):
            nt.nodes.remove(n)
    base = mat.get("kust_base_color")
    if base is None:
        base = list(bsdf.inputs["Base Color"].default_value)
        mat["kust_base_color"] = base
    bsdf.inputs["Base Color"].default_value = base

    img = nt.nodes.new("ShaderNodeTexImage"); img["kust_tex"] = 1
    img.image = load_img(tex + "_albedo", False)
    img.location = (-700, 300)
    mix = nt.nodes.new("ShaderNodeMix"); mix["kust_tex"] = 1
    mix.data_type = "RGBA"; mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 1.0
    mix.inputs[7].default_value = base
    mix.location = (-350, 300)
    nt.links.new(img.outputs["Color"], mix.inputs[6])
    nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])

    nimg = nt.nodes.new("ShaderNodeTexImage"); nimg["kust_tex"] = 1
    nimg.image = load_img(tex + "_normal", True)
    nimg.location = (-700, -100)
    nmap = nt.nodes.new("ShaderNodeNormalMap"); nmap["kust_tex"] = 1
    nmap.location = (-350, -100)
    nt.links.new(nimg.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])


def apply_all():
    rep = {"objects": [], "materials": []}
    for cname in ("Env_Houses", "Env_HousesVar"):
        for o in bpy.data.collections[cname].all_objects:
            if o.type == "MESH" and o.name.startswith("House"):
                unwrap(o)
                rep["objects"].append(o.name)
    for m in bpy.data.materials:
        t = tex_for(m.name)
        if t and m.use_nodes:
            hook_material(m, t)
            rep["materials"].append(m.name)
    return rep


def export_modules():
    out = {}
    for letter in "ABCDE":
        root = bpy.data.objects.get("HouseModule" + letter)
        if root is None:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        root.select_set(True)
        for c in root.children_recursive:
            c.select_set(True)
        bpy.context.view_layer.objects.active = root
        path = os.path.join(MODELS, "house_module_%s.glb" % letter.lower())
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                                  export_apply=True, export_yup=True, export_animations=False,
                                  export_image_format="AUTO", export_tangents=True)
        out[letter] = os.path.getsize(path)
    return out
