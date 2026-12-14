extends SceneTree
var f := 0
var main: Node
var p: Node
var w: Node
var cam: Camera3D
var frames_with := 0
var samples := 0
var sizes: Array = []
var flock_frames := 0
func _initialize() -> void:
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
	p.set("crash_enabled", false)
	w = main.get_node("Wildlife")
func _vis(n: Node3D, span: float) -> float:
	var pos := n.global_position
	if cam.is_position_behind(pos): return -1.0
	var sp := cam.unproject_position(pos)
	var vs := Vector2(960, 600)
	if sp.x < 0 or sp.y < 0 or sp.x > vs.x or sp.y > vs.y: return -1.0
	var d := cam.global_position.distance_to(pos)
	return span * n.scale.x / (2.0 * d * tan(deg_to_rad(cam.fov) * 0.5)) * vs.y
func _process(_d: float) -> bool:
	f += 1
	if f == 2:
		cam = main.get_node("FollowCamera")
		root.size = Vector2i(960, 600)
	if f == 5 or f % 150 == 0: p.push()
	if f > 60 and f % 10 == 0:
		samples += 1
		var any := false
		for g in w.get("_gulls"):
			var px := _vis(g["node"], 1.2)
			if px > 0: any = true; sizes.append(px)
		var fl := false
		for fk in w.get("_flocks"):
			for b in fk["birds"]:
				if _vis(b["node"], 0.4) > 0: fl = true
		if any: frames_with += 1
		if fl: flock_frames += 1
	if f >= 60 * 50:
		sizes.sort()
		var med = sizes[sizes.size() / 2] if sizes.size() > 0 else 0
		print("gull on screen %.0f%% of samples, median span %.1f px, flock on screen %.0f%%" % [100.0 * frames_with / samples, med, 100.0 * flock_frames / samples])
		quit()
	return false
