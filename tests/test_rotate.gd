extends SceneTree
var main: Node
var p: Node
var rp: Node
var f := 0
var fails := 0
var d0 := 0.0
func ok(c: bool, m: String) -> void:
	print(("PASS " if c else "FAIL ") + m)
	if not c: fails += 1
func _initialize() -> void:
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
func _process(_d: float) -> bool:
	f += 1
	if f == 5:
		rp = get_first_node_in_group("rotate_prompt")
		var mobile := OS.get_cmdline_user_args().has("--mobile")
		if not mobile:
			ok(rp == null, "ingen vrid-ruta på datorn")
			print("RESULT failures=%d" % fails)
			return true
		ok(rp != null and not rp.visible and not paused, "start: ingen ruta, ingen paus")
	if f == 120:
		d0 = p.get("distance")
		Input.action_press("steer_left")
		rp.set_blocked(true)
		ok(rp.visible and paused, "liggande: rutan syns och spelet pausas")
	if f == 180:
		ok(absf(p.get("distance") - d0) < 0.01, "spelaren står still under pausen")
		ok(not Input.is_action_pressed("steer_left"), "hållen sväng släpps")
		rp.set_blocked(false)
		ok(not rp.visible and not paused, "stående igen: rutan borta, spelet går")
	if f == 240:
		ok(p.get("distance") > d0 + 1.0, "spelaren åker vidare")
		print("RESULT failures=%d" % fails)
		return true
	return false
