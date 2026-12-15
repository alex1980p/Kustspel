extends SceneTree
## Spöket (ghost.gd): åk 1 spelas in och sparas vid vurpan, åk 2 visar spöket (rätt plats,
## syns när det är långt från spelaren), ett kortare åk skriver inte över, och på/av.
## Kör: --headless --fixed-fps 60 --path . --script tests/test_ghost.gd -- alpine|coast
## (SHOT_PREFIX=<sökväg> och utan --headless sparar en bild av spöket.)
const COURSE := preload("res://scripts/course.gd")
const GHOST := preload("res://scripts/ghost.gd")
const GAME := preload("res://scripts/game.gd")
var main: Node
var f := 0
var step := 0
var failures := 0
var level := "alpine"
var run := 0
var t0 := 0
var first_dist := 0.0

func ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c:
		failures += 1

func _scene() -> String:
	return "res://scenes/AlpineLevel.tscn" if level == "alpine" else "res://Main.tscn"

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a in ["alpine", "coast"]:
			level = a
	COURSE.configure(level)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GHOST.save_path()))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://kustskate.cfg"))
	_load()

func _load() -> void:
	if main:
		main.queue_free()
	main = load(_scene()).instantiate()
	root.add_child(main)
	current_scene = main
	f = 0
	step = 0

func _process(_d: float) -> bool:
	f += 1
	var game := main.get_node("Game")
	var p := main.get_node("Player")
	var ghost: Node = main.get_node_or_null("Ghost")
	match step:
		0:
			if f > 20 and not game.call("_is_warming"):
				if run == 1:
					ok(ghost != null and ghost.call("has_ghost"), "spöket laddat")
					var gv: Node3D = ghost.get_node_or_null("GhostRider")
					ok(gv != null and gv.visible, "spöket syns (på från början)")
				game.call("start")
				t0 = f
				step = 1
		1:
			var t: float = game.get("run_time")
			if run == 1 and t > 4.0:
				# Spelaren bromsas: spöket (det första åket) ska ligga före och synas.
				p.set("forward_speed", minf(float(p.get("forward_speed")), 3.0))
			if run == 1 and t > 8.0 and not ghost.has_meta("checked"):
				ghost.set_meta("checked", true)
				var gv: Node3D = ghost.get_node("GhostRider")
				var d := gv.global_position.distance_to((p.get_node("Visual") as Node3D).global_position)
				var a: float = (ghost.get("_mat") as StandardMaterial3D).albedo_color.a
				ok(d > 4.0, "spöket ligger före den bromsade spelaren (%.1f m)" % d)
				ok(a > 0.3, "spöket syns på avstånd (alfa %.2f)" % a)
				var gs: float = gv.global_position.y
				ok(is_finite(gs), "spökets läge är giltigt")
				var shot := OS.get_environment("SHOT_PREFIX")
				if shot != "":
					root.get_texture().get_image().save_png(shot + "ghost_%s.png" % level)
			var crash_at := 10.0 if run != 2 else 5.0
			if t > crash_at:
				p.call("_crash", 1.0)
				step = 2
				t0 = f
		2:
			if f == t0 + 5:
				var meta: Dictionary = ghost.call("best_meta")
				if run == 0:
					first_dist = float(meta.get("dist", 0.0))
					ok(FileAccess.file_exists(GHOST.save_path()), "åket sparat som spöke")
					ok(not bool(meta.get("finished", true)) and first_dist > 50.0, "sparat: vurpa vid %.0f m" % first_dist)
				elif run == 1:
					# Åk 2 bromsades: kortare, så det första ligger kvar.
					ok(absf(float(meta.get("dist", 0.0)) - first_dist) < 0.5, "kortare åk skriver inte över")
				else:
					ok(absf(float(meta.get("dist", 0.0)) - first_dist) < 0.5, "kortare åk skriver inte över (2)")
					# På/av: knappen i hörnet.
					var corner: Node = game.get("_corner")
					corner.call("_toggle_ghost")
					var gv: Node3D = ghost.get_node("GhostRider")
					ok(not gv.visible and not GHOST.is_on(), "spöket av")
					corner.call("_toggle_ghost")
					ok(gv.visible and GHOST.is_on(), "spöket på igen")
					print("failures=", failures)
					DirAccess.remove_absolute(ProjectSettings.globalize_path(GHOST.save_path()))
					return true
				GAME.resume = {}
				run += 1
				step = 3
				t0 = f
		3:
			if f > t0 + 10:
				_load()
	return f > 3000
