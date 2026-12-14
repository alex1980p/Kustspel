extends SceneTree
var f := 0
var main: Node
var p: Node3D
var crash_f := -1
var ch: Node
var rag: Node
var minb := {}
var maxb := {}
var start_pos := Vector3.ZERO
var fails := 0
func check(c: bool, m: String) -> void:
	print(("OK   " if c else "FAIL ") + m)
	if not c: fails += 1
func _initialize() -> void:
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
	ch = p.get_node("Visual/Rider/Character")
func _physics_process(_d: float) -> bool:
	f += 1
	if f == 5 or f == 30: p.push()
	var dir: String = "steer_left" if "left" in OS.get_cmdline_user_args() else "steer_right"
	if f == 99 and "fast" in OS.get_cmdline_user_args(): p.set("forward_speed", 22.0)
	if f == 100: Input.action_press(dir)
	if crash_f < 0 and p.get("is_crashed"):
		crash_f = f
		Input.action_release(dir)
		rag = ch.call("ragdoll")
		print("CRASH f=%d speed_before? active=%s" % [f, p.get("ragdoll_active")])
		start_pos = ch.call("ragdoll_focus")
		var sk: Skeleton3D = rag.get_parent()
		var hips := sk.find_bone("hips")
		var expect := sk.global_transform * sk.get_bone_global_pose(hips).origin
		print("hips body ", start_pos, " bone ", expect)
	if crash_f > 0:
		var t := (f - crash_f) / 60.0
		for b in ["shin.L", "shin.R", "forearm.L", "forearm.R"]:
			var v: float = rag.call("bend_deg", b)
			minb[b] = minf(minb.get(b, 999.0), v)
			maxb[b] = maxf(maxb.get(b, -999.0), v)
		if (f - crash_f) % 30 == 0:
			var fp: Vector3 = ch.call("ragdoll_focus")
			var lb = p.get("_loose_board")
			print("t=%.1f hips=%s dist=%.2f vel=%.2f landed=%s board=%s" % [t, fp.snapped(Vector3.ONE*0.01), fp.distance_to(start_pos), (ch.call("ragdoll_velocity") as Vector3).length(), p.get("has_landed"), (lb.global_position - start_pos).snapped(Vector3.ONE*0.01) if lb else "-"])
		if t > 6.0:
			for b in minb: print("%s bend min %.1f max %.1f" % [b, minb[b], maxb[b]])
			check(p.get("has_landed"), "ragdollen landade")
			for b in minb: check(minb[b] > -12.0 and maxb[b] < 175.0, "%s böjs bara åt rätt håll (%.0f..%.0f)" % [b, minb[b], maxb[b]])
			var fp: Vector3 = ch.call("ragdoll_focus")
			check(fp.distance_to(start_pos) > 2.0, "hon flög/gled framåt (%.1f m)" % fp.distance_to(start_pos))
			check((ch.call("ragdoll_velocity") as Vector3).length() < 0.6, "kroppen har stannat")
			var game := main.get_node("Game")
			var over := false
			for c in game.get_children():
				if c is Control and c.visible and c.modulate.a > 0.9: over = true
			check(over, "Åk igen syns")
			p.call("reset_ragdoll")
			check(not bool(rag.get("simulating")), "ragdollen nollställd")
			print("RESULT failures=%d" % fails)
			quit()
	if f > 2000:
		print("RESULT no crash")
		quit()
	return false
