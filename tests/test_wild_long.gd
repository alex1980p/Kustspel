extends SceneTree
var f := 0
var main: Node
var p: Node
var w: Node
var seen := {"cat": 0, "gull": 0, "butterfly": 0}
var flocks := 0
var took_off := 0
var hopped := 0
func _initialize() -> void:
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
	p.set("crash_enabled", false)
	w = main.get_node("Wildlife")
func _physics_process(_d: float) -> bool:
	f += 1
	if f == 5 or f == 30 or f % 240 == 0: p.push()
	if f % 60 == 0:
		var kinds := {}
		for a in w.get("_ground"):
			kinds[a["kind"]] = kinds.get(a["kind"], 0) + 1
			if a["kind"] == "gull" and a["fly"] > 0.0: took_off += 1
			if a["kind"] == "cat" and a["hop"] >= 0.0: hopped += 1
		for k in kinds: seen[k] = maxi(seen[k], kinds[k])
		flocks = maxi(flocks, (w.get("_flocks") as Array).size())
		if f % 600 == 0:
			var md := 0.0
			for g in w.get("_gulls"): md = maxf(md, (g["node"] as Node3D).global_position.distance_to(p.global_position))
			print("maxgull=%.0f " % md, "t=%ds dist=%.0f sky=%d flocks=%d ground=%s children=%d" % [f / 60, p.get("distance"), (w.get("_gulls") as Array).size(), (w.get("_flocks") as Array).size(), kinds, w.get_child_count()])
	if f >= 60 * 80:
		print("max per kind ", seen, " flocks ", flocks, " takeoff-frames ", took_off, " hop-frames ", hopped)
		quit()
	return false
