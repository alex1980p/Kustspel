extends Node3D
## Rullskridskor (quad skates) på karaktärens fötter, för alpvägen: byggs enkelt av några
## lådor och cylindrar i Godot och sitter på fotbenen (BoneAttachment3D), så att de följer
## alla animationer (sparkar, ollie, grind, vurpor). Kängan är karaktärens egna skor, omfärgade
## till brunt läder (toon_model.gd, outfit "alpine").
##
## Läggs till som barn till Skeleton3D av character_animation.gd. Skridskorna riktas efter
## vilopositionen: fram längs foten (häl -> tå), platta mot marken, med hjulen precis under sulan.
## Hjulen snurrar med farten (spelarens forward_speed).

const TOON := preload("res://shaders/toon.gdshader")

@export var sole_drop := 0.018        ## Plattans överkant under tåbenets höjd i vila (m).
@export var length := 0.27            ## Plattans längd (hjulbas + överhäng).
@export var wheel_radius := 0.034
@export var wheel_width := 0.034
@export var track := 0.105            ## Avstånd mellan vänster och höger hjul.

var _wheels: Array[Node3D] = []
var _player: Node
var _spin := 0.0


func _ready() -> void:
	var skel := get_parent() as Skeleton3D
	if skel == null:
		return
	_player = _find_player()
	var mats := _materials()
	for side in ["L", "R"]:
		var foot := skel.find_bone("foot." + side)
		var toe := skel.find_bone("toe." + side)
		if foot < 0 or toe < 0:
			continue
		var att := BoneAttachment3D.new()
		att.name = "Skate" + side
		att.bone_name = "foot." + side
		skel.add_child(att)
		var skate := _build_skate(mats)
		att.add_child(skate)
		# Viloläget: plattan platt (skelettets uppåt), riktad längs foten i marknivå.
		var fr := skel.get_bone_global_rest(foot)
		var tr := skel.get_bone_global_rest(toe)
		var heel_to_toe := tr.origin - fr.origin
		heel_to_toe.y = 0.0
		var fwd := heel_to_toe.normalized()
		var right := fwd.cross(Vector3.UP).normalized()
		var center := (fr.origin + tr.origin) * 0.5
		center.y = tr.origin.y - sole_drop
		# Skridskons lokala -Z = framåt, +X = höger, +Y = upp.
		var want := Transform3D(Basis(right, Vector3.UP, -fwd), center)
		skate.transform = fr.affine_inverse() * want


func _process(delta: float) -> void:
	if _wheels.is_empty() or _player == null:
		return
	var v := float(_player.get("forward_speed")) if not bool(_player.get("airborne")) else 0.0
	_spin = fmod(_spin + v / wheel_radius * delta, TAU)
	for w in _wheels:
		w.rotation.x = -_spin


func _find_player() -> Node:
	var n := get_parent()
	while n:
		if n.is_in_group("player"):
			return n
		n = n.get_parent()
	return null


func _materials() -> Dictionary:
	return {
		"plate": _toon(Color(0.22, 0.2, 0.2)),
		"wheel": _toon(Color(0.95, 0.52, 0.2)),        # orange hjul som i referensbilden
		"hub": _toon(Color(0.85, 0.83, 0.78)),
		"stop": _toon(Color(0.78, 0.35, 0.18)),
		"truck": _toon(Color(0.72, 0.73, 0.76)),
	}


static func _toon(c: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", c)
	m.set_shader_parameter("patch_amount", 0.0)
	m.set_shader_parameter("paint_strength", 0.02)
	m.set_shader_parameter("rim_strength", 0.15)
	return m


## En skridsko: plattan, två axlar med två hjul var och en tåstopp fram.
func _build_skate(mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Skate"
	var plate := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(0.075, 0.016, length)
	plate.mesh = pb
	plate.material_override = mats["plate"]
	plate.position = Vector3(0.0, -0.008, 0.0)
	root.add_child(plate)
	var axle_y := -0.016 - 0.012 - wheel_radius * 0.55
	for z in [-length * 0.5 + 0.055, length * 0.5 - 0.05]:
		var truck := MeshInstance3D.new()
		var tb := BoxMesh.new()
		tb.size = Vector3(0.05, 0.03, 0.035)
		truck.mesh = tb
		truck.material_override = mats["truck"]
		truck.position = Vector3(0.0, -0.016 - 0.015, z)
		root.add_child(truck)
		for x in [-track * 0.5, track * 0.5]:
			var holder := Node3D.new()
			holder.position = Vector3(x, axle_y, z)
			root.add_child(holder)
			var wheel := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = wheel_radius
			cyl.bottom_radius = wheel_radius
			cyl.height = wheel_width
			cyl.radial_segments = 14
			cyl.rings = 1
			wheel.mesh = cyl
			wheel.material_override = mats["wheel"]
			wheel.rotation.z = PI * 0.5        # axeln i sidled
			holder.add_child(wheel)
			var hub := MeshInstance3D.new()
			var hc := CylinderMesh.new()
			hc.top_radius = wheel_radius * 0.45
			hc.bottom_radius = wheel_radius * 0.45
			hc.height = wheel_width + 0.004
			hc.radial_segments = 8
			hc.rings = 1
			hub.mesh = hc
			hub.material_override = mats["hub"]
			hub.rotation.z = PI * 0.5
			holder.add_child(hub)
			_wheels.append(holder)
	# Tåstoppen: en liten gummipropp under tån.
	var stop := MeshInstance3D.new()
	var sc := CylinderMesh.new()
	sc.top_radius = 0.022
	sc.bottom_radius = 0.026
	sc.height = 0.04
	sc.radial_segments = 10
	sc.rings = 1
	stop.mesh = sc
	stop.material_override = mats["stop"]
	stop.position = Vector3(0.0, -0.035, -length * 0.5 - 0.005)
	stop.rotation.x = -0.35
	root.add_child(stop)
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return root
