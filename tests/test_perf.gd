extends SceneTree
var main: Node
var gov: Node
var f := 0
var fails := 0
func ok(c: bool, m: String) -> void:
	print(("PASS " if c else "FAIL ") + m)
	if not c: fails += 1
func _initialize() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://prestanda.cfg"))
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
func _process(_d: float) -> bool:
	f += 1
	if f == 10:
		for c in main.get_node("Game").get_children():
			if c.get_script() and str(c.get_script().resource_path).ends_with("perf_governor.gd"):
				gov = c
		ok(gov != null, "mätaren finns på mobilen")
		ok(gov.level == 0, "börjar på full kvalitet")
	if f == 200:
		ok(gov.level == 0, "jämna 60 bilder/s ändrar ingenting")
		for i in 400:
			gov._process(0.05)     # 20 bilder/s
		ok(gov.level == 2, "segt: sänker till nivå 2 och väntar där (nu %d)" % gov.level)
		var sun := main.find_children("*", "DirectionalLight3D", true, false)[0] as DirectionalLight3D
		ok(sun.shadow_enabled, "skuggorna kvar mitt i åket")
		ok(root.scaling_3d_scale < 0.9, "lägre 3D-upplösning direkt (%.2f)" % root.scaling_3d_scale)
		var game := main.get_node("Game")
		game.state = 0
		gov._process(0.016)
		ok(not sun.shadow_enabled, "skuggorna av mellan åken")
		game.state = 1
		for i in 800:
			gov._process(0.05)
		ok(root.scaling_3d_scale < 0.8, "ännu lägre 3D-upplösning (%.2f)" % root.scaling_3d_scale)
		ok(gov.level == 4 and Engine.max_fps == 30, "sista steget: jämna 30 bilder/s")
		var cfg := ConfigFile.new()
		ok(cfg.load("user://prestanda.cfg") == OK and int(cfg.get_value("perf", "level")) == 4, "nivån sparas")
		Engine.max_fps = 0
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://prestanda.cfg"))
		print("RESULT failures=%d" % fails)
		return true
	return false
