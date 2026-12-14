extends SceneTree
## Håll styrningen in i kanten vid olika fart: långsamt ska inte ge vurpa.
var main: Node
var p: Node
var t := 0.0
var speed := 8.0
var tuck := false

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	speed = float(a[0])
	tuck = a.size() > 1 and a[1] == "tuck"
	main = load("res://Main.tscn").instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
	p = main.get_node("Player")
	main.get_node("Hazards").process_mode = Node.PROCESS_MODE_DISABLED
	main.get_node("Collectibles").process_mode = Node.PROCESS_MODE_DISABLED

func _physics_process(delta: float) -> bool:
	t += delta
	if t > 1.0 and t < 1.05:
		p.set("forward_speed", speed)
	if t > 1.0:
		if not tuck:
			p.set("forward_speed", speed)   # håll farten konstant
		else:
			Input.action_press("tuck")
		Input.action_press("steer_right")
	if p.get("is_crashed") or t > 5.0:
		print("RESULT speed=%.0f tuck=%s crashed=%s at_speed=%.1f lat=%.2f" % [speed, tuck, p.get("is_crashed"), p.get("forward_speed"), p.get("lateral")])
		return true
	return false
