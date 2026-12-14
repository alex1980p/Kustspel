extends SceneTree
## Checkpoints: poäng i tid, vurpa -> fortsätt från checkpointen med poäng/tid/lyktor kvar.
## Kör: --headless --fixed-fps 60 --path . --script tests/test_checkpoint.gd -- [alpine|coast]
## Utan --headless sparas bilder (SHOT=prefix) av porten och efter återstarten.
var main: Node
var f := 0
var step := 0
var mark := 0
var failures := 0
var level := "alpine"
var saved := {}
var shot := ""

func ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c:
		failures += 1

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		level = a[0]
	shot = OS.get_environment("SHOT")
	var sc := "res://scenes/AlpineLevel.tscn" if level == "alpine" else "res://Main.tscn"
	main = load(sc).instantiate()
	root.add_child(main)
	current_scene = main

func _process(_d: float) -> bool:
	f += 1
	if current_scene == null or not current_scene.has_node("Game"):
		return f > 9000
	var game := current_scene.get_node("Game")
	var p := current_scene.get_node("Player")
	match step:
		0:
			if f > 20 and not game.call("_is_warming"):
				ok(game.get("_checkpoints") != null, "portarna finns")
				game.call("start")
				step = 1; mark = f
		1:
			# Åk fort rakt fram förbi första checkpointen.
			p.set("forward_speed", maxf(p.get("forward_speed"), 22.0)); p.set("lateral", 0.0)
			var d: float = p.get("distance")
			if shot != "" and d > 375.0 and d < 376.0:
				root.get_texture().get_image().save_png(shot + "_gate.png")
			if d > 420.0:
				ok(int(game.get("cp_next")) == 1, "checkpoint 1 nådd")
				var r: Dictionary = game.get("resume")
				ok(r.get("idx", -1) == 0, "läget sparat vid checkpoint 1")
				ok(int(game.get("score")) >= int(game.get("checkpoint_points")), "poäng för checkpoint i tid (%d)" % game.get("score"))
				saved = r.duplicate()
				step = 2; mark = f
		2:
			p.set("forward_speed", maxf(p.get("forward_speed"), 15.0)); p.set("lateral", 0.0)
			if f - mark > 60:
				p.call("_crash", 1.0)
				step = 3; mark = f
		3:
			if f - mark > 400:
				ok(int(game.get("state")) == 2, "vurpa")
				ok(game.get("_cp_button").visible, "knappen Fortsätt från checkpoint syns")
				if shot != "":
					root.get_texture().get_image().save_png(shot + "_crash.png")
				game.call("restart_from_checkpoint")
				step = 4; mark = f
		4:
			if f - mark > 120 and current_scene != main:
				var d: float = p.get("distance")
				ok(absf(d - float(saved["s"])) < 25.0, "startar vid checkpoint 1 (%.0f m)" % d)
				ok(int(game.get("score")) >= int(saved["score"]), "poängen kvar (%d)" % game.get("score"))
				ok(float(game.get("run_time")) >= float(saved["run_time"]) and float(game.get("run_time")) < float(saved["run_time"]) + 4.0, "tiden från checkpointen")
				ok(int(game.get("state")) == 1 and bool(p.get("active")), "åker direkt")
				ok(int(game.get("cp_next")) == 1, "nästa checkpoint är 2")
				var col := current_scene.get_node("Collectibles")
				ok(int(col.get("collected")) == int(saved["lanterns"]), "lyktorna kvar (%d)" % col.get("collected"))
				var road := current_scene.get_node("Road")
				ok(int(road.call("chunk_count")) > 3, "vägen byggd runt spelaren")
				if shot != "":
					root.get_texture().get_image().save_png(shot + "_resume.png")
				step = 5; mark = f
		5:
			p.set("forward_speed", maxf(p.get("forward_speed"), 15.0)); p.set("lateral", 0.0)
			if f - mark > 180:
				ok(not bool(p.get("is_crashed")), "åker vidare utan vurpa")
				game.call("leave", false)   # menyns Börja om: från början, rensar läget
				step = 6; mark = f
		6:
			if f - mark > 120:
				ok(game.get("resume").is_empty() and float(p.get("distance")) < 60.0, "Börja om: från början")
				print("failures=", failures)
				return true
	return f > 9000
