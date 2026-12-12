extends PhysicalBoneSimulator3D
## Ragdoll för åkaren: fysiska kroppsdelar (PhysicalBone3D) på skelettet med leder som har
## realistiska gränser – knän och armbågar böjer bara åt rätt håll, axlar/höfter/nacke har
## konformade rörelseomfång. Byggs när karaktären laddas men står avstängd medan man åker;
## start() tar över från animationen i kraschögonblicket.

const LAYER := 1 << 4             ## Kroppsdelarnas kollisionslager (krockar bara med marken).
const GROUND_LAYER := 1 << 5      ## Den tillfälliga kraschmarken (player.gd).

## ben: [föräldraben i ragdollen, form, radie, massa (kg), led, gränser]
##   led "cone": [svängvinkel, vridning] i grader runt benets riktning
##   led "hinge": [största böjning, stopp före rakt läge (negativt = stannar så många grader
##                innan leden är rak)] – räknas geometriskt från rakt läge, så knät/armbågen
##                aldrig viker sig bakåt (lösaren kan ge efter några grader vid hårda smällar).
const PARTS := {
	"hips":        ["", "capsule", 0.12, 11.0, "", []],
	"spine":       ["hips", "capsule", 0.11, 7.0, "cone", [22.0, 12.0]],
	"chest":       ["spine", "capsule", 0.14, 11.0, "cone", [22.0, 14.0]],
	"head":        ["chest", "sphere", 0.12, 5.0, "cone", [38.0, 45.0]],
	"upper_arm.L": ["chest", "capsule", 0.045, 2.2, "cone", [80.0, 40.0]],
	"forearm.L":   ["upper_arm.L", "capsule", 0.04, 1.6, "hinge", [145.0, -12.0]],
	"upper_arm.R": ["chest", "capsule", 0.045, 2.2, "cone", [80.0, 40.0]],
	"forearm.R":   ["upper_arm.R", "capsule", 0.04, 1.6, "hinge", [145.0, -12.0]],
	"thigh.L":     ["hips", "capsule", 0.07, 7.5, "cone", [65.0, 20.0]],
	"shin.L":      ["thigh.L", "capsule", 0.055, 4.0, "hinge", [150.0, -4.0]],
	"foot.L":      ["shin.L", "capsule", 0.045, 1.1, "cone", [30.0, 10.0]],
	"thigh.R":     ["hips", "capsule", 0.07, 7.5, "cone", [65.0, 20.0]],
	"shin.R":      ["thigh.R", "capsule", 0.055, 4.0, "hinge", [150.0, -4.0]],
	"foot.R":      ["shin.R", "capsule", 0.045, 1.1, "cone", [30.0, 10.0]],
}
## Benet vars början avgör längden (kroppsdelen sträcker sig dit).
const TIP := {"hips": "spine", "spine": "chest", "chest": "neck", "upper_arm.L": "forearm.L",
		"forearm.L": "hand.L", "upper_arm.R": "forearm.R", "forearm.R": "hand.R",
		"thigh.L": "shin.L", "shin.L": "foot.L", "foot.L": "toe.L",
		"thigh.R": "shin.R", "shin.R": "foot.R", "foot.R": "toe.R"}
const EXTRA_LEN := {"forearm.L": 0.08, "forearm.R": 0.08, "foot.L": 0.04, "foot.R": 0.04}

var bones := {}            ## namn -> PhysicalBone3D
var simulating := false
var _skel: Skeleton3D


func _ready() -> void:
	_skel = get_skeleton()
	active = false
	if _skel == null:
		return
	for bone_name in PARTS:
		var idx := _skel.find_bone(bone_name)
		if idx < 0:
			continue
		var spec: Array = PARTS[bone_name]
		var pb := PhysicalBone3D.new()
		pb.name = "Phys_" + bone_name.replace(".", "_")
		pb.bone_name = bone_name
		pb.top_level = true          # ärver inte åkarens hopsjunkning (skala) – Jolt vill ha ren skala
		pb.mass = spec[3]
		pb.friction = 0.85
		pb.bounce = 0.05
		pb.linear_damp = 0.15
		pb.angular_damp = 1.2 if not bone_name.begins_with("forearm") else 2.5
		pb.collision_layer = LAYER
		pb.collision_mask = GROUND_LAYER
		var length := _length(bone_name)
		pb.set_meta("length", length)
		var cs := CollisionShape3D.new()
		cs.name = "Shape"
		if spec[1] == "sphere":
			var sp := SphereShape3D.new()
			sp.radius = spec[2]
			cs.shape = sp
		else:
			var cap := CapsuleShape3D.new()
			cap.radius = spec[2]
			cap.height = maxf(length + spec[2] * 2.0 - 0.02, spec[2] * 2.0 + 0.01)
			cs.shape = cap
		# Konleder: kroppens X längs benet (vridaxeln). Gångjärn ställs in vid starten.
		_set_frame(pb, CONE_FRAME if spec[4] == "cone" else Basis())
		pb.add_child(cs)
		add_child(pb)
		bones[bone_name] = pb


## Fysikmotorn lägger ledens axlar efter kroppens egen ram (gångjärn kring kroppens Z,
## konled kring kroppens X), så kroppsdelens ram vrids i stället för leden: frame mappar
## kroppens axlar till benets. Kollisionsformen vrids tillbaka så att den ligger längs benet.
const CONE_FRAME := Basis(Vector3(0, 1, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1))


func _set_frame(pb: PhysicalBone3D, frame: Basis) -> void:
	var length: float = pb.get_meta("length")
	pb.set_meta("frame", frame)
	# Kroppen ligger mitt på benet (body_offset: ben -> kropp).
	pb.body_offset = Transform3D(frame, Vector3(0.0, length * 0.5, 0.0))
	var cs := pb.get_node_or_null("Shape") as CollisionShape3D
	if cs:
		cs.transform = Transform3D(frame.inverse(), Vector3.ZERO)


## Benets riktning (från led mot spets) och sidoaxel i världen för en kroppsdel.
func bone_dir(pb: PhysicalBone3D) -> Vector3:
	var frame: Basis = pb.get_meta("frame", Basis())
	return (pb.global_basis.orthonormalized() * (frame.inverse() * Vector3.UP)).normalized()


func _bone_side(pb: PhysicalBone3D) -> Vector3:
	var frame: Basis = pb.get_meta("frame", Basis())
	return (pb.global_basis.orthonormalized() * (frame.inverse() * Vector3.RIGHT)).normalized()


func _length(bone_name: String) -> float:
	if bone_name == "head":
		return 0.22
	var idx := _skel.find_bone(bone_name)
	var tip := _skel.find_bone(TIP.get(bone_name, ""))
	var l := 0.12
	if tip >= 0:
		l = _skel.get_bone_global_rest(idx).origin.distance_to(_skel.get_bone_global_rest(tip).origin)
	return l + EXTRA_LEN.get(bone_name, 0.0)


## Ta över från animationen: kroppsdelarna ställs i den aktuella posen, lederna får sina
## gränser räknat från den, och varje del får fart (v_of(namn, världsposition) -> Vector3).
func start(v_of: Callable) -> void:
	if simulating or bones.is_empty():
		return
	var skel_xf := _skel.global_transform
	# Gångjärnen: kroppsdelens Z = böjaxeln i den aktuella posen.
	for bone_name in bones:
		if PARTS[bone_name][4] == "hinge":
			_hinge_frame(bone_name)
	for bone_name in bones:
		var pb: PhysicalBone3D = bones[bone_name]
		var idx := _skel.find_bone(bone_name)
		pb.global_transform = (skel_xf * _skel.get_bone_global_pose(idx) * pb.body_offset).orthonormalized()
	active = true
	physical_bones_start_simulation()
	simulating = true
	# Lederna skapas från kropparnas faktiska lägen när simuleringen startat, så att de
	# nollas i just den här posen.
	for bone_name in bones:
		_setup_joint(bone_name)
	for bone_name in bones:
		var pb: PhysicalBone3D = bones[bone_name]
		pb.linear_velocity = v_of.call(bone_name, pb.global_position)


## Böjaxeln (förälderns riktning × egen riktning) i benets rum -> kroppsdelens ram, så att
## positiv vridning kring kroppens Z betyder mer böjning. Böjningen nu sparas som b0.
func _hinge_frame(bone_name: String) -> void:
	var pb: PhysicalBone3D = bones[bone_name]
	var idx := _skel.find_bone(bone_name)
	var parent_idx := _skel.find_bone(PARTS[bone_name][0])
	var pose := _skel.get_bone_global_pose(idx).orthonormalized()
	var ppose := _skel.get_bone_global_pose(parent_idx).orthonormalized()
	var pdir := ppose.basis.y.normalized()
	var cdir := pose.basis.y.normalized()
	var axis := pdir.cross(cdir)
	var bend := pdir.angle_to(cdir)
	if axis.length() < 0.05:
		# Nästan rakt: knät böjer bakåt (kring sidled), armbågen framåt.
		axis = ppose.basis.x * (1.0 if bone_name.begins_with("shin") else -1.0)
		bend = 0.0
	var z := pose.basis.inverse() * axis.normalized()
	z = (z - Vector3.UP * z.dot(Vector3.UP)).normalized()   # vinkelrät mot benet
	var y := Vector3.UP
	_set_frame(pb, Basis(y.cross(z), y, z))
	pb.set_meta("b0", rad_to_deg(bend))


func _setup_joint(bone_name: String) -> void:
	var pb: PhysicalBone3D = bones[bone_name]
	var spec: Array = PARTS[bone_name]
	var kind: String = spec[4]
	var length: float = pb.get_meta("length")
	if kind == "":
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE
		return
	var lim: Array = spec[5]
	var frame: Basis = pb.get_meta("frame", Basis())
	var pivot := frame.inverse() * Vector3(0.0, -length * 0.5, 0.0)   # leden i benets början
	if kind == "cone":
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
		pb.joint_offset = Transform3D(Basis(), pivot)
		pb.set("joint_constraints/swing_span", lim[0])
		pb.set("joint_constraints/twist_span", lim[1])
		return
	pb.joint_type = PhysicalBone3D.JOINT_TYPE_HINGE
	pb.joint_offset = Transform3D(Basis(), pivot)
	var b0: float = pb.get_meta("b0", 0.0)
	pb.set("joint_constraints/angular_limit_enabled", true)
	# Gångjärnsvinkeln är noll i dagens pose och växer när leden sträcks ut (böjning = b0 - vinkel):
	# från full böjning (lim[0]) till en aning översträckning (lim[1]).
	pb.set("joint_constraints/angular_limit_lower", b0 - lim[0])
	pb.set("joint_constraints/angular_limit_upper", maxf(b0 + lim[1], 0.5))


## Släpp ragdollen och ge tillbaka skelettet till animationen.
func stop() -> void:
	if not simulating:
		return
	physical_bones_stop_simulation()
	simulating = false
	active = false
	for bone_name in bones:
		var pb: PhysicalBone3D = bones[bone_name]
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE


## Var kroppen är (höfterna) i världen.
func focus_position() -> Vector3:
	if bones.has("hips"):
		return (bones["hips"] as PhysicalBone3D).global_position
	return _skel.global_position


## Kroppens medelfart (för landning och kamera).
func body_velocity() -> Vector3:
	var v := Vector3.ZERO
	for pb in bones.values():
		v += (pb as PhysicalBone3D).linear_velocity
	return v / maxf(1.0, bones.size())


## Böjning i ett gångjärn (grader) mätt på kroppsdelarna: 0 = rakt, positivt = åt rätt håll,
## negativt = översträckt.
func bend_deg(bone_name: String) -> float:
	var pb: PhysicalBone3D = bones.get(bone_name)
	var parent: PhysicalBone3D = bones.get(PARTS[bone_name][0]) if pb else null
	if pb == null or parent == null or PARTS[bone_name][4] != "hinge":
		return 0.0
	var pdir := bone_dir(parent)
	var cdir := bone_dir(pb)
	var axis := pb.global_basis.orthonormalized().z      # böjaxeln (kroppens Z)
	return rad_to_deg(atan2(pdir.cross(cdir).dot(axis), pdir.dot(cdir)))
