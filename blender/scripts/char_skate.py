"""Rullskridskorörelser för alpvägen (samma CharacterRig som skateåkaren).

Kör i Blender efter char_tricks.py och char_anim.py:
    exec(open(".../char_tricks.py").read()); exec(open(".../char_anim.py").read())
    exec(open(".../char_skate.py").read()); build_skate_animations(); export_character()

Skateboardens rörelser rörs inte: alla nya heter skate_* och används bara av alpvägen
(scripts/character_animation.gd väljer dem när outfit = "alpine").

Loopar, alla SKATE_LOOP bildrutor långa och i samma fas (Godot blandar dem med sync):
    skate_glide        glidfas: lätt hukad, fötterna isär och lite saxade, armarna ute
    skate_stride       skär: benen skjuter växelvis ifrån snett bakåt-utåt, armarna pendlar
    skate_carve_left   sväng: kroppen lutar in, yttre benet sträckt ut, inre böjt under kroppen
    skate_carve_right  spegelvänt
    skate_brake        stoppklacken släpar: bakre foten bakom med tån mot asfalten
    skate_tuck         djup hukning med fötterna bredvid varandra
Alpvägens tricks (scripts/alpine_tricks.gd):
    skate_slide_left/right  powerslide: bred, djup hukning, kroppen lutar in i svängen, inre
                            handen nära asfalten (spelet vrider hela åkaren på tvären)
    skate_grab              360 grab: knäna uppdragna, höger hand greppar höger skridsko
    skate_manual            manual: lutar bakåt med armarna ute (spelet lyfter framhjulen)

Riggen: +Y = framåt, +X = höger, +Z = upp. Fotlederna står i vila vid z = 0.1 och sulan på
däckets höjd (z ~ 0); skridskorna (roller_skates.gd) sitter under sulan, så "marken" för
hjulen är z = 0 här. Vilopositionen är skateboardens (vänster fot fram, höger fot bak och
vriden på tvären) – skate_pose() flyttar och vrider fötterna till absoluta lägen.
"""
import math
import bpy
from mathutils import Vector

SKATE_LOOP = 40          # ett helt skärpar (vänster + höger) = 1,33 s vid 30 fps
ANKLE_Z = 0.1            # fotledens höjd när hjulen står på asfalten

# Fotens riktning i vila, vinkel från +Y mot +X (radianer): vänster foten pekar lite inåt,
# högra står nästan på tvären (bakre foten på brädan).
_REST_YAW = {"L": math.atan2(0.066, 0.123), "R": math.atan2(0.123, 0.066)}


def _ankle(arm, side):
    return arm.pose.bones["foot_ik." + side].head.copy()


def skate_pose(arm, p):
    """Som pose_ex, men fötterna ges som absoluta lägen och riktningar:
        footL / footR      (x, y, lyft) – fotledens läge i sidled/framåt, lyft över asfalten
        yawL / yawR        tårnas riktning (rad, + = mot höger), 0 = rakt fram
        pitchL / pitchR    + = tån upp
        edgeL / edgeR      kantning (+ = foten lutar mot höger)
    """
    q = dict(p)
    for side in ("L", "R"):
        q.pop("foot" + side, None)
    pose_ex(arm, q)
    X, Z = Vector((1, 0, 0)), Vector((0, 0, 1))
    for side in ("L", "R"):
        x, y, lift = p.get("foot" + side)
        b = "foot_ik." + side
        cur = _ankle(arm, side)
        _move(arm, b, Vector((x, y, ANKLE_Z + lift)) - cur)
        _reach(arm, side)
        # Vrid foten kring fotleden: från vilans riktning till den önskade (+Z = moturs).
        _rot(arm, b, Z, _REST_YAW[side] - p.get("yaw" + side, 0.0))
        _rot(arm, b, X, p.get("pitch" + side, 0.0))
        edge = p.get("edge" + side, 0.0)
        if edge:
            yaw = p.get("yaw" + side, 0.0)
            _rot(arm, b, Vector((math.sin(yaw), math.cos(yaw), 0.0)), edge)


def _ease(u):
    u = min(max(u, 0.0), 1.0)
    return u * u * (3.0 - 2.0 * u)


def _base(**kw):
    """Grundhållning på skridskor: lätt hukad, fötterna isär, armarna lite ute."""
    d = dict(hips=(0.0, -0.01, -0.11), lean=0.3, look=0.0, breath=0.0,
             footL=(-0.12, 0.03, 0.0), footR=(0.12, 0.0, 0.0), yawL=-0.08, yawR=0.08,
             armL=0.05, armR=0.05, armL_fwd=-0.1, armR_fwd=-0.1, elbow=-0.35)
    d.update(kw)
    return d


# ------------------------------------------------------------------ loopar

def glide(t):
    """Glidfas i hög fart: stabil och lugn, lätt saxade fötter, armarna ute för balans."""
    w = math.tau * t
    bump = 0.6 * math.sin(2 * w) + 0.4 * math.sin(3 * w + 1.0)
    return _base(
        hips=(0.012 * math.sin(w), -0.01, -0.13 - 0.01 * bump),
        hips_roll=0.02 * math.sin(w),
        lean=0.34 + 0.01 * bump,
        footL=(-0.13, 0.09, 0.0), footR=(0.12, -0.07, 0.0), yawL=-0.06, yawR=0.06,
        armL=-0.05 + 0.05 * math.sin(w + 0.6), armR=-0.08 + 0.05 * math.sin(w + 2.3),
        armL_fwd=-0.25 + 0.05 * math.sin(w + 1.0), armR_fwd=-0.2 + 0.05 * math.sin(w + 2.5),
        elbow=-0.4, breath=0.02 * math.sin(2 * w), turn=0.06 * math.sin(w - 0.8),
        tilt=0.02 * math.sin(w + 1.3))


def _leg(phase, side):
    """Ett bens skär under fasen 0..1: 0–0.5 trycker ifrån (foten glider ut snett bakåt på
    asfalten, tån utåt), 0.5–1 lyfts foten och förs tillbaka in under höften."""
    s = -1.0 if side == "L" else 1.0
    home = Vector((0.11 * s, 0.05, 0.0))
    out = Vector((0.48 * s, -0.36, 0.0))      # hela utsträckningen
    if phase < 0.5:
        e = _ease(phase / 0.5)
        pos = home + (out - home) * e
        return (pos.x, pos.y, 0.0), s * (0.15 + 0.45 * e), -s * 0.12 * e
    u = (phase - 0.5) / 0.5
    e = 1.0 - _ease(u)
    pos = home + (out - home) * e
    lift = 0.075 * math.sin(math.pi * u)
    return (pos.x, pos.y + 0.06 * math.sin(math.pi * u), lift), s * (0.15 + 0.45 * e), 0.0


def stride(t):
    """Skär: höger ben trycker under första halvan av loopen, vänster under andra. Tyngden
    (höften) ligger över det bärande, böjda benet; armarna pendlar i takt (motsatt arm fram)."""
    w = math.tau * t
    fr, yr, er = _leg(t % 1.0, "R")
    fl, yl, el = _leg((t + 0.5) % 1.0, "L")
    sw = math.sin(w)            # +1 mitt i högerskäret (tyngden på vänster ben)
    return _base(
        hips=(-0.08 * sw, 0.0, -0.2 + 0.025 * math.cos(2 * w)),
        hips_roll=-0.07 * sw,
        twist=0.10 * sw,
        lean=0.5 + 0.03 * math.cos(2 * w),
        side=0.04 * sw,
        footL=fl, footR=fr, yawL=yl, yawR=yr, edgeL=el, edgeR=er,
        # Positivt *_fwd = armen bakåt. Högerskär: vänster arm fram, höger arm bakåt-ut.
        armL=-0.35 + 0.2 * max(0.0, -sw), armR=-0.35 + 0.2 * max(0.0, sw),
        armL_fwd=-0.85 * sw, armR_fwd=0.85 * sw,
        elbow=-0.45, look=-0.05, breath=0.025 * math.sin(2 * w),
        turn=-0.08 * sw, tilt=0.03 * sw)


def carve(t, s):
    """Sväng (s = +1 höger, -1 vänster): höften lägger sig in mot svängens insida, överkroppen
    lutar in, inre benet är böjt under kroppen och yttre benet sträcks ut och trycker."""
    w = math.tau * t
    bump = 0.6 * math.sin(2 * w) + 0.4 * math.sin(3 * w + 1.0)
    inner, outer = ("R", "L") if s > 0 else ("L", "R")
    p = _base(
        hips=(0.10 * s, -0.02, -0.19 - 0.01 * bump),
        hips_roll=0.26 * s + 0.015 * math.sin(w),
        twist=-0.10 * s,
        lean=0.38 + 0.01 * bump,
        side=0.06 * s,
        look=-0.05, turn=0.3 * s, tilt=-0.1 * s,
        elbow=-0.4,
    )
    p["foot" + inner] = (0.08 * s, 0.08, 0.0)
    p["foot" + outer] = (-0.40 * s, -0.10, 0.0)
    p["yaw" + inner] = 0.12 * s
    p["yaw" + outer] = 0.05 * s
    p["edge" + inner] = 0.22 * s
    p["edge" + outer] = 0.18 * s
    # Yttre armen fram och ut för balans, inre armen lågt och bakåt.
    if s > 0:
        p.update(armL=0.0 + 0.04 * math.sin(w), armL_fwd=-0.6, armR=-0.4, armR_fwd=0.5)
    else:
        p.update(armR=0.0 + 0.04 * math.sin(w), armR_fwd=-0.6, armL=-0.4, armL_fwd=0.5)
    return p


def brake(t):
    """Stoppklacken: tyngden på främre (vänster) benet, högra foten bakom med tån i asfalten."""
    w = math.tau * t
    j = 0.01 * math.sin(4 * w)
    return _base(
        hips=(-0.03, -0.06, -0.2 + j), hips_roll=-0.04, lean=0.18, look=0.05,
        footL=(-0.1, 0.12, 0.0), footR=(0.08, -0.42, 0.075), yawL=-0.05, yawR=0.05,
        pitchR=-0.55,
        armL=0.35, armR=0.4, armL_fwd=-0.5, armR_fwd=-0.45, elbow=-0.3)


def tuck(t):
    """Aerodynamisk hukning med fötterna bredvid varandra, armarna bakåt längs kroppen."""
    w = math.tau * t
    return _base(
        hips=(0.0, -0.08, -0.29 + 0.006 * math.sin(w)), lean=0.95 - 0.015 * math.sin(w),
        look=-0.55, footL=(-0.11, 0.06, 0.0), footR=(0.11, 0.06, 0.0), yawL=-0.04, yawR=0.04,
        armL=-0.05, armR=-0.05, armL_fwd=1.2, armR_fwd=1.2, elbow=0.25)


def slide(t, s):
    """Powerslide åt s (+1 höger, -1 vänster). Hela åkaren vrids på tvären i spelet, så här
    står fötterna brett och rakt fram; kroppen hukar djupt och lutar in mot svängens insida
    (åt sidan s), blicken längs färdriktningen och den inre handen nära asfalten."""
    w = math.tau * t
    j = 0.012 * math.sin(4 * w) + 0.006 * math.sin(7 * w)      # skrapet mot asfalten
    p = _base(
        hips=(0.07 * s, -0.02, -0.27 + j),
        hips_roll=0.2 * s,
        twist=0.12 * s,
        lean=0.3,
        side=0.1 * s,
        look=0.05, turn=0.75 * s, tilt=-0.08 * s,
        footL=(-0.25, 0.04, 0.0), footR=(0.25, -0.04, 0.0), yawL=-0.05, yawR=0.05,
        edgeL=0.16 * s, edgeR=0.16 * s,
        elbow=-0.25,
    )
    lead, trail = ("L", "R") if s > 0 else ("R", "L")
    # Ledande armen ut mot färdriktningen, den inre (släpande) handen ner mot asfalten.
    p["arm" + lead] = 0.15 + 0.03 * math.sin(w)
    p["arm" + lead + "_fwd"] = -0.55
    p["arm" + trail] = -0.95
    p["arm" + trail + "_fwd"] = -0.15
    return p


def grab(t):
    """360 grab: knäna uppdragna mot bröstet, höger hand greppar höger skridsko, vänster arm ute."""
    w = math.tau * t
    return _base(
        hips=(0.0, -0.02, -0.08), lean=0.5, look=0.35, side=-0.05,
        footL=(-0.1, 0.06, 0.27 + 0.01 * math.sin(w)), footR=(0.1, 0.1, 0.31), yawL=-0.1, yawR=0.1,
        pitchL=0.1, pitchR=0.15,
        armL=0.55 + 0.05 * math.sin(w), armL_fwd=-0.1, armR=-1.05, armR_fwd=-0.55, elbow=-0.15)


def manual(t):
    """Manual: tyngden bakåt (spelet lyfter framhjulen), armarna ute och små balansrörelser."""
    w = math.tau * t
    sway = math.sin(w)
    return _base(
        hips=(0.015 * sway, -0.1, -0.12), lean=0.02, look=-0.1, side=0.03 * sway,
        hips_roll=0.02 * sway,
        footL=(-0.11, 0.11, 0.02), footR=(0.11, 0.09, 0.02), yawL=-0.05, yawR=0.05,
        armL=0.35 + 0.1 * sway, armR=0.35 - 0.1 * sway, armL_fwd=-0.35, armR_fwd=-0.35, elbow=-0.3)


def _loop_keys(fn, step=2):
    return [(f, fn((f % SKATE_LOOP) / SKATE_LOOP)) for f in range(0, SKATE_LOOP + 1, step)]


SKATE_SECONDARY = {
    "skate_glide": dict(wind=1.1, side=0.0, cycles=2),
    "skate_stride": dict(wind=0.9, side=0.0, cycles=2),
    "skate_carve_left": dict(wind=1.1, side=1.0, cycles=2),
    "skate_carve_right": dict(wind=1.1, side=-1.0, cycles=2),
    "skate_brake": dict(wind=0.6, side=0.0, cycles=2, forward=0.3),
    "skate_tuck": dict(wind=1.4, side=0.0, cycles=2),
    "skate_slide_left": dict(wind=0.9, side=1.0, cycles=2),
    "skate_slide_right": dict(wind=0.9, side=-1.0, cycles=2),
    "skate_grab": dict(wind=1.2, side=0.0, cycles=2),
    "skate_manual": dict(wind=1.0, side=0.0, cycles=2),
}


def make_skate_action(name, keys):
    """Som make_action_ex (cykliska kurvor), men med skate_pose."""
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
        skate_pose(arm, p)
        _key(arm, frame)
    _finish_curves(act, True)
    act.frame_range = (keys[0][0], keys[-1][0])
    act.use_frame_range = True
    act.use_cyclic = True
    arm.animation_data.action = None
    _reset(arm)
    return act


def build_skate_animations():
    arm = _rig()
    arm.data.pose_position = "POSE"
    out = {
        "skate_glide": make_skate_action("skate_glide", _loop_keys(glide)),
        "skate_stride": make_skate_action("skate_stride", _loop_keys(stride)),
        "skate_carve_left": make_skate_action("skate_carve_left", _loop_keys(lambda t: carve(t, -1.0))),
        "skate_carve_right": make_skate_action("skate_carve_right", _loop_keys(lambda t: carve(t, 1.0))),
        "skate_brake": make_skate_action("skate_brake", _loop_keys(brake, 4)),
        "skate_tuck": make_skate_action("skate_tuck", _loop_keys(tuck, 4)),
        "skate_slide_left": make_skate_action("skate_slide_left", _loop_keys(lambda t: slide(t, -1.0), 4)),
        "skate_slide_right": make_skate_action("skate_slide_right", _loop_keys(lambda t: slide(t, 1.0), 4)),
        "skate_grab": make_skate_action("skate_grab", _loop_keys(grab, 4)),
        "skate_manual": make_skate_action("skate_manual", _loop_keys(manual, 4)),
    }
    for name, act in out.items():
        add_secondary(act, SKATE_SECONDARY[name], True)
    bpy.context.scene.frame_set(0)
    return {k: list(v.frame_range) for k, v in out.items()}
