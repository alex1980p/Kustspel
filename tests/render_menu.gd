extends SceneTree
## Startskärm (styrguide + musikknapp), åket (hörnknappar) och pausmenyn. SCENE-env väljer scen.
## Argument: prefix för bildfilerna.
var main: Node
var f := 0
var started := -1
var prefix := ""
func _initialize() -> void:
	var sc := OS.get_environment("SCENE")
	if sc == "":
		sc = "res://scenes/AlpineLevel.tscn"
	main = load(sc).instantiate()
	root.add_child(main)
	prefix = OS.get_cmdline_user_args()[0]
func _process(_d: float) -> bool:
	f += 1
	var game := main.get_node("Game")
	if f == 150:
		root.get_texture().get_image().save_png(prefix + "_menu.png")
	if f > 160 and started < 0 and not game.call("_is_warming"):
		game.call("start"); started = f
	if started > 0 and f == started + 300:
		root.get_texture().get_image().save_png(prefix + "_ride.png")
		game.get("_corner").call("open")
	if started > 0 and f == started + 340:
		root.get_texture().get_image().save_png(prefix + "_pause.png")
		print("paused=", paused, " music_bus_mute=", AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")))
		return true
	return f > 3000
