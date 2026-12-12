extends RefCounted
## Byns rekvisita (models/props/village.glb, blender/scripts/village_props.py): åskådare,
## båtar och bilar. Mallarna toon-färgas en gång och packas som PackedScene, så att varje
## kopia bara blir en billig instantiate(). Här finns också åskådarnas animationer
## (idle / cheer / clap) som ett delat AnimationLibrary.

const SCENE := preload("res://models/props/village.glb")
const ENV := preload("res://scripts/env_library.gd")
const NAMES := ["Peep", "BoatFish", "BoatSail", "BoatRow", "Car"]

## Färger att klä åskådarna i (tröja, byxor, hud, hår).
const SHIRTS := [Color(0.90, 0.36, 0.30), Color(0.98, 0.80, 0.32), Color(0.25, 0.62, 0.62),
		Color(0.96, 0.95, 0.92), Color(0.30, 0.47, 0.78), Color(0.93, 0.56, 0.66), Color(0.45, 0.68, 0.36),
		Color(0.98, 0.62, 0.26), Color(0.55, 0.40, 0.70)]
const PANTS := [Color(0.25, 0.32, 0.48), Color(0.78, 0.68, 0.50), Color(0.20, 0.20, 0.22),
		Color(0.92, 0.90, 0.85), Color(0.36, 0.42, 0.30)]
const SKINS := [Color(0.96, 0.80, 0.68), Color(0.88, 0.67, 0.52), Color(0.72, 0.50, 0.36),
		Color(0.52, 0.35, 0.24), Color(0.98, 0.86, 0.76)]
const HAIRS := [Color(0.30, 0.19, 0.11), Color(0.12, 0.10, 0.09), Color(0.86, 0.70, 0.40),
		Color(0.62, 0.30, 0.14), Color(0.72, 0.72, 0.70), Color(0.45, 0.30, 0.18)]
const CAR_PAINTS := [Color(0.55, 0.80, 0.78), Color(0.96, 0.90, 0.76), Color(0.86, 0.32, 0.28),
		Color(0.98, 0.80, 0.34), Color(0.52, 0.70, 0.90), Color(0.62, 0.78, 0.52)]

static var _scenes := {}
static var _tints := {}
static var anim_lib: AnimationLibrary


static func ensure() -> void:
	if not _scenes.is_empty():
		return
	var root: Node = SCENE.instantiate()
	for n in NAMES:
		var node := root.find_child(n, true, false) as Node3D
		if node == null:
			push_warning("village.glb saknar " + n)
			continue
		node.get_parent().remove_child(node)
		node.transform = Transform3D()
		_toonify(node)
		for c in node.find_children("*", "", true, false):
			c.owner = node
		var ps := PackedScene.new()
		ps.pack(node)
		_scenes[n] = ps
		node.free()
	root.free()
	anim_lib = _build_animations()


static func _toonify(root: Node) -> void:
	var list: Array = [root]
	list.append_array(root.find_children("*", "MeshInstance3D", true, false))
	for n in list:
		var mi := n as MeshInstance3D
		if mi == null:
			continue
		for i in mi.mesh.get_surface_count():
			mi.set_surface_override_material(i, ENV._toon_for(mi.mesh.surface_get_material(i)))


static func make(kind: String) -> Node3D:
	ensure()
	return (_scenes[kind] as PackedScene).instantiate() as Node3D


## Byt färg på alla ytor med ett visst Blender-material (t.ex. "Env_PeepShirt") i en modell.
## Färgade material delas mellan alla kopior med samma färg.
static func tint(root: Node, material_name: String, color: Color) -> void:
	var list: Array = [root]
	list.append_array(root.find_children("*", "MeshInstance3D", true, false))
	for n in list:
		var mi := n as MeshInstance3D
		if mi == null:
			continue
		for i in mi.mesh.get_surface_count():
			if String(mi.mesh.surface_get_material(i).resource_name) != material_name:
				continue
			var key := "%s_%s" % [material_name, color.to_html()]
			if not _tints.has(key):
				var m := (mi.get_surface_override_material(i) as ShaderMaterial).duplicate() as ShaderMaterial
				m.set_shader_parameter("albedo", color)
				m.set_shader_parameter("patch_color", color.darkened(0.06))
				_tints[key] = m
			mi.set_surface_override_material(i, _tints[key])


## En åskådare med slumpade kläder, hud och hår, lite olika längd.
static func make_spectator(rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	root.name = "Spectator"
	var peep := make("Peep")
	root.add_child(peep)
	tint(peep, "Env_PeepShirt", SHIRTS[rng.randi() % SHIRTS.size()])
	tint(peep, "Env_PeepPants", PANTS[rng.randi() % PANTS.size()])
	tint(peep, "Env_PeepSkin", SKINS[rng.randi() % SKINS.size()])
	tint(peep, "Env_PeepHair", HAIRS[rng.randi() % HAIRS.size()])
	var h := rng.randf_range(0.88, 1.08)
	root.scale = Vector3(h * rng.randf_range(0.95, 1.08), h, h)
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	root.add_child(ap)
	ap.add_animation_library("", anim_lib)
	return root


## Bil i en slumpad lackfärg.
static func make_car(rng: RandomNumberGenerator) -> Node3D:
	var car := make("Car")
	tint(car, "Env_CarPaint", CAR_PAINTS[rng.randi() % CAR_PAINTS.size()])
	return car


# ---------------------------------------------------------------- animationer

## idle: står och tittar sig omkring. cheer: hoppar med armarna i luften och viftar.
## clap: klappar händerna framför sig. Spåren pekar på Peep-delarna under Spectator-noden.
static func _build_animations() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	lib.add_animation("idle", _anim(3.2, {
		"Peep:position": [[0.0, Vector3.ZERO], [1.6, Vector3(0, 0.008, 0)], [3.2, Vector3.ZERO]],
		"Peep/Peep_Head:rotation": [[0.0, Vector3.ZERO], [0.9, Vector3(0.05, 0.4, 0.0)], [1.8, Vector3(0.0, 0.1, 0.03)],
				[2.5, Vector3(-0.04, -0.35, 0.0)], [3.2, Vector3.ZERO]],
		"Peep/Peep_ArmL:rotation": [[0.0, Vector3(0, 0, -0.08)], [1.6, Vector3(0.05, 0, -0.1)], [3.2, Vector3(0, 0, -0.08)]],
		"Peep/Peep_ArmR:rotation": [[0.0, Vector3(0, 0, 0.08)], [1.6, Vector3(0.05, 0, 0.1)], [3.2, Vector3(0, 0, 0.08)]],
	}))
	lib.add_animation("cheer", _anim(0.64, {
		"Peep:position": [[0.0, Vector3.ZERO], [0.16, Vector3(0, 0.13, 0)], [0.32, Vector3.ZERO],
				[0.48, Vector3(0, 0.09, 0)], [0.64, Vector3.ZERO]],
		"Peep/Peep_Head:rotation": [[0.0, Vector3(-0.15, 0, 0)], [0.32, Vector3(-0.25, 0.1, 0)], [0.64, Vector3(-0.15, 0, 0)]],
		"Peep/Peep_ArmL:rotation": [[0.0, Vector3(0.2, 0, -2.55)], [0.16, Vector3(0.1, 0, -2.95)],
				[0.32, Vector3(0.2, 0, -2.5)], [0.48, Vector3(0.1, 0, -2.9)], [0.64, Vector3(0.2, 0, -2.55)]],
		"Peep/Peep_ArmR:rotation": [[0.0, Vector3(0.1, 0, 2.9)], [0.16, Vector3(0.2, 0, 2.5)],
				[0.32, Vector3(0.1, 0, 2.95)], [0.48, Vector3(0.2, 0, 2.55)], [0.64, Vector3(0.1, 0, 2.9)]],
	}))
	lib.add_animation("clap", _anim(0.5, {
		"Peep:position": [[0.0, Vector3.ZERO], [0.25, Vector3(0, 0.02, 0)], [0.5, Vector3.ZERO]],
		"Peep/Peep_Head:rotation": [[0.0, Vector3(-0.05, 0, 0)], [0.5, Vector3(-0.05, 0, 0)]],
		"Peep/Peep_ArmL:rotation": [[0.0, Vector3(1.2, -0.55, 0)], [0.25, Vector3(1.25, -0.22, 0)], [0.5, Vector3(1.2, -0.55, 0)]],
		"Peep/Peep_ArmR:rotation": [[0.0, Vector3(1.2, 0.55, 0)], [0.25, Vector3(1.25, 0.22, 0)], [0.5, Vector3(1.2, 0.55, 0)]],
	}))
	return lib


static func _anim(length: float, tracks: Dictionary) -> Animation:
	var a := Animation.new()
	a.length = length
	a.loop_mode = Animation.LOOP_LINEAR
	for path in tracks:
		var t := a.add_track(Animation.TYPE_VALUE)
		a.track_set_path(t, NodePath(path))
		a.track_set_interpolation_type(t, Animation.INTERPOLATION_CUBIC)
		for k in tracks[path]:
			a.track_insert_key(t, k[0], k[1])
	return a
