extends SceneTree
## Alpbanan: målgång, grind på vägräcket, vurpa mot kanten, omstart, banbyte och
## rullskridskornas rörelser (skate: skär, glid, sväng, broms, tuck).
const COURSE := preload("res://scripts/course.gd")
const ALLEY := preload("res://scripts/alley.gd")
var main: Node
var p: Node
var game: Node
var mode := ""
var t := 0.0
var step := 0
var fails := 0
var f := 0
func check(c: bool, msg: String) -> void:
	print(("PASS " if c else "FAIL ") + msg)
	if not c: fails += 1
func _initialize() -> void:
	mode = OS.get_cmdline_user_args()[0]
	var sc := "res://Main.tscn" if mode == "switch" else "res://scenes/AlpineLevel.tscn"
	main = load(sc).instantiate()
	if mode != "switch":
		main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	current_scene = main
	p = main.get_node("Player")
	game = main.get_node("Game")
	if mode == "grind" or mode == "crash":
		main.get_node("Hazards").process_mode = Node.PROCESS_MODE_DISABLED
func done() -> bool:
	print("RESULT %s: %s" % [mode, "OK" if fails == 0 else "%d FEL" % fails])
	return true
func _physics_process(d: float) -> bool:
	t += d
	f += 1
	match mode:
		"finish": return _finish()
		"grind": return _grind()
		"crash": return _crash()
		"switch": return _switch()
		"skate": return _skate()
	return true
func _finish() -> bool:
	if step == 0:
		check(COURSE.LEVEL == "alpine", "banan är alpvägen")
		check(ALLEY.indices().is_empty(), "inga gränder på alpvägen")
		check(p.get("road") == main.get_node("Road"), "spelaren åker på alpvägen")
		check(main.get_node_or_null("Player/Visual/Board/Skateboard") == null, "ingen skateboard")
		check(main.find_child("RollerSkates", true, false) != null, "rullskridskor på fötterna")
		var pack := main.find_child("CharPack", true, false) as Node3D
		check(pack != null and not pack.visible, "ryggsäcken dold")
		step = 1
	if step == 1:
		if p.distance < 1490.0:
			p.forward_speed = maxf(p.forward_speed, 20.0); p.lateral = 0.0
		if game.finished and step == 1:
			check(game.finish_time > 40.0 and game.finish_time < 110.0, "måltid rimlig (%.1f s)" % game.finish_time)
			step = 2
	if int(game.state) == 3:
		check(step == 2, "resultat efter målet (state FINISHED)")
		check(p.distance > COURSE.FINISH_S and p.distance < COURSE.LAST_CHUNK * 60.0 + 60.0, "rullade ut och stannade på vägen (s=%.0f)" % p.distance)
		check(not p.is_crashed, "ingen vurpa vid målet")
		return done() if t > 0.0 else false
	if t > 200.0:
		check(false, "kom aldrig i mål (s=%.0f state=%d)" % [p.distance, game.state])
		return done()
	return false
func _skate() -> bool:
	var ch: Node = main.get_node("Player/Visual/Rider/Character")
	var anim := str(ch.current_animation())
	if main.get_node("Hazards").process_mode != Node.PROCESS_MODE_DISABLED:
		main.get_node("Hazards").process_mode = Node.PROCESS_MODE_DISABLED
	p.lateral = 0.0
	if step == 0 and t > 0.3:
		check(anim == "skate_stride", "åket börjar med skär (%s)" % anim)
		step = 1
	elif step == 1 and t > 6.0:
		check(p.forward_speed > 5.5 and anim == "skate_glide", "glider i fart (%s, %.1f m/s)" % [anim, p.forward_speed])
		p.push()
		step = 2
	elif step == 2 and t > 6.4:
		check(anim == "skate_stride", "sparken ger skär (%s)" % anim)
		step = 3
	elif step == 3 and t > 8.0:
		p.touch_steer = 1.0
		step = 4
	elif step == 4 and t > 8.8:
		var b := float(ch.get("_steer"))
		check(b > 0.5, "kroppen carvar in i högersvängen (%.2f)" % b)
		p.touch_steer = 0.0
		p.touch_brake = true
		step = 5
	elif step == 5 and t > 9.4:
		check(anim == "skate_brake", "broms med stoppklacken (%s)" % anim)
		p.touch_brake = false
		p.touch_tuck = true
		step = 6
	elif step == 6 and t > 10.2:
		check(anim == "skate_tuck", "tuck på skridskor (%s)" % anim)
		p.touch_tuck = false
		return done()
	return t > 30.0 and done()
func _grind() -> bool:
	if t < 3.0 and fmod(t, 0.5) < d_(): p.push()
	if step == 0 and t > 3.0:
		var lines: Array = main.get_node("Road").grind_lines(p.distance + 6.0)
		var ok := false
		for l in lines:
			if l["kind"] == "rail" and l["s1"] > p.distance + 20.0: ok = true
		if p.forward_speed < 12.5: p.forward_speed = 13.0
		if ok:
			p.touch_steer = -0.7
			if p.lateral < -1.98:
				p.touch_steer = 0.0
				p.do_trick("ollie"); step = 1; t = 3.0
		else:
			p.touch_steer = -p.lateral * 0.5
	elif step == 1:
		if p.grind != "":
			check(p.grind_surface == "rail", "grind på vägräcket (%s, lat %.2f)" % [p.grind, p.lateral])
			check(absf(p.lateral - (-RCx())) < 0.2, "på räckets sidoläge")
			step = 2
		elif t > 5.0:
			check(false, "fick ingen grind"); return done()
	elif step == 2:
		if p.grind != "":
			p.touch_steer = clampf(-p.grind_balance * 2.5 - p.get("_balance_vel") * 1.2, -1, 1)
		if t > 7.5:
			check(not p.is_crashed, "ingen vurpa på räcket")
			return done()
	if t > 60.0:
		check(false, "timeout"); return done()
	return false
func RCx() -> float:
	return preload("res://scripts/road_chunk.gd").RAIL_LAT
func d_() -> float:
	return 1.0 / 60.0
func _crash() -> bool:
	if t < 2.0 and fmod(t, 0.5) < d_(): p.push()
	if t > 2.0 and step == 0:
		p.forward_speed = 19.0
		p.touch_steer = 1.0
		if p.is_crashed:
			check(true, "vurpa mot högra vägkanten i hög fart")
			step = 1; t = 2.0
	elif step == 1 and int(game.state) == 2:
		check(true, "game over-läge efter vurpan")
		step = 2
	elif step == 2 and t > 7.0:
		game.restart()
		step = 3
	elif step == 3 and t > 8.5:
		var cs := current_scene
		check(cs != null and cs.scene_file_path == "res://scenes/AlpineLevel.tscn", "omstart laddar alpvägen igen (%s)" % (cs.scene_file_path if cs else "null"))
		check(COURSE.LEVEL == "alpine", "fortfarande alpvägen efter omstart")
		return done()
	if t > 40.0:
		check(false, "timeout steg %d" % step); return done()
	return false
func _switch() -> bool:
	if step == 0 and f > 30:
		check(COURSE.LEVEL == "coast", "startar på kustvägen")
		check(not ALLEY.indices().is_empty(), "kustvägen har gränder")
		check(int(game.state) == 0, "startskärmen visas")
		game.call("_switch_level", "res://scenes/AlpineLevel.tscn")
		step = 1; t = 0.0
	elif step == 1 and t > 1.5:
		var cs := current_scene
		check(cs != null and cs.scene_file_path == "res://scenes/AlpineLevel.tscn", "bytte till alpvägen")
		check(COURSE.LEVEL == "alpine" and ALLEY.indices().is_empty(), "alpvägens värden (inga gränder)")
		check(int(cs.get_node("Game").state) == 0, "alpvägen visar startskärmen")
		check(absf(COURSE.FINISH_S - 1500.0) < 0.1, "alpvägens mål vid 1500 m")
		cs.get_node("Game").call("_switch_level", "res://Main.tscn")
		step = 2; t = 0.0
	elif step == 2 and t > 1.5:
		var cs := current_scene
		check(cs != null and cs.scene_file_path == "res://Main.tscn", "tillbaka till kustvägen")
		check(COURSE.LEVEL == "coast" and not ALLEY.indices().is_empty(), "kustvägens värden och gränder tillbaka")
		check(absf(COURSE.FINISH_S - 1590.0) < 0.1 and COURSE.LAST_CHUNK == 26, "kustvägens mål och brygga")
		return done()
	return false
