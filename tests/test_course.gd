extends SceneTree
## Headless-test av banans slut: byn (zon, publik, hype), mållinjen (exakt tid), rampen,
## slowmotion, sista tricket i luften, plasket och resultatmenyn.

var main: Node
var player: Node
var road: Node
var game: Node
var cam: Node
var t := 0.0
var real_t := 0.0
var failures := 0
var step := 0
var min_scale := 1.0
var launched_at := -1.0
var trick_done := false
var score_before_trick := 0
var line_d := 0.0
var line_rt := 0.0
var saw_orbit := false
var max_air := -99.0
var water_entered := false
var hype_seen := 0
var banner_seen := false
var counted := {}


func _initialize() -> void:
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	player = main.get_node("Player")
	road = main.get_node("Road")
	game = main.get_node("Game")
	cam = main.get_viewport().get_camera_3d() if main.get_viewport() else null
	player.connect("launched", func(): launched_at = real_t)


func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1


func _process(delta: float) -> bool:
	real_t += delta / maxf(Engine.time_scale, 0.01)
	return false


func _physics_process(delta: float) -> bool:
	t += delta
	min_scale = minf(min_scale, Engine.time_scale)
	var d: float = player.get("distance")
	# Autopilot: håll sig mitt på vägen (styr emot kurvornas drift).
	var want: float = -float(player.get("lateral")) * 1.2 - float(player.get("drift")) / 3.6
	player.set("touch_steer", clampf(want, -1.0, 1.0))
	if fmod(t, 5.0) < delta:
		print("t=%.0f d=%.1f v=%.2f crashed=%s active=%s tuck=%s lat=%.2f" % [t, d, player.get("forward_speed"), player.get("is_crashed"), player.get("active"), player.get("tucking"), player.get("lateral")])
	if game.get("_banner").modulate.a > 0.5:
		banner_seen = true
	match step:
		0:
			if t > 0.3:
				# Hoppa fram till strax före byn.
				player.set("distance", 1140.0)
				player.set("forward_speed", 14.0)
				player.set("teleported", true)
				Input.action_press("tuck")
				step = 1
		1:
			if d > 1150.0 and d < 1160.0 and not counted.has("chunks"):
				counted["chunks"] = true
			if d > 1300.0 and not counted.has("village"):
				counted["village"] = true
				var crowds := []
				var peeps := []
				for n in main.find_children("*", "Node3D", true, false):
					if n.get_script() == preload("res://scripts/crowd_group.gd") and not String(n.name).begins_with("Crowd"):
						crowds.append(n)
					if String(n.name).contains("Spectator"):
						peeps.append(n)
				var boats := 0
				var cars := 0
				var signs := 0
				for n in main.find_children("*", "Node3D", true, false):
					var nm := String(n.name)
					if nm.begins_with("Boat"): boats += 1
					elif nm.begins_with("Car"): cars += 1
					elif nm.begins_with("ShopSign"): signs += 1
				print("byn: %d publikgrupper, %d åskådare, %d båtar, %d bilar, %d skyltar" % [crowds.size(), peeps.size(), boats, cars, signs])
				check(crowds.size() >= 6, "publikgrupper längs gatan")
				check(boats >= 6 and cars >= 2 and signs >= 4, "båtar, bilar och butiksskyltar i byn")
				var audio := main.get_node("Audio")
				check(float(audio.get("_crowd_target")) == 1.0, "sorlet i byn har startat (VillageZone)")
				check(banner_seen, "\"Byn – Sista spurten!\" visades")
				check(int(game.get("hype_points")) > 0, "Crowd Hype-bonus när man åker förbi publiken (%d p)" % int(game.get("hype_points")))
				# Antalet animerade åskådare ska vara begränsat (bara nära och synliga).
				var active := 0
				for ap in main.find_children("AnimationPlayer", "AnimationPlayer", true, false):
					if String(ap.get_parent().name).contains("Spectator") and ap.active:
						active += 1
				print("animerade åskådare: %d av %d" % [active, peeps.size()])
				check(active < peeps.size() * 0.6, "bara närliggande publik animeras")
				# Ett trick framför publiken ger extra jubel.
				hype_seen = int(game.get("hype_points"))
				player.call("do_trick", "kickflip")
			if d > 1340.0 and not counted.has("trickhype"):
				counted["trickhype"] = true
				print("hype efter trick: %d (före %d)" % [int(game.get("hype_points")), hype_seen])
			if bool(game.get("finished")) and line_rt == 0.0:
				line_rt = float(game.get("finish_time"))
				line_d = d
				var rt: float = game.get("run_time")
				print("mållinjen: d=%.2f, run_time=%.3f, finish_time=%.3f" % [d, rt, line_rt])
				check(rt - line_rt >= 0.0 and rt - line_rt < 0.05, "tiden stoppas exakt på linjen (korrigerat %.3f s)" % (rt - line_rt))
				var hud := main.get_node("HUD")
				check(absf(float(hud.get("_time")) - line_rt) < 0.001, "HUD-klockan fryses vid målet")
			if bool(player.get("finale")):
				step = 2
				check(line_rt > 0.0, "mållinjen passerades före rampen")
		2:
			max_air = maxf(max_air, float(player.get("air_height")))
			if Engine.time_scale < 0.5 and not trick_done:
				trick_done = true
				score_before_trick = int(game.get("score")) + int(round(float(game.get("combo_points")))) * int(game.get("combo_mult"))
				Input.action_release("tuck")
				player.call("do_trick", "kickflip")
				check(player.get("trick") == "kickflip", "trick i luften under slowmotion")
			cam = root.get_camera_3d()
			if cam and cam.get("_orbit"):
				saw_orbit = true
			if bool(player.get("in_water")):
				water_entered = true
				step = 3
				print("vattnet: real_t sedan rampen %.2f s, min time_scale %.2f, högsta luft %.2f m" % [real_t - launched_at, min_scale, max_air])
				check(absf(min_scale - 0.3) < 0.01, "slowmotion 0.3 vid rampen")
				check(max_air > 1.5, "rampen kastar upp åkaren (%.2f m)" % max_air)
				check(saw_orbit, "kameran kretsar runt åkaren")
				var cheer: AudioStreamPlayer = main.find_children("FinishCheer", "AudioStreamPlayer", true, false)[0]
				check(cheer.playing, "jublet vid målet spelas")
		3:
			if int(game.get("state")) == 4 - 1 and not counted.has("fin"):
				counted["fin"] = true
				check(Engine.time_scale == 1.0, "time_scale tillbaka till 1.0")
				var sc: int = game.get("score")
				print("poäng: %d (före sista tricket %d)" % [sc, score_before_trick])
				check(sc >= score_before_trick + 300, "sista tricket räknas")
				var splash: GPUParticles3D = main.find_children("Splash", "GPUParticles3D", true, false)[0]
				check(splash.emitting, "plaskpartiklar")
				check(not bool(player.get("is_crashed")), "ingen vurpa i vattnet")
			if counted.has("fin") and game.get("_results").visible and game.get("_res_buttons").modulate.a > 0.99:
				var total: int = int(game.get("score")) + int(round(maxf(0.0, 120.0 - float(game.get("finish_time"))) * 100.0))
				var shown := String(game.get("_res_total").text).replace(" ", "").to_int()
				var stars := 0
				for st in game.get("_res_stars"):
					if st.modulate.a > 0.9:
						stars += 1
				print("resultat: trick %s, bonus %s, total %s, %d stjärnor" % [game.get("_res_trick").text, game.get("_res_bonus").text, game.get("_res_total").text, stars])
				check(shown == total, "totalpoängen räknades upp till rätt värde (%d)" % total)
				check(stars >= 1, "stjärnor visas")
				print("failures=%d" % failures)
				quit(1 if failures > 0 else 0)
				return true
	if t > 120.0:
		print("TIMEOUT step=%d d=%.1f" % [step, d])
		print("failures=%d" % (failures + 1))
		quit(1)
		return true
	return false
