"""Trick- och bromsanimationer för skateåkaren (CharacterRig).

Kör i Blender:  import bpy; exec(open(".../char_tricks.py").read()); build_all(); export_character()

Poserna sätts i armaturens rum (Blender: +Y = framåt längs brädan, +Z = upp, +X = höger),
så att varje pose beskrivs som "höften 14 cm ner, överkroppen 15 grader framåt, armarna upp".
Fötterna styrs av IK-målen foot_ik.L (fram) och foot_ik.R (bak). Brädans däck ligger vid z ~ 0.

Spelets tidtagning (scripts/player.gd) bygger på samma bildrutor:
  TAKEOFF = 5, LAND = 21, LENGTH = 30 (30 fps)
"""
import math
import bpy
from mathutils import Matrix, Vector

RIG = "CharacterRig"
FPS = 30
OUT = "/Users/alexanderpinto/Desktop/Kustspel/models/character.glb"

ORDER = ["hips", "spine", "chest", "neck", "head", "upper_arm.L", "forearm.L", "upper_arm.R",
         "forearm.R", "foot_ik.L", "foot_ik.R"]


def _rig():
    return bpy.data.objects[RIG]


def _reset(arm):
    for pb in arm.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.scale = (1, 1, 1)
    bpy.context.view_layer.update()


def _rot(arm, bone, axis, ang):
    """Vrid benet kring en axel i armaturens rum, runt benets egen led."""
    if abs(ang) < 1e-6:
        return
    pb = arm.pose.bones[bone]
    m = pb.matrix.copy()
    piv = m.translation.copy()
    pb.matrix = Matrix.Translation(piv) @ Matrix.Rotation(ang, 4, axis) @ Matrix.Translation(-piv) @ m
    bpy.context.view_layer.update()


def _move(arm, bone, d):
    pb = arm.pose.bones[bone]
    m = pb.matrix.copy()
    pb.matrix = Matrix.Translation(Vector(d)) @ m
    bpy.context.view_layer.update()


def pose(arm, p):
    """p: dict med
        hips (dx,dy,dz), hips_roll (vrid kring framåtaxeln), twist (kring Z)
        lean (överkropp framåt, rad), side (överkropp åt sidan), look (huvud ner, rad)
        armL / armR (lyft, rad), armL_fwd / armR_fwd (framåt, rad), elbow (böj)
        footL / footR (dx,dy,dz), footL_pitch / footR_pitch, footL_roll / footR_roll
    """
    _reset(arm)
    X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
    _move(arm, "hips", p.get("hips", (0, 0, 0)))
    _rot(arm, "hips", Y, p.get("hips_roll", 0.0))
    _rot(arm, "hips", Z, p.get("twist", 0.0))
    lean = p.get("lean", 0.0)
    _rot(arm, "spine", X, -lean * 0.45)
    _rot(arm, "chest", X, -lean * 0.55)
    _rot(arm, "chest", Y, p.get("side", 0.0))
    # Huvudet håller blicken: kompenserar lutningen, plus egen nick.
    _rot(arm, "neck", X, lean * 0.5 - p.get("look", 0.0) * 0.5)
    _rot(arm, "head", X, lean * 0.3 - p.get("look", 0.0) * 0.5)
    _rot(arm, "upper_arm.L", Y, p.get("armL", 0.0))
    _rot(arm, "upper_arm.L", Z, p.get("armL_fwd", 0.0))
    _rot(arm, "forearm.L", Z, p.get("elbow", 0.0))
    _rot(arm, "upper_arm.R", Y, -p.get("armR", 0.0))
    _rot(arm, "upper_arm.R", Z, -p.get("armR_fwd", 0.0))
    _rot(arm, "forearm.R", Z, -p.get("elbow", 0.0))
    for side in ("L", "R"):
        b = "foot_ik." + side
        _move(arm, b, p.get("foot" + side, (0, 0, 0)))
        _reach(arm, side)
        _rot(arm, b, X, p.get("foot%s_pitch" % side, 0.0))
        _rot(arm, b, Y, p.get("foot%s_roll" % side, 0.0))


def _reach(arm, side, limit=0.95):
    """Benet kan inte sträckas längre än det är: drar fotmålet mot höften så att knät
    alltid har en liten böj (ingen översträckning eller glipa vid knät)."""
    thigh = arm.pose.bones["thigh." + side]
    shin = arm.pose.bones["shin." + side]
    length = thigh.bone.length + shin.bone.length
    hip = thigh.head.copy()
    ik = arm.pose.bones["foot_ik." + side]
    foot = ik.head.copy()
    d = foot - hip
    if d.length > length * limit:
        target = hip + d.normalized() * length * limit
        _move(arm, "foot_ik." + side, target - foot)


def _key(arm, frame):
    for pb in arm.pose.bones:
        pb.keyframe_insert("location", frame=frame)
        pb.keyframe_insert("rotation_quaternion", frame=frame)


def make_action(name, keys, loop=False):
    arm = _rig()
    if arm.animation_data is None:
        arm.animation_data_create()
    old = bpy.data.actions.get(name)
    if old:
        bpy.data.actions.remove(old)
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    for frame, p in keys:
        pose(arm, p)
        _key(arm, frame)
    # Mjuka kurvor (bezier) och, för loopar, samma första/sista pose.
    for layer in act.layers:
        for strip in layer.strips:
            for cb in strip.channelbags:
                for fc in cb.fcurves:
                    for k in fc.keyframe_points:
                        k.interpolation = "BEZIER"
                        k.easing = "AUTO"
    act.frame_range = (keys[0][0], keys[-1][0])
    act.use_frame_range = True
    arm.animation_data.action = None
    _reset(arm)
    return act


# ------------------------------------------------------------------ poser

N = {"hips": (0, -0.01, -0.02), "lean": 0.05, "armL": 0.15, "armR": 0.15, "elbow": 0.15}


def P(**kw):
    d = dict(N)
    d.update(kw)
    return d


def _air_arms(a=0.75):
    return dict(armL=a, armR=a * 0.9, armL_fwd=0.25, armR_fwd=-0.15, elbow=0.35)


def ollie_keys(kind="ollie"):
    k = []
    k.append((0, P()))
    # Laddar: sjunker ihop, tyngden fram, armarna ner och lite bakåt.
    k.append((4, P(hips=(0, 0.02, -0.15), lean=0.32, armL=0.05, armR=0.05, armL_fwd=-0.25, armR_fwd=0.25,
                   elbow=0.25, look=0.15)))
    # Pop: sträcker ut benen, bakre foten smäller ner tailen, främre foten glider upp mot noset.
    pop = P(hips=(0, 0.0, -0.03), lean=0.18, footR=(0, 0, -0.035), footR_pitch=-0.15,
            footL=(0, 0.06, 0.03), footL_pitch=0.25, look=0.25, **_air_arms(0.45))
    if kind == "kickflip":
        # Främre foten drar snett framåt-ut över kanten -> flickar brädan.
        pop.update(footL=(-0.12, 0.13, 0.07), footL_roll=-0.35, footL_pitch=0.35)
    if kind == "shoveit":
        # Bakre foten skopar tailen åt sidan.
        pop.update(footR=(0.13, -0.03, 0.0), footR_roll=0.25)
    k.append((6, pop))
    if kind == "ollie":
        # Drar upp knäna (= höften sjunker mot fötterna), armarna ut för balans.
        k.append((10, P(hips=(0, 0.0, -0.13), lean=0.2, footL=(0, 0.02, 0.0), look=0.3, **_air_arms(0.7))))
        k.append((15, P(hips=(0, 0.0, -0.16), lean=0.22, look=0.35, **_air_arms(0.8))))
    else:
        # Fötterna svävar över brädan medan den snurrar under, blicken ner på brädan.
        hover = P(hips=(0, 0.0, -0.05), lean=0.28, footL=(-0.05, 0.03, 0.13), footR=(0.03, -0.02, 0.11),
                  footL_pitch=0.15, footR_pitch=-0.1, look=0.55, **_air_arms(0.85))
        k.append((10, hover))
        hover2 = dict(hover)
        hover2.update(hips=(0, 0.0, -0.08), footL=(-0.03, 0.02, 0.1), footR=(0.02, -0.02, 0.09))
        k.append((14, hover2))
        # Fångar brädan med fötterna.
        k.append((17, P(hips=(0, 0.0, -0.12), lean=0.24, footL=(0, 0, 0.02), footR=(0, 0, 0.02),
                        look=0.45, **_air_arms(0.7))))
    # Sträcker ut benen inför landningen.
    k.append((19, P(hips=(0, 0.0, -0.07), lean=0.18, look=0.2, **_air_arms(0.55))))
    # Landar: stöter av i knäna, armarna sjunker, liten svikt.
    k.append((21, P(hips=(0, 0.0, -0.1), lean=0.22, armL=0.4, armR=0.35, elbow=0.25)))
    k.append((24, P(hips=(0, 0.02, -0.18), lean=0.34, armL=0.25, armR=0.2, armL_fwd=0.15, elbow=0.3, look=0.1)))
    k.append((27, P(hips=(0, 0.0, -0.06), lean=0.12, armL=0.2, armR=0.2)))
    k.append((30, P()))
    return k


def brake_keys():
    # Fotbroms: tyngden på främre foten, bakre foten släpar i asfalten bakom brädan.
    # Främre benet bär och böjer djupt, höften över främre foten. Bakre benet sträcks snett
    # bakåt-ut och sulan (tårna/hälen) släpar platt mot asfalten bakom brädan.
    base = dict(hips=(0.04, 0.07, -0.2), hips_roll=-0.05, twist=0.12, lean=0.3, side=-0.05,
                footR=(0.13, -0.11, -0.165), footR_pitch=0.12, footR_roll=0.08,
                armL=0.45, armR=0.55, armL_fwd=0.35, armR_fwd=-0.1, elbow=0.4, look=0.05)
    k = []
    for i, f in enumerate((0, 5, 10, 15, 20)):
        p = P(**base)
        j = 0.012 * math.sin(i * 2.1) if f not in (0, 20) else 0.0     # vibrationer från foten mot asfalten
        p["hips"] = (base["hips"][0], base["hips"][1], base["hips"][2] + j)
        p["armR"] = base["armR"] + 4 * j
        k.append((f, p))
    return k


def tuck_keys():
    # Aerodynamisk hukning: djupt nere i knäna, bröstet nästan vågrätt över låren,
    # armarna intryckta bakåt längs kroppen, blicken framåt längs vägen.
    base = dict(hips=(0, -0.04, -0.27), lean=0.95, look=-0.55,
                armL=0.0, armR=-0.6, armL_fwd=1.2, armR_fwd=1.0, elbow=0.25)
    k = []
    for f, j in ((0, 0.0), (15, 1.0), (30, 0.0)):
        p = P(**base)
        # Liten andning/vibration från vägen.
        p["hips"] = (0, -0.04, -0.27 + 0.008 * j)
        p["lean"] = 0.95 - 0.02 * j
        k.append((f, p))
    return k


def grind_keys(kind):
    # Grinds: brädan vrids/lutas i spelet (hela åkaren följer med), här bara kroppens balans.
    # Knäna böjda, armarna ute och små balansrörelser fram och tillbaka (loopas pingpong).
    if kind == "5050":
        base = dict(hips=(0, 0.0, -0.12), lean=0.22, look=0.35, armL=0.5, armR=0.45,
                    armL_fwd=0.15, armR_fwd=-0.1, elbow=0.3)
    elif kind == "boardslide":
        base = dict(hips=(0, 0.0, -0.15), lean=0.14, look=0.25, twist=0.1, armL=0.6, armR=0.55,
                    armL_fwd=0.35, armR_fwd=0.3, elbow=0.25)
    else:  # feeble: tyngden på bakre foten (truck på räcket), främre benet böjt över kanten
        base = dict(hips=(0.02, -0.07, -0.13), hips_roll=0.06, side=-0.08, twist=-0.15, lean=0.25,
                    look=0.4, armL=0.4, armR=0.6, armL_fwd=0.55, armR_fwd=-0.25, elbow=0.35,
                    footL=(0, 0.0, 0.015), footL_pitch=0.08)
    k = []
    for f, w in ((0, -1.0), (10, 0.3), (20, 1.0)):
        p = P(**base)
        p["hips_roll"] = base.get("hips_roll", 0.0) + 0.05 * w
        p["armL"] = base["armL"] + 0.18 * w
        p["armR"] = base["armR"] - 0.18 * w
        p["side"] = base.get("side", 0.0) - 0.04 * w
        k.append((f, p))
    return k


def build_all():
    acts = {
        "ollie": make_action("ollie", ollie_keys("ollie")),
        "kickflip": make_action("kickflip", ollie_keys("kickflip")),
        "shoveit": make_action("shoveit", ollie_keys("shoveit")),
        "brake": make_action("brake", brake_keys(), loop=True),
        "tuck": make_action("tuck", tuck_keys(), loop=True),
        "grind_5050": make_action("grind_5050", grind_keys("5050"), loop=True),
        "grind_boardslide": make_action("grind_boardslide", grind_keys("boardslide"), loop=True),
        "grind_feeble": make_action("grind_feeble", grind_keys("feeble"), loop=True),
    }
    return {k: list(v.frame_range) for k, v in acts.items()}


def export_character():
    arm = _rig()
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    for c in arm.children:
        c.select_set(True)
    bpy.context.view_layer.objects.active = arm
    arm.animation_data.action = None
    bpy.ops.export_scene.gltf(
        filepath=OUT, export_format="GLB", use_selection=True, export_apply=True,
        export_yup=True, export_animations=True, export_animation_mode="ACTIONS",
        export_force_sampling=True, export_def_bones=True, export_skins=True,
        export_optimize_animation_size=False, export_frame_range=False)
    return OUT
