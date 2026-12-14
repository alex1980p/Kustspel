extends SceneTree
## Snälla hinder: pöl (mjuk inbromsning), katt (snubbel / nära ögat), apelsiner (fri fil / träff).
const ALLEY := preload("res://scripts/alley.gd")
var main: Node
var player: Node
var hz: Node
var failures := 0
var mode := ""
var t := 0.0
var placed := false
var crashed := false
var target: Dictionary = {}
var v_before := -1.0
var v_after := -1.0
var t_hit := -1.0
var events: Array = []
var stumbled := false
var min_gap := 99.0
var hits := 0
var idx := -1
var lane_off := 0.0

func _initialize() -> void:
	mode = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "puddle"
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	player = main.get_node("Player")
	hz = main.get_node("Hazards")
	player.connect("crashed", func(_s: float): crashed = true)

func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1

func _find(list_name: String, pred: Callable) -> Dictionary:
	for e in hz.get(list_name):
		if pred.call(e):
			return e
	return {}

func _physics_process(delta: float) -> bool:
	t += delta
	if t > 40.0:
		check(false, "timeout")
		_finish()
		return true
	if not bool(player.get("active")):
		return false
	var d: float = player.get("distance")
	var v: float = player.get("forward_speed")
	var label: Label = main.get_node("Game").get("_trick_label")
	if label and label.modulate.a > 0.5 and (events.is_empty() or events[-1] != label.text):
		events.append(label.text)
	if not placed:
		# Låt hindren placeras ut först.
		if t < 0.5:
			return false
		placed = true
		if mode == "puddle":
			target = _find("_puddles", func(e): return e["alley"] < 0 and e["s"] > 100.0)
			if target.is_empty():
				hz.get("_puddles").append(hz.call("_new_puddle", 160.0, 1.4, 0.0, 1.5, 0.8, -1))
				target = hz.get("_puddles")[-1]
			check(not target.is_empty(), "det finns en pöl på vägen")
			if target.is_empty():
				_finish(); return true
			player.set("distance", target["s"] - 30.0)
		elif mode.begins_with("cat"):
			# Skapa en katt framför spelaren på en säker plats.
			var s := 150.0
			for i in ALLEY.indices():
				if absf(ALLEY.start_s(i) - s) < 30.0:
					s += 60.0
			hz.get("_cats").append(hz.call("_new_cat", s))
			target = hz.get("_cats")[-1]
			player.set("distance", s - 60.0)
		else:
			idx = ALLEY.indices()[0]
			player.set("distance", ALLEY.start_s(idx) - 25.0)
			player.set("lateral", 1.3)
		player.set("forward_speed", 16.0)
		player.set("teleported", true)
		return false
	match mode:
		"puddle":
			player.set("lateral", target["lat"])
			if target["hit"] and v_before < 0.0:
				v_before = v
				t_hit = t
			if t_hit > 0.0 and t - t_hit >= 1.0 and v_after < 0.0:
				v_after = v
				_finish(); return true
			if d > target["s"] + 40.0 and t_hit < 0.0:
				check(false, "åkte igenom pölen utan att den märktes")
				_finish(); return true
		"cat_hit", "cat_near":
			var c: Dictionary = target
			if c["s"] - d < 12.0 and c["s"] > d:
				var want: float = c["lat"] + (0.0 if mode == "cat_hit" else 0.95)
				player.set("lateral", clampf(want, -2.0, 2.0))
			if not c["passed"] and c["s"] - d < 1.2:
				v_before = v
			if c["passed"] and t_hit < 0.0:
				t_hit = t
				stumbled = float(player.get("_wobble")) > 0.5
			if t_hit > 0.0 and t - t_hit > 0.8:
				v_after = v
				_finish(); return true
			if d > c["s"] + 10.0 and t_hit < 0.0:
				check(false, "passerade inte katten (state=%s lat=%.2f)" % [c["state"], c["lat"]])
				_finish(); return true
		"oranges_free", "oranges_hit":
			var ai: int = player.get("alley_idx")
			if ai < 0 and d < ALLEY.start_s(idx) + 2.0:
				player.set("lateral", 1.3)
			if ai >= 0:
				# Välj fil: den fria (eller en fil med apelsiner).
				var crate: Dictionary = {}
				for c in hz.get("_crates"):
					if c["idx"] == idx and not crate.has("s") and (c["s"] > d - 5.0):
						crate = c
				if not crate.is_empty():
					var lanes: Array = hz.LANES
					var li: int = crate["free_lane"]
					if mode == "oranges_hit":
						for o in hz.get("_oranges"):
							if o["s"] > d and not o["hit"] and o["delay"] <= 0.0:
								li = o["lane"]
								break
					lane_off = lanes[li]
				player.set("alley_off", lane_off)
				# Mät minsta fria lucka per sträcka: för varje apelsinrad, finns en fil utan apelsin?
				var by_s := {}
				for o in hz.get("_oranges"):
					if o["delay"] <= 0.0 and not o["hit"] and o["idx"] == idx:
						var key := int(o["s"] / 1.5)
						if not by_s.has(key):
							by_s[key] = []
						by_s[key].append(o["off"])
				for key in by_s:
					var offs: Array = by_s[key]
					offs.append(-ALLEY.HALF); offs.append(ALLEY.HALF)
					offs.sort()
					var best := 0.0
					for i in offs.size() - 1:
						best = maxf(best, offs[i + 1] - offs[i])
					min_gap = minf(min_gap, best)
			if ai < 0 and d > ALLEY.end_s(idx):
				_finish(); return true
	return false

func _finish() -> void:
	print("mode=%s events=%s v_before=%.2f v_after=%.2f crashed=%s" % [mode, events, v_before, v_after, crashed])
	match mode:
		"puddle":
			check(v_before > 0.0, "pölen träffades")
			var drop := 1.0 - v_after / maxf(v_before, 0.01)
			print("speed drop over 1 s: %.0f %%" % (drop * 100.0))
			check(drop > 0.12 and drop < 0.35, "farten sänks mjukt ~25 % (inkl. nedförsbacken)")
		"cat_hit":
			check(stumbled, "snubblar på katten")
			check(v_after < v_before * 0.75, "tappar fart av snubblet")
			check(events.has("Oj, katten!"), "popup Oj, katten!")
		"cat_near":
			check(events.has("Nära ögat!"), "popup Nära ögat!")
			check(v_after > v_before, "fartboost")
			check(not stumbled, "ingen snubbling")
		"oranges_free":
			var n := 0
			for o in hz.get("_oranges"):
				n += 1
			print("min free gap %.2f m" % min_gap)
			check(min_gap >= 1.0, "alltid en lucka på minst 1 m mellan apelsinerna")
			check(not events.has("Hoppsan!"), "ingen träff i den fria filen")
		"oranges_hit":
			check(events.has("Hoppsan!"), "kör på en apelsin")
	check(not crashed, "ingen vurpa")
	print("RESULT failures=%d" % failures)
	quit()
