extends SceneTree
## Alpbanan: menybild + bilder vid SHOTS-avstånd + efter målgång. SCENE-env väljer scen.
var main: Node
var f := 0
var started := false
var shots: Array = []
var fin := -1
var prefix := ""
func _initialize() -> void:
	var sc := OS.get_environment("SCENE")
	if sc == "":
		sc = "res://scenes/AlpineLevel.tscn"
	main = load(sc).instantiate()
	root.add_child(main)
	for v in OS.get_environment("SHOTS").split(",", false):
		shots.append(float(v))
	prefix = OS.get_cmdline_user_args()[0]
func _process(_d: float) -> bool:
	f += 1
	var game := main.get_node("Game")
	var p := main.get_node("Player")
	if f == 150:
		root.get_texture().get_image().save_png(prefix + "_menu.png")
	if f > 200 and not started and not game.call("_is_warming"):
		game.call("start"); started = true
	if not started:
		return false
	var d: float = p.get("distance")
	for hn in OS.get_environment("HIDE").split(",", false):
		var bd := main.find_child("AlpineBackdrop", true, false)
		var hnode := bd.get_node_or_null(hn) if bd else null
		if hnode: hnode.visible = false
	if not shots.is_empty() and d > shots[0]:
		root.get_texture().get_image().save_png("%s_%d.png" % [prefix, int(shots[0])])
		print("shot ", shots[0], " fps=", Engine.get_frames_per_second(), " chunks=", main.get_node("Road").call("chunk_count"))
		shots.pop_front()
	if fin < 0 and int(game.get("state")) == 3:
		fin = f
		print("FINISHED at f=", f, " d=", d)
	if fin > 0 and f - fin in [30, 200]:
		root.get_texture().get_image().save_png("%s_fin%d.png" % [prefix, f - fin])
		if f - fin == 200:
			return true
	if fin < 0 and d < 1490.0 and OS.get_environment("FAST") != "":
		p.set("forward_speed", maxf(p.get("forward_speed"), 20.0)); p.set("lateral", 0.0)
	if int(game.get("state")) == 2:
		print("CRASHED at d=", d)
		return true
	return f > 20000
