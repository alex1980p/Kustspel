extends SceneTree
## Samlarobjekt. Läge: row | miss | star | garland
var main: Node
var p: Node
var col: Node
var hz: Node
var game: Node
var mode := ""
var t := 0.0
var placed := false
var failures := 0
var targets: Array = []
var popups: Array = []
var max_streak := 0
var flow_seen := false
var max_mult := 1
var score0 := 0
var trick_pressed := false
var crashed := false
var refetched := false

func _initialize() -> void:
	mode = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "row"
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
	col = main.get_node("Collectibles")
	hz = main.get_node("Hazards")
	game = main.get_node("Game")
	p.connect("crashed", func(_s: float): crashed = true)

func check(c: bool, m: String) -> void:
	print(("PASS " if c else "FAIL ") + m)
	if not c: failures += 1

func _physics_process(delta: float) -> bool:
	t += delta
	if t > 30.0:
		check(false, "timeout"); _finish(); return true
	if not bool(p.get("active")): return false
	var label: Label = game.get("_trick_label")
	if label and label.modulate.a > 0.5 and (popups.is_empty() or popups[-1] != label.text):
		popups.append(label.text)
	max_streak = maxi(max_streak, col.get("streak"))
	if float(col.get("flow_left")) > 0.0: flow_seen = true
	max_mult = maxi(max_mult, col.get("flow_mult"))
	var d: float = p.get("distance")
	if not placed:
		if t < 0.6: return false
		placed = true
		match mode:
			"row", "miss":
				# Första lyktraden på vägen.
				var g := -1
				for it in col.get("_items"):
					if it["kind"] == "lantern" and it["s"] > 60.0 and g < 0 and float(it["y"]) < 1.5:
						g = it["group"]
					if g >= 0 and it["group"] == g:
						targets.append(it)
				pass
			"star":
				for e in hz.get("_ramps"): e["node"].queue_free()
				hz.get("_ramps").clear()
				var r = hz.call("_new_ramp", 260.0, "kicker")
				hz.get("_ramps").append(r)
				targets = [r]
				p.set("distance", 220.0)
			"garland":
				for it in col.get("_items"):
					if it["kind"] == "bulb" and (targets.is_empty() or it["group"] == targets[0]["group"]):
						targets.append(it)
				check(targets.size() >= 8, "en girlang med %d lampor" % targets.size())
				pass
		p.set("forward_speed", 14.0)
		if mode == "star":
			p.set("teleported", true)
		score0 = game.get("score")
		return false
	if mode != "star" and t < 0.8:
		return false
	if mode != "star" and not refetched:
		refetched = true
		var kind := "bulb" if mode == "garland" else "lantern"
		var g := -1
		var best := 1e9
		for it in col.get("_items"):
			if it["kind"] == kind and it["s"] > d + 5.0 and it["s"] < best and float(it["y"]) - (0.0 if kind == "bulb" else 0.0) < 1.5 + (1.0 if kind == "bulb" else 0.0):
				best = it["s"]; g = it["group"]
		targets.clear()
		for it in col.get("_items"):
			if it["group"] == g: targets.append(it)
		print("refetched %d targets from s=%.1f (player %.1f)" % [targets.size(), best, d])
	match mode:
		"row", "miss":
			var next: Dictionary = {}
			for it in targets:
				var nd = it["node"]
				if is_instance_valid(nd) and nd.visible and absf(nd.scale.x - 1.0) < 0.05 and it["s"] > d - 0.5 and next.is_empty():
					next = it
			if not next.is_empty():
				var lat: float = next["lat"]
				if mode == "miss" and _taken_count() >= 3:
					lat = -2.0 if lat > 0.0 else 2.0
				p.set("lateral", lat)
			if d > targets[-1]["s"] + 3.0:
				_finish(); return true
		"star":
			var r: Dictionary = targets[0]
			p.set("lateral", r["lat"])
			var air: float = float(p.get("air_height")) - float(p.get("ground_height"))
			if bool(p.get("airborne")) and air > 0.3 and not trick_pressed:
				trick_pressed = true
				p.call("do_trick", "kickflip")
			if d > r["s"] + r["len"] + 20.0:
				_finish(); return true
		"garland":
			if p.get("grind") == "" and d < targets[0]["s"] - 0.5 and d > targets[0]["s"] - 3.0:
				for line in main.get_node("Road").grind_lines(d):
					if absf(line["lat"] - targets[0]["lat"]) < 0.05:
						p.set("lateral", line["lat"])
						p.set("air_height", line["h"])
						p.call("_start_grind", line)
			if p.get("grind") != "":
				p.set("grind_balance", 0.0)
			if d > targets[-1]["s"] + 3.0:
				_finish(); return true
	return false

func _taken_count() -> int:
	var n := 0
	for it in targets:
		if it["taken"]: n += 1
	return n

func _finish() -> void:
	var got := 0
	if mode != "star":
		got = _taken_count()
	print("mode=%s got=%d/%d collected=%d max_streak=%d flow=%s mult=%d streak_now=%d score+%d popups=%s hud=%s" % [mode, got, targets.size(), col.get("collected"), max_streak, flow_seen, max_mult, col.get("streak"), int(game.get("score")) - score0 + int(game.get("combo_points")), popups, main.get_node("HUD").get("_count_label").text])
	match mode:
		"row":
			check(got == targets.size(), "alla lyktor i raden")
			check(flow_seen and max_mult >= 2, "Flow-läge med multiplikator")
			check(popups.has("Flow!"), "Flow!-popup")
			check(main.get_node("HUD").get("_count") == col.get("collected"), "HUD-räknaren följer med")
		"miss":
			check(max_streak >= 3 and col.get("streak") == 0, "en miss nollställer raden")
		"star":
			check(popups.has("Stylish Air!"), "stjärna under trick = Stylish Air!")
		"garland":
			check(got >= targets.size() - 1, "girlangen plockas när man grindar (%d/%d)" % [got, targets.size()])
	check(not crashed, "ingen vurpa")
	print("RESULT failures=%d" % failures)
	quit()
