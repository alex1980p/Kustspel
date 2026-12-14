extends SceneTree
## Hur högt flyger man? args: case speed   case: kick_none|kick_ollie_lip|kick_ollie_mid|kick_air|funbox_top|side|alley_ollie
const ALLEY := preload("res://scripts/alley.gd")
var main: Node
var p: Node
var hz: Node
var t := 0.0
var placed := false
var r: Dictionary
var case_ := ""
var speed := 14.0
var max_air := 0.0
var max_fv := 0.0
var done_trick := false
var idx := -1
func _initialize():
	var a := OS.get_cmdline_user_args()
	case_ = a[0]; speed = float(a[1])
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player"); hz = main.get_node("Hazards")
	hz.set("_next_s", 99999.0)
func _physics_process(d: float) -> bool:
	t += d
	if t > 25.0: _done(); return true
	if not bool(p.get("active")): return false
	if not placed:
		if t < 0.5: return false
		placed = true
		for e in hz.get("_ramps"): e["node"].queue_free()
		hz.get("_ramps").clear()
		if case_ == "alley_ollie":
			idx = ALLEY.indices()[0]
			p.set("distance", ALLEY.start_s(idx) - 30.0); p.set("lateral", 1.3); p.set("teleported", true)
		else:
			r = hz.call("_new_ramp", float(p.get("distance")) + 40.0, "funbox" if case_ == "funbox_top" else "kicker")
			hz.get("_ramps").append(r)
		return false
	var dist: float = p.get("distance")
	p.set("forward_speed", speed)
	var air: float = float(p.get("air_height")) - float(p.get("ground_height"))
	max_air = maxf(max_air, float(p.get("air_height")))
	max_fv = maxf(max_fv, float(p.get("_fall_v")))
	if case_ == "alley_ollie":
		if int(p.get("alley_idx")) < 0 and dist < ALLEY.start_s(idx) + 5.0: p.set("lateral", 1.3)
		elif int(p.get("alley_idx")) >= 0:
			p.set("alley_off", 0.0)
			if not done_trick and dist > idx * 60.0 + ALLEY.KICK_TOP - 1.0:
				done_trick = true; p.call("do_trick", "kickflip")
		if dist > idx * 60.0 + ALLEY.KICK_TOP + 30.0: _done(); return true
		return false
	var lip: float = r["s"] + r["parts"][0][1]
	if case_ == "side":
		# Kör in i rampen från sidan mitt på den.
		var lat_now: float = r["lat"] - signf(r["lat"]) * 2.0 if dist < r["s"] + 1.0 else r["lat"]
		p.set("lateral", lat_now)
		if dist > r["s"] + 1.0 and not done_trick and float(p.get("ground_height")) > 0.05:
			done_trick = true; p.call("do_trick", "ollie")
	else:
		p.set("lateral", r["lat"])
	if not done_trick:
		match case_:
			"kick_ollie_lip":
				if dist > lip - 0.35: done_trick = true; p.call("do_trick", "kickflip")
			"kick_ollie_mid":
				if dist > r["s"] + r["parts"][0][1] * 0.6: done_trick = true; p.call("do_trick", "kickflip")
			"kick_air":
				if bool(p.get("airborne")) and air > 0.3: done_trick = true; p.call("do_trick", "kickflip")
			"funbox_top":
				if dist > r["s"] + r["parts"][1][0] + 0.5 and float(p.get("ground_height")) > 0.3: done_trick = true; p.call("do_trick", "kickflip")
	if dist > r["s"] + r["len"] + 25.0: _done(); return true
	return false
func _done():
	print("H %-15s v=%4.0f max_air=%.2f max_fall_v=%.2f" % [case_, speed, max_air, max_fv])
	quit()
