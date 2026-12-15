extends SceneTree
## Alpvägens Betesvägar (alley.gd + pasture.gd): planen, in på omvägen, färisten, höbalen,
## kullen och bommen – en gång rakt in i allt (snubbel, ingen vurpa) och en gång rätt
## (manual, hopp, huka). Kör: --headless --fixed-fps 60 --path . --script tests/test_pasture.gd
var main: Node
var f := 0
var step := 0
var failures := 0
var ids: Array = []
var run := 0               # 0 = krocka med allt, 1 = klara allt
var seen := {}
var log_names: Array = []
var max_air := 0.0
const ALLEY := preload("res://scripts/alley.gd")
const COURSE := preload("res://scripts/course.gd")

func ok(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c:
		failures += 1

func _initialize() -> void:
	COURSE.configure("coast")
	var coast: Array = ALLEY.indices()
	coast.sort()
	ok(coast == [3, 7, 11, 16], "kustens gränder oförändrade %s" % [coast])
	main = load("res://scenes/AlpineLevel.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	ids = ALLEY.indices()
	ids.sort()
	ok(ids.size() >= 3, "alpvägen har Betesvägar %s" % [ids])
	ok(ALLEY.WIGGLE > 0.0 and ALLEY.OUT_LAT != 12.5, "egen form på alpvägen")

func _process(_d: float) -> bool:
	f += 1
	var game := main.get_node("Game")
	var p := main.get_node("Player")
	var tricks = p.get("alpine_tricks")
	# Fånga popup-texter och kombons moment (trick_failed visar en popup, trick_points
	# lägger till ett moment i kombon).
	var t: String = game.get("_trick_label").text
	if t != "" and not log_names.has(t):
		log_names.append(t)
	for n in game.get("combo_names"):
		if not log_names.has(n):
			log_names.append(n)
	match step:
		0:
			if f > 20 and not game.call("_is_warming"):
				game.call("start")
				step = 1
		1:
			if f > 100:
				var idx: int = ids[run]
				p.set("distance", ALLEY.start_s(idx) - 30.0)
				p.set("teleported", true)
				seen = {}
				max_air = 0.0
				step = 2
		2:
			var idx: int = ids[run]
			var a: float = float(p.get("distance")) - idx * 60.0
			p.set("forward_speed", maxf(float(p.get("forward_speed")), 13.0) if a < 40.0 or a > 52.0 else float(p.get("forward_speed")))
			if int(p.get("alley_idx")) < 0 and a < ALLEY.FORK:
				p.set("lateral", 1.5)
			if a > 20.0 and not seen.has("in"):
				seen["in"] = true
				ok(int(p.get("alley_idx")) == idx, "kör in på Betesvägen (%d)" % run)
				var past: Node = main.get_node("Hazards/Pasture")
				ok(past.get("items").size() == 3, "färist, höbal och bom utlagda")
			var bale_off := 0.0
			var past: Node = main.get_node("Hazards/Pasture")
			for it in past.get("items"):
				if it["kind"] == "bale" and it["idx"] == idx:
					bale_off = it["off"]
			if int(p.get("alley_idx")) == idx and a > 36.0 and a < 51.0:
				p.set("alley_off", bale_off)        # rakt mot balen
			if run == 1:
				if a > 24.0 and a < 33.0:
					Input.action_press("manual")
				elif a >= 33.0 and a < 34.0:
					Input.action_release("manual")
				if a > 45.5 and not seen.has("jump"):
					seen["jump"] = true
					tricks.call("request_jump")
				if a > 88.0 and a < 98.0:
					Input.action_press("tuck")
				elif a >= 98.0:
					Input.action_release("tuck")
			if a > 56.0 and a < 85.0:
				max_air = maxf(max_air, float(p.get("air_height")) - float(p.get("ground_height")))
			if not seen.has("speed_bale") and a > 50.5:
				seen["speed_bale"] = float(p.get("forward_speed"))
			if a > ALLEY.MERGE + 6.0:
				ok(int(p.get("alley_idx")) == -1, "tillbaka på vägen (%d)" % run)
				ok(not bool(p.get("is_crashed")), "ingen vurpa (%d)" % run)
				ok(max_air > 0.4, "kullen ger luft (%.2f m)" % max_air)
				var names: Array = log_names
				if run == 0:
					ok(names.has("Rakt in i höbalen!"), "rakt in i balen = snubbel")
					ok(names.has("Bommen! Huka nästa gång"), "bommen utan att huka = snubbel")
					ok(names.has("Tappade fästet på färisten"), "färisten utan manual")
				else:
					ok(names.has("Manual över färisten"), "manual över färisten")
					ok(names.has("Höbalshopp"), "hopp över balen")
					ok(names.has("Under bommen"), "huka under bommen")
				log_names.clear()
				run += 1
				if run >= 2:
					print("failures=", failures)
					return true
				step = 1
	return f > 6000

