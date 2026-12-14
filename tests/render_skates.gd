extends SceneTree
## Närbilder på åkaren med rullskridskor: snett bakifrån, från sidan och framifrån, i farten.
var f := 0
var main: Node
var p: Node3D
var cam: Camera3D
var views := [[2.2, 1.4, 1.3], [0.2, 2.2, 0.6], [-2.4, 0.9, 1.0], [0.9, -1.7, 0.35]]
func _initialize() -> void:
	main = load("res://scenes/AlpineLevel.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
	cam = main.get_node("FollowCamera")
func _process(_d: float) -> bool:
	f += 1
	if f < 60:
		return false
	var i := int((f - 60) / 20)
	if i >= views.size():
		return true
	cam.set_physics_process(false)
	var v: Array = views[i]
	var b := p.global_transform.basis
	cam.global_position = p.global_position + b.z * v[0] + b.x * v[1] + Vector3.UP * v[2]
	cam.look_at(p.global_position + Vector3.UP * 0.55)
	cam.fov = 40.0
	if (f - 60) % 20 == 19:
		root.get_texture().get_image().save_png("%s_%d.png" % [OS.get_cmdline_user_args()[0], i])
	return false
