extends SceneTree
var f := 0
var phase := 0
func _initialize() -> void:
	change_scene_to_file("res://Main.tscn")
func _physics_process(_d: float) -> bool:
	f += 1
	var main := current_scene
	if main == null:
		return false
	var game := main.get_node("Game")
	if phase == 0 and f == 30:
		print("menu state=", game.state, " intro=", main.get_node("FollowCamera").intro_weight)
		game.start()
		phase = 1
	elif phase == 1 and f == 120:
		main.get_node("Player").crash_enabled = true
		Input.action_press("steer_right")
		main.get_node("Player").forward_speed = 18.0
		phase = 2
	elif phase == 2 and game.state == 2 and main.get_node("Game")._over.modulate.a > 0.95:
		Input.action_release("steer_right")
		print("crashed at ", main.get_node("Player").final_distance)
		game.restart()
		phase = 3
		f = 0
	elif phase == 3 and f == 120:
		print("after restart state=", game.state, " active=", main.get_node("Player").active, " intro=", main.get_node("FollowCamera").intro_weight, " dist=", main.get_node("Player").distance)
		quit()
	return false
