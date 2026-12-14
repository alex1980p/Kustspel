extends SceneTree
## Ramper: flyg, luft-trick, landning på lådan, gap-hopp, förbi på den fria sidan, långsamt.
## Läge: kicker|kicker_trick|kicker_slow|kicker_bail|funbox|gap|beside
var main: Node
var player: Node
var hz: Node
var mode := ""
var t := 0.0
var placed := false
var r: Dictionary
var crashed := false
var flights := 0
var max_air := 0.0
var air_start := -1.0
var max_jump := 0.0
var tricks: Array = []
var bails := 0
var popups: Array = []
var trick_pressed := false
var failures := 0
var v0 := 0.0

func _initialize() -> void:
	mode = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "kicker"
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	player = main.get_node("Player")
	hz = main.get_node("Hazards")
	player.connect("crashed", func(_s: float): crashed = true)
	player.connect("took_off", func():
		if r.is_empty(): return
		flights += 1
		air_start = float(player.get("distance")))
	player.connect("landed", func(_i: float):
		if air_start >= 0.0:
			max_jump = maxf(max_jump, float(player.get("distance")) - air_start)
			air_start = -1.0)
	player.connect("trick_landed", func(n: String): tricks.append(n))
	player.connect("trick_bailed", func(): bails += 1)

func check(c: bool, m: String) -> void:
	print(("PASS " if c else "FAIL ") + m)
	if not c: failures += 1

func _physics_process(delta: float) -> bool:
	t += delta
	if t > 30.0:
		check(false, "timeout"); _finish(); return true
	if not bool(player.get("active")):
		return false
	var label: Label = main.get_node("Game").get("_trick_label")
	if label and label.modulate.a > 0.5 and (popups.is_empty() or popups[-1] != label.text):
		popups.append(label.text)
	var d: float = player.get("distance")
	if not placed:
		if t < 0.5: return false
		placed = true
		# Rensa slumpade hinder och lägg ett känt framför.
		for e in hz.get("_ramps"): e["node"].queue_free()
		hz.get("_ramps").clear()
		for e in hz.get("_puddles"): e["node"].queue_free()
		hz.get("_puddles").clear()
		hz.set("_next_s", 99999.0)
		var kind := "kicker" if mode.begins_with("kicker") or mode == "beside" else mode
		var s0 := 150.0
		r = hz.call("_new_ramp", s0, kind)
		hz.get("_ramps").append(r)
		player.set("distance", s0 - 40.0)
		player.set("forward_speed", 6.0 if mode == "kicker_slow" else 15.0)
		player.set("teleported", true)
		return false
	var want_lat: float = r["lat"] if mode != "beside" else -signf(r["lat"]) * 1.2
	player.set("lateral", want_lat)
	if mode == "kicker_slow":
		player.set("forward_speed", 6.0)
	v0 = maxf(v0, float(player.get("forward_speed"))) if d < r["s"] else v0
	var air: float = float(player.get("air_height")) - float(player.get("ground_height"))
	max_air = maxf(max_air, float(player.get("air_height")))
	if (mode == "kicker_trick" or mode == "gap") and bool(player.get("airborne")) and air > 0.4 and not trick_pressed:
		trick_pressed = true
		player.call("do_trick", "kickflip")
	if mode == "kicker_bail" and bool(player.get("airborne")) and not trick_pressed and float(player.get("_fall_v")) < -2.0 and air < 0.9:
		trick_pressed = true
		player.call("do_trick", "kickflip")
	if d > r["s"] + r["len"] + 25.0:
		_finish(); return true
	return false

func _finish() -> void:
	print("mode=%s flights=%d max_air=%.2f jump=%.1f m tricks=%s bails=%d popups=%s crashed=%s v=%.1f" % [mode, flights, max_air, max_jump, tricks, bails, popups, crashed, float(player.get("forward_speed"))])
	match mode:
		"kicker":
			check(flights == 1, "en flygning från hoppkanten")
			check(max_air > 1.3, "hög luft (%.2f m)" % max_air)
			check(popups.has("Stort hopp!"), "Stort hopp!-popup")
		"kicker_trick":
			check(tricks.has("Kickflip"), "kickflip i luften räknas")
			check(bails == 0, "ingen bail")
		"kicker_bail":
			check(bails == 1, "för sent trick = vingel, ingen vurpa")
		"kicker_slow":
			check(max_air < 1.3, "långsamt = litet hopp (%.2f m)" % max_air)
		"funbox":
			check(max_air >= 0.39, "uppe på lådan")
		"gap":
			check(max_jump > 4.0, "flyger över gapet (%.1f m)" % max_jump)
			check(tricks.has("Kickflip"), "trick över gapet")
		"beside":
			check(flights == 0 and max_air < 0.05, "den fria sidan är plan")
	check(not crashed, "ingen vurpa")
	print("RESULT failures=%d" % failures)
	quit()
