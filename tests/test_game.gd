extends SceneTree
var crash_t := -1.0
## Headless-test av Kustspel: tangentstyrning, touch (håll + drag), chunks och floating origin.

var main: Node
var player: Node
var road: Node
var t := 0.0
var step := 0
var log_lines: Array[String] = []
var max_chunks := 0
var shifted := false
var last_origin_z := 0.0
var last_d := 0.0
var dist_monotonic := true
var x_before := 0.0
var failures := 0
var push_checked := false
var v0 := 0.0
var max_air := 0.0
var saw_flip := false
var peak_bp := 0.0

func act(name: String) -> void:
	var e := InputEventAction.new()
	e.action = name
	e.pressed = true
	Input.parse_input_event(e)
	var r := InputEventAction.new()
	r.action = name
	r.pressed = false
	Input.parse_input_event(r)


func _initialize() -> void:
	main = load("res://Main.tscn").instantiate()
	main.get_node("Road").set("origin_shift_distance", 150.0)   # testa origo-flytt snabbt
	main.get_node("Game").set("skip_menu", true)
	main.get_node("Player").set("crash_enabled", false)
	root.add_child(main)
	player = main.get_node("Player")
	# Snälla hinder slumpas ut och påverkar farten – de testas i test_hazards.gd.
	main.get_node("Hazards").process_mode = Node.PROCESS_MODE_DISABLED
	main.get_node("Collectibles").process_mode = Node.PROCESS_MODE_DISABLED
	road = main.get_node("Road")


func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		failures += 1


func _physics_process(delta: float) -> bool:
	t += delta
	max_chunks = max(max_chunks, road.chunk_count())
	var oz: float = road.get("origin")[2]
	if oz != last_origin_z:
		shifted = true
		last_origin_z = oz
	var d0: float = player.get("distance")
	if d0 < last_d:
		dist_monotonic = false
	last_d = d0

	match step:
		0:
			if t > 0.5 and not push_checked:
				push_checked = true
				var ch0 := player.get_node("Visual/Rider/Character")
				check(ch0.current_animation() == "push", "åket börjar med en fartspark (%s)" % ch0.current_animation())
			if t > 1.0:
				x_before = player.get("lateral")
				Input.action_press("steer_right")
				step = 1
		1:
			var trs := player.get_node("Visual/Rider/Character").find_children("*", "AnimationTree", true, false)
			if trs.size() > 0:
				peak_bp = maxf(peak_bp, float(trs[0].get("parameters/steer/blend_position")))
			if t > 2.0:
				var rider: Node3D = player.get_node("Visual/Rider")
				check(rider.rotation.z < -0.02, "åkaren lutar in i högersvängen (rot.z %.2f)" % rider.rotation.z)
				check(peak_bp > 0.5, "AnimationTree blandar in lean_right i svängen (topp %.2f)" % peak_bp)
				check(absf(rider.position.length() - 0.05) < 0.002, "fötterna står kvar på däcket (%.3f m)" % rider.position.length())
				check(rider.scale.y < 0.99, "åkaren sjunker ihop i svängen (scale.y %.3f)" % rider.scale.y)
				Input.action_release("steer_right")
				check(player.get("lateral") > x_before + 1.0, "piltangent höger flyttar spelaren (x %.2f -> %.2f)" % [x_before, player.get("lateral")])
				check(absf(player.get("lateral")) <= 2.06, "spelaren stannar på vägen (lateral %.2f)" % player.get("lateral"))
				var vz := Vector2(DisplayServer.window_get_size())
				var ev := InputEventScreenTouch.new()
				ev.index = 0
				ev.pressed = true
				ev.position = Vector2(vz.x * 0.1, vz.y * 0.5)  # håll på vänster halva
				Input.parse_input_event(ev)
				x_before = player.get("lateral")
				step = 2
		2:
			if t > 3.0:
				check(player.get("touch_steer") < -0.5, "håll vänster sida ger touch_steer=%.2f" % player.get("touch_steer"))
				check(player.get("lateral") < x_before - 1.0, "touch-håll vänster flyttar spelaren (x %.2f -> %.2f)" % [x_before, player.get("lateral")])
				var vz := Vector2(DisplayServer.window_get_size())
				var drag := InputEventScreenDrag.new()
				drag.index = 0
				drag.position = Vector2(vz.x * 0.1 + vz.x * 0.2, vz.y * 0.5)  # dra långt åt höger
				drag.relative = Vector2(vz.x * 0.2, 0)
				Input.parse_input_event(drag)
				step = 3
		3:
			if t > 3.2:
				check(player.get("touch_steer") > 0.99, "drag åt höger ger fullt högerutslag (%.2f)" % player.get("touch_steer"))
				var up := InputEventScreenTouch.new()
				up.index = 0
				up.pressed = false
				up.position = Vector2(500, 300)
				Input.parse_input_event(up)
				step = 4
		4:
			if t > 3.4:
				check(is_zero_approx(player.get("touch_steer")), "släppt finger nollställer styrningen")
				v0 = player.get("forward_speed")
				act("push")
				step = 40
		40:
			if t > 3.7 and t < 3.8:
				act("push")
			if t > 4.0 and t < 4.1:
				act("push")
			if t > 6.0:
				var v: float = player.get("forward_speed")
				check(v > v0 + 4.0, "pil upp flera gånger ger mer fart (%.1f -> %.1f m/s)" % [v0, v])
				act("kickflip")
				step = 41
		41:
			max_air = maxf(max_air, player.get("air_height"))
			var board: Node3D = player.get_node("Visual/Board")
			if absf(board.transform.basis.x.y) > 0.5:
				saw_flip = true
			if t > 7.3:
				check(max_air > 0.3, "kickflip: hoppar upp (%.2f m)" % max_air)
				check(saw_flip, "kickflip: brädan snurrar runt längdaxeln")
				check(player.get("trick") == "" and not player.get("airborne"), "kickflip: har landat")
				var lbl: Label = main.get_node("Game").get("_trick_label")
				check(lbl.text == "Kickflip!", "trick-namnet visas ('%s')" % lbl.text)
				var chk := player.get_node("Visual/Rider/Character")
				check(chk.current_animation() in ["cruise", "kickflip"], "kroppen går tillbaka till åk-posen (%s)" % chk.current_animation())
				Input.action_press("brake")
				step = 42
		42:
			if t > 7.8 and t < 7.85:
				var chb := player.get_node("Visual/Rider/Character")
				check(chb.current_animation() == "brake", "fotbroms-animationen spelas (%s)" % chb.current_animation())
			if t > 12.0:
				check(is_zero_approx(player.get("forward_speed")), "pil ner bromsar tills man står still (%.2f m/s)" % player.get("forward_speed"))
				Input.action_release("brake")
				step = 43
		43:
			if t > 13.0:
				check(is_zero_approx(player.get("forward_speed")), "står kvar still tills man sparkar")
				act("push")
				step = 44
		44:
			if t > 16.0:
				v0 = player.get("forward_speed")
				Input.action_press("tuck")
				Input.action_press("steer_right")
				x_before = player.get("lateral")
				step = 45
		45:
			if t > 16.6 and t < 16.65:
				var cht := player.get_node("Visual/Rider/Character")
				check(player.get("tucking"), "Shift ger tuck")
				check(cht.current_animation() == "tuck", "tuck-animationen spelas (%s)" % cht.current_animation())
				# Trögare styrning i tuck: sidfarten når inte upp till vanlig nivå.
				var side: float = player.get("_side_speed")
				check(absf(side) < 1.5, "styrningen är trög i tuck (sidfart %.2f m/s)" % side)
				Input.action_release("steer_right")
			if t > 26.0:
				var v: float = player.get("forward_speed")
				check(v > 20.5, "tuck ger högre fart än toppfarten utan tuck (%.1f m/s)" % v)
				Input.action_release("tuck")
				v0 = v
				step = 46
		46:
			if t > 29.0:
				check(not player.get("tucking"), "släppt Shift -> reser sig")
				check(player.get("forward_speed") < v0, "farten sjunker mjukt efter tuck (%.1f m/s)" % player.get("forward_speed"))
				step = 5
		5:
			if t > 40.0:
				var d: float = player.get("distance")
				check(d > 200.0 and d < 560.0, "distans efter 40 s: %.0f m" % d)
				check(dist_monotonic, "distansen ökar hela tiden")
				check(shifted, "världen flyttades tillbaka mot origo")
				check(player.global_position.length() < 250.0, "spelaren nära origo efter flytt (%.1f m)" % player.global_position.length())
				check(max_chunks <= 9, "högst 9 vägbitar samtidigt (max %d)" % max_chunks)
				var on_road: Vector3 = road.world_point(d, player.get("lateral"))
				check(player.global_position.distance_to(on_road) < 0.05, "spelaren ligger på vägytan efter flytt")
				var cam: Camera3D = main.get_node("FollowCamera")
				check(cam.global_position.y > player.global_position.y + 2.5, "kameran ligger högt bakom spelaren (%.1f m över)" % (cam.global_position.y - player.global_position.y))
				var sea_y: float = main.get_node("Sea").global_position.y
				check(player.global_position.y - sea_y > 140.0, "havet ligger långt under vägen (%.0f m)" % (player.global_position.y - sea_y))
				var bay: Node3D = main.get_node("Bay")
				check(bay.get_child_count() >= 4 and bay.global_position.distance_to(player.global_position) > 300.0, "kustbyn finns långt fram (%.0f m)" % bay.global_position.distance_to(player.global_position))
				var ch: Node3D = player.get_node_or_null("Visual/Rider/Character")
				var meshes := ch.find_children("*", "MeshInstance3D", true, false) if ch else []
				var toon := 0
				for m in meshes:
					if (m as MeshInstance3D).get_surface_override_material(0) is ShaderMaterial:
						toon += 1
				check(meshes.size() >= 1 and toon == meshes.size(), "character.glb på brädan med toon-material (%d/%d meshar)" % [toon, meshes.size()])
				check(ch.current_animation() == "cruise", "cruise-animationen spelas (%s)" % ch.current_animation())
				var sk: Skeleton3D = ch.find_children("*", "Skeleton3D", true, false)[0]
				var hb := sk.find_bone("hips")
				var y1 := sk.get_bone_pose_position(hb).y
				var trees := ch.find_children("*", "AnimationTree", true, false)
				check(trees.size() == 1, "AnimationTree styr animationerna")
				var mixer: AnimationMixer = trees[0] if trees.size() > 0 else ch.find_children("*", "AnimationPlayer", true, false)[0]
				mixer.advance(0.5)
				var y2 := sk.get_bone_pose_position(hb).y
				check(absf(y2 - y1) > 0.002, "knäna fjädrar – höften rör sig (%.3f m)" % absf(y2 - y1))
				var hud_text: String = main.get_node("HUD").get_node("%DistanceLabel").text
				check(hud_text.ends_with(" m"), "HUD visar '%s'" % hud_text)
				var game := main.get_node("Game")
				check(game.get("state") == 1, "spelet är i läget PLAYING")
				var audio := main.get_node("Audio")
				var playing := 0
				for c in audio.get_children():
					if c is AudioStreamPlayer and c.playing:
						playing += 1
				check(playing >= 3, "hjul, hav och musik spelar (%d spelare)" % playing)
				check(AudioServer.get_bus_index("Music") != -1, "musikbussen finns")
				# Krock: kör rakt in i muren mot stupet.
				player.set("crash_enabled", true)
				step = 6
				crash_t = -1.0
		6:
			# I genvägarna styr kanterna bara emot (ingen vurpa) – vänta tills vi är ute på vägen.
			if crash_t < 0.0 and int(player.get("alley_idx")) < 0:
				Input.action_press("steer_left")
				player.set("forward_speed", 18.0)   # i låg fart skrapar man bara längs kanten
				crash_t = t
			if crash_t >= 0.0 and t > crash_t + 4.0:
				Input.action_release("steer_left")
				check(player.get("is_crashed"), "krock mot muren ger game over")
				var game := main.get_node("Game")
				check(game.get("state") == 2, "spelet är i läget CRASHED")
				check(float(player.get("forward_speed")) < 4.0, "farten har mjuknat av (%.1f m/s)" % player.get("forward_speed"))
				var over_visible := false
				for c in game.get_children():
					if c is Control and c.visible and c.modulate.a > 0.9:
						over_visible = true
				check(over_visible, "game over-rutan syns")
				print("RESULT failures=%d" % failures)
				quit(1 if failures > 0 else 0)
	return false
