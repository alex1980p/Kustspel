extends SceneTree
var main: Node
var f := 0
var marks := [150.0, 400.0, 800.0, 1200.0]
var acc := []
func _initialize() -> void:
	main = load(OS.get_environment("SCENE")).instantiate()
	main.get_node("Game").set("skip_menu", true)
	root.add_child(main)
func _process(_d: float) -> bool:
	f += 1
	var p := main.get_node("Player")
	p.set("forward_speed", maxf(p.get("forward_speed"), 20.0)); p.set("lateral", 0.0)
	var d: float = p.get("distance")
	if not marks.is_empty() and d > marks[0]:
		var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var pr := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var ob := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
		print("d=%d drawcalls=%d prims=%d objects=%d" % [int(marks[0]), dc, pr, ob])
		marks.pop_front()
	return marks.is_empty() or f > 9000
