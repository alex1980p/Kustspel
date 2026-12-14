extends SceneTree
const ALLEY := preload("res://scripts/alley.gd")
var main: Node
var p: Node
var col: Node
var t := 0.0
var placed := false
var idx := -1
var speed := 18.0
var max_air := 0.0
var ollie := false
func _initialize():
	var a := OS.get_cmdline_user_args()
	speed = float(a[0]); ollie = a.size() > 1
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player"); col = main.get_node("Collectibles")
func _star() -> Dictionary:
	for it in col.get("_items"):
		if it["kind"] == "star" and absf(it["s"] - (idx * 60.0 + ALLEY.KICK_TOP + 3.0)) < 0.1: return it
	return {}
func _physics_process(d: float) -> bool:
	t += d
	if t > 30.0: quit(); return true
	if not bool(p.get("active")): return false
	if not placed:
		if t < 0.5: return false
		placed = true; idx = ALLEY.indices()[0]
		p.set("distance", ALLEY.start_s(idx) - 30.0); p.set("lateral", 1.3); p.set("teleported", true)
		return false
	var dist: float = p.get("distance")
	p.set("forward_speed", speed)
	if int(p.get("alley_idx")) < 0 and dist < ALLEY.start_s(idx) + 5.0:
		p.set("lateral", 1.3)
	elif int(p.get("alley_idx")) >= 0:
		p.set("alley_off", 0.0)
		max_air = maxf(max_air, float(p.get("air_height")) - float(p.get("ground_height")))
		if ollie and dist > idx * 60.0 + ALLEY.KICK_TOP - 1.5 and p.get("trick") == "" and dist < idx * 60.0 + ALLEY.KICK_TOP:
			p.call("do_trick", "ollie")
	var st := _star()
	if dist > idx * 60.0 + ALLEY.KICK_TOP + 12.0:
		print("ALLEYSTAR v=%.0f ollie=%s taken=%s max_air=%.2f" % [speed, ollie, st.get("taken", "?"), max_air])
		quit(); return true
	return false
