extends SceneTree
## Touchknapparna (körs med -- --mobile): håll pil = styr, glid mellan pilar, Ollie-tryck = trick,
## knapptryck under styrning ger inte tuck, svep utanför knapparna fungerar fortfarande.

var main: Node
var player: Node
var game: Node
var tb: Control
var t := 0.0
var failures := 0
var step := 0
var lat0 := 0.0


func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1


func touch(idx: int, pos: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = root.get_final_transform() * pos
	e.pressed = down
	Input.parse_input_event(e)


func drag(idx: int, pos: Vector2, rel := Vector2.ZERO) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = root.get_final_transform() * pos
	e.relative = rel
	Input.parse_input_event(e)


func _initialize() -> void:
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	main.get_node("Player").set("crash_enabled", false)
	root.add_child(main)
	player = main.get_node("Player")
	game = main.get_node("Game")
	main.get_node("Hazards").process_mode = Node.PROCESS_MODE_DISABLED
	main.get_node("Collectibles").process_mode = Node.PROCESS_MODE_DISABLED


func c(id: String) -> Vector2:
	return (tb._rects[id] as Rect2).get_center()


func _physics_process(delta: float) -> bool:
	t += delta
	match step:
		0:
			if t > 2.5:
				tb = game.get("_touch_buttons")
				check(tb != null, "knapparna finns på mobil")
				if tb == null:
					return true
				check(tb.visible, "knapparna syns under åket")
				for gone in ["left", "right", "brake", "push"]:
					check(not tb._rects.has(gone), "knappen %s är borttagen" % gone)
				for kept in ["ollie", "tuck", "kickflip", "shoveit"]:
					check(tb._rects.has(kept), "knappen %s finns kvar" % kept)
				lat0 = player.get("lateral")
				# Fingret på högra delen av skärmen (där pilarna låg) och dra åt höger.
				var vs := tb.get_viewport_rect().size
				var p0 := Vector2(vs.x * 0.75, vs.y * 0.85)
				check(not tb.claims(p0), "där pilarna låg är nu fri yta")
				touch(0, p0, true)
				drag(0, p0 + Vector2(vs.x * 0.1, 0))
				step = 1
		1:
			if t > 3.0:
				check(float(player.get("touch_steer")) > 0.9, "drag åt höger = fullt styrutslag (%.2f)" % player.get("touch_steer"))
				check(float(player.get("lateral")) > lat0 + 0.2, "åkaren svänger åt höger på 0,5 s (%.2f → %.2f)" % [lat0, player.get("lateral")])
				# Andra fingret på Ollie medan tummen styr: ska ge trick, inte tuck.
				touch(1, c("ollie"), true)
				step = 2
		2:
			if t > 3.1:
				check(str(player.get("trick")) != "" or float(player.get("air_height")) > float(player.get("ground_height")) + 0.05, "Ollie-knappen ger trick")
				check(not bool(player.get("touch_tuck")), "styr + knapp räknas inte som tuck med två fingrar")
				touch(1, c("ollie"), false)
				var vs := tb.get_viewport_rect().size
				touch(0, Vector2(vs.x * 0.85, vs.y * 0.85), false)
				step = 4
		4:
			if t > 4.4:
				check(absf(float(player.get("touch_steer"))) < 0.01, "släpp = ingen styrning")
				# Svep nedåt och håll = broms.
				var vs := tb.get_viewport_rect().size
				var p0 := Vector2(vs.x * 0.7, vs.y * 0.4)
				touch(2, p0, true)
				drag(2, p0 + Vector2(0, vs.y * 0.15))
				step = 5
		5:
			if t > 4.8:
				check(bool(player.get("braking")), "svep ner och håll bromsar")
				var vs := tb.get_viewport_rect().size
				touch(2, Vector2(vs.x * 0.7, vs.y * 0.55), false)
				step = 6
		6:
			if t > 5.5:
				# Svep uppåt mitt på skärmen (utanför knapparna) = ollie som förut.
				var vs := tb.get_viewport_rect().size
				var p0 := Vector2(vs.x * 0.5, vs.y * 0.45)
				touch(3, p0, true)
				drag(3, p0 + Vector2(0, -vs.y * 0.15))
				touch(3, p0 + Vector2(0, -vs.y * 0.15), false)
				step = 7
		7:
			if t > 5.6:
				check(str(player.get("trick")) != "" or float(player.get("air_height")) > float(player.get("ground_height")) + 0.05, "svep upp utanför knapparna ger fortfarande ollie")
				game.set("state", 2)   # CRASHED
				step = 8
		8:
			if t > 5.8:
				check(not tb.visible, "knapparna göms när åket är slut")
				print("RESULT failures=%d" % failures)
				return true
	return false
