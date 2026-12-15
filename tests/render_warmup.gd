extends SceneTree
## Bilder av startskärmen medan shader-uppvärmningen pågår (SCENE-env, argument: prefix).
var main: Node
var f := 0
var prefix := ""
func _initialize() -> void:
	var sc := OS.get_environment("SCENE")
	if sc == "":
		sc = "res://Main.tscn"
	main = load(sc).instantiate()
	root.add_child(main)
	prefix = OS.get_cmdline_user_args()[0]
func _process(_d: float) -> bool:
	f += 1
	if f in [15, 30, 60, 100, 140]:
		root.get_texture().get_image().save_png("%s_%03d.png" % [prefix, f])
	return f > 145
