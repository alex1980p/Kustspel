extends SceneTree
## Svänger hårt fram och tillbaka nerför banan och mäter var åkaren hamnar på skärmen.
var main: Node
var p: Node
var cam: Camera3D
var f := 0
var outside := 0
var near_edge := 0
var worst := 0.0
var worst_at := ""
var n := 0
var alley_out := 0
func _initialize() -> void:
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
	p.set("crash_enabled", false)
func _process(_d: float) -> bool:
	f += 1
	if cam == null:
		cam = root.get_viewport().get_camera_3d()
	if f > 60:
		# Byt håll var 70:e bildruta; ibland hålls svängen länge.
		var phase := (f / 70) % 2
		Input.action_release("steer_left"); Input.action_release("steer_right")
		Input.action_press("steer_left" if phase == 0 else "steer_right")
		if (f / 400) % 2 == 1:
			Input.action_press("tuck")
		else:
			Input.action_release("tuck")
	if f > 120 and not p.get("ragdoll_active"):
		var w := root.get_visible_rect().size
		var pts := [p.global_position + Vector3.UP * 0.2, p.global_position + Vector3.UP * 1.5]
		var fr := 0.0
		var out := false
		for q in pts:
			if cam.is_position_behind(q):
				out = true; fr = 9.0; continue
			var sp := cam.unproject_position(q)
			var e := absf(sp.x - w.x * 0.5) / (w.x * 0.5)
			fr = maxf(fr, e)
			if sp.x < 0 or sp.x > w.x or sp.y > w.y or sp.y < 0:
				out = true
				if outside % 15 == 0: print("UT s=%.0f sp=%s h=%.1f air=%.2f ground=%s gränd=%d" % [p.get("distance"), sp, q.y - p.global_position.y, p.get("air_height"), p.get("ground_height"), p.get("alley_idx")])
		n += 1
		if out:
			outside += 1
			if int(p.get("alley_idx")) >= 0: alley_out += 1
		if fr > 0.8: near_edge += 1
		if fr > worst:
			worst = fr; worst_at = "s=%.0f lat=%.2f gränd=%d" % [p.get("distance"), p.get("lateral"), p.get("alley_idx")]
	if f > 120 and (p.get("distance") > 1500.0 or f > 9000):
		print("bildrutor=%d utanför=%d (i gränd %d) nära kanten=%d värst=%.2f vid %s" % [n, outside, alley_out, near_edge, worst, worst_at])
		return true
	return false
