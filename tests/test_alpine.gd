extends SceneTree
## Alpbanan: målgång, grind på vägräcket, vurpa mot kanten, omstart, banbyte och
## rullskridskornas rörelser (skate: skär, glid, sväng, broms, tuck) och alpvägens tricks
## (tricks: powerslide med boost, hopp + 360 grab, misslyckad grab, manual med balans) och
## hindren (obstacles: grus utan/med manual, smältvatten, genvägsrampen, krock med ko, kohopp).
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
		"tricks": return _tricks()
		"obstacles": return _obstacles()
	return true
func _finish() -> bool:
	if step == 0:
		check(COURSE.LEVEL == "alpine", "banan är alpvägen")
		check(not ALLEY.indices().is_empty() and ALLEY.WIGGLE > 0.0, "Betesvägar (egen form) på alpvägen")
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
var _v0 := 0.0
var _t0 := 0.0
var _bailed := false
var _maxspin := 0.0
func _tricks() -> bool:
	var tr: Node = p.get("alpine_tricks")
	var ch: Node = main.get_node("Player/Visual/Rider/Character")
	var anim := str(ch.current_animation())
	if main.get_node("Hazards").process_mode != Node.PROCESS_MODE_DISABLED:
		main.get_node("Hazards").process_mode = Node.PROCESS_MODE_DISABLED
		p.trick_bailed.connect(func(): _bailed = true)
	if absf(p.lateral) > 1.0: p.lateral *= 0.9
	var st: int = tr.state if tr else -1
	match step:
		0:
			check(tr != null, "alpvägen har trickmodulen")
			if tr == null: return done()
			step = 1
		1:  # Fart, sedan sladd i 1,3 s.
			p.forward_speed = maxf(p.forward_speed, 14.0)
			if t > 2.0:
				Input.action_press("powerslide"); _t0 = t; step = 2
		2:
			if t - _t0 > 0.3 and t - _t0 < 0.316:
				check(st == tr.State.POWERSLIDE, "sladden startar (state %d)" % st)
				check(anim.begins_with("skate_slide"), "sladdanimationen spelas (%s)" % anim)
			if t - _t0 > 1.3:
				check(tr.slide_meter > 0.7, "mätaren byggs upp (%.2f)" % tr.slide_meter)
				_v0 = p.forward_speed
				Input.action_release("powerslide"); _t0 = t; step = 3
		3:
			if t - _t0 > 0.1:
				check(st == tr.State.RIDE, "släppt: tillbaka till vanlig åkning")
				check(p.forward_speed > _v0 + 3.0, "boost ut ur sladden (%.1f -> %.1f m/s)" % [_v0, p.forward_speed])
				check(game.combo_names.has("Powerslide"), "Powerslide i kombon (%s)" % [game.combo_names])
				step = 4; _t0 = t
		4:  # Hopp + 360 grab, släpps i tid.
			if t - _t0 > 0.6:
				Input.action_press("grab"); _t0 = t; _maxspin = 0.0; step = 5
		5:
			_maxspin = maxf(_maxspin, tr.spin)
			if t - _t0 > 0.05 and t - _t0 < 0.066:
				check(p.airborne, "hoppet lyfter")
			if t - _t0 > 0.3:
				Input.action_release("grab"); step = 6
		6:
			_maxspin = maxf(_maxspin, tr.spin)
			if not p.airborne:
				check(_maxspin > 1.0, "kroppen snurrade (%.1f rad)" % _maxspin)
				check(not _bailed, "landade rent")
				check(game.combo_names.has("360 Grab"), "360 Grab i kombon (%s)" % [game.combo_names])
				step = 7; _t0 = t
		7:  # Håller greppet ända ner: vingel och tappad fart.
			p.forward_speed = maxf(p.forward_speed, 12.0) if t - _t0 < 0.5 else p.forward_speed
			if t - _t0 > 0.6:
				Input.action_press("grab"); _t0 = t; _v0 = p.forward_speed; step = 8
		8:
			if not p.airborne and t - _t0 > 0.2:
				Input.action_release("grab")
				check(_bailed, "landning med greppet kvar ger vingel")
				check(p.forward_speed < _v0 * 0.6, "och tappad fart (%.1f -> %.1f)" % [_v0, p.forward_speed])
				step = 9; _t0 = t
		9:  # Manual med parering: står i 3 s, kombon står still.
			p.forward_speed = maxf(p.forward_speed, 9.0)
			if t - _t0 > 1.0:
				Input.action_press("manual"); _t0 = t; step = 10
		10:
			p.touch_steer = clampf(-tr.balance * 3.0 - tr.balance_vel * 1.2, -1.0, 1.0)
			if t - _t0 > 0.3 and t - _t0 < 0.316:
				check(st == tr.State.MANUAL and anim == "skate_manual", "manualen startar (%s)" % anim)
				check(game.get("_balance_bar").visible, "balansmätaren syns")
			if t - _t0 > 3.0:
				check(st == tr.State.MANUAL, "pareringen håller balansen i 3 s")
				check(game.combo_mult > 0 and game.combo_timer > 2.0, "kombon lever under manualen")
				Input.action_release("manual"); p.touch_steer = 0.0; step = 11; _t0 = t
		11:  # Manual utan parering: tippar över.
			if t - _t0 > 1.0:
				Input.action_press("manual"); _t0 = t; step = 12
		12:
			p.touch_steer = 0.0
			if st != tr.State.MANUAL and t - _t0 > 0.2:
				check(t - _t0 < 8.0, "utan parering tippar man (%.1f s)" % (t - _t0))
				check(not p.is_crashed, "ingen vurpa, bara vingel")
				Input.action_release("manual")
				return done()
			if t - _t0 > 10.0:
				check(false, "tippade aldrig")
				Input.action_release("manual")
				return done()
	return t > 60.0 and done()
## Hinder läggs ut exakt framför åkaren (slumpade hinder och kosektioner stängs av).
var _s0 := 0.0
var _drift := 0.0
func _ahead(d: float) -> float:
	return main.get_node("Road").player_s() + d
func _obstacles() -> bool:
	var hz: Node = main.get_node("Hazards")
	var tr: Node = p.get("alpine_tricks")
	var cows: Node = hz.get("_cows")
	var ps: float = main.get_node("Road").player_s()
	p.touch_steer = 0.0
	match step:
		0:
			check(cows != null, "alpvägen har kor")
			check(cows.section_s.size() >= 2, "kosektioner utlagda (%s)" % [cows.section_s])
			hz.set("_next_s", 99999.0)
			for r in hz.get("_ramps"): r["node"].queue_free()
			for q in hz.get("_puddles"): q["node"].queue_free()
			hz.get("_ramps").clear(); hz.get("_puddles").clear()
			cows.section_s = []
			p.trick_bailed.connect(func(): _bailed = true)
			step = 1; _t0 = t
		1:  # Bygg en kombo, rulla sedan in på grus utan manual.
			p.forward_speed = maxf(p.forward_speed, 12.0)
			if t - _t0 > 1.0:
				game.trick_points("Test", 100, true)
				_s0 = _ahead(12.0)
				hz.spawn_patch(_s0, p.lateral, "grus", 2.0, 1.2)
				_v0 = 0.0; step = 2
		2:
			if ps < _s0 - 2.5:
				p.forward_speed = 12.0
			elif _v0 == 0.0:
				_v0 = p.forward_speed
			if ps > _s0 + 3.0:
				check(p.forward_speed < _v0 * 0.65, "grus utan manual: farten sjunker (%.1f -> %.1f)" % [_v0, p.forward_speed])
				check(game.combo_mult == 0, "... och kombon bryts")
				step = 3; _t0 = t
		3:  # Samma sak i en manual: glider över.
			p.forward_speed = maxf(p.forward_speed, 11.0)
			if t - _t0 > 0.8:
				game.trick_points("Test", 100, true)
				Input.action_press("manual")
				_s0 = _ahead(14.0)
				hz.spawn_patch(_s0, p.lateral, "grus", 2.0, 1.2)
				_v0 = 0.0; step = 4
		4:
			p.touch_steer = clampf(-tr.balance * 3.0 - tr.balance_vel * 1.2, -1.0, 1.0)
			if ps < _s0 - 2.5:
				p.forward_speed = 11.0
			elif _v0 == 0.0:
				_v0 = p.forward_speed
			if ps > _s0 + 3.0:
				check(tr.state == tr.State.MANUAL, "manualen håller över gruset")
				check(p.forward_speed > _v0 * 0.9, "manual över grus: ingen inbromsning (%.1f -> %.1f)" % [_v0, p.forward_speed])
				check(game.combo_names.has("Manual över grus"), "kombon lever med bonus (%s)" % [game.combo_names])
				Input.action_release("manual")
				step = 5; _t0 = t
		5:  # Smältvatten utan manual.
			p.forward_speed = maxf(p.forward_speed, 11.0)
			if t - _t0 > 0.6:
				_s0 = _ahead(12.0)
				hz.spawn_patch(_s0, p.lateral, "smältvatten", 0.9, 1.4)
				_v0 = 0.0; step = 6
		6:
			if ps < _s0 - 2.0:
				p.forward_speed = 11.0
			elif _v0 == 0.0:
				_v0 = p.forward_speed
			if ps > _s0 + 2.5:
				check(p.forward_speed < _v0 * 0.75, "smältvatten bromsar (%.1f -> %.1f)" % [_v0, p.forward_speed])
				step = 7; _t0 = t
		7:  # Genvägsrampen: lyfter, ren landning = Genväg.
			p.forward_speed = maxf(p.forward_speed, 12.0)
			if t - _t0 > 0.6:
				_s0 = _ahead(14.0)
				hz.spawn_ramp(_s0, "kicker", 0.0, 1.0)
				step = 8; _t0 = t
		8:
			var rl: float = hz.get("_ramps")[-1]["lat"]
			if p.airborne:
				p.touch_steer = clampf((-0.3 - p.lateral) * 1.5, -1.0, 1.0)
			else:
				p.lateral = lerpf(p.lateral, rl, 0.2)
			if p.airborne and _maxspin == 0.0:
				_maxspin = 1.0
				check(tr.get("_shortcut"), "genvägsrampen känns igen")
			if p.airborne:
				_drift = maxf(_drift, tr.drift_scale)
			if _maxspin > 0.0 and not p.airborne:
				check(_drift > 1.0, "i luften drar svängen mer (%.1f)" % _drift)
				check(game.combo_names.has("Genväg"), "ren landning = Genväg (%s)" % [game.combo_names])
				step = 9; _t0 = t
			if t - _t0 > 6.0:
				check(false, "lämnade aldrig rampen"); step = 9; _t0 = t
		9:  # Ko rakt i vägen på marken: snubbla, tappa fart, kombon bryts, ingen vurpa.
			p.forward_speed = maxf(p.forward_speed, 12.0)
			if t - _t0 > 1.0:
				game.trick_points("Test", 100, true)
				_bailed = false
				_s0 = _ahead(16.0)
				cows.spawn_cow(_s0, p.lateral, 1.0, false)
				_v0 = 0.0; step = 10
		10:
			if ps < _s0 - 3.0:
				p.forward_speed = 12.0
			elif _v0 == 0.0:
				_v0 = p.forward_speed
			if ps > _s0 + 2.0:
				check(_bailed, "krock med kon")
				check(p.forward_speed < _v0 * 0.45, "farten försvinner (%.1f -> %.1f)" % [_v0, p.forward_speed])
				check(game.combo_mult == 0, "kombon bryts")
				check(not p.is_crashed, "ingen vurpa (designregel)")
				step = 11; _t0 = t
		11:  # Hopp med en ko rakt fram: högt hopp över, "Kohopp".
			p.forward_speed = maxf(p.forward_speed, 12.0)
			if t - _t0 > 1.2:
				_bailed = false
				_s0 = _ahead(16.0)
				cows.spawn_cow(_s0, p.lateral, 1.0, false)
				step = 12
		12:
			if ps < _s0 - 3.0:
				p.forward_speed = 12.0
			if ps > _s0 - 6.5 and not p.airborne and ps < _s0:
				tr.request_jump()
			if ps > _s0 + 3.0 and not p.airborne:
				check(not _bailed, "hoppet går fri från kon")
				check(game.combo_names.has("Kohopp"), "Kohopp i kombon (%s)" % [game.combo_names])
				return done()
	return t > 70.0 and done()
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
		check(COURSE.LEVEL == "alpine" and ALLEY.WIGGLE > 0.0, "alpvägens värden (Betesvägarnas form)")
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
