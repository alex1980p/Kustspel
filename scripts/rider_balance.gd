extends SkeletonModifier3D
## Balans i backen: fötterna står kvar på det lutande däcket medan överkroppen vinklas från
## höften (ryggen) så att åkaren står upprätt mot lodlinjen – som en människa gör i en brant backe.
## Läggs ovanpå animationen (efter AnimationPlayer) varje bildruta.

## Lutning framåt/bakåt kring åkarens höger-axel (radianer). Sätts av spelaren.
var lean := 0.0
## Hur lutningen fördelas på ryggkotorna.
const BONES := {"spine": 0.55, "chest": 0.45}


func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null or is_zero_approx(lean):
		return
	for bone_name in BONES:
		var idx := skel.find_bone(bone_name)
		if idx < 0:
			continue
		var share: float = BONES[bone_name]
		var gp := skel.get_bone_global_pose(idx)
		# Vrid kring benets led i skelettets rum (X = åkarens höger-axel).
		var rot := Basis(Vector3.RIGHT, lean * share)
		var new_global := Transform3D(rot * gp.basis, gp.origin)
		var parent := skel.get_bone_parent(idx)
		var parent_global := skel.get_bone_global_pose(parent) if parent >= 0 else Transform3D()
		var local := parent_global.affine_inverse() * new_global
		skel.set_bone_pose_rotation(idx, local.basis.get_rotation_quaternion())
