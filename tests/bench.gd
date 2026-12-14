extends SceneTree
var main: Node
var p: Node
var n := 0
var t0 := 0
func _initialize() -> void:
	main = load("res://scenes/AlpineLevel.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
func _process(_d: float) -> bool:
	p.set("forward_speed", maxf(p.get("forward_speed"), 20.0)); p.set("lateral", 0.0)
	var d: float = p.get("distance")
	if d > 200.0 and t0 == 0:
		t0 = Time.get_ticks_usec(); n = 0
	if t0 > 0: n += 1
	if d > 900.0:
		print("BENCH avg fps=%.1f" % (n / ((Time.get_ticks_usec() - t0) / 1e6)))
		return true
	return false
