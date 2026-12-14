extends SceneTree
## Stjärnan: nås den i olika farter? args: kind speed [beside]
var main: Node
var p: Node
var col: Node
var hz: Node
var t := 0.0
var placed := false
var r: Dictionary
var kind := "kicker"
var speed := 14.0
var beside := false
var star: Dictionary
var played := false
func _initialize():
	var a := OS.get_cmdline_user_args()
	kind = a[0]; speed = float(a[1]); beside = a.size() > 2
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player"); col = main.get_node("Collectibles"); hz = main.get_node("Hazards")
	main.get_node("Hazards").set("_next_s", 99999.0)
func _physics_process(d: float) -> bool:
	t += d
	if t > 25.0: _done(); return true
	if not bool(p.get("active")): return false
	if not placed:
		if t < 0.5: return false
		placed = true
		for e in hz.get("_ramps"): e["node"].queue_free()
		hz.get("_ramps").clear()
		r = hz.call("_new_ramp", float(p.get("distance")) + 40.0, kind)
		hz.get("_ramps").append(r)
		col.call("_over_ramp", r)
		star = col.get("_items")[-1]
		return false
	p.set("forward_speed", speed)
	p.set("lateral", r["lat"] if not beside else -signf(r["lat"]) * 0.4 + r["lat"] * 0.0 + (r["lat"] - signf(r["lat"]) * 1.45))
	if (col.get("_star_player") as AudioStreamPlayer).playing: played = true
	if float(p.get("distance")) > star["s"] + 6.0: _done(); return true
	return false
func _done():
	print("STAR %s v=%.0f beside=%s taken=%s sound=%s" % [kind, speed, beside, star.get("taken", false), played])
	quit()
