extends SceneTree
## Genvägarna: lätt att svänga in, full fart utan vurpa, krön-hopp, ut igen.
const ALLEY := preload("res://scripts/alley.gd")
var main: Node
var player: Node
var failures := 0
var mode := ""
var t := 0.0
var fork := 0.0
var endp := 0.0
var entered := false
var exited := false
var flights := 0
var landings := 0
var max_air := 0.0
var max_air_dist := 0.0
var air_start := -1.0
var crashed := false
var min_v := 99.0
var max_v := 0.0
var done := false
var placed := false
var log_t := 0.0
var start_lat := 1.5

func _initialize() -> void:
	mode = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "fast"
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	player = main.get_node("Player")
	player.connect("took_off", func():
		if player.get("_terrain_air"):
			flights += 1
			air_start = float(player.get("distance")))
	player.connect("landed", func(_i: float):
		if air_start >= 0.0:
			max_air_dist = maxf(max_air_dist, float(player.get("distance")) - air_start)
			air_start = -1.0
			landings += 1)
	player.connect("crashed", func(_s: float): crashed = true)
	var idx: int = ALLEY.indices()[1 if mode == "second" else 0]
	fork = ALLEY.start_s(idx)
	endp = ALLEY.end_s(idx)
	start_lat = {"fast": 0.6, "second": 1.0, "slow": 1.0, "edge": 0.45, "left": 0.1}[mode]

func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1

func _physics_process(delta: float) -> bool:
	t += delta
	if not bool(player.get("active")):
		return false
	if not placed:
		placed = true
		player.set("distance", fork - 30.0)
		player.set("lateral", start_lat)
		player.set("forward_speed", 22.0 if mode in ["fast", "second"] else 10.0)
		player.set("teleported", true)
		if mode in ["fast", "second"]:
			Input.action_press("tuck")
		return false
	var d: float = player.get("distance")
	var v: float = player.get("forward_speed")
	if mode == "slow":
		player.set("forward_speed", 9.0)
	var ai: int = player.get("alley_idx")
	if ai >= 0:
		entered = true
		min_v = minf(min_v, v)
		max_v = maxf(max_v, v)
		# Full fart: vingla hårt fram och tillbaka mot båda väggarna.
		var steer := signf(sin(t * 1.3)) if mode in ["fast", "second"] else -float(player.get("alley_off")) * 0.8
		player.set("touch_steer", steer)
		max_air = maxf(max_air, float(player.get("air_height")) - float(player.get("ground_height")))
	else:
		if entered:
			exited = true
		var want := start_lat - float(player.get("lateral"))
		if exited:
			want = -float(player.get("lateral"))
		player.set("touch_steer", clampf(want * 1.5, -1.0, 1.0) if not (mode in ["fast", "second"] and not entered) else clampf(want * 1.5, -0.3, 0.3))
	if t - log_t > 0.5:
		log_t = t
		print("d=%.1f idx=%d lat=%.2f off=%.2f air=%.2f g=%.2f v=%.1f crashed=%s" % [d, ai, player.get("lateral"), player.get("alley_off"), player.get("air_height"), player.get("ground_height"), v, player.get("is_crashed")])
	if crashed or d > endp + 25.0 or t > 40.0:
		_finish()
	return false

func _finish() -> void:
	if done:
		return
	done = true
	match mode:
		"left":
			check(not entered, "vänstra halvan: åker förbi genvägen")
			check(not crashed, "ingen vurpa")
		_:
			check(entered, "svängde in (startade på sidoläge %.2f)" % start_lat)
			check(not crashed, "ingen vurpa i genvägen")
			check(exited, "kom ut på kustvägen igen")
			check(absf(float(player.get("lateral"))) < 2.3, "tillbaka på vägen (lat %.2f)" % float(player.get("lateral")))
			if mode in ["fast", "second", "slow"]:
				check(flights >= 1 and landings >= 1, "hopp vid krönet (%d hopp, %d landningar)" % [flights, landings])
				print("     luft %.2f m, hopplängd %.1f m, fart %.1f–%.1f m/s" % [max_air, max_air_dist, min_v, max_v])
	print("RESULT failures=%d" % failures)
	quit()
