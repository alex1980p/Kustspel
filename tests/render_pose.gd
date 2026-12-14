extends SceneTree
## Bilder av karaktären i en viss rörelse, utan bana (för att granska animationer).
## env POSES = "anim:tid:vy,..." (vy: back, side, front, back34), OUTFIT = "alpine" eller "".
## Användning: Godot --path . --resolution 500x650 --script tests/render_pose.gd -- <prefix>
var shots: Array = []
var prefix := ""
var anim: AnimationPlayer
var ch: Node3D
var cam: Camera3D
var f := 0
var i := 0


func _initialize() -> void:
	prefix = OS.get_cmdline_user_args()[0]
	for v in OS.get_environment("POSES").split(",", false):
		shots.append(v.split(":"))
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.72, 0.83, 0.94)
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.85)
	env.environment.ambient_light_energy = 0.6
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.6, 0.0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	ground.mesh = pm
	ground.position.y = -0.137 - 0.0
	world.add_child(ground)
	ch = load("res://models/character.glb").instantiate()
	ch.set_script(load("res://scripts/character_animation.gd"))
	ch.set("outfit", OS.get_environment("OUTFIT"))
	world.add_child(ch)
	cam = Camera3D.new()
	cam.fov = 40
	world.add_child(cam)
	anim = ch.find_children("*", "AnimationPlayer", true, false)[0]


func _process(_d: float) -> bool:
	f += 1
	if f < 5:
		return false
	var tree := ch.find_child("AnimationTree", true, false) as AnimationTree
	if tree:
		tree.active = false
	if i >= shots.size():
		return true
	var s: Array = shots[i]
	if f % 3 == 0:
		anim.play(s[0])
		anim.seek(float(s[1]), true)
		anim.pause()
		var dirs := {"back": Vector3(0, 0.35, 1), "side": Vector3(1, 0.2, 0), "front": Vector3(0, 0.2, -1),
			"back34": Vector3(0.7, 0.35, 0.8)}
		var d: Vector3 = (dirs[s[2]] as Vector3).normalized()
		var c := Vector3(0, 0.5, 0)
		cam.look_at_from_position(c + d * 3.3, c)
	if f % 3 == 2:
		root.get_texture().get_image().save_png("%s_%s_%s_%s.png" % [prefix, s[0], s[1], s[2]])
		i += 1
	return false
