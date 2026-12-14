extends SceneTree
## "Spela igen" från resultatmenyn laddar om banan och man åker direkt.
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
	var player := main.get_node("Player")
	if phase == 0 and f == 30:
		game.start()
	if phase == 0 and f == 120:
		player.set("distance", 1590.5)
		player.set("forward_speed", 12.0)
		player.set("teleported", true)
		phase = 1
	if phase == 1 and game.state == 3 and game.get("_res_buttons").modulate.a > 0.99:
		print("results shown, finish_time=", game.finish_time, " total=", game.get("_res_total").text)
		game.get("_again2_button").emit_signal("pressed")
		phase = 2
		f = 0
	if phase == 2 and f > 90:
		print("after again state=", game.state, " active=", player.active, " dist=", player.distance, " time_scale=", Engine.time_scale, " finished=", game.finished)
		print("RESULT failures=", 0 if (game.state == 1 and player.active and Engine.time_scale == 1.0 and not game.finished and player.distance < 50.0) else 1)
		quit()
	if f > 5000:
		print("RESULT failures=1 timeout phase=", phase)
		quit()
	return false
