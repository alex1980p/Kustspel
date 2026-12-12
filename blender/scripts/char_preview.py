"""Förhandsbild av karaktären: kamera snett bakifrån / framifrån / från sidan."""
import bpy, math
from mathutils import Vector


def preview(path, view="back34", res=(900, 1100), focus=(0, 0, 0.95), dist=2.6, lens=60):
    sc = bpy.context.scene
    arm = bpy.data.objects["CharacterRig"]
    c = arm.matrix_world @ Vector(focus)
    angles = {"back34": (205, 12), "front34": (25, 8), "side": (90, 5), "back": (180, 10),
              "front": (0, 5), "top": (200, 55)}
    az, el = angles[view]
    a, e = math.radians(az), math.radians(el)
    # Riggens framåt = +Y. az 0 = framifrån.
    d = Vector((math.sin(a) * math.cos(e), math.cos(a) * math.cos(e), math.sin(e)))
    cam = bpy.data.objects.get("CharPreviewCam")
    if cam is None:
        cam = bpy.data.objects.new("CharPreviewCam", bpy.data.cameras.new("CharPreviewCam"))
        sc.collection.objects.link(cam)
    cam.data.lens = lens
    cam.location = c + d * dist
    cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
    old = sc.camera
    ox, oy, op = sc.render.resolution_x, sc.render.resolution_y, sc.render.filepath
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = path
    # Rendera bara karaktären (+ skateboarden och ljus).
    keep = set(bpy.data.collections["Character"].all_objects)
    if "Skateboard" in bpy.data.collections:
        keep |= set(bpy.data.collections["Skateboard"].all_objects)
    hidden = []
    colls = [c for c in bpy.data.collections if c.name in ("Character", "Skateboard") and c.hide_render]
    for c in colls:
        c.hide_render = False
    for o in sc.objects:
        if o.type not in ("LIGHT", "CAMERA") and o not in keep and not o.hide_render:
            o.hide_render = True
            hidden.append(o)
    try:
        bpy.ops.render.render(write_still=True)
    finally:
        for o in hidden:
            o.hide_render = False
        for c in colls:
            c.hide_render = True
    sc.camera = old
    sc.render.resolution_x, sc.render.resolution_y, sc.render.filepath = ox, oy, op
    return path
