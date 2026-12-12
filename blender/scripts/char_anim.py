"""Åkanimationer + levande hår för skateåkaren (CharacterRig).

Kör i Blender (efter char_build: build_character, build_rig_extras, skin_character):
    exec(open(".../char_tricks.py").read()); exec(open(".../char_anim.py").read())
    build_all_animations()

Loopar (samma längd och fas, så att Godots BlendSpace1D kan blanda dem mjukt):
    cruise       – mjuk fjädring i knän/höfter, armbalans, andning, huvudet spanar längs kusten
    lean_left    – hela kroppen lutar in i vänstersväng från anklar/höfter, armarna motbalanserar
    lean_right   – spegelvänt
Engångs:
    push         – bakre foten sätts i asfalten och skjuter ifrån, främre knät böjs

Alla kurvor är Bézier; looparna har cykliska F-kurvor (Cycles-modifier) så att handtagen
blir mjuka även över skarven. Håret (hair.*) och remändarna (strap.*) får sekundärrörelse
(overlapping action) i ALLA animationer: topparna släpar efter i förskjutna vågor, dras bakåt
av fartvinden och svänger utåt i kurvorna.
"""
import math
import bpy
from mathutils import Matrix, Quaternion, Vector

LOOP = 120            # 4 s vid 30 fps
PUSH_LEN = 40
TAU = math.pi * 2


# ------------------------------------------------------------------ pose-tillägg

def pose_ex(arm, p):
    """char_tricks.pose + andning, huvudvridning, axlar och tår."""
    pose(arm, p)
    X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
    br = p.get("breath", 0.0)
    _rot(arm, "spine", X, -br * 0.4)
    _rot(arm, "chest", X, -br * 0.6)
    _rot(arm, "neck", X, br * 0.5)          # huvudet håller blicken medan bröstet andas
    turn = p.get("turn", 0.0)
    _rot(arm, "neck", Z, turn * 0.4)
    _rot(arm, "head", Z, turn * 0.6)
    _rot(arm, "head", Y, p.get("tilt", 0.0))
    _rot(arm, "shoulder.L", Y, p.get("shrugL", 0.0))
    _rot(arm, "shoulder.R", Y, -p.get("shrugR", 0.0))
    for side in ("L", "R"):
        tb = p.get("toe" + side, 0.0)
        if tb:
            _rot(arm, "toe." + side, X, tb)
    apply_root(arm, p)


GROUND_Z = -0.137     # asfalten i armaturens rum (däcket = 0)

# Kontaktpunkter för fallet: (ben, "head"/"tail", radie) – den lägsta landar på asfalten.
CONTACTS = [("hand.L", "tail", 0.03), ("hand.R", "tail", 0.03), ("shin.L", "head", 0.055),
            ("shin.R", "head", 0.055), ("toe.L", "tail", 0.03), ("toe.R", "tail", 0.03),
            ("foot.L", "head", 0.06), ("foot.R", "head", 0.06), ("hips", "head", 0.11),
            ("chest", "head", 0.13), ("chest", "tail", 0.12), ("head", "tail", 0.1),
            ("forearm.L", "head", 0.04), ("forearm.R", "head", 0.04)]


def apply_root(arm, p):
    """Hela kroppen (inkl. IK-fötterna) flyttas/vrids via root-benet runt fötterna."""
    loc = Vector(p.get("root", (0, 0, 0)))
    pitch, roll, yaw = p.get("root_pitch", 0.0), p.get("root_roll", 0.0), p.get("root_yaw", 0.0)
    if loc.length < 1e-6 and abs(pitch) + abs(roll) + abs(yaw) < 1e-6:
        return
    pb = arm.pose.bones["root"]
    rot = (Matrix.Rotation(yaw, 4, "Z") @ Matrix.Rotation(roll, 4, "Y") @ Matrix.Rotation(-pitch, 4, "X"))
    pb.matrix = Matrix.Translation(loc) @ rot @ pb.bone.matrix_local
    bpy.context.view_layer.update()
    if p.get("ground"):
        low = min((getattr(arm.pose.bones[b], ht).z - r) for b, ht, r in CONTACTS)
        dz = GROUND_Z - low
        pb.matrix = Matrix.Translation(loc + Vector((0, 0, dz))) @ rot @ pb.bone.matrix_local
        bpy.context.view_layer.update()


def make_action_ex(name, keys, loop=False):
    """Som char_tricks.make_action, men med pose_ex och cykliska kurvor för loopar."""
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
        pose_ex(arm, p)
        _key(arm, frame)
    _finish_curves(act, loop)
    act.frame_range = (keys[0][0], keys[-1][0])
    act.use_frame_range = True
    act.use_cyclic = loop
    arm.animation_data.action = None
    _reset(arm)
    return act


def _fcurves(act):
    out = []
    for layer in act.layers:
        for strip in layer.strips:
            for cb in strip.channelbags:
                out.append(cb)
    return out


def _finish_curves(act, loop):
    for cb in _fcurves(act):
        for fc in cb.fcurves:
            for k in fc.keyframe_points:
                k.interpolation = "BEZIER"
                k.handle_left_type = "AUTO_CLAMPED"
                k.handle_right_type = "AUTO_CLAMPED"
            if loop and not any(m.type == "CYCLES" for m in fc.modifiers):
                fc.modifiers.new("CYCLES")
            fc.update()


# ------------------------------------------------------------------ åkposer

def ride(t, steer=0.0):
    """Åkpose vid fas t (0..1 över LOOP). steer: -1 = vänstersväng, +1 = högersväng."""
    w = TAU * t
    # Små ojämnheter i asfalten: periodisk summa (loopar sömlöst).
    bump = 0.6 * math.sin(2 * w) + 0.4 * math.sin(3 * w + 1.0) + 0.25 * math.sin(7 * w + 2.0)
    sway = math.sin(w)
    s = steer
    a = abs(s)
    p = P(
        hips=(0.07 * s, -0.01, -0.045 - 0.012 * bump - 0.035 * a),
        hips_roll=0.025 * sway + 0.13 * s,          # hela kroppen lutar in i kurvan från fötterna
        twist=0.03 * math.sin(w + 0.4) - 0.06 * s,
        lean=0.10 + 0.015 * bump + 0.04 * a,
        side=-0.05 * s,                              # överkroppen motbalanserar lätt
        breath=0.022 * math.sin(4 * w),              # lugn andning
        look=0.04,
        turn=0.12 + 0.2 * math.sin(w - 0.8) + 0.04 * math.sin(3 * w) - 0.38 * s,   # spanar längs kusten / in i svängen
        tilt=0.03 * math.sin(w + 1.3) + 0.07 * s,    # håller horisonten
        armL=-0.32 + 0.07 * math.sin(w + 0.6) + 0.03 * math.sin(3 * w) + 0.42 * max(0.0, s) - 0.22 * max(0.0, -s),
        armR=-0.36 + 0.07 * math.sin(w + 2.3) + 0.03 * math.sin(3 * w + 1) + 0.42 * max(0.0, -s) - 0.22 * max(0.0, s),
        armL_fwd=-0.12 + 0.06 * math.sin(w + 1.0) - 0.25 * max(0.0, -s) + 0.1 * max(0.0, s),
        armR_fwd=0.04 + 0.06 * math.sin(w + 2.5) - 0.25 * max(0.0, s) + 0.1 * max(0.0, -s),
        elbow=-0.32 + 0.04 * math.sin(w + 1.7),
        shrugL=0.02 * math.sin(4 * w) + 0.06 * max(0.0, s),
        shrugR=0.02 * math.sin(4 * w) + 0.06 * max(0.0, -s),
    )
    return p


def ride_keys(steer):
    step = 5
    return [(f, ride((f % LOOP) / LOOP, steer)) for f in range(0, LOOP + 1, step)]


GROUND = -0.137       # fotledens höjd när sulan står på asfalten (relativt däcket)


def push_keys():
    k = []

    def at(f, **kw):
        p = ride(f / LOOP)
        p.update(kw)
        k.append((f, p))

    at(0)
    # Tyngden fram på främre foten, bakre foten lyfter av brädan.
    at(6, hips=(0.0, 0.02, -0.09), lean=0.2, footR=(0.06, 0.03, 0.06), footR_pitch=0.08,
       armL_fwd=-0.3, armR_fwd=0.25, look=0.1)
    # Sätter i foten mjukt bredvid brädan, främre knät böjs.
    at(11, hips=(0.01, 0.045, -0.15), lean=0.27, footR=(0.17, 0.15, GROUND + 0.01), footR_pitch=0.02,
       armL_fwd=-0.35, armR_fwd=0.3, armL=-0.25, armR=-0.3, look=0.12)
    at(14, hips=(0.01, 0.05, -0.16), lean=0.29, footR=(0.18, 0.09, GROUND), armL_fwd=-0.25, armR_fwd=0.2)
    # Skjuter ifrån bakåt längs asfalten.
    at(19, hips=(0.01, 0.055, -0.155), lean=0.28, footR=(0.18, -0.08, GROUND), armL_fwd=0.0, armR_fwd=0.0)
    at(23, hips=(0.01, 0.05, -0.14), lean=0.26, footR=(0.18, -0.19, GROUND + 0.02), footR_pitch=-0.4, toeR=0.35,
       armL_fwd=0.2, armR_fwd=-0.25)
    # Lyfter foten och för den tillbaka upp på brädan.
    at(28, hips=(0.0, 0.03, -0.1), lean=0.2, footR=(0.13, -0.12, -0.035), footR_pitch=-0.12,
       armL_fwd=0.1, armR_fwd=-0.12)
    at(34, hips=(0.0, 0.01, -0.06), lean=0.14, footR=(0.04, -0.01, 0.035), footR_pitch=0.04)
    at(40)
    return k


def fall_keys(s):
    """Vurpa: brädan tvärstannar mot kanten, hon kastas framåt, tar emot sig med händer och
    knän, rullar över på sidan och sätter sig upp. s = +1 (krock åt höger) / -1 (vänster)."""
    k = []

    def at(f, **kw):
        p = ride(0.0)
        p.update(kw)
        k.append((f, p))

    at(0)
    # Smällen: fötterna fastnar, överkroppen far framåt, armarna upp, blicken upp.
    at(4, root=(0.0, 0.05, 0.0), root_pitch=0.35, hips=(0, 0.05, -0.1), lean=0.5, look=-0.3,
       armL=0.6, armR=0.6, armL_fwd=-0.6, armR_fwd=-0.6, elbow=0.2)
    # I luften: kastad framåt, armarna sträcks fram, benen släpar efter.
    at(9, root=(0.05 * s, 0.35, 0.12), root_pitch=0.95, root_roll=0.15 * s, hips=(0, 0.0, -0.12),
       lean=0.3, look=-0.5, armL=0.2, armR=0.2, armL_fwd=-1.3, armR_fwd=-1.3, elbow=-0.2,
       footL=(0, -0.1, 0.12), footR=(0, -0.05, 0.15))
    at(14, root=(0.1 * s, 0.6, 0.0), root_pitch=1.25, root_roll=0.2 * s, hips=(0, 0.0, -0.14),
       lean=0.25, look=-0.6, armL=-0.3, armR=-0.3, armL_fwd=-1.2, armR_fwd=-1.2, elbow=-0.25,
       footL=(0, -0.2, 0.2), footR=(0, -0.15, 0.2))
    # Händer och knän i asfalten – armarna tar emot.
    at(18, root=(0.12 * s, 0.85, 0.0), root_pitch=1.35, root_roll=0.25 * s, hips=(0, 0.0, -0.2),
       lean=0.35, look=-0.3, armL=-0.6, armR=-0.6, armL_fwd=-1.0, armR_fwd=-1.0, elbow=-0.6,
       footL=(0, -0.35, 0.25), footR=(0, -0.3, 0.25), ground=True)
    # Farten rullar henne över på sidan, ihopkrupen.
    at(25, root=(0.18 * s, 1.15, 0.0), root_pitch=1.45, root_roll=1.25 * s, root_yaw=0.3 * s,
       hips=(0, 0.0, -0.25), lean=0.6, look=0.4, armL=-0.8, armR=-0.8, armL_fwd=-0.6, armR_fwd=-0.6,
       elbow=-0.9, footL=(0, -0.25, 0.35), footR=(0, -0.2, 0.3), ground=True)
    at(33, root=(0.22 * s, 1.35, 0.0), root_pitch=1.45, root_roll=1.5 * s, root_yaw=0.45 * s,
       hips=(0, 0.0, -0.18), lean=0.3, look=0.2, armL=-0.5, armR=0.2, armL_fwd=-0.8, armR_fwd=-0.8,
       elbow=-0.5, footL=(0, -0.15, 0.2), footR=(0.05, -0.25, 0.15), ground=True)
    # Häver sig upp på armarna …
    at(44, root=(0.24 * s, 1.45, 0.0), root_pitch=0.7, root_roll=0.7 * s, root_yaw=0.5 * s,
       hips=(0, 0.0, -0.55), lean=0.2, look=0.3, armL=-0.9, armR=-0.9, armL_fwd=0.4, armR_fwd=0.4,
       elbow=0.0, footL=(0, 0.25, -0.05), footR=(0.05, 0.2, -0.05), ground=True)
    # … och blir sittande på asfalten, benen framåt, lutad bakåt på händerna.
    sit = dict(root=(0.25 * s, 1.5, 0.0), root_pitch=0.0, root_roll=0.05 * s, root_yaw=0.5 * s,
               hips=(0, -0.12, -0.8), lean=-0.3, look=0.3, turn=-0.3 * s, tilt=0.1 * s,
               armL=-1.1, armR=-1.1, armL_fwd=0.75, armR_fwd=0.75, elbow=0.0,
               footL=(-0.07, 0.62, -0.26), footR=(0.12, 0.5, -0.27), ground=True)
    at(54, **sit)
    sit2 = dict(sit)
    sit2.update(look=0.15, turn=-0.45 * s, breath=0.03, shrugL=0.05, shrugR=0.05)
    at(70, **sit2)
    return k


# ------------------------------------------------------------------ hår och remmar

# Hur håret beter sig per animation: wind = fartvindens styrka, side = svängens utåtdrag,
# cycles = antal gungvågor över klippet (heltal för loopar), air = (från, till) svävfas.
SECONDARY = {
    "cruise": dict(wind=1.0, side=0.0, cycles=4),
    "lean_left": dict(wind=1.0, side=1.0, cycles=4),
    "lean_right": dict(wind=1.0, side=-1.0, cycles=4),
    "push": dict(wind=0.8, side=0.0, cycles=2),
    "brake": dict(wind=0.6, side=0.0, cycles=2, forward=0.3),
    "tuck": dict(wind=1.4, side=0.0, cycles=3),
    "ollie": dict(wind=1.0, side=0.0, cycles=1, air=(5, 21)),
    "kickflip": dict(wind=1.0, side=0.0, cycles=1, air=(5, 21)),
    "shoveit": dict(wind=1.0, side=0.0, cycles=1, air=(5, 21)),
    "grind_5050": dict(wind=1.0, side=0.0, cycles=1),
    "grind_boardslide": dict(wind=0.9, side=0.3, cycles=1),
    "grind_feeble": dict(wind=0.9, side=-0.2, cycles=1),
    "fall_left": dict(wind=0.7, side=0.4, cycles=2, air=(4, 18)),
    "fall_right": dict(wind=0.7, side=-0.4, cycles=2, air=(4, 18)),
}


def _hair_chains(arm):
    chains = {}
    for b in arm.data.bones:
        if b.name.startswith("hair.") and b.name[-1].isdigit():
            base, k = b.name.rsplit(".", 1)
            chains.setdefault(base, []).append((int(k), b.name))
    return [[n for _, n in sorted(v)] for _, v in sorted(chains.items())]


def _local_axis(bone, axis_arm):
    return (bone.matrix_local.to_3x3().inverted() @ axis_arm).normalized()


def _clear_secondary(act):
    for cb in _fcurves(act):
        for fc in list(cb.fcurves):
            if '"hair.' in fc.data_path or '"strap.' in fc.data_path:
                cb.fcurves.remove(fc)


def add_secondary(act, cfg, loop):
    """Overlapping action: varje led i varje slinga följer vågen lite senare än den förra."""
    arm = _rig()
    _clear_secondary(act)
    arm.animation_data.action = act
    if act.slots:
        arm.animation_data.action_slot = act.slots[0]
    f0, f1 = int(act.frame_range[0]), int(act.frame_range[1])
    length = max(1, f1 - f0)
    chains = _hair_chains(arm)
    back = Vector((0, -1.0, 0.35)).normalized()
    axes = {}
    for chain in chains:
        for nm in chain:
            b = arm.data.bones[nm]
            d = (b.tail_local - b.head_local).normalized()
            ab = d.cross(back)
            if ab.length < 1e-3:
                ab = Vector((1, 0, 0))
            axes[nm] = (_local_axis(b, ab.normalized()), _local_axis(b, d.cross(Vector((1, 0, 0))).normalized()
                                                                     if abs(d.x) < 0.95 else Vector((0, 0, 1))))
    wind, side, cyc = cfg["wind"], cfg["side"], cfg["cycles"]
    fwd = cfg.get("forward", 0.0)
    air = cfg.get("air")
    strap_state = {}
    frames = list(range(f0, f1 + 1, 2))
    if frames[-1] != f1:
        frames.append(f1)
    # Två varv för remmarnas eftersläp i loopar (startläget = slutläget).
    passes = 2 if loop else 1
    for ps in range(passes):
        for f in frames:
            u = (f - f0) / length
            for pb in arm.pose.bones:
                if pb.name.startswith(("hair.", "strap.")):
                    pb.rotation_quaternion = (1, 0, 0, 0)
            bpy.context.scene.frame_set(f)
            lift = 0.0
            if air:
                a0, a1 = air
                if a0 <= f <= a1:
                    lift = math.sin(math.pi * (f - a0) / (a1 - a0))
            for ci, chain in enumerate(chains):
                for k, nm in enumerate(chain):
                    lag = k * 0.9 + ci * 1.25              # förskjutning längs slingan och mellan slingor
                    wave = math.sin(TAU * cyc * u - lag)
                    flutter = math.sin(TAU * cyc * 3 * u - lag * 1.7)
                    amp = 0.05 + 0.035 * k
                    ang_b = (wind * (0.16 + 0.05 * k) - fwd * 0.1 + lift * 0.3
                             + amp * wave + 0.025 * wind * flutter)
                    ang_s = side * (0.08 + 0.05 * k) + 0.6 * amp * math.sin(TAU * cyc * u - lag + 1.4)
                    ab, as_ = axes[nm]
                    q = Quaternion(as_, ang_s) @ Quaternion(ab, ang_b)
                    pb = arm.pose.bones[nm]
                    pb.rotation_quaternion = q
                    if ps == passes - 1:
                        pb.keyframe_insert("rotation_quaternion", frame=f)
                    bpy.context.view_layer.update()
            # Remändarna hänger mot marken, släpar efter bröstkorgen och fladdrar lite i vinden.
            for side_nm in ("strap.L", "strap.R"):
                if side_nm not in arm.pose.bones:
                    continue
                pb = arm.pose.bones[side_nm]
                b = pb.bone
                pc = arm.pose.bones[b.parent.name]
                rest_rel = b.parent.matrix_local.inverted() @ b.matrix_local
                m3 = (pc.matrix @ rest_rel).to_3x3()
                cur = (m3 @ Vector((0, 1, 0))).normalized()
                flap = 0.12 * math.sin(TAU * cyc * 2 * u + (0.0 if side_nm.endswith("L") else 1.3))
                want = Vector((side * 0.25 + flap * 0.3, -0.25 * wind - 0.15 * lift + flap, -1.0)).normalized()
                want = cur.lerp(want, 0.75).normalized()
                prev = strap_state.get(side_nm)
                if prev is not None:
                    want = prev.lerp(want, 0.55).normalized()
                strap_state[side_nm] = want
                diff = cur.rotation_difference(want).to_matrix()
                local = (m3.inverted() @ diff @ m3).to_quaternion()
                pb.rotation_quaternion = local
                if ps == passes - 1:
                    pb.keyframe_insert("rotation_quaternion", frame=f)
    _finish_curves(act, loop)
    arm.animation_data.action = None
    _reset(arm)


# ------------------------------------------------------------------ allt

LOOPS = ("cruise", "lean_left", "lean_right", "brake", "tuck", "grind_5050", "grind_boardslide", "grind_feeble")


def build_all_animations():
    arm = _rig()
    arm.data.pose_position = "POSE"
    out = {}
    out["cruise"] = make_action_ex("cruise", ride_keys(0.0), loop=True)
    out["lean_left"] = make_action_ex("lean_left", ride_keys(-1.0), loop=True)
    out["lean_right"] = make_action_ex("lean_right", ride_keys(1.0), loop=True)
    out["push"] = make_action_ex("push", push_keys())
    out["fall_left"] = make_action_ex("fall_left", fall_keys(-1.0))
    out["fall_right"] = make_action_ex("fall_right", fall_keys(1.0))
    # Tricks, broms, tuck och grinds (char_tricks) byggs om så att de nya benen finns med.
    out.update(build_all_actions_tricks())
    for name, act in out.items():
        cfg = SECONDARY.get(name, dict(wind=1.0, side=0.0, cycles=1))
        add_secondary(act, cfg, name in LOOPS)
    bpy.context.scene.frame_set(0)
    return {k: list(v.frame_range) for k, v in out.items()}


def build_all_actions_tricks():
    names = ["ollie", "kickflip", "shoveit", "brake", "tuck", "grind_5050", "grind_boardslide", "grind_feeble"]
    build_all()
    return {n: bpy.data.actions[n] for n in names}
