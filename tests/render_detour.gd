extends SceneTree
## Alpvägen: åk in på en Betesväg (alley.gd) och ta bilder längs den. Argument: prefix.
## env IDX = vilken omväg (0..), SHOTS = meter in i omvägen (a), t.ex. "2,30,50,66,72,80,100".
var main: Node
var f := 0
var step := 0
var prefix := ""
var shots: Array = []
var idx := 3
const ALLEY := preload("res://scripts/alley.gd")
func _initialize() -> void:
	main = load("res://scenes/AlpineLevel.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	prefix = OS.get_cmdline_user_args()[0]
	var ids: Array = ALLEY.indices()
	ids.sort()
	idx = ids[int(OS.get_environment("IDX")) if OS.get_environment("IDX") != "" else 0]
	var sh := OS.get_environment("SHOTS")
	if sh == "":
		sh = "-6,20,40,60,70,74,90,108"
	for v in sh.split(","):
		shots.append(float(v))
func _process(_d: float) -> bool:
	f += 1
	var game := main.get_node("Game")
	var p := main.get_node("Player")
	match step:
		0:
			if f > 20 and not game.call("_is_warming"):
				game.call("start")
				step = 1
		1:
			if f > 120:
				p.set("distance", ALLEY.start_s(idx) - 40.0)
				p.set("teleported", true)
				step = 2
		2:
			p.set("forward_speed", 14.0)
			if int(p.get("alley_idx")) < 0:
				p.set("lateral", 1.5)
			var a: float = float(p.get("distance")) - idx * 60.0
			if not shots.is_empty() and a > shots[0]:
				root.get_texture().get_image().save_png("%s_%d.png" % [prefix, int(shots[0])])
				print("a=", int(shots[0]), " alley=", p.get("alley_idx"), " air=", snappedf(float(p.get("air_height")), 0.01), " g=", snappedf(float(p.get("ground_height")), 0.01), " crashed=", p.get("is_crashed"))
				shots.pop_front()
			if shots.is_empty():
				return true
	return f > 4000
