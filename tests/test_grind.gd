extends SceneTree
var main: Node
var p: Node
var game: Node
var t := 0.0
var tt := 0.0
var latch_s1 := 0.0
var step := 0
var fails := 0
var mode := ""
var log := []
func check(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c: fails += 1
func _initialize() -> void:
	mode = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "rail"
	main = load("res://Main.tscn").instantiate()
	main.get_node("Player").grind_ended.connect(func(c): log.append("grind_ended clean=%s s=%.1f bal=%.2f v=%.1f s1=%s" % [c, p.distance, p.grind_balance, p.forward_speed, str(p.get("_grind_line"))]))
	main.get_node("Player").grind_started.connect(func(n, sf): log.append("grind_started %s %s s=%.1f lines=%s" % [n, sf, p.distance, str(main.get_node("Road").grind_lines(p.distance))]))
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
	main.get_node("Hazards").process_mode = Node.PROCESS_MODE_DISABLED   # slumpade ramper/pölar testas i test_ramps/test_hazards
	game = main.get_node("Game")
func _physics_process(d: float) -> bool:
	t += d
	tt += d
	if tt > 0.3 and tt < 3.5 and fmod(tt, 0.5) < d: p.push()
	if step == 0 and t > 3.5:
		Input.action_press("tuck"); step = 1
	if step == 1 and p.forward_speed < 13.0 and fmod(tt, 0.5) < d:
		p.push()   # håll farten uppe tills ett tillräckligt långt räcke dyker upp
	if step == 1:
		# vänta in en räckessträcka (rail) eller kör mot muren (ledge)
		var want := 1.0 if mode != "ledge" else -1.0
		var ok := true
		if mode == "rail":
			for l in main.get_node("Road").grind_lines(p.distance + 6.0):
				if l["kind"] == "rail" and l["s1"] > p.distance + 22.0: latch_s1 = l["s1"]
			ok = latch_s1 > p.distance + 12.0
			var here := false
			for l in main.get_node("Road").grind_lines(p.distance + 1.0):
				if l["kind"] == "rail": here = true
			ok = ok and (here or absf(p.lateral) < 1.7)   # hoppa först när räcket står bredvid
		if ok and p.forward_speed > 12.0:
			Input.action_release("tuck")
			p.touch_steer = want * 0.7
		else:
			p.touch_steer = -p.lateral * 0.5
		if ok and absf(p.lateral) > (1.98 if mode == "rail" else 1.9) and p.forward_speed > 11.0:
			Input.action_release("tuck")
			p.touch_steer = 0.0
			p.do_trick("ollie"); step = 2; log.append("hopp vid s=%.0f v=%.1f" % [p.distance, p.forward_speed])
	elif step == 2:
		if p.grind != "":
			check(true, "landade på kanten: %s (%s), höjd %.2f, sidoläge %.2f" % [p.grind, p.grind_surface, p.air_height, p.lateral])
			if mode == "rail": check(p.grind_surface == "rail", "räcket valdes före trottoarkanten")
			if mode == "ledge": check(p.grind_surface == "ledge", "murkrönet")
			check(not p.is_crashed, "ingen krock vid uppsteget")
			step = 3; t = 0.0
		elif t > 1.2 and p.trick == "":
			check(false, "fick ingen grind"); step = 99
	elif step == 3 and mode == "rail":
		if p.grind != "":
			p.touch_steer = clampf(-p.grind_balance * 2.5 - p.get("_balance_vel") * 1.2, -1, 1)
		if t > 2.6:
			# Slutar räcket strax före en gränd kan man landa i gränden i stället för på vägen.
			check(p.grind == "" and absf(p.air_height - p.ground_height) < 0.001, "räcket tog slut -> ner på marken")
			check((absf(p.lateral) <= 2.25 or p.alley_idx >= 0) and not p.is_crashed, "tillbaka på vägen (eller in i gränden) utan krock (lat %.2f, gränd %d)" % [p.lateral, p.alley_idx])
			step = 99
	elif step >= 3 and step < 10:
		if p.grind != "" and mode != "bail":
			p.touch_steer = clampf(-p.grind_balance * 2.5 - p.get("_balance_vel") * 1.2, -1, 1)
		if step == 3 and t > 0.6:
			p.do_trick("shoveit"); step = 4
		elif step == 4 and t > 1.0:
			check(p.grind == "boardslide", "Q -> boardslide (%s)" % p.grind)
			check(main.get_node("Player/Visual/Rider/Character").current_animation() == "grind_boardslide", "boardslide-pose")
			p.do_trick("kickflip"); step = 5
		elif step == 5 and t > 1.4:
			check(p.grind == "feeble" or mode == "bail", "E -> feeble (%s)" % p.grind)
			check(game.combo_mult >= 3 or mode == "bail", "kombon växer (×%d, %d p)" % [game.combo_mult, game.combo_points])
			if mode != "bail":
				p.do_trick("ollie")
			step = 6
		elif step == 6 and t > 3.0:
			check(p.grind == "", "av kanten")
			check(p.air_height == 0.0, "nere på vägen")
			check(absf(p.lateral) <= 2.25, "tillbaka på vägen (sidoläge %.2f)" % p.lateral)
			check(not p.is_crashed, "ingen krock")
			step = 7
		elif step == 7 and t > 6.5:
			if mode == "bail":
				check(game.score == 0, "tappad balans -> kombon bröts (poäng %d)" % game.score)
			else:
				check(game.score > 1000, "kombon bankades: %d poäng" % game.score)
			step = 99
	if step == 99:
		for l in log: print(l)
		print("RESULT failures=", fails)
		quit()
	if tt > 120: print("TIMEOUT step ", step); quit()
	return false
